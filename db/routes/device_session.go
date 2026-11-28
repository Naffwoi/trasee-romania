package routes

import (
	"crypto/rand"
	"database/sql"
	"encoding/base64"
	"errors"
	"net"
	"net/http"
	"slices"
	"strings"
	"sync"
	"time"
	"unicode/utf8"

	"pocketbase/internal/apierr"
	"pocketbase/internal/consentcheck"
	"pocketbase/services/live"

	"github.com/golang-jwt/jwt/v5"
	"github.com/pocketbase/dbx"
	"github.com/pocketbase/pocketbase/core"
	"github.com/pocketbase/pocketbase/tools/security"
)

const (
	deviceSessionPrefix             = "wds_"
	deviceSessionRandomBytes        = 32
	deviceSessionMaxNameRunes       = 60
	deviceSessionMaxActivePerUser   = 20
	deviceSessionMaxIdle            = 180 * 24 * time.Hour
	deviceSessionLastUsedThrottle   = time.Hour
	deviceSessionExchangeFailMax    = 10
	deviceSessionExchangeFailWindow = time.Minute
)

var (
	deviceSessionNow            = func() time.Time { return time.Now().UTC() }
	defaultDeviceSessionHandler = NewDeviceSessionHandler()
	boundDeviceSessionHooksApps sync.Map
)

// testHookAfterDeviceSessionLoad is a test seam invoked after the exchange has
// loaded and validated the session, before it writes last_used_at.
var testHookAfterDeviceSessionLoad func()

// deviceSessionTokenClaim marks auth JWTs minted by the device-session exchange.
const deviceSessionTokenClaim = "device_session"

// newDeviceSessionAuthToken mints the same refreshable auth JWT as
// user.NewAuthToken() plus a device_session claim, so routes that must need a
// normal session can tell the two apart.
func newDeviceSessionAuthToken(user *core.Record, sessionID string) (string, error) {
	key := user.TokenKey() + user.Collection().AuthToken.Secret
	if key == "" {
		return "", core.ErrMissingSigningKey
	}
	claims := jwt.MapClaims{
		core.TokenClaimType:         core.TokenTypeAuth,
		core.TokenClaimId:           user.Id,
		core.TokenClaimCollectionId: user.Collection().Id,
		core.TokenClaimRefreshable:  true,
		deviceSessionTokenClaim:     sessionID,
	}
	return security.NewJWT(claims, key, user.Collection().AuthToken.DurationTime())
}

// isDeviceSessionAuthenticatedRequest reports whether the request was
// authenticated through a device session: a wds_ bearer (Go-direct), the
// X-Device-Session-Id header the web proxy sets for device-token requests, or a
// JWT minted by the exchange.
func isDeviceSessionAuthenticatedRequest(e *core.RequestEvent) bool {
	if e == nil || e.Request == nil {
		return false
	}
	if strings.TrimSpace(e.Request.Header.Get("X-Device-Session-Id")) != "" {
		return true
	}
	tok := ExtractPocketBaseTokenFromRequest(e.Request)
	if strings.HasPrefix(tok, deviceSessionPrefix) {
		return true
	}
	if claims, err := security.ParseUnverifiedJWT(tok); err == nil {
		if v, ok := claims[deviceSessionTokenClaim]; ok && v != nil && v != "" {
			return true
		}
	}
	return false
}

type deviceSessionFailLimiter struct {
	max     int
	now     func() time.Time
	limiter *live.SlidingWindowLimiter
}

func newDeviceSessionFailLimiter(max int, window time.Duration, now func() time.Time) *deviceSessionFailLimiter {
	if now == nil {
		now = deviceSessionNow
	}
	var limiter *live.SlidingWindowLimiter
	if max > 0 {
		limiter = live.NewSlidingWindowLimiter(max, window)
	}
	return &deviceSessionFailLimiter{
		max:     max,
		now:     now,
		limiter: limiter,
	}
}

