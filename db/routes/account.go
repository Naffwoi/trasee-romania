package routes

import (
	"archive/zip"
	"database/sql"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"slices"
	"strconv"
	"strings"
	"sync"
	"time"
	"unicode/utf8"

	"pocketbase/internal/apierr"
	"pocketbase/internal/consentcheck"
	"pocketbase/services/live"
	"pocketbase/util"

	validation "github.com/go-ozzo/ozzo-validation/v4"
	"github.com/pocketbase/dbx"
	"github.com/pocketbase/pocketbase/core"
	"github.com/pocketbase/pocketbase/tools/security"
	"github.com/pocketbase/pocketbase/tools/types"
)

const (
	consentDocEmergency   = "emergency_data"
	deleteRateLimitMax    = 5
	deleteRateLimitWindow = 15 * time.Minute
	deleteReauthMaxAge    = 5 * time.Minute
)

var (
	validAccountLanguages = map[string]bool{
		"":   true,
		"ro": true,
		"en": true,
	}
	validExperienceLevels = map[string]bool{
		"":             true,
		"beginner":     true,
		"intermediate": true,
		"advanced":     true,
	}
)

type accountProfileResponse struct {
	ID              string   `json:"id"`
	Email           string   `json:"email"`
	Verified        bool     `json:"verified"`
	DisplayName     string   `json:"display_name"`
	Phone           string   `json:"phone"`
	City            string   `json:"city"`
	Language        string   `json:"language"`
	ExperienceLevel string   `json:"experience_level"`
	AvatarURL       string   `json:"avatar_url"`
	Created         string   `json:"created"`
	MissingConsents []string `json:"missing_consents"`
}

type accountPatchRequest struct {
	DisplayName     *string `json:"display_name"`
	Phone           *string `json:"phone"`
	City            *string `json:"city"`
	Language        *string `json:"language"`
	ExperienceLevel *string `json:"experience_level"`
}

type emergencyContactRequest struct {
	Name         string `json:"name"`
	Phone        string `json:"phone"`
	Relation     string `json:"relation"`
	MedicalNotes string `json:"medical_notes"`
}

type emergencyContactResponse struct {
	Name         string `json:"name"`
	Phone        string `json:"phone"`
	Relation     string `json:"relation"`
	MedicalNotes string `json:"medical_notes"`
}

type consentRequest struct {
	Document string `json:"document"`
	Version  string `json:"version"`
}

type consentResponse struct {
	Document   string `json:"document"`
	Version    string `json:"version"`
	AcceptedAt string `json:"accepted_at"`
}

type accountDeleteRequest struct {
	Password string `json:"password"`
}

// accountDeleteRateLimiter tracks per-user delete attempts within a sliding window.
type accountDeleteRateLimiter struct {
	max     int
	now     func() time.Time
	limiter *live.SlidingWindowLimiter
}

func newAccountDeleteRateLimiter(max int, window time.Duration, now func() time.Time) *accountDeleteRateLimiter {
	if now == nil {
		now = func() time.Time { return time.Now().UTC() }
	}
	var limiter *live.SlidingWindowLimiter
	if max > 0 {
		limiter = live.NewSlidingWindowLimiter(max, window)
	}
	return &accountDeleteRateLimiter{
		max:     max,
		now:     now,
		limiter: limiter,
	}
}

func (l *accountDeleteRateLimiter) allow(userID string) bool {
	if l == nil || l.max <= 0 || l.limiter == nil {
		return true
	}
	return l.limiter.Check(userID, l.now()).Allowed
}

// AccountHandler implements the /account/* routes and login consent hook.
type AccountHandler struct {
	DeleteLimiter *accountDeleteRateLimiter
	Now           func() time.Time
}

// NewAccountHandler creates an AccountHandler with the default 5 / 15 min delete rate limit.
func NewAccountHandler() *AccountHandler {
	h := &AccountHandler{}
	h.DeleteLimiter = newAccountDeleteRateLimiter(deleteRateLimitMax, deleteRateLimitWindow, h.now)
	return h
}

func (h *AccountHandler) now() time.Time {
	if h != nil && h.Now != nil {
		return h.Now()
	}
	return time.Now().UTC()
}

var (
	defaultAccountHandler = NewAccountHandler()
	boundAccountHooksApps sync.Map
)

