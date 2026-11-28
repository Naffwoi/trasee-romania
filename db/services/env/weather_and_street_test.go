package env_test

import (
	"context"
	"encoding/json"
	"fmt"
	"math"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"pocketbase/services/env"
)

func TestMountainWeatherAndGorgeFloodWarnings(t *testing.T) {
	forecastCalls := 0
	floodCalls := 0
	forecastMux := http.NewServeMux()
	forecastMux.HandleFunc("/v1/forecast", func(w http.ResponseWriter, r *http.Request) {
		forecastCalls++
		_ = json.NewEncoder(w).Encode(map[string]any{
			"elevation": 2505.0,
			"current": map[string]any{
				"temperature_2m":       -2.4,
				"apparent_temperature": -8.1,
				"weather_code":         95,
				"wind_speed_10m":       38.0,
				"wind_gusts_10m":       68.0,
				"snow_depth":           0.42,
			},
			"hourly": map[string]any{
				"wind_speed_850hPa":          []float64{30.0, 38.0},
				"wind_speed_800hPa":          []float64{55.0, 72.0},
				"wind_speed_700hPa":          []float64{74.0, 98.0},
				"wind_gusts_10m":             []float64{52.0, 68.0},
				"geopotential_height_850hPa": []float64{1409.0, 1409.0},
				"geopotential_height_800hPa": []float64{1900.0, 1900.0},
				"geopotential_height_700hPa": []float64{2956.0, 2956.0},
				"freezing_level_height":      []float64{2200.0, 2150.0},
				"cape":                       []float64{950.0, 400.0},
			},
		})
	})
	forecastMux.HandleFunc("/v1/flood", func(w http.ResponseWriter, r *http.Request) {
		floodCalls++
		if r.URL.Query().Get("past_days") != "92" {
			t.Errorf("expected past_days=92 for climatological baseline, got %q", r.URL.Query().Get("past_days"))
		}
		dis := make([]float64, 95)
		maxes := make([]float64, 95)
		for i := 0; i < 92; i++ {
			dis[i] = 1.2
			maxes[i] = 1.4
		}
		dis[92], dis[93], dis[94] = 3.5, 6.2, 5.0
		maxes[92], maxes[93], maxes[94] = 4.1, 7.8, 6.4
		_ = json.NewEncoder(w).Encode(map[string]any{
			"daily": map[string]any{
				"river_discharge":     dis,
				"river_discharge_max": maxes,
			},
		})
	})
	srv := httptest.NewServer(forecastMux)
	defer srv.Close()

	svc := env.NewEnvironmentService(srv.Client(), srv.URL+"/v1/forecast", srv.URL+"/v1/flood")
	weather, err := svc.FetchMountainWeather(context.Background(), 45.4458, 25.4563, 2505, nil)
	if err != nil {
		t.Fatalf("FetchMountainWeather failed: %v", err)
	}
	if weather.RidgeWindSeverity != "danger" {
		t.Fatalf("expected ridge wind danger at 88 km/h, got %s", weather.RidgeWindSeverity)
	}
	if !weather.ThunderstormRisk || !weather.FreezingOnTrail {
		t.Fatalf("expected thunderstorm and freezing warnings: %+v", weather)
	}

	// Second call hits 30m cache
	_, err = svc.FetchMountainWeather(context.Background(), 45.4458, 25.4563, 2505, nil)
	if err != nil || forecastCalls != 1 {
		t.Fatalf("expected cached weather response (calls=%d, err=%v)", forecastCalls, err)
	}

	flood, err := svc.FetchGorgeFloodRisk(context.Background(), 44.8912, 21.7825)
	if err != nil {
		t.Fatalf("FetchGorgeFloodRisk failed: %v", err)
	}
	if !flood.Warning || flood.ForecastPeakM3s < 7.5 || flood.BaselineMedianM3s > 1.5 {
		t.Fatalf("expected gorge flood warning vs 92d baseline, got %+v", flood)
	}
	_, err = svc.FetchGorgeFloodRisk(context.Background(), 44.8912, 21.7825)
	if err != nil || floodCalls != 1 {
		t.Fatalf("expected cached flood response (calls=%d, err=%v)", floodCalls, err)
	}
}

func TestStreetPreviewMapillaryFirstAndKartaViewFallback(t *testing.T) {
	kvCalls := 0
	mlyCalls := 0
	now := time.Date(2026, 11, 26, 12, 0, 0, 0, time.UTC)
	recentMs := now.AddDate(-1, 0, 0).UnixMilli()

	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path == "/2.0/photo/" {
			kvCalls++
			_ = json.NewEncoder(w).Encode(map[string]any{
				"result": map[string]any{
					"data": []map[string]any{
						{
							"id":           722188,
							"lat":          "45.552900",
							"lng":          "25.318300",
							"heading":      "181.57",
							"shotDate":     "2023-07-17 13:08:48.000",
							"username":     "kv_hiker",
							"imageLthUrl":  "https://cdn.kartaview.org/sample_lth.jpg",
							"imageProcUrl": "https://cdn.kartaview.org/sample_proc.jpg",
						},
					},
				},
			})
			return
		}
		if r.URL.Path == "/images" {
			mlyCalls++
			q := r.URL.Query()
			if q.Get("limit") != "20" || !strings.Contains(q.Get("fields"), "creator") || !strings.Contains(q.Get("fields"), "computed_geometry") {
				t.Errorf("unexpected Mapillary query: %s", r.URL.RawQuery)
			}
			// 45.4125, 25.5361 returns a Mapillary photo within 50m -> KartaView must NOT be called.
			if strings.Contains(q.Get("bbox"), "45.41") {
				_ = json.NewEncoder(w).Encode(map[string]any{
					"data": []map[string]any{
						{
							"id":             "mly-1",
							"compass_angle":  215.4,
							"captured_at":    recentMs,
							"is_pano":        true,
							"quality_score":  0.9,
							"creator":        map[string]any{"username": "carpathian_mapper"},
							"thumb_1024_url": "https://scontent.mapillary.com/mly1.jpg",
							"geometry": map[string]any{
								"coordinates": []float64{25.5362, 45.4126},
							},
						},
					},
				})
				return
			}
			// 45.5528, 25.3182 returns 0 Mapillary photos -> falls back to KartaView.
			_ = json.NewEncoder(w).Encode(map[string]any{"data": []any{}})
			return
		}
		w.WriteHeader(http.StatusNotFound)
	}))
	defer srv.Close()

	svc := env.NewStreetPreviewService(srv.Client(), srv.URL+"/2.0/photo/", srv.URL+"/images", "MLY|test")
	svc.Now = func() time.Time { return now }

	// 1. Mapillary primary succeeds -> KartaView not called.
	res1, err := svc.FetchNearby(context.Background(), 45.4125, 25.5361)
	if err != nil || len(res1) != 1 || mlyCalls != 1 || kvCalls != 0 {
		t.Fatalf("expected 1 Mapillary photo & 0 KartaView calls, got len=%d mlyCalls=%d kvCalls=%d err=%v", len(res1), mlyCalls, kvCalls, err)
	}
	if res1[0].Provider != "mapillary" || res1[0].Creator != "carpathian_mapper" || res1[0].Attribution != "© Mapillary contributors (CC BY-SA 4.0)" {
		t.Fatalf("unexpected Mapillary dto: %+v", res1[0])
	}

	// 2. Second call hits 24h cache.
	_, err = svc.FetchNearby(context.Background(), 45.4125, 25.5361)
	if err != nil || mlyCalls != 1 || kvCalls != 0 {
		t.Fatalf("expected cached Mapillary result (mlyCalls=%d, kvCalls=%d, err=%v)", mlyCalls, kvCalls, err)
	}

	// 3. Mapillary yields 0 photos -> falls back to KartaView.
	res2, err := svc.FetchNearby(context.Background(), 45.5528, 25.3182)
	if err != nil || len(res2) != 1 || mlyCalls != 2 || kvCalls != 1 {
		t.Fatalf("expected 1 KartaView fallback photo, got len=%d mlyCalls=%d kvCalls=%d err=%v", len(res2), mlyCalls, kvCalls, err)
	}
	if res2[0].Provider != "kartaview" || res2[0].Creator != "kv_hiker" {
		t.Fatalf("unexpected KartaView fallback dto: %+v", res2[0])
	}
}