func (l *deviceSessionFailLimiter) peek(key string) (bool, time.Duration) {
	if l == nil || l.max <= 0 || l.limiter == nil {
		return true, 0
	}
	dec := l.limiter.Peek(key, l.now())
	if !dec.Allowed {
		return false, time.Duration(dec.RetryAfterSec) * time.Second
	}
	return true, 0
}

func (l *deviceSessionFailLimiter) recordFailure(key string) (bool, time.Duration) {
	if l == nil || l.max <= 0 || l.limiter == nil {
		return true, 0
	}
	dec := l.limiter.Check(key, l.now())
	if !dec.Allowed {
		return false, time.Duration(dec.RetryAfterSec) * time.Second
	}
	return true, 0
}

func deviceSessionExchangeIPKey(e *core.RequestEvent) string {
	if e == nil || e.Request == nil {
		return "anonymous"
	}
	var ipStr string
	if e.App != nil {
		ipStr = strings.TrimSpace(e.RealIP())
	}
	if ipStr == "" {
		ipStr = strings.TrimSpace(e.Request.RemoteAddr)
	}
	if host, _, err := net.SplitHostPort(ipStr); err == nil && host != "" {
		ipStr = host
	}
	if ipStr == "" {
		return "anonymous"
	}
	return "ip:" + ipStr
}

func generateDeviceSessionToken() (string, error) {
	var raw [deviceSessionRandomBytes]byte
	if _, err := rand.Read(raw[:]); err != nil {
		return "", err
	}
	return deviceSessionPrefix + base64.RawURLEncoding.EncodeToString(raw[:]), nil
}

func isDeviceSessionExpiredOrRevoked(sess *core.Record, now time.Time) bool {
	if sess == nil {
		return true
	}
	if strings.TrimSpace(sess.GetString("revoked_at")) != "" || !sess.GetDateTime("revoked_at").IsZero() {
		return true
	}
	lastActivity := sess.GetDateTime("last_used_at")
	if lastActivity.IsZero() {
		lastActivity = sess.GetDateTime("created")
	}
	if !lastActivity.IsZero() && now.Sub(lastActivity.Time()) > deviceSessionMaxIdle {
		return true
	}
	return false
}

// DeviceSessionHandler serves /auth/device-session* and /account/devices* routes.
type DeviceSessionHandler struct {
	ExchangeFailLimiter *deviceSessionFailLimiter
	Now                 func() time.Time
}

// NewDeviceSessionHandler creates a DeviceSessionHandler with the default 10 failures/min per-IP limiter.
func NewDeviceSessionHandler() *DeviceSessionHandler {
	h := &DeviceSessionHandler{}
	h.ExchangeFailLimiter = newDeviceSessionFailLimiter(
		deviceSessionExchangeFailMax,
		deviceSessionExchangeFailWindow,
		h.now,
	)
	return h
}

func (h *DeviceSessionHandler) now() time.Time {
	if h != nil && h.Now != nil {
		return h.Now()
	}
	return deviceSessionNow()
}

type createDeviceSessionRequest struct {
	Name     string `json:"name"`
	Platform string `json:"platform"`
}

type exchangeDeviceSessionRequest struct {
	Token string `json:"token"`
}

type deviceSessionItemResponse struct {
	ID         string `json:"id"`
	Name       string `json:"name"`
	Platform   string `json:"platform"`
	Created    string `json:"created"`
	LastUsedAt string `json:"last_used_at"`
	Current    bool   `json:"current"`
}

// RegisterDeviceSessionRoutes mounts device session endpoints and binds user password/delete revocation hooks.
func RegisterDeviceSessionRoutes(se *core.ServeEvent) {
	registerDeviceSessionRoutesWithHandler(se, defaultDeviceSessionHandler)
}