func isStaticOrAPIKeyToken(tok string) bool {
	if tok == "" {
		return false
	}
	if strings.HasPrefix(tok, "hiiko_key") {
		return true
	}
	claims, err := security.ParseUnverifiedJWT(tok)
	if err != nil {
		return false
	}
	ref, ok := claims[core.TokenClaimRefreshable]
	if !ok {
		return true
	}
	refreshable, okBool := ref.(bool)
	return !okBool || !refreshable
}

func isRequestAPIKeyToken(e *core.RequestEvent) bool {
	if e == nil || e.Request == nil {
		return false
	}
	return isStaticOrAPIKeyToken(ExtractPocketBaseTokenFromRequest(e.Request))
}

func errorCode(e *core.RequestEvent, status int, code string, extra ...string) error {
	var details map[string]any
	legacy := map[string]any{
		"error": code,
	}
	if len(extra) >= 2 {
		details = make(map[string]any, len(extra)/2)
		for i := 0; i+1 < len(extra); i += 2 {
			legacy[extra[i]] = extra[i+1]
			details[extra[i]] = extra[i+1]
		}
	}

	envelopeCode := code
	message := http.StatusText(status)
	if message == "" {
		message = code
	}

	if status == http.StatusTooManyRequests {
		envelopeCode = "rate_limited"
		secs := 60
		if e != nil && e.Response != nil {
			if raw := strings.TrimSpace(e.Response.Header().Get("Retry-After")); raw != "" {
				if parsed, err := strconv.Atoi(raw); err == nil && parsed > 0 {
					secs = parsed
				}
			}
			e.Response.Header().Set("Retry-After", strconv.Itoa(secs))
			expose := e.Response.Header().Get("Access-Control-Expose-Headers")
			if expose == "" {
				e.Response.Header().Set("Access-Control-Expose-Headers", "Retry-After")
			} else if !strings.Contains(strings.ToLower(expose), "retry-after") {
				e.Response.Header().Set("Access-Control-Expose-Headers", expose+", Retry-After")
			}
		}
		legacy["retryAfterSec"] = secs
	}

	return apierr.WriteWithLegacy(e, status, envelopeCode, message, details, legacy)
}

func saveErrorResponse(e *core.RequestEvent, msg string, err error) error {
	var verr validation.Errors
	if errors.As(err, &verr) {
		return e.BadRequestError("Validation failed", verr)
	}
	return e.InternalServerError(msg, err)
}

// requireAccountSessionAuth authenticates /account/* via PocketBase refreshable session JWT
// (Authorization Bearer or pb_auth cookie) and explicitly rejects hiiko_key API tokens
// as well as static (non-refreshable) JWTs exchanged from API keys.
func requireAccountSessionAuth(e *core.RequestEvent) error {
	if isRequestAPIKeyToken(e) {
		return errorCode(e, http.StatusUnauthorized, "api_key_not_allowed")
	}
	return RequireCookieOrBearerAuth(e)
}

// RegisterAccountRoutes mounts all /account/* endpoints on se.Router and binds
// the login consent header and strong-auth tracking hooks on se.App.
func RegisterAccountRoutes(se *core.ServeEvent) {
	registerAccountRoutesWithHandler(se, defaultAccountHandler)
}

func registerAccountRoutesWithHandler(se *core.ServeEvent, h *AccountHandler) {
	if h == nil {
		h = defaultAccountHandler
	}
	group := se.Router.Group("/account")
	group.BindFunc(requireAccountSessionAuth)

	group.GET("", h.GetProfile)
	group.PATCH("", h.PatchProfile)
	group.GET("/emergency", h.GetEmergency)
	group.PUT("/emergency", h.PutEmergency)
	group.GET("/consents", h.GetConsents)
	group.POST("/consents", h.PostConsent)
	group.GET("/export", h.ExportData)
	group.POST("/delete", h.DeleteAccount)

	if se.App != nil {
		registerAccountHooksOnce(se.App, h)
	}
}

func registerAccountHooksOnce(app core.App, h *AccountHandler) {
	if app == nil {
		return
	}
	if _, loaded := boundAccountHooksApps.LoadOrStore(app, struct{}{}); loaded {
		return
	}

	RegisterAccountConsentHook(app)
	registerStrongAuthHooks(app, h)
}