func TestStreetPreviewMapillaryFiltersSortingAndTokenPrecedence(t *testing.T) {
	now := time.Date(2026, 11, 26, 12, 0, 0, 0, time.UTC)
	lat, lon := 45.4125, 25.5361

	// Ensure env token precedence checks MAPILLARY_TOKEN -> MAPILLARY_ACCESS_TOKEN -> MAPILLARY_CLIENT_TOKEN.
	t.Setenv("MAPILLARY_TOKEN", "tok-primary")
	t.Setenv("MAPILLARY_ACCESS_TOKEN", "tok-access")
	t.Setenv("MAPILLARY_CLIENT_TOKEN", "tok-client")

	var seenAuth string
	var seenBBox string
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path != "/images" {
			w.WriteHeader(http.StatusNotFound)
			return
		}
		seenAuth = r.Header.Get("Authorization")
		seenBBox = r.URL.Query().Get("bbox")
		_ = json.NewEncoder(w).Encode(map[string]any{
			"data": []map[string]any{
				{
					// >50m away (~80m north): must be filtered out.
					"id":             "far",
					"captured_at":    now.AddDate(-1, 0, 0).UnixMilli(),
					"thumb_1024_url": "https://scontent.mapillary.com/far.jpg",
					"geometry":       map[string]any{"coordinates": []float64{lon, lat + 0.00072}},
				},
				{
					// >6 years old (6y + 2d): must be filtered out.
					"id":             "stale",
					"captured_at":    now.AddDate(-6, 0, -2).UnixMilli(),
					"thumb_1024_url": "https://scontent.mapillary.com/stale.jpg",
					"geometry":       map[string]any{"coordinates": []float64{lon, lat}},
				},
				{
					// ~10m north, non-pano, lower quality.
					"id":             "near-plain",
					"captured_at":    now.AddDate(-2, 0, 0).UnixMilli(),
					"is_pano":        false,
					"quality_score":  0.4,
					"creator":        map[string]any{"username": "u_plain"},
					"thumb_1024_url": "https://scontent.mapillary.com/plain.jpg",
					"geometry":       map[string]any{"coordinates": []float64{lon, lat + 0.00009}},
				},
				{
					// ~10m south (same rounded DistanceM=10), is_pano=true -> wins tie-breaker!
					"id":             "near-pano",
					"captured_at":    now.AddDate(-3, 0, 0).UnixMilli(),
					"is_pano":        true,
					"quality_score":  0.5,
					"creator":        map[string]any{"username": "u_pano"},
					"thumb_1024_url": "https://scontent.mapillary.com/pano.jpg",
					"computed_geometry": map[string]any{
						"coordinates": []float64{lon, lat - 0.00009},
					},
					"geometry": map[string]any{
						// Raw EXIF far away; computed_geometry brings it to ~10m.
						"coordinates": []float64{lon, lat + 0.002},
					},
				},
				{
					// ~30m north -> sorts after 10m photos.
					"id":             "mid-30m",
					"captured_at":    now.AddDate(0, -1, 0).UnixMilli(),
					"is_pano":        true,
					"quality_score":  1.0,
					"creator":        map[string]any{"username": "u_mid"},
					"thumb_1024_url": "https://scontent.mapillary.com/mid.jpg",
					"geometry":       map[string]any{"coordinates": []float64{lon, lat + 0.00027}},
				},
			},
		})
	}))
	defer srv.Close()

	svc := env.NewStreetPreviewService(srv.Client(), srv.URL+"/2.0/photo/", srv.URL+"/images", "")
	svc.Now = func() time.Time { return now }

	res, err := svc.FetchNearby(context.Background(), lat, lon)
	if err != nil {
		t.Fatalf("FetchNearby failed: %v", err)
	}
	if seenAuth != "OAuth tok-primary" {
		t.Fatalf("Authorization = %q, want OAuth tok-primary", seenAuth)
	}
	parts := strings.Split(seenBBox, ",")
	if len(parts) != 4 {
		t.Fatalf("invalid bbox %q", seenBBox)
	}
	var minLon, minLat, maxLon, maxLat float64
	_, _ = fmt.Sscanf(seenBBox, "%f,%f,%f,%f", &minLon, &minLat, &maxLon, &maxLat)
	if (maxLat-minLat) >= 0.01 || (maxLon-minLon) >= 0.01 {
		t.Fatalf("bbox must be < 0.01 deg square, got dLat=%.5f dLon=%.5f", maxLat-minLat, maxLon-minLon)
	}
	if (maxLat-minLat) < 0.0009 {
		t.Fatalf("bbox must cover >= 50m radius, got dLat=%.5f", maxLat-minLat)
	}

	if len(res) != 3 {
		t.Fatalf("expected 3 valid photos (far and >6y filtered), got %d: %+v", len(res), res)
	}
	if res[0].ID != "mly-near-pano" || res[1].ID != "mly-near-plain" || res[2].ID != "mly-mid-30m" {
		t.Fatalf("unexpected order/ids: %+v", []string{res[0].ID, res[1].ID, res[2].ID})
	}
	if res[0].Creator != "u_pano" {
		t.Fatalf("expected Creator=u_pano, got %q", res[0].Creator)
	}
}

