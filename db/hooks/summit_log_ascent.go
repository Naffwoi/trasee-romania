package hooks

import (
	"database/sql"
	"errors"
	"math"
	"strings"
	"time"

	"pocketbase/util"

	"github.com/pocketbase/dbx"
	"github.com/pocketbase/pocketbase/core"
	"github.com/tkrajina/gpxgo/gpx"
)

const (
	ascentTrailheadRadiusM = 150.0
	ascentSummitRadiusM    = 60.0
	ascentMinSeconds       = 300   // 5 min
	ascentMaxSeconds       = 86400 // 24 h
	ascentMaxVertSpeedMH   = 1500.0
	ascentMaxHorizSpeedKmH = 10.0

	// A genuine recording carries many fixes between trailhead and summit. The bar is
	// deliberately modest so short but real logs still verify; a bare 2-point GPX never does.
	ascentMinFixes = 4
	// Per-segment limits (looser than the whole-ascent averages to tolerate GPS jitter).
	ascentSegMinDtSeconds     = 30.0
	ascentSegMaxHorizSpeedKmH = 15.0
	ascentSegMaxVertSpeedMH   = 2500.0

	trailCoverageCorridorM = 35.0
	trailCoverageMinRatio  = 0.75
	trailCoverageMaxSegM   = 25.0
)

// ClampCoverageRatio clamps a coverage ratio strictly into [0, 1], treating NaN/Inf as 0.
func ClampCoverageRatio(v float64) float64 {
	if math.IsNaN(v) || math.IsInf(v, 0) || v <= 0 {
		return 0
	}
	if v >= 1 {
		return 1
	}
	return v
}

type coverageSegSample struct {
	midLat  float64
	midLon  float64
	lengthM float64
}

type gridCell struct {
	x int
	y int
}

// ComputeTrailCoverageRatio computes distinct covered official trail-segment
// meters divided by total trail meters within a 35m corridor (CI-10).
// Repeated laps over the same segment mark that segment covered at most once.
func ComputeTrailCoverageRatio(trailPts, logPts []Pt) float64 {
	validTrail := make([]Pt, 0, len(trailPts))
	for _, p := range trailPts {
		if !math.IsNaN(p.Lat) && !math.IsInf(p.Lat, 0) && math.Abs(p.Lat) <= 90 &&
			!math.IsNaN(p.Lon) && !math.IsInf(p.Lon, 0) && math.Abs(p.Lon) <= 180 {
			validTrail = append(validTrail, p)
		}
	}
	if len(validTrail) < 2 {
		return 0
	}

	validLog := make([]Pt, 0, len(logPts))
	for _, p := range logPts {
		if !math.IsNaN(p.Lat) && !math.IsInf(p.Lat, 0) && math.Abs(p.Lat) <= 90 &&
			!math.IsNaN(p.Lon) && !math.IsInf(p.Lon, 0) && math.Abs(p.Lon) <= 180 {
			validLog = append(validLog, p)
		}
	}
	if len(validLog) == 0 {
		return 0
	}

	samples := make([]coverageSegSample, 0, len(validTrail)*2)
	totalMeters := 0.0
	meanLatSum := 0.0
	for i := 1; i < len(validTrail); i++ {
		a, b := validTrail[i-1], validTrail[i]
		edgeLen := util.HaversineDistance(a.Lat, a.Lon, b.Lat, b.Lon)
		if math.IsNaN(edgeLen) || math.IsInf(edgeLen, 0) || edgeLen <= 0 {
			continue
		}
		totalMeters += edgeLen
		steps := int(math.Ceil(edgeLen / trailCoverageMaxSegM))
		if steps < 1 {
			steps = 1
		}
		segLen := edgeLen / float64(steps)
		for k := 0; k < steps; k++ {
			t := (float64(k) + 0.5) / float64(steps)
			midLat := a.Lat + t*(b.Lat-a.Lat)
			midLon := a.Lon + t*(b.Lon-a.Lon)
			samples = append(samples, coverageSegSample{
				midLat:  midLat,
				midLon:  midLon,
				lengthM: segLen,
			})
			meanLatSum += midLat
		}
	}
	if totalMeters <= 0 || len(samples) == 0 {
		return 0
	}

	const cellSizeM = 100.0
	const metersPerDegLat = 111320.0
	meanLat := meanLatSum / float64(len(samples))
	cosLat := math.Max(0.1, math.Cos(meanLat*math.Pi/180.0))
	cellLatDeg := cellSizeM / metersPerDegLat
	cellLonDeg := cellSizeM / (metersPerDegLat * cosLat)

	grid := make(map[gridCell][]Pt, len(validLog))
	for _, p := range validLog {
		c := gridCell{
			x: int(math.Floor(p.Lat / cellLatDeg)),
			y: int(math.Floor(p.Lon / cellLonDeg)),
		}
		grid[c] = append(grid[c], p)
	}

	coveredMeters := 0.0
	for _, seg := range samples {
		cx := int(math.Floor(seg.midLat / cellLatDeg))
		cy := int(math.Floor(seg.midLon / cellLonDeg))
		covered := false
		for dx := -1; dx <= 1 && !covered; dx++ {
			for dy := -1; dy <= 1 && !covered; dy++ {
				for _, pt := range grid[gridCell{x: cx + dx, y: cy + dy}] {
					if util.HaversineDistance(seg.midLat, seg.midLon, pt.Lat, pt.Lon) <= trailCoverageCorridorM {
						covered = true
						break
					}
				}
			}
		}
		if covered {
			coveredMeters += seg.lengthM
		}
	}

	return ClampCoverageRatio(coveredMeters / totalMeters)
}

