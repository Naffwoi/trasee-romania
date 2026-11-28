package hooks

import (
	"bytes"
	"encoding/json"
	"fmt"
	"mime/multipart"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/pocketbase/pocketbase/apis"
	"github.com/pocketbase/pocketbase/core"
	"github.com/pocketbase/pocketbase/tools/filesystem"
	"github.com/pocketbase/pocketbase/tools/types"
)

func TestComputeAscentTable(t *testing.T) {
	baseTime := time.Date(2026, 11, 20, 8, 0, 0, 0, time.UTC)

	// ~4.45 km trail (0.04 deg lat ~ 4448 m), climbing 1000 m -> 1600 m (+600 m).
	trailWithEle := []Pt{
		{Lat: 45.4000, Lon: 25.5000, Ele: 1000, HasEle: true},
		{Lat: 45.4200, Lon: 25.5000, Ele: 1300, HasEle: true},
		{Lat: 45.4400, Lon: 25.5000, Ele: 1600, HasEle: true}, // summit
		{Lat: 45.4200, Lon: 25.5100, Ele: 1250, HasEle: true}, // descent leg
	}

	trailNoEle := []Pt{
		{Lat: 45.4000, Lon: 25.5000, HasEle: false},
		{Lat: 45.4200, Lon: 25.5000, HasEle: false},
		{Lat: 45.4400, Lon: 25.5000, HasEle: false},
	}

	cases := []struct {
		name         string
		trailPts     []Pt
		logPts       []Pt
		wantSeconds  int
		wantVerified bool
	}{
		{
			name:     "clean ascent",
			trailPts: trailWithEle,
			logPts: []Pt{
				{Lat: 45.4001, Lon: 25.5000, Time: baseTime},                       // ~11 m from start
				{Lat: 45.4150, Lon: 25.5000, Time: baseTime.Add(30 * time.Minute)}, // mid climb
				{Lat: 45.4250, Lon: 25.5000, Time: baseTime.Add(60 * time.Minute)}, // mid climb
				{Lat: 45.4398, Lon: 25.5000, Time: baseTime.Add(90 * time.Minute)}, // ~22 m from summit (5400s)
				{Lat: 45.4400, Lon: 25.5001, Time: baseTime.Add(95 * time.Minute)}, // lingering on summit
				{Lat: 45.4000, Lon: 25.5000, Time: baseTime.Add(160 * time.Minute)}, // back at trailhead
			},
			wantSeconds:  5400,
			wantVerified: true,
		},
		{
			name:     "pause at trailhead excluded, mid-hike break kept",
			trailPts: trailWithEle,
			logPts: []Pt{
				{Lat: 45.4000, Lon: 25.5000, Time: baseTime},                        // arrives at parking
				{Lat: 45.4005, Lon: 25.5000, Time: baseTime.Add(10 * time.Minute)},  // ~55 m from start
				{Lat: 45.4009, Lon: 25.5000, Time: baseTime.Add(20 * time.Minute)},  // ~100 m from start -> t_start!
				{Lat: 45.4200, Lon: 25.5000, Time: baseTime.Add(50 * time.Minute)},  // cabin
				{Lat: 45.4200, Lon: 25.5001, Time: baseTime.Add(70 * time.Minute)},  // 20m break at cabin (NOT subtracted)
				{Lat: 45.4397, Lon: 25.5000, Time: baseTime.Add(110 * time.Minute)}, // ~33 m from summit -> 90 min from t_start = 5400s
			},
			wantSeconds:  5400,
			wantVerified: true,
		},
		{
			name:     "no timestamps -> unverified",
			trailPts: trailWithEle,
			logPts: []Pt{
				{Lat: 45.4000, Lon: 25.5000},
				{Lat: 45.4200, Lon: 25.5000},
				{Lat: 45.4400, Lon: 25.5000},
			},
			wantSeconds:  0,
			wantVerified: false,
		},
		{
			name:     "fewer than 50 percent timestamps -> unverified",
			trailPts: trailWithEle,
			logPts: []Pt{
				{Lat: 45.4000, Lon: 25.5000, Time: baseTime},
				{Lat: 45.4100, Lon: 25.5000},
				{Lat: 45.4200, Lon: 25.5000},
				{Lat: 45.4300, Lon: 25.5000},
				{Lat: 45.4400, Lon: 25.5000, Time: baseTime.Add(90 * time.Minute)},
			},
			wantVerified: false,
		},
		{
			name: "teleport (> 10 km/h) -> unverified",
			// ~6.67 km horizontal, +200 m vertical (so vertical speed is 800 m/h <= 1500 m/h, isolating > 10 km/h horizontal).
			trailPts: []Pt{
				{Lat: 45.4000, Lon: 25.5000, Ele: 1000, HasEle: true},
				{Lat: 45.4600, Lon: 25.5000, Ele: 1200, HasEle: true},
			},
			logPts: []Pt{
				{Lat: 45.4000, Lon: 25.5000, Time: baseTime},
				{Lat: 45.4600, Lon: 25.5000, Time: baseTime.Add(15 * time.Minute)}, // 6.67 km in 0.25h = 26.7 km/h
			},
			wantSeconds:  900,
			wantVerified: false,
		},
		{
			name: "excessive vertical speed (> 1500 m/h) -> unverified",
			trailPts: []Pt{
				{Lat: 45.4000, Lon: 25.5000, Ele: 1000, HasEle: true},
				{Lat: 45.4100, Lon: 25.5000, Ele: 2000, HasEle: true}, // 1000 m climb in 1.1 km
			},
			logPts: []Pt{
				{Lat: 45.4000, Lon: 25.5000, Time: baseTime},
				{Lat: 45.4100, Lon: 25.5000, Time: baseTime.Add(20 * time.Minute)}, // 1000 m in 0.33h = 3000 m/h
			},
			wantSeconds:  1200,
			wantVerified: false,
		},
		{
			name:     "summit never reached -> unverified",
			trailPts: trailWithEle,
			logPts: []Pt{
				{Lat: 45.4000, Lon: 25.5000, Time: baseTime},
				{Lat: 45.4200, Lon: 25.5000, Time: baseTime.Add(45 * time.Minute)},
				{Lat: 45.4350, Lon: 25.5000, Time: baseTime.Add(80 * time.Minute)}, // ~555 m short of summit
			},
			wantSeconds:  0,
			wantVerified: false,
		},
		{
			name:     "trail without elevation -> unverified",
			trailPts: trailNoEle,
			logPts: []Pt{
				{Lat: 45.4000, Lon: 25.5000, Time: baseTime},
				{Lat: 45.4200, Lon: 25.5000, Time: baseTime.Add(45 * time.Minute)},
				{Lat: 45.4400, Lon: 25.5000, Time: baseTime.Add(90 * time.Minute)},
			},
			wantSeconds:  0,
			wantVerified: false,
		},
		{
			name:     "too short (< 5 min) -> unverified",
			trailPts: []Pt{{Lat: 45.4000, Lon: 25.5000, Ele: 1000, HasEle: true}, {Lat: 45.4030, Lon: 25.5000, Ele: 1050, HasEle: true}},
			logPts: []Pt{
				{Lat: 45.4000, Lon: 25.5000, Time: baseTime},
				{Lat: 45.4030, Lon: 25.5000, Time: baseTime.Add(4 * time.Minute)}, // 240s < 300s
			},
			wantSeconds:  240,
			wantVerified: false,
		},
		{
			name:     "too long (> 24 h) -> unverified",
			trailPts: trailWithEle,
			logPts: []Pt{
				{Lat: 45.4000, Lon: 25.5000, Time: baseTime},
				{Lat: 45.4400, Lon: 25.5000, Time: baseTime.Add(25 * time.Hour)}, // 90000s > 86400s
			},
			wantSeconds:  90000,
			wantVerified: false,
		},
		{
			name:     "two-point GPX (too few fixes) -> unverified",
			trailPts: trailWithEle,
			logPts: []Pt{
				{Lat: 45.4000, Lon: 25.5000, Time: baseTime},
				{Lat: 45.4400, Lon: 25.5000, Time: baseTime.Add(90 * time.Minute)},
			},
			wantSeconds:  5400,
			wantVerified: false,
		},
		{
			name:     "single teleporting segment with plausible average -> unverified",
			trailPts: trailWithEle,
			logPts: []Pt{
				{Lat: 45.4000, Lon: 25.5000, Time: baseTime},
				{Lat: 45.4300, Lon: 25.5000, Time: baseTime.Add(2 * time.Minute)}, // 3.3 km in 2 min
				{Lat: 45.4301, Lon: 25.5000, Time: baseTime.Add(40 * time.Minute)},
				{Lat: 45.4302, Lon: 25.5000, Time: baseTime.Add(80 * time.Minute)},
				{Lat: 45.4400, Lon: 25.5000, Time: baseTime.Add(90 * time.Minute)},
			},
			wantSeconds:  5400,
			wantVerified: false,
		},
		{
			name:     "exactly 50 percent timestamps -> verified",
			trailPts: trailWithEle,
			logPts: []Pt{
				{Lat: 45.4000, Lon: 25.5000, Time: baseTime},
				{Lat: 45.4150, Lon: 25.5000},
				{Lat: 45.4250, Lon: 25.5000},
				{Lat: 45.4400, Lon: 25.5000, Time: baseTime.Add(90 * time.Minute)},
			},
			wantSeconds:  5400,
			wantVerified: true,
		},
	}

	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			gotSec, gotVer := ComputeAscent(tc.trailPts, tc.logPts)
			if gotVer != tc.wantVerified {
				t.Fatalf("verified = %v, want %v (seconds=%d)", gotVer, tc.wantVerified, gotSec)
			}
			if tc.wantSeconds > 0 && gotSec != tc.wantSeconds {
				t.Fatalf("seconds = %d, want %d", gotSec, tc.wantSeconds)
			}
			if tc.wantSeconds == 0 && tc.wantVerified == false && (strings.Contains(tc.name, "never reached") || strings.Contains(tc.name, "without elevation") || strings.Contains(tc.name, "no timestamps")) {
				if gotSec != 0 {
					t.Fatalf("seconds = %d, want 0", gotSec)
				}
			}
		})
	}
}

