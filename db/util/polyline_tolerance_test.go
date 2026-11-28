package util

import (
	"fmt"
	"math"
	"strings"
	"testing"

	"github.com/pocketbase/pocketbase/core"
	"github.com/pocketbase/pocketbase/tools/filesystem"
	"github.com/twpayne/go-polyline"
)

func newPolylineTestApp(t *testing.T) (*core.BaseApp, *core.Collection) {
	t.Helper()
	app := core.NewBaseApp(core.BaseAppConfig{DataDir: t.TempDir()})
	app.Settings().Logs.MaxDays = 0
	if err := app.Bootstrap(); err != nil {
		t.Fatalf("bootstrap test app: %v", err)
	}
	t.Cleanup(func() {
		if err := app.ResetBootstrapState(); err != nil {
			t.Error(err)
		}
	})

	trailsCol := core.NewBaseCollection("trails")
	trailsCol.Fields.Add(
		&core.TextField{Name: "name"},
		&core.FileField{Name: "gpx", MaxSelect: 1, MaxSize: 10 * 1024 * 1024},
		&core.TextField{Name: "polyline", Max: 5 * 1024 * 1024},
		&core.NumberField{Name: "lat"},
		&core.NumberField{Name: "lon"},
		&core.NumberField{Name: "min_lat"},
		&core.NumberField{Name: "max_lat"},
		&core.NumberField{Name: "min_lon"},
		&core.NumberField{Name: "max_lon"},
		&core.NumberField{Name: "bounding_box_diagonal"},
		&core.BoolField{Name: "is_loop"},
	)
	if err := app.Save(trailsCol); err != nil {
		t.Fatalf("save trails collection: %v", err)
	}
	return app, trailsCol
}

func pointToPolylineMinDistanceMeters(pt [2]float64, poly [][2]float64) float64 {
	const metersPerDegLat = 111132.92
	cosLat := math.Cos(pt[0] * math.Pi / 180.0)
	metersPerDegLon := metersPerDegLat * cosLat

	px := pt[1] * metersPerDegLon
	py := pt[0] * metersPerDegLat

	best := math.Inf(1)
	for i := 1; i < len(poly); i++ {
		ax := poly[i-1][1] * metersPerDegLon
		ay := poly[i-1][0] * metersPerDegLat
		bx := poly[i][1] * metersPerDegLon
		by := poly[i][0] * metersPerDegLat
		dx := bx - ax
		dy := by - ay
		segLenSq := dx*dx + dy*dy
		t := 0.0
		if segLenSq > 1e-9 {
			t = ((px-ax)*dx + (py-ay)*dy) / segLenSq
			if t < 0 {
				t = 0
			} else if t > 1 {
				t = 1
			}
		}
		ex := (px - ax) - t*dx
		ey := (py - ay) - t*dy
		d := math.Hypot(ex, ey)
		if d < best {
			best = d
		}
	}
	return best
}