func registerStrongAuthHooks(app core.App, h *AccountHandler) {
	// Password login: record strong-auth timestamp after auth succeeds.
	app.OnRecordAuthWithPasswordRequest("users").BindFunc(func(e *core.RecordAuthWithPasswordRequestEvent) error {
		if err := e.Next(); err != nil {
			return err
		}
		if e.Record != nil {
			e.Record.Set("last_strong_auth_at", h.now())
			if err := e.App.Save(e.Record); err != nil {
				e.App.Logger().Warn("failed to update last_strong_auth_at on password auth", "user", e.Record.Id, "error", err)
			}
		}
		return nil
	})

	// OAuth2 login/signup: reject static/API-key tokens before linking; record strong-auth timestamp
	// only on login/signup (never when linking a provider with an existing Authorization token), and
	// mark password_set=false ONLY for newly created OAuth2 accounts.
	app.OnRecordAuthWithOAuth2Request("users").BindFunc(func(e *core.RecordAuthWithOAuth2RequestEvent) error {
		if isRequestAPIKeyToken(e.RequestEvent) {
			return errorCode(e.RequestEvent, http.StatusUnauthorized, "api_key_not_allowed")
		}
		linking := e.Auth != nil
		if err := e.Next(); err != nil {
			return err
		}
		if e.Record != nil {
			changed := false
			if !linking {
				e.Record.Set("last_strong_auth_at", h.now())
				changed = true
			}
			if e.IsNewRecord {
				e.Record.Set("password_set", false)
				changed = true
			}
			if changed {
				if err := e.App.Save(e.Record); err != nil {
					e.App.Logger().Warn("failed to update strong auth metadata on oauth2 auth", "user", e.Record.Id, "error", err)
				}
			}
		}
		return nil
	})

	// Email/password signup sets password_set=true (OAuth2 internal record creation sets password_set=false).
	app.OnRecordCreateRequest("users").BindFunc(func(e *core.RecordRequestEvent) error {
		if e.Record != nil {
			info, _ := e.RequestInfo()
			if info != nil && info.Context == core.RequestInfoContextOAuth2 {
				e.Record.Set("password_set", false)
			} else {
				e.Record.Set("password_set", true)
			}
		}
		return e.Next()
	})

	// Password reset confirmation sets password_set=true.
	app.OnRecordConfirmPasswordResetRequest("users").BindFunc(func(e *core.RecordConfirmPasswordResetRequestEvent) error {
		if e.Record != nil {
			e.Record.Set("password_set", true)
		}
		return e.Next()
	})

	// Password change via record update sets password_set=true when a new plain password is submitted.
	app.OnRecordUpdateRequest("users").BindFunc(func(e *core.RecordRequestEvent) error {
		if e.Record != nil {
			if pv, ok := e.Record.GetRaw(core.FieldNamePassword).(*core.PasswordFieldValue); ok && pv != nil && pv.Plain != "" {
				e.Record.Set("password_set", true)
			}
		}
		return e.Next()
	})

	// Auth refresh must NEVER update last_strong_auth_at, and must reject static API-key tokens.
	app.OnRecordAuthRefreshRequest("users").BindFunc(func(e *core.RecordAuthRefreshRequestEvent) error {
		if isRequestAPIKeyToken(e.RequestEvent) {
			return errorCode(e.RequestEvent, http.StatusUnauthorized, "api_key_not_allowed")
		}
		return e.Next()
	})
}

// RegisterAccountConsentHook binds OnRecordAuthRequest("users") to emit
// X-Consent-Required when any required legal document has not been accepted at
// its current version.
func RegisterAccountConsentHook(app core.App) {
	app.OnRecordAuthRequest("users").BindFunc(func(e *core.RecordAuthRequestEvent) error {
		if e.Record != nil {
			missing, err := MissingRequiredConsents(e.App, e.Record.Id)
			if err != nil {
				e.App.Logger().Warn("failed to check required consents on login", "user", e.Record.Id, "error", err)
			} else if len(missing) > 0 {
				e.Response.Header().Set("X-Consent-Required", strings.Join(missing, ","))
				e.Response.Header().Add("Access-Control-Expose-Headers", "X-Consent-Required")
			}
		}
		return e.Next()
	})
}

// MissingRequiredConsents returns the ordered slice of required legal documents
// whose current non-empty version has not yet been accepted by userID.
func MissingRequiredConsents(app core.App, userID string) ([]string, error) {
	return consentcheck.MissingRequiredConsents(app, userID)
}

func requireAccountUser(e *core.RequestEvent) (*core.Record, error) {
	if e.Auth == nil || e.Auth.Collection() == nil || e.Auth.Collection().Name != "users" {
		return nil, e.UnauthorizedError("Authentication required", nil)
	}
	return e.Auth, nil
}