func TestResolvePrecomputedMapillary(t *testing.T) {
	graphCalls := 0
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path == "/987654321" {
			graphCalls++
			if r.Header.Get("Authorization") != "OAuth MLY|precomp" {
				w.WriteHeader(http.StatusUnauthorized)
				return
			}
			_ = json.NewEncoder(w).Encode(map[string]any{
				"id":             "987654321",
				"thumb_1024_url": "https://scontent.mapillary.com/precomp_1024.jpg",
				"compass_angle":  123.5,
				"captured_at":    1718000000000,
				"is_pano":        true,
				"creator":        map[string]any{"username": "trail_creator"},
			})
			return
		}
		w.WriteHeader(http.StatusNotFound)
	}))
	defer srv.Close()

	now := time.Date(2026, 11, 26, 12, 0, 0, 0, time.UTC)
	svc := env.NewStreetPreviewService(srv.Client(), "", srv.URL+"/images", "MLY|precomp")
	svc.Now = func() time.Time { return now }

	// Nil / missing image_id returns nil, nil.
	if dto, err := svc.ResolvePrecomputedMapillary(context.Background(), nil, 45.4, 25.5); err != nil || dto != nil {
		t.Fatalf("nil meta = (%+v, %v), want (nil, nil)", dto, err)
	}

	meta := map[string]any{
		"image_id":         "987654321",
		"lat":              45.4001,
		"lon":              25.5001,
		"captured_at":      "2024-06-10",
		"is_pano":          true,
		"creator_username": "trail_creator",
	}

	dto, err := svc.ResolvePrecomputedMapillary(context.Background(), meta, 45.4000, 25.5000)
	if err != nil || dto == nil {
		t.Fatalf("ResolvePrecomputedMapillary failed: dto=%+v err=%v", dto, err)
	}
	if dto.Provider != "mapillary" || dto.ID != "mly-987654321" ||
		dto.ThumbUrl != "https://scontent.mapillary.com/precomp_1024.jpg" ||
		dto.FullUrl != "https://scontent.mapillary.com/precomp_1024.jpg" ||
		dto.Creator != "trail_creator" ||
		dto.Attribution != "© Mapillary contributors (CC BY-SA 4.0)" {
		t.Fatalf("unexpected precomputed dto: %+v", dto)
	}

	// Second call within 24h hits memory cache.
	now = now.Add(2 * time.Hour)
	dto2, err := svc.ResolvePrecomputedMapillary(context.Background(), meta, 45.4000, 25.5000)
	if err != nil || dto2 == nil || graphCalls != 1 {
		t.Fatalf("expected 24h cache hit (graphCalls=%d, err=%v)", graphCalls, err)
	}

	// Without token: returns metadata DTO without Graph API HTTP call.
	t.Setenv("MAPILLARY_TOKEN", "")
	t.Setenv("MAPILLARY_ACCESS_TOKEN", "")
	t.Setenv("MAPILLARY_CLIENT_TOKEN", "")
	svcNoTok := env.NewStreetPreviewService(srv.Client(), "", srv.URL+"/images", "")
	dtoNoTok, err := svcNoTok.ResolvePrecomputedMapillary(context.Background(), meta, 45.4000, 25.5000)
	if err != nil || dtoNoTok == nil || dtoNoTok.Provider != "mapillary" || dtoNoTok.Creator != "trail_creator" {
		t.Fatalf("unexpected no-token precomputed dto: (%+v, %v)", dtoNoTok, err)
	}
}

func TestStreetPreviewFailedLookupCachedAtMostFiveMinutes(t *testing.T) {
	failKV := true
	kvCalls := 0
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		kvCalls++
		if failKV {
			w.WriteHeader(http.StatusBadGateway)
			return
		}
		_ = json.NewEncoder(w).Encode(map[string]any{
			"result": map[string]any{
				"data": []map[string]any{
					{
						"id":           8001,
						"lat":          "45.412871",
						"lng":          "25.534592",
						"heading":      "180.0",
						"shotDate":     "2024-06-15 10:00:00.000",
						"imageLthUrl":  "https://cdn.kartaview.org/recovered_lth.jpg",
						"imageProcUrl": "https://cdn.kartaview.org/recovered_proc.jpg",
					},
				},
			},
		})
	}))
	defer srv.Close()

	now := time.Date(2026, 11, 26, 10, 0, 0, 0, time.UTC)
	svc := env.NewStreetPreviewService(srv.Client(), srv.URL+"/2.0/photo/", "", "")
	svc.Now = func() time.Time { return now }

	// 1. Upstream fails -> returns empty/error and caches for at most 5 min.
	res1, _ := svc.FetchNearby(context.Background(), 45.4125, 25.5361)
	if len(res1) != 0 || kvCalls != 1 {
		t.Fatalf("expected 0 photos and 1 upstream call on failure, got len=%d kvCalls=%d", len(res1), kvCalls)
	}

	// 2. Within 5 min (+2 min), short failure cache avoids hammering upstream.
	now = now.Add(2 * time.Minute)
	_, _ = svc.FetchNearby(context.Background(), 45.4125, 25.5361)
	if kvCalls != 1 {
		t.Fatalf("expected failure cache hit within 5 min (kvCalls=%d)", kvCalls)
	}

	// 3. Past 5 min (+4 min more = +6 min total), upstream has recovered -> retries and caches 24h.
	failKV = false
	now = now.Add(4 * time.Minute)
	res2, err := svc.FetchNearby(context.Background(), 45.4125, 25.5361)
	if err != nil || len(res2) != 1 || kvCalls != 2 {
		t.Fatalf("expected recovery after 5 min (len=%d, kvCalls=%d, err=%v)", len(res2), kvCalls, err)
	}

	// 4. Subsequent call 1 hour later hits the 24h success cache.
	now = now.Add(1 * time.Hour)
	res3, err := svc.FetchNearby(context.Background(), 45.4125, 25.5361)
	if err != nil || len(res3) != 1 || kvCalls != 2 {
		t.Fatalf("expected 24h success cache hit (len=%d, kvCalls=%d, err=%v)", len(res3), kvCalls, err)
	}
}

