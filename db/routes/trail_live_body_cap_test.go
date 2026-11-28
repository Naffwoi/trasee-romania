package routes

import (
	"encoding/json"
	"io"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"pocketbase/services/live"
)

type unknownLenReader struct {
	r io.Reader
}

func (u unknownLenReader) Read(p []byte) (int, error) {
	return u.r.Read(p)
}

func assertPayloadTooLarge413(t *testing.T, rec *httptest.ResponseRecorder, label string) {
	t.Helper()
	if rec.Code != http.StatusRequestEntityTooLarge {
		t.Fatalf("%s: status = %d, want 413 (body: %s)", label, rec.Code, rec.Body.String())
	}
	var body map[string]any
	if err := json.Unmarshal(rec.Body.Bytes(), &body); err != nil {
		t.Fatalf("%s: invalid JSON error body %q: %v", label, rec.Body.String(), err)
	}
	if body["code"] != "payload_too_large" {
		t.Fatalf("%s: code = %v, want payload_too_large", label, body["code"])
	}
	if body["message"] != "request_body_too_large" {
		t.Fatalf("%s: message = %v, want request_body_too_large", label, body["message"])
	}
}

func TestPublicLiveBodyCapRejects1MiBJSONExplicitAndStreaming(t *testing.T) {
	mux, _ := buildPublicLiveTestMux(t, nil)
	deviceToken := strings.Repeat("a", 64)
	oneMiBJSON := `{"lat":45.408,"lon":25.542,"trailId":"` + strings.Repeat("x", 1<<20) + `"}`

	// 1. Explicit Content-Length (1 MiB+) -> 413 Request Entity Too Large
	explicitReq := httptest.NewRequest(http.MethodPost, "/api/v1/live/heartbeat", strings.NewReader(oneMiBJSON))
	if explicitReq.ContentLength <= 64<<10 {
		t.Fatalf("precondition failed: expected explicit ContentLength > 64 KiB, got %d", explicitReq.ContentLength)
	}
	explicitReq.Header.Set("Content-Type", "application/json")
	explicitReq.Header.Set("X-Device-Token", deviceToken)
	explicitRec := httptest.NewRecorder()
	mux.ServeHTTP(explicitRec, explicitReq)
	assertPayloadTooLarge413(t, explicitRec, "explicit Content-Length 1 MiB heartbeat")

	// 2. Streaming / unknown Content-Length (-1) -> 413 Request Entity Too Large (not 400 from BindBody)
	streamToken := strings.Repeat("b", 64)
	streamReq := httptest.NewRequest(
		http.MethodPost,
		"/api/v1/live/heartbeat",
		unknownLenReader{r: strings.NewReader(oneMiBJSON)},
	)
	streamReq.ContentLength = -1
	streamReq.Header.Set("Content-Type", "application/json")
	streamReq.Header.Set("X-Device-Token", streamToken)
	streamRec := httptest.NewRecorder()
	mux.ServeHTTP(streamRec, streamReq)
	assertPayloadTooLarge413(t, streamRec, "streaming Content-Length -1 1 MiB heartbeat")

	// 3. Streaming 1 MiB JSON on /api/v1/live/reports (non-multipart) -> 413
	reportToken := strings.Repeat("c", 64)
	oneMiBReport := `{"trailId":"bucegi-1","category":"spring","lat":45.408,"lon":25.542,"note":"` + strings.Repeat("n", 1<<20) + `"}`
	reportStreamReq := httptest.NewRequest(
		http.MethodPost,
		"/api/v1/live/reports",
		unknownLenReader{r: strings.NewReader(oneMiBReport)},
	)
	reportStreamReq.ContentLength = -1
	reportStreamReq.Header.Set("Content-Type", "application/json")
	reportStreamReq.Header.Set("X-Device-Token", reportToken)
	reportStreamRec := httptest.NewRecorder()
	mux.ServeHTTP(reportStreamRec, reportStreamReq)
	assertPayloadTooLarge413(t, reportStreamRec, "streaming Content-Length -1 1 MiB JSON report")
}

