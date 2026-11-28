package routes

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"slices"
	"strconv"
	"strings"
	"testing"
	"time"

	"github.com/pocketbase/pocketbase/apis"
	"github.com/pocketbase/pocketbase/core"

	"pocketbase/services/live"
)

const expectedGroupAlphabet = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"

var expectedGroupPalette = []string{
	"#242734",
	"#0f766e",
	"#3730a3",
	"#0369a1",
	"#4d7c0f",
	"#6d28d9",
}

func expectedDerivedMemberID(code, deviceHash string) string {
	sum := sha256.Sum256([]byte("group-member:" + code + ":" + deviceHash))
	return hex.EncodeToString(sum[:])[:12]
}

func TestTrailLiveGroupsCollectionSchemaAndAuth(t *testing.T) {
	app := newRemoteRealSchemaApp(t)
	t.Setenv("POCKETBASE_PROXY_SECRET", testLiveSecret)

	for _, name := range []string{"trail_groups", "trail_group_members"} {
		col, err := app.FindCollectionByNameOrId(name)
		if err != nil {
			t.Fatalf("collection %q missing from migrated schema: %v", name, err)
		}
		if col.ListRule != nil || col.ViewRule != nil || col.CreateRule != nil || col.UpdateRule != nil || col.DeleteRule != nil {
			t.Fatalf("collection %q must have all API rules nil, got list=%v view=%v create=%v update=%v delete=%v",
				name, col.ListRule, col.ViewRule, col.CreateRule, col.UpdateRule, col.DeleteRule)
		}
	}

	groupsCol, _ := app.FindCollectionByNameOrId("trail_groups")
	if f := groupsCol.Fields.GetByName("owner_device_hash"); f == nil || !f.GetHidden() {
		t.Fatalf("trail_groups.owner_device_hash must exist and be hidden")
	}
	membersCol, _ := app.FindCollectionByNameOrId("trail_group_members")
	if f := membersCol.Fields.GetByName("device_hash"); f == nil || !f.GetHidden() {
		t.Fatalf("trail_group_members.device_hash must exist and be hidden")
	}

	handler := NewTrailLiveHandler(live.NewTrailLiveHub())

	// Missing X-Internal-Secret -> 401
	st, _ := invokeLiveHandler(t, app, handler.CreateGroup, liveCallOptions{
		method:     http.MethodPost,
		target:     "/live/groups",
		body:       `{"trailId":"trail-bucegi","displayName":"Andrei"}`,
		deviceHash: "dev-secret-1",
	})
	if st != http.StatusUnauthorized {
		t.Fatalf("CreateGroup missing secret status = %d, want 401", st)
	}

	// Missing X-Device-Hash -> 400
	st, _ = invokeLiveHandler(t, app, handler.CreateGroup, liveCallOptions{
		method: http.MethodPost,
		target: "/live/groups",
		body:   `{"trailId":"trail-bucegi","displayName":"Andrei"}`,
		secret: testLiveSecret,
	})
	if st != http.StatusBadRequest {
		t.Fatalf("CreateGroup missing device hash status = %d, want 400", st)
	}

	// Invalid group code (ambiguous 0/O/1/I or wrong length) -> 400
	for _, badCode := range []string{"OI10AB", "ABC", "ABCDEFG"} {
		st, _ = invokeLiveHandler(t, app, handler.GetGroup, liveCallOptions{
			method:     http.MethodGet,
			target:     "/live/groups/" + badCode,
			secret:     testLiveSecret,
			deviceHash: "dev-secret-1",
			pathValues: map[string]string{"code": badCode},
		})
		if st != http.StatusBadRequest {
			t.Fatalf("GetGroup(%q) status = %d, want 400", badCode, st)
		}
	}

	// Valid code format that does not exist -> 404
	st, _ = invokeLiveHandler(t, app, handler.GetGroup, liveCallOptions{
		method:     http.MethodGet,
		target:     "/live/groups/ZZZZ99",
		secret:     testLiveSecret,
		deviceHash: "dev-secret-1",
		pathValues: map[string]string{"code": "ZZZZ99"},
	})
	if st != http.StatusNotFound {
		t.Fatalf("GetGroup(ZZZZ99) status = %d, want 404", st)
	}
}