func TestStreetPreviewEmptySuccessCached24hAndPartialFailure5m(t *testing.T) {
	failMly := true
	kvCalls := 0
	mlyCalls := 0
	now := time.Date(2026, 11, 26, 12, 0, 0, 0, time.UTC)
	recentMs := now.AddDate(-1, 0, 0).UnixMilli()

	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path == "/2.0/photo/" {
			kvCalls++
			if r.URL.Query().Get("lat") == "46.000000" {
				// Genuine empty response (200 OK, 0 photos).
				_ = json.NewEncoder(w).Encode(map[string]any{"result": map[string]any{"data": []any{}}})
				return
			}
			// 1 KartaView fallback photo when Mapillary fails.
			_ = json.NewEncoder(w).Encode(map[string]any{
				"result": map[string]any{
					"data": []map[string]any{
						{
							"id":           9001,
							"lat":          "45.500100",
							"lng":          "25.500100",
							"heading":      "45.0",
							"shotDate":     "2024-06-15 10:00:00.000",
							"imageLthUrl":  "https://cdn.kartaview.org/p1_lth.jpg",
							"imageProcUrl": "https://cdn.kartaview.org/p1_proc.jpg",
						},
					},
				},
			})
			return
		}
		if r.URL.Path == "/images" {
			mlyCalls++
			if strings.Contains(r.URL.RawQuery, "45.99") {
				// Genuine empty Mapillary response for the 46.0, 25.0 test coordinate.
				_ = json.NewEncoder(w).Encode(map[string]any{"data": []any{}})
				return
			}
			if failMly {
				w.WriteHeader(http.StatusServiceUnavailable)
				return
			}
			_ = json.NewEncoder(w).Encode(map[string]any{
				"data": []map[string]any{
					{
						"id":             "mly-9002",
						"compass_angle":  90.0,
						"captured_at":    recentMs,
						"creator":        map[string]any{"username": "recovered_user"},
						"thumb_1024_url": "https://scontent.mapillary.com/mly9002.jpg",
						"geometry": map[string]any{
							"coordinates": []float64{25.5002, 45.5002},
						},
					},
				},
			})
			return
		}
		w.WriteHeader(http.StatusNotFound)
	}))
	defer srv.Close()

	svc := env.NewStreetPreviewService(srv.Client(), srv.URL+"/2.0/photo/", srv.URL+"/images", "MLY|test")
	svc.Now = func() time.Time { return now }

	// Genuine empty result on all providers -> cached for 24h.
	emptyRes, err := svc.FetchNearby(context.Background(), 46.0, 25.0)
	if err != nil || len(emptyRes) != 0 {
		t.Fatalf("expected 0 photos and nil error for genuine empty response, got len=%d err=%v", len(emptyRes), err)
	}
	now = now.Add(2 * time.Hour)
	_, err = svc.FetchNearby(context.Background(), 46.0, 25.0)
	if err != nil || mlyCalls != 1 || kvCalls != 1 {
		t.Fatalf("expected genuine empty lookup cached for 24h (mlyCalls=%d, kvCalls=%d, err=%v)", mlyCalls, kvCalls, err)
	}

	// Partial failure (Mapillary 503, KartaView fallback 1 photo) -> cached at most 5 min.
	res1, err := svc.FetchNearby(context.Background(), 45.5, 25.5)
	if err != nil || len(res1) != 1 || res1[0].Provider != "kartaview" {
		t.Fatalf("expected 1 KartaView fallback photo on Mapillary failure, got len=%d res=%+v err=%v", len(res1), res1, err)
	}
	now = now.Add(6 * time.Minute)
	failMly = false
	res2, err := svc.FetchNearby(context.Background(), 45.5, 25.5)
	if err != nil || len(res2) != 1 || res2[0].Provider != "mapillary" {
		t.Fatalf("expected Mapillary recovery after 5m partial-failure cache expiry, got len=%d res=%+v err=%v", len(res2), res2, err)
	}
}

