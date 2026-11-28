package routes

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/pocketbase/dbx"
	"github.com/pocketbase/pocketbase/apis"
	"github.com/pocketbase/pocketbase/core"

	"pocketbase/services/live"
)

type plannedTripMemberTestDTO struct {
	TripID      string `json:"tripId"`
	DisplayName string `json:"displayName"`
	Status      string `json:"status"`
	IsOwner     bool   `json:"isOwner"`
}

type plannedTripTestDTO struct {
	ID              string                     `json:"id"`
	Title           string                     `json:"title"`
	TrailID         string                     `json:"trailId"`
	MassifID        string                     `json:"massifId"`
	StartDate       string                     `json:"startDate"`
	EndDate         string                     `json:"endDate"`
	InviteCode      string                     `json:"inviteCode"`
	LiveGroupCode   string                     `json:"liveGroupCode"`
	SportMode       string                     `json:"sportMode"`
	Notes           string                     `json:"notes"`
	IsOwner         bool                       `json:"isOwner"`
	CompanionsCount int                        `json:"companionsCount"`
	Members         []plannedTripMemberTestDTO `json:"members"`
}

func buildPlannedTripsTestServer(
	t *testing.T,
	now time.Time,
) (*core.BaseApp, http.Handler, *TrailLiveHandler) {
	t.Helper()
	app := newRemoteRealSchemaApp(t)
	t.Setenv("POCKETBASE_PROXY_SECRET", testLiveSecret)

	pbRouter, err := apis.NewRouter(app)
	if err != nil {
		t.Fatalf("apis.NewRouter: %v", err)
	}
	handler := NewTrailLiveHandler(live.NewTrailLiveHub())
	handler.Now = func() time.Time { return now }
	handler.RateLimiters = live.NewDefaultLiveRateLimiterSet()
	handler.ActorCache = NewActorIDCache(0)

	registerTrailLiveRouterGroups(pbRouter, handler)

	mux, err := pbRouter.BuildMux()
	if err != nil {
		t.Fatalf("BuildMux: %v", err)
	}
	return app, mux, handler
}

func assertUnambiguousBase32Code(t *testing.T, code string) {
	t.Helper()
	if len(code) != 8 {
		t.Fatalf("expected 8-char invite code, got %q (len=%d)", code, len(code))
	}
	const alphabet = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
	for i := 0; i < len(code); i++ {
		if !strings.ContainsRune(alphabet, rune(code[i])) {
			t.Fatalf("invite code %q contains invalid/ambiguous char %q", code, code[i])
		}
	}
}

