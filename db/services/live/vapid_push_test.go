package live

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"sync/atomic"
	"testing"

	"pocketbase/util"
)

func TestVapidDispatcherPersistsAndReloadsAtomicKeyPair(t *testing.T) {
	t.Setenv("VAPID_PUBLIC_KEY", "")
	t.Setenv("VAPID_PRIVATE_KEY", "")
	t.Setenv("VAPID_LEGACY_KEY_FILE", "")

	dir := t.TempDir()
	d1 := NewVapidDispatcher(dir, nil)
	pub1, err := d1.PublicKey()
	if err != nil || len(pub1) < 60 {
		t.Fatalf("expected valid generated VAPID public key, got %q (err=%v)", pub1, err)
	}

	keyPath := filepath.Join(dir, ".vapid_keys.json")
	info, statErr := os.Stat(keyPath)
	if statErr != nil {
		t.Fatalf("expected persisted .vapid_keys.json at %s: %v", keyPath, statErr)
	}
	if info.Mode().Perm() != 0o600 {
		t.Fatalf("expected 0600 permissions on .vapid_keys.json, got %o", info.Mode().Perm())
	}

	d2 := NewVapidDispatcher(dir, nil)
	pub2, err := d2.PublicKey()
	if err != nil || pub2 != pub1 {
		t.Fatalf("reloaded VAPID public key mismatch: got=%q want=%q err=%v", pub2, pub1, err)
	}
}

func TestBuildSosPushPayloadMatchesWebPwaServiceWorkerContract(t *testing.T) {
	payload := BuildSosPushPayload(SosPushAlertInfo{
		ID:            "sos123456789abc",
		TrailID:       "ayl2z0tf824rp3n",
		Reason:        "injury",
		Message:       "Gleznă luxată sub șa",
		RequesterName: "Andrei",
	}, 1420, true)

	if payload.Type != "sos_alert" {
		t.Fatalf("unexpected type: %q", payload.Type)
	}
	if payload.Title != "🆘 Ajutor solicitat în apropiere!" {
		t.Fatalf("unexpected title: %q", payload.Title)
	}
	wantBody := "Accidentare · (Andrei) · la 1.4 km — Gleznă luxată sub șa"
	if payload.Body != wantBody {
		t.Fatalf("body mismatch:\ngot:  %q\nwant: %q", payload.Body, wantBody)
	}
	wantURL := "/map/trail/@romania/ayl2z0tf824rp3n/navigate?sos=sos123456789abc"
	if payload.URL != wantURL {
		t.Fatalf("url mismatch: got=%q want=%q", payload.URL, wantURL)
	}
}

func TestDispatchSosPushSendsEncryptedRFC8291AndRemoves410Endpoints(t *testing.T) {
	var delivered atomic.Int32
	var goneHit atomic.Int32

	pushSrv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Header.Get("Content-Encoding") != "aes128gcm" {
			t.Errorf("expected RFC 8291 aes128gcm encoding, got %q", r.Header.Get("Content-Encoding"))
		}
		if r.Header.Get("Urgency") != "high" {
			t.Errorf("expected Urgency=high header, got %q", r.Header.Get("Urgency"))
		}
		if strings.HasSuffix(r.URL.Path, "/gone") {
			goneHit.Add(1)
			w.WriteHeader(http.StatusGone)
			return
		}
		delivered.Add(1)
		w.WriteHeader(http.StatusCreated)
	}))
	defer pushSrv.Close()

	subPriv, subPub, err := GenerateTestSubscriberKeys()
	if err != nil {
		t.Fatalf("generate subscriber keys: %v", err)
	}
	_ = subPriv

	dir := t.TempDir()
	// Endpoints must be allowlisted push services; route them to the local server.
	dispatcher := NewVapidDispatcher(dir, livePushClientRoutedTo(pushSrv))

	var mu sync.Mutex
	var staleRemoved []string

	const okEndpoint = "https://fcm.googleapis.com/fcm/send/ok"
	const goneEndpoint = "https://updates.push.services.mozilla.com/wpush/v2/gone"
	targets := []SosPushTarget{
		{
			Endpoint:  okEndpoint,
			P256dh:    subPub,
			Auth:      "dGVzdC1hdXRoLTE2Ynl0ZXM",
			DistanceM: 350,
		},
		{
			Endpoint:  goneEndpoint,
			P256dh:    subPub,
			Auth:      "dGVzdC1hdXRoLTE2Ynl0ZXM",
			DistanceM: 800,
		},
	}

	summary := dispatcher.DispatchSosPush(
		context.Background(),
		SosPushAlertInfo{
			ID:      "sos999",
			TrailID: "trail1",
			Reason:  "lost",
		},
		targets,
		func(staleEndpoint string) {
			mu.Lock()
			staleRemoved = append(staleRemoved, staleEndpoint)
			mu.Unlock()
		},
	)

	if summary.Sent != 1 || summary.StaleRemoved != 1 || summary.Failed != 0 {
		raw, _ := json.Marshal(summary)
		t.Fatalf("unexpected dispatch summary: %s (delivered=%d gone=%d)", raw, delivered.Load(), goneHit.Load())
	}
	if len(staleRemoved) != 1 || staleRemoved[0] != goneEndpoint {
		t.Fatalf("expected gone endpoint to be reported stale, got %v", staleRemoved)
	}
}