func TestTrailLiveGroupsLifecyclePrivacyAndPrivateSSE(t *testing.T) {
	app := newRemoteRealSchemaApp(t)
	t.Setenv("POCKETBASE_PROXY_SECRET", testLiveSecret)

	hub := live.NewTrailLiveHub()
	handler := NewTrailLiveHandler(hub)

	t0 := time.Date(2026, 11, 18, 10, 0, 0, 0, time.UTC)
	curTime := t0
	handler.Now = func() time.Time { return curTime }

	creatorHash := "secret-device-hash-creator-999111"
	joinerHash := "secret-device-hash-joiner-888222"

	// 1. POST /live/groups creates an 8-char unambiguous code, upserts creator, and never leaks device_hash.
	st, createRaw := invokeLiveHandler(t, app, handler.CreateGroup, liveCallOptions{
		method:     http.MethodPost,
		target:     "/live/groups",
		body:       `{"trailId":"trail-bucegi","displayName":"<b>Andrei</b>","lat":45.4080,"lon":25.5420,"ele":2010,"accuracy":12.5,"inNavigation":true}`,
		secret:     testLiveSecret,
		deviceHash: creatorHash,
	})
	if st != http.StatusOK {
		t.Fatalf("CreateGroup status = %d, body = %s", st, createRaw)
	}
	if strings.Contains(string(createRaw), creatorHash) {
		t.Fatalf("PRIVACY VIOLATION: CreateGroup leaked creator device_hash: %s", createRaw)
	}

	var created GroupSessionDto
	if err := json.Unmarshal(createRaw, &created); err != nil {
		t.Fatalf("unmarshal CreateGroup response: %v", err)
	}
	if len(created.Code) != 8 {
		t.Fatalf("group code length = %d (%q), want 8", len(created.Code), created.Code)
	}
	for i := 0; i < len(created.Code); i++ {
		if strings.IndexByte(expectedGroupAlphabet, created.Code[i]) < 0 {
			t.Fatalf("group code %q contains disallowed char %q", created.Code, created.Code[i])
		}
	}
	wantCreatorMemberID := expectedDerivedMemberID(created.Code, creatorHash)
	if created.SelfMemberID != wantCreatorMemberID {
		t.Fatalf("selfMemberId = %q, want %q", created.SelfMemberID, wantCreatorMemberID)
	}
	if created.TrailID != "trail-bucegi" {
		t.Fatalf("trailId = %q, want trail-bucegi", created.TrailID)
	}
	expTime, err := time.Parse(time.RFC3339, created.ExpiresAt)
	if err != nil || !expTime.Equal(t0.Add(12*time.Hour)) {
		t.Fatalf("expiresAt = %q, want %v", created.ExpiresAt, t0.Add(12*time.Hour))
	}
	if len(created.Members) != 1 {
		t.Fatalf("expected 1 member on creation, got %d", len(created.Members))
	}
	if created.Members[0].MemberID != wantCreatorMemberID || !created.Members[0].IsSelf || created.Members[0].DisplayName != "Andrei" {
		t.Fatalf("unexpected creator member DTO: %+v", created.Members[0])
	}
	if !slices.Contains(expectedGroupPalette, created.Members[0].ColorHex) {
		t.Fatalf("creator colorHex %q not in expected palette %v", created.Members[0].ColorHex, expectedGroupPalette)
	}

	code := created.Code

	// 2. Second device joins via POST /live/groups/{code}/join (testing case-insensitive path normalization too).
	curTime = t0.Add(1 * time.Minute)
	st, joinRaw := invokeLiveHandler(t, app, handler.JoinGroup, liveCallOptions{
		method:     http.MethodPost,
		target:     "/live/groups/" + strings.ToLower(code) + "/join",
		body:       `{"displayName":"<script>x()</script>Diana"}`,
		secret:     testLiveSecret,
		deviceHash: joinerHash,
		pathValues: map[string]string{"code": strings.ToLower(code)},
	})
	if st != http.StatusOK {
		t.Fatalf("JoinGroup status = %d, body = %s", st, joinRaw)
	}
	if strings.Contains(string(joinRaw), creatorHash) || strings.Contains(string(joinRaw), joinerHash) {
		t.Fatalf("PRIVACY VIOLATION: JoinGroup leaked device_hash: %s", joinRaw)
	}

	var joined GroupSessionDto
	if err := json.Unmarshal(joinRaw, &joined); err != nil {
		t.Fatalf("unmarshal JoinGroup: %v", err)
	}
	wantJoinerMemberID := expectedDerivedMemberID(code, joinerHash)
	if joined.SelfMemberID != wantJoinerMemberID || len(joined.Members) != 2 {
		t.Fatalf("unexpected JoinGroup session: %+v", joined)
	}

	// Verify GET /live/groups/{code} from creator's perspective: creator has isSelf=true, joiner has isSelf=false, deterministic colors.
	st, getRaw := invokeLiveHandler(t, app, handler.GetGroup, liveCallOptions{
		method:     http.MethodGet,
		target:     "/live/groups/" + code,
		secret:     testLiveSecret,
		deviceHash: creatorHash,
		pathValues: map[string]string{"code": code},
	})
	if st != http.StatusOK {
		t.Fatalf("GetGroup status = %d, body = %s", st, getRaw)
	}
	if strings.Contains(string(getRaw), creatorHash) || strings.Contains(string(getRaw), joinerHash) {
		t.Fatalf("PRIVACY VIOLATION: GetGroup leaked device_hash: %s", getRaw)
	}

	var fetched GroupSessionDto
	if err := json.Unmarshal(getRaw, &fetched); err != nil {
		t.Fatalf("unmarshal GetGroup: %v", err)
	}
	if len(fetched.Members) != 2 {
		t.Fatalf("GetGroup members = %d, want 2", len(fetched.Members))
	}
	for _, m := range fetched.Members {
		if !slices.Contains(expectedGroupPalette, m.ColorHex) {
			t.Fatalf("member %s colorHex %q not in palette", m.MemberID, m.ColorHex)
		}
		if m.MemberID == wantCreatorMemberID && !m.IsSelf {
			t.Fatalf("expected creator isSelf=true in GetGroup")
		}
		if m.MemberID == wantJoinerMemberID {
			if m.IsSelf {
				t.Fatalf("expected joiner isSelf=false when queried by creator")
			}
			if m.DisplayName != "Diana" {
				t.Fatalf("expected sanitized displayName Diana, got %q", m.DisplayName)
			}
		}
	}

	// 3. Connect SSE subscribers:
	// - subGroup: subscribed via HTTP Stream with ?groupCode={code}
	// - subNoGroup: subscribed on the EXACT same trail & coords WITHOUT groupCode (must NEVER get group coords!)
	// - subOtherGroup: subscribed with a DIFFERENT groupCode (must NEVER get group coords!)
	subNoGroup, unsubNoGroup := hub.Subscribe(45.4080, 25.5420, true, "trail-bucegi", "stranger-device")
	defer unsubNoGroup()
	subOtherGroup, unsubOtherGroup := hub.SubscribeWithGroup(45.4080, 25.5420, true, "trail-bucegi", "other-group-dev", "WWWW88")
	defer unsubOtherGroup()

	hub.SetKeepaliveInterval(5 * time.Second)
	streamCtx, cancelStream := context.WithCancel(context.Background())
	defer cancelStream()
	streamReq := httptest.NewRequest(
		http.MethodGet,
		"/live/stream?lat=45.4080&lon=25.5420&trailId=trail-bucegi&groupCode="+strings.ToLower(code),
		nil,
	).WithContext(streamCtx)
	streamReq.Header.Set("X-Internal-Secret", testLiveSecret)
	streamReq.Header.Set("X-Device-Hash", creatorHash)
	streamRec := httptest.NewRecorder()
	streamEv := &core.RequestEvent{App: app}
	streamEv.Request = streamReq
	streamEv.Response = streamRec

	streamDone := make(chan error, 1)
	go func() {
		streamDone <- handler.Stream(streamEv)
	}()

	// Wait briefly for Stream goroutine to register subscriber on hub.
	deadline := time.Now().Add(500 * time.Millisecond)
	for hub.SubscriberCount() < 3 && time.Now().Before(deadline) {
		time.Sleep(5 * time.Millisecond)
	}
	if hub.SubscriberCount() != 3 {
		t.Fatalf("expected 3 active SSE subscribers, got %d", hub.SubscriberCount())
	}

	// Also register a direct channel subscriber for deterministic frame inspection.
	subGroupDirect, unsubGroupDirect := hub.SubscribeWithGroup(45.4080, 25.5420, true, "trail-bucegi", creatorHash, code)
	defer unsubGroupDirect()

	// 4. Joiner calls POST /live/groups/{code}/ping at t0 + 5m:
	// Updates all telemetry fields, refreshes group expires_at to curTime + 12h, and broadcasts group_member_update (isSelf: false).
	curTime = t0.Add(5 * time.Minute)
	pingBody := `{"lat":45.409123,"lon":25.543456,"ele":2042.5,"accuracy":5.5,"heading":135.0,"speed":1.25,"alongTrackM":640.5,"inNavigation":true}`
	st, pingRaw := invokeLiveHandler(t, app, handler.PingGroup, liveCallOptions{
		method:     http.MethodPost,
		target:     "/live/groups/" + code + "/ping",
		body:       pingBody,
		secret:     testLiveSecret,
		deviceHash: joinerHash,
		pathValues: map[string]string{"code": code},
	})
	if st != http.StatusOK {
		t.Fatalf("PingGroup status = %d, body = %s", st, pingRaw)
	}
	if strings.Contains(string(pingRaw), creatorHash) || strings.Contains(string(pingRaw), joinerHash) {
		t.Fatalf("PRIVACY VIOLATION: PingGroup leaked device_hash: %s", pingRaw)
	}

	var pingSession GroupSessionDto
	if err := json.Unmarshal(pingRaw, &pingSession); err != nil {
		t.Fatalf("unmarshal PingGroup: %v", err)
	}
	refreshedExp, err := time.Parse(time.RFC3339, pingSession.ExpiresAt)
	if err != nil || !refreshedExp.Equal(curTime.Add(12*time.Hour)) {
		t.Fatalf("expected PingGroup to refresh expiresAt to %v, got %q", curTime.Add(12*time.Hour), pingSession.ExpiresAt)
	}

	// Verify lazy 1h DB write reduction: at +5m (4m after JoinGroup at +1m, remaining 11h56m >= 11h threshold),
	// PingGroup leaves SQLite untouched (`t0 + 1m + 12h`), while RAM session already reports `curTime + 12h`.
	groupRecAfterPing, err := app.FindFirstRecordByData("trail_groups", "code", code)
	if err != nil {
		t.Fatal(err)
	}
	wantLazyDBExp := t0.Add(1*time.Minute + 12*time.Hour)
	if !groupRecAfterPing.GetDateTime("expires_at").Time().Equal(wantLazyDBExp) {
		t.Fatalf("expected lazy DB trail_groups.expires_at to stay %v within 1h window, got %v", wantLazyDBExp, groupRecAfterPing.GetDateTime("expires_at").Time())
	}

	// Verify SSE frame on subGroupDirect: exact wire keys & isSelf == false & no device_hash.
	var sseUpdateFrame string
	select {
	case rawUpdate := <-subGroupDirect.Ch:
		sseUpdateFrame = string(rawUpdate)
	default:
		t.Fatal("expected group SSE subscriber to receive group_member_update")
	}
	if !strings.HasPrefix(sseUpdateFrame, "id: ") || !strings.Contains(sseUpdateFrame, "\nevent: group_member_update\ndata: ") {
		t.Fatalf("unexpected SSE frame prefix: %q", sseUpdateFrame)
	}
	if strings.Contains(sseUpdateFrame, joinerHash) || strings.Contains(sseUpdateFrame, "device_hash") || strings.Contains(sseUpdateFrame, "deviceHash") {
		t.Fatalf("PRIVACY VIOLATION in SSE frame: %s", sseUpdateFrame)
	}

	_, dataPart, _ := strings.Cut(sseUpdateFrame, "\ndata: ")
	dataJSON := strings.TrimSpace(dataPart)
	var envelopeMap map[string]any
	if err := json.Unmarshal([]byte(dataJSON), &envelopeMap); err != nil {
		t.Fatalf("unmarshal SSE JSON map: %v", err)
	}
	if envelopeMap["type"] != "group_member_update" || envelopeMap["groupCode"] != code {
		t.Fatalf("unexpected group_member_update envelope metadata: %s", dataJSON)
	}
	rawWireMap, ok := envelopeMap["member"].(map[string]any)
	if !ok {
		t.Fatalf("missing member object in group_member_update envelope: %s", dataJSON)
	}
	requiredKeys := []string{
		"memberId", "displayName", "colorHex",
		"lat", "lon", "ele", "accuracy",
		"heading", "speed", "alongTrackM",
		"inNavigation", "stationary", "isSelf", "updatedAt",
	}
	for _, k := range requiredKeys {
		if _, exists := rawWireMap[k]; !exists {
			t.Fatalf("missing required wire key %q in GroupMemberDto JSON: %s", k, dataJSON)
		}
	}

	var sseWrap struct {
		Member GroupMemberDto `json:"member"`
	}
	if err := json.Unmarshal([]byte(dataJSON), &sseWrap); err != nil {
		t.Fatalf("unmarshal GroupMemberDto: %v", err)
	}
	sseMember := sseWrap.Member
	if sseMember.MemberID != wantJoinerMemberID || sseMember.IsSelf {
		t.Fatalf("SSE GroupMemberDto expected memberId=%s and isSelf=false, got %+v", wantJoinerMemberID, sseMember)
	}
	if sseMember.Lat != 45.409123 || sseMember.Lon != 25.543456 || sseMember.Ele != 2042.5 || sseMember.Accuracy != 5.5 {
		t.Fatalf("SSE GroupMemberDto coords mismatch: %+v", sseMember)
	}
	if sseMember.Heading == nil || *sseMember.Heading != 135.0 ||
		sseMember.Speed == nil || *sseMember.Speed != 1.25 ||
		sseMember.AlongTrackM == nil || *sseMember.AlongTrackM != 640.5 ||
		!sseMember.InNavigation {
		t.Fatalf("SSE GroupMemberDto optional telemetry mismatch: %+v", sseMember)
	}
	if sseMember.UpdatedAt != curTime.Format(time.RFC3339) {
		t.Fatalf("SSE GroupMemberDto updatedAt = %q, want %q", sseMember.UpdatedAt, curTime.Format(time.RFC3339))
	}

	// Verify subscribers WITHOUT matching groupCode NEVER received private group coordinates!
	select {
	case leaked := <-subNoGroup.Ch:
		t.Fatalf("PRIVACY VIOLATION: subscriber without groupCode received frame: %s", string(leaked))
	default:
	}
	select {
	case leaked := <-subOtherGroup.Ch:
		t.Fatalf("PRIVACY VIOLATION: subscriber with different groupCode received frame: %s", string(leaked))
	default:
	}

	// 5. Verify 10-minute active window: at t0 + 12m, creator (last_seen at t0) is >10m old, while joiner (last_seen at t0+5m) is 7m old!
	curTime = t0.Add(12 * time.Minute)
	st, get12mRaw := invokeLiveHandler(t, app, handler.GetGroup, liveCallOptions{
		method:     http.MethodGet,
		target:     "/live/groups/" + code,
		secret:     testLiveSecret,
		deviceHash: joinerHash,
		pathValues: map[string]string{"code": code},
	})
	if st != http.StatusOK {
		t.Fatalf("GetGroup at +12m status = %d", st)
	}
	var session12m GroupSessionDto
	_ = json.Unmarshal(get12mRaw, &session12m)
	if len(session12m.Members) != 1 || session12m.Members[0].MemberID != wantJoinerMemberID || !session12m.Members[0].IsSelf {
		t.Fatalf("expected only active joiner within 10m window, got %+v", session12m.Members)
	}

	// 6. POST /live/groups/{code}/leave deletes caller's member row and broadcasts group_member_left.
	st, leaveRaw := invokeLiveHandler(t, app, handler.LeaveGroup, liveCallOptions{
		method:     http.MethodPost,
		target:     "/live/groups/" + code + "/leave",
		secret:     testLiveSecret,
		deviceHash: joinerHash,
		pathValues: map[string]string{"code": code},
	})
	if st != http.StatusOK {
		t.Fatalf("LeaveGroup status = %d, body = %s", st, leaveRaw)
	}

	select {
	case rawLeft := <-subGroupDirect.Ch:
		leftFrame := string(rawLeft)
		if !strings.HasPrefix(leftFrame, "id: ") || !strings.Contains(leftFrame, "\nevent: group_member_left\ndata: ") {
			t.Fatalf("unexpected leave SSE frame: %q", leftFrame)
		}
		_, leftDataPart, _ := strings.Cut(leftFrame, "\ndata: ")
		leftData := strings.TrimSpace(leftDataPart)
		var leftPayload struct {
			Type      string `json:"type"`
			GroupCode string `json:"groupCode"`
			MemberID  string `json:"memberId"`
		}
		if err := json.Unmarshal([]byte(leftData), &leftPayload); err != nil {
			t.Fatalf("unmarshal group_member_left: %v", err)
		}
		if leftPayload.Type != "group_member_left" || leftPayload.GroupCode != code || leftPayload.MemberID != wantJoinerMemberID {
			t.Fatalf("unexpected group_member_left payload: %+v", leftPayload)
		}
	default:
		t.Fatal("expected group SSE subscriber to receive group_member_left")
	}

	// Confirm joiner was deleted from RAM GroupStore, and 0 rows were written to SQLite trail_group_members.
	if _, exists := handler.memoryStore().GetGroupMember(code, joinerHash); exists {
		t.Fatal("expected joiner entry removed from RAM GroupStore on leave")
	}
	if dbMemberRows, _ := app.CountRecords("trail_group_members"); dbMemberRows != 0 {
		t.Fatalf("expected 0 SQLite trail_group_members rows on RAM hot path, got %d", dbMemberRows)
	}

	// Advance past 1h threshold (t0 + 1h05m) and verify ?ack=1 compact response + lazy SQLite expires_at refresh!
	curTime = t0.Add(65 * time.Minute)
	stAck, rawAck := invokeLiveHandler(t, app, handler.PingGroup, liveCallOptions{
		method:     http.MethodPost,
		target:     "/live/groups/" + code + "/ping?ack=1",
		body:       `{"lat":45.412,"lon":25.512,"accuracy":5,"stationary":true}`,
		secret:     testLiveSecret,
		deviceHash: creatorHash,
		pathValues: map[string]string{"code": code},
	})
	if stAck != http.StatusOK {
		t.Fatalf("PingGroup ?ack=1 status = %d: %s", stAck, rawAck)
	}
	var ackMap map[string]any
	if err := json.Unmarshal(rawAck, &ackMap); err != nil {
		t.Fatal(err)
	}
	if ackMap["ok"] != true || ackMap["code"] != code || ackMap["selfMemberId"] != deriveGroupMemberID(code, creatorHash) {
		t.Fatalf("unexpected ?ack=1 payload: %s", rawAck)
	}
	groupRecAfter1h, _ := app.FindFirstRecordByData("trail_groups", "code", code)
	if !groupRecAfter1h.GetDateTime("expires_at").Time().Equal(curTime.Add(12 * time.Hour)) {
		t.Fatalf("expected lazy DB expires_at refresh after >1h elapsed, got %v", groupRecAfter1h.GetDateTime("expires_at").Time())
	}

	// Close HTTP stream and confirm HTTP Stream output received both SSE events too!
	time.Sleep(15 * time.Millisecond)
	cancelStream()
	if err := <-streamDone; err != nil {
		t.Fatalf("HTTP Stream returned error: %v", err)
	}
	httpStreamBody := streamRec.Body.String()
	if !strings.Contains(httpStreamBody, "event: group_member_update\n") || !strings.Contains(httpStreamBody, "event: group_member_left\n") {
		t.Fatalf("expected HTTP /live/stream?groupCode=%s to stream both update and left events, got %q", code, httpStreamBody)
	}
}