func formatDateTimeRFC3339(dt types.DateTime) string {
	if dt.IsZero() {
		return ""
	}
	return dt.Time().UTC().Format(time.RFC3339)
}

func buildAccountProfile(user *core.Record, missingConsents []string) accountProfileResponse {
	if missingConsents == nil {
		missingConsents = []string{}
	}
	return accountProfileResponse{
		ID:              user.Id,
		Email:           user.Email(),
		Verified:        user.Verified(),
		DisplayName:     user.GetString("name"),
		Phone:           user.GetString("phone"),
		City:            user.GetString("city"),
		Language:        user.GetString("language"),
		ExperienceLevel: user.GetString("experience_level"),
		AvatarURL:       util.UserAvatarURL(util.OriginOrDefault(), user),
		Created:         formatDateTimeRFC3339(user.GetDateTime("created")),
		MissingConsents: missingConsents,
	}
}

// GetProfile handles GET /account.
func (h *AccountHandler) GetProfile(e *core.RequestEvent) error {
	user, err := requireAccountUser(e)
	if err != nil {
		return err
	}
	missing, err := MissingRequiredConsents(e.App, user.Id)
	if err != nil {
		return e.InternalServerError("Failed to check required consents", err)
	}
	return e.JSON(http.StatusOK, buildAccountProfile(user, missing))
}

// PatchProfile handles PATCH /account.
func (h *AccountHandler) PatchProfile(e *core.RequestEvent) error {
	user, err := requireAccountUser(e)
	if err != nil {
		return err
	}

	var req accountPatchRequest
	if err := e.BindBody(&req); err != nil {
		return e.BadRequestError("Failed to read request data", err)
	}

	if req.Language != nil {
		lang := strings.TrimSpace(*req.Language)
		if !validAccountLanguages[lang] {
			return e.BadRequestError("Invalid language; must be 'ro', 'en', or empty", nil)
		}
		user.Set("language", lang)
	}

	if req.ExperienceLevel != nil {
		exp := strings.TrimSpace(*req.ExperienceLevel)
		if !validExperienceLevels[exp] {
			return e.BadRequestError("Invalid experience_level; must be 'beginner', 'intermediate', 'advanced', or empty", nil)
		}
		user.Set("experience_level", exp)
	}

	if req.Phone != nil {
		phone := strings.TrimSpace(*req.Phone)
		if utf8.RuneCountInString(phone) > 32 {
			return e.BadRequestError("Phone exceeds maximum length of 32 characters", nil)
		}
		user.Set("phone", phone)
	}

	if req.City != nil {
		city := strings.TrimSpace(*req.City)
		if utf8.RuneCountInString(city) > 80 {
			return e.BadRequestError("City exceeds maximum length of 80 characters", nil)
		}
		user.Set("city", city)
	}

	if req.DisplayName != nil {
		name := strings.TrimSpace(*req.DisplayName)
		if utf8.RuneCountInString(name) > 80 {
			return e.BadRequestError("Display name exceeds maximum length of 80 characters", nil)
		}
		user.Set("name", name)
	}

	if err := e.App.Save(user); err != nil {
		return saveErrorResponse(e, "Failed to save profile", err)
	}

	missing, err := MissingRequiredConsents(e.App, user.Id)
	if err != nil {
		return e.InternalServerError("Failed to check required consents", err)
	}
	return e.JSON(http.StatusOK, buildAccountProfile(user, missing))
}

func buildEmergencyResponse(rec *core.Record) emergencyContactResponse {
	return emergencyContactResponse{
		Name:         rec.GetString("name"),
		Phone:        rec.GetString("phone"),
		Relation:     rec.GetString("relation"),
		MedicalNotes: rec.GetString("medical_notes"),
	}
}

// GetEmergency handles GET /account/emergency.
func (h *AccountHandler) GetEmergency(e *core.RequestEvent) error {
	user, err := requireAccountUser(e)
	if err != nil {
		return err
	}

	rec, err := e.App.FindFirstRecordByData("emergency_contacts", "user", user.Id)
	if err != nil {
		if errors.Is(err, sql.ErrNoRows) {
			return e.NotFoundError("Emergency contact not found", nil)
		}
		return e.InternalServerError("Failed to load emergency contact", err)
	}

	return e.JSON(http.StatusOK, buildEmergencyResponse(rec))
}