func buildGPXXML(pts []Pt) []byte {
	var sb strings.Builder
	sb.WriteString(`<?xml version="1.0" encoding="UTF-8"?><gpx version="1.1" creator="test"><trk><trkseg>`)
	for _, p := range pts {
		sb.WriteString(fmt.Sprintf(`<trkpt lat="%.6f" lon="%.6f">`, p.Lat, p.Lon))
		if p.HasEle {
			sb.WriteString(fmt.Sprintf(`<ele>%.1f</ele>`, p.Ele))
		}
		if !p.Time.IsZero() {
			sb.WriteString(fmt.Sprintf(`<time>%s</time>`, p.Time.UTC().Format(time.RFC3339)))
		}
		sb.WriteString(`</trkpt>`)
	}
	sb.WriteString(`</trkseg></trk></gpx>`)
	return []byte(sb.String())
}

func TestSummitLogAscentHooksAndTrailAscentCount(t *testing.T) {
	t.Setenv("ORIGIN", "https://trasee.skillfy.ro")
	t.Setenv("POCKETBASE_ENCRYPTION_KEY", "0123456789abcdef0123456789abcdef")

	app := core.NewBaseApp(core.BaseAppConfig{
		DataDir:       t.TempDir(),
		EncryptionEnv: "POCKETBASE_ENCRYPTION_KEY",
	})
	app.Settings().Logs.MaxDays = 0
	if err := app.Bootstrap(); err != nil {
		t.Fatalf("bootstrap: %v", err)
	}
	t.Cleanup(func() {
		_ = app.ResetBootstrapState()
	})

	usersCol, _ := app.FindCollectionByNameOrId("users")
	if usersCol.Fields.GetByName("username") == nil {
		usersCol.Fields.Add(&core.TextField{Name: "username", Required: true})
	}
	_ = app.Save(usersCol)

	actorsCol := core.NewBaseCollection("activitypub_actors")
	actorsCol.Fields.Add(
		&core.RelationField{Name: "user", CollectionId: usersCol.Id, MaxSelect: 1, CascadeDelete: true},
		&core.TextField{Name: "username"},
		&core.TextField{Name: "preferred_username"},
		&core.BoolField{Name: "is_local"},
	)
	if err := app.Save(actorsCol); err != nil {
		t.Fatal(err)
	}

	trailsCol := core.NewBaseCollection("trails")
	trailsCol.Fields.Add(
		&core.TextField{Name: "name", Required: true},
		&core.RelationField{Name: "author", CollectionId: actorsCol.Id, Required: true, MaxSelect: 1},
		&core.BoolField{Name: "public"},
		&core.FileField{Name: "gpx", MaxSelect: 1, MaxSize: 5 * 1024 * 1024},
		&core.NumberField{Name: "ascent_count"},
	)
	if err := app.Save(trailsCol); err != nil {
		t.Fatal(err)
	}

	logsCol := core.NewBaseCollection("summit_logs")
	logsCol.CreateRule = types.Pointer(`@request.auth.id != ""`)
	logsCol.UpdateRule = types.Pointer(`@request.auth.id != "" && author.user = @request.auth.id`)
	logsCol.DeleteRule = types.Pointer(`@request.auth.id != "" && author.user = @request.auth.id`)
	logsCol.Fields.Add(
		&core.TextField{Name: "text"},
		&core.RelationField{Name: "trail", CollectionId: trailsCol.Id, Required: true, MaxSelect: 1, CascadeDelete: true},
		&core.RelationField{Name: "author", CollectionId: actorsCol.Id, Required: true, MaxSelect: 1},
		&core.FileField{Name: "gpx", MaxSelect: 1, MaxSize: 5 * 1024 * 1024},
		&core.NumberField{Name: "ascent_seconds"},
		&core.BoolField{Name: "ascent_verified"},
		&core.BoolField{Name: "gps_verified"},
		&core.NumberField{Name: "coverage_ratio", Min: types.Pointer(0.0), Max: types.Pointer(1.0)},
	)
	if err := app.Save(logsCol); err != nil {
		t.Fatal(err)
	}

	app.OnRecordCreateRequest("summit_logs").BindFunc(GuardSummitLogAscentFields())
	app.OnRecordUpdateRequest("summit_logs").BindFunc(GuardSummitLogAscentFields())
	app.OnRecordAfterCreateSuccess("summit_logs").BindFunc(UpdateSummitLogAscentHandler())
	app.OnRecordAfterUpdateSuccess("summit_logs").BindFunc(UpdateSummitLogAscentHandler())
	app.OnRecordAfterDeleteSuccess("summit_logs").BindFunc(DeleteSummitLogAscentHandler())

	u := core.NewRecord(usersCol)
	u.Set("username", "hiker")
	u.SetEmail("hiker@example.com")
	u.SetPassword("StrongPass123!")
	u.Set("verified", true)
	if err := app.Save(u); err != nil {
		t.Fatal(err)
	}
	token, _ := u.NewAuthToken()

	actor := core.NewRecord(actorsCol)
	actor.Set("user", u.Id)
	actor.Set("username", "hiker")
	actor.Set("preferred_username", "hiker")
	actor.Set("is_local", true)
	if err := app.Save(actor); err != nil {
		t.Fatal(err)
	}

	trailGPX := buildGPXXML([]Pt{
		{Lat: 45.4000, Lon: 25.5000, Ele: 1000, HasEle: true},
		{Lat: 45.4200, Lon: 25.5000, Ele: 1300, HasEle: true},
		{Lat: 45.4400, Lon: 25.5000, Ele: 1600, HasEle: true},
	})
	trailFile, err := filesystem.NewFileFromBytes(trailGPX, "trail.gpx")
	if err != nil {
		t.Fatal(err)
	}
	trail := core.NewRecord(trailsCol)
	trail.Set("name", "Bucegi")
	trail.Set("author", actor.Id)
	trail.Set("public", true)
	trail.Set("gpx", trailFile)
	if err := app.Save(trail); err != nil {
		t.Fatal(err)
	}

	pbRouter, err := apis.NewRouter(app)
	if err != nil {
		t.Fatal(err)
	}
	mux, err := pbRouter.BuildMux()
	if err != nil {
		t.Fatal(err)
	}

	// 1. Spoofed request without GPX -> reset to (0, false), trail ascent_count = 1.
	spoofBody := `{"trail":"` + trail.Id + `","author":"` + actor.Id + `","ascent_seconds":999,"ascent_verified":true}`
	req1 := httptest.NewRequest(http.MethodPost, "/api/collections/summit_logs/records", strings.NewReader(spoofBody))
	req1.Header.Set("Content-Type", "application/json")
	req1.Header.Set("Authorization", "Bearer "+token)
	rec1 := httptest.NewRecorder()
	mux.ServeHTTP(rec1, req1)
	if rec1.Code != http.StatusOK {
		t.Fatalf("create log1 = %d: %s", rec1.Code, rec1.Body.String())
	}
	var log1Resp map[string]any
	_ = json.Unmarshal(rec1.Body.Bytes(), &log1Resp)
	log1ID, _ := log1Resp["id"].(string)
	log1Rec, _ := app.FindRecordById("summit_logs", log1ID)
	if log1Rec.GetInt("ascent_seconds") != 0 || log1Rec.GetBool("ascent_verified") {
		t.Fatalf("spoofed ascent survived: sec=%d verified=%v", log1Rec.GetInt("ascent_seconds"), log1Rec.GetBool("ascent_verified"))
	}
	trailAfter1, _ := app.FindRecordById("trails", trail.Id)
	if trailAfter1.GetInt("ascent_count") != 1 {
		t.Fatalf("ascent_count = %d, want 1", trailAfter1.GetInt("ascent_count"))
	}

	// 2. Multipart summit log upload with valid GPX -> computed & verified, ascent_count = 2.
	t0 := time.Date(2026, 11, 20, 8, 0, 0, 0, time.UTC)
	validLogGPX := buildGPXXML([]Pt{
		{Lat: 45.4001, Lon: 25.5000, Time: t0},
		{Lat: 45.4100, Lon: 25.5000, Time: t0.Add(22 * time.Minute)},
		{Lat: 45.4200, Lon: 25.5000, Time: t0.Add(45 * time.Minute)},
		{Lat: 45.4300, Lon: 25.5000, Time: t0.Add(68 * time.Minute)},
		{Lat: 45.4399, Lon: 25.5000, Time: t0.Add(90 * time.Minute)},
	})
	var buf bytes.Buffer
	mw := multipart.NewWriter(&buf)
	_ = mw.WriteField("trail", trail.Id)
	_ = mw.WriteField("author", actor.Id)
	fw, _ := mw.CreateFormFile("gpx", "ascent.gpx")
	_, _ = fw.Write(validLogGPX)
	_ = mw.Close()

	req2 := httptest.NewRequest(http.MethodPost, "/api/collections/summit_logs/records", &buf)
	req2.Header.Set("Content-Type", mw.FormDataContentType())
	req2.Header.Set("Authorization", "Bearer "+token)
	rec2 := httptest.NewRecorder()
	mux.ServeHTTP(rec2, req2)
	if rec2.Code != http.StatusOK {
		t.Fatalf("create log2 = %d: %s", rec2.Code, rec2.Body.String())
	}
	var log2Resp map[string]any
	_ = json.Unmarshal(rec2.Body.Bytes(), &log2Resp)
	log2ID, _ := log2Resp["id"].(string)
	log2Rec, _ := app.FindRecordById("summit_logs", log2ID)
	if log2Rec.GetInt("ascent_seconds") != 5400 || !log2Rec.GetBool("ascent_verified") {
		t.Fatalf("log2 ascent = (%d, %v), want (5400, true)", log2Rec.GetInt("ascent_seconds"), log2Rec.GetBool("ascent_verified"))
	}
	trailAfter2, _ := app.FindRecordById("trails", trail.Id)
	if trailAfter2.GetInt("ascent_count") != 2 {
		t.Fatalf("ascent_count = %d, want 2", trailAfter2.GetInt("ascent_count"))
	}

	// 3. Delete log1 -> ascent_count decrements to 1.
	reqDel := httptest.NewRequest(http.MethodDelete, "/api/collections/summit_logs/records/"+log1ID, nil)
	reqDel.Header.Set("Authorization", "Bearer "+token)
	recDel := httptest.NewRecorder()
	mux.ServeHTTP(recDel, reqDel)
	if recDel.Code != http.StatusNoContent {
		t.Fatalf("delete log1 = %d: %s", recDel.Code, recDel.Body.String())
	}
	trailAfterDel, _ := app.FindRecordById("trails", trail.Id)
	if trailAfterDel.GetInt("ascent_count") != 1 {
		t.Fatalf("ascent_count after delete = %d, want 1", trailAfterDel.GetInt("ascent_count"))
	}
}

