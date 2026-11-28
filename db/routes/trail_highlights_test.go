package routes

import (
	"bytes"
	"encoding/json"
	"fmt"
	"image"
	"image/color"
	"image/png"
	"mime/multipart"
	"net/http"
	"net/http/httptest"
	"net/textproto"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/pocketbase/pocketbase/apis"
	"github.com/pocketbase/pocketbase/core"
	"github.com/pocketbase/pocketbase/tools/filesystem"

	"pocketbase/services/live"
)

func buildHighlightsPublicMux(t *testing.T) (*core.BaseApp, http.Handler, *TrailLiveHandler) {
	t.Helper()
	app := newRemoteRealSchemaApp(t)
	t.Setenv("POCKETBASE_PROXY_SECRET", testLiveSecret)

	pbRouter, err := apis.NewRouter(app)
	if err != nil {
		t.Fatalf("apis.NewRouter: %v", err)
	}
	handler := NewTrailLiveHandler(live.NewTrailLiveHub())
	handler.RateLimiters = live.NewDefaultLiveRateLimiterSet()
	handler.ActorCache = NewActorIDCache(0)
	registerTrailLiveRouterGroups(pbRouter, handler)

	se := &core.ServeEvent{App: app, Router: pbRouter}
	RegisterPublicFilesAndRegionsRoutes(se)

	mux, err := pbRouter.BuildMux()
	if err != nil {
		t.Fatalf("BuildMux: %v", err)
	}
	return app, mux, handler
}

func seedHighlightsUserAndActor(t *testing.T, app *core.BaseApp, name string) (user *core.Record, actor *core.Record, jwt string) {
	t.Helper()
	user, jwt = createAccountTestUser(t, app, name, name+"@example.com", "StrongPass123!")
	actorsCol, err := app.FindCollectionByNameOrId("activitypub_actors")
	if err != nil {
		t.Fatalf("find activitypub_actors: %v", err)
	}
	actor = core.NewRecord(actorsCol)
	actor.Set("actor_type", "person")
	actor.Set("user", user.Id)
	actor.Set("username", name)
	actor.Set("preferred_username", name)
	actor.Set("domain", "local.example")
	actor.Set("is_local", true)
	actor.Set("iri", "https://local.example/api/v1/activitypub/user/"+name)
	actor.Set("inbox", "https://local.example/api/v1/activitypub/user/"+name+"/inbox")
	actor.Set("outbox", "https://local.example/api/v1/activitypub/user/"+name+"/outbox")
	actor.Set("followers", "https://local.example/api/v1/activitypub/user/"+name+"/followers")
	actor.Set("following", "https://local.example/api/v1/activitypub/user/"+name+"/following")
	actor.Set("public_key", "-----BEGIN PUBLIC KEY-----\ntest\n-----END PUBLIC KEY-----")
	if err := app.Save(actor); err != nil {
		t.Fatalf("save actor %s: %v", name, err)
	}
	return user, actor, jwt
}

func seedTrailWithGpx(t *testing.T, app *core.BaseApp, authorActorID string) *core.Record {
	t.Helper()
	trailsCol, err := app.FindCollectionByNameOrId("trails")
	if err != nil {
		t.Fatalf("find trails: %v", err)
	}
	gpxContent := `<?xml version="1.0" encoding="UTF-8"?>
<gpx version="1.1" creator="test">
  <trk><name>Bucegi Test Track</name><trkseg>
    <trkpt lat="45.400000" lon="25.500000"><ele>1400</ele></trkpt>
    <trkpt lat="45.410000" lon="25.500000"><ele>1700</ele></trkpt>
    <trkpt lat="45.420000" lon="25.500000"><ele>2000</ele></trkpt>
  </trkseg></trk>
</gpx>`
	gpxFile, err := filesystem.NewFileFromBytes([]byte(gpxContent), "track.gpx")
	if err != nil {
		t.Fatalf("NewFileFromBytes gpx: %v", err)
	}
	trail := core.NewRecord(trailsCol)
	trail.Set("name", "Bucegi Test Track")
	trail.Set("author", authorActorID)
	trail.Set("public", true)
	trail.Set("difficulty", "moderate")
	trail.Set("lat", 45.4000)
	trail.Set("lon", 25.5000)
	trail.Set("gpx", gpxFile)
	if err := app.Save(trail); err != nil {
		t.Fatalf("save trail with gpx: %v", err)
	}
	return trail
}

func buildTrailViewMultipartRequest(
	t *testing.T,
	target string,
	fields map[string]string,
	filename, contentType string,
	fileBytes []byte,
) *http.Request {
	t.Helper()
	var body bytes.Buffer
	mw := multipart.NewWriter(&body)
	for k, v := range fields {
		if err := mw.WriteField(k, v); err != nil {
			t.Fatal(err)
		}
	}
	if fileBytes != nil {
		partHeader := make(textproto.MIMEHeader)
		partHeader.Set("Content-Disposition", `form-data; name="photo"; filename="`+filename+`"`)
		partHeader.Set("Content-Type", contentType)
		part, err := mw.CreatePart(partHeader)
		if err != nil {
			t.Fatal(err)
		}
		if _, err := part.Write(fileBytes); err != nil {
			t.Fatal(err)
		}
	}
	if err := mw.Close(); err != nil {
		t.Fatal(err)
	}
	req := httptest.NewRequest(http.MethodPost, target, &body)
	req.Header.Set("Content-Type", mw.FormDataContentType())
	return req
}

func makeSamplePNGWithTextChunk(t *testing.T) []byte {
	t.Helper()
	img := image.NewRGBA(image.Rect(0, 0, 8, 8))
	for y := 0; y < 8; y++ {
		for x := 0; x < 8; x++ {
			img.Set(x, y, color.RGBA{R: 30, G: 160, B: 70, A: 255})
		}
	}
	var buf bytes.Buffer
	if err := png.Encode(&buf, img); err != nil {
		t.Fatalf("png.Encode: %v", err)
	}
	raw := buf.Bytes()
	// Inject a tEXt chunk right before IEND (last 12 bytes).
	textPayload := []byte("Comment\x00SECRET_PNG_GPS_45.40_25.50")
	var chunk bytes.Buffer
	l := uint32(len(textPayload))
	chunk.Write([]byte{byte(l >> 24), byte(l >> 16), byte(l >> 8), byte(l)})
	chunk.WriteString("tEXt")
	chunk.Write(textPayload)
	chunk.Write([]byte{0x00, 0x00, 0x00, 0x00}) // dummy CRC for stripping test

	var out bytes.Buffer
	out.Write(raw[:len(raw)-12])
	out.Write(chunk.Bytes())
	out.Write(raw[len(raw)-12:])
	return out.Bytes()
}