func TestMountainWeatherAtArrivalDailyAndRain3d(t *testing.T) {
	bucharest, err := time.LoadLocation("Europe/Bucharest")
	if err != nil {
		t.Fatalf("failed to load Europe/Bucharest: %v", err)
	}

	// Build a recorded-style Open-Meteo fixture: 3 past days (2026-06-12..14) + 7 forecast days (2026-06-15..21).
	const totalDays = 10
	startDay := time.Date(2026, 6, 12, 0, 0, 0, 0, bucharest)
	dailyTime := make([]string, totalDays)
	dailyCode := make([]int, totalDays)
	dailyTMax := make([]float64, totalDays)
	dailyTMin := make([]float64, totalDays)
	dailyPrecip := []float64{
		4.2, 0.8, 7.5, // 3 past days -> sum = 12.5
		0.0, 1.5, 0.0, 3.2, 0.0, 0.4, 2.0, // 7 forecast days
	}
	dailySunset := make([]string, totalDays)
	for d := 0; d < totalDays; d++ {
		day := startDay.AddDate(0, 0, d)
		dailyTime[d] = day.Format("2006-01-02")
		dailyCode[d] = d
		dailyTMax[d] = 15.0 + float64(d)
		dailyTMin[d] = 5.0 + float64(d)
		dailySunset[d] = fmt.Sprintf("%sT21:%02d", dailyTime[d], 2+d)
	}

	totalHours := totalDays * 24
	hourlyTime := make([]string, totalHours)
	hourlyWind850 := make([]float64, totalHours)
	hourlyWind800 := make([]float64, totalHours)
	hourlyWind700 := make([]float64, totalHours)
	hourlyGusts10m := make([]float64, totalHours)
	hourlyHeight850 := make([]float64, totalHours)
	hourlyHeight800 := make([]float64, totalHours)
	hourlyHeight700 := make([]float64, totalHours)
	hourlyFreezing := make([]float64, totalHours)
	hourlyCape := make([]float64, totalHours)
	hourlyTemp := make([]float64, totalHours)
	hourlyPrecipProb := make([]int, totalHours)
	hourlyCode := make([]int, totalHours)

	for h := 0; h < totalHours; h++ {
		ts := startDay.Add(time.Duration(h) * time.Hour)
		hourlyTime[h] = ts.Format("2006-01-02T15:04")
		hourlyWind850[h] = 15.0
		hourlyWind800[h] = 20.0
		hourlyWind700[h] = 25.0
		hourlyGusts10m[h] = 24.0
		hourlyHeight850[h] = 1500.0
		hourlyHeight800[h] = 2000.0
		hourlyHeight700[h] = 3000.0
		hourlyFreezing[h] = 2900.0
		hourlyCape[h] = 100.0
		hourlyTemp[h] = 10.0
		hourlyPrecipProb[h] = 5
		hourlyCode[h] = 1
	}

	// Put extreme wind/CAPE on a past day (2026-06-13) and future day (2026-06-20) to verify today's summary ignores them.
	hourlyWind700[1*24+12] = 110.0
	hourlyCape[8*24+15] = 1500.0

	// Distinct target slot 1: 2026-06-15T14:00 (today, index 3*24 + 14 = 86).
	// At eleParam=2100m between 2000m (55) and 3000m (75) -> interpolated = 57.0 km/h.
	idx1 := 3*24 + 14
	hourlyTemp[idx1] = 6.5
	hourlyWind850[idx1] = 30.0
	hourlyWind800[idx1] = 55.0
	hourlyWind700[idx1] = 75.0
	hourlyGusts10m[idx1] = 62.0
	hourlyPrecipProb[idx1] = 65
	hourlyCode[idx1] = 80

	// Distinct target slot 2: 2026-06-17T11:00 (2 days ahead, index 5*24 + 11 = 131).
	// At eleParam=2100m between 2000m (48) and 3000m (38) -> interpolated = 47.0 km/h.
	idx2 := 5*24 + 11
	hourlyTemp[idx2] = 9.2
	hourlyWind850[idx2] = 25.0
	hourlyWind800[idx2] = 48.0
	hourlyWind700[idx2] = 38.0
	hourlyGusts10m[idx2] = 51.0
	hourlyPrecipProb[idx2] = 10
	hourlyCode[idx2] = 2

	forecastCalls := 0
	var capturedQuery string
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		forecastCalls++
		capturedQuery = r.URL.RawQuery
		q := r.URL.Query()
		if q.Get("forecast_days") != "7" || q.Get("past_days") != "3" || q.Get("timezone") != "Europe/Bucharest" {
			t.Errorf("unexpected Open-Meteo query params: %s", r.URL.RawQuery)
		}
		hourlyParam := q.Get("hourly")
		for _, want := range []string{
			"wind_speed_850hPa",
			"wind_speed_800hPa",
			"wind_speed_700hPa",
			"wind_gusts_10m",
			"geopotential_height_850hPa",
			"geopotential_height_800hPa",
			"geopotential_height_700hPa",
			"freezing_level_height",
			"cape",
			"temperature_2m",
			"precipitation_probability",
			"weather_code",
		} {
			if !strings.Contains(hourlyParam, want) {
				t.Errorf("hourly param %q missing %q", hourlyParam, want)
			}
		}
		dailyParam := q.Get("daily")
		for _, want := range []string{"weather_code", "temperature_2m_max", "temperature_2m_min", "precipitation_sum", "sunset"} {
			if !strings.Contains(dailyParam, want) {
				t.Errorf("daily param %q missing %q", dailyParam, want)
			}
		}

		_ = json.NewEncoder(w).Encode(map[string]any{
			"elevation": 2100.0,
			"current": map[string]any{
				"time":                 "2026-06-15T09:15",
				"temperature_2m":       11.4,
				"apparent_temperature": 9.8,
				"weather_code":         2,
				"wind_speed_10m":       14.0,
				"wind_gusts_10m":       26.0,
				"snow_depth":           0.0,
			},
			"hourly": map[string]any{
				"time":                       hourlyTime,
				"wind_speed_850hPa":          hourlyWind850,
				"wind_speed_800hPa":          hourlyWind800,
				"wind_speed_700hPa":          hourlyWind700,
				"wind_gusts_10m":             hourlyGusts10m,
				"geopotential_height_850hPa": hourlyHeight850,
				"geopotential_height_800hPa": hourlyHeight800,
				"geopotential_height_700hPa": hourlyHeight700,
				"freezing_level_height":      hourlyFreezing,
				"cape":                       hourlyCape,
				"temperature_2m":             hourlyTemp,
				"precipitation_probability":  hourlyPrecipProb,
				"weather_code":               hourlyCode,
			},
			"daily": map[string]any{
				"time":                dailyTime,
				"weather_code":        dailyCode,
				"temperature_2m_max":  dailyTMax,
				"temperature_2m_min":  dailyTMin,
				"precipitation_sum":   dailyPrecip,
				"sunset":              dailySunset,
			},
		})
	}))
	defer srv.Close()

	svc := env.NewEnvironmentService(srv.Client(), srv.URL+"/v1/forecast", srv.URL+"/v1/flood")
	svc.Now = func() time.Time { return time.Date(2026, 6, 15, 9, 15, 0, 0, bucharest) }

	// 1. Arrive at 2026-06-15T14:20+03:00 -> matches closest hourly slot 2026-06-15T14:00
	arrive1 := time.Date(2026, 6, 15, 14, 20, 0, 0, bucharest)
	w1, err := svc.FetchMountainWeather(context.Background(), 45.4458, 25.4563, 2100, &arrive1)
	if err != nil {
		t.Fatalf("FetchMountainWeather failed (query=%s): %v", capturedQuery, err)
	}
	if w1.AtArrival == nil {
		t.Fatalf("expected non-nil AtArrival for %v", arrive1)
	}
	if w1.AtArrival.Time != "2026-06-15T14:00:00+03:00" ||
		w1.AtArrival.TemperatureC != 6.5 ||
		w1.AtArrival.RidgeWindKmh != 57.0 ||
		w1.AtArrival.RidgeGustKmh != 62.0 ||
		w1.AtArrival.PrecipProbability != 65 ||
		w1.AtArrival.WeatherCode != 80 {
		t.Fatalf("unexpected AtArrival: %+v", w1.AtArrival)
	}
	if len(w1.Daily) != 7 {
		t.Fatalf("expected 7 forecast days in Daily, got %d: %+v", len(w1.Daily), w1.Daily)
	}
	if w1.Daily[0].Date != "2026-06-15" || w1.Daily[6].Date != "2026-06-21" {
		t.Fatalf("expected Daily sliced to forecast days starting today, got first=%s last=%s", w1.Daily[0].Date, w1.Daily[6].Date)
	}
	if w1.Daily[0].TMaxC != 18.0 || w1.Daily[0].TMinC != 8.0 || w1.Daily[0].WeatherCode != 3 {
		t.Fatalf("unexpected Daily[0] fields: %+v", w1.Daily[0])
	}
	if w1.Rain3dMm != 12.5 {
		t.Fatalf("expected Rain3dMm=12.5 (sum of 3 past days), got %.2f", w1.Rain3dMm)
	}
	if w1.Sunset != "2026-06-15T21:05:00+03:00" {
		t.Fatalf("expected RFC3339 Bucharest sunset, got %q", w1.Sunset)
	}
	if w1.ThunderstormRisk {
		t.Fatalf("expected today ThunderstormRisk=false (storm was on future day), got true")
	}

	// 2. Arrive at UTC timestamp equivalent to 2026-06-17T10:40+03:00 -> closest slot 2026-06-17T11:00; hits 30m cache!
	arrive2 := time.Date(2026, 6, 17, 7, 40, 0, 0, time.UTC)
	w2, err := svc.FetchMountainWeather(context.Background(), 45.4458, 25.4563, 2100, &arrive2)
	if err != nil {
		t.Fatalf("second FetchMountainWeather failed: %v", err)
	}
	if forecastCalls != 1 {
		t.Fatalf("expected second call with different arriveAt to reuse cache, forecastCalls=%d", forecastCalls)
	}
	if w2.AtArrival == nil || w2.AtArrival.Time != "2026-06-17T11:00:00+03:00" || w2.AtArrival.RidgeWindKmh != 47.0 || w2.AtArrival.RidgeGustKmh != 51.0 || w2.AtArrival.TemperatureC != 9.2 || w2.AtArrival.PrecipProbability != 10 || w2.AtArrival.WeatherCode != 2 {
		t.Fatalf("unexpected second AtArrival: %+v", w2.AtArrival)
	}

	// 3. Nil arriveAt -> AtArrival is nil and serializes as JSON null
	wNil, err := svc.FetchMountainWeather(context.Background(), 45.4458, 25.4563, 2100, nil)
	if err != nil {
		t.Fatalf("nil arriveAt call failed: %v", err)
	}
	if wNil.AtArrival != nil {
		t.Fatalf("expected nil AtArrival when arriveAt==nil, got %+v", wNil.AtArrival)
	}
	rawJSON, _ := json.Marshal(wNil)
	if !strings.Contains(string(rawJSON), `"atArrival":null`) {
		t.Fatalf("expected JSON to include \"atArrival\":null, got %s", string(rawJSON))
	}

	// 4. Out-of-window arriveAt (beyond 7 days and in past_days) -> AtArrival is nil
	tooFar := time.Date(2026, 6, 23, 12, 0, 0, 0, bucharest)
	wFar, err := svc.FetchMountainWeather(context.Background(), 45.4458, 25.4563, 2100, &tooFar)
	if err != nil || wFar.AtArrival != nil {
		t.Fatalf("expected nil AtArrival for out-of-window future time, got %+v err=%v", wFar.AtArrival, err)
	}
	tooOld := time.Date(2026, 6, 13, 12, 0, 0, 0, bucharest)
	wOld, err := svc.FetchMountainWeather(context.Background(), 45.4458, 25.4563, 2100, &tooOld)
	if err != nil || wOld.AtArrival != nil {
		t.Fatalf("expected nil AtArrival for past_days time outside forecast window, got %+v err=%v", wOld.AtArrival, err)
	}
}

