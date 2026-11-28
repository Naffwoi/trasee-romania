package routes

import (
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"pocketbase/services/live"
)

type crowdEndpointResponse struct {
	TrailID         string                   `json:"trailId"`
	WindowDays      int                      `json:"windowDays"`
	MinDevicesFloor int                      `json:"minDevicesFloor"`
	Hours           []live.HourlyCrowdBucket `json:"hours"`
}

func TestTrailCrowdEndpointsAuthPrivacyAndSummaryIntegration(t *testing.T) {
	mux, handler := buildPublicLiveTestMux(t, nil)

	now := time.Date(2026, 11, 26, 15, 0, 0, 0, time.UTC)
	handler.Now = func() time.Time { return now }

	// 1. Internal /live/trail/{id}/crowd requires X-Internal-Secret (401 without or with wrong secret).
	reqNoSecret := httptest.NewRequest(http.MethodGet, "/live/trail/trail-bucegi/crowd", nil)
	recNoSecret := httptest.NewRecorder()
	mux.ServeHTTP(recNoSecret, reqNoSecret)
	if recNoSecret.Code != http.StatusUnauthorized {
		t.Fatalf("GET /live/trail/{id}/crowd without secret = %d, want 401", recNoSecret.Code)
	}

	reqWrongSecret := httptest.NewRequest(http.MethodGet, "/live/trail/trail-bucegi/crowd", nil)
	reqWrongSecret.Header.Set("X-Internal-Secret", "wrong-secret")
	recWrongSecret := httptest.NewRecorder()
	mux.ServeHTTP(recWrongSecret, reqWrongSecret)
	if recWrongSecret.Code != http.StatusUnauthorized {
		t.Fatalf("GET /live/trail/{id}/crowd with wrong secret = %d, want 401", recWrongSecret.Code)
	}

	// 2. Seed 2 distinct devices in hour 9 (below privacy floor 3) -> crowd returns 24 zero buckets,
	//    and TrailSummary OMITS "hourlyCrowd" so empty/suppressed trails keep identical JSON shape.
	day1H9 := time.Date(2026, 11, 25, 9, 10, 0, 0, time.UTC)
	for _, dh := range []string{"secret-device-hash-001", "secret-device-hash-002"} {
		handler.Store.UpsertPresence(live.PresenceEntry{
			DeviceHash: dh,
			TrailID:    "trail-bucegi",
			Lat:        45.408123,
			Lon:        25.541987,
			LastSeen:   day1H9,
		})
	}

	sumBelowReq := httptest.NewRequest(http.MethodGet, "/live/trail/trail-bucegi/summary", nil)
	sumBelowReq.Header.Set("X-Internal-Secret", testLiveSecret)
	sumBelowRec := httptest.NewRecorder()
	mux.ServeHTTP(sumBelowRec, sumBelowReq)
	if sumBelowRec.Code != http.StatusOK {
		t.Fatalf("GET /live/trail/{id}/summary (below floor) = %d: %s", sumBelowRec.Code, sumBelowRec.Body.String())
	}
	var sumBelowMap map[string]any
	if err := json.Unmarshal(sumBelowRec.Body.Bytes(), &sumBelowMap); err != nil {
		t.Fatalf("unmarshal summary below floor: %v", err)
	}
	if _, hasHourly := sumBelowMap["hourlyCrowd"]; hasHourly {
		t.Fatalf("TrailSummary MUST omit hourlyCrowd when all hours are < 3, got: %s", sumBelowRec.Body.String())
	}

	// 3. Seed 3 distinct devices day 1 + 5 distinct devices day 2 in hour 10 -> avgHikers == 4.
	//    Also seed 6 devices 16 days ago in hour 7 -> must be excluded (>14d).
	day1H10 := time.Date(2026, 11, 24, 10, 15, 0, 0, time.UTC)
	day2H10 := time.Date(2026, 11, 25, 10, 30, 0, 0, time.UTC)
	staleH7 := time.Date(2026, 11, 10, 7, 0, 0, 0, time.UTC)
	for i := 1; i <= 3; i++ {
		handler.Store.UpsertPresence(live.PresenceEntry{
			DeviceHash: fmt.Sprintf("secret-hiker-d1-%d", i),
			TrailID:    "trail-bucegi",
			Lat:        45.411111,
			Lon:        25.544444,
			LastSeen:   day1H10,
		})
	}
	for i := 1; i <= 5; i++ {
		handler.Store.UpsertPresence(live.PresenceEntry{
			DeviceHash: fmt.Sprintf("secret-hiker-d2-%d", i),
			TrailID:    "trail-bucegi",
			Lat:        45.422222,
			Lon:        25.555555,
			LastSeen:   day2H10,
		})
	}
	for i := 1; i <= 6; i++ {
		handler.Store.UpsertPresence(live.PresenceEntry{
			DeviceHash: fmt.Sprintf("secret-hiker-stale-%d", i),
			TrailID:    "trail-bucegi",
			Lat:        45.433333,
			Lon:        25.566666,
			LastSeen:   staleH7,
		})
	}

	assertCrowdBody := func(label string, status int, raw []byte) {
		t.Helper()
		if status != http.StatusOK {
			t.Fatalf("%s status = %d, want 200 (body=%s)", label, status, raw)
		}
		bodyStr := string(raw)
		for _, forbidden := range []string{
			"secret-device-hash",
			"secret-hiker-",
			"deviceHash",
			"45.408",
			"45.411",
			"25.541",
			"25.544",
			"\"lat\"",
			"\"lon\"",
			"userId",
			"actorId",
		} {
			if strings.Contains(bodyStr, forbidden) {
				t.Fatalf("%s PRIVACY VIOLATION: response leaked %q: %s", label, forbidden, bodyStr)
			}
		}

		var resp crowdEndpointResponse
		if err := json.Unmarshal(raw, &resp); err != nil {
			t.Fatalf("%s unmarshal error: %v (body=%s)", label, err, bodyStr)
		}
		if resp.TrailID != "trail-bucegi" {
			t.Fatalf("%s trailId = %q, want trail-bucegi", label, resp.TrailID)
		}
		if resp.WindowDays != 14 {
			t.Fatalf("%s windowDays = %d, want 14", label, resp.WindowDays)
		}
		if resp.MinDevicesFloor != 3 {
			t.Fatalf("%s minDevicesFloor = %d, want 3", label, resp.MinDevicesFloor)
		}
		if len(resp.Hours) != 24 {
			t.Fatalf("%s len(hours) = %d, want 24", label, len(resp.Hours))
		}
		for h, b := range resp.Hours {
			if b.Hour != h {
				t.Fatalf("%s hours[%d].hour = %d, want %d", label, h, b.Hour, h)
			}
			want := 0
			if h == 10 {
				want = 4
			}
			if b.AvgHikers != want {
				t.Fatalf("%s hour %d avgHikers = %d, want %d", label, h, b.AvgHikers, want)
			}
		}
	}

	// 4. Internal GET /live/trail/{id}/crowd returns 200 with exact schema & counts.
	intReq := httptest.NewRequest(http.MethodGet, "/live/trail/trail-bucegi/crowd", nil)
	intReq.Header.Set("X-Internal-Secret", testLiveSecret)
	intRec := httptest.NewRecorder()
	mux.ServeHTTP(intRec, intReq)
	assertCrowdBody("GET /live/trail/trail-bucegi/crowd", intRec.Code, intRec.Body.Bytes())

	// 5. Public GET /api/v1/live/trail/{id}/crowd works anonymously (no X-Device-Token required).
	pubReq := httptest.NewRequest(http.MethodGet, "/api/v1/live/trail/trail-bucegi/crowd", nil)
	pubRec := httptest.NewRecorder()
	mux.ServeHTTP(pubRec, pubReq)
	assertCrowdBody("GET /api/v1/live/trail/trail-bucegi/crowd", pubRec.Code, pubRec.Body.Bytes())

	// 6. GET /live/trail/{id}/summary now includes "hourlyCrowd" because hour 10 has avgHikers == 4 (>= 3).
	sumReq := httptest.NewRequest(http.MethodGet, "/live/trail/trail-bucegi/summary", nil)
	sumReq.Header.Set("X-Internal-Secret", testLiveSecret)
	sumRec := httptest.NewRecorder()
	mux.ServeHTTP(sumRec, sumReq)
	if sumRec.Code != http.StatusOK {
		t.Fatalf("GET /live/trail/{id}/summary = %d: %s", sumRec.Code, sumRec.Body.String())
	}
	var sumResp struct {
		TrailID     string                   `json:"trailId"`
		HourlyCrowd []live.HourlyCrowdBucket `json:"hourlyCrowd"`
	}
	if err := json.Unmarshal(sumRec.Body.Bytes(), &sumResp); err != nil {
		t.Fatalf("unmarshal summary: %v", err)
	}
	if len(sumResp.HourlyCrowd) != 24 {
		t.Fatalf("summary len(hourlyCrowd) = %d, want 24 (body=%s)", len(sumResp.HourlyCrowd), sumRec.Body.String())
	}
	if sumResp.HourlyCrowd[10].AvgHikers != 4 || sumResp.HourlyCrowd[9].AvgHikers != 0 || sumResp.HourlyCrowd[7].AvgHikers != 0 {
		t.Fatalf("summary hourlyCrowd mismatch: h7=%d h9=%d h10=%d, want 0, 0, 4",
			sumResp.HourlyCrowd[7].AvgHikers, sumResp.HourlyCrowd[9].AvgHikers, sumResp.HourlyCrowd[10].AvgHikers)
	}
	for _, forbidden := range []string{"secret-device-hash", "secret-hiker-", "45.411111", "25.544444"} {
		if strings.Contains(sumRec.Body.String(), forbidden) {
			t.Fatalf("summary PRIVACY VIOLATION: leaked %q: %s", forbidden, sumRec.Body.String())
		}
	}
}