func TestPolylineToleranceZigZag1Km(t *testing.T) {
	if PolylineToleranceMeters != 10.0 {
		t.Fatalf("PolylineToleranceMeters = %v, want 10.0", PolylineToleranceMeters)
	}

	app, trailsCol := newPolylineTestApp(t)

	// Build a 1 km track moving north in 10 legs of 100 m, zig-zagging 15 m each side,
	// with 5 sub-steps per leg so simplification actively drops collinear points while keeping bends.
	const metersPerDegLat = 111132.92
	baseLat := 45.50000
	baseLon := 25.50000
	metersPerDegLon := metersPerDegLat * math.Cos(baseLat*math.Pi/180.0)

	const numApexes = 11 // 0 m, 100 m, ..., 1000 m
	apexes := make([][2]float64, numApexes)
	for i := 0; i < numApexes; i++ {
		northM := float64(i) * 100.0
		eastM := 0.0
		if i > 0 && i < numApexes-1 {
			if i%2 == 1 {
				eastM = 15.0
			} else {
				eastM = -15.0
			}
		}
		apexes[i] = [2]float64{
			baseLat + northM/metersPerDegLat,
			baseLon + eastM/metersPerDegLon,
		}
	}

	origPts := make([][2]float64, 0, 51)
	var sb strings.Builder
	sb.WriteString(`<?xml version="1.0" encoding="UTF-8"?><gpx version="1.1"><trk><trkseg>`)
	for i := 0; i < len(apexes)-1; i++ {
		for s := 0; s < 5; s++ {
			frac := float64(s) / 5.0
			lat := apexes[i][0] + (apexes[i+1][0]-apexes[i][0])*frac
			lon := apexes[i][1] + (apexes[i+1][1]-apexes[i][1])*frac
			origPts = append(origPts, [2]float64{lat, lon})
			fmt.Fprintf(&sb, `<trkpt lat="%.7f" lon="%.7f"></trkpt>`, lat, lon)
		}
	}
	lastApex := apexes[len(apexes)-1]
	origPts = append(origPts, lastApex)
	fmt.Fprintf(&sb, `<trkpt lat="%.7f" lon="%.7f"></trkpt></trkseg></trk></gpx>`, lastApex[0], lastApex[1])

	simplified := SimplifyLatLonMeters(origPts, PolylineToleranceMeters)
	if len(simplified) < 10 {
		t.Fatalf("SimplifyLatLonMeters kept %d points, want >= 10", len(simplified))
	}
	for idx, pt := range origPts {
		if d := pointToPolylineMinDistanceMeters(pt, simplified); d > 10.0 {
			t.Fatalf("original point %d is %.2f m from simplified line (> 10 m)", idx, d)
		}
	}

	gpxFile, err := filesystem.NewFileFromBytes([]byte(sb.String()), "zigzag1km.gpx")
	if err != nil {
		t.Fatalf("new file: %v", err)
	}
	rec := core.NewRecord(trailsCol)
	rec.Set("name", "ZigZag 1km")
	rec.Set("gpx", gpxFile)

	geom, err := ComputeTrailGeometry(app, rec)
	if err != nil {
		t.Fatalf("ComputeTrailGeometry: %v", err)
	}
	decoded, _, err := polyline.DecodeCoords([]byte(geom.Polyline))
	if err != nil {
		t.Fatalf("DecodeCoords: %v", err)
	}
	if len(decoded) < 10 {
		t.Fatalf("encoded polyline kept %d points, want >= 10", len(decoded))
	}
	decodedPairs := make([][2]float64, len(decoded))
	for i, c := range decoded {
		decodedPairs[i] = [2]float64{c[0], c[1]}
	}
	for idx, pt := range origPts {
		if d := pointToPolylineMinDistanceMeters(pt, decodedPairs); d > 10.0 {
			t.Fatalf("original point %d is %.2f m from decoded polyline (> 10 m)", idx, d)
		}
	}
}