func TestTrailHighlightsTipValidationAndHTMLSanitization(t *testing.T) {
	_, mux, _ := buildHighlightsPublicMux(t)
	deviceToken := strings.Repeat("1", 64)
	trailID := "trail-highlights-tips-1"

	// 1. Create a highlight via public endpoint with HTML in title/description and verify stripping.
	createReq := httptest.NewRequest(
		http.MethodPost,
		"/api/v1/live/trail/"+trailID+"/highlights",
		strings.NewReader(`{
			"kind":"point",
			"category":"spring",
			"title":"<script>alert(1)</script> Izvorul Rece",
			"description":"<b>Debitul</b> este bun tot anul",
			"lat":45.4050,
			"lon":25.5000,
			"ele":1650,
			"privateLandWarning":true
		}`),
	)
	createReq.Header.Set("Content-Type", "application/json")
	createReq.Header.Set("X-Device-Token", deviceToken)
	createRec := httptest.NewRecorder()
	mux.ServeHTTP(createRec, createReq)
	if createRec.Code != http.StatusOK {
		t.Fatalf("create highlight status = %d, want 200: %s", createRec.Code, createRec.Body.String())
	}

	var created struct {
		Highlight TrailHighlightDto `json:"highlight"`
	}
	if err := json.Unmarshal(createRec.Body.Bytes(), &created); err != nil {
		t.Fatalf("unmarshal create highlight: %v", err)
	}
	hl := created.Highlight
	if hl.ID == "" {
		t.Fatalf("expected non-empty highlight ID")
	}
	if strings.ContainsAny(hl.Title, "<>") || strings.Contains(hl.Title, "script") || hl.Title != "Izvorul Rece" {
		t.Fatalf("title not properly sanitized: got %q, want %q", hl.Title, "Izvorul Rece")
	}
	if hl.Description != "Debitul este bun tot anul" {
		t.Fatalf("description not properly sanitized: got %q", hl.Description)
	}
	if !hl.PrivateLandWarning {
		t.Fatalf("expected privateLandWarning=true")
	}

	// 2. Tip with < 4 words ("Super fain") -> 400 Bad Request.
	for _, badTip := range []string{
		"Super fain",
		"<b>Super</b> <i>fain</i>",
		"<script>alert(1)</script> Doar trei cuvinte",
		strings.Repeat("word ", 70), // > 280 chars
	} {
		tipBody, _ := json.Marshal(map[string]any{
			"tip":       badTip,
			"seasonTag": "summer",
		})
		tipReq := httptest.NewRequest(
			http.MethodPost,
			"/api/v1/live/highlights/"+hl.ID+"/tips",
			bytes.NewReader(tipBody),
		)
		tipReq.Header.Set("Content-Type", "application/json")
		tipReq.Header.Set("X-Device-Token", deviceToken)
		tipRec := httptest.NewRecorder()
		mux.ServeHTTP(tipRec, tipReq)
		if tipRec.Code != http.StatusBadRequest {
			t.Fatalf("expected 400 for invalid tip %q, got %d (%s)", badTip, tipRec.Code, tipRec.Body.String())
		}
	}

	// 3. Valid tip with XSS payload -> stripped via bluemonday.StrictPolicy(), saved clean!
	validTipReq := httptest.NewRequest(
		http.MethodPost,
		"/api/v1/live/highlights/"+hl.ID+"/tips",
		strings.NewReader(`{
			"tip":"<script>alert(1)</script> Izvor rece chiar la bifurcație",
			"seasonTag":"summer"
		}`),
	)
	validTipReq.Header.Set("Content-Type", "application/json")
	validTipReq.Header.Set("X-Device-Token", deviceToken)
	validTipRec := httptest.NewRecorder()
	mux.ServeHTTP(validTipRec, validTipReq)
	if validTipRec.Code != http.StatusOK {
		t.Fatalf("valid tip status = %d, want 200: %s", validTipRec.Code, validTipRec.Body.String())
	}

	var tipResp struct {
		Tip TrailHighlightTipDto `json:"tip"`
	}
	if err := json.Unmarshal(validTipRec.Body.Bytes(), &tipResp); err != nil {
		t.Fatalf("unmarshal tip: %v", err)
	}
	if tipResp.Tip.Tip != "Izvor rece chiar la bifurcație" {
		t.Fatalf("sanitized tip = %q, want %q", tipResp.Tip.Tip, "Izvor rece chiar la bifurcație")
	}

	// 4. Optional tip on POST /trail/{id}/highlights with < 4 words -> 400.
	shortInitTipReq := httptest.NewRequest(
		http.MethodPost,
		"/api/v1/live/trail/"+trailID+"/highlights",
		strings.NewReader(`{"category":"viewpoint","title":"Belvedere","lat":45.41,"lon":25.51,"tip":"Prea scurt"}`),
	)
	shortInitTipReq.Header.Set("Content-Type", "application/json")
	shortInitTipReq.Header.Set("X-Device-Token", deviceToken)
	shortInitTipRec := httptest.NewRecorder()
	mux.ServeHTTP(shortInitTipRec, shortInitTipReq)
	if shortInitTipRec.Code != http.StatusBadRequest {
		t.Fatalf("expected 400 for <4 word initial tip on highlight, got %d (%s)", shortInitTipRec.Code, shortInitTipRec.Body.String())
	}

	// 5. GET /live/trail/{id}/highlights requires X-Internal-Secret; public /api/v1/live works without device token.
	unauthInternal := httptest.NewRequest(http.MethodGet, "/live/trail/"+trailID+"/highlights", nil)
	unauthRec := httptest.NewRecorder()
	mux.ServeHTTP(unauthRec, unauthInternal)
	if unauthRec.Code != http.StatusUnauthorized {
		t.Fatalf("internal GET without secret = %d, want 401", unauthRec.Code)
	}

	pubGetReq := httptest.NewRequest(http.MethodGet, "/api/v1/live/trail/"+trailID+"/highlights", nil)
	pubGetRec := httptest.NewRecorder()
	mux.ServeHTTP(pubGetRec, pubGetReq)
	if pubGetRec.Code != http.StatusOK {
		t.Fatalf("public GET highlights = %d, want 200: %s", pubGetRec.Code, pubGetRec.Body.String())
	}
	var getBody struct {
		TrailID        string              `json:"trailId"`
		Highlights     []TrailHighlightDto `json:"highlights"`
		TrailViewCount int                 `json:"trailViewCount"`
	}
	if err := json.Unmarshal(pubGetRec.Body.Bytes(), &getBody); err != nil {
		t.Fatalf("unmarshal GET highlights: %v", err)
	}
	if len(getBody.Highlights) != 1 || len(getBody.Highlights[0].Tips) != 1 {
		t.Fatalf("expected 1 highlight with 1 tip, got %+v", getBody.Highlights)
	}
	if getBody.Highlights[0].Tips[0].Tip != "Izvor rece chiar la bifurcație" {
		t.Fatalf("GET returned unsanitized tip: %q", getBody.Highlights[0].Tips[0].Tip)
	}
}