func TestPublicLiveBodyCapRejectsSpoofedMultipartOnJSONRoutes(t *testing.T) {
	mux, _ := buildPublicLiveTestMux(t, nil)
	spoofedMultipartBody := "--abc\r\n" +
		"Content-Disposition: form-data; name=\"lat\"\r\n\r\n45.408\r\n" +
		"--abc\r\n" +
		"Content-Disposition: form-data; name=\"lon\"\r\n\r\n25.542\r\n" +
		"--abc\r\n" +
		"Content-Disposition: form-data; name=\"padding\"\r\n\r\n" +
		strings.Repeat("m", 1<<20) + "\r\n" +
		"--abc--\r\n"

	// 1. POST /api/v1/live/heartbeat with spoofed multipart/form-data (explicit Content-Length) -> 413
	hbExplicitReq := httptest.NewRequest(http.MethodPost, "/api/v1/live/heartbeat", strings.NewReader(spoofedMultipartBody))
	hbExplicitReq.Header.Set("Content-Type", "multipart/form-data; boundary=abc")
	hbExplicitReq.Header.Set("X-Device-Token", strings.Repeat("7", 64))
	hbExplicitRec := httptest.NewRecorder()
	mux.ServeHTTP(hbExplicitRec, hbExplicitReq)
	assertPayloadTooLarge413(t, hbExplicitRec, "explicit 1 MiB spoofed multipart heartbeat")

	// 2. POST /api/v1/live/heartbeat with spoofed multipart/form-data (streaming Content-Length -1) -> 413
	hbStreamReq := httptest.NewRequest(
		http.MethodPost,
		"/api/v1/live/heartbeat",
		unknownLenReader{r: strings.NewReader(spoofedMultipartBody)},
	)
	hbStreamReq.ContentLength = -1
	hbStreamReq.Header.Set("Content-Type", "multipart/form-data; boundary=abc")
	hbStreamReq.Header.Set("X-Device-Token", strings.Repeat("8", 64))
	hbStreamRec := httptest.NewRecorder()
	mux.ServeHTTP(hbStreamRec, hbStreamReq)
	assertPayloadTooLarge413(t, hbStreamRec, "streaming 1 MiB spoofed multipart heartbeat")

	// 3. POST /api/v1/live/sos with spoofed multipart/form-data (explicit Content-Length) -> 413
	sosExplicitReq := httptest.NewRequest(http.MethodPost, "/api/v1/live/sos", strings.NewReader(spoofedMultipartBody))
	sosExplicitReq.Header.Set("Content-Type", "multipart/form-data; boundary=abc")
	sosExplicitReq.Header.Set("X-Device-Token", strings.Repeat("9", 64))
	sosExplicitRec := httptest.NewRecorder()
	mux.ServeHTTP(sosExplicitRec, sosExplicitReq)
	assertPayloadTooLarge413(t, sosExplicitRec, "explicit 1 MiB spoofed multipart SOS")

	// 4. POST /api/v1/live/sos with spoofed multipart/form-data (streaming Content-Length -1) -> 413
	sosStreamReq := httptest.NewRequest(
		http.MethodPost,
		"/api/v1/live/sos",
		unknownLenReader{r: strings.NewReader(spoofedMultipartBody)},
	)
	sosStreamReq.ContentLength = -1
	sosStreamReq.Header.Set("Content-Type", "multipart/form-data; boundary=abc")
	sosStreamReq.Header.Set("X-Device-Token", strings.Repeat("d", 64))
	sosStreamRec := httptest.NewRecorder()
	mux.ServeHTTP(sosStreamRec, sosStreamReq)
	assertPayloadTooLarge413(t, sosStreamRec, "streaming 1 MiB spoofed multipart SOS")

	// 5. POST /api/v1/live/reports with spoofed non-form-data multipart/mixed (explicit Content-Length) -> 413
	oneMiBReport := `{"trailId":"bucegi-1","category":"spring","lat":45.408,"lon":25.542,"note":"` + strings.Repeat("n", 1<<20) + `"}`
	repMixedReq := httptest.NewRequest(
		http.MethodPost,
		"/api/v1/live/reports",
		strings.NewReader(oneMiBReport),
	)
	repMixedReq.Header.Set("Content-Type", "multipart/mixed; boundary=abc")
	repMixedReq.Header.Set("X-Device-Token", strings.Repeat("e", 64))
	repMixedRec := httptest.NewRecorder()
	mux.ServeHTTP(repMixedRec, repMixedReq)
	assertPayloadTooLarge413(t, repMixedRec, "explicit 1 MiB spoofed multipart/mixed report")
}