func registerDeviceSessionRoutesWithHandler(se *core.ServeEvent, h *DeviceSessionHandler) {
	if se == nil || se.Router == nil {
		return
	}
	if h == nil {
		h = defaultDeviceSessionHandler
	}

	se.Router.POST("/auth/device-session", h.CreateDeviceSession).BindFunc(requireAccountSessionAuth)
	se.Router.POST("/auth/device-session/exchange", h.ExchangeDeviceSession)

	devGroup := se.Router.Group("/account/devices")
	devGroup.BindFunc(requireAccountSessionAuth)
	devGroup.GET("", h.ListDevices)
	devGroup.DELETE("/current", h.DeleteCurrentDevice)
	devGroup.DELETE("/{id}", h.DeleteDevice)
	devGroup.POST("/revoke-others", h.RevokeOtherDevices)

	if se.App != nil {
		registerDeviceSessionHooksOnce(se.App, h)
	}
}

func registerDeviceSessionHooksOnce(app core.App, h *DeviceSessionHandler) {
	if app == nil {
		return
	}
	if _, loaded := boundDeviceSessionHooksApps.LoadOrStore(app, struct{}{}); loaded {
		return
	}

	app.OnRecordConfirmPasswordResetRequest("users").BindFunc(func(e *core.RecordConfirmPasswordResetRequestEvent) error {
		if err := e.Next(); err != nil {
			return err
		}
		if e.Record != nil {
			if err := revokeUserDeviceSessionsExcept(e.App, e.Record.Id, "", h.now()); err != nil {
				e.App.Logger().Warn("failed to revoke device sessions on password reset", "user", e.Record.Id, "error", err)
			}
		}
		return nil
	})

	app.OnRecordUpdateRequest("users").BindFunc(func(e *core.RecordRequestEvent) error {
		passwordChanged := false
		if e.Record != nil {
			if pv, ok := e.Record.GetRaw(core.FieldNamePassword).(*core.PasswordFieldValue); ok && pv != nil && pv.Plain != "" {
				passwordChanged = true
			}
		}
		if err := e.Next(); err != nil {
			return err
		}
		if passwordChanged && e.Record != nil {
			if err := revokeUserDeviceSessionsExcept(e.App, e.Record.Id, "", h.now()); err != nil {
				e.App.Logger().Warn("failed to revoke device sessions on password change", "user", e.Record.Id, "error", err)
			}
		}
		return nil
	})

	app.OnRecordAfterDeleteSuccess("users").BindFunc(func(e *core.RecordEvent) error {
		if e.Record != nil {
			_ = revokeUserDeviceSessionsExcept(e.App, e.Record.Id, "", h.now())
		}
		return e.Next()
	})
}

func revokeUserDeviceSessionsExcept(app core.App, userID, exceptSessionID string, now time.Time) error {
	if app == nil || userID == "" {
		return nil
	}
	invalidateDeviceSessionCacheForUserExcept(app, userID, exceptSessionID)

	if _, err := app.FindCachedCollectionByNameOrId("device_sessions"); err != nil {
		return nil
	}

	filter := "user = {:uid} && revoked_at = ''"
	params := dbx.Params{"uid": userID}
	if exceptSessionID != "" {
		filter += " && id != {:cid}"
		params["cid"] = exceptSessionID
	}

	records, err := app.FindRecordsByFilter("device_sessions", filter, "", -1, 0, params)
	if err != nil {
		return err
	}
	for _, rec := range records {
		tokenHash := rec.GetString("token_hash")
		rec.Set("revoked_at", now)
		if err := app.Save(rec); err != nil && !errors.Is(err, sql.ErrNoRows) {
			return err
		}
		invalidateDeviceSessionCacheByTokenHash(app, tokenHash)
	}
	return nil
}

func deviceSessionEffectiveActivityTime(rec *core.Record) time.Time {
	if dt := rec.GetDateTime("last_used_at"); !dt.IsZero() {
		return dt.Time()
	}
	return rec.GetDateTime("created").Time()
}