func TestTrailLiveGroupsGarbageCollection(t *testing.T) {
	app := newRemoteRealSchemaApp(t)
	t.Setenv("POCKETBASE_PROXY_SECRET", testLiveSecret)

	hub := live.NewTrailLiveHub()
	handler := NewTrailLiveHandler(hub)

	t0 := time.Date(2026, 11, 18, 8, 0, 0, 0, time.UTC)
	curTime := t0
	handler.Now = func() time.Time { return curTime }

	// Group A created at t0 (expires at t0 + 12h).
	st, rawA := invokeLiveHandler(t, app, handler.CreateGroup, liveCallOptions{
		method:     http.MethodPost,
		target:     "/live/groups",
		body:       `{"trailId":"trail-a","displayName":"HostA","lat":45.40,"lon":25.50}`,
		secret:     testLiveSecret,
		deviceHash: "dev-host-a",
	})
	if st != http.StatusOK {
		t.Fatalf("CreateGroup A status = %d: %s", st, rawA)
	}
	var groupA GroupSessionDto
	_ = json.Unmarshal(rawA, &groupA)

	// Member A2 joins Group A at t0 + 1h50m.
	curTime = t0.Add(110 * time.Minute)
	st, _ = invokeLiveHandler(t, app, handler.JoinGroup, liveCallOptions{
		method:     http.MethodPost,
		target:     "/live/groups/" + groupA.Code + "/join",
		body:       `{"displayName":"FreshA2"}`,
		secret:     testLiveSecret,
		deviceHash: "dev-fresh-a2",
		pathValues: map[string]string{"code": groupA.Code},
	})
	if st != http.StatusOK {
		t.Fatalf("JoinGroup A2 status = %d", st)
	}

	// At t0 + 2h05m:
	// - dev-host-a has last_seen = t0 (< now - 2h) -> must be cleaned by GC!
	// - dev-fresh-a2 has last_seen = t0 + 1h50m (>= now - 2h, only 15m old) -> must survive GC!
	// - Group A expires_at is t0 + 13h50m (>= now) -> must survive GC!
	curTime = t0.Add(125 * time.Minute)
	if err := RunTrailLiveGC(app, hub, curTime); err != nil {
		t.Fatalf("RunTrailLiveGC at +2h05m: %v", err)
	}

	if handler.memoryStore().GroupMemberCount(groupA.Code) != 1 {
		t.Fatalf("expected 1 member in RAM GroupStore after 2h GC, got %d", handler.memoryStore().GroupMemberCount(groupA.Code))
	}
	if _, ok := handler.memoryStore().GetGroupMember(groupA.Code, "dev-fresh-a2"); !ok {
		t.Fatal("expected dev-fresh-a2 to survive 2h member GC in RAM GroupStore")
	}

	// Create Group B at t0 + 13h so it is fresh while Group A expires (t0 + 13h50m < t0 + 15h).
	curTime = t0.Add(13 * time.Hour)
	st, rawB := invokeLiveHandler(t, app, handler.CreateGroup, liveCallOptions{
		method:     http.MethodPost,
		target:     "/live/groups",
		body:       `{"trailId":"trail-b","displayName":"HostB","lat":45.50,"lon":25.60}`,
		secret:     testLiveSecret,
		deviceHash: "dev-host-b",
	})
	if st != http.StatusOK {
		t.Fatalf("CreateGroup B status = %d", st)
	}
	var groupB GroupSessionDto
	_ = json.Unmarshal(rawB, &groupB)

	// Keep HostB fresh at t0 + 14h30m, then run GC at t0 + 15h:
	// Group A (expires_at = t0 + 13h50m < t0 + 15h) must be purged, while Group B survives!
	curTime = t0.Add(14*time.Hour + 30*time.Minute)
	_, _ = invokeLiveHandler(t, app, handler.PingGroup, liveCallOptions{
		method:     http.MethodPost,
		target:     "/live/groups/" + groupB.Code + "/ping",
		body:       `{"lat":45.51,"lon":25.61,"accuracy":8}`,
		secret:     testLiveSecret,
		deviceHash: "dev-host-b",
		pathValues: map[string]string{"code": groupB.Code},
	})

	curTime = t0.Add(15 * time.Hour)
	if err := RunTrailLiveGC(app, hub, curTime); err != nil {
		t.Fatalf("RunTrailLiveGC at +15h: %v", err)
	}

	if _, err := app.FindFirstRecordByData("trail_groups", "code", groupA.Code); err == nil {
		t.Fatalf("expected expired Group A (%s) to be deleted by RunTrailLiveGC", groupA.Code)
	}
	if _, err := app.FindFirstRecordByData("trail_groups", "code", groupB.Code); err != nil {
		t.Fatalf("expected active Group B (%s) to survive RunTrailLiveGC: %v", groupB.Code, err)
	}
}