// livePushClientRoutedTo sends every request, whatever its push-service URL,
// to the local test server srv.
func livePushClientRoutedTo(srv *httptest.Server) *http.Client {
	target, _ := url.Parse(srv.URL)
	base := srv.Client().Transport
	return &http.Client{
		Transport: liveRoundTripperFunc(func(r *http.Request) (*http.Response, error) {
			r = r.Clone(r.Context())
			r.URL.Scheme = target.Scheme
			r.URL.Host = target.Host
			r.Host = target.Host
			return base.RoundTrip(r)
		}),
		CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse },
	}
}

type liveRoundTripperFunc func(*http.Request) (*http.Response, error)

func (f liveRoundTripperFunc) RoundTrip(r *http.Request) (*http.Response, error) { return f(r) }

// TestDispatchSosPushNeverSendsToNonAllowlistedEndpoints: a stored target whose
// endpoint is not an allowlisted push service is counted Failed and never
// dialled (defence in depth for rows saved before the allowlist existed).
func TestDispatchSosPushNeverSendsToNonAllowlistedEndpoints(t *testing.T) {
	var hits atomic.Int32
	pushSrv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		hits.Add(1)
		w.WriteHeader(http.StatusCreated)
	}))
	defer pushSrv.Close()

	_, subPub, err := GenerateTestSubscriberKeys()
	if err != nil {
		t.Fatalf("generate subscriber keys: %v", err)
	}
	dispatcher := NewVapidDispatcher(t.TempDir(), livePushClientRoutedTo(pushSrv))

	var stale atomic.Int32
	targets := []SosPushTarget{
		{Endpoint: "https://push.example/legacy", P256dh: subPub, Auth: "dGVzdC1hdXRoLTE2Ynl0ZXM"},
		{Endpoint: "https://evil.com/collect", P256dh: subPub, Auth: "dGVzdC1hdXRoLTE2Ynl0ZXM"},
		{Endpoint: "https://fcm.googleapis.com.evil.com/x", P256dh: subPub, Auth: "dGVzdC1hdXRoLTE2Ynl0ZXM"},
		{Endpoint: "https://fcm.googleapis.com/fcm/send/ok", P256dh: subPub, Auth: "dGVzdC1hdXRoLTE2Ynl0ZXM"},
	}
	summary := dispatcher.DispatchSosPush(context.Background(), SosPushAlertInfo{ID: "sos1", TrailID: "t1", Reason: "lost"}, targets,
		func(string) { stale.Add(1) })
	if summary.Sent != 1 || summary.Failed != 3 || summary.StaleRemoved != 0 {
		raw, _ := json.Marshal(summary)
		t.Fatalf("summary = %s, want Sent=1 Failed=3 StaleRemoved=0", raw)
	}
	if hits.Load() != 1 {
		t.Fatalf("push server hit %d times, want 1 (only the allowlisted endpoint)", hits.Load())
	}
	if stale.Load() != 0 {
		t.Fatalf("disallowed endpoints must not be reported stale, got %d", stale.Load())
	}
}