func compareDeviceSessionsOldestFirst(a, b *core.Record) int {
	if cmp := deviceSessionEffectiveActivityTime(a).Compare(deviceSessionEffectiveActivityTime(b)); cmp != 0 {
		return cmp
	}
	return a.GetDateTime("created").Time().Compare(b.GetDateTime("created").Time())
}

// CreateDeviceSession handles POST /auth/device-session.
func (h *DeviceSessionHandler) CreateDeviceSession(e *core.RequestEvent) error {
	user, err := requireAccountUser(e)
	if err != nil {
		return err
	}

	if isDeviceSessionAuthenticatedRequest(e) {
		return apierr.Write(e, http.StatusForbidden, "forbidden", "A device session cannot create other device sessions", nil)
	}

	var req createDeviceSessionRequest
	if err := e.BindBody(&req); err != nil {
		return apierr.Write(e, http.StatusBadRequest, "bad_request", "Failed to read request data", nil)
	}

	name := strings.TrimSpace(req.Name)
	if utf8.RuneCountInString(name) > deviceSessionMaxNameRunes {
		return apierr.Write(e, http.StatusBadRequest, "bad_request", "Device name must be at most 60 characters", nil)
	}

	platform := strings.TrimSpace(req.Platform)
	switch platform {
	case "ios", "android":
	default:
		return apierr.Write(e, http.StatusBadRequest, "bad_request", "Invalid platform", nil)
	}

	rawToken, err := generateDeviceSessionToken()
	if err != nil {
		return apierr.Write(e, http.StatusInternalServerError, "internal_error", "Failed to generate device token", nil)
	}
	tokenHash := security.SHA256(rawToken)
	now := h.now()

	var createdRec *core.Record
	var evictedHashes []string

	if err := e.App.RunInTransaction(func(txApp core.App) error {
		col, err := txApp.FindCachedCollectionByNameOrId("device_sessions")
		if err != nil {
			return err
		}

		active, err := txApp.FindRecordsByFilter(
			"device_sessions",
			"user = {:uid} && revoked_at = ''",
			"",
			-1,
			0,
			dbx.Params{"uid": user.Id},
		)
		if err != nil {
			return err
		}
		slices.SortStableFunc(active, compareDeviceSessionsOldestFirst)

		if len(active) >= deviceSessionMaxActivePerUser {
			evictCount := len(active) - (deviceSessionMaxActivePerUser - 1)
			for _, old := range active[:evictCount] {
				evictedHashes = append(evictedHashes, old.GetString("token_hash"))
				old.Set("revoked_at", now)
				if err := txApp.Save(old); err != nil {
					return err
				}
			}
		}

		rec := core.NewRecord(col)
		rec.Set("user", user.Id)
		rec.Set("token_hash", tokenHash)
		rec.Set("name", name)
		rec.Set("platform", platform)
		if err := txApp.Save(rec); err != nil {
			return err
		}
		createdRec = rec
		return nil
	}); err != nil {
		return apierr.Write(e, http.StatusInternalServerError, "internal_error", "Failed to create device session", nil)
	}

	for _, hsh := range evictedHashes {
		invalidateDeviceSessionCacheByTokenHash(e.App, hsh)
	}

	return e.JSON(http.StatusCreated, map[string]any{
		"id":      createdRec.Id,
		"token":   rawToken,
		"created": formatDateTimeRFC3339(createdRec.GetDateTime("created")),
	})
}