func TestTrailLiveGroupsRegisteredRouterAndZeroOptionalMetrics(t *testing.T) {
	app := newRemoteRealSchemaApp(t)
	t.Setenv("POCKETBASE_PROXY_SECRET", testLiveSecret)

	hub := live.NewTrailLiveHub()
	r, err := apis.NewRouter(app)
	if err != nil {
		t.Fatalf("NewRouter: %v", err)
	}
	RegisterTrailLiveRoutes(&core.ServeEvent{App: app, Router: r}, hub)
	mux, err := r.BuildMux()
	if err != nil {
		t.Fatalf("BuildMux: %v", err)
	}

	doReq := func(method, path, body, devHash string) (int, []byte) {
		var rdr *strings.Reader
		if body != "" {
			rdr = strings.NewReader(body)
		} else {
			rdr = strings.NewReader("")
		}
		req := httptest.NewRequest(method, path, rdr)
		if body != "" {
			req.Header.Set("Content-Type", "application/json")
		}
		req.Header.Set("X-Internal-Secret", testLiveSecret)
		if devHash != "" {
			req.Header.Set("X-Device-Hash", devHash)
		}
		rec := httptest.NewRecorder()
		mux.ServeHTTP(rec, req)
		return rec.Code, rec.Body.Bytes()
	}

	// 1. POST /live/groups via real HTTP mux (without optional metrics -> heading/speed/alongTrackM must be null).
	st, createRaw := doReq(http.MethodPost, "/live/groups", `{"trailId":"trail-mux","displayName":"Radu"}`, "dev-mux-1")
	if st != http.StatusOK {
		t.Fatalf("mux POST /live/groups status = %d: %s", st, createRaw)
	}
	var session GroupSessionDto
	if err := json.Unmarshal(createRaw, &session); err != nil {
		t.Fatal(err)
	}
	if len(session.Members) != 1 ||
		session.Members[0].Heading != nil ||
		session.Members[0].Speed != nil ||
		session.Members[0].AlongTrackM != nil {
		t.Fatalf("expected nil optional metrics on initial group create, got %+v", session.Members[0])
	}

	// 2. POST /live/groups/{code}/ping with exact 0.0 heading (North), 0.0 speed, 0.0 alongTrackM -> must serialize as 0, not null!
	st, pingRaw := doReq(
		http.MethodPost,
		"/live/groups/"+session.Code+"/ping",
		`{"lat":45.44,"lon":25.55,"ele":1400,"accuracy":4.2,"heading":0,"speed":0,"alongTrackM":0,"inNavigation":true}`,
		"dev-mux-1",
	)
	if st != http.StatusOK {
		t.Fatalf("mux POST /live/groups/%s/ping status = %d: %s", session.Code, st, pingRaw)
	}
	if err := json.Unmarshal(pingRaw, &session); err != nil {
		t.Fatal(err)
	}
	m := session.Members[0]
	if m.Heading == nil || *m.Heading != 0 || m.Speed == nil || *m.Speed != 0 || m.AlongTrackM == nil || *m.AlongTrackM != 0 {
		t.Fatalf("expected 0.0 optional metrics to be preserved as non-nil 0.0, got %+v", m)
	}

	// 3. POST /live/groups/{code}/join -> GET /live/groups/{code} -> POST /live/groups/{code}/leave via real HTTP mux.
	st, _ = doReq(http.MethodPost, "/live/groups/"+session.Code+"/join", `{"displayName":"Ioana"}`, "dev-mux-2")
	if st != http.StatusOK {
		t.Fatalf("mux join status = %d", st)
	}
	st, getRaw := doReq(http.MethodGet, "/live/groups/"+session.Code, "", "dev-mux-2")
	if st != http.StatusOK {
		t.Fatalf("mux get status = %d", st)
	}
	_ = json.Unmarshal(getRaw, &session)
	if len(session.Members) != 2 {
		t.Fatalf("mux expected 2 members, got %d", len(session.Members))
	}

	st, _ = doReq(http.MethodPost, "/live/groups/"+session.Code+"/leave", "", "dev-mux-2")
	if st != http.StatusOK {
		t.Fatalf("mux leave status = %d", st)
	}
	st, getAfterLeave := doReq(http.MethodGet, "/live/groups/"+session.Code, "", "dev-mux-1")
	if st != http.StatusOK {
		t.Fatalf("mux get after leave status = %d", st)
	}
	_ = json.Unmarshal(getAfterLeave, &session)
	if len(session.Members) != 1 {
		t.Fatalf("mux expected 1 member after leave, got %d", len(session.Members))
	}
}

func TestTrailLiveGroupsPrivacyNonMemberLegacy6CharAndSSEAuth(t *testing.T) {
	app := newRemoteRealSchemaApp(t)
	t.Setenv("POCKETBASE_PROXY_SECRET", testLiveSecret)

	hub := live.NewTrailLiveHub()
	handler := NewTrailLiveHandler(hub)
	t0 := time.Date(2026, 11, 19, 10, 0, 0, 0, time.UTC)
	handler.Now = func() time.Time { return t0 }

	creatorHash := "member-creator-hash"
	joinerHash := "member-joiner-hash"
	strangerHash := "stranger-nonmember-hash"

	// Create new group -> 8-char code.
	st, raw := invokeLiveHandler(t, app, handler.CreateGroup, liveCallOptions{
		method:     http.MethodPost,
		target:     "/live/groups",
		body:       `{"trailId":"trail-fagaras","displayName":"SecretCreator","lat":45.6,"lon":24.7}`,
		secret:     testLiveSecret,
		deviceHash: creatorHash,
	})
	if st != http.StatusOK {
		t.Fatalf("CreateGroup = %d: %s", st, raw)
	}
	var created GroupSessionDto
	_ = json.Unmarshal(raw, &created)
	if len(created.Code) != 8 {
		t.Fatalf("new group code len = %d (%q), want 8", len(created.Code), created.Code)
	}

	// Join second member.
	st, _ = invokeLiveHandler(t, app, handler.JoinGroup, liveCallOptions{
		method:     http.MethodPost,
		target:     "/live/groups/" + created.Code + "/join",
		body:       `{"displayName":"SecretJoiner","lat":45.61,"lon":24.71}`,
		secret:     testLiveSecret,
		deviceHash: joinerHash,
		pathValues: map[string]string{"code": created.Code},
	})
	if st != http.StatusOK {
		t.Fatalf("JoinGroup = %d", st)
	}

	// Non-member GET /live/groups/{code} returns ONLY {"code", "member_count"} (no member list/names/coords).
	for _, caller := range []string{strangerHash, ""} {
		st, nonMemRaw := invokeLiveHandler(t, app, handler.GetGroup, liveCallOptions{
			method:     http.MethodGet,
			target:     "/live/groups/" + created.Code,
			secret:     testLiveSecret,
			deviceHash: caller,
			pathValues: map[string]string{"code": created.Code},
		})
		if st != http.StatusOK {
			t.Fatalf("non-member (%q) GetGroup = %d: %s", caller, st, nonMemRaw)
		}
		var m map[string]any
		if err := json.Unmarshal(nonMemRaw, &m); err != nil {
			t.Fatalf("unmarshal non-member GetGroup: %v", err)
		}
		if len(m) != 2 || m["code"] != created.Code || m["member_count"] != float64(2) {
			t.Fatalf("non-member (%q) GetGroup body = %s, want only {code:%q, member_count:2}", caller, nonMemRaw, created.Code)
		}
		if strings.Contains(string(nonMemRaw), "SecretCreator") || strings.Contains(string(nonMemRaw), "SecretJoiner") {
			t.Fatalf("non-member GetGroup leaked member names: %s", nonMemRaw)
		}
	}

	// Member GET /live/groups/{code} gets full session with members.
	st, memRaw := invokeLiveHandler(t, app, handler.GetGroup, liveCallOptions{
		method:     http.MethodGet,
		target:     "/live/groups/" + created.Code,
		secret:     testLiveSecret,
		deviceHash: creatorHash,
		pathValues: map[string]string{"code": created.Code},
	})
	if st != http.StatusOK {
		t.Fatalf("member GetGroup = %d: %s", st, memRaw)
	}
	var full GroupSessionDto
	_ = json.Unmarshal(memRaw, &full)
	if len(full.Members) != 2 {
		t.Fatalf("member GetGroup members = %d, want 2", len(full.Members))
	}

	// Group SSE subscription for non-member or missing device hash -> 403.
	for _, tc := range []struct {
		name string
		hash string
		code string
	}{
		{"stranger", strangerHash, created.Code},
		{"anonymous", "", created.Code},
		{"unknown group", creatorHash, "ZZZZ9999"},
	} {
		req := httptest.NewRequest(http.MethodGet, "/live/stream?groupCode="+tc.code, nil)
		req.Header.Set("X-Internal-Secret", testLiveSecret)
		if tc.hash != "" {
			req.Header.Set("X-Device-Hash", tc.hash)
		}
		rec := httptest.NewRecorder()
		ev := &core.RequestEvent{App: app}
		ev.Request = req
		ev.Response = rec
		err := handler.Stream(ev)
		if err == nil {
			t.Fatalf("Stream (%s) returned nil error, want 403", tc.name)
		}
		if !strings.Contains(err.Error(), "403") && rec.Code != http.StatusForbidden {
			// PocketBase ForbiddenError wraps status 403 inside *router.ApiError.
			if errStr := err.Error(); !strings.Contains(strings.ToLower(errStr), "member") && !strings.Contains(strings.ToLower(errStr), "device") {
				t.Fatalf("Stream (%s) unexpected error: %v", tc.name, err)
			}
		}
	}

	// Legacy 6-char group code continues to work for creation, lookup, and join.
	st, legacyRaw := invokeLiveHandler(t, app, handler.CreateGroup, liveCallOptions{
		method:     http.MethodPost,
		target:     "/live/groups",
		body:       `{"preferredCode":"ABC234","displayName":"LegacyHost","lat":45.5,"lon":25.5}`,
		secret:     testLiveSecret,
		deviceHash: creatorHash,
	})
	if st != http.StatusOK {
		t.Fatalf("legacy 6-char CreateGroup = %d: %s", st, legacyRaw)
	}
	st, legacyGet := invokeLiveHandler(t, app, handler.GetGroup, liveCallOptions{
		method:     http.MethodGet,
		target:     "/live/groups/ABC234",
		secret:     testLiveSecret,
		deviceHash: creatorHash,
		pathValues: map[string]string{"code": "ABC234"},
	})
	if st != http.StatusOK || !strings.Contains(string(legacyGet), "LegacyHost") {
		t.Fatalf("legacy 6-char GetGroup = %d: %s", st, legacyGet)
	}
}