// PutEmergency handles PUT /account/emergency.
func (h *AccountHandler) PutEmergency(e *core.RequestEvent) error {
	user, err := requireAccountUser(e)
	if err != nil {
		return err
	}

	var req emergencyContactRequest
	if err := e.BindBody(&req); err != nil {
		return e.BadRequestError("Failed to read request data", err)
	}

	name := strings.TrimSpace(req.Name)
	phone := strings.TrimSpace(req.Phone)
	relation := strings.TrimSpace(req.Relation)
	medicalNotes := strings.TrimSpace(req.MedicalNotes)

	if name == "" {
		return e.BadRequestError("Contact name is required", nil)
	}
	if phone == "" {
		return e.BadRequestError("Contact phone is required", nil)
	}
	if utf8.RuneCountInString(name) > 80 {
		return e.BadRequestError("Contact name exceeds maximum length of 80 characters", nil)
	}
	if utf8.RuneCountInString(phone) > 32 {
		return e.BadRequestError("Contact phone exceeds maximum length of 32 characters", nil)
	}
	if utf8.RuneCountInString(relation) > 40 {
		return e.BadRequestError("Relation exceeds maximum length of 40 characters", nil)
	}
	if utf8.RuneCountInString(medicalNotes) > 1000 {
		return e.BadRequestError("Medical notes exceed maximum length of 1000 characters", nil)
	}

	if medicalNotes != "" {
		_, err := e.App.FindFirstRecordByFilter(
			"consents",
			"user = {:uid} && document = {:doc}",
			dbx.Params{"uid": user.Id, "doc": consentDocEmergency},
		)
		if err != nil {
			if errors.Is(err, sql.ErrNoRows) {
				return errorCode(e, http.StatusConflict, "consent_required")
			}
			return e.InternalServerError("Failed to verify emergency_data consent", err)
		}
	}

	var rec *core.Record
	if err := e.App.RunInTransaction(func(txApp core.App) error {
		existing, findErr := txApp.FindFirstRecordByData("emergency_contacts", "user", user.Id)
		if findErr != nil {
			if !errors.Is(findErr, sql.ErrNoRows) {
				return findErr
			}
			coll, colErr := txApp.FindCollectionByNameOrId("emergency_contacts")
			if colErr != nil {
				return colErr
			}
			existing = core.NewRecord(coll)
			existing.Set("user", user.Id)
		}

		existing.Set("name", name)
		existing.Set("phone", phone)
		existing.Set("relation", relation)
		existing.Set("medical_notes", medicalNotes)

		if err := txApp.Save(existing); err != nil {
			return err
		}
		rec = existing
		return nil
	}); err != nil {
		return saveErrorResponse(e, "Failed to save emergency contact", err)
	}

	return e.JSON(http.StatusOK, buildEmergencyResponse(rec))
}

func loadUserConsents(app core.App, userID string) ([]consentResponse, error) {
	records, err := app.FindRecordsByFilter(
		"consents",
		"user = {:uid}",
		"accepted_at",
		-1,
		0,
		dbx.Params{"uid": userID},
	)
	if err != nil {
		return nil, err
	}
	out := make([]consentResponse, 0, len(records))
	for _, r := range records {
		out = append(out, consentResponse{
			Document:   r.GetString("document"),
			Version:    r.GetString("version"),
			AcceptedAt: formatDateTimeRFC3339(r.GetDateTime("accepted_at")),
		})
	}
	return out, nil
}

// GetConsents handles GET /account/consents.
func (h *AccountHandler) GetConsents(e *core.RequestEvent) error {
	user, err := requireAccountUser(e)
	if err != nil {
		return err
	}

	consents, err := loadUserConsents(e.App, user.Id)
	if err != nil {
		return e.InternalServerError("Failed to load consents", err)
	}

	return e.JSON(http.StatusOK, consents)
}

