package util

import (
	"fmt"
	"io"

	"github.com/pocketbase/pocketbase/core"
	"github.com/twpayne/go-polyline"
)

const PolylineMaxLength = 5 * 1024 * 1024
const PolylineToleranceMeters = 10.0
const PolylineMaxJoinGapMeters = 300.0
const PolylineMinMainChainShare = 0.7
const LoopThresholdMeters = 200.0

type TrailGeometry struct {
	Polyline            string
	MinLat              float64
	MaxLat              float64
	MinLon              float64
	MaxLon              float64
	BoundingBoxDiagonal float64
	IsLoop              bool
}

func segmentLengthMeters(seg [][2]float64) float64 {
	total := 0.0
	for i := 1; i < len(seg); i++ {
		total += HaversineDistanceMeters(seg[i-1][0], seg[i-1][1], seg[i][0], seg[i][1])
	}
	return total
}

func PolylineEnds(encoded string) (first [2]float64, last [2]float64, ok bool) {
	if len(encoded) == 0 {
		return [2]float64{}, [2]float64{}, false
	}
	coords, _, err := polyline.DecodeCoords([]byte(encoded))
	if err != nil || len(coords) < 2 {
		return [2]float64{}, [2]float64{}, false
	}
	first = [2]float64{coords[0][0], coords[0][1]}
	end := coords[len(coords)-1]
	last = [2]float64{end[0], end[1]}
	return first, last, true
}

func openRecordGPXReader(app core.App, r *core.Record) (io.ReadCloser, func(), error) {
	if uploads := r.GetUnsavedFiles("gpx"); len(uploads) > 0 {
		rc, err := uploads[len(uploads)-1].Reader.Open()
		if err != nil {
			return nil, nil, fmt.Errorf("open unsaved gpx: %w", err)
		}
		return rc, func() { _ = rc.Close() }, nil
	}

	gpxPath := r.GetString("gpx")
	if len(gpxPath) == 0 {
		return nil, nil, nil
	}
	fsys, err := app.NewFilesystem()
	if err != nil {
		return nil, nil, fmt.Errorf("open filesystem: %w", err)
	}
	gpxFilePath := r.BaseFilesPath() + "/" + gpxPath
	rc, err := fsys.GetReader(gpxFilePath)
	if err != nil {
		_ = fsys.Close()
		return nil, nil, fmt.Errorf("open gpx file %q: %w", gpxFilePath, err)
	}
	cleanup := func() {
		_ = rc.Close()
		_ = fsys.Close()
	}
	return rc, cleanup, nil
}

func ComputeTrailGeometry(app core.App, r *core.Record) (*TrailGeometry, error) {
	geometry := &TrailGeometry{
		MinLat: r.GetFloat("lat"),
		MaxLat: r.GetFloat("lat"),
		MinLon: r.GetFloat("lon"),
		MaxLon: r.GetFloat("lon"),
	}

	reader, cleanup, err := openRecordGPXReader(app, r)
	if err != nil {
		return nil, err
	}
	if reader == nil {
		return geometry, nil
	}
	defer cleanup()

	streamed, err := StreamGPXData(reader)
	if err != nil {
		return nil, fmt.Errorf("parse gpx stream: %w", err)
	}

	nonEmpty := make([][][2]float64, 0, len(streamed.TrackSegments))
	totalLen := 0.0
	for _, seg := range streamed.TrackSegments {
		if len(seg) == 0 {
			continue
		}
		nonEmpty = append(nonEmpty, seg)
		totalLen += segmentLengthMeters(seg)
	}

	var bestChain [][][2]float64
	bestLen := -1.0
	hasLargeGap := false
	if len(nonEmpty) > 0 {
		curChain := [][][2]float64{nonEmpty[0]}
		curLen := segmentLengthMeters(nonEmpty[0])
		for i := 1; i < len(nonEmpty); i++ {
			prev := curChain[len(curChain)-1]
			prevLast := prev[len(prev)-1]
			nextFirst := nonEmpty[i][0]
			gap := HaversineDistanceMeters(prevLast[0], prevLast[1], nextFirst[0], nextFirst[1])
			if gap > PolylineMaxJoinGapMeters {
				hasLargeGap = true
				if curLen > bestLen {
					bestLen = curLen
					bestChain = curChain
				}
				curChain = [][][2]float64{nonEmpty[i]}
				curLen = segmentLengthMeters(nonEmpty[i])
			} else {
				curChain = append(curChain, nonEmpty[i])
				curLen += segmentLengthMeters(nonEmpty[i])
			}
		}
		if curLen > bestLen {
			bestLen = curLen
			bestChain = curChain
		}
	}

	segmentsToEncode := nonEmpty
	singleConnectedChain := !hasLargeGap
	if totalLen > 0 && bestLen/totalLen >= PolylineMinMainChainShare {
		segmentsToEncode = bestChain
		singleConnectedChain = true
	}

	coordinates := make([][]float64, 0, 256)
	for _, seg := range segmentsToEncode {
		simplified := SimplifyLatLonMeters(seg, PolylineToleranceMeters)
		for _, pt := range simplified {
			coordinates = append(coordinates, []float64{pt[0], pt[1]})
		}
	}
	geometry.Polyline = string(polyline.EncodeCoords(coordinates))
	if singleConnectedChain && len(coordinates) >= 2 && len(segmentsToEncode) > 0 {
		firstSeg := segmentsToEncode[0]
		lastSeg := segmentsToEncode[len(segmentsToEncode)-1]
		firstPt := firstSeg[0]
		lastPt := lastSeg[len(lastSeg)-1]
		geometry.IsLoop = HaversineDistanceMeters(firstPt[0], firstPt[1], lastPt[0], lastPt[1]) <= LoopThresholdMeters
	}

	if streamed.HasPoints {
		geometry.MinLat = streamed.MinLat
		geometry.MaxLat = streamed.MaxLat
		geometry.MinLon = streamed.MinLon
		geometry.MaxLon = streamed.MaxLon
		geometry.BoundingBoxDiagonal = HaversineDistance(streamed.MinLat, streamed.MinLon, streamed.MaxLat, streamed.MaxLon)
	}

	return geometry, nil
}

// ApplyGeometryFields populates polyline and bounding box fields onto r in memory without issuing an extra SQL save.
func ApplyGeometryFields(app core.App, r *core.Record) error {
	geometry, err := ComputeTrailGeometry(app, r)
	if err != nil {
		return err
	}
	if len(geometry.Polyline) > PolylineMaxLength {
		return fmt.Errorf("polyline exceeds maximum length of %d characters", PolylineMaxLength)
	}
	r.Set("polyline", geometry.Polyline)
	r.Set("min_lat", geometry.MinLat)
	r.Set("max_lat", geometry.MaxLat)
	r.Set("min_lon", geometry.MinLon)
	r.Set("max_lon", geometry.MaxLon)
	r.Set("bounding_box_diagonal", geometry.BoundingBoxDiagonal)
	r.Set("is_loop", geometry.IsLoop)
	return nil
}

func SavePolyline(app core.App, r *core.Record) error {
	if err := ApplyGeometryFields(app, r); err != nil {
		return err
	}
	if err := app.UnsafeWithoutHooks().Save(r); err != nil {
		return fmt.Errorf("save trail geometry: %w", err)
	}
	return nil
}