func TestTrailLiveGroupsFailedLookupRateLimit(t *testing.T) {
	app := newRemoteRealSchemaApp(t)
	t.Setenv("POCKETBASE_PROXY_SECRET", testLiveSecret)

	hub := live.NewTrailLiveHub()
	handler := NewTrailLiveHandler(hub)
	now := time.Date(2026, 11, 19, 12, 0, 0, 0, time.UTC)
	handler.Now = func() time.Time { return now }

	// Seed a real active group.
	st, raw := invokeLiveHandler(t, app, handler.CreateGroup, liveCallOptions{
		method:     http.MethodPost,
		target:     "/live/groups",
		body:       `{"displayName":"Host","lat":45.5,"lon":25.5}`,
		secret:     testLiveSecret,
		deviceHash: "host-dev",
	})
	if st != http.StatusOK {
		t.Fatalf("CreateGroup = %d", st)
	}
	var grp GroupSessionDto
	_ = json.Unmarshal(raw, &grp)

	callGet := func(code, devHash, remoteAddr string) (int, http.Header) {
		req := httptest.NewRequest(http.MethodGet, "/live/groups/"+code, nil)
		req.Header.Set("X-Internal-Secret", testLiveSecret)
		if devHash != "" {
			req.Header.Set("X-Device-Hash", devHash)
		}
		req.RemoteAddr = remoteAddr
		req.SetPathValue("code", code)
		rec := httptest.NewRecorder()
		ev := &core.RequestEvent{App: app}
		ev.Request = req
		ev.Response = rec
		if err := handler.GetGroup(ev); err != nil {
			// Return ApiError status if returned directly
			if strings.Contains(err.Error(), "not found") || strings.Contains(err.Error(), "expired") {
				return http.StatusNotFound, rec.Header()
			}
			if strings.Contains(err.Error(), "Invalid") {
				return http.StatusBadRequest, rec.Header()
			}
			return http.StatusInternalServerError, rec.Header()
		}
		return rec.Code, rec.Header()
	}

	// 1. Successful lookups never consume the failed-lookup limiter (20x 200 OK).
	for i := 0; i < 20; i++ {
		code, _ := callGet(grp.Code, "host-dev", "198.51.100.1:12345")
		if code != http.StatusOK {
			t.Fatalf("successful lookup #%d = %d, want 200", i+1, code)
		}
	}

	// 2. Per-IP limiter (carrier NAT friendly): 50 failed lookups from same IP with different device hashes -> 404; 51st -> 429.
	for i := 0; i < 50; i++ {
		code, _ := callGet("ZZZZ9999", "rotating-dev-"+strconv.Itoa(i), "203.0.113.10:4000")
		if code != http.StatusNotFound {
			t.Fatalf("per-IP failure #%d = %d, want 404", i+1, code)
		}
	}
	code11, hdr11 := callGet(grp.Code, "brand-new-dev", "203.0.113.10:4001")
	if code11 != http.StatusTooManyRequests {
		t.Fatalf("51st lookup from blocked IP = %d, want 429", code11)
	}
	if hdr11.Get("Retry-After") == "" {
		t.Fatal("expected Retry-After header on 429")
	}

	// 3. Per-device limiter: 10 failed lookups with same device hash from 10 different IPs -> 404; 11th -> 429.
	for i := 0; i < 10; i++ {
		ip := "192.0.2." + string(rune('1'+i)) + ":5000"
		code, _ := callGet("ZZZZ8888", "brute-force-dev", ip)
		if code != http.StatusNotFound {
			t.Fatalf("per-device failure #%d = %d, want 404", i+1, code)
		}
	}
	codeDev11, _ := callGet(grp.Code, "brute-force-dev", "192.0.2.99:5000")
	if codeDev11 != http.StatusTooManyRequests {
		t.Fatalf("11th lookup from blocked device = %d, want 429", codeDev11)
	}

	// 4. After 10m01s window expires, lookups succeed again.
	now = now.Add(10*time.Minute + time.Second)
	codeAfter, _ := callGet(grp.Code, "brute-force-dev", "203.0.113.10:4002")
	if codeAfter != http.StatusOK {
		t.Fatalf("lookup after 10m expiry = %d, want 200", codeAfter)
	}
}