func TestPlannedTripsCreateAndList(t *testing.T) {
	now := time.Date(2026, 11, 26, 9, 0, 0, 0, time.UTC)
	app, mux, _ := buildPlannedTripsTestServer(t, now)

	ownerTok := strings.Repeat("a", 64)
	otherTok := strings.Repeat("b", 64)

	createBody := `{
		"title": "<b>Omu Ridge Traverse</b>",
		"trailId": "trail-bucegi-1",
		"massifId": "bucegi",
		"startDate": "2026-12-05T07:00:00Z",
		"endDate": "2026-12-06T18:00:00Z",
		"sportMode": "skiTouring",
		"notes": "<script>alert(1)</script>Bring crampons",
		"displayName": "Andrei"
	}`

	req := httptest.NewRequest(http.MethodPost, "/api/v1/live/trips", strings.NewReader(createBody))
	req.Header.Set("Content-Type", "application/json")
	req.Header.Set("X-Device-Token", ownerTok)
	rec := httptest.NewRecorder()
	mux.ServeHTTP(rec, req)

	if rec.Code != http.StatusOK && rec.Code != http.StatusCreated {
		t.Fatalf("POST /api/v1/live/trips = %d: %s", rec.Code, rec.Body.String())
	}

	var created plannedTripTestDTO
	if err := json.Unmarshal(rec.Body.Bytes(), &created); err != nil {
		t.Fatalf("unmarshal created trip: %v", err)
	}
	if created.ID == "" {
		t.Fatalf("expected non-empty trip ID")
	}
	if created.Title != "Omu Ridge Traverse" {
		t.Fatalf("expected sanitized title 'Omu Ridge Traverse', got %q", created.Title)
	}
	if strings.Contains(created.Notes, "<script>") || !strings.Contains(created.Notes, "Bring crampons") {
		t.Fatalf("expected sanitized notes without script tag, got %q", created.Notes)
	}
	assertUnambiguousBase32Code(t, created.InviteCode)
	if !created.IsOwner {
		t.Fatalf("expected IsOwner=true for creator")
	}
	if created.CompanionsCount != 1 || len(created.Members) != 1 {
		t.Fatalf("expected 1 owner member, got companionsCount=%d members=%+v", created.CompanionsCount, created.Members)
	}
	if created.Members[0].Status != "going" || created.Members[0].DisplayName != "Andrei" || !created.Members[0].IsOwner {
		t.Fatalf("unexpected owner member: %+v", created.Members[0])
	}

	// Verify DB row in planned_trip_members
	ownerHash, err := live.ComputeDeviceHash(ownerTok, "")
	if err != nil {
		t.Fatalf("ComputeDeviceHash: %v", err)
	}
	memberRec, err := app.FindFirstRecordByFilter(
		"planned_trip_members",
		"trip_id = {:tid} && actor_key = {:ak}",
		dbx.Params{"tid": created.ID, "ak": "device:" + ownerHash},
	)
	if err != nil || memberRec == nil {
		t.Fatalf("expected owner record in planned_trip_members: %v", err)
	}
	if memberRec.GetString("status") != "going" {
		t.Fatalf("expected status 'going', got %q", memberRec.GetString("status"))
	}

	// Owner lists trips via public /api/v1/live/trips and internal /live/trips
	for _, path := range []string{"/api/v1/live/trips", "/live/trips"} {
		listReq := httptest.NewRequest(http.MethodGet, path, nil)
		if strings.HasPrefix(path, "/live/") {
			listReq.Header.Set("X-Internal-Secret", testLiveSecret)
			listReq.Header.Set("X-Device-Hash", ownerHash)
		} else {
			listReq.Header.Set("X-Device-Token", ownerTok)
		}
		listRec := httptest.NewRecorder()
		mux.ServeHTTP(listRec, listReq)
		if listRec.Code != http.StatusOK {
			t.Fatalf("GET %s = %d: %s", path, listRec.Code, listRec.Body.String())
		}
		var resp struct {
			Trips []plannedTripTestDTO `json:"trips"`
		}
		if err := json.Unmarshal(listRec.Body.Bytes(), &resp); err != nil {
			t.Fatalf("unmarshal list response: %v", err)
		}
		if len(resp.Trips) != 1 || resp.Trips[0].ID != created.ID {
			t.Fatalf("expected 1 trip %q for owner, got %+v", created.ID, resp.Trips)
		}
	}

	// Non-member sees empty trips list
	otherReq := httptest.NewRequest(http.MethodGet, "/api/v1/live/trips", nil)
	otherReq.Header.Set("X-Device-Token", otherTok)
	otherRec := httptest.NewRecorder()
	mux.ServeHTTP(otherRec, otherReq)
	if otherRec.Code != http.StatusOK {
		t.Fatalf("GET other trips = %d: %s", otherRec.Code, otherRec.Body.String())
	}
	var otherResp struct {
		Trips []plannedTripTestDTO `json:"trips"`
	}
	_ = json.Unmarshal(otherRec.Body.Bytes(), &otherResp)
	if len(otherResp.Trips) != 0 {
		t.Fatalf("expected 0 trips for non-member, got %+v", otherResp.Trips)
	}
}