// Pt is a lightweight geographic fix used for pure ascent verification.
type Pt struct {
	Lat    float64
	Lon    float64
	Ele    float64
	HasEle bool
	Time   time.Time
}

// FindTrailSummit returns the highest-elevation point on trailPts along with its index.
// Returns ok=false if trailPts has no valid elevation.
func FindTrailSummit(trailPts []Pt) (Pt, int, bool) {
	bestIdx := -1
	var bestPt Pt
	for i, p := range trailPts {
		if !p.HasEle || math.IsNaN(p.Ele) || math.IsInf(p.Ele, 0) {
			continue
		}
		if bestIdx == -1 || p.Ele > bestPt.Ele {
			bestIdx = i
			bestPt = p
		}
	}
	if bestIdx == -1 {
		return Pt{}, -1, false
	}
	return bestPt, bestIdx, true
}

// ComputeAscent computes the start-to-summit ascent duration in seconds and whether
// it passes anti-cheat verification. Breaks/pauses mid-ascent are NOT subtracted.
func ComputeAscent(trailPts, logPts []Pt) (seconds int, verified bool) {
	if len(trailPts) == 0 || len(logPts) == 0 {
		return 0, false
	}

	summitPt, summitIdx, hasSummit := FindTrailSummit(trailPts)
	if !hasSummit {
		return 0, false
	}

	withTimestamps := 0
	for _, p := range logPts {
		if !p.Time.IsZero() {
			withTimestamps++
		}
	}

	startPt := trailPts[0]
	lastStartIdx := -1
	summitLogIdx := -1
	for i, p := range logPts {
		if p.Time.IsZero() {
			continue
		}
		if lastStartIdx != -1 && util.HaversineDistance(p.Lat, p.Lon, summitPt.Lat, summitPt.Lon) <= ascentSummitRadiusM {
			summitLogIdx = i
			break
		}
		if util.HaversineDistance(p.Lat, p.Lon, startPt.Lat, startPt.Lon) <= ascentTrailheadRadiusM {
			lastStartIdx = i
		}
	}

	if lastStartIdx == -1 || summitLogIdx == -1 {
		return 0, false
	}

	dur := logPts[summitLogIdx].Time.Sub(logPts[lastStartIdx].Time)
	sec := int(math.Round(dur.Seconds()))
	if sec <= 0 {
		return 0, false
	}

	// >= 50% of logPts must carry timestamps.
	if withTimestamps*2 < len(logPts) {
		return sec, false
	}

	// 5 min <= ascent <= 24 h (300..86400 s).
	if sec < ascentMinSeconds || sec > ascentMaxSeconds {
		return sec, false
	}

	// Enough fixes between trailhead and summit.
	if summitLogIdx-lastStartIdx+1 < ascentMinFixes {
		return sec, false
	}

	// Per-segment plausibility so one teleport cannot hide behind a plausible average.
	for i := lastStartIdx + 1; i <= summitLogIdx; i++ {
		a, b := logPts[i-1], logPts[i]
		if a.Time.IsZero() || b.Time.IsZero() {
			continue
		}
		dt := b.Time.Sub(a.Time).Seconds()
		if dt < 0 {
			return sec, false
		}
		if dt < ascentSegMinDtSeconds {
			continue
		}
		segHours := dt / 3600.0
		if (util.HaversineDistance(a.Lat, a.Lon, b.Lat, b.Lon)/1000.0)/segHours > ascentSegMaxHorizSpeedKmH {
			return sec, false
		}
		if a.HasEle && b.HasEle && math.Abs(b.Ele-a.Ele)/segHours > ascentSegMaxVertSpeedMH {
			return sec, false
		}
	}

	hours := float64(sec) / 3600.0

	// Implied vertical speed <= 1500 m/h.
	startEle := summitPt.Ele
	for i := 0; i <= summitIdx; i++ {
		if trailPts[i].HasEle && !math.IsNaN(trailPts[i].Ele) && !math.IsInf(trailPts[i].Ele, 0) {
			startEle = trailPts[i].Ele
			break
		}
	}
	vertGainM := summitPt.Ele - startEle
	if vertGainM > 0 && (vertGainM/hours) > ascentMaxVertSpeedMH {
		return sec, false
	}

	// Implied horizontal speed <= 10 km/h.
	trailHorizM := 0.0
	for i := 1; i <= summitIdx; i++ {
		trailHorizM += util.HaversineDistance(trailPts[i-1].Lat, trailPts[i-1].Lon, trailPts[i].Lat, trailPts[i].Lon)
	}
	logHorizM := 0.0
	for i := lastStartIdx + 1; i <= summitLogIdx; i++ {
		logHorizM += util.HaversineDistance(logPts[i-1].Lat, logPts[i-1].Lon, logPts[i].Lat, logPts[i].Lon)
	}
	horizKm := math.Max(trailHorizM, logHorizM) / 1000.0
	if (horizKm / hours) > ascentMaxHorizSpeedKmH {
		return sec, false
	}

	return sec, true
}