func TestMountainWeatherRidgeWindFutureOnlyAndInterpolation(t *testing.T) {
	bucharest, err := time.LoadLocation("Europe/Bucharest")
	if err != nil {
		t.Fatalf("failed to load Europe/Bucharest: %v", err)
	}

	// Build 24 hourly slots for 2026-11-20.
	day := time.Date(2026, 11, 20, 0, 0, 0, 0, bucharest)
	times := make([]string, 24)
	w850 := make([]float64, 24)
	w800 := make([]float64, 24)
	w700 := make([]float64, 24)
	gusts := make([]float64, 24)
	h850 := make([]float64, 24)
	h800 := make([]float64, 24)
	h700 := make([]float64, 24)
	temps := make([]float64, 24)
	precip := make([]int, 24)
	codes := make([]int, 24)

	for h := 0; h < 24; h++ {
		times[h] = day.Add(time.Duration(h) * time.Hour).Format("2006-01-02T15:04")
		w850[h] = 15.0
		w800[h] = 25.0
		w700[h] = 40.0
		gusts[h] = 32.0
		h850[h] = 1409.0
		h800[h] = 1900.0
		h700[h] = 2956.0
		temps[h] = -3.0
		precip[h] = 0
		codes[h] = 2
	}

	// Past hour 01:00 has extreme wind (99 km/h) that must NOT leak into now=15:00 peak.
	w850[1] = 60.0
	w800[1] = 80.0
	w700[1] = 99.0
	gusts[1] = 95.0

	// 15:00 matches Vârful Omu numbers (~45.1-45.2 km/h at 2500/2505 m, gusts 46).
	w850[15] = 18.3
	w800[15] = 32.0
	w700[15] = 55.1
	gusts[15] = 46.0

	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		_ = json.NewEncoder(w).Encode(map[string]any{
			"elevation": 2505.0,
			"current": map[string]any{
				"time":                 "2026-11-20T15:00",
				"temperature_2m":       -3.0,
				"apparent_temperature": -9.0,
				"weather_code":         2,
				"wind_speed_10m":       28.0,
				"wind_gusts_10m":       46.0,
				"snow_depth":           0.2,
			},
			"hourly": map[string]any{
				"time":                       times,
				"wind_speed_850hPa":          w850,
				"wind_speed_800hPa":          w800,
				"wind_speed_700hPa":          w700,
				"wind_gusts_10m":             gusts,
				"geopotential_height_850hPa": h850,
				"geopotential_height_800hPa": h800,
				"geopotential_height_700hPa": h700,
				"temperature_2m":             temps,
				"precipitation_probability":  precip,
				"weather_code":               codes,
			},
			"daily": map[string]any{
				"time":               []string{"2026-11-20"},
				"weather_code":       []int{2},
				"temperature_2m_max": []float64{-1.0},
				"temperature_2m_min": []float64{-6.0},
				"precipitation_sum":  []float64{0.0},
				"sunset":             []string{"2026-11-20T16:44"},
			},
		})
	}))
	defer srv.Close()

	svc := env.NewEnvironmentService(srv.Client(), srv.URL+"/v1/forecast", srv.URL+"/v1/flood")
	fixedNow := time.Date(2026, 11, 20, 15, 0, 0, 0, bucharest)
	svc.Now = func() time.Time { return fixedNow }

	// Arrival hour == current hour (15:00): single formula, past 01:00 ignored, no stronger later hour.
	arrive := time.Date(2026, 11, 20, 15, 0, 0, 0, bucharest)
	got, err := svc.FetchMountainWeather(context.Background(), 45.4458, 25.4563, 2505, &arrive)
	if err != nil {
		t.Fatalf("FetchMountainWeather failed: %v", err)
	}
	if math.Abs(got.RidgeWindNowKmh-45.2) > 0.3 {
		t.Fatalf("expected RidgeWindNowKmh ≈ 45.2, got %.1f", got.RidgeWindNowKmh)
	}
	if got.AtArrival == nil {
		t.Fatalf("expected non-nil AtArrival")
	}
	if got.AtArrival.RidgeWindKmh != got.RidgeWindNowKmh {
		t.Fatalf("expected atArrival.ridgeWindKmh (%.1f) == ridgeWindNowKmh (%.1f)", got.AtArrival.RidgeWindKmh, got.RidgeWindNowKmh)
	}
	if got.AtArrival.RidgeGustKmh != 46.0 || got.RidgeGustNowKmh != 46.0 {
		t.Fatalf("expected hourly gusts 46.0, got atArrival=%.1f now=%.1f", got.AtArrival.RidgeGustKmh, got.RidgeGustNowKmh)
	}
	if got.RidgeWindPeakKmh >= 60.0 || got.RidgeWindPeakKmh != 46.0 {
		t.Fatalf("expected RidgeWindPeakKmh = 46.0 (hours >= 15:00 only, never 99), got %.1f", got.RidgeWindPeakKmh)
	}
	if got.RidgeWindPeakTime != "" {
		t.Fatalf("expected empty RidgeWindPeakTime when no later hour is stronger, got %q", got.RidgeWindPeakTime)
	}
	if got.RidgeWindSeverity != "none" {
		t.Fatalf("expected RidgeWindSeverity=none below 60 km/h, got %q", got.RidgeWindSeverity)
	}
}