func TestIsAllowedWebPushEndpoint(t *testing.T) {
	for _, tc := range []struct {
		raw  string
		want bool
	}{
		// Allowlisted push services.
		{"https://fcm.googleapis.com/fcm/send/abc", true},
		{"https://FCM.googleapis.com/fcm/send/abc", true},
		{"https://fcm.googleapis.com:443/fcm/send/abc", true},
		{"https://fcm.googleapis.com./fcm/send/abc", true},
		{"https://updates.push.services.mozilla.com/wpush/v2/gAAAA", true},
		{"https://wns2-par02p.notify.windows.com/w/?token=abc", true},
		{"https://web.push.apple.com/QK1x", true},
		{"https://api.push.apple.com/3/device/abc", true},
		// Not allowlisted / lookalikes.
		{"https://push.example/browser-1", false},
		{"https://evil.com/fcm/send/abc", false},
		{"https://fcm.googleapis.com.evil.com/fcm/send/abc", false},
		{"https://attacker.fcm.googleapis.com/fcm/send/abc", false},
		{"https://googleapis.com/fcm/send/abc", false},
		{"https://push.services.mozilla.com/wpush/v2/x", false},
		{"https://evilpush.services.mozilla.com/wpush/v2/x", false},
		{"https://.push.services.mozilla.com/wpush/v2/x", false},
		{"https://notify.windows.com/w/?token=abc", false},
		{"https://push.apple.com/QK1x", false},
		{"https://evilpush.apple.com/QK1x", false},
		{"https://web.push.apple.com.evil.com/QK1x", false},
		// Port, scheme, credentials, IP literals.
		{"https://fcm.googleapis.com:8443/fcm/send/abc", false},
		{"https://fcm.googleapis.com:80/fcm/send/abc", false},
		{"http://fcm.googleapis.com/fcm/send/abc", false},
		{"https://user:pw@fcm.googleapis.com/fcm/send/abc", false},
		{"https://user@fcm.googleapis.com/fcm/send/abc", false},
		{"https://1.1.1.1/push", false},
		{"https://127.0.0.1/push", false},
		{"https://10.0.0.5/push", false},
		{"https://192.168.1.10/push", false},
		{"https://169.254.169.254/latest/meta-data", false},
		{"https://[::1]/push", false},
		{"https://localhost/push", false},
		{"fcm.googleapis.com/fcm/send/abc", false},
		{"", false},
		{"://bad", false},
	} {
		if got := util.IsAllowedWebPushEndpoint(tc.raw); got != tc.want {
			t.Errorf("IsAllowedWebPushEndpoint(%q) = %v, want %v", tc.raw, got, tc.want)
		}
	}
}

func TestVapidEndpointPolicyRequiresPublicHTTPS(t *testing.T) {
	for _, tc := range []struct {
		raw  string
		want bool
	}{
		{"https://fcm.googleapis.com/fcm/send/abc", true},
		{"https://updates.push.services.mozilla.com/wpush/v2/gAAAA", true},
		{"https://web.push.apple.com/QK1x", true},
		{"https://push.example/browser-1", true},
		{"http://fcm.googleapis.com/fcm/send/abc", false},
		{"https://127.0.0.1/push", false},
		{"https://10.0.0.5/push", false},
		{"https://192.168.1.10/push", false},
		{"https://169.254.169.254/latest/meta-data", false},
		{"https://[::1]/push", false},
		{"https://[::ffff:127.0.0.1]/push", false},
		{"https://[fe80::1]/push", false},
		{"https://localhost/push", false},
		{"https://localhost./push", false},
		{"https://search:7700/indexes", false},
		{"https://search./indexes", false},
		{"https://user:pw@fcm.googleapis.com/fcm/send/abc", false},
		{"https:///no-host", false},
		{"fcm.googleapis.com/fcm/send/abc", false},
		{"", false},
		{"://bad", false},
	} {
		if got := util.IsPublicHTTPSURL(tc.raw); got != tc.want {
			t.Errorf("IsPublicHTTPSURL(%q) = %v, want %v", tc.raw, got, tc.want)
		}
	}
}

func TestVapidDefaultClientRefusesRedirectsAndPrivateDials(t *testing.T) {
	var finalHits atomic.Int32
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path == "/redirect" {
			http.Redirect(w, r, "/final", http.StatusFound)
			return
		}
		finalHits.Add(1)
		w.WriteHeader(http.StatusCreated)
	}))
	defer srv.Close()

	d := NewVapidDispatcher(t.TempDir(), nil)
	client := d.httpClient
	if client == nil || client.CheckRedirect == nil {
		t.Fatal("default VAPID client must install a redirect policy")
	}
	if client.Timeout != defaultPushTimeout {
		t.Fatalf("default VAPID client timeout = %v, want %v", client.Timeout, defaultPushTimeout)
	}

	// The default client dials only public addresses: the loopback test server is refused.
	if resp, err := client.Get(srv.URL + "/final"); err == nil {
		_ = resp.Body.Close()
		t.Fatal("default VAPID client dialled a loopback push endpoint")
	}
	if finalHits.Load() != 0 {
		t.Fatalf("loopback push endpoint was reached %d times", finalHits.Load())
	}

	// With the dial policy aside, the same redirect policy returns the 302 as-is.
	probe := &http.Client{CheckRedirect: client.CheckRedirect}
	resp, err := probe.Get(srv.URL + "/redirect")
	if err != nil {
		t.Fatalf("probe redirect request: %v", err)
	}
	_ = resp.Body.Close()
	if resp.StatusCode != http.StatusFound {
		t.Fatalf("redirect status = %d, want 302 (redirect must not be followed)", resp.StatusCode)
	}
	if finalHits.Load() != 0 {
		t.Fatalf("redirect target was followed %d times", finalHits.Load())
	}
}