func TestPlannedTripsJoinIdempotent(t *testing.T) {
	now := time.Date(2026, 11, 26, 9, 0, 0, 0, time.UTC)
	app, mux, _ := buildPlannedTripsTestServer(t, now)

	ownerTok := strings.Repeat("a", 64)
	guestTok := strings.Repeat("c", 64)

	// Create trip
	createReq := httptest.NewRequest(
		http.MethodPost,
		"/api/v1/live/trips",
		strings.NewReader(`{"title":"Fagaras Winter","startDate":"2026-12-10","endDate":"2026-12-11","displayName":"Elena"}`),
	)
	createReq.Header.Set("Content-Type", "application/json")
	createReq.Header.Set("X-Device-Token", ownerTok)
	createRec := httptest.NewRecorder()
	mux.ServeHTTP(createRec, createReq)
	if createRec.Code != http.StatusOK && createRec.Code != http.StatusCreated {
		t.Fatalf("create trip = %d: %s", createRec.Code, createRec.Body.String())
	}
	var created plannedTripTestDTO
	_ = json.Unmarshal(createRec.Body.Bytes(), &created)

	// Wrong invite code -> 403
	badJoinReq := httptest.NewRequest(
		http.MethodPost,
		"/api/v1/live/trips/"+created.ID+"/join",
		strings.NewReader(`{"inviteCode":"WRONG234","displayName":"Radu"}`),
	)
	badJoinReq.Header.Set("Content-Type", "application/json")
	badJoinReq.Header.Set("X-Device-Token", guestTok)
	badJoinRec := httptest.NewRecorder()
	mux.ServeHTTP(badJoinRec, badJoinReq)
	if badJoinRec.Code != http.StatusForbidden {
		t.Fatalf("expected 403 on wrong inviteCode, got %d: %s", badJoinRec.Code, badJoinRec.Body.String())
	}

	// Join #1 with valid inviteCode
	joinBody := `{"inviteCode":"` + created.InviteCode + `","displayName":"Radu"}`
	for attempt := 1; attempt <= 2; attempt++ {
		joinReq := httptest.NewRequest(
			http.MethodPost,
			"/api/v1/live/trips/"+created.ID+"/join",
			strings.NewReader(joinBody),
		)
		joinReq.Header.Set("Content-Type", "application/json")
		joinReq.Header.Set("X-Device-Token", guestTok)
		joinRec := httptest.NewRecorder()
		mux.ServeHTTP(joinRec, joinReq)
		if joinRec.Code != http.StatusOK {
			t.Fatalf("join attempt #%d = %d: %s", attempt, joinRec.Code, joinRec.Body.String())
		}

		var joined plannedTripTestDTO
		if err := json.Unmarshal(joinRec.Body.Bytes(), &joined); err != nil {
			t.Fatalf("unmarshal join attempt #%d: %v", attempt, err)
		}
		if joined.CompanionsCount != 2 || len(joined.Members) != 2 {
			t.Fatalf("join attempt #%d expected 2 members, got count=%d members=%+v", attempt, joined.CompanionsCount, joined.Members)
		}
		if joined.IsOwner {
			t.Fatalf("expected IsOwner=false for joined guest")
		}
	}

	// Verify DB has only 2 members (idempotent on (trip_id, actor_key))
	count, err := app.CountRecords(
		"planned_trip_members",
		dbx.NewExp("trip_id = {:tid}", dbx.Params{"tid": created.ID}),
	)
	if err != nil {
		t.Fatalf("CountRecords: %v", err)
	}
	if count != 2 {
		t.Fatalf("expected 2 unique planned_trip_members rows after duplicate join, got %d", count)
	}

	// Guest sees trip in GET /api/v1/live/trips
	guestListReq := httptest.NewRequest(http.MethodGet, "/api/v1/live/trips", nil)
	guestListReq.Header.Set("X-Device-Token", guestTok)
	guestListRec := httptest.NewRecorder()
	mux.ServeHTTP(guestListRec, guestListReq)
	if guestListRec.Code != http.StatusOK {
		t.Fatalf("guest GET /trips = %d: %s", guestListRec.Code, guestListRec.Body.String())
	}
	var guestList struct {
		Trips []plannedTripTestDTO `json:"trips"`
	}
	_ = json.Unmarshal(guestListRec.Body.Bytes(), &guestList)
	if len(guestList.Trips) != 1 || guestList.Trips[0].ID != created.ID {
		t.Fatalf("expected guest to see joined trip, got %+v", guestList.Trips)
	}
}