func makeLinearTrailPts(n int, startLat, stepLat, lon float64) []Pt {
	pts := make([]Pt, n)
	for i := 0; i < n; i++ {
		pts[i] = Pt{Lat: startLat + float64(i)*stepLat, Lon: lon}
	}
	return pts
}

func TestComputeTrailCoverageRatioAndAntiCheat(t *testing.T) {
	// ~4.0 km trail (161 points spaced ~25m apart: 0.000225 deg lat ~ 25m).
	trail := makeLinearTrailPts(161, 45.4000, 0.000225, 25.5000)

	// 82% coverage (~132 points) within 15m east (~0.00019 deg lon at 45.4N).
	fullLog := makeLinearTrailPts(132, 45.4000, 0.000225, 25.50019)
	ratioFull := ComputeTrailCoverageRatio(trail, fullLog)
	if ratioFull < 0.75 || ratioFull > 0.86 {
		t.Fatalf("full ratio = %v, want in [0.75, 0.86]", ratioFull)
	}

	// 50% coverage -> < 0.75.
	partialLog := makeLinearTrailPts(81, 45.4000, 0.000225, 25.5001)
	ratioPartial := ComputeTrailCoverageRatio(trail, partialLog)
	if ratioPartial >= 0.75 || ratioPartial < 0.45 {
		t.Fatalf("partial ratio = %v, want in [0.45, 0.75)", ratioPartial)
	}

	// Anti-cheat: 10 repeated laps on only the first 500m (21 points = 12.5% of 4km).
	seg := makeLinearTrailPts(21, 45.4000, 0.000225, 25.5000)
	var laps []Pt
	for i := 0; i < 10; i++ {
		laps = append(laps, seg...)
	}
	ratioLaps := ComputeTrailCoverageRatio(trail, laps)
	if ratioLaps > 0.16 {
		t.Fatalf("repeated laps anti-cheat failed: ratio = %v, want <= 0.16", ratioLaps)
	}

	// ClampCoverageRatio bounds.
	if ClampCoverageRatio(-0.4) != 0 || ClampCoverageRatio(1.4) != 1 || ClampCoverageRatio(0.82) != 0.82 {
		t.Fatal("ClampCoverageRatio failed bounds")
	}
}

