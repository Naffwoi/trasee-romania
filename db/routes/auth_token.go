package routes

import (
	"database/sql"
	"errors"
	"net/http"
	"time"

	"github.com/pocketbase/pocketbase/apis"
	"github.com/pocketbase/pocketbase/core"
	"github.com/pocketbase/pocketbase/tools/security"
)

const (
	authTokenStaticTTL        = time.Hour
	authTokenLastUsedThrottle = time.Hour
)

var authTokenNow = func() time.Time { return time.Now().UTC() }

func AuthToken(e *core.RequestEvent) error {
	var data struct {
		APIToken string `json:"api_token"`
	}
	if err := e.BindBody(&data); err != nil {
		return apis.NewBadRequestError("Failed to read request data", err)
	}

	hashedAPIToken := security.SHA256(data.APIToken)

	tokenRecord, err := e.App.FindFirstRecordByFilter(
		"api_tokens",
		"token = {:hash}",
		map[string]any{"hash": hashedAPIToken},
	)

	if errors.Is(err, sql.ErrNoRows) {
		return apis.NewUnauthorizedError("Invalid or revoked API token", nil)
	}
	if err != nil {
		// A failed lookup says nothing about the token; a 401 would make
		// clients discard a token that is still valid.
		return apis.NewInternalServerError("Failed to look up API token", err)
	}

	now := authTokenNow()
	if !tokenRecord.GetDateTime("expiration").IsZero() &&
		tokenRecord.GetDateTime("expiration").Time().Before(now) {
		return apis.NewUnauthorizedError("Key has expired", nil)
	}

	userRecord, err := e.App.FindRecordById("users", tokenRecord.GetString("user"))
	if errors.Is(err, sql.ErrNoRows) || (err == nil && userRecord == nil) {
		return apis.NewUnauthorizedError("Invalid or revoked API token", nil)
	}
	if err != nil {
		return apis.NewInternalServerError("Failed to look up API token owner", err)
	}

	lastUsed := tokenRecord.GetDateTime("last_used")
	if lastUsed.IsZero() || now.Sub(lastUsed.Time()) >= authTokenLastUsedThrottle {
		tokenRecord.Set("last_used", now)
		if err := e.App.Save(tokenRecord); err != nil {
			return err
		}
	}

	token, err := userRecord.NewStaticAuthToken(authTokenStaticTTL)
	if err != nil {
		return err
	}
	return e.JSON(http.StatusOK, map[string]any{
		"token":  token,
		"record": userRecord,
	})
}
