package routes

import (
	"bytes"
	"encoding/json"
	"image"
	"image/jpeg"
	"image/png"
	"io"
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/pocketbase/pocketbase/apis"
	"github.com/pocketbase/pocketbase/core"
	"github.com/pocketbase/pocketbase/tools/filesystem"

	"pocketbase/services/regions"
)

const expectedZeroCopyCSP = "default-src 'none'; media-src 'self'; style-src 'unsafe-inline'; sandbox"

func minimalPNGBytes(t *testing.T) []byte {
	t.Helper()
	var buf bytes.Buffer
	if err := png.Encode(&buf, image.NewRGBA(image.Rect(0, 0, 1, 1))); err != nil {
		t.Fatalf("png.Encode: %v", err)
	}
	return buf.Bytes()
}

func minimalJPEGBytes(t *testing.T) []byte {
	t.Helper()
	var buf bytes.Buffer
	if err := jpeg.Encode(&buf, image.NewRGBA(image.Rect(0, 0, 1, 1)), nil); err != nil {
		t.Fatalf("jpeg.Encode: %v", err)
	}
	return buf.Bytes()
}

func minimalWebPBytes() []byte {
	// Valid 1x1 lossy WebP (RIFF header + VP8 chunk).
	vp8Payload := []byte{
		0x57, 0x45, 0x42, 0x50, // WEBP
		0x56, 0x50, 0x38, 0x20, // VP8
		0x1e, 0x00, 0x00, 0x00, // chunk size = 30
		0x30, 0x01, 0x00, 0x9d, 0x01, 0x2a, 0x01, 0x00,
		0x01, 0x00, 0x02, 0x00, 0x34, 0x25, 0xa4, 0x00,
		0x03, 0x70, 0x00, 0xfe, 0xfb, 0xfd, 0x50, 0x00,
		0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
	}
	size := uint32(len(vp8Payload))
	out := make([]byte, 0, 8+len(vp8Payload))
	out = append(out, 'R', 'I', 'F', 'F', byte(size), byte(size>>8), byte(size>>16), byte(size>>24))
	out = append(out, vp8Payload...)
	return out
}

func addPbAuthCookie(req *http.Request, jwt string) {
	raw, _ := json.Marshal(map[string]any{"token": jwt})
	req.AddCookie(&http.Cookie{
		Name:  "pb_auth",
		Value: url.QueryEscape(string(raw)),
	})
}

