package hooks

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"image"
	"image/color"
	"image/jpeg"
	"math"
	"mime/multipart"
	"net/http"
	"net/http/httptest"
	"net/textproto"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"pocketbase/federation"
	"pocketbase/util"

	"github.com/pocketbase/pocketbase/apis"
	"github.com/pocketbase/pocketbase/core"
	"github.com/pocketbase/pocketbase/tools/types"
	"github.com/twpayne/go-polyline"
)

func makeDirtyExifJPEG(t *testing.T, secretMarker string) []byte {
	t.Helper()
	img := image.NewRGBA(image.Rect(0, 0, 64, 48))
	for y := 0; y < 48; y++ {
		for x := 0; x < 64; x++ {
			img.Set(x, y, color.RGBA{R: uint8(x * 3), G: uint8(y * 4), B: 120, A: 255})
		}
	}
	var clean bytes.Buffer
	if err := jpeg.Encode(&clean, img, &jpeg.Options{Quality: 85}); err != nil {
		t.Fatalf("jpeg.Encode: %v", err)
	}
	raw := clean.Bytes()
	if len(raw) < 4 || raw[0] != 0xFF || raw[1] != 0xD8 {
		t.Fatal("invalid jpeg SOI")
	}

	app1 := []byte("Exif\x00\x00II*\x00" + secretMarker)
	com := []byte("Camera private comment " + secretMarker)

	var out bytes.Buffer
	out.Write(raw[:2])
	writeSeg := func(marker byte, payload []byte) {
		segLen := len(payload) + 2
		out.Write([]byte{0xFF, marker, byte(segLen >> 8), byte(segLen & 0xFF)})
		out.Write(payload)
	}
	writeSeg(0xE1, app1)
	writeSeg(0xFE, com)
	out.Write(raw[2:])
	return out.Bytes()
}

func newMultipartUploadRequest(
	t *testing.T,
	method string,
	path string,
	token string,
	fields map[string]string,
	fileField string,
	filename string,
	contentType string,
	payload []byte,
) *http.Request {
	t.Helper()
	var body bytes.Buffer
	w := multipart.NewWriter(&body)
	for k, v := range fields {
		if err := w.WriteField(k, v); err != nil {
			t.Fatalf("WriteField %s: %v", k, err)
		}
	}
	if fileField != "" {
		hdr := make(textproto.MIMEHeader)
		hdr.Set("Content-Disposition", fmt.Sprintf(`form-data; name="%s"; filename="%s"`, fileField, filename))
		if contentType != "" {
			hdr.Set("Content-Type", contentType)
		}
		part, err := w.CreatePart(hdr)
		if err != nil {
			t.Fatalf("CreatePart: %v", err)
		}
		if _, err := part.Write(payload); err != nil {
			t.Fatalf("write payload: %v", err)
		}
	}
	if err := w.Close(); err != nil {
		t.Fatalf("close multipart writer: %v", err)
	}
	req := httptest.NewRequest(method, path, &body)
	req.Header.Set("Content-Type", w.FormDataContentType())
	if token != "" {
		req.Header.Set("Authorization", "Bearer "+token)
	}
	return req
}

