package routes

import (
	"encoding/json"
	"errors"
	"fmt"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"github.com/pocketbase/dbx"
	"github.com/pocketbase/pocketbase/apis"
	"github.com/pocketbase/pocketbase/core"

	"pocketbase/services/live"
)

// buildSosQuotaTestMux serves the public live routes with an SOS limiter of
// one alert per window and a hook that fails the next failCreates sos_alerts
// creations.
func buildSosQuotaTestMux(t *testing.T) (http.Handler, *atomic.Int32) {
	t.Helper()
	mux, failCreates, _ := buildSosQuotaTestMuxWithLimiter(t, live.NewSlidingWindowLimiter(1, time.Hour))
	return mux, failCreates
}

// buildSosQuotaTestMuxWithLimiter is buildSosQuotaTestMux with a caller-chosen
// SOS limiter; it also returns the app so tests can inspect stored alerts.
func buildSosQuotaTestMuxWithLimiter(t *testing.T, sosLim *live.SlidingWindowLimiter) (http.Handler, *atomic.Int32, core.App) {
	t.Helper()
	app := newRemoteRealSchemaApp(t)
	t.Setenv("POCKETBASE_PROXY_SECRET", testLiveSecret)

	var failCreates atomic.Int32
	app.OnRecordCreate("sos_alerts").BindFunc(func(e *core.RecordEvent) error {
		if failCreates.Load() > 0 {
			failCreates.Add(-1)
			return errors.New("forced sos_alerts save failure")
		}
		return e.Next()
	})

	pbRouter, err := apis.NewRouter(app)
	if err != nil {
		t.Fatalf("apis.NewRouter: %v", err)
	}
	handler := NewTrailLiveHandler(live.NewTrailLiveHub())
	handler.Vapid = live.NewVapidDispatcher(app.DataDir(), nil)
	handler.RateLimiters = live.NewDefaultLiveRateLimiterSet()
	handler.RateLimiters.Sos = sosLim
	handler.ActorCache = NewActorIDCache(0)
	registerTrailLiveRouterGroups(pbRouter, handler)
	mux, err := pbRouter.BuildMux()
	if err != nil {
		t.Fatalf("BuildMux: %v", err)
	}
	return mux, &failCreates, app
}

func postPublicSos(mux http.Handler, deviceToken string, extra map[string]any) *httptest.ResponseRecorder {
	body := map[string]any{
		"trailId": "bucegi-quota",
		"reason":  "injury",
		"lat":     45.408,
		"lon":     25.542,
		"ele":     2100,
	}
	for k, v := range extra {
		body[k] = v
	}
	raw, _ := json.Marshal(body)
	req := httptest.NewRequest(http.MethodPost, "/api/v1/live/sos", strings.NewReader(string(raw)))
	req.Header.Set("Content-Type", "application/json")
	req.Header.Set("X-Device-Token", deviceToken)
	rec := httptest.NewRecorder()
	mux.ServeHTTP(rec, req)
	return rec
}

func TestSosQuotaNotConsumedByFailedSave(t *testing.T) {
	for _, tc := range []struct {
		name  string
		extra func(i int) map[string]any
	}{
		{
			name:  "without clientSosId",
			extra: func(int) map[string]any { return nil },
		},
		{
			name: "with clientSosId",
			extra: func(i int) map[string]any {
				return map[string]any{
					"clientSosId":    strings.Repeat(string(rune('a'+i)), 16),
					"sosClaimSecret": strings.Repeat(string(rune('0'+i)), 32),
				}
			},
		},
	} {
		t.Run(tc.name, func(t *testing.T) {
			mux, failCreates := buildSosQuotaTestMux(t)
			device := strings.Repeat("9", 64)

			// 1. The save fails: the request errors and must not consume quota.
			failCreates.Store(1)
			rec := postPublicSos(mux, device, tc.extra(1))
			if rec.Code == http.StatusOK || rec.Code == http.StatusTooManyRequests {
				t.Fatalf("failed save returned %d, want an error status: %s", rec.Code, rec.Body.String())
			}
			if failCreates.Load() != 0 {
				t.Fatal("forced save failure was not exercised")
			}

			// 2. The retry of the same SOS succeeds.
			rec = postPublicSos(mux, device, tc.extra(1))
			if rec.Code != http.StatusOK {
				t.Fatalf("SOS after failed save = %d, want 200: %s", rec.Code, rec.Body.String())
			}

			// 3. A replay of the committed SOS stays free.
			if tc.extra(1) != nil {
				rec = postPublicSos(mux, device, tc.extra(1))
				if rec.Code != http.StatusOK {
					t.Fatalf("replay of committed SOS = %d, want 200: %s", rec.Code, rec.Body.String())
				}
			}

			// 4. A brand-new SOS is now over the 1/window quota.
			rec = postPublicSos(mux, device, tc.extra(2))
			if rec.Code != http.StatusTooManyRequests {
				t.Fatalf("second brand-new SOS = %d, want 429: %s", rec.Code, rec.Body.String())
			}
			if rec.Header().Get("Retry-After") == "" {
				t.Fatal("429 response is missing Retry-After")
			}
		})
	}
}