// ReadRecordGPXPoints reads and parses the GPX file attached to r via app.NewFilesystem().
func ReadRecordGPXPoints(app core.App, r *core.Record) ([]Pt, error) {
	if app == nil || r == nil {
		return nil, nil
	}
	gpxName := strings.TrimSpace(r.GetString("gpx"))
	if gpxName == "" {
		return nil, nil
	}

	fsys, err := app.NewFilesystem()
	if err != nil {
		return nil, err
	}
	defer fsys.Close()

	rc, err := fsys.GetReader(r.BaseFilesPath() + "/" + gpxName)
	if err != nil {
		return nil, err
	}
	defer rc.Close()

	doc, err := gpx.Parse(rc)
	if err != nil {
		return nil, err
	}

	pts := make([]Pt, 0, 256)
	appendGPXPt := func(gp gpx.GPXPoint) {
		hasEle := gp.Elevation.NotNull() && !math.IsNaN(gp.Elevation.Value()) && !math.IsInf(gp.Elevation.Value(), 0)
		ele := 0.0
		if hasEle {
			ele = gp.Elevation.Value()
		}
		pts = append(pts, Pt{
			Lat:    gp.Latitude,
			Lon:    gp.Longitude,
			Ele:    ele,
			HasEle: hasEle,
			Time:   gp.Timestamp,
		})
	}

	for _, trk := range doc.Tracks {
		for _, seg := range trk.Segments {
			for _, gp := range seg.Points {
				appendGPXPt(gp)
			}
		}
	}
	if len(pts) == 0 {
		for _, rte := range doc.Routes {
			for _, gp := range rte.Points {
				appendGPXPt(gp)
			}
		}
	}
	return pts, nil
}