func TestTrailLiveGroupsLookupLimiterProxyIsolationAndMemberBypass(t *testing.T) {
	app := newRemoteRealSchemaApp(t)
	t.Setenv("POCKETBASE_PROXY_SECRET", testLiveSecret)

	hub := live.NewTrailLiveHub()
	handler := NewTrailLiveHandler(hub)
	now := time.Date(2026, 11, 19, 13, 0, 0, 0, time.UTC)
	handler.Now = func() time.Time { return now }

	memberHash := "existing-member-dev"
	st, raw := invokeLiveHandler(t, app, handler.CreateGroup, liveCallOptions{
		method:     http.MethodPost,
		target:     "/live/groups",
		body:       `{"displayName":"Elena","lat":45.5,"lon":25.5}`,
		secret:     testLiveSecret,
		deviceHash: memberHash,
	})
	if st != http.StatusOK {
		t.Fatalf("CreateGroup = %d: %s", st, raw)
	}
	var grp GroupSessionDto
	_ = json.Unmarshal(raw, &grp)

	callGetWithXFF := func(code, devHash, remoteAddr, xff string) (int, []byte) {
		req := httptest.NewRequest(http.MethodGet, "/live/groups/"+code, nil)
		req.Header.Set("X-Internal-Secret", testLiveSecret)
		if devHash != "" {
			req.Header.Set("X-Device-Hash", devHash)
		}
		if xff != "" {
			req.Header.Set("X-Forwarded-For", xff)
		}
		req.RemoteAddr = remoteAddr
		req.SetPathValue("code", code)
		rec := httptest.NewRecorder()
		ev := &core.RequestEvent{App: app}
		ev.Request = req
		ev.Response = rec
		if err := handler.GetGroup(ev); err != nil {
			if strings.Contains(err.Error(), "not found") || strings.Contains(err.Error(), "expired") {
				return http.StatusNotFound, []byte(err.Error())
			}
			if strings.Contains(err.Error(), "Invalid") {
				return http.StatusBadRequest, []byte(err.Error())
			}
			return http.StatusInternalServerError, []byte(err.Error())
		}
		return rec.Code, rec.Body.Bytes()
	}

	// (a) Behind proxy (loopback 127.0.0.1, no TrustedProxy configured):
	// 20 failed lookups from device A must NOT block device B nor a member of an existing group!
	for i := 0; i < 20; i++ {
		code, _ := callGetWithXFF("ZZZZ9999", "device-a", "127.0.0.1:41000", "")
		if i < 10 && code != http.StatusNotFound {
			t.Fatalf("device-a loopback fail #%d = %d, want 404", i+1, code)
		}
		if i >= 10 && code != http.StatusTooManyRequests {
			t.Fatalf("device-a loopback fail #%d = %d, want 429", i+1, code)
		}
	}
	if codeB, bodyB := callGetWithXFF(grp.Code, "device-b", "127.0.0.1:41001", ""); codeB != http.StatusOK {
		t.Fatalf("device-b behind same loopback proxy = %d (%s), want 200 (must not be blocked by device-a)", codeB, bodyB)
	}
	if codeMem, bodyMem := callGetWithXFF(grp.Code, memberHash, "127.0.0.1:41002", ""); codeMem != http.StatusOK || !strings.Contains(string(bodyMem), "Elena") {
		t.Fatalf("member behind same loopback proxy = %d (%s), want 200 with member data", codeMem, bodyMem)
	}

	// Same isolation for Docker private bridge proxy IP (172.18.0.3, no XFF).
	for i := 0; i < 20; i++ {
		code, _ := callGetWithXFF("ZZZZ8888", "device-docker-a", "172.18.0.3:50000", "")
		if i < 10 && code != http.StatusNotFound {
			t.Fatalf("device-docker-a fail #%d = %d, want 404", i+1, code)
		}
		if i >= 10 && code != http.StatusTooManyRequests {
			t.Fatalf("device-docker-a fail #%d = %d, want 429", i+1, code)
		}
	}
	if codeB, bodyB := callGetWithXFF(grp.Code, "device-docker-b", "172.18.0.3:50001", ""); codeB != http.StatusOK {
		t.Fatalf("device-docker-b behind same docker proxy = %d (%s), want 200", codeB, bodyB)
	}

	// (b) With TrustedProxy configured (X-Forwarded-For, UseLeftmostIP=false):
	// Real client IP from rightmost XFF is enforced for non-members, does not affect other IPs,
	// and NEVER blocks an existing group member (even from the blocked IP or after own failed lookups).
	app.Settings().TrustedProxy.Headers = []string{"X-Forwarded-For"}
	app.Settings().TrustedProxy.UseLeftmostIP = false

	for i := 0; i < 20; i++ {
		// Spoofed leftmost IP rotates, rightmost (Caddy-added) IP stays 203.0.113.50.
		xff := "198.51.100." + string(rune('1'+(i%9))) + ", 203.0.113.50"
		code, _ := callGetWithXFF("ZZZZ7777", "xff-attacker-a", "127.0.0.1:42000", xff)
		if i < 10 && code != http.StatusNotFound {
			t.Fatalf("xff attacker fail #%d = %d, want 404", i+1, code)
		}
		if i >= 10 && code != http.StatusTooManyRequests {
			t.Fatalf("xff attacker fail #%d = %d, want 429", i+1, code)
		}
	}
	// Different real client IP through same Caddy loopback is NOT blocked.
	if codeOther, bodyOther := callGetWithXFF(grp.Code, "xff-clean-dev", "127.0.0.1:42001", "203.0.113.60"); codeOther != http.StatusOK {
		t.Fatalf("clean client IP behind Caddy = %d (%s), want 200", codeOther, bodyOther)
	}
	// Drive the real client IP 203.0.113.50 to the per-IP threshold (50) with rotating device hashes.
	for i := 0; i < 40; i++ {
		callGetWithXFF("ZZZZ7777", "xff-rot-"+strconv.Itoa(i), "127.0.0.1:42010", "203.0.113.50")
	}
	// Non-member rotating device hash from the SAME blocked real client IP 203.0.113.50 IS blocked.
	if codeRot, _ := callGetWithXFF(grp.Code, "xff-rotated-dev", "127.0.0.1:42002", "203.0.113.50"); codeRot != http.StatusTooManyRequests {
		t.Fatalf("non-member from blocked real IP = %d, want 429", codeRot)
	}
	// Existing member from the SAME blocked real client IP 203.0.113.50 is NEVER blocked.
	if codeMemSameIP, bodyMemSameIP := callGetWithXFF(grp.Code, memberHash, "127.0.0.1:42003", "203.0.113.50"); codeMemSameIP != http.StatusOK || !strings.Contains(string(bodyMemSameIP), "Elena") {
		t.Fatalf("member from blocked real IP = %d (%s), want 200 with member data", codeMemSameIP, bodyMemSameIP)
	}
	// Even if member itself makes 20 failed lookups on bogus codes, member is STILL never limited on its own group.
	for i := 0; i < 20; i++ {
		callGetWithXFF("ZZZZ6666", memberHash, "127.0.0.1:42004", "203.0.113.70")
	}
	if codeMemSelf, bodyMemSelf := callGetWithXFF(grp.Code, memberHash, "127.0.0.1:42005", "203.0.113.70"); codeMemSelf != http.StatusOK || !strings.Contains(string(bodyMemSelf), "Elena") {
		t.Fatalf("member on own group after own failed lookups = %d (%s), want 200", codeMemSelf, bodyMemSelf)
	}
}

func TestTrailLiveGroupsPreferredCodeConflictAndLengths(t *testing.T) {
	app := newRemoteRealSchemaApp(t)
	t.Setenv("POCKETBASE_PROXY_SECRET", testLiveSecret)

	hub := live.NewTrailLiveHub()
	handler := NewTrailLiveHandler(hub)
	now := time.Date(2026, 11, 19, 14, 0, 0, 0, time.UTC)
	handler.Now = func() time.Time { return now }

	// Reject invalid lengths (5, 7, 9) and ambiguous chars (0, O, 1, I).
	for _, bad := range []string{"ABCDE", "ABCDEFG", "ABCDEFGHJ", "ABCD01OI"} {
		st, _ := invokeLiveHandler(t, app, handler.CreateGroup, liveCallOptions{
			method:     http.MethodPost,
			target:     "/live/groups",
			body:       `{"preferredCode":"` + bad + `","displayName":"Host"}`,
			secret:     testLiveSecret,
			deviceHash: "dev-len-check",
		})
		if st != http.StatusBadRequest {
			t.Fatalf("CreateGroup(preferredCode=%q) = %d, want 400", bad, st)
		}
	}

	// Both 6-char and 8-char preferredCode work for creation; reusing an active code -> 409 {"error":"code_taken"} with NO member data.
	for _, code := range []string{"ABC234", "ABCD2345"} {
		st, createRaw := invokeLiveHandler(t, app, handler.CreateGroup, liveCallOptions{
			method:     http.MethodPost,
			target:     "/live/groups",
			body:       `{"trailId":"trail-bucegi","preferredCode":"` + strings.ToLower(code) + `","displayName":"SecretOwner","lat":45.4,"lon":25.5}`,
			secret:     testLiveSecret,
			deviceHash: "owner-" + code,
		})
		if st != http.StatusOK {
			t.Fatalf("CreateGroup(preferredCode=%q) = %d: %s", code, st, createRaw)
		}

		// Second caller trying to claim the same active preferredCode -> 409 {"error":"code_taken"} and NO member data.
		st2, conflictRaw := invokeLiveHandler(t, app, handler.CreateGroup, liveCallOptions{
			method:     http.MethodPost,
			target:     "/live/groups",
			body:       `{"trailId":"trail-bucegi","preferredCode":"` + code + `","displayName":"Intruder","lat":45.41,"lon":25.51}`,
			secret:     testLiveSecret,
			deviceHash: "intruder-" + code,
		})
		if st2 != http.StatusConflict {
			t.Fatalf("CreateGroup duplicate preferredCode=%q = %d, want 409 (body: %s)", code, st2, conflictRaw)
		}
		var errBody map[string]any
		if err := json.Unmarshal(conflictRaw, &errBody); err != nil {
			t.Fatalf("unmarshal 409 body: %v (%s)", err, conflictRaw)
		}
		if errBody["error"] != "code_taken" || errBody["code"] != "code_taken" {
			t.Fatalf("409 body = %s, want code=code_taken and error=code_taken", conflictRaw)
		}
		for k := range errBody {
			if k != "code" && k != "error" && k != "message" {
				t.Fatalf("409 body leaked unexpected key %q: %s", k, conflictRaw)
			}
		}
		if strings.Contains(string(conflictRaw), "SecretOwner") || strings.Contains(string(conflictRaw), "members") {
			t.Fatalf("409 response leaked member data: %s", conflictRaw)
		}
		// Intruder must NOT have been added to the group.
		if _, added := handler.memoryStore().GetGroupMember(code, "intruder-"+code); added {
			t.Fatalf("intruder was unexpectedly added to group %s on 409 conflict", code)
		}
	}

	// After 12h TTL expiry, preferredCode can be reclaimed cleanly.
	now = now.Add(13 * time.Hour)
	stExp, rawExp := invokeLiveHandler(t, app, handler.CreateGroup, liveCallOptions{
		method:     http.MethodPost,
		target:     "/live/groups",
		body:       `{"trailId":"trail-new","preferredCode":"ABCD2345","displayName":"FreshOwner"}`,
		secret:     testLiveSecret,
		deviceHash: "fresh-owner",
	})
	if stExp != http.StatusOK {
		t.Fatalf("CreateGroup reclaiming expired preferredCode = %d: %s", stExp, rawExp)
	}
}

