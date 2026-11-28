package migrations

import (
	"bytes"
	"image"
	"image/color"
	"image/jpeg"
	"image/png"
	"slices"
	"strings"
	"testing"

	"pocketbase/internal/realschema"

	"github.com/pocketbase/pocketbase/core"
	"github.com/pocketbase/pocketbase/tools/filesystem"
)

func minimalTestJPEG(t *testing.T) []byte {
	t.Helper()
	img := image.NewRGBA(image.Rect(0, 0, 2, 2))
	img.Set(0, 0, color.RGBA{R: 20, G: 120, B: 60, A: 255})
	var buf bytes.Buffer
	if err := jpeg.Encode(&buf, img, &jpeg.Options{Quality: 80}); err != nil {
		t.Fatalf("jpeg.Encode: %v", err)
	}
	return buf.Bytes()
}

func minimalTestWebP() []byte {
	// Minimal RIFF/WEBP container with a VP8L 1x1 lossless payload.
	var body bytes.Buffer
	body.WriteString("WEBP")
	body.WriteString("VP8L")
	body.Write([]byte{0x08, 0x00, 0x00, 0x00}) // chunk size 8
	body.Write([]byte{0x2f, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00})

	var out bytes.Buffer
	out.WriteString("RIFF")
	sz := uint32(body.Len())
	out.Write([]byte{byte(sz), byte(sz >> 8), byte(sz >> 16), byte(sz >> 24)})
	out.Write(body.Bytes())
	return out.Bytes()
}

