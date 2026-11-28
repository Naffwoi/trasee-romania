package routes

import (
	"encoding/json"
	"errors"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/pocketbase/pocketbase/core"
	pbtests "github.com/pocketbase/pocketbase/tests"
	"github.com/pocketbase/pocketbase/tools/router"
	"github.com/pocketbase/pocketbase/tools/security"
)

// The web hook turns a 401 from /auth/token into a 401 for the API client and
// anything else into a 500, so every rejected token must answer 401 here.

func setupAuthTokenTest(t *testing.T) *pbtests.TestApp {
	t.Helper()

	app, err := pbtests.NewTestApp(t.TempDir())
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(app.Cleanup)
	drainTestAppStartupLogs(t, app)

	users, err := app.FindCollectionByNameOrId("users")
	if err != nil {
		t.Fatal(err)
	}
	user := core.NewRecord(users)
	user.SetEmail("alice@example.com")
	user.SetPassword("password123")
	if err := app.Save(user); err != nil {
		t.Fatal(err)
	}

	tokens := core.NewBaseCollection("api_tokens")
	tokens.Fields.Add(
		&core.TextField{Name: "token"},
		&core.DateField{Name: "expiration"},
		&core.DateField{Name: "last_used"},
		&core.RelationField{Name: "user", CollectionId: users.Id, MaxSelect: 1},
	)
	if err := app.Save(tokens); err != nil {
		t.Fatal(err)
	}

	for _, token := range []struct {
		value      string
		expiration time.Time
	}{
		{"hiiko_key_valid", time.Time{}},
		{"hiiko_key_future", time.Now().Add(time.Hour)},
		{"hiiko_key_expired", time.Now().Add(-time.Hour)},
	} {
		record := core.NewRecord(tokens)
		record.Set("token", security.SHA256(token.value))
		record.Set("user", user.Id)
		if !token.expiration.IsZero() {
			record.Set("expiration", token.expiration)
		}
		if err := app.Save(record); err != nil {
			t.Fatal(err)
		}
	}

	return app
}

func postAuthTokenResponse(t *testing.T, app core.App, body string) (int, []byte) {
	t.Helper()

	e := &core.RequestEvent{App: app}
	e.Request = httptest.NewRequest(http.MethodPost, "/auth/token", strings.NewReader(body))
	e.Request.Header.Set("Content-Type", "application/json")
	response := httptest.NewRecorder()
	e.Response = response
	if err := AuthToken(e); err != nil {
		var apiErr *router.ApiError
		if !errors.As(err, &apiErr) {
			t.Fatal(err)
		}
		return apiErr.Status, response.Body.Bytes()
	}
	return response.Code, response.Body.Bytes()
}

func postAuthToken(t *testing.T, app core.App, body string) int {
	t.Helper()
	code, _ := postAuthTokenResponse(t, app, body)
	return code
}

func TestAuthTokenStatus(t *testing.T) {
	app := setupAuthTokenTest(t)

	for _, tt := range []struct {
		name, body string
		want       int
	}{
		{"valid token", `{"api_token":"hiiko_key_valid"}`, http.StatusOK},
		{"token expiring later", `{"api_token":"hiiko_key_future"}`, http.StatusOK},
		{"unknown or revoked token", `{"api_token":"hiiko_key_bogus"}`, http.StatusUnauthorized},
		{"expired token", `{"api_token":"hiiko_key_expired"}`, http.StatusUnauthorized},
		{"unreadable body", `{`, http.StatusBadRequest},
	} {
		t.Run(tt.name, func(t *testing.T) {
			if got := postAuthToken(t, app, tt.body); got != tt.want {
				t.Fatalf("status = %d, want %d", got, tt.want)
			}
		})
	}
}

func TestAuthTokenLookupFailureIsServerError(t *testing.T) {
	app := setupAuthTokenTest(t)
	if _, err := app.DB().NewQuery("DROP TABLE api_tokens").Execute(); err != nil {
		t.Fatal(err)
	}

	if got := postAuthToken(t, app, `{"api_token":"hiiko_key_valid"}`); got != http.StatusInternalServerError {
		t.Fatalf("status = %d, want 500", got)
	}
}