func TestTrailLiveGroupsJoinAndPingFailedLookupRateLimit(t *testing.T) {
	app := newRemoteRealSchemaApp(t)
	t.Setenv("POCKETBASE_PROXY_SECRET", testLiveSecret)

	hub := live.NewTrailLiveHub()
	handler := NewTrailLiveHandler(hub)
	now := time.Date(2026, 11, 19, 15, 0, 0, 0, time.UTC)
	handler.Now = func() time.Time { return now }

	st, raw := invokeLiveHandler(t, app, handler.CreateGroup, liveCallOptions{
		method:     http.MethodPost,
		target:     "/live/groups",
		body:       `{"displayName":"Host","lat":45.5,"lon":25.5}`,
		secret:     testLiveSecret,
		deviceHash: "host-dev",
	})
	if st != http.StatusOK {
		t.Fatalf("CreateGroup = %d", st)
	}
	var grp GroupSessionDto
	_ = json.Unmarshal(raw, &grp)

	callPost := func(fn func(*core.RequestEvent) error, path, code, body, devHash, remoteAddr string) (int, http.Header) {
		req := httptest.NewRequest(http.MethodPost, path, strings.NewReader(body))
		req.Header.Set("Content-Type", "application/json")
		req.Header.Set("X-Internal-Secret", testLiveSecret)
		req.Header.Set("X-Device-Hash", devHash)
		req.RemoteAddr = remoteAddr
		req.SetPathValue("code", code)
		rec := httptest.NewRecorder()
		ev := &core.RequestEvent{App: app}
		ev.Request = req
		ev.Response = rec
		if err := fn(ev); err != nil {
			if strings.Contains(err.Error(), "not found") || strings.Contains(err.Error(), "expired") {
				return http.StatusNotFound, rec.Header()
			}
			if strings.Contains(err.Error(), "Invalid") {
				return http.StatusBadRequest, rec.Header()
			}
			return http.StatusInternalServerError, rec.Header()
		}
		return rec.Code, rec.Header()
	}

	// 1. Valid joins and pings on an existing group do NOT consume the failed-lookup limiter.
	for i := 0; i < 15; i++ {
		code, _ := callPost(handler.JoinGroup, "/live/groups/"+grp.Code+"/join", grp.Code, `{"displayName":"Friend"}`, "friend-dev", "127.0.0.1:43000")
		if code != http.StatusOK {
			t.Fatalf("valid join #%d = %d, want 200", i+1, code)
		}
		code, _ = callPost(handler.PingGroup, "/live/groups/"+grp.Code+"/ping", grp.Code, `{"lat":45.51,"lon":25.51,"accuracy":5}`, "friend-dev", "127.0.0.1:43000")
		if code != http.StatusOK {
			t.Fatalf("valid ping #%d = %d, want 200", i+1, code)
		}
	}

	// 2. Enumeration via POST /join on unknown codes -> 10x 404, 11th -> 429 (both unknown and existing code!).
	for i := 0; i < 10; i++ {
		code, _ := callPost(handler.JoinGroup, "/live/groups/ZZZZ9999/join", "ZZZZ9999", `{"displayName":"Probe"}`, "enum-join-dev", "127.0.0.1:43001")
		if code != http.StatusNotFound {
			t.Fatalf("join unknown #%d = %d, want 404", i+1, code)
		}
	}
	if code11, hdr11 := callPost(handler.JoinGroup, "/live/groups/ZZZZ9999/join", "ZZZZ9999", `{"displayName":"Probe"}`, "enum-join-dev", "127.0.0.1:43001"); code11 != http.StatusTooManyRequests || hdr11.Get("Retry-After") == "" {
		t.Fatalf("11th join unknown = %d (Retry-After=%q), want 429", code11, hdr11.Get("Retry-After"))
	}
	if codeHit, _ := callPost(handler.JoinGroup, "/live/groups/"+grp.Code+"/join", grp.Code, `{"displayName":"Probe"}`, "enum-join-dev", "127.0.0.1:43001"); codeHit != http.StatusTooManyRequests {
		t.Fatalf("join on existing code by blocked enumerator = %d, want 429", codeHit)
	}

	// 3. Enumeration via POST /ping on unknown codes -> 10x 404, 11th -> 429 (both unknown and existing code as non-member!).
	for i := 0; i < 10; i++ {
		code, _ := callPost(handler.PingGroup, "/live/groups/ZZZZ8888/ping", "ZZZZ8888", `{"lat":45.5,"lon":25.5}`, "enum-ping-dev", "127.0.0.1:43002")
		if code != http.StatusNotFound {
			t.Fatalf("ping unknown #%d = %d, want 404", i+1, code)
		}
	}
	if code11, hdr11 := callPost(handler.PingGroup, "/live/groups/ZZZZ8888/ping", "ZZZZ8888", `{"lat":45.5,"lon":25.5}`, "enum-ping-dev", "127.0.0.1:43002"); code11 != http.StatusTooManyRequests || hdr11.Get("Retry-After") == "" {
		t.Fatalf("11th ping unknown = %d (Retry-After=%q), want 429", code11, hdr11.Get("Retry-After"))
	}
	if codeHit, _ := callPost(handler.PingGroup, "/live/groups/"+grp.Code+"/ping", grp.Code, `{"lat":45.5,"lon":25.5}`, "enum-ping-dev", "127.0.0.1:43002"); codeHit != http.StatusTooManyRequests {
		t.Fatalf("ping on existing code by blocked non-member enumerator = %d, want 429", codeHit)
	}

	// 4. Shared budget across GET + join + ping: 6 unknown joins + 4 unknown pings = 10 -> next ping returns 429.
	for i := 0; i < 6; i++ {
		code, _ := callPost(handler.JoinGroup, "/live/groups/ZZZZ7777/join", "ZZZZ7777", `{}`, "enum-mixed-dev", "127.0.0.1:43003")
		if code != http.StatusNotFound {
			t.Fatalf("mixed join #%d = %d, want 404", i+1, code)
		}
	}
	for i := 0; i < 4; i++ {
		code, _ := callPost(handler.PingGroup, "/live/groups/ZZZZ7777/ping", "ZZZZ7777", `{"lat":45.5,"lon":25.5}`, "enum-mixed-dev", "127.0.0.1:43003")
		if code != http.StatusNotFound {
			t.Fatalf("mixed ping #%d = %d, want 404", i+1, code)
		}
	}
	if code11, _ := callPost(handler.PingGroup, "/live/groups/ZZZZ7777/ping", "ZZZZ7777", `{"lat":45.5,"lon":25.5}`, "enum-mixed-dev", "127.0.0.1:43003"); code11 != http.StatusTooManyRequests {
		t.Fatalf("11th mixed call = %d, want 429", code11)
	}

	// 5. Existing member is NEVER blocked from pinging their own group even after failed lookups.
	if codeHost, _ := callPost(handler.PingGroup, "/live/groups/"+grp.Code+"/ping", grp.Code, `{"lat":45.52,"lon":25.52}`, "host-dev", "127.0.0.1:43004"); codeHost != http.StatusOK {
		t.Fatalf("host member ping = %d, want 200", codeHost)
	}

	// 6. After 10m01s window expiry, previously blocked device can join again.
	now = now.Add(10*time.Minute + time.Second)
	if codeAfter, _ := callPost(handler.JoinGroup, "/live/groups/"+grp.Code+"/join", grp.Code, `{"displayName":"Recovered"}`, "enum-join-dev", "127.0.0.1:43001"); codeAfter != http.StatusOK {
		t.Fatalf("join after 10m expiry = %d, want 200", codeAfter)
	}
}

func TestTrailLiveGroupsCodeTakenConflictCountsTowardFailedLookupLimit(t *testing.T) {
	app := newRemoteRealSchemaApp(t)
	t.Setenv("POCKETBASE_PROXY_SECRET", testLiveSecret)

	handler := NewTrailLiveHandler(live.NewTrailLiveHub())
	now := time.Date(2026, 11, 19, 16, 0, 0, 0, time.UTC)
	handler.Now = func() time.Time { return now }

	st, raw := invokeLiveHandler(t, app, handler.CreateGroup, liveCallOptions{
		method: http.MethodPost, target: "/live/groups", secret: testLiveSecret, deviceHash: "owner-dev",
		body: `{"preferredCode":"ABCD2345","displayName":"Owner"}`,
	})
	if st != http.StatusOK {
		t.Fatalf("seed CreateGroup = %d: %s", st, raw)
	}
	try := func() int {
		st, _ := invokeLiveHandler(t, app, handler.CreateGroup, liveCallOptions{
			method: http.MethodPost, target: "/live/groups", secret: testLiveSecret, deviceHash: "guesser-dev",
			body: `{"preferredCode":"ABCD2345","displayName":"Guesser"}`,
		})
		return st
	}
	for i := 0; i < 10; i++ {
		if st := try(); st != http.StatusConflict {
			t.Fatalf("code_taken #%d = %d, want 409", i+1, st)
		}
	}
	if st := try(); st != http.StatusTooManyRequests {
		t.Fatalf("11th code_taken probe = %d, want 429", st)
	}
}