func TestTrailHighlightsGpsVerifiedAntiSpoofing(t *testing.T) {
	app, mux, _ := buildHighlightsPublicMux(t)
	_, aliceActor, aliceJWT := seedHighlightsUserAndActor(t, app, "alice")
	_, bobActor, bobJWT := seedHighlightsUserAndActor(t, app, "bob")

	trail := seedTrailWithGpx(t, app, aliceActor.Id)

	// Alice has a verified summit_log on this trail; Bob only has an unverified log.
	logsCol, err := app.FindCollectionByNameOrId("summit_logs")
	if err != nil {
		t.Fatalf("find summit_logs: %v", err)
	}
	aliceLog := core.NewRecord(logsCol)
	aliceLog.Set("trail", trail.Id)
	aliceLog.Set("author", aliceActor.Id)
	aliceLog.Set("gps_verified", true)
	if err := app.Save(aliceLog); err != nil {
		t.Fatalf("save alice verified summit_log: %v", err)
	}
	bobLog := core.NewRecord(logsCol)
	bobLog.Set("trail", trail.Id)
	bobLog.Set("author", bobActor.Id)
	bobLog.Set("gps_verified", false)
	bobLog.Set("ascent_verified", false)
	if err := app.Save(bobLog); err != nil {
		t.Fatalf("save bob unverified summit_log: %v", err)
	}

	postHL := func(jwtToken, devToken string, payload map[string]any) TrailHighlightDto {
		t.Helper()
		b, _ := json.Marshal(payload)
		req := httptest.NewRequest(http.MethodPost, "/api/v1/live/trail/"+trail.Id+"/highlights", bytes.NewReader(b))
		req.Header.Set("Content-Type", "application/json")
		req.Header.Set("X-Device-Token", devToken)
		if jwtToken != "" {
			req.Header.Set("Authorization", "Bearer "+jwtToken)
		}
		// Spoof X-Actor-Id to verify wrapPublicLiveRoute strips it!
		req.Header.Set("X-Actor-Id", aliceActor.Id)
		rec := httptest.NewRecorder()
		mux.ServeHTTP(rec, req)
		if rec.Code != http.StatusOK {
			t.Fatalf("POST highlight status = %d: %s", rec.Code, rec.Body.String())
		}
		var out struct {
			Highlight TrailHighlightDto `json:"highlight"`
		}
		if err := json.Unmarshal(rec.Body.Bytes(), &out); err != nil {
			t.Fatal(err)
		}
		return out.Highlight
	}

	// 1. Bob sends gpsVerified: true + spoofed X-Actor-Id at coords ~5 km from GPX -> MUST be gpsVerified: false!
	spoofedBob := postHL(bobJWT, strings.Repeat("b", 64), map[string]any{
		"category":    "viewpoint",
		"title":       "Belvedere fals",
		"lat":         45.4500,
		"lon":         25.6000,
		"gpsVerified": true,
	})
	if spoofedBob.GpsVerified {
		t.Fatalf("anti-spoofing failed: Bob far from GPX with gpsVerified:true got gpsVerified=true")
	}

	// 2. Anonymous hiker sends gpsVerified: true ~80m from GPX (45.4050, 25.50105) -> MUST be gpsVerified: false!
	farAnon := postHL("", strings.Repeat("c", 64), map[string]any{
		"category":    "hazard",
		"title":       "Zona alunecoasa",
		"lat":         45.4050,
		"lon":         25.50105,
		"gpsVerified": true,
	})
	if farAnon.GpsVerified {
		t.Fatalf("expected >50m from GPX without summit_log to be gpsVerified=false")
	}

	// 3. Anonymous hiker sends gpsVerified: false at midpoint ~15m from GPX segment (45.4050, 25.50019) -> MUST be gpsVerified: true!
	nearAnon := postHL("", strings.Repeat("d", 64), map[string]any{
		"category":    "spring",
		"title":       "Izvor pe segment",
		"lat":         45.4050,
		"lon":         25.50019,
		"gpsVerified": false,
	})
	if !nearAnon.GpsVerified {
		t.Fatalf("expected <=50m from GPX segment to set server-side gpsVerified=true")
	}
	if nearAnon.AlongTrackStartM < 400 || nearAnon.AlongTrackStartM > 700 {
		t.Fatalf("expected computed alongTrackStartM near ~556m, got %v", nearAnon.AlongTrackStartM)
	}

	// 4. Alice has verified summit_log -> even with gpsVerified: false and coordinates far from vertex, server sets gpsVerified=true!
	aliceHL := postHL(aliceJWT, strings.Repeat("a", 64), map[string]any{
		"category":    "summit",
		"title":       "Varf confirmat",
		"lat":         45.4500,
		"lon":         25.6000,
		"gpsVerified": false,
	})
	if !aliceHL.GpsVerified {
		t.Fatalf("expected author with verified summit_log to get gpsVerified=true")
	}

	// 5. Trail View multipart upload anti-spoofing:
	// - Bob uploads with gpsVerified="true" far from GPX -> false
	// - Anonymous uploads <= 50m from GPX with gpsVerified="false" -> true
	// - Alice uploads with verified summit_log -> true
	jpegBytes := makeSampleJpeg(t, 64, 64)
	postTV := func(jwtToken, devToken, lat, lon, spoofFlag string) TrailViewPhotoDto {
		t.Helper()
		req := buildTrailViewMultipartRequest(t, "/api/v1/live/trail/"+trail.Id+"/trail-view", map[string]string{
			"lat":           lat,
			"lon":           lon,
			"capturedMonth": "7",
			"caption":       "Vedere clara",
			"gpsVerified":   spoofFlag,
		}, "tv.jpg", "image/jpeg", jpegBytes)
		req.Header.Set("X-Device-Token", devToken)
		if jwtToken != "" {
			req.Header.Set("Authorization", "Bearer "+jwtToken)
		}
		rec := httptest.NewRecorder()
		mux.ServeHTTP(rec, req)
		if rec.Code != http.StatusOK {
			t.Fatalf("POST trail-view status = %d: %s", rec.Code, rec.Body.String())
		}
		var out struct {
			Photo TrailViewPhotoDto `json:"photo"`
		}
		if err := json.Unmarshal(rec.Body.Bytes(), &out); err != nil {
			t.Fatal(err)
		}
		return out.Photo
	}

	tvBob := postTV(bobJWT, strings.Repeat("b", 64), "45.4500", "25.6000", "true")
	if tvBob.GpsVerified {
		t.Fatalf("expected trail-view photo far from GPX without verified summit_log to be gpsVerified=false")
	}
	tvNear := postTV("", strings.Repeat("e", 64), "45.4050", "25.50019", "false")
	if !tvNear.GpsVerified {
		t.Fatalf("expected trail-view photo <=50m from GPX to be gpsVerified=true")
	}
	tvAlice := postTV(aliceJWT, strings.Repeat("a", 64), "45.4500", "25.6000", "false")
	if !tvAlice.GpsVerified {
		t.Fatalf("expected trail-view photo from verified summit_log author to be gpsVerified=true")
	}

	// 6. Tip anti-spoofing: Bob posts tip with gpsVerified:true (no coords, no verified summit_log) -> false; Alice -> true.
	bobTipReq := httptest.NewRequest(
		http.MethodPost,
		"/api/v1/live/highlights/"+nearAnon.ID+"/tips",
		strings.NewReader(`{"tip":"Apa curge foarte bine aici","gpsVerified":true}`),
	)
	bobTipReq.Header.Set("Content-Type", "application/json")
	bobTipReq.Header.Set("X-Device-Token", strings.Repeat("b", 64))
	bobTipReq.Header.Set("Authorization", "Bearer "+bobJWT)
	bobTipRec := httptest.NewRecorder()
	mux.ServeHTTP(bobTipRec, bobTipReq)
	if bobTipRec.Code != http.StatusOK {
		t.Fatalf("bob tip status = %d: %s", bobTipRec.Code, bobTipRec.Body.String())
	}
	var bobTipOut struct {
		Tip TrailHighlightTipDto `json:"tip"`
	}
	_ = json.Unmarshal(bobTipRec.Body.Bytes(), &bobTipOut)
	if bobTipOut.Tip.GpsVerified {
		t.Fatalf("expected unverified tip to force gpsVerified=false")
	}

	aliceTipReq := httptest.NewRequest(
		http.MethodPost,
		"/api/v1/live/highlights/"+nearAnon.ID+"/tips",
		strings.NewReader(`{"tip":"Confirm izvorul curge si toamna","gpsVerified":false}`),
	)
	aliceTipReq.Header.Set("Content-Type", "application/json")
	aliceTipReq.Header.Set("X-Device-Token", strings.Repeat("a", 64))
	aliceTipReq.Header.Set("Authorization", "Bearer "+aliceJWT)
	aliceTipRec := httptest.NewRecorder()
	mux.ServeHTTP(aliceTipRec, aliceTipReq)
	if aliceTipRec.Code != http.StatusOK {
		t.Fatalf("alice tip status = %d: %s", aliceTipRec.Code, aliceTipRec.Body.String())
	}
	var aliceTipOut struct {
		Tip TrailHighlightTipDto `json:"tip"`
	}
	_ = json.Unmarshal(aliceTipRec.Body.Bytes(), &aliceTipOut)
	if !aliceTipOut.Tip.GpsVerified {
		t.Fatalf("expected Alice verified summit_log tip to get gpsVerified=true")
	}
}