func TestPlannedTripsActivateGroup(t *testing.T) {
	now := time.Date(2026, 11, 26, 9, 0, 0, 0, time.UTC)
	_, mux, _ := buildPlannedTripsTestServer(t, now)

	ownerTok := strings.Repeat("a", 64)
	memberTok := strings.Repeat("b", 64)
	outsiderTok := strings.Repeat("e", 64)

	// Create trip
	createReq := httptest.NewRequest(
		http.MethodPost,
		"/api/v1/live/trips",
		strings.NewReader(`{"title":"Piatra Craiului","trailId":"trail-pc-1","startDate":"2026-12-01","endDate":"2026-12-01","displayName":"Mara"}`),
	)
	createReq.Header.Set("Content-Type", "application/json")
	createReq.Header.Set("X-Device-Token", ownerTok)
	createRec := httptest.NewRecorder()
	mux.ServeHTTP(createRec, createReq)
	if createRec.Code != http.StatusOK && createRec.Code != http.StatusCreated {
		t.Fatalf("create trip = %d: %s", createRec.Code, createRec.Body.String())
	}
	var created plannedTripTestDTO
	_ = json.Unmarshal(createRec.Body.Bytes(), &created)

	// Join as member
	joinReq := httptest.NewRequest(
		http.MethodPost,
		"/api/v1/live/trips/"+created.ID+"/join",
		strings.NewReader(`{"inviteCode":"`+created.InviteCode+`","displayName":"Ion"}`),
	)
	joinReq.Header.Set("Content-Type", "application/json")
	joinReq.Header.Set("X-Device-Token", memberTok)
	joinRec := httptest.NewRecorder()
	mux.ServeHTTP(joinRec, joinReq)
	if joinRec.Code != http.StatusOK {
		t.Fatalf("join = %d: %s", joinRec.Code, joinRec.Body.String())
	}

	// Non-member attempting activate-group -> 403
	outsiderReq := httptest.NewRequest(
		http.MethodPost,
		"/api/v1/live/trips/"+created.ID+"/activate-group",
		nil,
	)
	outsiderReq.Header.Set("X-Device-Token", outsiderTok)
	outsiderRec := httptest.NewRecorder()
	mux.ServeHTTP(outsiderRec, outsiderReq)
	if outsiderRec.Code != http.StatusForbidden {
		t.Fatalf("expected 403 for non-member activate-group, got %d: %s", outsiderRec.Code, outsiderRec.Body.String())
	}

	// Owner activates group
	actReq := httptest.NewRequest(
		http.MethodPost,
		"/api/v1/live/trips/"+created.ID+"/activate-group",
		nil,
	)
	actReq.Header.Set("X-Device-Token", ownerTok)
	actRec := httptest.NewRecorder()
	mux.ServeHTTP(actRec, actReq)
	if actRec.Code != http.StatusOK {
		t.Fatalf("activate-group = %d: %s", actRec.Code, actRec.Body.String())
	}

	var actResp struct {
		LiveGroupCode string             `json:"liveGroupCode"`
		Trip          plannedTripTestDTO `json:"trip"`
	}
	if err := json.Unmarshal(actRec.Body.Bytes(), &actResp); err != nil {
		t.Fatalf("unmarshal activate-group: %v", err)
	}
	if actResp.LiveGroupCode == "" {
		t.Fatalf("expected non-empty liveGroupCode")
	}
	if actResp.Trip.LiveGroupCode != actResp.LiveGroupCode {
		t.Fatalf("expected trip.liveGroupCode == %q, got %q", actResp.LiveGroupCode, actResp.Trip.LiveGroupCode)
	}

	// Verify GET /api/v1/live/groups/{code} succeeds!
	getGroupReq := httptest.NewRequest(
		http.MethodGet,
		"/api/v1/live/groups/"+actResp.LiveGroupCode,
		nil,
	)
	getGroupReq.Header.Set("X-Device-Token", ownerTok)
	getGroupRec := httptest.NewRecorder()
	mux.ServeHTTP(getGroupRec, getGroupReq)
	if getGroupRec.Code != http.StatusOK {
		t.Fatalf("GET /api/v1/live/groups/%s = %d: %s", actResp.LiveGroupCode, getGroupRec.Code, getGroupRec.Body.String())
	}
	var groupSess struct {
		Code    string `json:"code"`
		TrailID string `json:"trailId"`
	}
	_ = json.Unmarshal(getGroupRec.Body.Bytes(), &groupSess)
	if groupSess.Code != actResp.LiveGroupCode || groupSess.TrailID != "trail-pc-1" {
		t.Fatalf("unexpected group session DTO: %+v", groupSess)
	}

	// Member calling activate-group reuses the active liveGroupCode
	actMemberReq := httptest.NewRequest(
		http.MethodPost,
		"/api/v1/live/trips/"+created.ID+"/activate-group",
		nil,
	)
	actMemberReq.Header.Set("X-Device-Token", memberTok)
	actMemberRec := httptest.NewRecorder()
	mux.ServeHTTP(actMemberRec, actMemberReq)
	if actMemberRec.Code != http.StatusOK {
		t.Fatalf("member activate-group = %d: %s", actMemberRec.Code, actMemberRec.Body.String())
	}
	var actMemberResp struct {
		LiveGroupCode string `json:"liveGroupCode"`
	}
	_ = json.Unmarshal(actMemberRec.Body.Bytes(), &actMemberResp)
	if actMemberResp.LiveGroupCode != actResp.LiveGroupCode {
		t.Fatalf("expected reused liveGroupCode %q, got %q", actResp.LiveGroupCode, actMemberResp.LiveGroupCode)
	}
}