func TestMountainWeatherRidgeWindStrongerLaterAndSeverityThresholds(t *testing.T) {
	bucharest, err := time.LoadLocation("Europe/Bucharest")
	if err != nil {
		t.Fatalf("failed to load Europe/Bucharest: %v", err)
	}

	makeHourly := func(peakHour int, peakW800, peakW700, peakGust float64) map[string]any {
		day := time.Date(2026, 11, 20, 0, 0, 0, 0, bucharest)
		times := make([]string, 24)
		w850 := make([]float64, 24)
		w800 := make([]float64, 24)
		w700 := make([]float64, 24)
		gusts := make([]float64, 24)
		h850 := make([]float64, 24)
		h800 := make([]float64, 24)
		h700 := make([]float64, 24)
		temps := make([]float64, 24)
		precip := make([]int, 24)
		codes := make([]int, 24)

		for h := 0; h < 24; h++ {
			times[h] = day.Add(time.Duration(h) * time.Hour).Format("2006-01-02T15:04")
			w850[h] = 18.0
			w800[h] = 32.0
			w700[h] = 55.0
			gusts[h] = 46.0
			h850[h] = 1409.0
			h800[h] = 1900.0
			h700[h] = 2956.0
			temps[h] = -2.0
		}
		w800[peakHour] = peakW800
		w700[peakHour] = peakW700
		gusts[peakHour] = peakGust

		return map[string]any{
			"elevation": 2505.0,
			"current": map[string]any{
				"time":                 "2026-11-20T12:00",
				"temperature_2m":       -2.0,
				"apparent_temperature": -8.0,
				"weather_code":         2,
				"wind_speed_10m":       25.0,
				"wind_gusts_10m":       40.0,
			},
			"hourly": map[string]any{
				"time":                       times,
				"wind_speed_850hPa":          w850,
				"wind_speed_800hPa":          w800,
				"wind_speed_700hPa":          w700,
				"wind_gusts_10m":             gusts,
				"geopotential_height_850hPa": h850,
				"geopotential_height_800hPa": h800,
				"geopotential_height_700hPa": h700,
				"temperature_2m":             temps,
				"precipitation_probability":  precip,
				"weather_code":               codes,
			},
		}
	}

	// Case A: 17:00 stronger than 14:00 arrival (>= 60 -> warning).
	srvWarn := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		_ = json.NewEncoder(w).Encode(makeHourly(17, 50.0, 68.0, 60.0))
	}))
	defer srvWarn.Close()

	svcWarn := env.NewEnvironmentService(srvWarn.Client(), srvWarn.URL+"/v1/forecast", srvWarn.URL+"/v1/flood")
	svcWarn.Now = func() time.Time { return time.Date(2026, 11, 20, 12, 0, 0, 0, bucharest) }

	arrive14 := time.Date(2026, 11, 20, 14, 0, 0, 0, bucharest)
	wWarn, err := svcWarn.FetchMountainWeather(context.Background(), 45.4458, 25.4563, 2505, &arrive14)
	if err != nil {
		t.Fatalf("FetchMountainWeather failed: %v", err)
	}
	if wWarn.RidgeWindPeakTime != "17:00" {
		t.Fatalf("expected RidgeWindPeakTime=17:00, got %q", wWarn.RidgeWindPeakTime)
	}
	if wWarn.RidgeWindPeakKmh < 60.0 {
		t.Fatalf("expected RidgeWindPeakKmh >= 60.0, got %.1f", wWarn.RidgeWindPeakKmh)
	}
	if wWarn.RidgeWindSeverity != "warning" {
		t.Fatalf("expected RidgeWindSeverity=warning, got %q", wWarn.RidgeWindSeverity)
	}

	// Cached call arriving at 17:00 itself -> no later hour is stronger.
	arrive17 := time.Date(2026, 11, 20, 17, 0, 0, 0, bucharest)
	wAtPeak, err := svcWarn.FetchMountainWeather(context.Background(), 45.4458, 25.4563, 2505, &arrive17)
	if err != nil {
		t.Fatalf("cached FetchMountainWeather failed: %v", err)
	}
	if wAtPeak.RidgeWindPeakTime != "" {
		t.Fatalf("expected empty RidgeWindPeakTime when arriving at peak hour, got %q", wAtPeak.RidgeWindPeakTime)
	}

	// Case B: gust >= 85 triggers danger severity.
	srvDanger := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		_ = json.NewEncoder(w).Encode(makeHourly(18, 52.0, 70.0, 88.0))
	}))
	defer srvDanger.Close()

	svcDanger := env.NewEnvironmentService(srvDanger.Client(), srvDanger.URL+"/v1/forecast", srvDanger.URL+"/v1/flood")
	svcDanger.Now = func() time.Time { return time.Date(2026, 11, 20, 12, 0, 0, 0, bucharest) }

	wDanger, err := svcDanger.FetchMountainWeather(context.Background(), 45.4458, 25.4563, 2505, &arrive14)
	if err != nil {
		t.Fatalf("FetchMountainWeather danger failed: %v", err)
	}
	if wDanger.RidgeWindSeverity != "danger" || wDanger.RidgeWindPeakKmh != 88.0 || wDanger.RidgeWindPeakTime != "18:00" {
		t.Fatalf("expected danger at 18:00 with 88.0 km/h, got sev=%q peak=%.1f time=%q", wDanger.RidgeWindSeverity, wDanger.RidgeWindPeakKmh, wDanger.RidgeWindPeakTime)
	}

	// Case C: later hour stronger by < 5 km/h does not populate RidgeWindPeakTime.
	srvMinor := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		_ = json.NewEncoder(w).Encode(makeHourly(17, 34.0, 56.0, 49.0))
	}))
	defer srvMinor.Close()

	svcMinor := env.NewEnvironmentService(srvMinor.Client(), srvMinor.URL+"/v1/forecast", srvMinor.URL+"/v1/flood")
	svcMinor.Now = func() time.Time { return time.Date(2026, 11, 20, 12, 0, 0, 0, bucharest) }

	wMinor, err := svcMinor.FetchMountainWeather(context.Background(), 45.4458, 25.4563, 2505, &arrive14)
	if err != nil {
		t.Fatalf("FetchMountainWeather minor failed: %v", err)
	}
	if wMinor.RidgeWindPeakTime != "" {
		t.Fatalf("expected empty RidgeWindPeakTime when delta < 5 km/h, got %q", wMinor.RidgeWindPeakTime)
	}
}

func TestMountainWeatherSkipsNullPressureLevels(t *testing.T) {
	bucharest, err := time.LoadLocation("Europe/Bucharest")
	if err != nil {
		t.Fatalf("failed to load Europe/Bucharest: %v", err)
	}

	// wind_speed_800hPa is JSON null while 850hPa (1500m, 20 km/h) and 700hPa (3000m, 60 km/h) are present.
	// At eleParam=2500m, skipping null 800hPa gives 20 + (1000/1500)*40 = 46.7 km/h (NOT 30.0 km/h from treating null as 0).
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "application/json")
		_, _ = w.Write([]byte(`{
			"elevation": 2500,
			"current": {
				"time": "2026-11-20T15:00",
				"temperature_2m": -1.0,
				"apparent_temperature": -6.0,
				"weather_code": 1,
				"wind_speed_10m": 20.0,
				"wind_gusts_10m": 30.0
			},
			"hourly": {
				"time": ["2026-11-20T15:00"],
				"wind_speed_850hPa": [20.0],
				"wind_speed_800hPa": [null],
				"wind_speed_700hPa": [60.0],
				"wind_gusts_10m": [35.0],
				"geopotential_height_850hPa": [1500.0],
				"geopotential_height_800hPa": [2000.0],
				"geopotential_height_700hPa": [3000.0],
				"temperature_2m": [-1.0],
				"precipitation_probability": [0],
				"weather_code": [1]
			}
		}`))
	}))
	defer srv.Close()

	svc := env.NewEnvironmentService(srv.Client(), srv.URL+"/v1/forecast", srv.URL+"/v1/flood")
	svc.Now = func() time.Time { return time.Date(2026, 11, 20, 15, 0, 0, 0, bucharest) }

	got, err := svc.FetchMountainWeather(context.Background(), 45.4458, 25.4563, 2500, nil)
	if err != nil {
		t.Fatalf("FetchMountainWeather failed: %v", err)
	}
	if math.Abs(got.RidgeWindNowKmh-46.7) > 0.2 {
		t.Fatalf("expected null 800hPa level to be skipped (want ~46.7 km/h, not 0-skewed 30.0), got %.1f", got.RidgeWindNowKmh)
	}
}