func TestTrailHighlightsSingleVotePerActorAndAutoHideAt3Reports(t *testing.T) {
	app, mux, _ := buildHighlightsPublicMux(t)
	_, _, aliceJWT := seedHighlightsUserAndActor(t, app, "alicevote")
	trailID := "trail-vote-test"

	// Create 2 highlights (one to test auto-hide, one to test tip auto-hide) + 1 photo.
	createHL := func(title, tip string) TrailHighlightDto {
		t.Helper()
		body, _ := json.Marshal(map[string]any{
			"category": "viewpoint",
			"title":    title,
			"lat":      45.41,
			"lon":      25.54,
			"tip":      tip,
		})
		req := httptest.NewRequest(http.MethodPost, "/api/v1/live/trail/"+trailID+"/highlights", bytes.NewReader(body))
		req.Header.Set("Content-Type", "application/json")
		req.Header.Set("X-Device-Token", strings.Repeat("1", 64))
		rec := httptest.NewRecorder()
		mux.ServeHTTP(rec, req)
		if rec.Code != http.StatusOK {
			t.Fatalf("create hl status = %d: %s", rec.Code, rec.Body.String())
		}
		var out struct {
			Highlight TrailHighlightDto `json:"highlight"`
		}
		_ = json.Unmarshal(rec.Body.Bytes(), &out)
		return out.Highlight
	}

	hlHide := createHL("Reper de ascuns", "")
	hlKeep := createHL("Reper cu sfat ascuns", "Sfat util chiar pe creasta")
	tipID := hlKeep.Tips[0].ID

	tvReq := buildTrailViewMultipartRequest(t, "/api/v1/live/trail/"+trailID+"/trail-view", map[string]string{
		"lat":           "45.41",
		"lon":           "25.54",
		"capturedMonth": "8",
	}, "photo.jpg", "image/jpeg", makeSampleJpeg(t, 32, 32))
	tvReq.Header.Set("X-Device-Token", strings.Repeat("1", 64))
	tvRec := httptest.NewRecorder()
	mux.ServeHTTP(tvRec, tvReq)
	if tvRec.Code != http.StatusOK {
		t.Fatalf("create tv status = %d: %s", tvRec.Code, tvRec.Body.String())
	}
	var tvOut struct {
		Photo TrailViewPhotoDto `json:"photo"`
	}
	_ = json.Unmarshal(tvRec.Body.Bytes(), &tvOut)

	vote := func(jwtToken, devToken, targetType, targetID, voteVal, reason string) voteHighlightResponse {
		t.Helper()
		b, _ := json.Marshal(map[string]any{
			"targetType": targetType,
			"targetId":   targetID,
			"vote":       voteVal,
			"reason":     reason,
		})
		req := httptest.NewRequest(http.MethodPost, "/api/v1/live/highlights/vote", bytes.NewReader(b))
		req.Header.Set("Content-Type", "application/json")
		req.Header.Set("X-Device-Token", devToken)
		if jwtToken != "" {
			req.Header.Set("Authorization", "Bearer "+jwtToken)
		}
		rec := httptest.NewRecorder()
		mux.ServeHTTP(rec, req)
		if rec.Code != http.StatusOK {
			t.Fatalf("vote(%s,%s,%s) status = %d: %s", targetType, targetID, voteVal, rec.Code, rec.Body.String())
		}
		var resp voteHighlightResponse
		if err := json.Unmarshal(rec.Body.Bytes(), &resp); err != nil {
			t.Fatal(err)
		}
		return resp
	}

	// 1. Same device votes "up" twice -> upvotes remains 1.
	v1 := vote("", strings.Repeat("a", 64), "highlight", hlHide.ID, "up", "")
	v2 := vote("", strings.Repeat("a", 64), "highlight", hlHide.ID, "up", "")
	if v1.Upvotes != 1 || v2.Upvotes != 1 {
		t.Fatalf("expected single upvote per device, got %d then %d", v1.Upvotes, v2.Upvotes)
	}

	// 2. Same authenticated user (Alice) votes "up" across two DIFFERENT device tokens -> upvotes increases only ONCE (to 2)!
	va1 := vote(aliceJWT, strings.Repeat("b", 64), "highlight", hlHide.ID, "up", "")
	va2 := vote(aliceJWT, strings.Repeat("c", 64), "highlight", hlHide.ID, "up", "")
	if va1.Upvotes != 2 || va2.Upvotes != 2 {
		t.Fatalf("expected single upvote per authenticated actor across devices, got %d then %d", va1.Upvotes, va2.Upvotes)
	}

	// 3. Same reporter voting "report" 3 times only counts as 1 -> hidden stays false!
	for i := 0; i < 3; i++ {
		r := vote("", strings.Repeat("d", 64), "highlight", hlHide.ID, "report", "wrong_position")
		if r.ReportCount != 1 || r.Hidden {
			t.Fatalf("duplicate reporter should stay reportCount=1, hidden=false; got count=%d hidden=%v", r.ReportCount, r.Hidden)
		}
	}

	// 4. 2nd unique reporter -> reportCount=2, hidden=false.
	r2 := vote("", strings.Repeat("e", 64), "highlight", hlHide.ID, "report", "outdated")
	if r2.ReportCount != 2 || r2.Hidden {
		t.Fatalf("expected 2nd reporter reportCount=2 hidden=false, got count=%d hidden=%v", r2.ReportCount, r2.Hidden)
	}

	// 5. 3rd unique reporter -> reportCount=3, hidden=true automatically!
	r3 := vote("", strings.Repeat("f", 64), "highlight", hlHide.ID, "report", "access_blocked")
	if r3.ReportCount != 3 || !r3.Hidden {
		t.Fatalf("expected 3rd reporter to trigger auto-hide (reportCount=3, hidden=true), got count=%d hidden=%v", r3.ReportCount, r3.Hidden)
	}

	// Verify GET /api/v1/live/trail/{id}/highlights returns trailViewCount == 1 before photo is hidden.
	preGetReq := httptest.NewRequest(http.MethodGet, "/api/v1/live/trail/"+trailID+"/highlights", nil)
	preGetRec := httptest.NewRecorder()
	mux.ServeHTTP(preGetRec, preGetReq)
	if preGetRec.Code != http.StatusOK {
		t.Fatalf("pre-hide GET highlights status = %d: %s", preGetRec.Code, preGetRec.Body.String())
	}
	var preGetOut struct {
		TrailViewCount int `json:"trailViewCount"`
	}
	_ = json.Unmarshal(preGetRec.Body.Bytes(), &preGetOut)
	if preGetOut.TrailViewCount != 1 {
		t.Fatalf("expected trailViewCount=1 before photo hidden, got %d", preGetOut.TrailViewCount)
	}

	// Also auto-hide tipID and tvOut.Photo.ID via 3 distinct report actors!
	for _, tok := range []string{strings.Repeat("d", 64), strings.Repeat("e", 64), strings.Repeat("f", 64)} {
		vote("", tok, "tip", tipID, "report", "outdated")
		vote("", tok, "photo", tvOut.Photo.ID, "report", "access_blocked")
	}

	// Verify GET /api/v1/live/trail/{id}/highlights excludes hidden highlight, hidden tip, and hidden photo!
	getReq := httptest.NewRequest(http.MethodGet, "/api/v1/live/trail/"+trailID+"/highlights", nil)
	getRec := httptest.NewRecorder()
	mux.ServeHTTP(getRec, getReq)
	if getRec.Code != http.StatusOK {
		t.Fatalf("GET highlights status = %d: %s", getRec.Code, getRec.Body.String())
	}
	var getOut struct {
		Highlights     []TrailHighlightDto `json:"highlights"`
		TrailViewCount int                 `json:"trailViewCount"`
	}
	_ = json.Unmarshal(getRec.Body.Bytes(), &getOut)
	if len(getOut.Highlights) != 1 || getOut.Highlights[0].ID != hlKeep.ID {
		t.Fatalf("expected only %s visible after 3 reports, got %+v", hlKeep.ID, getOut.Highlights)
	}
	if len(getOut.Highlights[0].Tips) != 0 {
		t.Fatalf("expected hidden tip removed from GET highlights, got %+v", getOut.Highlights[0].Tips)
	}
	if getOut.TrailViewCount != 0 {
		t.Fatalf("expected trailViewCount=0 after photo auto-hidden, got %d", getOut.TrailViewCount)
	}
}