func TestPublicFilesRouteServesZeroCopyRangeETagAndEnforcesPrivateInstanceGate(t *testing.T) {
	app := newRemoteRealSchemaApp(t)
	RegisterZeroCopyFileDownloadHook(app)

	user, _, jwt, _ := seedTestUserActorAndAPIToken(t, app)

	avatarBytes := minimalPNGBytes(t)
	f, err := filesystem.NewFileFromBytes(avatarBytes, "varf_omu.png")
	if err != nil {
		t.Fatalf("NewFileFromBytes: %v", err)
	}
	user.Set("avatar", f)
	if err := app.Save(user); err != nil {
		t.Fatalf("save user with avatar: %v", err)
	}
	storedFilename := user.GetString("avatar")

	pbRouter, err := apis.NewRouter(app)
	if err != nil {
		t.Fatalf("NewRouter: %v", err)
	}
	se := &core.ServeEvent{App: app, Router: pbRouter}
	RegisterPublicFilesAndRegionsRoutes(se)
	mux, err := pbRouter.BuildMux()
	if err != nil {
		t.Fatalf("BuildMux: %v", err)
	}

	targetURL := "/api/v1/files/users/" + user.Id + "/" + storedFilename

	// 1. Public instance (PUBLIC_PRIVATE_INSTANCE=false): anonymous 200 + immutable Cache-Control + ETag + 304 + 206 Range
	t.Setenv("PUBLIC_PRIVATE_INSTANCE", "false")
	req1 := httptest.NewRequest(http.MethodGet, targetURL, nil)
	rec1 := httptest.NewRecorder()
	mux.ServeHTTP(rec1, req1)
	if rec1.Code != http.StatusOK {
		t.Fatalf("public file GET expected 200, got %d: %s", rec1.Code, rec1.Body.String())
	}
	if cc := rec1.Header().Get("Cache-Control"); cc != "public, max-age=31536000, immutable" {
		t.Fatalf("expected immutable public Cache-Control, got %q", cc)
	}
	etag := rec1.Header().Get("ETag")
	if etag == "" {
		t.Fatalf("expected strong ETag header on served file")
	}

	// Conditional If-None-Match -> 304 Not Modified
	req304 := httptest.NewRequest(http.MethodGet, targetURL, nil)
	req304.Header.Set("If-None-Match", etag)
	rec304 := httptest.NewRecorder()
	mux.ServeHTTP(rec304, req304)
	if rec304.Code != http.StatusNotModified {
		t.Fatalf("expected 304 Not Modified on matching ETag, got %d", rec304.Code)
	}

	// HTTP Range -> 206 Partial Content
	reqRange := httptest.NewRequest(http.MethodGet, targetURL, nil)
	reqRange.Header.Set("Range", "bytes=0-3")
	reqRange.Header.Set("If-Range", etag)
	recRange := httptest.NewRecorder()
	mux.ServeHTTP(recRange, reqRange)
	if recRange.Code != http.StatusPartialContent || !bytes.Equal(recRange.Body.Bytes(), avatarBytes[:4]) {
		t.Fatalf("expected 206 %q, got %d %q", avatarBytes[:4], recRange.Code, recRange.Body.Bytes())
	}

	// 2. Private instance (PUBLIC_PRIVATE_INSTANCE=true): anonymous -> 401; pb_auth cookie -> 200 private Cache-Control
	t.Setenv("PUBLIC_PRIVATE_INSTANCE", "true")
	reqPrivAnon := httptest.NewRequest(http.MethodGet, targetURL, nil)
	recPrivAnon := httptest.NewRecorder()
	mux.ServeHTTP(recPrivAnon, reqPrivAnon)
	if recPrivAnon.Code != http.StatusUnauthorized {
		t.Fatalf("expected 401 on private instance without pb_auth, got %d", recPrivAnon.Code)
	}

	reqPrivAuth := httptest.NewRequest(http.MethodGet, targetURL, nil)
	addPbAuthCookie(reqPrivAuth, jwt)
	recPrivAuth := httptest.NewRecorder()
	mux.ServeHTTP(recPrivAuth, reqPrivAuth)
	if recPrivAuth.Code != http.StatusOK {
		t.Fatalf("expected 200 on private instance with valid pb_auth cookie, got %d", recPrivAuth.Code)
	}
	if cc := recPrivAuth.Header().Get("Cache-Control"); cc != "private, max-age=86400, immutable" {
		t.Fatalf("expected private Cache-Control on private instance, got %q", cc)
	}
}