// PostConsent handles POST /account/consents.
func (h *AccountHandler) PostConsent(e *core.RequestEvent) error {
	user, err := requireAccountUser(e)
	if err != nil {
		return err
	}

	var req consentRequest
	if err := e.BindBody(&req); err != nil {
		return e.BadRequestError("Failed to read request data", err)
	}

	doc := strings.TrimSpace(req.Document)
	version := strings.TrimSpace(req.Version)

	if !slices.Contains(requiredLegalDocs, doc) && doc != consentDocEmergency {
		return e.BadRequestError("Invalid document; must be 'privacy', 'terms', or 'emergency_data'", nil)
	}
	if version == "" || utf8.RuneCountInString(version) > 32 {
		return e.BadRequestError("Version is required and must be at most 32 characters", nil)
	}

	if slices.Contains(requiredLegalDocs, doc) {
		legalDoc, err := findLegalDocument(e.App, doc)
		if err != nil {
			if errors.Is(err, sql.ErrNoRows) {
				return e.BadRequestError("Legal document not found", nil)
			}
			return e.InternalServerError("Failed to load legal document", err)
		}
		currentVersion := strings.TrimSpace(legalDoc.GetString("version"))
		if version != currentVersion {
			return errorCode(e, http.StatusConflict, "version_mismatch", "expected_version", currentVersion)
		}
	}

	coll, err := e.App.FindCollectionByNameOrId("consents")
	if err != nil {
		return e.InternalServerError("consents collection missing", err)
	}
	rec := core.NewRecord(coll)
	rec.Set("user", user.Id)
	rec.Set("document", doc)
	rec.Set("version", version)

	if err := e.App.Save(rec); err != nil {
		return saveErrorResponse(e, "Failed to record consent", err)
	}

	return e.JSON(http.StatusCreated, consentResponse{
		Document:   rec.GetString("document"),
		Version:    rec.GetString("version"),
		AcceptedAt: formatDateTimeRFC3339(rec.GetDateTime("accepted_at")),
	})
}

func findUserActors(app core.App, userID string) ([]*core.Record, error) {
	return app.FindRecordsByFilter(
		"activitypub_actors",
		"user = {:uid}",
		"",
		-1,
		0,
		dbx.Params{"uid": userID},
	)
}

func writeZipJSON(zw *zip.Writer, name string, payload any) error {
	w, err := zw.Create(name)
	if err != nil {
		return err
	}
	b, err := json.MarshalIndent(payload, "", "  ")
	if err != nil {
		return err
	}
	_, err = w.Write(b)
	return err
}

func actorIDValues(actors []*core.Record) []any {
	vals := make([]any, 0, len(actors))
	for _, actor := range actors {
		vals = append(vals, actor.Id)
	}
	return vals
}

func loadActorOwnedRecords(app core.App, collectionName string, actors []*core.Record) ([]*core.Record, error) {
	if len(actors) == 0 {
		return nil, nil
	}
	var out []*core.Record
	err := app.RecordQuery(collectionName).
		AndWhere(dbx.In("author", actorIDValues(actors)...)).
		OrderBy("created ASC", "id ASC").
		All(&out)
	if err != nil {
		return nil, err
	}
	return out, nil
}

func publicExportRecords(recs []*core.Record) []map[string]any {
	out := make([]map[string]any, 0, len(recs))
	for _, r := range recs {
		out = append(out, r.PublicExport())
	}
	return out
}