func TestTrailViewSeasonFilteringOrderingAndUploadValidation(t *testing.T) {
	app, mux, _ := buildHighlightsPublicMux(t)
	trailID := "trail-seasons-test"

	dirtyJpeg := injectFakeApp1ExifAndComment(t, makeSampleJpeg(t, 320, 240))
	dirtyPng := makeSamplePNGWithTextChunk(t)
	dirtyWebP := func() []byte {
		var body bytes.Buffer
		body.WriteString("WEBP")
		body.WriteString("VP8L")
		body.Write([]byte{0x08, 0x00, 0x00, 0x00, 0x2f, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00})
		body.WriteString("EXIF")
		body.Write([]byte{0x0a, 0x00, 0x00, 0x00})
		body.WriteString("SECRET_GPS")
		var out bytes.Buffer
		out.WriteString("RIFF")
		sz := uint32(body.Len())
		out.Write([]byte{byte(sz), byte(sz >> 8), byte(sz >> 16), byte(sz >> 24)})
		out.Write(body.Bytes())
		return out.Bytes()
	}()

	// Validation rejections:
	// 1. SVG payload rejected (400)
	svgReq := buildTrailViewMultipartRequest(t, "/api/v1/live/trail/"+trailID+"/trail-view", map[string]string{
		"lat": "45.4", "lon": "25.5", "capturedMonth": "6",
	}, "attack.svg", "image/svg+xml", []byte(`<svg xmlns="http://www.w3.org/2000/svg"><script>alert(1)</script></svg>`))
	svgReq.Header.Set("X-Device-Token", strings.Repeat("1", 64))
	svgRec := httptest.NewRecorder()
	mux.ServeHTTP(svgRec, svgReq)
	if svgRec.Code != http.StatusBadRequest {
		t.Fatalf("SVG upload status = %d, want 400: %s", svgRec.Code, svgRec.Body.String())
	}

	// 2. Spoofed PDF rejected (400)
	pdfReq := buildTrailViewMultipartRequest(t, "/api/v1/live/trail/"+trailID+"/trail-view", map[string]string{
		"lat": "45.4", "lon": "25.5", "capturedMonth": "6",
	}, "fake.jpg", "image/jpeg", []byte("%PDF-1.7 fake"))
	pdfReq.Header.Set("X-Device-Token", strings.Repeat("1", 64))
	pdfRec := httptest.NewRecorder()
	mux.ServeHTTP(pdfRec, pdfReq)
	if pdfRec.Code != http.StatusBadRequest {
		t.Fatalf("PDF upload status = %d, want 400", pdfRec.Code)
	}

	// 3. Invalid captured_month (0 or 13) rejected (400)
	for _, badMonth := range []string{"0", "13", "abc"} {
		mReq := buildTrailViewMultipartRequest(t, "/api/v1/live/trail/"+trailID+"/trail-view", map[string]string{
			"lat": "45.4", "lon": "25.5", "capturedMonth": badMonth,
		}, "p.jpg", "image/jpeg", dirtyJpeg)
		mReq.Header.Set("X-Device-Token", strings.Repeat("1", 64))
		mRec := httptest.NewRecorder()
		mux.ServeHTTP(mRec, mReq)
		if mRec.Code != http.StatusBadRequest {
			t.Fatalf("capturedMonth=%q status = %d, want 400", badMonth, mRec.Code)
		}
	}

	// Upload 12 photos (months 1..12) using JPEG, PNG, and WebP.
	type uploadedInfo struct {
		month int
		dto   TrailViewPhotoDto
	}
	uploads := make(map[int]TrailViewPhotoDto)
	alongByMonth := map[int]string{
		12: "800",
		1:  "300",
		2:  "300", // same alongTrackM as month 1, will upvote month 2 so it sorts before month 1!
		3:  "100",
		4:  "200",
		5:  "300",
		6:  "400",
		7:  "500",
		8:  "600",
		9:  "700",
		10: "800",
		11: "900",
	}

	for m := 1; m <= 12; m++ {
		var fname, ct string
		var payload []byte
		switch m % 3 {
		case 0:
			fname, ct, payload = "m.jpg", "image/jpeg", dirtyJpeg
		case 1:
			fname, ct, payload = "m.png", "image/png", dirtyPng
		default:
			fname, ct, payload = "m.webp", "image/webp", dirtyWebP
		}
		req := buildTrailViewMultipartRequest(t, "/api/v1/live/trail/"+trailID+"/trail-view", map[string]string{
			"lat":           "45.4100",
			"lon":           "25.5400",
			"alongTrackM":   alongByMonth[m],
			"capturedMonth": string(rune('0'+m/10)) + string(rune('0'+m%10)),
			"caption":       "<b>Sezon</b> foto",
		}, fname, ct, payload)
		if m < 10 {
			// Also cover snake_case captured_month & 1-digit format
			req = buildTrailViewMultipartRequest(t, "/api/v1/live/trail/"+trailID+"/trail-view", map[string]string{
				"lat":            "45.4100",
				"lon":            "25.5400",
				"alongTrackM":    alongByMonth[m],
				"captured_month": string(rune('0' + m)),
				"caption":        "<b>Sezon</b> foto",
			}, fname, ct, payload)
		}
		req.Header.Set("X-Device-Token", strings.Repeat(string(rune('a'+m-1)), 64))
		rec := httptest.NewRecorder()
		mux.ServeHTTP(rec, req)
		if rec.Code != http.StatusOK {
			t.Fatalf("upload month %d (%s) status = %d: %s", m, fname, rec.Code, rec.Body.String())
		}
		var out struct {
			Photo TrailViewPhotoDto `json:"photo"`
		}
		if err := json.Unmarshal(rec.Body.Bytes(), &out); err != nil {
			t.Fatal(err)
		}
		if out.Photo.Caption != "Sezon foto" {
			t.Fatalf("caption not sanitized: %q", out.Photo.Caption)
		}
		uploads[m] = out.Photo

		// Verify stored file on disk has zero EXIF/GPS/tEXt metadata.
		dbRec, err := app.FindRecordById("trail_view_photos", out.Photo.ID)
		if err != nil {
			t.Fatal(err)
		}
		storedPath := filepath.Join(app.DataDir(), "storage", dbRec.Collection().Id, dbRec.Id, dbRec.GetString("photo"))
		storedBytes, err := os.ReadFile(storedPath)
		if err != nil {
			t.Fatalf("read stored photo: %v", err)
		}
		if bytes.Contains(storedBytes, []byte("SECRET_GPS")) || bytes.Contains(storedBytes, []byte("SECRET_PNG_GPS")) || bytes.Contains(storedBytes, []byte("Exif")) {
			t.Fatalf("stored trail_view_photos file for month %d leaked EXIF/metadata!", m)
		}
	}

	// Upvote month 2 twice from distinct actors so month 2 (300m, 2 upvotes) sorts before month 1 (300m, 0 upvotes).
	for _, tok := range []string{strings.Repeat("x", 64), strings.Repeat("y", 64)} {
		vReq := httptest.NewRequest(
			http.MethodPost,
			"/api/v1/live/highlights/vote",
			strings.NewReader(`{"targetType":"photo","targetId":"`+uploads[2].ID+`","vote":"up"}`),
		)
		vReq.Header.Set("Content-Type", "application/json")
		vReq.Header.Set("X-Device-Token", tok)
		vRec := httptest.NewRecorder()
		mux.ServeHTTP(vRec, vReq)
		if vRec.Code != http.StatusOK {
			t.Fatalf("upvote month 2 status = %d: %s", vRec.Code, vRec.Body.String())
		}
	}

	// Verify season filtering & ordering!
	assertSeasonMonths := func(season string, wantMonths []int) {
		t.Helper()
		req := httptest.NewRequest(http.MethodGet, "/api/v1/live/trail/"+trailID+"/trail-view?season="+season, nil)
		rec := httptest.NewRecorder()
		mux.ServeHTTP(rec, req)
		if rec.Code != http.StatusOK {
			t.Fatalf("GET trail-view?season=%s status = %d: %s", season, rec.Code, rec.Body.String())
		}
		var resp struct {
			Photos []TrailViewPhotoDto `json:"photos"`
		}
		if err := json.Unmarshal(rec.Body.Bytes(), &resp); err != nil {
			t.Fatal(err)
		}
		if len(resp.Photos) != len(wantMonths) {
			t.Fatalf("season=%s returned %d photos, want %d", season, len(resp.Photos), len(wantMonths))
		}
		for i, wantM := range wantMonths {
			if resp.Photos[i].CapturedMonth != wantM {
				t.Fatalf("season=%s photo[%d] month = %d, want %d", season, i, resp.Photos[i].CapturedMonth, wantM)
			}
		}
	}

	assertSeasonMonths("winter", []int{2, 1, 12}) // 300m(2 up), 300m(0 up), 800m
	assertSeasonMonths("spring", []int{3, 4, 5})
	assertSeasonMonths("summer", []int{6, 7, 8})
	assertSeasonMonths("autumn", []int{9, 10, 11})

	// "all" returns all 12 photos.
	allReq := httptest.NewRequest(http.MethodGet, "/api/v1/live/trail/"+trailID+"/trail-view?season=all", nil)
	allRec := httptest.NewRecorder()
	mux.ServeHTTP(allRec, allReq)
	if allRec.Code != http.StatusOK {
		t.Fatalf("GET season=all status = %d", allRec.Code)
	}
	var allResp struct {
		Photos []TrailViewPhotoDto `json:"photos"`
	}
	_ = json.Unmarshal(allRec.Body.Bytes(), &allResp)
	if len(allResp.Photos) != 12 {
		t.Fatalf("season=all returned %d photos, want 12", len(allResp.Photos))
	}

	// Verify thumbnail serving for JPEG trail_view_photos via /api/v1/files/trail_view_photos/{id}/{file}?thumb=300x300
	thumbReq := httptest.NewRequest(http.MethodGet, uploads[3].PhotoThumbUrl, nil)
	thumbRec := httptest.NewRecorder()
	mux.ServeHTTP(thumbRec, thumbReq)
	if thumbRec.Code != http.StatusOK || thumbRec.Body.Len() == 0 {
		t.Fatalf("GET %s status = %d len=%d", uploads[3].PhotoThumbUrl, thumbRec.Code, thumbRec.Body.Len())
	}

	// Verify 64 KiB JSON cap on public POST /api/v1/live/trail/{id}/highlights -> 413
	bigReq := httptest.NewRequest(
		http.MethodPost,
		"/api/v1/live/trail/"+trailID+"/highlights",
		strings.NewReader(`{"category":"spring","lat":45.4,"lon":25.5,"title":"`+strings.Repeat("x", 70<<10)+`"}`),
	)
	bigReq.Header.Set("Content-Type", "application/json")
	bigReq.Header.Set("X-Device-Token", strings.Repeat("z", 64))
	bigRec := httptest.NewRecorder()
	mux.ServeHTTP(bigRec, bigReq)
	if bigRec.Code != http.StatusRequestEntityTooLarge {
		t.Fatalf("expected 413 on >64 KiB JSON highlight, got %d (%s)", bigRec.Code, bigRec.Body.String())
	}

	// Verify GET /api/v1/live/trail/{id}/highlights reports trailViewCount == 12.
	hlGetReq := httptest.NewRequest(http.MethodGet, "/api/v1/live/trail/"+trailID+"/highlights", nil)
	hlGetRec := httptest.NewRecorder()
	mux.ServeHTTP(hlGetRec, hlGetReq)
	if hlGetRec.Code != http.StatusOK {
		t.Fatalf("GET highlights status = %d", hlGetRec.Code)
	}
	var hlGetOut struct {
		TrailViewCount int `json:"trailViewCount"`
	}
	_ = json.Unmarshal(hlGetRec.Body.Bytes(), &hlGetOut)
	if hlGetOut.TrailViewCount != 12 {
		t.Fatalf("expected trailViewCount=12, got %d", hlGetOut.TrailViewCount)
	}
}

