package hooks

import (
	"database/sql"
	"errors"
	"fmt"
	"net/http"
	"os"
	"slices"
	"strings"
	"sync"
	"time"

	"pocketbase/internal/apierr"
	"pocketbase/internal/consentcheck"

	"github.com/pocketbase/dbx"
	"github.com/pocketbase/pocketbase/core"
	"github.com/pocketbase/pocketbase/tools/types"
)

const consentCacheTTL = 60 * time.Second

var consentNow = time.Now

type consentCacheKey struct {
	dataDir string
	userID  string
}

type consentCacheEntry struct {
	missing   []string
	expiresAt time.Time
}

var (
	consentCacheMu  sync.RWMutex
	consentCacheGen uint64
	consentCache    = make(map[consentCacheKey]consentCacheEntry)
)

func resetConsentCacheForTests() {
	consentCacheMu.Lock()
	consentCacheGen++
	clear(consentCache)
	consentCacheMu.Unlock()
}

func invalidateConsentCache(dataDir, userID string) {
	if userID == "" {
		return
	}
	consentCacheMu.Lock()
	consentCacheGen++
	delete(consentCache, consentCacheKey{dataDir: dataDir, userID: userID})
	if dataDir == "" {
		for k := range consentCache {
			if k.userID == userID {
				delete(consentCache, k)
			}
		}
	}
	consentCacheMu.Unlock()
}

func cachedMissingRequiredConsents(app core.App, userID string) ([]string, error) {
	key := consentCacheKey{
		dataDir: app.DataDir(),
		userID:  userID,
	}
	now := consentNow()

	consentCacheMu.RLock()
	entry, ok := consentCache[key]
	gen := consentCacheGen
	consentCacheMu.RUnlock()
	if ok && now.Before(entry.expiresAt) {
		return slices.Clone(entry.missing), nil
	}

	missing, err := consentcheck.MissingRequiredConsents(app, userID)
	if err != nil {
		return nil, err
	}

	consentCacheMu.Lock()
	if consentCacheGen == gen {
		if len(consentCache) >= 4096 {
			for k, v := range consentCache {
				if !now.Before(v.expiresAt) {
					delete(consentCache, k)
				}
			}
		}
		consentCache[key] = consentCacheEntry{
			missing:   slices.Clone(missing),
			expiresAt: now.Add(consentCacheTTL),
		}
	}
	consentCacheMu.Unlock()

	return missing, nil
}

func recordRequestCollectionName(e *core.RecordRequestEvent) string {
	if e.Collection != nil && e.Collection.Name != "" {
		return e.Collection.Name
	}
	if e.Record != nil && e.Record.Collection() != nil {
		return e.Record.Collection().Name
	}
	return ""
}

func isConsentExemptCollection(name string) bool {
	switch name {
	case "users", "consents", "emergency_contacts", "settings", "device_sessions":
		return true
	default:
		return false
	}
}

func isConsentExemptPath(path string) bool {
	if path == "" {
		return false
	}
	for _, prefix := range []string{
		"/live/",
		"/api/v1/live/",
		"/legal/",
		"/api/v1/legal/",
		"/auth/",
		"/api/v1/auth/",
	} {
		trimmed := strings.TrimSuffix(prefix, "/")
		if path == trimmed || strings.HasPrefix(path, prefix) {
			return true
		}
	}
	for _, exact := range []string{
		"/account/consents",
		"/api/v1/account/consents",
		"/account/delete",
		"/api/v1/account/delete",
		"/account/export",
		"/api/v1/account/export",
	} {
		if path == exact || strings.HasPrefix(path, exact+"/") {
			return true
		}
	}
	return false
}

// ClientIDCreateGuard handles idempotent client-supplied record IDs on create requests
// for trails, waypoints, and summit_logs before uniqueness validation runs.
func ClientIDCreateGuard() func(*core.RecordRequestEvent) error {
	return func(e *core.RecordRequestEvent) error {
		id := ""
		if e.Record != nil {
			id = strings.TrimSpace(e.Record.Id)
		}
		if id == "" && e.RequestEvent != nil && e.Request != nil {
			if info, err := e.RequestInfo(); err == nil && info != nil {
				if raw, ok := info.Body["id"]; ok && raw != nil {
					id = strings.TrimSpace(fmt.Sprint(raw))
				}
			}
		}
		if id == "" {
			return e.Next()
		}

		colName := recordRequestCollectionName(e)
		if colName == "" {
			return e.Next()
		}

		existing, err := e.App.FindRecordById(colName, id)
		if err != nil {
			if errors.Is(err, sql.ErrNoRows) {
				return e.Next()
			}
			return err
		}

		existingAuthor := strings.TrimSpace(existing.GetString("author"))
		if existingAuthor != "" && e.Auth != nil && e.Auth.Id != "" &&
			(e.Auth.Collection() == nil || e.Auth.Collection().Name == "users") {
			actors, err := e.App.FindAllRecords("activitypub_actors", dbx.HashExp{"user": e.Auth.Id})
			if err != nil {
				return err
			}
			for _, actor := range actors {
				if actor.Id == existingAuthor {
					return apierr.Write(
						e.RequestEvent,
						http.StatusConflict,
						"already_exists",
						"Record already exists",
						map[string]any{"id": id},
					)
				}
			}
		}

		return apierr.Write(
			e.RequestEvent,
			http.StatusConflict,
			"id_taken",
			"Record id is already taken",
			nil,
		)
	}
}