func TestStripUploadExifHookSummitLogsAndComments(t *testing.T) {
	app := core.NewBaseApp(core.BaseAppConfig{DataDir: t.TempDir()})
	app.Settings().Logs.MaxDays = 0
	if err := app.Bootstrap(); err != nil {
		t.Fatalf("bootstrap app: %v", err)
	}
	t.Cleanup(func() { _ = app.ResetBootstrapState() })

	usersCol, err := app.FindCollectionByNameOrId("users")
	if err != nil {
		t.Fatalf("find users: %v", err)
	}
	user := core.NewRecord(usersCol)
	user.SetEmail("exif-test@example.com")
	user.SetPassword("StrongPass123!")
	if err := app.Save(user); err != nil {
		t.Fatalf("save user: %v", err)
	}
	token, err := user.NewAuthToken()
	if err != nil {
		t.Fatalf("auth token: %v", err)
	}

	summitLogsCol := core.NewBaseCollection("summit_logs")
	summitLogsCol.CreateRule = types.Pointer(`@request.auth.id != ""`)
	summitLogsCol.UpdateRule = types.Pointer(`@request.auth.id != ""`)
	summitLogsCol.Fields.Add(
		&core.TextField{Name: "text"},
		&core.FileField{
			Name:      "photos",
			MaxSelect: 10,
			MaxSize:   20 * 1024 * 1024,
			MimeTypes: []string{"image/jpeg", "image/png", "image/webp"},
		},
	)
	if err := app.Save(summitLogsCol); err != nil {
		t.Fatalf("save summit_logs: %v", err)
	}

	commentsCol := core.NewBaseCollection("comments")
	commentsCol.CreateRule = types.Pointer(`@request.auth.id != ""`)
	commentsCol.UpdateRule = types.Pointer(`@request.auth.id != ""`)
	commentsCol.Fields.Add(
		&core.TextField{Name: "text"},
		&core.FileField{
			Name:      "photos",
			MaxSelect: 5,
			MaxSize:   20 * 1024 * 1024,
			MimeTypes: []string{"image/jpeg", "image/png", "image/webp"},
		},
		&core.FileField{
			Name:      "image",
			MaxSelect: 1,
			MaxSize:   20 * 1024 * 1024,
			MimeTypes: []string{"image/jpeg", "image/png", "image/webp"},
		},
	)
	if err := app.Save(commentsCol); err != nil {
		t.Fatalf("save comments: %v", err)
	}

	app.OnRecordCreateRequest("summit_logs", "comments").BindFunc(StripUploadExifHook())
	app.OnRecordUpdateRequest("summit_logs", "comments").BindFunc(StripUploadExifHook())

	pbRouter, err := apis.NewRouter(app)
	if err != nil {
		t.Fatalf("new router: %v", err)
	}
	mux, err := pbRouter.BuildMux()
	if err != nil {
		t.Fatalf("build mux: %v", err)
	}

	const gpsSecret = "EXIF_TEST_GPS_45.445833_25.456389"
	dirtyJPEG := makeDirtyExifJPEG(t, gpsSecret)
	if !bytes.Contains(dirtyJPEG, []byte(gpsSecret)) {
		t.Fatal("precondition failed: dirty JPEG missing GPS marker")
	}

	// 1. Create summit_logs with dirty JPEG -> disk file has ZERO EXIF/GPS and remains valid JPEG.
	reqLog := newMultipartUploadRequest(
		t,
		http.MethodPost,
		"/api/collections/summit_logs/records",
		token,
		map[string]string{"text": "Summit selfie"},
		"photos",
		"summit.jpg",
		"image/jpeg",
		dirtyJPEG,
	)
	recLog := httptest.NewRecorder()
	mux.ServeHTTP(recLog, reqLog)
	if recLog.Code != http.StatusOK {
		t.Fatalf("POST summit_logs = %d: %s", recLog.Code, recLog.Body.String())
	}
	var logResp struct {
		ID     string   `json:"id"`
		Photos []string `json:"photos"`
	}
	if err := json.Unmarshal(recLog.Body.Bytes(), &logResp); err != nil || len(logResp.Photos) != 1 {
		t.Fatalf("decode summit_logs response: %v (%s)", err, recLog.Body.String())
	}
	savedLogPath := filepath.Join(app.DataDir(), "storage", summitLogsCol.Id, logResp.ID, logResp.Photos[0])
	savedLogBytes, err := os.ReadFile(savedLogPath)
	if err != nil {
		t.Fatalf("read saved summit_logs photo: %v", err)
	}
	if bytes.Contains(savedLogBytes, []byte("Exif")) || bytes.Contains(savedLogBytes, []byte(gpsSecret)) {
		t.Fatal("saved summit_logs photo leaked EXIF/GPS metadata")
	}
	if _, err := jpeg.Decode(bytes.NewReader(savedLogBytes)); err != nil {
		t.Fatalf("saved summit_logs photo is not a valid JPEG: %v", err)
	}

	// 2. Update summit_logs appending a second dirty JPEG via photos+ -> both preserved, new one stripped.
	const gpsSecret2 = "EXIF_TEST_GPS_UPDATE_46.123456"
	dirtyJPEG2 := makeDirtyExifJPEG(t, gpsSecret2)
	reqUpd := newMultipartUploadRequest(
		t,
		http.MethodPatch,
		"/api/collections/summit_logs/records/"+logResp.ID,
		token,
		map[string]string{"text": "Updated summit selfie"},
		"photos+",
		"summit2.jpg",
		"image/jpeg",
		dirtyJPEG2,
	)
	recUpd := httptest.NewRecorder()
	mux.ServeHTTP(recUpd, reqUpd)
	if recUpd.Code != http.StatusOK {
		t.Fatalf("PATCH summit_logs = %d: %s", recUpd.Code, recUpd.Body.String())
	}
	var updResp struct {
		Photos []string `json:"photos"`
	}
	if err := json.Unmarshal(recUpd.Body.Bytes(), &updResp); err != nil || len(updResp.Photos) != 2 {
		t.Fatalf("expected 2 photos after photos+ update, got %+v (%s)", updResp, recUpd.Body.String())
	}
	savedLog2Bytes, err := os.ReadFile(filepath.Join(app.DataDir(), "storage", summitLogsCol.Id, logResp.ID, updResp.Photos[1]))
	if err != nil {
		t.Fatalf("read updated summit_logs photo: %v", err)
	}
	if bytes.Contains(savedLog2Bytes, []byte("Exif")) || bytes.Contains(savedLog2Bytes, []byte(gpsSecret2)) {
		t.Fatal("updated summit_logs photo leaked EXIF/GPS metadata")
	}

	// 3. Create comment with dirty JPEG on "image" field -> disk file has ZERO EXIF/GPS.
	reqCmt := newMultipartUploadRequest(
		t,
		http.MethodPost,
		"/api/collections/comments/records",
		token,
		map[string]string{"text": "Trail condition photo"},
		"image",
		"comment.jpg",
		"image/jpeg",
		dirtyJPEG,
	)
	recCmt := httptest.NewRecorder()
	mux.ServeHTTP(recCmt, reqCmt)
	if recCmt.Code != http.StatusOK {
		t.Fatalf("POST comments = %d: %s", recCmt.Code, recCmt.Body.String())
	}
	var cmtResp struct {
		ID    string `json:"id"`
		Image string `json:"image"`
	}
	if err := json.Unmarshal(recCmt.Body.Bytes(), &cmtResp); err != nil || cmtResp.Image == "" {
		t.Fatalf("decode comments response: %v (%s)", err, recCmt.Body.String())
	}
	savedCmtBytes, err := os.ReadFile(filepath.Join(app.DataDir(), "storage", commentsCol.Id, cmtResp.ID, cmtResp.Image))
	if err != nil {
		t.Fatalf("read saved comments photo: %v", err)
	}
	if bytes.Contains(savedCmtBytes, []byte("Exif")) || bytes.Contains(savedCmtBytes, []byte(gpsSecret)) {
		t.Fatal("saved comments photo leaked EXIF/GPS metadata")
	}

	// 4. Reject corrupt / non-image payloads cleanly with 400.
	reqBad := newMultipartUploadRequest(
		t,
		http.MethodPost,
		"/api/collections/summit_logs/records",
		token,
		map[string]string{"text": "Spoofed file"},
		"photos",
		"evil.jpg",
		"image/jpeg",
		[]byte("%PDF-1.7 not a real jpeg"),
	)
	recBad := httptest.NewRecorder()
	mux.ServeHTTP(recBad, reqBad)
	if recBad.Code != http.StatusBadRequest {
		t.Fatalf("spoofed non-image upload = %d, want 400 (%s)", recBad.Code, recBad.Body.String())
	}

	// Corrupt truncated JPEG rejected with 400.
	reqCorrupt := newMultipartUploadRequest(
		t,
		http.MethodPost,
		"/api/collections/comments/records",
		token,
		map[string]string{"text": "Corrupt jpeg"},
		"photos",
		"broken.jpg",
		"image/jpeg",
		[]byte{0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10, 0x4A, 0x46},
	)
	recCorrupt := httptest.NewRecorder()
	mux.ServeHTTP(recCorrupt, reqCorrupt)
	if recCorrupt.Code != http.StatusBadRequest {
		t.Fatalf("corrupt jpeg upload = %d, want 400 (%s)", recCorrupt.Code, recCorrupt.Body.String())
	}
}