// TestSosQuotaConcurrentCreatesRespectLimit fires 20 parallel brand-new SOS
// creates from one device against a 5/15m quota: the check and the consume
// must be atomic, so at most 5 alerts are stored and the rest get 429.
func TestSosQuotaConcurrentCreatesRespectLimit(t *testing.T) {
	for _, tc := range []struct {
		name  string
		extra func(i int) map[string]any
	}{
		{
			name:  "without clientSosId",
			extra: func(int) map[string]any { return nil },
		},
		{
			name: "with clientSosId",
			extra: func(i int) map[string]any {
				return map[string]any{
					"clientSosId":    fmt.Sprintf("%016x", 0xa000+i),
					"sosClaimSecret": fmt.Sprintf("%032x", 0xb000+i),
				}
			},
		},
	} {
		t.Run(tc.name, func(t *testing.T) {
			mux, _, app := buildSosQuotaTestMuxWithLimiter(t, live.NewSlidingWindowLimiter(5, 15*time.Minute))
			device := strings.Repeat("7", 64)

			const parallel = 20
			codes := make([]int, parallel)
			bodies := make([]string, parallel)
			var wg sync.WaitGroup
			start := make(chan struct{})
			for i := 0; i < parallel; i++ {
				wg.Add(1)
				go func(i int) {
					defer wg.Done()
					<-start
					rec := postPublicSos(mux, device, tc.extra(i))
					codes[i] = rec.Code
					bodies[i] = rec.Body.String()
				}(i)
			}
			close(start)
			wg.Wait()

			ok, limited := 0, 0
			for i, code := range codes {
				switch code {
				case http.StatusOK:
					ok++
				case http.StatusTooManyRequests:
					limited++
					if !strings.Contains(bodies[i], "rate_limited") {
						t.Errorf("429 body missing rate_limited: %s", bodies[i])
					}
				default:
					t.Errorf("request %d = %d: %s", i, code, bodies[i])
				}
			}
			if ok > 5 || limited < parallel-5 {
				t.Fatalf("200=%d 429=%d, want at most 5 x 200 and at least %d x 429", ok, limited, parallel-5)
			}

			stored, err := app.FindRecordsByFilter("sos_alerts", "trail_id = {:t}", "", 0, 0, dbx.Params{"t": "bucegi-quota"})
			if err != nil {
				t.Fatalf("find sos_alerts: %v", err)
			}
			if len(stored) != ok || len(stored) > 5 {
				t.Fatalf("stored alerts = %d, 200 responses = %d, want equal and <= 5", len(stored), ok)
			}
		})
	}
}

// TestSosQuotaRefundedWhenCreatePanics: a panic while saving a brand-new alert
// (in either CreateSos branch) must not consume the device's 5/15m quota.
func TestSosQuotaRefundedWhenCreatePanics(t *testing.T) {
	for _, tc := range []struct {
		name  string
		extra func(i int) map[string]any
	}{
		{name: "without clientSosId", extra: func(int) map[string]any { return nil }},
		{name: "with clientSosId", extra: func(i int) map[string]any {
			return map[string]any{
				"clientSosId":    fmt.Sprintf("%016x", 0xc000+i),
				"sosClaimSecret": fmt.Sprintf("%032x", 0xd000+i),
			}
		}},
	} {
		t.Run(tc.name, func(t *testing.T) {
			mux, _, app := buildSosQuotaTestMuxWithLimiter(t, live.NewSlidingWindowLimiter(5, 15*time.Minute))
			var panicCreates atomic.Int32
			app.OnRecordCreate("sos_alerts").BindFunc(func(e *core.RecordEvent) error {
				if panicCreates.Load() > 0 {
					panicCreates.Add(-1)
					panic("forced sos_alerts save panic")
				}
				return e.Next()
			})
			device := strings.Repeat("5", 64)

			panicCreates.Store(1)
			func() {
				defer func() { _ = recover() }()
				rec := postPublicSos(mux, device, tc.extra(100))
				if rec.Code == http.StatusOK {
					t.Fatalf("panicking save returned 200: %s", rec.Body.String())
				}
			}()
			if panicCreates.Load() != 0 {
				t.Fatal("forced panic was not exercised")
			}

			for i := 0; i < 5; i++ {
				rec := postPublicSos(mux, device, tc.extra(i))
				if rec.Code != http.StatusOK {
					t.Fatalf("SOS #%d after panic = %d, want 200 (quota leaked): %s", i+1, rec.Code, rec.Body.String())
				}
			}
			if rec := postPublicSos(mux, device, tc.extra(6)); rec.Code != http.StatusTooManyRequests {
				t.Fatalf("6th SOS = %d, want 429", rec.Code)
			}
		})
	}
}