// windPlanServer serves a single-day forecast where ridge wind equals the given
// per-hour wind (one 800 hPa level at 2000 m, elevation above it clamps to it).
// Hours not in the map get 30 km/h wind and 30 km/h gust. gustAt overrides gusts.
func windPlanServer(t *testing.T, ele float64, wind map[int]float64, gustAt map[int]float64, nullHeights bool) *httptest.Server {
	t.Helper()
	times := make([]string, 24)
	w800 := make([]float64, 24)
	w700 := make([]float64, 24)
	gusts := make([]float64, 24)
	h800 := make([]any, 24)
	for h := 0; h < 24; h++ {
		times[h] = fmt.Sprintf("2026-11-20T%02d:00", h)
		w800[h] = 30
		w700[h] = 30
		gusts[h] = 30
		if nullHeights {
			h800[h] = nil
		} else {
			h800[h] = 2000.0
		}
	}
	for h, v := range wind {
		w800[h] = v
		w700[h] = v
	}
	for h, v := range gustAt {
		gusts[h] = v
	}
	hourly := map[string]any{
		"time":                       times,
		"wind_speed_800hPa":          w800,
		"wind_speed_700hPa":          w700,
		"wind_gusts_10m":             gusts,
		"geopotential_height_800hPa": h800,
		"temperature_2m":             make([]float64, 24),
		"precipitation_probability":  make([]int, 24),
		"weather_code":               make([]int, 24),
	}
	if nullHeights {
		hourly["geopotential_height_850hPa"] = make([]any, 24)
		hourly["geopotential_height_700hPa"] = make([]any, 24)
	}
	return httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		_ = json.NewEncoder(w).Encode(map[string]any{
			"elevation": ele,
			"current": map[string]any{
				"time": "2026-11-20T10:00", "temperature_2m": 0.0, "apparent_temperature": 0.0,
				"weather_code": 1, "wind_speed_10m": 10.0, "wind_gusts_10m": 10.0,
			},
			"hourly": hourly,
		})
	}))
}

func TestMountainWeatherWindPeakUsesReferenceHour(t *testing.T) {
	bucharest, _ := time.LoadLocation("Europe/Bucharest")
	now := time.Date(2026, 11, 20, 10, 0, 0, 0, bucharest)
	wind := map[int]float64{10: 70, 14: 45, 17: 60, 18: 40}
	gust := map[int]float64{10: 70, 14: 46, 17: 60, 18: 40}

	srv := windPlanServer(t, 2505, wind, gust, false)
	defer srv.Close()
	svc := env.NewEnvironmentService(srv.Client(), srv.URL+"/v1/forecast", srv.URL+"/v1/flood")
	svc.Now = func() time.Time { return now }

	a14 := time.Date(2026, 11, 20, 14, 0, 0, 0, bucharest)
	got, err := svc.FetchMountainWeather(context.Background(), 45.4, 25.4, 2505, &a14)
	if err != nil {
		t.Fatal(err)
	}
	if got.RidgeWindPeakTime != "17:00" || math.Abs(got.RidgeWindPeakKmh-60) > 0.5 || got.RidgeWindSeverity != "warning" {
		t.Fatalf("arrival 14:00: want 17:00 / 60 / warning, got %q %.1f %q", got.RidgeWindPeakTime, got.RidgeWindPeakKmh, got.RidgeWindSeverity)
	}

	a18 := time.Date(2026, 11, 20, 18, 0, 0, 0, bucharest)
	got, err = svc.FetchMountainWeather(context.Background(), 45.4, 25.4, 2505, &a18)
	if err != nil {
		t.Fatal(err)
	}
	if got.RidgeWindPeakTime != "" || math.Abs(got.RidgeWindPeakKmh-40) > 0.5 {
		t.Fatalf("arrival 18:00: want empty / 40, got %q %.1f", got.RidgeWindPeakTime, got.RidgeWindPeakKmh)
	}

	got, err = svc.FetchMountainWeather(context.Background(), 45.4, 25.4, 2505, nil)
	if err != nil {
		t.Fatal(err)
	}
	if got.RidgeWindPeakTime != "" || math.Abs(got.RidgeWindPeakKmh-70) > 0.5 {
		t.Fatalf("no arriveAt: want empty / 70, got %q %.1f", got.RidgeWindPeakTime, got.RidgeWindPeakKmh)
	}
}

func TestMountainWeatherRidgeWindFallsBackWhenHeightsMissing(t *testing.T) {
	bucharest, _ := time.LoadLocation("Europe/Bucharest")
	now := time.Date(2026, 11, 20, 10, 0, 0, 0, bucharest)
	mk := func(ele float64) *env.MountainWeatherDto {
		srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			_, _ = w.Write([]byte(`{"elevation": 2000,
				"current": {"time": "2026-11-20T10:00", "temperature_2m": 0, "apparent_temperature": 0, "weather_code": 1, "wind_speed_10m": 1, "wind_gusts_10m": 1},
				"hourly": {"time": ["2026-11-20T10:00"],
					"wind_speed_850hPa": [30.0], "wind_speed_800hPa": [44.0], "wind_speed_700hPa": [55.0],
					"wind_gusts_10m": [1.0],
					"geopotential_height_850hPa": [null], "geopotential_height_800hPa": [null], "geopotential_height_700hPa": [null],
					"temperature_2m": [0], "precipitation_probability": [0], "weather_code": [1]}}`))
		}))
		defer srv.Close()
		svc := env.NewEnvironmentService(srv.Client(), srv.URL+"/v1/forecast", srv.URL+"/v1/flood")
		svc.Now = func() time.Time { return now }
		got, err := svc.FetchMountainWeather(context.Background(), 45.4, 25.4, ele, nil)
		if err != nil {
			t.Fatal(err)
		}
		return got
	}
	if g := mk(2100); math.Abs(g.RidgeWindNowKmh-55) > 0.2 {
		t.Fatalf("ele 2100 want 700 hPa wind 55, got %.1f", g.RidgeWindNowKmh)
	}
	if g := mk(1800); math.Abs(g.RidgeWindNowKmh-44) > 0.2 {
		t.Fatalf("ele 1800 want 800 hPa wind 44, got %.1f", g.RidgeWindNowKmh)
	}
}