func TestPlannedTripsDeleteOwnership(t *testing.T) {
	now := time.Date(2026, 11, 26, 9, 0, 0, 0, time.UTC)
	app, mux, _ := buildPlannedTripsTestServer(t, now)

	ownerTok := strings.Repeat("a", 64)
	memberTok := strings.Repeat("b", 64)
	outsiderTok := strings.Repeat("f", 64)

	createReq := httptest.NewRequest(
		http.MethodPost,
		"/api/v1/live/trips",
		strings.NewReader(`{"title":"Retezat Loop","startDate":"2026-12-12","endDate":"2026-12-13","displayName":"Owner"}`),
	)
	createReq.Header.Set("Content-Type", "application/json")
	createReq.Header.Set("X-Device-Token", ownerTok)
	createRec := httptest.NewRecorder()
	mux.ServeHTTP(createRec, createReq)
	if createRec.Code != http.StatusOK && createRec.Code != http.StatusCreated {
		t.Fatalf("create trip = %d: %s", createRec.Code, createRec.Body.String())
	}
	var created plannedTripTestDTO
	_ = json.Unmarshal(createRec.Body.Bytes(), &created)

	// Member joins
	joinReq := httptest.NewRequest(
		http.MethodPost,
		"/api/v1/live/trips/"+created.ID+"/join",
		strings.NewReader(`{"inviteCode":"`+created.InviteCode+`","displayName":"Guest"}`),
	)
	joinReq.Header.Set("Content-Type", "application/json")
	joinReq.Header.Set("X-Device-Token", memberTok)
	joinRec := httptest.NewRecorder()
	mux.ServeHTTP(joinRec, joinReq)
	if joinRec.Code != http.StatusOK {
		t.Fatalf("join = %d: %s", joinRec.Code, joinRec.Body.String())
	}

	// Non-owner member -> 403
	delMemberReq := httptest.NewRequest(http.MethodDelete, "/api/v1/live/trips/"+created.ID, nil)
	delMemberReq.Header.Set("X-Device-Token", memberTok)
	delMemberRec := httptest.NewRecorder()
	mux.ServeHTTP(delMemberRec, delMemberReq)
	if delMemberRec.Code != http.StatusForbidden {
		t.Fatalf("expected 403 when non-owner member deletes, got %d: %s", delMemberRec.Code, delMemberRec.Body.String())
	}

	// Outsider -> 403
	delOutsiderReq := httptest.NewRequest(http.MethodDelete, "/api/v1/live/trips/"+created.ID, nil)
	delOutsiderReq.Header.Set("X-Device-Token", outsiderTok)
	delOutsiderRec := httptest.NewRecorder()
	mux.ServeHTTP(delOutsiderRec, delOutsiderReq)
	if delOutsiderRec.Code != http.StatusForbidden {
		t.Fatalf("expected 403 when outsider deletes, got %d: %s", delOutsiderRec.Code, delOutsiderRec.Body.String())
	}

	// Owner -> 200 and cleans up trip + members
	delOwnerReq := httptest.NewRequest(http.MethodDelete, "/api/v1/live/trips/"+created.ID, nil)
	delOwnerReq.Header.Set("X-Device-Token", ownerTok)
	delOwnerRec := httptest.NewRecorder()
	mux.ServeHTTP(delOwnerRec, delOwnerReq)
	if delOwnerRec.Code != http.StatusOK {
		t.Fatalf("expected 200 when owner deletes, got %d: %s", delOwnerRec.Code, delOwnerRec.Body.String())
	}

	if rec, err := app.FindRecordById("planned_trips", created.ID); err == nil && rec != nil {
		t.Fatalf("expected planned_trips record %q to be deleted", created.ID)
	}
	remMembers, err := app.CountRecords(
		"planned_trip_members",
		dbx.NewExp("trip_id = {:tid}", dbx.Params{"tid": created.ID}),
	)
	if err != nil {
		t.Fatalf("CountRecords: %v", err)
	}
	if remMembers != 0 {
		t.Fatalf("expected 0 remaining members after delete, got %d", remMembers)
	}
}