// ExportData handles GET /account/export and streams a GDPR zip archive.
func (h *AccountHandler) ExportData(e *core.RequestEvent) error {
	user, err := requireAccountUser(e)
	if err != nil {
		return err
	}

	missing, err := MissingRequiredConsents(e.App, user.Id)
	if err != nil {
		return e.InternalServerError("Failed to check required consents", err)
	}
	profile := buildAccountProfile(user, missing)

	var emergency *emergencyContactResponse
	if rec, err := e.App.FindFirstRecordByData("emergency_contacts", "user", user.Id); err == nil && rec != nil {
		resp := buildEmergencyResponse(rec)
		emergency = &resp
	} else if err != nil && !errors.Is(err, sql.ErrNoRows) {
		return e.InternalServerError("Failed to load emergency contact", err)
	}

	consents, err := loadUserConsents(e.App, user.Id)
	if err != nil {
		return e.InternalServerError("Failed to load consents", err)
	}

	actors, err := findUserActors(e.App, user.Id)
	if err != nil {
		return e.InternalServerError("Failed to load user actor", err)
	}

	trailRecords, err := loadActorOwnedRecords(e.App, "trails", actors)
	if err != nil {
		return e.InternalServerError("Failed to load user trails", err)
	}
	summitLogRecords, err := loadActorOwnedRecords(e.App, "summit_logs", actors)
	if err != nil {
		return e.InternalServerError("Failed to load user summit logs", err)
	}
	listRecords, err := loadActorOwnedRecords(e.App, "lists", actors)
	if err != nil {
		return e.InternalServerError("Failed to load user lists", err)
	}
	commentRecords, err := loadActorOwnedRecords(e.App, "comments", actors)
	if err != nil {
		return e.InternalServerError("Failed to load user comments", err)
	}

	trailsJSON := publicExportRecords(trailRecords)
	summitLogsJSON := publicExportRecords(summitLogRecords)
	listsJSON := publicExportRecords(listRecords)
	commentsJSON := publicExportRecords(commentRecords)

	fsys, err := e.App.NewFilesystem()
	if err != nil {
		return e.InternalServerError("Failed to open filesystem", err)
	}
	defer fsys.Close()

	e.Response.Header().Set("Content-Type", "application/zip")
	e.Response.Header().Set("Content-Disposition", `attachment; filename="trasee-romania-date.zip"`)
	e.Response.Header().Set("Cache-Control", "no-store")
	e.Response.WriteHeader(http.StatusOK)

	zw := zip.NewWriter(e.Response)
	logAndCloseZip := func(stage string, streamErr error) error {
		e.App.Logger().Error("account export zip stream error", "user", user.Id, "stage", stage, "error", streamErr)
		_ = zw.Close()
		return nil
	}

	if err := writeZipJSON(zw, "profile.json", profile); err != nil {
		return logAndCloseZip("profile.json", err)
	}
	if err := writeZipJSON(zw, "emergency.json", emergency); err != nil {
		return logAndCloseZip("emergency.json", err)
	}
	if err := writeZipJSON(zw, "consents.json", consents); err != nil {
		return logAndCloseZip("consents.json", err)
	}
	if err := writeZipJSON(zw, "trails.json", trailsJSON); err != nil {
		return logAndCloseZip("trails.json", err)
	}
	if err := writeZipJSON(zw, "summit_logs.json", summitLogsJSON); err != nil {
		return logAndCloseZip("summit_logs.json", err)
	}
	if err := writeZipJSON(zw, "lists.json", listsJSON); err != nil {
		return logAndCloseZip("lists.json", err)
	}
	if err := writeZipJSON(zw, "comments.json", commentsJSON); err != nil {
		return logAndCloseZip("comments.json", err)
	}

	writeRecordGPX := func(rec *core.Record, zipDir string) error {
		gpxName := strings.TrimSpace(rec.GetString("gpx"))
		if gpxName == "" {
			return nil
		}
		key := rec.BaseFilesPath() + "/" + gpxName
		rc, err := fsys.GetReader(key)
		if err != nil {
			e.App.Logger().Warn("skipping missing GPX file during account export", "collection", rec.Collection().Name, "record", rec.Id, "key", key, "error", err)
			return nil
		}
		defer rc.Close()
		entry, err := zw.Create(fmt.Sprintf("%s/%s.gpx", zipDir, rec.Id))
		if err != nil {
			return err
		}
		_, err = io.Copy(entry, rc)
		return err
	}

	for _, tr := range trailRecords {
		if err := writeRecordGPX(tr, "gpx"); err != nil {
			return logAndCloseZip("gpx", err)
		}
	}
	for _, sl := range summitLogRecords {
		if err := writeRecordGPX(sl, "summit_logs_gpx"); err != nil {
			return logAndCloseZip("summit_logs_gpx", err)
		}
	}

	if err := zw.Close(); err != nil {
		e.App.Logger().Error("account export zip close error", "user", user.Id, "error", err)
	}
	return nil
}

func deleteMatchingRecords(txApp core.App, collectionName, filter string, params dbx.Params) error {
	records, err := txApp.FindRecordsByFilter(collectionName, filter, "", -1, 0, params)
	if err != nil {
		return err
	}
	for _, rec := range records {
		if err := txApp.Delete(rec); err != nil && !errors.Is(err, sql.ErrNoRows) {
			return err
		}
	}
	return nil
}