func TestPublicLiveBodyCapAllowsNormalLivePayloadsAndMultipartPhotos(t *testing.T) {
	mux, _ := buildPublicLiveTestMux(t, nil)

	// 1. Normal heartbeat payload -> 200 OK
	hbToken := strings.Repeat("1", 64)
	hbReq := httptest.NewRequest(
		http.MethodPost,
		"/api/v1/live/heartbeat",
		strings.NewReader(`{"trailId":"bucegi-1","lat":45.4081,"lon":25.5421,"ele":2025,"inNavigation":true,"stationary":false}`),
	)
	hbReq.Header.Set("Content-Type", "application/json")
	hbReq.Header.Set("X-Device-Token", hbToken)
	hbRec := httptest.NewRecorder()
	mux.ServeHTTP(hbRec, hbReq)
	if hbRec.Code != http.StatusOK {
		t.Fatalf("normal heartbeat status = %d, want 200: %s", hbRec.Code, hbRec.Body.String())
	}

	// 2. Normal push subscribe payload -> 200 OK
	_, subPub, err := live.GenerateTestSubscriberKeys()
	if err != nil {
		t.Fatalf("GenerateTestSubscriberKeys: %v", err)
	}
	pushToken := strings.Repeat("2", 64)
	pushBody, _ := json.Marshal(map[string]any{
		"endpoint": "https://fcm.googleapis.com/fcm/send/test-body-cap-sub-1",
		"keys": map[string]string{
			"p256dh": subPub,
			"auth":   "dGVzdC1hdXRoLTE2Ynl0ZXM",
		},
		"lat":     45.4500,
		"lon":     25.5000,
		"trailId": "other-mountain",
	})
	pushReq := httptest.NewRequest(http.MethodPost, "/api/v1/live/push/subscribe", strings.NewReader(string(pushBody)))
	pushReq.Header.Set("Content-Type", "application/json")
	pushReq.Header.Set("X-Device-Token", pushToken)
	pushRec := httptest.NewRecorder()
	mux.ServeHTTP(pushRec, pushReq)
	if pushRec.Code != http.StatusOK {
		t.Fatalf("normal push subscribe status = %d, want 200: %s", pushRec.Code, pushRec.Body.String())
	}

	// 3. Normal SOS payload (far from push subscriber so no outbound push occurs) -> 200 OK
	sosToken := strings.Repeat("3", 64)
	sosReq := httptest.NewRequest(
		http.MethodPost,
		"/api/v1/live/sos",
		strings.NewReader(`{"clientSosId":"aabbccddeeff0011","sosClaimSecret":"00112233445566778899aabbccddeeff","trailId":"retazat-1","reason":"injury","message":"Entorsa la glezna","requesterName":"Elena","lat":45.3600,"lon":22.8900,"ele":2150}`),
	)
	sosReq.Header.Set("Content-Type", "application/json")
	sosReq.Header.Set("X-Device-Token", sosToken)
	sosRec := httptest.NewRecorder()
	mux.ServeHTTP(sosRec, sosReq)
	if sosRec.Code != http.StatusOK {
		t.Fatalf("normal SOS status = %d, want 200: %s", sosRec.Code, sosRec.Body.String())
	}

	// 4. Normal group creation + group ping payloads -> 200 OK
	groupToken := strings.Repeat("4", 64)
	createGroupReq := httptest.NewRequest(
		http.MethodPost,
		"/api/v1/live/groups",
		strings.NewReader(`{"trailId":"bucegi-1","displayName":"Andrei","lat":45.4081,"lon":25.5421,"ele":2025,"accuracy":8.5,"inNavigation":true}`),
	)
	createGroupReq.Header.Set("Content-Type", "application/json")
	createGroupReq.Header.Set("X-Device-Token", groupToken)
	createGroupRec := httptest.NewRecorder()
	mux.ServeHTTP(createGroupRec, createGroupReq)
	if createGroupRec.Code != http.StatusOK {
		t.Fatalf("normal create group status = %d, want 200: %s", createGroupRec.Code, createGroupRec.Body.String())
	}
	var grp GroupSessionDto
	if err := json.Unmarshal(createGroupRec.Body.Bytes(), &grp); err != nil {
		t.Fatalf("unmarshal group response: %v", err)
	}

	pingReq := httptest.NewRequest(
		http.MethodPost,
		"/api/v1/live/groups/"+grp.Code+"/ping",
		strings.NewReader(`{"displayName":"Andrei","lat":45.4085,"lon":25.5425,"ele":2032,"accuracy":6.0,"heading":180,"speed":1.2,"alongTrackM":420,"inNavigation":true,"offTrail":false,"stationary":false}`),
	)
	pingReq.Header.Set("Content-Type", "application/json")
	pingReq.Header.Set("X-Device-Token", groupToken)
	pingRec := httptest.NewRecorder()
	mux.ServeHTTP(pingRec, pingReq)
	if pingRec.Code != http.StatusOK {
		t.Fatalf("normal group ping status = %d, want 200: %s", pingRec.Code, pingRec.Body.String())
	}

	// 5. Normal JSON report + >64 KiB multipart photo report -> 200 OK (multipart bypasses 64 KiB JSON cap)
	repToken := strings.Repeat("5", 64)
	repReq := httptest.NewRequest(
		http.MethodPost,
		"/api/v1/live/reports",
		strings.NewReader(`{"trailId":"bucegi-1","category":"spring","note":"Izvor cu debit bun","lat":45.4090,"lon":25.5430,"ele":1980,"alongTrackM":510}`),
	)
	repReq.Header.Set("Content-Type", "application/json")
	repReq.Header.Set("X-Device-Token", repToken)
	repRec := httptest.NewRecorder()
	mux.ServeHTTP(repRec, repReq)
	if repRec.Code != http.StatusOK {
		t.Fatalf("normal JSON report status = %d, want 200: %s", repRec.Code, repRec.Body.String())
	}

	largeJpeg := makeSampleJpeg(t, 1200, 900)
	mpReq := buildMultipartReportRequest(t, "/api/v1/live/reports", map[string]string{
		"trailId":       "bucegi-1",
		"category":      "bear",
		"note":          "Urme pe poteca",
		"lat":           "45.4100",
		"lon":           "25.5440",
		"photoVerified": "true",
	}, "photo.jpg", "image/jpeg", largeJpeg)
	if mpReq.ContentLength <= 64<<10 {
		// Pad a field only if synthetic gradient JPEG compressed under 64 KiB so we prove >64 KiB multipart still works.
		mpReq = buildMultipartReportRequest(t, "/api/v1/live/reports", map[string]string{
			"trailId":       "bucegi-1",
			"category":      "bear",
			"note":          "Urme pe poteca",
			"lat":           "45.4100",
			"lon":           "25.5440",
			"photoVerified": "true",
			"extraPadding":  strings.Repeat("p", 70<<10),
		}, "photo.jpg", "image/jpeg", largeJpeg)
	}
	mpReq.Header.Set("X-Device-Token", strings.Repeat("6", 64))
	mpRec := httptest.NewRecorder()
	mux.ServeHTTP(mpRec, mpReq)
	if mpRec.Code != http.StatusOK {
		t.Fatalf(">64 KiB multipart report status = %d, want 200: %s", mpRec.Code, mpRec.Body.String())
	}
}