// UpdatePreconditionGuard enforces X-Expected-Updated (falling back to If-Unmodified-Since)
// preconditions on record update requests.
func UpdatePreconditionGuard() func(*core.RecordRequestEvent) error {
	return func(e *core.RecordRequestEvent) error {
		if e.RequestEvent == nil || e.Request == nil || e.Record == nil {
			return e.Next()
		}

		if rawExpected := strings.TrimSpace(e.Request.Header.Get("X-Expected-Updated")); rawExpected != "" {
			expected, err := types.ParseDateTime(rawExpected)
			if err != nil || expected.IsZero() {
				return apierr.Write(
					e.RequestEvent,
					http.StatusBadRequest,
					"bad_request",
					"Invalid X-Expected-Updated header",
					nil,
				)
			}

			actual := e.Record.Original().GetDateTime("updated")
			if actual.IsZero() || !expected.Time().UTC().Truncate(time.Millisecond).Equal(actual.Time().UTC().Truncate(time.Millisecond)) {
				return apierr.Write(
					e.RequestEvent,
					http.StatusConflict,
					"conflict",
					"Record was modified",
					map[string]any{"server": e.Record.Original().PublicExport()},
				)
			}

			return e.Next()
		}

		if rawIfUnmodified := strings.TrimSpace(e.Request.Header.Get("If-Unmodified-Since")); rawIfUnmodified != "" {
			expectedHTTP, err := http.ParseTime(rawIfUnmodified)
			if err != nil || expectedHTTP.IsZero() {
				return apierr.Write(
					e.RequestEvent,
					http.StatusBadRequest,
					"bad_request",
					"Invalid If-Unmodified-Since header",
					nil,
				)
			}

			actual := e.Record.Original().GetDateTime("updated")
			if actual.IsZero() || !expectedHTTP.UTC().Truncate(time.Second).Equal(actual.Time().UTC().Truncate(time.Second)) {
				return apierr.Write(
					e.RequestEvent,
					http.StatusConflict,
					"conflict",
					"Record was modified",
					map[string]any{"server": e.Record.Original().PublicExport()},
				)
			}

			return e.Next()
		}

		return e.Next()
	}
}

// ConsentWriteGuard blocks non-exempt record writes when CONSENT_ENFORCE_WRITES=true
// and the authenticated user is missing required legal consents.
func ConsentWriteGuard() func(*core.RecordRequestEvent) error {
	return func(e *core.RecordRequestEvent) error {
		if os.Getenv("CONSENT_ENFORCE_WRITES") != "true" {
			return e.Next()
		}
		if e.Auth == nil || e.Auth.Id == "" || e.Auth.Collection() == nil || e.Auth.Collection().Name != "users" {
			return e.Next()
		}
		if isConsentExemptCollection(recordRequestCollectionName(e)) {
			return e.Next()
		}
		if e.RequestEvent != nil && e.Request != nil && e.Request.URL != nil && isConsentExemptPath(e.Request.URL.Path) {
			return e.Next()
		}

		missing, err := cachedMissingRequiredConsents(e.App, e.Auth.Id)
		if err != nil {
			return err
		}
		if len(missing) > 0 {
			return apierr.Write(
				e.RequestEvent,
				http.StatusForbidden,
				"consent_required",
				"Required legal consents missing",
				map[string]any{"missing": missing},
			)
		}

		return e.Next()
	}
}

// ConsentCacheInvalidateHook evicts cached missing-consent entries when a consent record is created.
func ConsentCacheInvalidateHook() func(*core.RecordEvent) error {
	return func(e *core.RecordEvent) error {
		if e.Record != nil {
			if uid := strings.TrimSpace(e.Record.GetString("user")); uid != "" {
				dataDir := ""
				if e.App != nil {
					dataDir = e.App.DataDir()
				}
				invalidateConsentCache(dataDir, uid)
			}
		}
		return e.Next()
	}
}