// DeleteAccount handles POST /account/delete.
func (h *AccountHandler) DeleteAccount(e *core.RequestEvent) error {
	user, err := requireAccountUser(e)
	if err != nil {
		return err
	}

	var req accountDeleteRequest
	if err := e.BindBody(&req); err != nil {
		return e.BadRequestError("Failed to read request data", err)
	}

	if !h.DeleteLimiter.allow(user.Id) {
		return errorCode(e, http.StatusTooManyRequests, "rate_limit_exceeded")
	}

	if user.GetBool("password_set") {
		if req.Password == "" || !user.ValidatePassword(req.Password) {
			return errorCode(e, http.StatusBadRequest, "invalid_password")
		}
	} else {
		lastStrong := user.GetDateTime("last_strong_auth_at")
		now := h.now()
		if lastStrong.IsZero() || lastStrong.Time().After(now.Add(time.Minute)) || now.Sub(lastStrong.Time()) >= deleteReauthMaxAge {
			return errorCode(e, http.StatusForbidden, "reauth_required")
		}
	}

	var filePrefixesToClean []string

	if err := e.App.RunInTransaction(func(txApp core.App) error {
		filePrefixesToClean = filePrefixesToClean[:0]

		actors, err := findUserActors(txApp, user.Id)
		if err != nil {
			return err
		}

		// Collect storage prefixes for owned records that store files via id-only
		// queries so we can clean them up deterministically after commit without
		// hydrating full records.
		actorVals := actorIDValues(actors)
		if len(actorVals) > 0 {
			for _, colName := range []string{"trails", "waypoints", "summit_logs"} {
				col, colErr := txApp.FindCachedCollectionByNameOrId(colName)
				if colErr != nil {
					return colErr
				}
				var ids []string
				if err := txApp.DB().
					Select("id").
					From(col.Name).
					Where(dbx.In("author", actorVals...)).
					Column(&ids); err != nil {
					return err
				}
				basePrefix := strings.TrimRight(col.BaseFilesPath(), "/")
				for _, id := range ids {
					if id != "" {
						filePrefixesToClean = append(filePrefixesToClean, basePrefix+"/"+id+"/")
					}
				}
			}
		}
		if base := strings.TrimRight(user.BaseFilesPath(), "/"); base != "" {
			filePrefixesToClean = append(filePrefixesToClean, base+"/")
		}

		// Delete actors FIRST so actor-delete hooks collect federation recipients
		// while relations/activities still exist, and PocketBase cascades all
		// actor-owned collections (follows, comments, summit_logs, trail_like,
		// trails, lists, etc.) and schedules post-commit file cleanup.
		// Note: the outgoing ActivityPub federation Delete activity keeps the
		// actor IRI by design so remote instances can identify and purge the actor.
		for _, actor := range actors {
			if err := txApp.Delete(actor); err != nil && !errors.Is(err, sql.ErrNoRows) {
				return fmt.Errorf("delete actor %s: %w", actor.Id, err)
			}
		}

		if len(actorVals) > 0 {
			var reports []*core.Record
			if err := txApp.RecordQuery("trail_reports").
				AndWhere(dbx.In("author_actor", actorVals...)).
				All(&reports); err != nil {
				return fmt.Errorf("load trail_reports for user %s: %w", user.Id, err)
			}
			for _, rep := range reports {
				if err := deleteMatchingRecords(
					txApp,
					"trail_report_votes",
					"report_id = {:rid}",
					dbx.Params{"rid": rep.Id},
				); err != nil {
					return fmt.Errorf("delete trail_report_votes for report %s: %w", rep.Id, err)
				}
				if err := txApp.Delete(rep); err != nil && !errors.Is(err, sql.ErrNoRows) {
					return fmt.Errorf("delete trail_report %s: %w", rep.Id, err)
				}
			}
		}

		userParams := dbx.Params{"uid": user.Id}
		for _, colName := range []string{"emergency_contacts", "consents"} {
			if err := deleteMatchingRecords(txApp, colName, "user = {:uid}", userParams); err != nil {
				return fmt.Errorf("delete %s for user %s: %w", colName, user.Id, err)
			}
		}

		txUser, err := txApp.FindRecordById("users", user.Id)
		if err != nil {
			if errors.Is(err, sql.ErrNoRows) {
				return nil
			}
			return err
		}
		return txApp.Delete(txUser)
	}); err != nil {
		e.App.Logger().Error("failed to delete account", "user", user.Id, "error", err)
		return e.InternalServerError("Failed to delete account", err)
	}

	if len(filePrefixesToClean) > 0 {
		if fsys, fsErr := e.App.NewFilesystem(); fsErr != nil {
			e.App.Logger().Warn("failed to open filesystem for post-delete cleanup", "user", user.Id, "error", fsErr)
		} else {
			for _, prefix := range filePrefixesToClean {
				if errs := fsys.DeletePrefix(prefix); len(errs) > 0 {
					e.App.Logger().Warn("post-delete file cleanup reported errors", "user", user.Id, "prefix", prefix, "error", errors.Join(errs...))
				}
			}
			_ = fsys.Close()
		}
	}

	return e.JSON(http.StatusAccepted, map[string]string{
		"status": "deleted",
	})
}