func TestTrailHighlightsInternalProxyRoutesSegmentsAndSizeLimit(t *testing.T) {
	_, mux, _ := buildHighlightsPublicMux(t)
	trailID := "trail-internal-proxy"

	// 1. Segment highlight via internal /live/trail/{id}/highlights with X-Internal-Secret + X-Device-Hash.
	segReq := httptest.NewRequest(
		http.MethodPost,
		"/live/trail/"+trailID+"/highlights",
		strings.NewReader(`{
			"kind":"segment",
			"category":"exposed_ridge",
			"title":"Creasta matematica",
			"lat":45.41,
			"lon":25.54,
			"alongTrackStartM":1800,
			"alongTrackEndM":2450,
			"tip":"Pasaj expus cu lanturi pe creasta"
		}`),
	)
	segReq.Header.Set("Content-Type", "application/json")
	segReq.Header.Set("X-Internal-Secret", testLiveSecret)
	segReq.Header.Set("X-Device-Hash", "internal-dev-1")
	segRec := httptest.NewRecorder()
	mux.ServeHTTP(segRec, segReq)
	if segRec.Code != http.StatusOK {
		t.Fatalf("internal POST highlight status = %d: %s", segRec.Code, segRec.Body.String())
	}
	var segOut struct {
		Highlight TrailHighlightDto `json:"highlight"`
	}
	_ = json.Unmarshal(segRec.Body.Bytes(), &segOut)
	if segOut.Highlight.Kind != "segment" || segOut.Highlight.AlongTrackStartM != 1800 || segOut.Highlight.AlongTrackEndM != 2450 {
		t.Fatalf("unexpected segment highlight DTO: %+v", segOut.Highlight)
	}

	// 2. Internal GET highlights + internal POST tip + internal GET trail-view + internal POST vote.
	getReq := httptest.NewRequest(http.MethodGet, "/live/trail/"+trailID+"/highlights", nil)
	getReq.Header.Set("X-Internal-Secret", testLiveSecret)
	getRec := httptest.NewRecorder()
	mux.ServeHTTP(getRec, getReq)
	if getRec.Code != http.StatusOK {
		t.Fatalf("internal GET highlights status = %d: %s", getRec.Code, getRec.Body.String())
	}

	tipReq := httptest.NewRequest(
		http.MethodPost,
		"/live/highlights/"+segOut.Highlight.ID+"/tips",
		strings.NewReader(`{"tip":"Iarna sunt necesari coltarii pe portiune","seasonTag":"winter"}`),
	)
	tipReq.Header.Set("Content-Type", "application/json")
	tipReq.Header.Set("X-Internal-Secret", testLiveSecret)
	tipReq.Header.Set("X-Device-Hash", "internal-dev-2")
	tipRec := httptest.NewRecorder()
	mux.ServeHTTP(tipRec, tipReq)
	if tipRec.Code != http.StatusOK {
		t.Fatalf("internal POST tip status = %d: %s", tipRec.Code, tipRec.Body.String())
	}

	voteReq := httptest.NewRequest(
		http.MethodPost,
		"/live/highlights/vote",
		strings.NewReader(`{"targetType":"highlight","targetId":"`+segOut.Highlight.ID+`","vote":"up"}`),
	)
	voteReq.Header.Set("Content-Type", "application/json")
	voteReq.Header.Set("X-Internal-Secret", testLiveSecret)
	voteReq.Header.Set("X-Device-Hash", "internal-dev-2")
	voteRec := httptest.NewRecorder()
	mux.ServeHTTP(voteRec, voteReq)
	if voteRec.Code != http.StatusOK {
		t.Fatalf("internal POST vote status = %d: %s", voteRec.Code, voteRec.Body.String())
	}

	// 3. Oversized >5MB photo upload on POST /live/trail/{id}/trail-view -> 413 Request Entity Too Large.
	oversized := make([]byte, maxTrailViewPhotoBytes+1)
	oversized[0], oversized[1] = 0xFF, 0xD8
	overReq := buildTrailViewMultipartRequest(t, "/live/trail/"+trailID+"/trail-view", map[string]string{
		"lat":           "45.41",
		"lon":           "25.54",
		"capturedMonth": "5",
	}, "huge.jpg", "image/jpeg", oversized)
	overReq.Header.Set("X-Internal-Secret", testLiveSecret)
	overReq.Header.Set("X-Device-Hash", "internal-dev-1")
	overRec := httptest.NewRecorder()
	mux.ServeHTTP(overRec, overReq)
	if overRec.Code != http.StatusRequestEntityTooLarge {
		t.Fatalf("expected 413 for >5MB trail-view upload, got %d (%s)", overRec.Code, overRec.Body.String())
	}

	// 4. Internal GET /live/trail/{id}/trail-view works with X-Internal-Secret.
	tvGetReq := httptest.NewRequest(http.MethodGet, "/live/trail/"+trailID+"/trail-view?season=all", nil)
	tvGetReq.Header.Set("X-Internal-Secret", testLiveSecret)
	tvGetRec := httptest.NewRecorder()
	mux.ServeHTTP(tvGetRec, tvGetReq)
	if tvGetRec.Code != http.StatusOK {
		t.Fatalf("internal GET trail-view status = %d: %s", tvGetRec.Code, tvGetRec.Body.String())
	}
}