func TestPolylineDisjointAndCloseSegments(t *testing.T) {
	app, trailsCol := newPolylineTestApp(t)

	t.Run("2 segments 400 m apart yields polyline with ONLY longer segment", func(t *testing.T) {
		// Segment 1: ~200 m north from 45.50000 to 45.50180
		// Gap: ~400 m north from 45.50180 to 45.50540 (> 300 m)
		// Segment 2 (longer): ~600 m north from 45.50540 to 45.51080
		const gpxXML = `<?xml version="1.0" encoding="UTF-8"?><gpx version="1.1"><trk>
			<trkseg>
				<trkpt lat="45.50000" lon="25.50000"></trkpt>
				<trkpt lat="45.50180" lon="25.50000"></trkpt>
			</trkseg>
			<trkseg>
				<trkpt lat="45.50540" lon="25.50000"></trkpt>
				<trkpt lat="45.50810" lon="25.50100"></trkpt>
				<trkpt lat="45.51080" lon="25.50000"></trkpt>
			</trkseg>
		</trk></gpx>`

		f, err := filesystem.NewFileFromBytes([]byte(gpxXML), "disjoint.gpx")
		if err != nil {
			t.Fatalf("new file: %v", err)
		}
		rec := core.NewRecord(trailsCol)
		rec.Set("gpx", f)

		geom, err := ComputeTrailGeometry(app, rec)
		if err != nil {
			t.Fatalf("ComputeTrailGeometry: %v", err)
		}
		decoded, _, err := polyline.DecodeCoords([]byte(geom.Polyline))
		if err != nil {
			t.Fatalf("DecodeCoords: %v", err)
		}
		if len(decoded) != 3 {
			t.Fatalf("expected 3 points from longer segment only, got %d: %v", len(decoded), decoded)
		}
		if math.Abs(decoded[0][0]-45.50540) > 1e-4 {
			t.Fatalf("expected polyline to start at longer segment (45.50540), got %v", decoded[0][0])
		}
		// Bounds must still reflect all points including segment 1.
		if math.Abs(geom.MinLat-45.50000) > 1e-5 {
			t.Fatalf("expected MinLat from all points (45.50000), got %v", geom.MinLat)
		}
	})

	t.Run("2 segments 20 m apart are both kept in order", func(t *testing.T) {
		// Segment 1 ends at 45.50180, Segment 2 starts at 45.50198 (~20 m north, <= 300 m)
		const gpxXML = `<?xml version="1.0" encoding="UTF-8"?><gpx version="1.1"><trk>
			<trkseg>
				<trkpt lat="45.50000" lon="25.50000"></trkpt>
				<trkpt lat="45.50180" lon="25.50000"></trkpt>
			</trkseg>
			<trkseg>
				<trkpt lat="45.50198" lon="25.50000"></trkpt>
				<trkpt lat="45.50500" lon="25.50000"></trkpt>
			</trkseg>
		</trk></gpx>`

		f, err := filesystem.NewFileFromBytes([]byte(gpxXML), "joined.gpx")
		if err != nil {
			t.Fatalf("new file: %v", err)
		}
		rec := core.NewRecord(trailsCol)
		rec.Set("gpx", f)

		geom, err := ComputeTrailGeometry(app, rec)
		if err != nil {
			t.Fatalf("ComputeTrailGeometry: %v", err)
		}
		decoded, _, err := polyline.DecodeCoords([]byte(geom.Polyline))
		if err != nil {
			t.Fatalf("DecodeCoords: %v", err)
		}
		if len(decoded) != 4 {
			t.Fatalf("expected 4 points from both segments in order, got %d: %v", len(decoded), decoded)
		}
		if math.Abs(decoded[0][0]-45.50000) > 1e-4 || math.Abs(decoded[3][0]-45.50500) > 1e-4 {
			t.Fatalf("unexpected start/end for joined segments: %v", decoded)
		}
	})
}

func TestPolylineEnds(t *testing.T) {
	if _, _, ok := PolylineEnds(""); ok {
		t.Fatal("expected ok == false for empty polyline")
	}

	encoded := string(polyline.EncodeCoords([][]float64{
		{45.51234, 25.61234},
		{45.59876, 25.69876},
	}))
	first, last, ok := PolylineEnds(encoded)
	if !ok {
		t.Fatal("expected ok == true for 2-pt polyline")
	}
	if math.Abs(first[0]-45.51234) > 1e-5 || math.Abs(first[1]-25.61234) > 1e-5 {
		t.Fatalf("first = %v, want ~[45.51234 25.61234]", first)
	}
	if math.Abs(last[0]-45.59876) > 1e-5 || math.Abs(last[1]-25.69876) > 1e-5 {
		t.Fatalf("last = %v, want ~[45.59876 25.69876]", last)
	}
}

