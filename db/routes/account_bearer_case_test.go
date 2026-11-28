package routes

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/pocketbase/dbx"
	"github.com/pocketbase/pocketbase/core"
	"github.com/pocketbase/pocketbase/tools/security"
)

func TestExtractPocketBaseTokenFromRequestBearerCaseInsensitive(t *testing.T) {
	for _, prefix := range []string{"Bearer ", "bearer ", "BEARER ", "bEaReR ", ""} {
		req := httptest.NewRequest(http.MethodGet, "/", nil)
		req.Header.Set("Authorization", prefix+"abc.def.ghi")
		if got := ExtractPocketBaseTokenFromRequest(req); got != "abc.def.ghi" {
			t.Errorf("prefix %q: got %q, want abc.def.ghi", prefix, got)
		}
	}
}

func doRawAuthReq(mux http.Handler, method, path, authHeader string, body any) *httptest.ResponseRecorder {
	var r *strings.Reader
	if body != nil {
		b, _ := json.Marshal(body)
		r = strings.NewReader(string(b))
	} else {
		r = strings.NewReader("")
	}
	req := httptest.NewRequest(method, path, r)
	if body != nil {
		req.Header.Set("Content-Type", "application/json")
	}
	req.Header.Set("Authorization", authHeader)
	rec := httptest.NewRecorder()
	mux.ServeHTTP(rec, req)
	return rec
}

func TestAccountRejectsStaticTokenWithAnyBearerCasing(t *testing.T) {
	app, mux, _ := setupAccountTestMux(t)

	oidcSrv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "application/json")
		switch r.URL.Path {
		case "/token":
			_ = json.NewEncoder(w).Encode(map[string]any{"access_token": "x", "token_type": "Bearer", "expires_in": 3600})
		case "/userinfo":
			_ = json.NewEncoder(w).Encode(map[string]any{"sub": "casing-attacker-sub", "name": "A", "email": "casing@evil.example", "email_verified": true})
		default:
			http.NotFound(w, r)
		}
	}))
	defer oidcSrv.Close()

	usersCol, err := app.FindCollectionByNameOrId("users")
	if err != nil {
		t.Fatal(err)
	}
	usersCol.OAuth2.Enabled = true
	usersCol.OAuth2.Providers = []core.OAuth2ProviderConfig{{
		Name: "oidc", ClientId: "id", ClientSecret: "secret",
		AuthURL: oidcSrv.URL + "/auth", TokenURL: oidcSrv.URL + "/token", UserInfoURL: oidcSrv.URL + "/userinfo",
	}}
	if err := app.Save(usersCol); err != nil {
		t.Fatal(err)
	}

	user, _ := createAccountTestUser(t, app, "casinguser", "casing@example.com", "strongpass123")
	rawKey := "hiiko_key_casing_0123456789abcdef0123456789abcdef"
	apiTokensCol, _ := app.FindCollectionByNameOrId("api_tokens")
	tokRec := core.NewRecord(apiTokensCol)
	tokRec.Set("name", "k")
	tokRec.Set("token", security.SHA256(rawKey))
	tokRec.Set("user", user.Id)
	if err := app.Save(tokRec); err != nil {
		t.Fatal(err)
	}
	exch := doJSONReq(mux, http.MethodPost, "/auth/token", "", map[string]string{"api_token": rawKey})
	if exch.Code != http.StatusOK {
		t.Fatalf("exchange = %d: %s", exch.Code, exch.Body.String())
	}
	var exchBody struct {
		Token string `json:"token"`
	}
	if err := json.Unmarshal(exch.Body.Bytes(), &exchBody); err != nil || exchBody.Token == "" {
		t.Fatalf("decode: %v", err)
	}

	oauthBody := map[string]any{"provider": "oidc", "code": "c", "codeVerifier": "v", "redirectURL": "https://trasee.skillfy.ro/login/redirect"}
	for _, prefix := range []string{"Bearer ", "BEARER ", "bEaReR ", ""} {
		hdr := prefix + exchBody.Token
		cases := []struct {
			method, path string
			body         any
		}{
			{http.MethodGet, "/account", nil},
			{http.MethodGet, "/account/emergency", nil},
			{http.MethodGet, "/account/export", nil},
			{http.MethodPost, "/account/delete", map[string]any{"password": "strongpass123"}},
			{http.MethodPost, "/api/collections/users/auth-with-oauth2", oauthBody},
		}
		for _, tc := range cases {
			rec := doRawAuthReq(mux, tc.method, tc.path, hdr, tc.body)
			if rec.Code != http.StatusUnauthorized || !strings.Contains(rec.Body.String(), "api_key_not_allowed") {
				t.Errorf("prefix %q: %s %s = %d, want 401 api_key_not_allowed (body %s)", prefix, tc.method, tc.path, rec.Code, rec.Body.String())
			}
		}
		if ext, extErr := app.FindFirstExternalAuthByExpr(dbx.HashExp{"provider": "oidc", "providerId": "casing-attacker-sub"}); extErr == nil || ext != nil {
			t.Errorf("prefix %q: ExternalAuth was created", prefix)
		}
		rec := doRawAuthReq(mux, http.MethodPost, "/api/collections/users/auth-refresh", hdr, nil)
		if rec.Code == http.StatusOK {
			t.Errorf("prefix %q: auth-refresh with static token = 200", prefix)
		}
	}
}