func TestGetTrailHighlightsBoundsTipsPerHighlightInSQLAndCachesPolyline(t *testing.T) {
	app := newRemoteRealSchemaApp(t)
	t.Setenv("POCKETBASE_PROXY_SECRET", testLiveSecret)

	trailsCol, err := app.FindCollectionByNameOrId("trails")
	if err != nil {
		t.Fatal(err)
	}
	actorsCol, err := app.FindCollectionByNameOrId("activitypub_actors")
	if err != nil {
		t.Fatal(err)
	}
	actor := core.NewRecord(actorsCol)
	actor.Set("username", "tip-author")
	actor.Set("preferred_username", "tip-author")
	actor.Set("domain", "trasee.skillfy.ro")
	actor.Set("is_local", true)
	actor.Set("iri", "https://trasee.skillfy.ro/actors/tip-author")
	actor.Set("inbox", "https://trasee.skillfy.ro/actors/tip-author/inbox")
	actor.Set("public_key", "pem")
	if err := app.Save(actor); err != nil {
		t.Fatal(err)
	}

	trail := core.NewRecord(trailsCol)
	trail.Set("name", "Polyline Cached Trail")
	trail.Set("author", actor.Id)
	trail.Set("public", true)
	// Encoded polyline from (45.408, 25.542) to (45.430, 25.490)
	trail.Set("polyline", "gv`tG}`qzCsmC~iI")
	if err := app.Save(trail); err != nil {
		t.Fatal(err)
	}

	hlCol, _ := app.FindCollectionByNameOrId("trail_highlights")
	hl := core.NewRecord(hlCol)
	hl.Set("trail_id", trail.Id)
	hl.Set("category", "spring")
	hl.Set("title", "Izvor aglomerat")
	hl.Set("lat", 45.408)
	hl.Set("lon", 25.542)
	hl.Set("hidden", false)
	if err := app.Save(hl); err != nil {
		t.Fatal(err)
	}

	tipsCol, _ := app.FindCollectionByNameOrId("trail_highlight_tips")
	for i := 0; i < maxTipsPerHighlight+5; i++ {
		tip := core.NewRecord(tipsCol)
		tip.Set("highlight_id", hl.Id)
		tip.Set("author", actor.Id)
		tip.Set("tip", fmt.Sprintf("Tip number %d with enough words here", i))
		tip.Set("season_tag", "all")
		tip.Set("upvotes", i)
		tip.Set("hidden", false)
		if err := app.Save(tip); err != nil {
			t.Fatal(err)
		}
	}

	mux, handler := buildWatchTestMux(t, app, func() time.Time { return time.Now().UTC() })

	// Verify loadTrailTrackCoords uses trails.polyline and populates the shared bounded corridor cache.
	pts := loadTrailTrackCoords(app, handler.memoryStore(), trail.Id)
	if len(pts) < 2 {
		t.Fatalf("expected >=2 coords from polyline, got %d", len(pts))
	}
	if cached, ok := handler.memoryStore().GetTrailCorridor(trail.Id); !ok || len(cached) != len(pts) {
		t.Fatalf("expected polyline to be cached in LiveMemoryStore corridor LRU")
	}

	// Verify GET highlights returns exactly maxTipsPerHighlight (10) highest-upvoted tips in descending order.
	req := httptest.NewRequest(http.MethodGet, "/api/v1/live/trail/"+trail.Id+"/highlights", nil)
	rec := httptest.NewRecorder()
	mux.ServeHTTP(rec, req)
	if rec.Code != http.StatusOK {
		t.Fatalf("GET highlights = %d: %s", rec.Code, rec.Body.String())
	}
	var out struct {
		Highlights []TrailHighlightDto `json:"highlights"`
	}
	if err := json.Unmarshal(rec.Body.Bytes(), &out); err != nil {
		t.Fatal(err)
	}
	if len(out.Highlights) != 1 || len(out.Highlights[0].Tips) != maxTipsPerHighlight {
		t.Fatalf("expected 1 highlight with %d tips, got %+v", maxTipsPerHighlight, out.Highlights)
	}
	if out.Highlights[0].Tips[0].Upvotes != maxTipsPerHighlight+4 {
		t.Fatalf("top tip upvotes = %d, want %d", out.Highlights[0].Tips[0].Upvotes, maxTipsPerHighlight+4)
	}
}