func TestAuthTokenReturnsStaticNonRefreshableToken(t *testing.T) {
	app := setupAuthTokenTest(t)

	before := time.Now().UTC()
	code, body := postAuthTokenResponse(t, app, `{"api_token":"hiiko_key_valid"}`)
	if code != http.StatusOK {
		t.Fatalf("status = %d, want 200 (body: %s)", code, string(body))
	}

	var resp struct {
		Token string `json:"token"`
	}
	if err := json.Unmarshal(body, &resp); err != nil {
		t.Fatalf("unmarshal response: %v", err)
	}
	if resp.Token == "" {
		t.Fatal("expected non-empty token")
	}

	claims, err := security.ParseUnverifiedJWT(resp.Token)
	if err != nil {
		t.Fatalf("ParseUnverifiedJWT: %v", err)
	}
	ref, ok := claims[core.TokenClaimRefreshable]
	if !ok {
		t.Fatalf("missing refreshable claim in token: %v", claims)
	}
	if refreshable, okBool := ref.(bool); !okBool || refreshable {
		t.Fatalf("expected refreshable=false static auth token, got %v (%T)", ref, ref)
	}

	expRaw, ok := claims["exp"].(float64)
	if !ok {
		t.Fatalf("missing numeric exp claim: %v", claims)
	}
	exp := time.Unix(int64(expRaw), 0).UTC()
	ttl := exp.Sub(before)
	if ttl < 55*time.Minute || ttl > 65*time.Minute {
		t.Fatalf("expected ~1h token TTL, got %v (exp=%v)", ttl, exp)
	}
}

func TestAuthTokenMissingUserReturns401(t *testing.T) {
	app := setupAuthTokenTest(t)

	// Insert an api_tokens row pointing at a non-existent user ID (bypassing FK check).
	if _, err := app.DB().NewQuery(
		"INSERT INTO api_tokens (id, token, user) VALUES ('orphan123456789', {:hash}, 'missing_user_id')",
	).Bind(map[string]any{"hash": security.SHA256("hiiko_key_orphan")}).Execute(); err != nil {
		t.Fatalf("insert orphan api_token: %v", err)
	}

	if got := postAuthToken(t, app, `{"api_token":"hiiko_key_orphan"}`); got != http.StatusUnauthorized {
		t.Fatalf("orphan user api_token status = %d, want 401", got)
	}
}

func TestAuthTokenThrottlesLastUsedWritesToOncePerHour(t *testing.T) {
	app := setupAuthTokenTest(t)

	now := time.Date(2026, 11, 19, 10, 0, 0, 0, time.UTC)
	prevNow := authTokenNow
	authTokenNow = func() time.Time { return now }
	t.Cleanup(func() { authTokenNow = prevNow })

	var saveCount int
	app.OnRecordUpdate("api_tokens").BindFunc(func(e *core.RecordEvent) error {
		saveCount++
		return e.Next()
	})

	// 1st exchange: last_used is zero -> writes last_used.
	if got := postAuthToken(t, app, `{"api_token":"hiiko_key_valid"}`); got != http.StatusOK {
		t.Fatalf("exchange #1 status = %d, want 200", got)
	}
	if saveCount != 1 {
		t.Fatalf("saveCount after #1 = %d, want 1", saveCount)
	}

	// 2nd exchange 30 minutes later -> throttled (no DB write).
	now = now.Add(30 * time.Minute)
	if got := postAuthToken(t, app, `{"api_token":"hiiko_key_valid"}`); got != http.StatusOK {
		t.Fatalf("exchange #2 status = %d, want 200", got)
	}
	if saveCount != 1 {
		t.Fatalf("saveCount after #2 (+30m) = %d, want 1 (throttled)", saveCount)
	}

	// 3rd exchange 61 minutes after #1 -> updates last_used again.
	now = now.Add(31 * time.Minute)
	if got := postAuthToken(t, app, `{"api_token":"hiiko_key_valid"}`); got != http.StatusOK {
		t.Fatalf("exchange #3 status = %d, want 200", got)
	}
	if saveCount != 2 {
		t.Fatalf("saveCount after #3 (+61m) = %d, want 2", saveCount)
	}
}