// ExchangeDeviceSession handles POST /auth/device-session/exchange.
func (h *DeviceSessionHandler) ExchangeDeviceSession(e *core.RequestEvent) error {
	ipKey := deviceSessionExchangeIPKey(e)
	if allowed, retryAfter := h.ExchangeFailLimiter.peek(ipKey); !allowed {
		return apierr.WriteRetry(e, http.StatusTooManyRequests, "rate_limited", "Too many failed device session exchanges", retryAfter)
	}

	var req exchangeDeviceSessionRequest
	if err := e.BindBody(&req); err != nil {
		return apierr.Write(e, http.StatusBadRequest, "bad_request", "Failed to read request data", nil)
	}

	failRevoked := func() error {
		if allowed, retryAfter := h.ExchangeFailLimiter.recordFailure(ipKey); !allowed {
			return apierr.WriteRetry(e, http.StatusTooManyRequests, "rate_limited", "Too many failed device session exchanges", retryAfter)
		}
		return apierr.Write(e, http.StatusUnauthorized, "session_revoked", "Device session revoked", nil)
	}

	tok := strings.TrimSpace(req.Token)
	if tok == "" || !strings.HasPrefix(tok, deviceSessionPrefix) {
		return failRevoked()
	}

	tokenHash := security.SHA256(tok)
	sess, err := e.App.FindFirstRecordByFilter(
		"device_sessions",
		"token_hash = {:hash}",
		dbx.Params{"hash": tokenHash},
	)
	if errors.Is(err, sql.ErrNoRows) || (err == nil && sess == nil) {
		return failRevoked()
	}
	if err != nil {
		return apierr.Write(e, http.StatusInternalServerError, "internal_error", "Failed to look up device session", nil)
	}

	now := h.now()
	if isDeviceSessionExpiredOrRevoked(sess, now) {
		invalidateDeviceSessionCacheByTokenHash(e.App, tokenHash)
		return failRevoked()
	}

	user, err := e.App.FindRecordById("users", sess.GetString("user"))
	if errors.Is(err, sql.ErrNoRows) || (err == nil && user == nil) {
		invalidateDeviceSessionCacheByTokenHash(e.App, tokenHash)
		return failRevoked()
	}
	if err != nil {
		return apierr.Write(e, http.StatusInternalServerError, "internal_error", "Failed to look up session owner", nil)
	}

	if testHookAfterDeviceSessionLoad != nil {
		testHookAfterDeviceSessionLoad()
	}

	lastUsed := sess.GetDateTime("last_used_at")
	if lastUsed.IsZero() || now.Sub(lastUsed.Time()) >= deviceSessionLastUsedThrottle {
		// Update only last_used_at, and only while the row is still active, so a
		// revocation committed after the load above is never overwritten.
		res, err := e.App.DB().NewQuery(
			"UPDATE device_sessions SET last_used_at = {:ts} WHERE id = {:id} AND (revoked_at = '' OR revoked_at IS NULL)",
		).Bind(dbx.Params{"ts": toPBDateTime(now).String(), "id": sess.Id}).Execute()
		if err != nil {
			return apierr.Write(e, http.StatusInternalServerError, "internal_error", "Failed to update device session", nil)
		}
		if n, rerr := res.RowsAffected(); rerr == nil && n == 0 {
			invalidateDeviceSessionCacheByTokenHash(e.App, tokenHash)
			return failRevoked()
		}
	}

	pbToken, err := newDeviceSessionAuthToken(user, sess.Id)
	if err != nil {
		return apierr.Write(e, http.StatusInternalServerError, "internal_error", "Failed to mint auth token", nil)
	}

	missing, err := consentcheck.MissingRequiredConsents(e.App, user.Id)
	if err != nil {
		return apierr.Write(e, http.StatusInternalServerError, "internal_error", "Failed to check required consents", nil)
	}
	if missing == nil {
		missing = []string{}
	}

	return e.JSON(http.StatusOK, map[string]any{
		"token":            pbToken,
		"record":           user,
		"session_id":       sess.Id,
		"missing_consents": missing,
	})
}