func TestSummitLogCoverageVerificationAndAntiSpoof(t *testing.T) {
	t.Setenv("ORIGIN", "https://trasee.skillfy.ro")
	t.Setenv("POCKETBASE_ENCRYPTION_KEY", "0123456789abcdef0123456789abcdef")

	app := core.NewBaseApp(core.BaseAppConfig{
		DataDir:       t.TempDir(),
		EncryptionEnv: "POCKETBASE_ENCRYPTION_KEY",
	})
	app.Settings().Logs.MaxDays = 0
	if err := app.Bootstrap(); err != nil {
		t.Fatalf("bootstrap: %v", err)
	}
	t.Cleanup(func() { _ = app.ResetBootstrapState() })

	usersCol, _ := app.FindCollectionByNameOrId("users")
	if usersCol.Fields.GetByName("username") == nil {
		usersCol.Fields.Add(&core.TextField{Name: "username", Required: true})
	}
	_ = app.Save(usersCol)

	actorsCol := core.NewBaseCollection("activitypub_actors")
	actorsCol.Fields.Add(
		&core.RelationField{Name: "user", CollectionId: usersCol.Id, MaxSelect: 1, CascadeDelete: true},
		&core.TextField{Name: "username"},
		&core.TextField{Name: "preferred_username"},
		&core.BoolField{Name: "is_local"},
	)
	_ = app.Save(actorsCol)

	trailsCol := core.NewBaseCollection("trails")
	trailsCol.Fields.Add(
		&core.TextField{Name: "name", Required: true},
		&core.RelationField{Name: "author", CollectionId: actorsCol.Id, Required: true, MaxSelect: 1},
		&core.BoolField{Name: "public"},
		&core.FileField{Name: "gpx", MaxSelect: 1, MaxSize: 5 * 1024 * 1024},
		&core.NumberField{Name: "ascent_count"},
	)
	_ = app.Save(trailsCol)

	logsCol := core.NewBaseCollection("summit_logs")
	logsCol.CreateRule = types.Pointer(`@request.auth.id != ""`)
	logsCol.UpdateRule = types.Pointer(`@request.auth.id != "" && author.user = @request.auth.id`)
	logsCol.Fields.Add(
		&core.TextField{Name: "text"},
		&core.RelationField{Name: "trail", CollectionId: trailsCol.Id, Required: true, MaxSelect: 1, CascadeDelete: true},
		&core.RelationField{Name: "author", CollectionId: actorsCol.Id, Required: true, MaxSelect: 1},
		&core.FileField{Name: "gpx", MaxSelect: 1, MaxSize: 5 * 1024 * 1024},
		&core.NumberField{Name: "ascent_seconds"},
		&core.BoolField{Name: "ascent_verified"},
		&core.BoolField{Name: "gps_verified"},
		&core.NumberField{Name: "coverage_ratio", Min: types.Pointer(0.0), Max: types.Pointer(1.0)},
	)
	_ = app.Save(logsCol)

	app.OnRecordCreateRequest("summit_logs").BindFunc(GuardSummitLogAscentFields())
	app.OnRecordUpdateRequest("summit_logs").BindFunc(GuardSummitLogAscentFields())
	app.OnRecordAfterCreateSuccess("summit_logs").BindFunc(UpdateSummitLogAscentHandler())
	app.OnRecordAfterUpdateSuccess("summit_logs").BindFunc(UpdateSummitLogAscentHandler())

	u := core.NewRecord(usersCol)
	u.Set("username", "covhiker")
	u.SetEmail("cov@example.com")
	u.SetPassword("StrongPass123!")
	u.Set("verified", true)
	_ = app.Save(u)
	token, _ := u.NewAuthToken()

	actor := core.NewRecord(actorsCol)
	actor.Set("user", u.Id)
	actor.Set("username", "covhiker")
	actor.Set("preferred_username", "covhiker")
	actor.Set("is_local", true)
	_ = app.Save(actor)

	// Trail without elevation so ascent_verified is always false, isolating coverage_ratio >= 0.75.
	trailPts := makeLinearTrailPts(41, 45.4000, 0.000225, 25.5000)
	trailFile, _ := filesystem.NewFileFromBytes(buildGPXXML(trailPts), "trail.gpx")
	trail := core.NewRecord(trailsCol)
	trail.Set("name", "Flat Ridge")
	trail.Set("author", actor.Id)
	trail.Set("public", true)
	trail.Set("gpx", trailFile)
	_ = app.Save(trail)

	pbRouter, _ := apis.NewRouter(app)
	mux, _ := pbRouter.BuildMux()

	// 1. Spoof gps_verified=true & coverage_ratio=0.99 without GPX -> reset to false, 0.
	reqSpoof := httptest.NewRequest(
		http.MethodPost,
		"/api/collections/summit_logs/records",
		strings.NewReader(`{"trail":"`+trail.Id+`","author":"`+actor.Id+`","gps_verified":true,"coverage_ratio":0.99}`),
	)
	reqSpoof.Header.Set("Content-Type", "application/json")
	reqSpoof.Header.Set("Authorization", "Bearer "+token)
	recSpoof := httptest.NewRecorder()
	mux.ServeHTTP(recSpoof, reqSpoof)
	if recSpoof.Code != http.StatusOK {
		t.Fatalf("spoof status = %d: %s", recSpoof.Code, recSpoof.Body.String())
	}
	var spoofResp map[string]any
	_ = json.Unmarshal(recSpoof.Body.Bytes(), &spoofResp)
	spoofRec, _ := app.FindRecordById("summit_logs", spoofResp["id"].(string))
	if spoofRec.GetBool("gps_verified") || spoofRec.GetFloat("coverage_ratio") != 0 {
		t.Fatalf("spoofed coverage survived: verified=%v ratio=%v", spoofRec.GetBool("gps_verified"), spoofRec.GetFloat("coverage_ratio"))
	}

	// 2. Upload GPX covering ~85% of trail -> gps_verified=true, coverage_ratio >= 0.75 (while ascent_verified=false).
	logPts := makeLinearTrailPts(35, 45.4000, 0.000225, 25.5001)
	var buf bytes.Buffer
	mw := multipart.NewWriter(&buf)
	_ = mw.WriteField("trail", trail.Id)
	_ = mw.WriteField("author", actor.Id)
	fw, _ := mw.CreateFormFile("gpx", "track.gpx")
	_, _ = fw.Write(buildGPXXML(logPts))
	_ = mw.Close()

	reqOK := httptest.NewRequest(http.MethodPost, "/api/collections/summit_logs/records", &buf)
	reqOK.Header.Set("Content-Type", mw.FormDataContentType())
	reqOK.Header.Set("Authorization", "Bearer "+token)
	recOK := httptest.NewRecorder()
	mux.ServeHTTP(recOK, reqOK)
	if recOK.Code != http.StatusOK {
		t.Fatalf("upload status = %d: %s", recOK.Code, recOK.Body.String())
	}
	var okResp map[string]any
	_ = json.Unmarshal(recOK.Body.Bytes(), &okResp)
	okRec, _ := app.FindRecordById("summit_logs", okResp["id"].(string))
	if okRec.GetBool("ascent_verified") {
		t.Fatal("expected ascent_verified=false on flat trail without elevation")
	}
	if !okRec.GetBool("gps_verified") || okRec.GetFloat("coverage_ratio") < 0.75 || okRec.GetFloat("coverage_ratio") > 1.0 {
		t.Fatalf("expected gps_verified=true and coverage_ratio in [0.75, 1.0], got verified=%v ratio=%v",
			okRec.GetBool("gps_verified"), okRec.GetFloat("coverage_ratio"))
	}
}