func TestLeaveGroupNonMemberDoesNotRevokeWatchOrEmitSSE(t *testing.T) {
	app := newRemoteRealSchemaApp(t)
	t.Setenv("POCKETBASE_PROXY_SECRET", testLiveSecret)

	hub := live.NewTrailLiveHub()
	handler := NewTrailLiveHandler(hub)
	now := time.Date(2026, 11, 26, 10, 0, 0, 0, time.UTC)
	handler.Now = func() time.Time { return now }

	ownerHash := "owner-device-hash-f22"
	nonMemberHash := "stranger-device-hash-f22"

	// 1. Create group as owner and mint a family watch link.
	st, createRaw := invokeLiveHandler(t, app, handler.CreateGroup, liveCallOptions{
		method:     http.MethodPost,
		target:     "/live/groups",
		body:       `{"trailId":"trail-bucegi","displayName":"Mara","lat":45.408,"lon":25.542}`,
		secret:     testLiveSecret,
		deviceHash: ownerHash,
	})
	if st != http.StatusOK {
		t.Fatalf("CreateGroup = %d: %s", st, createRaw)
	}
	var created GroupSessionDto
	if err := json.Unmarshal(createRaw, &created); err != nil {
		t.Fatalf("unmarshal CreateGroup: %v", err)
	}
	code := created.Code

	st, watchRaw := invokeLiveHandler(t, app, handler.CreateGroupWatch, liveCallOptions{
		method:     http.MethodPost,
		target:     "/live/groups/" + code + "/watch",
		secret:     testLiveSecret,
		deviceHash: ownerHash,
		pathValues: map[string]string{"code": code},
	})
	if st != http.StatusCreated {
		t.Fatalf("CreateGroupWatch = %d: %s", st, watchRaw)
	}
	var watchResp WatchTokenResponseDto
	if err := json.Unmarshal(watchRaw, &watchResp); err != nil {
		t.Fatalf("unmarshal CreateGroupWatch: %v", err)
	}
	wantWatchHash := hashWatchToken(watchResp.Token)

	// Subscribe owner to the group SSE channel to observe any group_member_left frames.
	sub, unsub := hub.SubscribeWithGroup(45.408, 25.542, true, "trail-bucegi", ownerHash, code)
	defer unsub()

	// 2. Non-member calls POST /groups/{code}/leave while group has an active member.
	st, leaveRaw := invokeLiveHandler(t, app, handler.LeaveGroup, liveCallOptions{
		method:     http.MethodPost,
		target:     "/live/groups/" + code + "/leave",
		secret:     testLiveSecret,
		deviceHash: nonMemberHash,
		pathValues: map[string]string{"code": code},
	})
	if st != http.StatusOK {
		t.Fatalf("non-member LeaveGroup = %d: %s", st, leaveRaw)
	}
	var leaveBody map[string]any
	if err := json.Unmarshal(leaveRaw, &leaveBody); err != nil {
		t.Fatalf("unmarshal non-member LeaveGroup: %v", err)
	}
	if leaveBody["ok"] != true || leaveBody["wasMember"] != false || leaveBody["groupCode"] != code {
		t.Fatalf("unexpected non-member LeaveGroup body: %s", leaveRaw)
	}

	// Verify NO group_member_left SSE event was published.
	select {
	case leaked := <-sub.Ch:
		t.Fatalf("non-member LeaveGroup unexpectedly emitted SSE event: %s", string(leaked))
	default:
	}

	// Verify DB watch_token_hash and RAM watch token are completely intact.
	rec, err := app.FindFirstRecordByData("trail_groups", "code", code)
	if err != nil {
		t.Fatalf("find trail_groups: %v", err)
	}
	if got := rec.GetString("watch_token_hash"); got != wantWatchHash {
		t.Fatalf("watch_token_hash mutated by non-member leave: got %q, want %q", got, wantWatchHash)
	}
	if _, active := handler.memoryStore().GetActiveGroupByWatchHash(wantWatchHash, now); !active {
		t.Fatal("RAM watch token unexpectedly revoked by non-member leave")
	}

	// 3. Even when RAM has 0 members (e.g., right after server restart hydration before any member pings),
	// a non-member calling LeaveGroup MUST NOT revoke watch_token_hash or emit group_member_left!
	restartedHub := live.NewTrailLiveHub()
	restartedHandler := NewTrailLiveHandler(restartedHub)
	restartedHandler.Now = func() time.Time { return now }
	restartedStore := restartedHandler.readyStore(app)
	if err := hydrateGroupWatchTokens(app, restartedStore); err != nil {
		t.Fatalf("hydrateGroupWatchTokens: %v", err)
	}
	restartedSub, unsubRestarted := restartedHub.SubscribeWithGroup(45.408, 25.542, true, "trail-bucegi", ownerHash, code)
	defer unsubRestarted()

	st, restartLeaveRaw := invokeLiveHandler(t, app, restartedHandler.LeaveGroup, liveCallOptions{
		method:     http.MethodPost,
		target:     "/live/groups/" + code + "/leave",
		secret:     testLiveSecret,
		deviceHash: nonMemberHash,
		pathValues: map[string]string{"code": code},
	})
	if st != http.StatusOK {
		t.Fatalf("non-member LeaveGroup after restart = %d: %s", st, restartLeaveRaw)
	}
	var restartLeaveBody map[string]any
	_ = json.Unmarshal(restartLeaveRaw, &restartLeaveBody)
	if restartLeaveBody["wasMember"] != false {
		t.Fatalf("expected wasMember=false after restart, got %s", restartLeaveRaw)
	}
	select {
	case leaked := <-restartedSub.Ch:
		t.Fatalf("non-member LeaveGroup after restart emitted SSE event: %s", string(leaked))
	default:
	}
	recAfterRestart, err := app.FindFirstRecordByData("trail_groups", "code", code)
	if err != nil {
		t.Fatalf("find trail_groups after restart non-member leave: %v", err)
	}
	if got := recAfterRestart.GetString("watch_token_hash"); got != wantWatchHash {
		t.Fatalf("watch_token_hash revoked by non-member when RAM member count was 0: got %q, want %q", got, wantWatchHash)
	}
	if _, active := restartedHandler.memoryStore().GetActiveGroupByWatchHash(wantWatchHash, now); !active {
		t.Fatal("RAM watch token revoked by non-member when RAM member count was 0")
	}
	stWatch, watchGetRaw := invokeLiveHandler(t, app, restartedHandler.GetWatch, liveCallOptions{
		method:     http.MethodGet,
		target:     "/live/watch/" + watchResp.Token,
		secret:     testLiveSecret,
		pathValues: map[string]string{"token": watchResp.Token},
	})
	if stWatch != http.StatusOK {
		t.Fatalf("GetWatch after non-member leave = %d, want 200: %s", stWatch, watchGetRaw)
	}

	// 4. Actual last member leaving DOES revoke watch_token_hash and emits group_member_left;
	// an idempotent second leave from the same member returns wasMember=false without emitting a duplicate SSE event.
	st, ownerLeaveRaw := invokeLiveHandler(t, app, handler.LeaveGroup, liveCallOptions{
		method:     http.MethodPost,
		target:     "/live/groups/" + code + "/leave",
		secret:     testLiveSecret,
		deviceHash: ownerHash,
		pathValues: map[string]string{"code": code},
	})
	if st != http.StatusOK {
		t.Fatalf("owner LeaveGroup = %d: %s", st, ownerLeaveRaw)
	}
	var ownerLeaveBody map[string]any
	_ = json.Unmarshal(ownerLeaveRaw, &ownerLeaveBody)
	if ownerLeaveBody["ok"] != true || ownerLeaveBody["wasMember"] != true {
		t.Fatalf("expected wasMember=true on owner leave, got %s", ownerLeaveRaw)
	}
	select {
	case rawEvt := <-sub.Ch:
		if !strings.Contains(string(rawEvt), "event: group_member_left\n") {
			t.Fatalf("expected group_member_left event, got %s", string(rawEvt))
		}
	default:
		t.Fatal("expected group_member_left SSE event when owner left")
	}
	recAfterOwnerLeave, _ := app.FindFirstRecordByData("trail_groups", "code", code)
	if got := recAfterOwnerLeave.GetString("watch_token_hash"); got != "" {
		t.Fatalf("expected watch_token_hash cleared when last real member left, got %q", got)
	}

	// Idempotent retry by owner -> 200 wasMember=false, no duplicate SSE event.
	st, retryRaw := invokeLiveHandler(t, app, handler.LeaveGroup, liveCallOptions{
		method:     http.MethodPost,
		target:     "/live/groups/" + code + "/leave",
		secret:     testLiveSecret,
		deviceHash: ownerHash,
		pathValues: map[string]string{"code": code},
	})
	if st != http.StatusOK {
		t.Fatalf("idempotent retry LeaveGroup = %d: %s", st, retryRaw)
	}
	var retryBody map[string]any
	_ = json.Unmarshal(retryRaw, &retryBody)
	if retryBody["wasMember"] != false {
		t.Fatalf("expected wasMember=false on idempotent retry, got %s", retryRaw)
	}
	select {
	case dup := <-sub.Ch:
		t.Fatalf("idempotent retry LeaveGroup emitted duplicate SSE event: %s", string(dup))
	default:
	}
}