func TestPublicRegionsDownloadSupportsPbAuthCookieHeadAndRange(t *testing.T) {
	app := newRemoteRealSchemaApp(t)
	_, _, jwt, _ := seedTestUserActorAndAPIToken(t, app)

	archivePath := regions.RegionArchivePath(app, "romania")
	if err := os.MkdirAll(filepath.Dir(archivePath), 0o755); err != nil {
		t.Fatal(err)
	}
	payload := []byte("PMTiles\x03-romania-vector-archive-bytes")
	if err := os.WriteFile(archivePath, payload, 0o644); err != nil {
		t.Fatal(err)
	}
	fixedMod := time.Date(2026, 11, 18, 3, 0, 0, 0, time.UTC)
	_ = os.Chtimes(archivePath, fixedMod, fixedMod)

	pbRouter, err := apis.NewRouter(app)
	if err != nil {
		t.Fatal(err)
	}
	se := &core.ServeEvent{App: app, Router: pbRouter}
	RegisterPublicFilesAndRegionsRoutes(se)
	mux, err := pbRouter.BuildMux()
	if err != nil {
		t.Fatal(err)
	}

	// Anonymous -> 401
	anonReq := httptest.NewRequest(http.MethodGet, "/api/v1/regions/romania/download", nil)
	anonRec := httptest.NewRecorder()
	mux.ServeHTTP(anonRec, anonReq)
	if anonRec.Code != http.StatusUnauthorized {
		t.Fatalf("expected 401 without auth on /api/v1/regions/romania/download, got %d", anonRec.Code)
	}

	// HEAD with pb_auth cookie -> 200 empty body, ETag, Content-Disposition
	headReq := httptest.NewRequest(http.MethodHead, "/api/v1/regions/romania/download", nil)
	addPbAuthCookie(headReq, jwt)
	headRec := httptest.NewRecorder()
	mux.ServeHTTP(headRec, headReq)
	if headRec.Code != http.StatusOK || headRec.Body.Len() != 0 {
		t.Fatalf("expected 200 empty body on HEAD, got code=%d len=%d", headRec.Code, headRec.Body.Len())
	}
	etag := headRec.Header().Get("ETag")
	if etag == "" {
		t.Fatalf("expected ETag on HEAD /api/v1/regions/romania/download")
	}
	if disp := headRec.Header().Get("Content-Disposition"); disp != `attachment; filename="romania-vector.pmtiles"` {
		t.Fatalf("unexpected Content-Disposition: %q", disp)
	}

	// GET Range with pb_auth cookie -> 206 Partial Content
	rangeReq := httptest.NewRequest(http.MethodGet, "/api/v1/regions/romania/download", nil)
	addPbAuthCookie(rangeReq, jwt)
	rangeReq.Header.Set("Range", "bytes=8-")
	rangeReq.Header.Set("If-Range", etag)
	rangeRec := httptest.NewRecorder()
	mux.ServeHTTP(rangeRec, rangeReq)
	if rangeRec.Code != http.StatusPartialContent || rangeRec.Body.String() != "-romania-vector-archive-bytes" {
		t.Fatalf("expected 206 resumed body, got code=%d body=%q", rangeRec.Code, rangeRec.Body.String())
	}
}

