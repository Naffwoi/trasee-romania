package routes

import (
	"encoding/json"
	"go/ast"
	"go/parser"
	"go/token"
	"os"
	"path/filepath"
	"strconv"
	"testing"

	"pocketbase/util"
)

type sharedThresholdsContract struct {
	EarthRadiusM               float64 `json:"earth_radius_m"`
	SosMaxFixAgeSeconds        int     `json:"sos_max_fix_age_seconds"`
	StartPhotoGateMeters       float64 `json:"start_photo_gate_meters"`
	StartPhotoMaxVisible       int     `json:"start_photo_max_visible"`
	StartPhotoAutoHideReports  int     `json:"start_photo_auto_hide_reports"`
	OffTrailPromptMinMeters    float64 `json:"off_trail_prompt_min_meters"`
	MapillaryStartMaxDistanceM float64 `json:"mapillary_start_max_distance_m"`
	MapillaryMinZoom           int     `json:"mapillary_min_zoom"`
}

func readUnexportedFloatConst(t *testing.T, relPath, constName string) float64 {
	t.Helper()
	fset := token.NewFileSet()
	file, err := parser.ParseFile(fset, relPath, nil, 0)
	if err != nil {
		t.Fatalf("parse %s: %v", relPath, err)
	}
	for _, decl := range file.Decls {
		gen, ok := decl.(*ast.GenDecl)
		if !ok || gen.Tok != token.CONST {
			continue
		}
		for _, spec := range gen.Specs {
			vs, ok := spec.(*ast.ValueSpec)
			if !ok {
				continue
			}
			for i, name := range vs.Names {
				if name.Name != constName || i >= len(vs.Values) {
					continue
				}
				lit, ok := vs.Values[i].(*ast.BasicLit)
				if !ok {
					t.Fatalf("%s: const %s is not a basic literal", relPath, constName)
				}
				v, err := strconv.ParseFloat(lit.Value, 64)
				if err != nil {
					t.Fatalf("%s: parse const %s (%q): %v", relPath, constName, lit.Value, err)
				}
				return v
			}
		}
	}
	t.Fatalf("%s: const %s not found", relPath, constName)
	return 0
}

func TestSharedThresholdsContractMatchesGoConstants(t *testing.T) {
	contractPath := filepath.Join("..", "..", "contracts", "thresholds.json")
	raw, err := os.ReadFile(contractPath)
	if err != nil {
		t.Fatalf("read shared thresholds contract %s: %v", contractPath, err)
	}

	var c sharedThresholdsContract
	if err := json.Unmarshal(raw, &c); err != nil {
		t.Fatalf("parse %s: %v", contractPath, err)
	}

	if c.EarthRadiusM <= 0 ||
		c.SosMaxFixAgeSeconds <= 0 ||
		c.StartPhotoGateMeters <= 0 ||
		c.StartPhotoMaxVisible <= 0 ||
		c.StartPhotoAutoHideReports <= 0 ||
		c.OffTrailPromptMinMeters <= 0 ||
		c.MapillaryStartMaxDistanceM <= 0 ||
		c.MapillaryMinZoom <= 0 {
		t.Fatalf("thresholds contract missing or non-positive values: %+v", c)
	}

	if util.EarthRadiusMeters != c.EarthRadiusM {
		t.Fatalf("util.EarthRadiusMeters = %v, want contracts/thresholds.json earth_radius_m = %v",
			util.EarthRadiusMeters, c.EarthRadiusM)
	}

	if maxVisibleStartPhotosPerTrail != c.StartPhotoMaxVisible {
		t.Fatalf("maxVisibleStartPhotosPerTrail = %d, want contracts/thresholds.json start_photo_max_visible = %d",
			maxVisibleStartPhotosPerTrail, c.StartPhotoMaxVisible)
	}

	if startPhotoAutoHideReports != c.StartPhotoAutoHideReports {
		t.Fatalf("startPhotoAutoHideReports = %d, want contracts/thresholds.json start_photo_auto_hide_reports = %d",
			startPhotoAutoHideReports, c.StartPhotoAutoHideReports)
	}

	envStreetPreviewPath := filepath.Join("..", "services", "env", "street_preview.go")
	gotMapillaryMaxDistM := readUnexportedFloatConst(t, envStreetPreviewPath, "mapillaryMaxDistM")
	if gotMapillaryMaxDistM != c.MapillaryStartMaxDistanceM {
		t.Fatalf("env.mapillaryMaxDistM = %v, want contracts/thresholds.json mapillary_start_max_distance_m = %v",
			gotMapillaryMaxDistM, c.MapillaryStartMaxDistanceM)
	}
}