// ListDevices handles GET /account/devices.
func (h *DeviceSessionHandler) ListDevices(e *core.RequestEvent) error {
	user, err := requireAccountUser(e)
	if err != nil {
		return err
	}

	currentID := strings.TrimSpace(e.Request.Header.Get("X-Device-Session-Id"))
	now := h.now()

	records, err := e.App.FindRecordsByFilter(
		"device_sessions",
		"user = {:uid} && revoked_at = ''",
		"",
		-1,
		0,
		dbx.Params{"uid": user.Id},
	)
	if err != nil {
		return apierr.Write(e, http.StatusInternalServerError, "internal_error", "Failed to list device sessions", nil)
	}
	slices.SortStableFunc(records, func(a, b *core.Record) int {
		return -compareDeviceSessionsOldestFirst(a, b)
	})

	out := make([]deviceSessionItemResponse, 0, len(records))
	for _, sess := range records {
		if isDeviceSessionExpiredOrRevoked(sess, now) {
			continue
		}
		out = append(out, deviceSessionItemResponse{
			ID:         sess.Id,
			Name:       sess.GetString("name"),
			Platform:   sess.GetString("platform"),
			Created:    formatDateTimeRFC3339(sess.GetDateTime("created")),
			LastUsedAt: formatDateTimeRFC3339(sess.GetDateTime("last_used_at")),
			Current:    currentID != "" && sess.Id == currentID,
		})
	}
	return e.JSON(http.StatusOK, out)
}

// DeleteCurrentDevice handles DELETE /account/devices/current.
func (h *DeviceSessionHandler) DeleteCurrentDevice(e *core.RequestEvent) error {
	user, err := requireAccountUser(e)
	if err != nil {
		return err
	}
	currentID := strings.TrimSpace(e.Request.Header.Get("X-Device-Session-Id"))
	if currentID == "" {
		return apierr.Write(e, http.StatusNotFound, "not_found", "Device session not found", nil)
	}
	return h.revokeUserSessionByID(e, user.Id, currentID)
}

// DeleteDevice handles DELETE /account/devices/{id}.
func (h *DeviceSessionHandler) DeleteDevice(e *core.RequestEvent) error {
	user, err := requireAccountUser(e)
	if err != nil {
		return err
	}
	id := strings.TrimSpace(e.Request.PathValue("id"))
	if id == "current" {
		return h.DeleteCurrentDevice(e)
	}
	if id == "" {
		return apierr.Write(e, http.StatusNotFound, "not_found", "Device session not found", nil)
	}
	return h.revokeUserSessionByID(e, user.Id, id)
}

func (h *DeviceSessionHandler) revokeUserSessionByID(e *core.RequestEvent, userID, sessionID string) error {
	sess, err := e.App.FindFirstRecordByFilter(
		"device_sessions",
		"id = {:id} && user = {:uid}",
		dbx.Params{"id": sessionID, "uid": userID},
	)
	if errors.Is(err, sql.ErrNoRows) || (err == nil && sess == nil) {
		return apierr.Write(e, http.StatusNotFound, "not_found", "Device session not found", nil)
	}
	if err != nil {
		return apierr.Write(e, http.StatusInternalServerError, "internal_error", "Failed to look up device session", nil)
	}

	tokenHash := sess.GetString("token_hash")
	if sess.GetDateTime("revoked_at").IsZero() {
		sess.Set("revoked_at", h.now())
		if err := e.App.Save(sess); err != nil {
			return apierr.Write(e, http.StatusInternalServerError, "internal_error", "Failed to revoke device session", nil)
		}
	}
	invalidateDeviceSessionCacheByTokenHash(e.App, tokenHash)
	return e.NoContent(http.StatusNoContent)
}

// RevokeOtherDevices handles POST /account/devices/revoke-others.
func (h *DeviceSessionHandler) RevokeOtherDevices(e *core.RequestEvent) error {
	user, err := requireAccountUser(e)
	if err != nil {
		return err
	}
	currentID := strings.TrimSpace(e.Request.Header.Get("X-Device-Session-Id"))
	if err := revokeUserDeviceSessionsExcept(e.App, user.Id, currentID, h.now()); err != nil {
		return apierr.Write(e, http.StatusInternalServerError, "internal_error", "Failed to revoke device sessions", nil)
	}
	return e.NoContent(http.StatusNoContent)
}