func refreshTrailAscentCount(app core.App, trailId string) error {
	trailId = strings.TrimSpace(trailId)
	if app == nil || trailId == "" {
		return nil
	}
	trail, err := app.FindRecordById("trails", trailId)
	if err != nil {
		if errors.Is(err, sql.ErrNoRows) {
			return nil
		}
		return err
	}
	cnt, err := app.CountRecords("summit_logs", dbx.HashExp{"trail": trailId})
	if err != nil {
		return err
	}
	trail.Set("ascent_count", int(cnt))
	return app.UnsafeWithoutHooks().Save(trail)
}

// GuardSummitLogAscentFields resets server-computed ascent and GPS verification
// fields on summit_logs create/update requests.
func GuardSummitLogAscentFields() func(*core.RecordRequestEvent) error {
	return func(e *core.RecordRequestEvent) error {
		if e.Record != nil {
			e.Record.Set("ascent_seconds", 0)
			e.Record.Set("ascent_verified", false)
			e.Record.Set("gps_verified", false)
			e.Record.Set("coverage_ratio", 0.0)
		}
		return e.Next()
	}
}

// UpdateSummitLogAscentHandler computes ascent_seconds, ascent_verified,
// coverage_ratio, and gps_verified from trail + log GPX and refreshes
// trail.ascent_count after summit_logs create or update commits.
func UpdateSummitLogAscentHandler() func(*core.RecordEvent) error {
	return func(e *core.RecordEvent) error {
		if e.Record == nil {
			return e.Next()
		}
		trailId := strings.TrimSpace(e.Record.GetString("trail"))
		sec := 0
		ascentVerified := false
		coverageRatio := 0.0

		if trailId != "" && strings.TrimSpace(e.Record.GetString("gpx")) != "" {
			if trail, err := e.App.FindRecordById("trails", trailId); err == nil && trail != nil {
				trailPts, errTrail := ReadRecordGPXPoints(e.App, trail)
				logPts, errLog := ReadRecordGPXPoints(e.App, e.Record)
				if errTrail == nil && errLog == nil && len(trailPts) > 0 && len(logPts) > 0 {
					sec, ascentVerified = ComputeAscent(trailPts, logPts)
					coverageRatio = ClampCoverageRatio(ComputeTrailCoverageRatio(trailPts, logPts))
				}
			}
		}

		gpsVerified := coverageRatio >= trailCoverageMinRatio || ascentVerified
		e.Record.Set("ascent_seconds", sec)
		e.Record.Set("ascent_verified", ascentVerified)
		e.Record.Set("coverage_ratio", coverageRatio)
		e.Record.Set("gps_verified", gpsVerified)
		if err := e.App.UnsafeWithoutHooks().Save(e.Record); err != nil {
			return err
		}

		if err := refreshTrailAscentCount(e.App, trailId); err != nil {
			return err
		}
		if orig := e.Record.Original(); orig != nil {
			origTrailId := strings.TrimSpace(orig.GetString("trail"))
			if origTrailId != "" && origTrailId != trailId {
				if err := refreshTrailAscentCount(e.App, origTrailId); err != nil {
					return err
				}
			}
		}

		return e.Next()
	}
}

// DeleteSummitLogAscentHandler updates trail.ascent_count after a summit_log is deleted.
func DeleteSummitLogAscentHandler() func(*core.RecordEvent) error {
	return func(e *core.RecordEvent) error {
		if e.Record != nil {
			trailId := strings.TrimSpace(e.Record.GetString("trail"))
			if err := refreshTrailAscentCount(e.App, trailId); err != nil {
				return err
			}
		}
		return e.Next()
	}
}