func TestZeroCopyFileServingSecurityHeaders(t *testing.T) {
	app := newRemoteRealSchemaApp(t)
	RegisterZeroCopyFileDownloadHook(app)
	t.Setenv("PUBLIC_PRIVATE_INSTANCE", "false")

	user, actorID, _, _ := seedTestUserActorAndAPIToken(t, app)

	// 1. Pre-existing legacy SVG stored on users.avatar (saved via SaveNoValidate so it works even after SVG upload disallow migration).
	svgBytes := []byte(`<svg xmlns="http://www.w3.org/2000/svg"><script>alert(1)</script></svg>`)
	svgFile, err := filesystem.NewFileFromBytes(svgBytes, "legacy_avatar.svg")
	if err != nil {
		t.Fatalf("NewFileFromBytes svg: %v", err)
	}
	user.Set("avatar", svgFile)
	if err := app.SaveNoValidate(user); err != nil {
		t.Fatalf("SaveNoValidate user svg: %v", err)
	}
	svgStored := user.GetString("avatar")

	// 2. Trail with .gpx + .jpg + .webp files.
	trailsCol, err := app.FindCollectionByNameOrId("trails")
	if err != nil {
		t.Fatalf("find trails: %v", err)
	}
	gpxBytes := []byte(`<?xml version="1.0" encoding="UTF-8"?><gpx version="1.1"><trk><trkseg><trkpt lat="45.5" lon="25.5"/></trkseg></trk></gpx>`)
	gpxFile, err := filesystem.NewFileFromBytes(gpxBytes, "route.gpx")
	if err != nil {
		t.Fatalf("NewFileFromBytes gpx: %v", err)
	}
	jpgFile, err := filesystem.NewFileFromBytes(minimalJPEGBytes(t), "summit.jpg")
	if err != nil {
		t.Fatalf("NewFileFromBytes jpg: %v", err)
	}
	webpFile, err := filesystem.NewFileFromBytes(minimalWebPBytes(), "ridge.webp")
	if err != nil {
		t.Fatalf("NewFileFromBytes webp: %v", err)
	}

	trail := core.NewRecord(trailsCol)
	trail.Set("name", "Bucegi Test Trail")
	trail.Set("author", actorID)
	trail.Set("public", true)
	trail.Set("gpx", gpxFile)
	trail.Set("photos", []any{jpgFile, webpFile})
	if err := app.Save(trail); err != nil {
		t.Fatalf("save trail: %v", err)
	}
	gpxStored := trail.GetString("gpx")
	photosStored := trail.GetStringSlice("photos")
	if len(photosStored) != 2 {
		t.Fatalf("expected 2 stored photos, got %v", photosStored)
	}
	var jpgStored, webpStored string
	for _, p := range photosStored {
		switch {
		case strings.HasSuffix(p, ".jpg"):
			jpgStored = p
		case strings.HasSuffix(p, ".webp"):
			webpStored = p
		}
	}
	if jpgStored == "" || webpStored == "" {
		t.Fatalf("expected .jpg and .webp in stored photos, got %v", photosStored)
	}

	pbRouter, err := apis.NewRouter(app)
	if err != nil {
		t.Fatalf("NewRouter: %v", err)
	}
	se := &core.ServeEvent{App: app, Router: pbRouter}
	RegisterPublicFilesAndRegionsRoutes(se)
	mux, err := pbRouter.BuildMux()
	if err != nil {
		t.Fatalf("BuildMux: %v", err)
	}

	cases := []struct {
		name           string
		collection     string
		recordID       string
		filename       string
		wantAttachment bool
		wantMimePrefix string
	}{
		{
			name:           "svg",
			collection:     "users",
			recordID:       user.Id,
			filename:       svgStored,
			wantAttachment: true,
			wantMimePrefix: "image/svg+xml",
		},
		{
			name:           "gpx",
			collection:     "trails",
			recordID:       trail.Id,
			filename:       gpxStored,
			wantAttachment: true,
			wantMimePrefix: "application/gpx+xml",
		},
		{
			name:           "jpg",
			collection:     "trails",
			recordID:       trail.Id,
			filename:       jpgStored,
			wantAttachment: false,
			wantMimePrefix: "image/jpeg",
		},
		{
			name:           "webp",
			collection:     "trails",
			recordID:       trail.Id,
			filename:       webpStored,
			wantAttachment: false,
			wantMimePrefix: "image/webp",
		},
	}

	endpoints := []struct {
		label  string
		prefix string
	}{
		{label: "pb_hook", prefix: "/api/files/"},
		{label: "v1_public", prefix: "/api/v1/files/"},
	}

	for _, ep := range endpoints {
		for _, tc := range cases {
			t.Run(ep.label+"_"+tc.name, func(t *testing.T) {
				target := ep.prefix + tc.collection + "/" + tc.recordID + "/" + tc.filename
				req := httptest.NewRequest(http.MethodGet, target, nil)
				rec := httptest.NewRecorder()
				mux.ServeHTTP(rec, req)

				if rec.Code != http.StatusOK {
					t.Fatalf("GET %s expected 200, got %d: %s", target, rec.Code, rec.Body.String())
				}
				if got := rec.Header().Get("X-Content-Type-Options"); got != "nosniff" {
					t.Errorf("X-Content-Type-Options = %q, want %q", got, "nosniff")
				}
				if got := rec.Header().Get("Content-Security-Policy"); got != expectedZeroCopyCSP {
					t.Errorf("Content-Security-Policy = %q, want %q", got, expectedZeroCopyCSP)
				}
				if ct := rec.Header().Get("Content-Type"); !strings.HasPrefix(strings.ToLower(ct), tc.wantMimePrefix) {
					t.Errorf("Content-Type = %q, want prefix %q", ct, tc.wantMimePrefix)
				}

				disp := rec.Header().Get("Content-Disposition")
				if tc.wantAttachment {
					wantDisp := `attachment; filename="` + tc.filename + `"`
					if disp != wantDisp {
						t.Errorf("Content-Disposition = %q, want %q", disp, wantDisp)
					}
				} else {
					if strings.Contains(strings.ToLower(disp), "attachment") {
						t.Errorf("expected inline raster image without attachment disposition, got Content-Disposition=%q", disp)
					}
				}
			})
		}
	}
}