func makeNorthLinearGPX(baseLat, baseLon, totalMeters float64, steps int) string {
	metersPerDegLat := (math.Pi / 180.0) * util.EarthRadiusMeters
	var sb strings.Builder
	sb.WriteString(`<?xml version="1.0" encoding="UTF-8"?><gpx version="1.1"><trk><trkseg>`)
	for i := 0; i <= steps; i++ {
		lat := baseLat + (totalMeters*float64(i)/float64(steps))/metersPerDegLat
		fmt.Fprintf(&sb, `<trkpt lat="%.7f" lon="%.7f"></trkpt>`, lat, baseLon)
	}
	sb.WriteString(`</trkseg></trk></gpx>`)
	return sb.String()
}

func TestCreateSummitLogHandlerDerivesPolylineHonoringShowStart(t *testing.T) {
	f := newSummitLogFeedFixture(t)

	// Extend summit_logs schema in fixture with RD6 polyline, show_start, and gpx fields.
	logsCol, err := f.app.FindCollectionByNameOrId("summit_logs")
	if err != nil {
		t.Fatalf("find summit_logs: %v", err)
	}
	logsCol.Fields.Add(
		&core.TextField{Name: "polyline", Max: 100000},
		&core.BoolField{Name: "show_start"},
		&core.FileField{Name: "gpx", MaxSelect: 1, MaxSize: 5 * 1024 * 1024},
	)
	if err := f.app.Save(logsCol); err != nil {
		t.Fatalf("update summit_logs schema: %v", err)
	}

	trail := f.createTrail(t, f.actorB, "Bucegi Privacy Trim Test", true, "")
	baseLat, baseLon := 45.4000, 25.5000
	gpxPayload := []byte(makeNorthLinearGPX(baseLat, baseLon, 1500.0, 30))
	endLat := baseLat + 1500.0/((math.Pi/180.0)*util.EarthRadiusMeters)

	postLogWithGPX := func(extraFields map[string]string) *core.Record {
		t.Helper()
		fields := map[string]string{
			"author": f.actorB.Id,
			"trail":  trail.Id,
			"text":   "GPX ascent",
			"date":   time.Now().UTC().Format(time.RFC3339),
		}
		for k, v := range extraFields {
			fields[k] = v
		}
		req := newMultipartUploadRequest(
			t,
			http.MethodPost,
			"/api/collections/summit_logs/records",
			f.tokenB,
			fields,
			"gpx",
			"ascent.gpx",
			"application/gpx+xml",
			gpxPayload,
		)
		rec := httptest.NewRecorder()
		f.mux.ServeHTTP(rec, req)
		if rec.Code != http.StatusOK {
			t.Fatalf("POST summit_logs = %d: %s", rec.Code, rec.Body.String())
		}
		var out struct {
			ID string `json:"id"`
		}
		if err := json.Unmarshal(rec.Body.Bytes(), &out); err != nil || out.ID == "" {
			t.Fatalf("decode response: %v (%s)", err, rec.Body.String())
		}
		ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
		defer cancel()
		_ = federation.WaitForDeliveries(ctx)
		saved, err := f.app.FindRecordById("summit_logs", out.ID)
		if err != nil {
			t.Fatalf("find saved log: %v", err)
		}
		return saved
	}

	// Case 1: explicit show_start = true -> endpoints preserved intact.
	logFull := postLogWithGPX(map[string]string{"show_start": "true"})
	if !logFull.GetBool("show_start") {
		t.Fatal("expected show_start=true persisted")
	}
	coordsFull, _, err := polyline.DecodeCoords([]byte(logFull.GetString("polyline")))
	if err != nil || len(coordsFull) < 2 {
		t.Fatalf("decode full polyline (%q): err=%v len=%d", logFull.GetString("polyline"), err, len(coordsFull))
	}
	if d := util.HaversineDistanceMeters(baseLat, baseLon, coordsFull[0][0], coordsFull[0][1]); d > 2.0 {
		t.Fatalf("show_start=true start moved %.2fm, want <= 2m", d)
	}
	if d := util.HaversineDistanceMeters(endLat, baseLon, coordsFull[len(coordsFull)-1][0], coordsFull[len(coordsFull)-1][1]); d > 2.0 {
		t.Fatalf("show_start=true end moved %.2fm, want <= 2m", d)
	}

	// Case 2: explicit show_start = false -> first & last 200m trimmed, raw GPX untouched!
	logTrimmed := postLogWithGPX(map[string]string{"show_start": "false"})
	if logTrimmed.GetBool("show_start") {
		t.Fatal("expected show_start=false persisted")
	}
	coordsTrimmed, _, err := polyline.DecodeCoords([]byte(logTrimmed.GetString("polyline")))
	if err != nil || len(coordsTrimmed) < 2 {
		t.Fatalf("decode trimmed polyline (%q): err=%v len=%d", logTrimmed.GetString("polyline"), err, len(coordsTrimmed))
	}
	startTrim := util.HaversineDistanceMeters(baseLat, baseLon, coordsTrimmed[0][0], coordsTrimmed[0][1])
	endTrim := util.HaversineDistanceMeters(endLat, baseLon, coordsTrimmed[len(coordsTrimmed)-1][0], coordsTrimmed[len(coordsTrimmed)-1][1])
	if math.Abs(startTrim-200.0) > 5.0 {
		t.Fatalf("show_start=false start trim = %.2fm, want ~200m", startTrim)
	}
	if math.Abs(endTrim-200.0) > 5.0 {
		t.Fatalf("show_start=false end trim = %.2fm, want ~200m", endTrim)
	}
	// Verify raw GPX file on disk was NOT modified.
	storedGPX, err := os.ReadFile(filepath.Join(f.app.DataDir(), "storage", logsCol.Id, logTrimmed.Id, logTrimmed.GetString("gpx")))
	if err != nil {
		t.Fatalf("read stored gpx: %v", err)
	}
	if !bytes.Equal(storedGPX, gpxPayload) {
		t.Fatal("raw GPX file was modified during privacy trim")
	}

	// Case 3: omitted show_start -> defaults ON (true), endpoints preserved.
	logDefault := postLogWithGPX(nil)
	if !logDefault.GetBool("show_start") {
		t.Fatal("omitted show_start must default to true (owner decision)")
	}
	coordsDefault, _, err := polyline.DecodeCoords([]byte(logDefault.GetString("polyline")))
	if err != nil || len(coordsDefault) < 2 {
		t.Fatalf("decode default polyline (%q): err=%v", logDefault.GetString("polyline"), err)
	}
	if d := util.HaversineDistanceMeters(baseLat, baseLon, coordsDefault[0][0], coordsDefault[0][1]); d > 2.0 {
		t.Fatalf("omitted show_start moved start endpoint by %.2fm, want <= 2m", d)
	}

	// Case 4: client-supplied polyline is preserved verbatim.
	const clientPoly = "_p~iF~ps|U_ulLnnqC"
	logClientPoly := postLogWithGPX(map[string]string{
		"show_start": "false",
		"polyline":   clientPoly,
	})
	if logClientPoly.GetString("polyline") != clientPoly {
		t.Fatalf("client polyline overwritten: got %q, want %q", logClientPoly.GetString("polyline"), clientPoly)
	}
}