func TestTrailHighlightsAndTrailViewMigrationUpDownAndNoSvg(t *testing.T) {
	app := realschema.NewApp(t, core.AppMigrations.Items(), realschema.Options{
		Origin:     "https://trasee.skillfy.ro",
		StopBefore: "1793800000_trail_highlights_and_trailview.go",
	})

	collectionNames := []string{
		"trail_highlights",
		"trail_highlight_tips",
		"trail_highlight_votes",
		"trail_view_photos",
	}

	for _, name := range collectionNames {
		if _, err := app.FindCollectionByNameOrId(name); err == nil {
			t.Fatalf("collection %s must not exist before migration", name)
		}
	}

	var up, down func(core.App) error
	for _, mig := range core.AppMigrations.Items() {
		if mig.File == "1793800000_trail_highlights_and_trailview.go" {
			up, down = mig.Up, mig.Down
		}
	}
	if up == nil || down == nil {
		t.Fatal("migration 1793800000_trail_highlights_and_trailview.go not registered")
	}

	if err := app.RunInTransaction(up); err != nil {
		t.Fatalf("up failed: %v", err)
	}

	// Verify all 4 collections exist and have locked-down nil API rules.
	for _, name := range collectionNames {
		col, err := app.FindCollectionByNameOrId(name)
		if err != nil {
			t.Fatalf("find %s after up: %v", name, err)
		}
		if col.ListRule != nil || col.ViewRule != nil || col.CreateRule != nil || col.UpdateRule != nil || col.DeleteRule != nil {
			t.Fatalf("collection %s must have nil API rules", name)
		}
	}

	// Verify zero image/svg+xml allowed in trail_view_photos (and across all collections).
	allCols, err := app.FindAllCollections()
	if err != nil {
		t.Fatalf("FindAllCollections: %v", err)
	}
	for _, col := range allCols {
		for _, fld := range col.Fields {
			ff, ok := fld.(*core.FileField)
			if !ok {
				continue
			}
			for _, mt := range ff.MimeTypes {
				if strings.EqualFold(strings.TrimSpace(mt), "image/svg+xml") {
					t.Fatalf("collection %s field %s must not allow image/svg+xml", col.Name, ff.Name)
				}
			}
		}
	}

	photosCol, err := app.FindCollectionByNameOrId("trail_view_photos")
	if err != nil {
		t.Fatalf("find trail_view_photos: %v", err)
	}
	photoField, ok := photosCol.Fields.GetByName("photo").(*core.FileField)
	if !ok {
		t.Fatal("trail_view_photos.photo is not a FileField")
	}
	if photoField.MaxSize != 5242880 {
		t.Fatalf("trail_view_photos.photo MaxSize = %d, want 5242880", photoField.MaxSize)
	}
	expectedMimes := []string{"image/jpeg", "image/png", "image/webp"}
	if !slices.Equal(photoField.MimeTypes, expectedMimes) {
		t.Fatalf("trail_view_photos.photo MimeTypes = %v, want %v", photoField.MimeTypes, expectedMimes)
	}

	// SVG upload to trail_view_photos.photo MUST be rejected by field validation.
	svgBytes := []byte(`<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 10 10"><rect width="10" height="10"/></svg>`)
	svgFile, err := filesystem.NewFileFromBytes(svgBytes, "xss.svg")
	if err != nil {
		t.Fatalf("NewFileFromBytes svg: %v", err)
	}
	svgRec := core.NewRecord(photosCol)
	svgRec.Set("trail_id", "trail-test-1")
	svgRec.Set("captured_month", 7)
	svgRec.Set("photo", svgFile)
	if err := app.Save(svgRec); err == nil {
		t.Fatal("expected SVG upload to trail_view_photos.photo to be rejected, got nil")
	}

	// Captured month bounds (1..12).
	for _, badMonth := range []int{0, 13} {
		badRec := core.NewRecord(photosCol)
		badRec.Set("trail_id", "trail-test-1")
		badRec.Set("captured_month", badMonth)
		if err := app.Save(badRec); err == nil {
			t.Fatalf("expected captured_month=%d to fail validation", badMonth)
		}
	}

	// JPEG, PNG, WebP uploads succeed.
	pngBytes := func() []byte {
		var b bytes.Buffer
		if err := png.Encode(&b, image.NewRGBA(image.Rect(0, 0, 2, 2))); err != nil {
			t.Fatal(err)
		}
		return b.Bytes()
	}()
	for _, sample := range []struct {
		name  string
		data  []byte
		month int
	}{
		{"ok.jpg", minimalTestJPEG(t), 1},
		{"ok.png", pngBytes, 6},
		{"ok.webp", minimalTestWebP(), 12},
	} {
		f, fErr := filesystem.NewFileFromBytes(sample.data, sample.name)
		if fErr != nil {
			t.Fatalf("NewFileFromBytes(%s): %v", sample.name, fErr)
		}
		rec := core.NewRecord(photosCol)
		rec.Set("trail_id", "trail-test-1")
		rec.Set("captured_month", sample.month)
		rec.Set("photo", f)
		if err := app.Save(rec); err != nil {
			t.Fatalf("save %s: %v", sample.name, err)
		}
	}

	// Verify trail_highlight_votes unique index on (target_type, target_id, actor_key).
	votesCol, err := app.FindCollectionByNameOrId("trail_highlight_votes")
	if err != nil {
		t.Fatalf("find trail_highlight_votes: %v", err)
	}
	v1 := core.NewRecord(votesCol)
	v1.Set("target_type", "highlight")
	v1.Set("target_id", "hl-1")
	v1.Set("actor_key", "device:abc")
	v1.Set("vote", "up")
	if err := app.Save(v1); err != nil {
		t.Fatalf("save v1: %v", err)
	}
	v2 := core.NewRecord(votesCol)
	v2.Set("target_type", "highlight")
	v2.Set("target_id", "hl-1")
	v2.Set("actor_key", "device:abc")
	v2.Set("vote", "report")
	if err := app.Save(v2); err == nil {
		t.Fatal("expected duplicate (target_type, target_id, actor_key) vote to fail unique index")
	}

	// Idempotent up.
	if err := app.RunInTransaction(up); err != nil {
		t.Fatalf("idempotent up failed: %v", err)
	}

	// Full down drops collections in reverse order.
	if err := app.RunInTransaction(down); err != nil {
		t.Fatalf("down failed: %v", err)
	}
	for _, name := range collectionNames {
		if _, err := app.FindCollectionByNameOrId(name); err == nil {
			t.Fatalf("collection %s must be dropped after down", name)
		}
	}

	// Idempotent down.
	if err := app.RunInTransaction(down); err != nil {
		t.Fatalf("idempotent down failed: %v", err)
	}
}