func TestZeroCopyApplyFileHeadersSniffingAndSanitization(t *testing.T) {
	dir := t.TempDir()

	// 1. Unknown extension containing HTML/SVG payload -> sniffed, marked attachment, file offset rewound to 0.
	htmlPayload := []byte("<html><body><script>alert(1)</script></body></html>")
	unknownPath := filepath.Join(dir, "mystery_file")
	if err := os.WriteFile(unknownPath, htmlPayload, 0o644); err != nil {
		t.Fatal(err)
	}
	f1, err := os.Open(unknownPath)
	if err != nil {
		t.Fatal(err)
	}
	defer f1.Close()

	rec1 := httptest.NewRecorder()
	applyZeroCopyFileHeaders(rec1, `evil";\r\nname.unknownext`, f1)
	if got := rec1.Header().Get("Content-Security-Policy"); got != expectedZeroCopyCSP {
		t.Fatalf("CSP = %q, want %q", got, expectedZeroCopyCSP)
	}
	if got := rec1.Header().Get("X-Content-Type-Options"); got != "nosniff" {
		t.Fatalf("X-Content-Type-Options = %q, want nosniff", got)
	}
	if disp := rec1.Header().Get("Content-Disposition"); !strings.HasPrefix(disp, `attachment; filename="`) || strings.ContainsAny(disp, "\r\n") {
		t.Fatalf("unexpected sanitized Content-Disposition: %q", disp)
	}
	pos, err := f1.Seek(0, io.SeekCurrent)
	if err != nil || pos != 0 {
		t.Fatalf("expected file offset rewound to 0 after sniffing, got pos=%d err=%v", pos, err)
	}

	// 2. Unknown extension containing valid PNG bytes -> sniffed as image/png, stays inline, offset rewound to 0.
	pngPath := filepath.Join(dir, "raw_png_no_ext")
	if err := os.WriteFile(pngPath, minimalPNGBytes(t), 0o644); err != nil {
		t.Fatal(err)
	}
	f2, err := os.Open(pngPath)
	if err != nil {
		t.Fatal(err)
	}
	defer f2.Close()

	rec2 := httptest.NewRecorder()
	applyZeroCopyFileHeaders(rec2, "raw_png_no_ext", f2)
	if got := rec2.Header().Get("Content-Type"); got != "image/png" {
		t.Fatalf("Content-Type = %q, want image/png", got)
	}
	if disp := rec2.Header().Get("Content-Disposition"); strings.Contains(strings.ToLower(disp), "attachment") {
		t.Fatalf("expected sniffed PNG to stay inline, got Content-Disposition=%q", disp)
	}
	pos2, err := f2.Seek(0, io.SeekCurrent)
	if err != nil || pos2 != 0 {
		t.Fatalf("expected file offset rewound to 0 after PNG sniffing, got pos=%d err=%v", pos2, err)
	}

	// 3. .avif and .heic stay inline with explicit MIME resolution.
	for _, extCase := range []struct {
		fname string
		want  string
	}{
		{"photo.avif", "image/avif"},
		{"photo.heic", "image/heic"},
	} {
		rec := httptest.NewRecorder()
		applyZeroCopyFileHeaders(rec, extCase.fname, nil)
		if got := rec.Header().Get("Content-Type"); !strings.HasPrefix(strings.ToLower(got), extCase.want) {
			t.Errorf("%s Content-Type = %q, want %q", extCase.fname, got, extCase.want)
		}
		if disp := rec.Header().Get("Content-Disposition"); strings.Contains(strings.ToLower(disp), "attachment") {
			t.Errorf("%s expected inline, got Content-Disposition=%q", extCase.fname, disp)
		}
		if got := rec.Header().Get("Content-Security-Policy"); got != expectedZeroCopyCSP {
			t.Errorf("%s CSP = %q, want %q", extCase.fname, got, expectedZeroCopyCSP)
		}
	}
}