func TestPolylineMainChainShareAndLoopDetection(t *testing.T) {
	app, trailsCol := newPolylineTestApp(t)

	t.Run("second segment ending at first segment start (am9qd3mslzxpuco shape) is not a loop", func(t *testing.T) {
		// Segment 1: starts at (45.59500, 24.63000), runs ~2.0 km east to (45.59500, 24.65570)
		// Segment 2: starts ~0.7 km west at (45.59500, 24.62100) (~2.7 km from Seg 1 end) and ends at Seg 1 start (45.59500, 24.63000)
		const gpxDominantFirst = `<?xml version="1.0" encoding="UTF-8"?><gpx version="1.1"><trk>
			<trkseg>
				<trkpt lat="45.59500" lon="24.63000"></trkpt>
				<trkpt lat="45.59500" lon="24.65570"></trkpt>
			</trkseg>
			<trkseg>
				<trkpt lat="45.59500" lon="24.62100"></trkpt>
				<trkpt lat="45.59500" lon="24.63000"></trkpt>
			</trkseg>
		</trk></gpx>`
		f1, err := filesystem.NewFileFromBytes([]byte(gpxDominantFirst), "am9qd3_dom.gpx")
		if err != nil {
			t.Fatalf("new file: %v", err)
		}
		rec1 := core.NewRecord(trailsCol)
		rec1.Set("gpx", f1)
		geom1, err := ComputeTrailGeometry(app, rec1)
		if err != nil {
			t.Fatalf("ComputeTrailGeometry: %v", err)
		}
		if geom1.IsLoop {
			t.Fatal("expected IsLoop == false when second segment ends at first segment start (dominant chain)")
		}

		// Balanced (~1.5 km + ~1.2 km, ~2.7 km apart the other way -> < 70% share, all encoded, still has >300m internal gap)
		const gpxBalanced = `<?xml version="1.0" encoding="UTF-8"?><gpx version="1.1"><trk>
			<trkseg>
				<trkpt lat="45.59500" lon="24.63000"></trkpt>
				<trkpt lat="45.59500" lon="24.64930"></trkpt>
			</trkseg>
			<trkseg>
				<trkpt lat="45.59500" lon="24.61460"></trkpt>
				<trkpt lat="45.59500" lon="24.63000"></trkpt>
			</trkseg>
		</trk></gpx>`
		f2, err := filesystem.NewFileFromBytes([]byte(gpxBalanced), "am9qd3_bal.gpx")
		if err != nil {
			t.Fatalf("new file: %v", err)
		}
		rec2 := core.NewRecord(trailsCol)
		rec2.Set("gpx", f2)
		geom2, err := ComputeTrailGeometry(app, rec2)
		if err != nil {
			t.Fatalf("ComputeTrailGeometry: %v", err)
		}
		if geom2.IsLoop {
			t.Fatal("expected IsLoop == false when out-of-order segments have >300 m internal gap")
		}
	})

	t.Run("three segments of 4, 5 and 4 km with two 400 m gaps keep all three", func(t *testing.T) {
		// 1 deg lat ~ 111.13 km -> 4 km ~ 0.03600 deg, 5 km ~ 0.04500 deg, 400 m ~ 0.00360 deg
		const gpxXML = `<?xml version="1.0" encoding="UTF-8"?><gpx version="1.1"><trk>
			<trkseg>
				<trkpt lat="45.50000" lon="25.50000"></trkpt>
				<trkpt lat="45.53600" lon="25.50000"></trkpt>
			</trkseg>
			<trkseg>
				<trkpt lat="45.53960" lon="25.50000"></trkpt>
				<trkpt lat="45.58460" lon="25.50000"></trkpt>
			</trkseg>
			<trkseg>
				<trkpt lat="45.58820" lon="25.50000"></trkpt>
				<trkpt lat="45.62420" lon="25.50000"></trkpt>
			</trkseg>
		</trk></gpx>`

		f, err := filesystem.NewFileFromBytes([]byte(gpxXML), "three_segs.gpx")
		if err != nil {
			t.Fatalf("new file: %v", err)
		}
		rec := core.NewRecord(trailsCol)
		rec.Set("gpx", f)

		geom, err := ComputeTrailGeometry(app, rec)
		if err != nil {
			t.Fatalf("ComputeTrailGeometry: %v", err)
		}
		decoded, _, err := polyline.DecodeCoords([]byte(geom.Polyline))
		if err != nil {
			t.Fatalf("DecodeCoords: %v", err)
		}
		if len(decoded) != 6 {
			t.Fatalf("expected all 6 endpoints from all 3 segments, got %d: %v", len(decoded), decoded)
		}
		if math.Abs(decoded[0][0]-45.50000) > 1e-4 || math.Abs(decoded[5][0]-45.62420) > 1e-4 {
			t.Fatalf("expected polyline to span 45.50000..45.62420, got %v..%v", decoded[0], decoded[5])
		}
		if geom.IsLoop {
			t.Fatal("expected IsLoop == false")
		}
	})

	t.Run("9 km segment plus 300 m fragment 2 km away keeps only 9 km segment", func(t *testing.T) {
		// 9 km ~ 0.08100 deg lat; 2 km gap ~ 0.01800 deg lat; 300 m ~ 0.00270 deg lat
		const gpxXML = `<?xml version="1.0" encoding="UTF-8"?><gpx version="1.1"><trk>
			<trkseg>
				<trkpt lat="45.50000" lon="25.50000"></trkpt>
				<trkpt lat="45.58100" lon="25.50000"></trkpt>
			</trkseg>
			<trkseg>
				<trkpt lat="45.59900" lon="25.50000"></trkpt>
				<trkpt lat="45.60170" lon="25.50000"></trkpt>
			</trkseg>
		</trk></gpx>`

		f, err := filesystem.NewFileFromBytes([]byte(gpxXML), "nine_km_plus_frag.gpx")
		if err != nil {
			t.Fatalf("new file: %v", err)
		}
		rec := core.NewRecord(trailsCol)
		rec.Set("gpx", f)

		geom, err := ComputeTrailGeometry(app, rec)
		if err != nil {
			t.Fatalf("ComputeTrailGeometry: %v", err)
		}
		decoded, _, err := polyline.DecodeCoords([]byte(geom.Polyline))
		if err != nil {
			t.Fatalf("DecodeCoords: %v", err)
		}
		if len(decoded) != 2 {
			t.Fatalf("expected 2 points from 9 km segment only, got %d: %v", len(decoded), decoded)
		}
		if math.Abs(decoded[0][0]-45.50000) > 1e-4 || math.Abs(decoded[1][0]-45.58100) > 1e-4 {
			t.Fatalf("expected 9 km segment endpoints, got %v", decoded)
		}
		if geom.IsLoop {
			t.Fatal("expected IsLoop == false")
		}
	})

	t.Run("real loop in one segment sets IsLoop == true", func(t *testing.T) {
		const gpxXML = `<?xml version="1.0" encoding="UTF-8"?><gpx version="1.1"><trk>
			<trkseg>
				<trkpt lat="45.50000" lon="25.50000"></trkpt>
				<trkpt lat="45.50500" lon="25.50000"></trkpt>
				<trkpt lat="45.50500" lon="25.50600"></trkpt>
				<trkpt lat="45.50000" lon="25.50600"></trkpt>
				<trkpt lat="45.50040" lon="25.50000"></trkpt>
			</trkseg>
		</trk></gpx>`

		f, err := filesystem.NewFileFromBytes([]byte(gpxXML), "real_loop.gpx")
		if err != nil {
			t.Fatalf("new file: %v", err)
		}
		rec := core.NewRecord(trailsCol)
		rec.Set("gpx", f)

		geom, err := ComputeTrailGeometry(app, rec)
		if err != nil {
			t.Fatalf("ComputeTrailGeometry: %v", err)
		}
		if !geom.IsLoop {
			t.Fatal("expected IsLoop == true for real loop in one segment")
		}
	})
}
