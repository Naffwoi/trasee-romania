package routes

import (
	"database/sql"
	"errors"
	"html"
	"io"
	"math"
	"net/http"
	"strconv"
	"strings"
	"sync"
	"time"

	"github.com/microcosm-cc/bluemonday"
	"github.com/pocketbase/dbx"
	"github.com/pocketbase/pocketbase/core"
	"github.com/pocketbase/pocketbase/tools/filesystem"
	"github.com/pocketbase/pocketbase/tools/types"

	"pocketbase/internal/apierr"
	"pocketbase/services/env"
	"pocketbase/services/live"
	"pocketbase/util"
)

const (
	presenceWindow     = 30 * time.Minute
	reportDedupMeters  = 40.0
	unsetAlongTrackVal = -1.0
)

type reportCategoryMeta struct {
	Kind        string
	IsPermanent bool
	TTL         time.Duration
}

var reportCategories = map[string]reportCategoryMeta{
	// Temporary Waze alerts (isPermanent: false)
	"bear":                {Kind: "hazard", IsPermanent: false, TTL: 3 * time.Hour},
	"deer":                {Kind: "wildlife_good", IsPermanent: false, TTL: 3 * time.Hour},
	"shepherd_dogs":       {Kind: "hazard", IsPermanent: false, TTL: 24 * time.Hour},
	"ice_mud":             {Kind: "hazard", IsPermanent: false, TTL: 48 * time.Hour},
	"snow":                {Kind: "hazard", IsPermanent: false, TTL: 72 * time.Hour},
	"fallen_tree_terrain": {Kind: "hazard", IsPermanent: false, TTL: 14 * 24 * time.Hour},
	// Permanent landmarks (isPermanent: true, expiresAt: null)
	"spring":    {Kind: "landmark_permanent", IsPermanent: true, TTL: 0},
	"viewpoint": {Kind: "landmark_permanent", IsPermanent: true, TTL: 0},
	"shelter":   {Kind: "landmark_permanent", IsPermanent: true, TTL: 0},
}

var allowedReportVotes = map[string]bool{
	"confirm":      true,
	"dismiss":      true,
	"seasonal_ok":  true,
	"seasonal_dry": true,
	"spam":         true,
}

var allowedSosReasons = map[string]bool{
	"lost":       true,
	"injury":     true,
	"exhaustion": true,
	"other":      true,
}

var allowedSosStatuses = map[string]bool{
	"active":    true,
	"resolved":  true,
	"cancelled": true,
}

var strictTextPolicy = bluemonday.StrictPolicy()

// TrailReportDto is the exact camelCase wire representation of a trail report
// or permanent landmark.
type TrailReportDto struct {
	ID              string   `json:"id"`
	TrailID         string   `json:"trailId"`
	Category        string   `json:"category"`
	Kind            string   `json:"kind"`
	IsPermanent     bool     `json:"isPermanent"`
	ConditionStatus string   `json:"conditionStatus"`
	Note            string   `json:"note"`
	Lat             float64  `json:"lat"`
	Lon             float64  `json:"lon"`
	Ele             float64  `json:"ele"`
	AlongTrackM     *float64 `json:"alongTrackM"`
	PhotoUrl        *string  `json:"photoUrl"`
	PhotoThumbUrl   *string  `json:"photoThumbUrl"`
	PhotoVerified   bool     `json:"photoVerified"`
	ConfirmCount    int      `json:"confirmCount"`
	DismissCount    int      `json:"dismissCount"`
	CreatedAt       string   `json:"createdAt"`
	LastConfirmedAt string   `json:"lastConfirmedAt"`
	ExpiresAt       *string  `json:"expiresAt"`
}

// SosAlertDto is the exact camelCase wire representation of an SOS alert.
type SosAlertDto struct {
	ID               string   `json:"id"`
	ClientSosID      string   `json:"clientSosId,omitempty"`
	TrailID          string   `json:"trailId"`
	Status           string   `json:"status"`
	Reason           string   `json:"reason"`
	Message          string   `json:"message"`
	RequesterName    string   `json:"requesterName"`
	Lat              float64  `json:"lat"`
	Lon              float64  `json:"lon"`
	Ele              float64  `json:"ele"`
	ResponderCount   int      `json:"responderCount"`
	NearestEtaSec    *int     `json:"nearestEtaSec"`
	NearestDistanceM *float64 `json:"nearestDistanceM"`
	IsMine           bool     `json:"isMine"`
	AmResponding     bool     `json:"amResponding"`
	CreatedAt        string   `json:"createdAt"`
	// ExpiresAt is legacy: SOS alerts never expire, so it is null for new alerts.
	ExpiresAt *string `json:"expiresAt"`
	// LastSeenAt (RFC3339) is the last live proof of the owner (position or claim).
	LastSeenAt string `json:"lastSeenAt"`
}

// PushTargetDto represents a nearby Web Push subscription returned to the
// internal SvelteKit VAPID dispatcher on POST /live/sos.
type PushTargetDto struct {
	Endpoint  string  `json:"endpoint"`
	P256dh    string  `json:"p256dh"`
	Auth      string  `json:"auth"`
	DistanceM float64 `json:"distanceM"`
}

// TrailLiveHandler groups the internal `/live/*` endpoints with an injectable
// SSE hub and clock for deterministic unit tests.
type TrailLiveHandler struct {
	Hub           *live.TrailLiveHub
	Store         *live.LiveMemoryStore
	Now           func() time.Time
	RateLimiters  *live.LiveRateLimiterSet
	Vapid         *live.VapidDispatcher
	ActorCache    *ActorIDCache
	EnvService    *env.EnvironmentService
	StreetService *env.StreetPreviewService
	Ancpi         *AncpiProxyHandler
	vapidOnce     sync.Once

	// sosPreTxHook is a test-only seam invoked after SOS handlers read the alert
	// and before their write transaction, to simulate a concurrent commit.
	sosPreTxHook func(app core.App)
}

// NewTrailLiveHandler creates a handler backed by hub (or live.DefaultHub() if nil).
func NewTrailLiveHandler(hub *live.TrailLiveHub) *TrailLiveHandler {
	if hub == nil {
		hub = live.DefaultHub()
	}
	return &TrailLiveHandler{
		Hub:          hub,
		Store:        storeForHub(hub),
		Now:          func() time.Time { return time.Now().UTC() },
		RateLimiters: live.NewDefaultLiveRateLimiterSet(),
		ActorCache:   defaultActorIDCache,
	}
}

func (h *TrailLiveHandler) rateLimiters() *live.LiveRateLimiterSet {
	if h != nil && h.RateLimiters != nil {
		return h.RateLimiters
	}
	return live.NewDefaultLiveRateLimiterSet()
}

func (h *TrailLiveHandler) vapidDispatcher(app core.App) *live.VapidDispatcher {
	if h.Vapid != nil {
		return h.Vapid
	}
	h.vapidOnce.Do(func() {
		if h.Vapid == nil {
			h.Vapid = live.NewVapidDispatcher(app.DataDir(), nil)
		}
	})
	return h.Vapid
}

func (h *TrailLiveHandler) nowUTC() time.Time {
	if h != nil && h.Now != nil {
		return h.Now().UTC()
	}
	return time.Now().UTC()
}

func (h *TrailLiveHandler) liveHub() *live.TrailLiveHub {
	if h != nil && h.Hub != nil {
		return h.Hub
	}
	return live.DefaultHub()
}

func (h *TrailLiveHandler) memoryStore() *live.LiveMemoryStore {
	if h != nil && h.Store != nil {
		return h.Store
	}
	return storeForHub(h.liveHub())
}

func (h *TrailLiveHandler) readyStore(app core.App) *live.LiveMemoryStore {
	st := h.memoryStore()
	_ = HydrateLiveMemoryStore(app, st)
	return st
}

// RegisterTrailLiveRoutes wires both internal `/live/*` and direct public `/api/v1/live/*` routes on se.Router.
func RegisterTrailLiveRoutes(se *core.ServeEvent, hub *live.TrailLiveHub) {
	handler := NewTrailLiveHandler(hub)
	handler.registerSosAdminSyncHook(se.App)
	registerTrailLiveRouterGroups(se.Router, handler)
}

func verifyLiveInternalSecret(e *core.RequestEvent) error {
	if isTrustedPublicLiveRequest(e.Request) {
		return nil
	}
	if err := util.VerifyInternalProxySecret(e.Request); err != nil {
		if errors.Is(err, util.ErrProxySecretNotConfigured) {
			return e.UnauthorizedError("POCKETBASE_PROXY_SECRET not configured", nil)
		}
		return e.UnauthorizedError("Invalid internal secret", nil)
	}
	return nil
}

// RequireLiveInternalProxy enforces X-Internal-Secret on the /live router group.
func RequireLiveInternalProxy(e *core.RequestEvent) error {
	if err := verifyLiveInternalSecret(e); err != nil {
		return err
	}
	return e.Next()
}

func readDeviceHash(r *http.Request, allowQuery bool) string {
	val := strings.TrimSpace(r.Header.Get("X-Device-Hash"))
	if val == "" && allowQuery && !isTrustedPublicLiveRequest(r) {
		val = strings.TrimSpace(r.URL.Query().Get("deviceHash"))
	}
	return val
}

func requireDeviceHash(e *core.RequestEvent) (string, error) {
	hash := readDeviceHash(e.Request, false)
	if hash == "" {
		return "", e.BadRequestError("Missing X-Device-Hash header", nil)
	}
	return hash, nil
}

func toPBDateTime(t time.Time) types.DateTime {
	dt, _ := types.ParseDateTime(t.UTC())
	return dt
}

func validateLatLon(lat, lon *float64) error {
	if lat == nil || lon == nil {
		return errors.New("lat and lon are required")
	}
	if math.IsNaN(*lat) || math.IsInf(*lat, 0) || *lat < -90 || *lat > 90 {
		return errors.New("invalid latitude")
	}
	if math.IsNaN(*lon) || math.IsInf(*lon, 0) || *lon < -180 || *lon > 180 {
		return errors.New("invalid longitude")
	}
	return nil
}

func sanitizePlainText(raw string, maxRunes int) string {
	stripped := html.UnescapeString(strictTextPolicy.Sanitize(raw))
	// Strip any residual angle brackets after entity unescaping so plain text
	// can never smuggle markup.
	stripped = strings.ReplaceAll(stripped, "<", "")
	stripped = strings.ReplaceAll(stripped, ">", "")
	stripped = strings.TrimSpace(stripped)
	if maxRunes <= 0 {
		return stripped
	}
	runes := []rune(stripped)
	if len(runes) > maxRunes {
		return strings.TrimSpace(string(runes[:maxRunes]))
	}
	return stripped
}

func reportPhotoURLs(recordID, photoFile string) (*string, *string) {
	cleaned := strings.TrimSpace(photoFile)
	if cleaned == "" || recordID == "" {
		return nil, nil
	}
	full := "/api/v1/files/trail_reports/" + recordID + "/" + cleaned + "?thumb=600x0"
	thumb := "/api/v1/files/trail_reports/" + recordID + "/" + cleaned + "?thumb=300x300"
	return &full, &thumb
}

func toTrailReportDto(rec *core.Record) TrailReportDto {
	createdDT := rec.GetDateTime("created")
	createdStr := ""
	if !createdDT.IsZero() {
		createdStr = createdDT.Time().UTC().Format(time.RFC3339)
	} else {
		createdStr = time.Now().UTC().Format(time.RFC3339)
	}

	lastConfDT := rec.GetDateTime("last_confirmed_at")
	lastConfStr := createdStr
	if !lastConfDT.IsZero() {
		lastConfStr = lastConfDT.Time().UTC().Format(time.RFC3339)
	}

	isPermanent := rec.GetBool("is_permanent")
	if meta, ok := reportCategories[rec.GetString("category")]; ok && meta.IsPermanent {
		isPermanent = true
	}

	var expiresAt *string
	if !isPermanent {
		expDT := rec.GetDateTime("expires_at")
		if !expDT.IsZero() {
			s := expDT.Time().UTC().Format(time.RFC3339)
			expiresAt = &s
		}
	}

	var alongTrackPtr *float64
	alongVal := rec.GetFloat("along_track_m")
	if alongVal >= 0 {
		v := alongVal
		alongTrackPtr = &v
	}

	photoUrlPtr, photoThumbUrlPtr := reportPhotoURLs(rec.Id, rec.GetString("photo"))

	return TrailReportDto{
		ID:              rec.Id,
		TrailID:         rec.GetString("trail_id"),
		Category:        rec.GetString("category"),
		Kind:            rec.GetString("kind"),
		IsPermanent:     isPermanent,
		ConditionStatus: rec.GetString("condition_status"),
		Note:            rec.GetString("note"),
		Lat:             rec.GetFloat("lat"),
		Lon:             rec.GetFloat("lon"),
		Ele:             rec.GetFloat("ele"),
		AlongTrackM:     alongTrackPtr,
		PhotoUrl:        photoUrlPtr,
		PhotoThumbUrl:   photoThumbUrlPtr,
		PhotoVerified:   photoUrlPtr != nil && rec.GetBool("photo_verified"),
		ConfirmCount:    rec.GetInt("confirm_count"),
		DismissCount:    rec.GetInt("dismiss_count"),
		CreatedAt:       createdStr,
		LastConfirmedAt: lastConfStr,
		ExpiresAt:       expiresAt,
	}
}

func toSosAlertDto(rec *core.Record, callerDeviceHash string, respondingDevices map[string]bool) SosAlertDto {
	createdDT := rec.GetDateTime("created")
	createdStr := ""
	if !createdDT.IsZero() {
		createdStr = createdDT.Time().UTC().Format(time.RFC3339)
	} else {
		createdStr = time.Now().UTC().Format(time.RFC3339)
	}

	var expiresAt *string
	expDT := rec.GetDateTime("expires_at")
	if !expDT.IsZero() {
		s := expDT.Time().UTC().Format(time.RFC3339)
		expiresAt = &s
	}

	responderCount := rec.GetInt("responder_count")
	var nearestEtaPtr *int
	var nearestDistPtr *float64
	if responderCount > 0 {
		eta := rec.GetInt("nearest_eta_sec")
		dist := rec.GetFloat("nearest_distance_m")
		nearestEtaPtr = &eta
		nearestDistPtr = &dist
	}

	ownerHash := rec.GetString("device_hash")
	isMine := callerDeviceHash != "" && ownerHash != "" && callerDeviceHash == ownerHash
	amResponding := callerDeviceHash != "" && respondingDevices[callerDeviceHash]

	return SosAlertDto{
		ID:               rec.Id,
		ClientSosID:      rec.GetString("client_sos_id"),
		TrailID:          rec.GetString("trail_id"),
		Status:           rec.GetString("status"),
		Reason:           rec.GetString("reason"),
		Message:          rec.GetString("message"),
		RequesterName:    rec.GetString("requester_name"),
		Lat:              rec.GetFloat("lat"),
		Lon:              rec.GetFloat("lon"),
		Ele:              rec.GetFloat("ele"),
		ResponderCount:   responderCount,
		NearestEtaSec:    nearestEtaPtr,
		NearestDistanceM: nearestDistPtr,
		IsMine:           isMine,
		AmResponding:     amResponding,
		CreatedAt:        createdStr,
		ExpiresAt:        expiresAt,
		LastSeenAt:       sosRecordLastSeen(rec).Format(time.RFC3339),
	}
}

// sosRecordLastSeen returns last_seen_at, falling back to updated then created for
// rows written before the field existed.
func sosRecordLastSeen(rec *core.Record) time.Time {
	for _, f := range []string{"last_seen_at", "updated", "created"} {
		if dt := rec.GetDateTime(f); !dt.IsZero() {
			return dt.Time().UTC()
		}
	}
	return time.Now().UTC()
}

func queryLiveSnapshotFromStore(
	app core.App,
	store *live.LiveMemoryStore,
	trailID string,
	refLat, refLon float64,
	hasRefCoords bool,
	callerDeviceHash string,
	now time.Time,
) (int, []TrailReportDto, []SosAlertDto) {
	corridor, corridorCells := resolveTrailCorridorAndCellsCached(app, store, trailID, refLat, refLon, hasRefCoords, now)
	activeHikers := store.CountActiveNearbyUsersWithCells(corridor, corridorCells, callerDeviceHash, now)

	cachedReps := store.QueryVisibleReports(trailID, refLat, refLon, hasRefCoords, now)
	reports := make([]TrailReportDto, len(cachedReps))
	for i, r := range cachedReps {
		reports[i] = cachedReportToDto(r)
	}

	cachedSos, respBySos := store.QueryActiveSos(trailID, refLat, refLon, hasRefCoords, callerDeviceHash, now)
	sosAlerts := make([]SosAlertDto, len(cachedSos))
	for i, s := range cachedSos {
		sosAlerts[i] = cachedSosToDto(s, callerDeviceHash, respBySos[s.ID])
	}
	return activeHikers, reports, sosAlerts
}

func loadActiveRespondersMap(app core.App, sosID string, now time.Time) (map[string]bool, error) {
	cutoff := toPBDateTime(now.Add(-presenceWindow)).String()
	responders, err := app.FindRecordsByFilter(
		"sos_responders",
		"sos_id = {:sosId} && status = 'coming' && last_seen >= {:cutoff}",
		"",
		0,
		0,
		dbx.Params{"sosId": sosID, "cutoff": cutoff},
	)
	if err != nil {
		return map[string]bool{}, err
	}
	out := make(map[string]bool, len(responders))
	for _, r := range responders {
		if dh := r.GetString("device_hash"); dh != "" {
			out[dh] = true
		}
	}
	return out, nil
}

type heartbeatRequest struct {
	TrailID      string   `json:"trailId"`
	Lat          *float64 `json:"lat"`
	Lon          *float64 `json:"lon"`
	Ele          *float64 `json:"ele"`
	InNavigation *bool    `json:"inNavigation"`
	Stationary   *bool    `json:"stationary"`
	StateHash    string   `json:"stateHash"`
	Presence     *bool    `json:"presence"`
}

// Heartbeat handles POST /live/heartbeat entirely in RAM (0 SQLite reads/writes on hot path).
func (h *TrailLiveHandler) Heartbeat(e *core.RequestEvent) error {
	if err := verifyLiveInternalSecret(e); err != nil {
		return err
	}
	deviceHash, err := requireDeviceHash(e)
	if err != nil {
		return err
	}

	var req heartbeatRequest
	if err := e.BindBody(&req); err != nil {
		return e.BadRequestError("Invalid JSON body", err)
	}
	if err := validateLatLon(req.Lat, req.Lon); err != nil {
		return e.BadRequestError(err.Error(), nil)
	}

	now := h.nowUTC()
	store := h.readyStore(e.App)
	trailID := strings.TrimSpace(req.TrailID)
	ele := 0.0
	if req.Ele != nil && !math.IsNaN(*req.Ele) && !math.IsInf(*req.Ele, 0) {
		ele = *req.Ele
	}
	inNav := false
	if req.InNavigation != nil {
		inNav = *req.InNavigation
	}
	stationary := false
	if req.Stationary != nil {
		stationary = *req.Stationary
	}

	recordPresence := req.Presence == nil || *req.Presence
	if recordPresence {
		store.UpsertPresence(live.PresenceEntry{
			DeviceHash:   deviceHash,
			TrailID:      trailID,
			Lat:          *req.Lat,
			Lon:          *req.Lon,
			Ele:          ele,
			InNavigation: inNav,
			Stationary:   stationary,
			LastSeen:     now,
		})
		store.TouchPushLocation(deviceHash, *req.Lat, *req.Lon, trailID)
		h.liveHub().UpdateSubscriberLocation(deviceHash, *req.Lat, *req.Lon, trailID)
	} else {
		// presence:false means "do not count me": drop any exact presence this
		// device recorded earlier (same as the DELETE /live/heartbeat path).
		store.DeletePresence(deviceHash)
	}

	activeHikers, reports, sosAlerts := queryLiveSnapshotFromStore(e.App, store, trailID, *req.Lat, *req.Lon, true, deviceHash, now)
	stateHash := computeLiveStateHash(reports, sosAlerts)

	if reqHash := strings.TrimSpace(req.StateHash); reqHash != "" && strings.EqualFold(reqHash, stateHash) {
		return e.JSON(http.StatusOK, map[string]any{
			"activeHikers30m": activeHikers,
			"stateHash":       stateHash,
			"unchanged":       true,
		})
	}

	return e.JSON(http.StatusOK, map[string]any{
		"activeHikers30m": activeHikers,
		"stateHash":       stateHash,
		"reports":         reports,
		"sosAlerts":       sosAlerts,
	})
}

// ClearHeartbeat handles DELETE /live/heartbeat when a client closes or backgrounds
// the app so its active presence disappears immediately.
func (h *TrailLiveHandler) ClearHeartbeat(e *core.RequestEvent) error {
	if err := verifyLiveInternalSecret(e); err != nil {
		return err
	}
	deviceHash, err := requireDeviceHash(e)
	if err != nil {
		return err
	}
	h.readyStore(e.App).DeletePresence(deviceHash)
	return e.JSON(http.StatusOK, map[string]any{"ok": true})
}

// TrailSummary handles GET /live/trail/{id}/summary.
func (h *TrailLiveHandler) TrailSummary(e *core.RequestEvent) error {
	if err := verifyLiveInternalSecret(e); err != nil {
		return err
	}
	trailID := strings.TrimSpace(e.Request.PathValue("id"))
	if trailID == "" {
		return e.BadRequestError("Missing trail id", nil)
	}
	callerDeviceHash := readDeviceHash(e.Request, false)
	now := h.nowUTC()

	var refLat, refLon float64
	hasRefCoords := false
	q := e.Request.URL.Query()
	latRaw := strings.TrimSpace(q.Get("lat"))
	lonRaw := strings.TrimSpace(q.Get("lon"))
	if latRaw != "" && lonRaw != "" {
		parsedLat, errLat := strconv.ParseFloat(latRaw, 64)
		parsedLon, errLon := strconv.ParseFloat(lonRaw, 64)
		if errLat == nil && errLon == nil && validateLatLon(&parsedLat, &parsedLon) == nil {
			refLat = parsedLat
			refLon = parsedLon
			hasRefCoords = true
		}
	}

	store := h.readyStore(e.App)
	activeHikers, reports, sosAlerts := queryLiveSnapshotFromStore(e.App, store, trailID, refLat, refLon, hasRefCoords, callerDeviceHash, now)
	stateHash := computeLiveStateHash(reports, sosAlerts)
	if reqHash := strings.TrimSpace(q.Get("stateHash")); reqHash != "" && strings.EqualFold(reqHash, stateHash) {
		return e.JSON(http.StatusOK, map[string]any{
			"trailId":         trailID,
			"activeHikers30m": activeHikers,
			"stateHash":       stateHash,
			"unchanged":       true,
		})
	}

	envHazards := QueryActiveEnvHazards(e.App, trailID, refLat, refLon, hasRefCoords, 5000.0, now)
	resp := map[string]any{
		"trailId":         trailID,
		"activeHikers30m": activeHikers,
		"stateHash":       stateHash,
		"reports":         reports,
		"sosAlerts":       sosAlerts,
		"envHazards":      envHazards,
	}
	if hourlyCrowd := store.HourlyCrowdAverage(trailID, now); live.HasHourlyCrowdSignal(hourlyCrowd) {
		resp["hourlyCrowd"] = hourlyCrowd
	}
	return e.JSON(http.StatusOK, resp)
}

// TrailCrowdHourly handles GET /live/trail/{id}/crowd and GET /api/v1/live/trail/{id}/crowd.
// Returns anonymized 14-day rolling hourly crowd averages with a strict privacy floor (< 3 -> 0).
func (h *TrailLiveHandler) TrailCrowdHourly(e *core.RequestEvent) error {
	if err := verifyLiveInternalSecret(e); err != nil {
		return err
	}
	trailID := strings.TrimSpace(e.Request.PathValue("id"))
	if trailID == "" {
		return e.BadRequestError("Missing trail id", nil)
	}
	now := h.nowUTC()
	store := h.readyStore(e.App)
	hours := store.HourlyCrowdAverage(trailID, now)
	return e.JSON(http.StatusOK, map[string]any{
		"trailId":         trailID,
		"windowDays":      live.HourlyCrowdWindowDays,
		"minDevicesFloor": live.HourlyCrowdMinDevices,
		"hours":           hours,
	})
}

type createReportRequest struct {
	TrailID       string   `json:"trailId"`
	Category      string   `json:"category"`
	Note          string   `json:"note"`
	Lat           *float64 `json:"lat"`
	Lon           *float64 `json:"lon"`
	Ele           *float64 `json:"ele"`
	AlongTrackM   *float64 `json:"alongTrackM"`
	PhotoVerified bool     `json:"photoVerified"`
}

func parseCreateReportPayload(w http.ResponseWriter, r *http.Request, bindJSON func(any) error) (createReportRequest, *filesystem.File, error) {
	ct := strings.ToLower(r.Header.Get("Content-Type"))
	if strings.HasPrefix(ct, "multipart/form-data") {
		if w != nil && r.Body != nil {
			r.Body = http.MaxBytesReader(w, r.Body, util.MaxReportPhotoBytes+256*1024)
		}
		if err := r.ParseMultipartForm(util.MaxReportPhotoBytes + 64*1024); err != nil {
			var maxErr *http.MaxBytesError
			if errors.As(err, &maxErr) {
				return createReportRequest{}, nil, util.ErrPhotoTooLarge
			}
			return createReportRequest{}, nil, errors.New("invalid multipart form")
		}
		parseOptFloat := func(key string) (*float64, error) {
			raw := strings.TrimSpace(r.FormValue(key))
			if raw == "" {
				return nil, nil
			}
			v, err := strconv.ParseFloat(raw, 64)
			if err != nil {
				return nil, err
			}
			return &v, nil
		}
		latPtr, errLat := parseOptFloat("lat")
		lonPtr, errLon := parseOptFloat("lon")
		if errLat != nil || errLon != nil {
			return createReportRequest{}, nil, errors.New("invalid coordinates")
		}
		elePtr, _ := parseOptFloat("ele")
		alongPtr, _ := parseOptFloat("alongTrackM")
		pvRaw := strings.ToLower(strings.TrimSpace(r.FormValue("photoVerified")))
		req := createReportRequest{
			TrailID:       r.FormValue("trailId"),
			Category:      r.FormValue("category"),
			Note:          r.FormValue("note"),
			Lat:           latPtr,
			Lon:           lonPtr,
			Ele:           elePtr,
			AlongTrackM:   alongPtr,
			PhotoVerified: pvRaw == "true" || pvRaw == "1",
		}

		var uploadedFile *filesystem.File
		f, _, fErr := r.FormFile("photo")
		if fErr == nil && f != nil {
			defer f.Close()
			limited := io.LimitReader(f, util.MaxReportPhotoBytes+1)
			rawBytes, rErr := io.ReadAll(limited)
			if rErr != nil {
				return createReportRequest{}, nil, errors.New("failed reading photo")
			}
			cleanBytes, ext, _, sErr := util.StripImageMetadata(rawBytes)
			if sErr != nil {
				return createReportRequest{}, nil, sErr
			}
			pbFile, nErr := filesystem.NewFileFromBytes(cleanBytes, "report"+ext)
			if nErr != nil {
				return createReportRequest{}, nil, nErr
			}
			uploadedFile = pbFile
		}
		return req, uploadedFile, nil
	}

	var req createReportRequest
	if err := bindJSON(&req); err != nil {
		return createReportRequest{}, nil, errors.New("Invalid JSON body")
	}
	return req, nil, nil
}

// CreateReport handles POST /live/reports.
// Deduplicates active/dry_or_closed reports of the same category within 40 m as
// a `confirm` vote; otherwise creates a new temporary or permanent report.
func (h *TrailLiveHandler) CreateReport(e *core.RequestEvent) error {
	if err := verifyLiveInternalSecret(e); err != nil {
		return err
	}
	deviceHash, err := requireDeviceHash(e)
	if err != nil {
		return err
	}
	actorID := strings.TrimSpace(e.Request.Header.Get("X-Actor-Id"))

	req, uploadedPhoto, err := parseCreateReportPayload(e.Response, e.Request, e.BindBody)
	if err != nil {
		return e.BadRequestError(err.Error(), nil)
	}

	category := strings.TrimSpace(req.Category)
	meta, ok := reportCategories[category]
	if !ok {
		return e.BadRequestError("Invalid report category", nil)
	}
	if err := validateLatLon(req.Lat, req.Lon); err != nil {
		return e.BadRequestError(err.Error(), nil)
	}

	now := h.nowUTC()
	cleanNote := sanitizePlainText(req.Note, 160)
	trailID := strings.TrimSpace(req.TrailID)
	store := h.readyStore(e.App)

	// Deduplicate within 40 m via O(1) RAM spatial index.
	if dup, found := store.FindNearbyDuplicateReport(category, *req.Lat, *req.Lon, reportDedupMeters, now); found {
		if closest, findErr := e.App.FindRecordById("trail_reports", dup.ID); findErr == nil && closest != nil {
			if closest.GetString("note") == "" && cleanNote != "" {
				closest.Set("note", cleanNote)
			}
			if uploadedPhoto != nil && closest.GetString("photo") == "" {
				closest.Set("photo", uploadedPhoto)
				closest.Set("photo_verified", req.PhotoVerified)
			}
			dto, voteErr := h.applyReportVote(e.App, closest, deviceHash, "confirm", now)
			if voteErr != nil {
				return voteErr
			}
			return e.JSON(http.StatusOK, map[string]any{"report": dto})
		}
	}

	reportsCol, err := e.App.FindCachedCollectionByNameOrId("trail_reports")
	if err != nil {
		return err
	}
	votesCol, err := e.App.FindCachedCollectionByNameOrId("trail_report_votes")
	if err != nil {
		return err
	}

	ele := 0.0
	if req.Ele != nil && !math.IsNaN(*req.Ele) && !math.IsInf(*req.Ele, 0) {
		ele = *req.Ele
	}
	alongTrack := unsetAlongTrackVal
	if req.AlongTrackM != nil && !math.IsNaN(*req.AlongTrackM) && !math.IsInf(*req.AlongTrackM, 0) && *req.AlongTrackM >= 0 {
		alongTrack = *req.AlongTrackM
	}

	nowDT := toPBDateTime(now)
	rec := core.NewRecord(reportsCol)
	rec.Set("trail_id", trailID)
	rec.Set("category", category)
	rec.Set("kind", meta.Kind)
	rec.Set("is_permanent", meta.IsPermanent)
	rec.Set("condition_status", "active")
	rec.Set("note", cleanNote)
	rec.Set("lat", *req.Lat)
	rec.Set("lon", *req.Lon)
	rec.Set("ele", ele)
	rec.Set("along_track_m", alongTrack)
	rec.Set("device_hash", deviceHash)
	rec.Set("author_actor", actorID)
	rec.Set("confirm_count", 1)
	rec.Set("dismiss_count", 0)
	rec.Set("spam_count", 0)
	rec.Set("last_confirmed_at", nowDT)
	if uploadedPhoto != nil {
		rec.Set("photo", uploadedPhoto)
		rec.Set("photo_verified", req.PhotoVerified)
	}
	if meta.IsPermanent {
		rec.Set("expires_at", "")
	} else {
		rec.Set("expires_at", toPBDateTime(now.Add(meta.TTL)))
	}

	if err := e.App.Save(rec); err != nil {
		return err
	}

	// Record the author's initial confirmation vote so subsequent votes recompute
	// totals accurately.
	voteRec := core.NewRecord(votesCol)
	voteRec.Set("report_id", rec.Id)
	voteRec.Set("device_hash", deviceHash)
	voteRec.Set("vote", "confirm")
	_ = e.App.Save(voteRec)

	store.UpsertReport(recordToCachedReport(rec))
	dto := toTrailReportDto(rec)
	h.liveHub().BroadcastReportUpdate(live.GeoTarget{
		TrailID:   dto.TrailID,
		Lat:       dto.Lat,
		Lon:       dto.Lon,
		HasCoords: true,
	}, dto)

	return e.JSON(http.StatusOK, map[string]any{"report": dto})
}

type voteReportRequest struct {
	Vote string `json:"vote"`
}

// VoteReport handles POST /live/reports/{id}/vote.
func (h *TrailLiveHandler) VoteReport(e *core.RequestEvent) error {
	if err := verifyLiveInternalSecret(e); err != nil {
		return err
	}
	deviceHash, err := requireDeviceHash(e)
	if err != nil {
		return err
	}

	reportID := strings.TrimSpace(e.Request.PathValue("id"))
	if reportID == "" {
		return e.BadRequestError("Missing report id", nil)
	}

	var req voteReportRequest
	if err := e.BindBody(&req); err != nil {
		return e.BadRequestError("Invalid JSON body", err)
	}
	vote := strings.TrimSpace(req.Vote)
	if !allowedReportVotes[vote] {
		return e.BadRequestError("Invalid vote type", nil)
	}

	reportRec, err := e.App.FindRecordById("trail_reports", reportID)
	if err != nil || reportRec == nil {
		return e.NotFoundError("Report not found", nil)
	}

	dto, err := h.applyReportVote(e.App, reportRec, deviceHash, vote, h.nowUTC())
	if err != nil {
		return err
	}

	return e.JSON(http.StatusOK, map[string]any{"report": dto})
}

func (h *TrailLiveHandler) applyReportVote(app core.App, reportRec *core.Record, deviceHash, vote string, now time.Time) (TrailReportDto, error) {
	votesCol, err := app.FindCachedCollectionByNameOrId("trail_report_votes")
	if err != nil {
		return TrailReportDto{}, err
	}

	existingVote, err := app.FindFirstRecordByFilter(
		"trail_report_votes",
		"report_id = {:reportId} && device_hash = {:deviceHash}",
		dbx.Params{"reportId": reportRec.Id, "deviceHash": deviceHash},
	)
	if err != nil || existingVote == nil {
		existingVote = core.NewRecord(votesCol)
		existingVote.Set("report_id", reportRec.Id)
		existingVote.Set("device_hash", deviceHash)
	}
	existingVote.Set("vote", vote)
	if err := app.Save(existingVote); err != nil {
		return TrailReportDto{}, err
	}

	allVotes, err := app.FindRecordsByFilter(
		"trail_report_votes",
		"report_id = {:reportId}",
		"",
		0,
		0,
		dbx.Params{"reportId": reportRec.Id},
	)
	if err != nil {
		return TrailReportDto{}, err
	}

	confirmCount := 0
	dismissCount := 0
	spamCount := 0
	for _, v := range allVotes {
		switch v.GetString("vote") {
		case "confirm", "seasonal_ok":
			confirmCount++
		case "dismiss":
			dismissCount++
		case "spam":
			spamCount++
		}
	}

	reportRec.Set("confirm_count", confirmCount)
	reportRec.Set("dismiss_count", dismissCount)
	reportRec.Set("spam_count", spamCount)

	category := reportRec.GetString("category")
	meta := reportCategories[category]
	isPermanent := reportRec.GetBool("is_permanent") || meta.IsPermanent
	nowDT := toPBDateTime(now)
	curStatus := reportRec.GetString("condition_status")

	switch vote {
	case "confirm":
		reportRec.Set("last_confirmed_at", nowDT)
		if isPermanent {
			reportRec.Set("expires_at", "")
		} else if meta.TTL > 0 {
			candidateExp := now.Add(meta.TTL)
			curExpDT := reportRec.GetDateTime("expires_at")
			if curExpDT.IsZero() || curExpDT.Time().Before(candidateExp) {
				reportRec.Set("expires_at", toPBDateTime(candidateExp))
			}
		}
	case "dismiss":
		if !isPermanent && curStatus != "spam_hidden" {
			if dismissCount >= 3 || dismissCount-confirmCount >= 2 {
				reportRec.Set("condition_status", "resolved")
			}
		}
	case "seasonal_dry":
		if isPermanent && curStatus != "spam_hidden" {
			reportRec.Set("condition_status", "dry_or_closed")
			reportRec.Set("last_confirmed_at", nowDT)
			reportRec.Set("expires_at", "")
		}
	case "seasonal_ok":
		if isPermanent && curStatus != "spam_hidden" {
			reportRec.Set("condition_status", "active")
			reportRec.Set("last_confirmed_at", nowDT)
			reportRec.Set("expires_at", "")
		}
	case "spam":
		if spamCount >= 5 {
			reportRec.Set("condition_status", "spam_hidden")
		}
	}

	// Re-check spam threshold regardless of last vote in case counts crossed >= 5.
	if spamCount >= 5 {
		reportRec.Set("condition_status", "spam_hidden")
	}

	if err := app.Save(reportRec); err != nil {
		return TrailReportDto{}, err
	}

	h.readyStore(app).UpsertReport(recordToCachedReport(reportRec))
	dto := toTrailReportDto(reportRec)
	h.liveHub().BroadcastReportUpdate(live.GeoTarget{
		TrailID:   dto.TrailID,
		Lat:       dto.Lat,
		Lon:       dto.Lon,
		HasCoords: true,
	}, dto)

	return dto, nil
}

type sosLocationPayload struct {
	Lat    *float64 `json:"lat"`
	Lon    *float64 `json:"lon"`
	Ele    *float64 `json:"ele"`
	AgeSec *int64   `json:"ageSec"`
}

type createSosRequest struct {
	ClientSosID    string              `json:"clientSosId"`
	SosClaimSecret string              `json:"sosClaimSecret"`
	TrailID        string              `json:"trailId"`
	Reason         string              `json:"reason"`
	Message        string              `json:"message"`
	RequesterName  string              `json:"requesterName"`
	Lat            *float64            `json:"lat"`
	Lon            *float64            `json:"lon"`
	Ele            *float64            `json:"ele"`
	Location       *sosLocationPayload `json:"location"`
	LocationAgeSec *int64              `json:"locationAgeSec"`
	// PacketEpochSec is the owner's own packet stamp. It is never used for
	// staleness (device clocks may be wrong); it only seeds last_packet_epoch so
	// relayed packets, which carry the same owner stamp sequence, compare against
	// the owner's clock rather than the server's.
	PacketEpochSec *float64 `json:"packetEpochSec"`
	// PacketAgeSec is ignored for owner creates (an owner SOS is never rejected
	// for age); only relay uploads are refused when it exceeds 24 h.
	PacketAgeSec *int64 `json:"packetAgeSec"`
}

type errSosRateLimited struct {
	RetryAfterSec int
}

func (e errSosRateLimited) Error() string {
	return "rate_limit_exceeded"
}

// publicSosRateLimit returns the SOS limiter and key for a public request, or
// nil when the request is not rate limited (internal proxy calls).
func (h *TrailLiveHandler) publicSosRateLimit(e *core.RequestEvent, deviceHash string) (*live.SlidingWindowLimiter, string) {
	if !isTrustedPublicLiveRequest(e.Request) {
		return nil, ""
	}
	lim := h.rateLimiters().Sos
	if lim == nil {
		return nil, ""
	}
	rlKey := deviceHash
	if rlKey == "" {
		rlKey = clientRateLimitFallbackKey(e)
	}
	return lim, rlKey
}

// reservePublicSosRateLimit atomically checks and consumes one slot of the SOS
// quota for a brand-new alert, so concurrent creates can never exceed it. When
// allowed, the caller must invoke refund if the alert is not committed, so a
// failed save never costs quota. refund is always non-nil and is a no-op when
// the request is not rate limited (internal proxy calls).
func (h *TrailLiveHandler) reservePublicSosRateLimit(e *core.RequestEvent, deviceHash string, now time.Time) (retryAfterSec int, allowed bool, refund func()) {
	lim, rlKey := h.publicSosRateLimit(e, deviceHash)
	if lim == nil {
		return 0, true, func() {}
	}
	dec, stamp := lim.Reserve(rlKey, now)
	if !dec.Allowed {
		return dec.RetryAfterSec, false, func() {}
	}
	var once sync.Once
	return 0, true, func() { once.Do(func() { lim.Refund(rlKey, stamp) }) }
}

// CreateSos handles POST /live/sos.
// Creates an active SOS alert (never auto-expired; last_seen_at = now), or seamlessly claims ownership
// of an already-relayed offline BLE SOS when valid `clientSosId` + `sosClaimSecret`
// are provided. Selects Web Push targets within 5,000 m Haversine OR matching trailId,
// broadcasts sos_update on SSE, and returns { sos, pushTargets }.
func (h *TrailLiveHandler) CreateSos(e *core.RequestEvent) error {
	if err := verifyLiveInternalSecret(e); err != nil {
		return err
	}
	deviceHash, err := requireDeviceHash(e)
	if err != nil {
		return err
	}

	var req createSosRequest
	if err := e.BindBody(&req); err != nil {
		return e.BadRequestError("Invalid JSON body", err)
	}
	if req.Lat == nil && req.Lon == nil && req.Location != nil {
		req.Lat = req.Location.Lat
		req.Lon = req.Location.Lon
		if req.Ele == nil {
			req.Ele = req.Location.Ele
		}
		if req.LocationAgeSec == nil {
			req.LocationAgeSec = req.Location.AgeSec
		}
	}
	hasCoords := false
	latVal, lonVal := 0.0, 0.0
	if req.Lat != nil || req.Lon != nil {
		if err := validateLatLon(req.Lat, req.Lon); err != nil {
			return e.BadRequestError(err.Error(), nil)
		}
		latVal = *req.Lat
		lonVal = *req.Lon
		hasCoords = !(latVal == 0 && lonVal == 0)
	}

	reason := strings.TrimSpace(req.Reason)
	if reason == "" {
		reason = "other"
	}
	if !allowedSosReasons[reason] {
		return e.BadRequestError("Invalid SOS reason", nil)
	}

	var clientSosID, expectedClaimHash string
	hasClientSos := strings.TrimSpace(req.ClientSosID) != "" || strings.TrimSpace(req.SosClaimSecret) != ""
	if hasClientSos {
		cid, okCid := normalizeLowerHexFixed(req.ClientSosID, 16)
		if !okCid {
			return e.BadRequestError("Invalid clientSosId", nil)
		}
		claimHash, okSecret := computeSosClaimHashFromSecret(req.SosClaimSecret)
		if !okSecret {
			return e.BadRequestError("Invalid sosClaimSecret", nil)
		}
		clientSosID = cid
		expectedClaimHash = claimHash
	}

	ele := 0.0
	if req.Ele != nil && !math.IsNaN(*req.Ele) && !math.IsInf(*req.Ele, 0) {
		ele = *req.Ele
	}

	now := h.nowUTC()
	store := h.readyStore(e.App)
	trailID := strings.TrimSpace(req.TrailID)
	cleanMessage := sanitizePlainText(req.Message, 200)
	cleanRequester := sanitizePlainText(req.RequesterName, 40)

	sosCol, err := e.App.FindCachedCollectionByNameOrId("sos_alerts")
	if err != nil {
		return err
	}

	if hasClientSos {
		var sosRec *core.Record
		var respondingDevices map[string]bool
		claimedExisting := false
		reactivated := false
		tombstoned := false
		refundSos := func() {}
		// Refund any reserved slot unless the transaction committed, including
		// when a hook panics mid-save (the panic still propagates).
		committed := false
		defer func() {
			if !committed {
				refundSos()
			}
		}()

		txErr := e.App.RunInTransaction(func(txApp core.App) error {
			// A retried transaction callback must not hold a stale reservation.
			refundSos()
			refundSos = func() {}

			existing, findErr := txApp.FindFirstRecordByFilter(
				"sos_alerts",
				"client_sos_id = {:cid}",
				dbx.Params{"cid": clientSosID},
			)
			if findErr == nil && existing != nil {
				if !verifySosClaimHashConstantTime(expectedClaimHash, existing.GetString("sos_claim_hash")) {
					return errSosRelayForbidden
				}
				existing.Set("device_hash", deviceHash)
				existing.Set("lat", latVal)
				existing.Set("lon", lonVal)
				existing.Set("ele", ele)
				existing.Set("origin_lat", latVal)
				existing.Set("origin_lon", lonVal)
				if ep, ok := ownerPacketEpoch(req.PacketEpochSec); ok {
					existing.Set("last_packet_epoch", ep)
				}
				if trailID != "" {
					existing.Set("trail_id", trailID)
				}
				if cleanMessage != "" {
					existing.Set("message", cleanMessage)
				}
				if cleanRequester != "" {
					existing.Set("requester_name", cleanRequester)
				}
				// Legacy "expired": only the owner (claim verified above) may
				// re-activate. Resolved/cancelled stay terminal.
				if isSosExpiredStatus(existing.GetString("status")) {
					existing.Set("status", "active")
					reactivated = true
				}
				setSosLastSeenForward(existing, now)

				var statsErr error
				respondingDevices, statsErr = recomputeSosResponderStats(txApp, existing, now)
				if statsErr != nil {
					return statsErr
				}
				if saveErr := saveSosFromRoute(txApp, existing); saveErr != nil {
					return saveErr
				}
				sosRec = existing
				claimedExisting = true
				return nil
			}

			// A cancel that beat this create: never (re)activate, notify or consume rate limit.
			// Only a tombstone bound to THIS claim suppresses the create; one made by
			// someone else who merely heard the clientSosId is irrelevant.
			tomb, tErr := findSosTombstone(txApp, clientSosID, expectedClaimHash, now)
			if tErr != nil {
				return tErr
			}
			if tomb != nil {
				tombstoned = true
				return nil
			}

			// Only brand-new SOS alerts are subject to the SOS rate limit (replays
			// above are not). The slot is reserved atomically here and refunded
			// below if the transaction does not commit.
			retryAfterSec, allowed, refund := h.reservePublicSosRateLimit(e, deviceHash, now)
			if !allowed {
				return errSosRateLimited{RetryAfterSec: retryAfterSec}
			}
			refundSos = refund

			rec := core.NewRecord(sosCol)
			rec.Set("trail_id", trailID)
			rec.Set("status", "active")
			rec.Set("reason", reason)
			rec.Set("message", cleanMessage)
			rec.Set("requester_name", cleanRequester)
			rec.Set("lat", latVal)
			rec.Set("lon", lonVal)
			rec.Set("ele", ele)
			rec.Set("origin_lat", latVal)
			rec.Set("origin_lon", lonVal)
			rec.Set("device_hash", deviceHash)
			rec.Set("client_sos_id", clientSosID)
			rec.Set("sos_claim_hash", expectedClaimHash)
			if ep, ok := ownerPacketEpoch(req.PacketEpochSec); ok {
				rec.Set("last_packet_epoch", ep)
			} else {
				rec.Set("last_packet_epoch", now.Unix())
			}
			rec.Set("responder_count", 0)
			rec.Set("nearest_distance_m", 0)
			rec.Set("nearest_eta_sec", 0)
			rec.Set("last_seen_at", toPBDateTime(now))

			if saveErr := saveSosFromRoute(txApp, rec); saveErr != nil {
				return saveErr
			}
			sosRec = rec
			respondingDevices = map[string]bool{}
			return nil
		})
		if txErr != nil {
			if errors.Is(txErr, errSosRelayForbidden) {
				return e.ForbiddenError("Invalid sosClaimSecret for existing SOS alert", nil)
			}
			var rlErr errSosRateLimited
			if errors.As(txErr, &rlErr) {
				return apierr.WriteRetry(e, http.StatusTooManyRequests, "rate_limited", "rate_limit_exceeded", time.Duration(rlErr.RetryAfterSec)*time.Second)
			}
			return txErr
		}
		committed = true

		if tombstoned {
			return respondSosTombstoned(e, clientSosID)
		}
		store.UpsertSos(recordToCachedSos(sosRec))
		pushTargets := []PushTargetDto{}
		if (!claimedExisting || reactivated) && (hasCoords || trailID != "") {
			pushTargets = selectSosPushTargetsFromStore(store, deviceHash, trailID, latVal, lonVal, now)
		}

		h.broadcastSosRecord(sosRec, respondingDevices)
		dto := toSosAlertDto(sosRec, deviceHash, respondingDevices)
		if h.dispatchNativeSosPushIfPublic(e.App, e.Request, dto, pushTargets) {
			return e.JSON(http.StatusOK, map[string]any{"sos": dto})
		}
		return e.JSON(http.StatusOK, map[string]any{
			"sos":         dto,
			"pushTargets": pushTargets,
		})
	}

	sosRec := core.NewRecord(sosCol)
	sosRec.Set("trail_id", trailID)
	sosRec.Set("status", "active")
	sosRec.Set("reason", reason)
	sosRec.Set("message", cleanMessage)
	sosRec.Set("requester_name", cleanRequester)
	sosRec.Set("lat", latVal)
	sosRec.Set("lon", lonVal)
	sosRec.Set("ele", ele)
	sosRec.Set("origin_lat", latVal)
	sosRec.Set("origin_lon", lonVal)
	sosRec.Set("device_hash", deviceHash)
	sosRec.Set("responder_count", 0)
	sosRec.Set("nearest_distance_m", 0)
	sosRec.Set("nearest_eta_sec", 0)
	sosRec.Set("last_seen_at", toPBDateTime(now))

	retryAfterSec, allowed, refundSos := h.reservePublicSosRateLimit(e, deviceHash, now)
	if !allowed {
		return apierr.WriteRetry(e, http.StatusTooManyRequests, "rate_limited", "rate_limit_exceeded", time.Duration(retryAfterSec)*time.Second)
	}
	// Refund the slot unless the save succeeds, including when a hook panics.
	committed := false
	defer func() {
		if !committed {
			refundSos()
		}
	}()
	if err := saveSosFromRoute(e.App, sosRec); err != nil {
		return err
	}
	committed = true

	store.UpsertSos(recordToCachedSos(sosRec))
	pushTargets := []PushTargetDto{}
	if hasCoords || trailID != "" {
		pushTargets = selectSosPushTargetsFromStore(store, deviceHash, trailID, latVal, lonVal, now)
	}

	respondingDevices := map[string]bool{}
	h.broadcastSosRecord(sosRec, respondingDevices)

	dto := toSosAlertDto(sosRec, deviceHash, respondingDevices)
	if h.dispatchNativeSosPushIfPublic(e.App, e.Request, dto, pushTargets) {
		return e.JSON(http.StatusOK, map[string]any{"sos": dto})
	}
	return e.JSON(http.StatusOK, map[string]any{
		"sos":         dto,
		"pushTargets": pushTargets,
	})
}

// sosStatusResponse is the PII-free body of GET /live/sos/{id}: never the
// requester name, message, location or device identity.
type sosStatusResponse struct {
	ID          string `json:"id"`
	ClientSosID string `json:"clientSosId"`
	Status      string `json:"status"`
}

// GetSosStatus handles GET /live/sos/{id}: a strictly read-only status lookup
// by PocketBase record id or by 16-hex clientSosId (no presence, store write,
// broadcast or push). A clientSosId with no alert but an unexpired tombstone
// reports "cancelled" with an empty id; anything else unknown is 404.
func (h *TrailLiveHandler) GetSosStatus(e *core.RequestEvent) error {
	if err := verifyLiveInternalSecret(e); err != nil {
		return err
	}
	if _, err := requireDeviceHash(e); err != nil {
		return err
	}
	e.Response.Header().Set("Cache-Control", "no-store")

	id := strings.TrimSpace(e.Request.PathValue("id"))
	if id == "" || len(id) > 64 {
		return e.NotFoundError("SOS alert not found", nil)
	}

	rec, err := e.App.FindRecordById("sos_alerts", id)
	if err != nil {
		if !errors.Is(err, sql.ErrNoRows) {
			return err
		}
		rec = nil
	}
	cid, isCid := normalizeLowerHexFixed(id, 16)
	if rec == nil && isCid {
		rec, err = e.App.FindFirstRecordByFilter("sos_alerts", "client_sos_id = {:cid}", dbx.Params{"cid": cid})
		if err != nil {
			if !errors.Is(err, sql.ErrNoRows) {
				return err
			}
			rec = nil
		}
	}
	if rec != nil {
		return e.JSON(http.StatusOK, sosStatusResponse{
			ID:          rec.Id,
			ClientSosID: rec.GetString("client_sos_id"),
			Status:      strings.ToLower(strings.TrimSpace(rec.GetString("status"))),
		})
	}
	if isCid && sosTombstoneExistsForClientID(e.App, cid, h.nowUTC()) {
		return e.JSON(http.StatusOK, sosStatusResponse{ClientSosID: cid, Status: "cancelled"})
	}
	return e.NotFoundError("SOS alert not found", nil)
}

// sosTombstoneExistsForClientID reports whether any unexpired tombstone (for any
// claim) exists for clientSosID. A missing collection means "no tombstone".
func sosTombstoneExistsForClientID(app core.App, clientSosID string, now time.Time) bool {
	if _, err := app.FindCachedCollectionByNameOrId("sos_tombstones"); err != nil {
		return false
	}
	rec, err := app.FindFirstRecordByFilter(
		"sos_tombstones",
		"client_sos_id = {:cid} && resolved_at >= {:cutoff}",
		dbx.Params{"cid": clientSosID, "cutoff": toPBDateTime(now.Add(-sosTombstoneTTL)).String()},
	)
	return err == nil && rec != nil
}

func selectSosPushTargetsFromStore(store *live.LiveMemoryStore, callerDeviceHash, sosTrailID string, sosLat, sosLon float64, now time.Time) []PushTargetDto {
	matched := store.SelectSosPushTargets(callerDeviceHash, sosTrailID, sosLat, sosLon, now)
	out := make([]PushTargetDto, len(matched))
	for i, m := range matched {
		out[i] = PushTargetDto{
			Endpoint:  m.Endpoint,
			P256dh:    m.P256dh,
			Auth:      m.Auth,
			DistanceM: m.DistanceM,
		}
	}
	return out
}

type updateSosRequest struct {
	Status         *string  `json:"status"`
	Lat            *float64 `json:"lat"`
	Lon            *float64 `json:"lon"`
	Ele            *float64 `json:"ele"`
	SosClaimSecret string   `json:"sosClaimSecret"`
	// PacketEpochSec is the owner's own packet stamp; sets last_packet_epoch when present.
	PacketEpochSec *float64 `json:"packetEpochSec"`
}

// UpdateSos handles PATCH /live/sos/{id}.
// Verifies caller ownership (`sos.device_hash == X-Device-Hash` OR valid Lamport
// `sosClaimSecret` preimage), updates status and/or GPS coordinates, broadcasts
// sos_update, and returns { sos }.
func (h *TrailLiveHandler) UpdateSos(e *core.RequestEvent) error {
	if err := verifyLiveInternalSecret(e); err != nil {
		return err
	}
	deviceHash, err := requireDeviceHash(e)
	if err != nil {
		return err
	}

	sosID := strings.TrimSpace(e.Request.PathValue("id"))
	if sosID == "" {
		return e.BadRequestError("Missing SOS id", nil)
	}

	var req updateSosRequest
	if err := e.BindBody(&req); err != nil {
		return e.BadRequestError("Invalid JSON body", err)
	}

	// Validate the request before touching the database.
	if req.Status != nil {
		if !allowedSosStatuses[strings.TrimSpace(*req.Status)] {
			return e.BadRequestError("Invalid SOS status", nil)
		}
	}
	if req.Lat != nil && (math.IsNaN(*req.Lat) || math.IsInf(*req.Lat, 0) || *req.Lat < -90 || *req.Lat > 90) {
		return e.BadRequestError("invalid latitude", nil)
	}
	if req.Lon != nil && (math.IsNaN(*req.Lon) || math.IsInf(*req.Lon, 0) || *req.Lon < -180 || *req.Lon > 180) {
		return e.BadRequestError("invalid longitude", nil)
	}

	now := h.nowUTC()
	normCid, cidOK := normalizeLowerHexFixed(sosID, 16)
	reqClaimHash, reqClaimOK := computeSosClaimHashFromSecret(req.SosClaimSecret)

	if h.sosPreTxHook != nil {
		h.sosPreTxHook(e.App)
	}

	var (
		sosRec            *core.Record
		respondingDevices map[string]bool
		notFound          bool
		tombstoned        bool
		ignored           bool
	)
	txErr := e.App.RunInTransaction(func(txApp core.App) error {
		// Read-modify-write entirely inside the (serialized) transaction: a cancel
		// that committed first is always observed here.
		rec, findErr := txApp.FindRecordById("sos_alerts", sosID)
		if (findErr != nil || rec == nil) && cidOK {
			rec, findErr = txApp.FindFirstRecordByFilter(
				"sos_alerts",
				"client_sos_id = {:cid}",
				dbx.Params{"cid": normCid},
			)
		}
		if findErr != nil || rec == nil {
			// Cancel/resolve that beat the create: remember it (atomically with the
			// not-found check) so the later create is a no-op for this claim only.
			if cidOK && req.Status != nil && isSosResolutionStatus(*req.Status) && reqClaimOK {
				if err := recordSosTombstone(txApp, normCid, reqClaimHash, now); err != nil {
					return err
				}
				tombstoned = true
				return nil
			}
			notFound = true
			return nil
		}

		ownerHash := rec.GetString("device_hash")
		authorizedByDevice := ownerHash != "" && ownerHash == deviceHash
		authorizedBySecret := reqClaimOK &&
			verifySosClaimHashConstantTime(reqClaimHash, rec.GetString("sos_claim_hash"))
		if !authorizedByDevice && !authorizedBySecret {
			return errSosRelayForbidden
		}
		sosRec = rec

		// Terminal alerts are immutable here: no revive, no position/responder writes.
		if isSosResolutionStatus(rec.GetString("status")) {
			ignored = true
			respondingDevices, _ = loadActiveRespondersMap(txApp, rec.Id, now)
			return nil
		}
		// An auto-expired alert is only ever re-activated by the owner's create/claim.
		// A PATCH may still resolve/cancel it explicitly; anything else is ignored.
		if isSosExpiredStatus(rec.GetString("status")) &&
			!(req.Status != nil && isSosResolutionStatus(*req.Status)) {
			ignored = true
			respondingDevices, _ = loadActiveRespondersMap(txApp, rec.Id, now)
			return nil
		}

		if authorizedBySecret && ownerHash == "" {
			rec.Set("device_hash", deviceHash)
		}
		if req.Status != nil {
			rec.Set("status", strings.TrimSpace(*req.Status))
		}
		if req.Lat != nil {
			rec.Set("lat", *req.Lat)
			rec.Set("origin_lat", *req.Lat)
		}
		if req.Lon != nil {
			rec.Set("lon", *req.Lon)
			rec.Set("origin_lon", *req.Lon)
		}
		// The owner's own stamp sequence; unchanged when not provided.
		if ep, ok := ownerPacketEpoch(req.PacketEpochSec); ok {
			rec.Set("last_packet_epoch", ep)
		}
		if req.Ele != nil && !math.IsNaN(*req.Ele) && !math.IsInf(*req.Ele, 0) {
			rec.Set("ele", *req.Ele)
		}
		// Any owner position or claim-authenticated update proves the owner is
		// still out there. Alerts never expire; this stamp tells rescuers how fresh
		// the last known position is.
		if rec.GetString("status") == "active" &&
			(req.Lat != nil || req.Lon != nil || authorizedBySecret) {
			setSosLastSeenForward(rec, now)
		}

		var statsErr error
		respondingDevices, statsErr = recomputeSosResponderStats(txApp, rec, now)
		if statsErr != nil {
			return statsErr
		}
		if err := saveSosFromRoute(txApp, rec); err != nil {
			return err
		}
		storedClaimHash := rec.GetString("sos_claim_hash")
		tombstoneCid := rec.GetString("client_sos_id")
		if isSosResolutionStatus(rec.GetString("status")) && tombstoneCid != "" && storedClaimHash != "" {
			return recordSosTombstone(txApp, tombstoneCid, storedClaimHash, now)
		}
		return nil
	})
	if txErr != nil {
		if errors.Is(txErr, errSosRelayForbidden) {
			return e.ForbiddenError("Only the SOS requester may update this alert", nil)
		}
		return txErr
	}
	if notFound {
		return e.NotFoundError("SOS alert not found", nil)
	}
	if tombstoned {
		return respondSosTombstoned(e, normCid)
	}
	if ignored {
		return e.JSON(http.StatusOK, map[string]any{"sos": toSosAlertDto(sosRec, deviceHash, respondingDevices)})
	}

	h.readyStore(e.App).UpsertSos(recordToCachedSos(sosRec))
	h.broadcastSosRecord(sosRec, respondingDevices)
	dto := toSosAlertDto(sosRec, deviceHash, respondingDevices)
	return e.JSON(http.StatusOK, map[string]any{"sos": dto})
}

type respondSosRequest struct {
	Status    string   `json:"status"`
	Lat       *float64 `json:"lat"`
	Lon       *float64 `json:"lon"`
	Ele       *float64 `json:"ele"`
	DistanceM *float64 `json:"distanceM"`
	EtaSec    *int     `json:"etaSec"`
}

// RespondSos handles POST /live/sos/{id}/respond.
// Upserts sos_responders, recomputes responder_count, nearest_distance_m, and
// nearest_eta_sec on sos_alerts, broadcasts sos_update, and returns { sos }.
func (h *TrailLiveHandler) RespondSos(e *core.RequestEvent) error {
	if err := verifyLiveInternalSecret(e); err != nil {
		return err
	}
	deviceHash, err := requireDeviceHash(e)
	if err != nil {
		return err
	}

	sosID := strings.TrimSpace(e.Request.PathValue("id"))
	if sosID == "" {
		return e.BadRequestError("Missing SOS id", nil)
	}

	sosRec, err := e.App.FindRecordById("sos_alerts", sosID)
	if (err != nil || sosRec == nil) && len(sosID) == 16 {
		if normCid, ok := normalizeLowerHexFixed(sosID, 16); ok {
			sosRec, err = e.App.FindFirstRecordByFilter(
				"sos_alerts",
				"client_sos_id = {:cid}",
				dbx.Params{"cid": normCid},
			)
		}
	}
	if err != nil || sosRec == nil {
		return e.NotFoundError("SOS alert not found", nil)
	}

	var req respondSosRequest
	if err := e.BindBody(&req); err != nil {
		return e.BadRequestError("Invalid JSON body", err)
	}

	status := strings.TrimSpace(req.Status)
	if status != "coming" && status != "cancelled" {
		return e.BadRequestError("Invalid responder status", nil)
	}

	lat, lon := 0.0, 0.0
	if status == "coming" || (req.Lat != nil && req.Lon != nil) {
		if err := validateLatLon(req.Lat, req.Lon); err != nil {
			return e.BadRequestError(err.Error(), nil)
		}
		lat = *req.Lat
		lon = *req.Lon
	}

	ele := 0.0
	if req.Ele != nil && !math.IsNaN(*req.Ele) && !math.IsInf(*req.Ele, 0) {
		ele = *req.Ele
	}

	distM := 0.0
	if req.DistanceM != nil && !math.IsNaN(*req.DistanceM) && !math.IsInf(*req.DistanceM, 0) && *req.DistanceM > 0 {
		distM = *req.DistanceM
	} else if status == "coming" {
		distM = util.HaversineDistanceMeters(lat, lon, sosRec.GetFloat("lat"), sosRec.GetFloat("lon"))
	}

	etaSec := 0
	if req.EtaSec != nil && *req.EtaSec > 0 {
		etaSec = *req.EtaSec
	} else if status == "coming" {
		climb := math.Max(0, sosRec.GetFloat("ele")-ele)
		etaSec = int(math.Max(1, math.Round(distM/1.1+climb*6.0)))
	}

	respCol, err := e.App.FindCachedCollectionByNameOrId("sos_responders")
	if err != nil {
		return err
	}

	now := h.nowUTC()
	if h.sosPreTxHook != nil {
		h.sosPreTxHook(e.App)
	}

	var respondingDevices map[string]bool
	var respRec *core.Record
	ignored := false
	vanished := false
	txErr := e.App.RunInTransaction(func(txApp core.App) error {
		// Re-read inside the serialized transaction so a cancel/resolve that
		// committed after our first read is never overwritten back to active.
		fresh, ferr := txApp.FindRecordById("sos_alerts", sosRec.Id)
		if ferr != nil || fresh == nil {
			if ferr == nil || errors.Is(ferr, sql.ErrNoRows) {
				vanished = true
				return nil
			}
			return ferr
		}
		sosRec = fresh
		if isSosResolutionStatus(fresh.GetString("status")) || isSosExpiredStatus(fresh.GetString("status")) {
			ignored = true
			respondingDevices, _ = loadActiveRespondersMap(txApp, fresh.Id, now)
			return nil
		}

		rr, rerr := txApp.FindFirstRecordByFilter(
			"sos_responders",
			"sos_id = {:sosId} && device_hash = {:deviceHash}",
			dbx.Params{"sosId": fresh.Id, "deviceHash": deviceHash},
		)
		if rerr != nil || rr == nil {
			rr = core.NewRecord(respCol)
			rr.Set("sos_id", fresh.Id)
			rr.Set("device_hash", deviceHash)
		}
		rr.Set("lat", lat)
		rr.Set("lon", lon)
		rr.Set("ele", ele)
		rr.Set("distance_m", math.Round(distM))
		rr.Set("eta_sec", etaSec)
		rr.Set("status", status)
		rr.Set("last_seen", toPBDateTime(now))
		if err := txApp.Save(rr); err != nil {
			return err
		}
		respRec = rr

		var statsErr error
		respondingDevices, statsErr = recomputeSosResponderStats(txApp, fresh, now)
		if statsErr != nil {
			return statsErr
		}
		return saveSosFromRoute(txApp, fresh)
	})
	if txErr != nil {
		return txErr
	}
	if vanished {
		return e.NotFoundError("SOS not found", nil)
	}
	if ignored {
		return e.JSON(http.StatusOK, map[string]any{"sos": toSosAlertDto(sosRec, deviceHash, respondingDevices)})
	}

	store := h.readyStore(e.App)
	store.UpsertSos(recordToCachedSos(sosRec))
	store.UpsertSosResponder(live.CachedSosResponder{
		RecordID:   respRec.Id,
		SosID:      sosRec.Id,
		DeviceHash: deviceHash,
		Lat:        lat,
		Lon:        lon,
		Ele:        ele,
		DistanceM:  math.Round(distM),
		EtaSec:     etaSec,
		Status:     status,
		LastSeen:   now,
	})
	h.broadcastSosRecord(sosRec, respondingDevices)
	dto := toSosAlertDto(sosRec, deviceHash, respondingDevices)
	return e.JSON(http.StatusOK, map[string]any{"sos": dto})
}

func recomputeSosResponderStats(app core.App, sosRec *core.Record, now time.Time) (map[string]bool, error) {
	cutoff := toPBDateTime(now.Add(-presenceWindow)).String()
	activeResponders, err := app.FindRecordsByFilter(
		"sos_responders",
		"sos_id = {:sosId} && status = 'coming' && last_seen >= {:cutoff}",
		"",
		0,
		0,
		dbx.Params{"sosId": sosRec.Id, "cutoff": cutoff},
	)
	if err != nil {
		return nil, err
	}

	respondingDevices := make(map[string]bool, len(activeResponders))
	if len(activeResponders) == 0 {
		sosRec.Set("responder_count", 0)
		sosRec.Set("nearest_distance_m", 0)
		sosRec.Set("nearest_eta_sec", 0)
		return respondingDevices, nil
	}

	nearestDist := math.Inf(1)
	nearestEta := math.MaxInt

	for _, r := range activeResponders {
		if dh := r.GetString("device_hash"); dh != "" {
			respondingDevices[dh] = true
		}
		d := r.GetFloat("distance_m")
		if d <= 0 {
			d = util.HaversineDistanceMeters(
				r.GetFloat("lat"),
				r.GetFloat("lon"),
				sosRec.GetFloat("lat"),
				sosRec.GetFloat("lon"),
			)
		}
		if d < nearestDist {
			nearestDist = d
		}
		eta := r.GetInt("eta_sec")
		if eta <= 0 {
			eta = int(math.Max(1, math.Round(d/1.1)))
		}
		if eta < nearestEta {
			nearestEta = eta
		}
	}

	if math.IsInf(nearestDist, 1) {
		nearestDist = 0
	}
	if nearestEta == math.MaxInt {
		nearestEta = 0
	}

	sosRec.Set("responder_count", len(activeResponders))
	sosRec.Set("nearest_distance_m", math.Round(nearestDist))
	sosRec.Set("nearest_eta_sec", nearestEta)
	return respondingDevices, nil
}

func (h *TrailLiveHandler) broadcastSosRecord(sosRec *core.Record, respondingDevices map[string]bool) {
	ownerHash := sosRec.GetString("device_hash")
	target := live.GeoTarget{
		TrailID:   sosRec.GetString("trail_id"),
		Lat:       sosRec.GetFloat("lat"),
		Lon:       sosRec.GetFloat("lon"),
		HasCoords: true,
	}
	h.liveHub().BroadcastSosUpdate(target, ownerHash, respondingDevices, func(subDeviceHash string) any {
		return toSosAlertDto(sosRec, subDeviceHash, respondingDevices)
	})
}

type pushSubscribeRequest struct {
	Endpoint string   `json:"endpoint"`
	P256dh   string   `json:"p256dh"`
	Auth     string   `json:"auth"`
	Lat      *float64 `json:"lat"`
	Lon      *float64 `json:"lon"`
	TrailID  string   `json:"trailId"`
	Keys     *struct {
		P256dh string `json:"p256dh"`
		Auth   string `json:"auth"`
	} `json:"keys"`
}

// PushSubscribe handles POST /live/push/subscribe.
func (h *TrailLiveHandler) PushSubscribe(e *core.RequestEvent) error {
	if err := verifyLiveInternalSecret(e); err != nil {
		return err
	}
	deviceHash, err := requireDeviceHash(e)
	if err != nil {
		return err
	}

	var req pushSubscribeRequest
	if err := e.BindBody(&req); err != nil {
		return e.BadRequestError("Invalid JSON body", err)
	}

	endpoint := strings.TrimSpace(req.Endpoint)
	p256dh := strings.TrimSpace(req.P256dh)
	auth := strings.TrimSpace(req.Auth)
	if req.Keys != nil {
		if p256dh == "" {
			p256dh = strings.TrimSpace(req.Keys.P256dh)
		}
		if auth == "" {
			auth = strings.TrimSpace(req.Keys.Auth)
		}
	}
	if endpoint == "" || p256dh == "" || auth == "" {
		return e.BadRequestError("Missing push subscription endpoint or keys", nil)
	}
	if !util.IsAllowedWebPushEndpoint(endpoint) {
		return e.BadRequestError("Push subscription endpoint must be an https URL of a supported Web Push service", nil)
	}

	subCol, err := e.App.FindCachedCollectionByNameOrId("push_subscriptions")
	if err != nil {
		return err
	}

	subRec, err := e.App.FindFirstRecordByData("push_subscriptions", "endpoint", endpoint)
	if err != nil || subRec == nil {
		subRec = core.NewRecord(subCol)
		subRec.Set("endpoint", endpoint)
	} else if owner := subRec.GetString("device_hash"); owner != "" && owner != deviceHash {
		// An endpoint registered by another device cannot be taken over (its keys
		// and location would be replaced); legacy rows without an owner can.
		return e.ForbiddenError("Push subscription endpoint belongs to another device", nil)
	}
	now := h.nowUTC()
	subRec.Set("device_hash", deviceHash)
	subRec.Set("p256dh", p256dh)
	subRec.Set("auth", auth)
	subRec.Set("last_seen", toPBDateTime(now))

	if req.Lat != nil && req.Lon != nil && validateLatLon(req.Lat, req.Lon) == nil {
		subRec.Set("lat", *req.Lat)
		subRec.Set("lon", *req.Lon)
	}
	if trailID := strings.TrimSpace(req.TrailID); trailID != "" {
		subRec.Set("trail_id", trailID)
	}

	if err := e.App.Save(subRec); err != nil {
		return err
	}

	h.readyStore(e.App).UpsertPushSub(live.PushSubEntry{
		ID:         subRec.Id,
		DeviceHash: deviceHash,
		Endpoint:   endpoint,
		P256dh:     p256dh,
		Auth:       auth,
		Lat:        subRec.GetFloat("lat"),
		Lon:        subRec.GetFloat("lon"),
		TrailID:    subRec.GetString("trail_id"),
		LastSeen:   now,
	}, true)

	return e.JSON(http.StatusOK, map[string]any{"ok": true})
}

type pushUnsubscribeRequest struct {
	Endpoint string `json:"endpoint"`
}

// PushUnsubscribe handles DELETE /live/push/subscribe.
// Only the device that registered the endpoint may delete it; legacy rows with
// an empty device_hash may be deleted by any caller. Stale 404/410 endpoints
// found during native SOS fan-out are removed in-process, not through here.
func (h *TrailLiveHandler) PushUnsubscribe(e *core.RequestEvent) error {
	if err := verifyLiveInternalSecret(e); err != nil {
		return err
	}
	deviceHash := readDeviceHash(e.Request, true)

	var req pushUnsubscribeRequest
	_ = e.BindBody(&req)
	endpoint := strings.TrimSpace(req.Endpoint)
	if endpoint == "" {
		endpoint = strings.TrimSpace(e.Request.URL.Query().Get("endpoint"))
	}
	if endpoint == "" {
		return e.BadRequestError("Missing endpoint", nil)
	}

	store := h.readyStore(e.App)
	if subRec, err := e.App.FindFirstRecordByData("push_subscriptions", "endpoint", endpoint); err == nil && subRec != nil {
		if owner := subRec.GetString("device_hash"); owner != "" && owner != deviceHash {
			return e.ForbiddenError("Push subscription belongs to another device", nil)
		}
		if err := e.App.Delete(subRec); err != nil {
			return err
		}
	} else if mem, ok := store.GetPushSub(endpoint); ok && mem.DeviceHash != "" && mem.DeviceHash != deviceHash {
		return e.ForbiddenError("Push subscription belongs to another device", nil)
	}
	store.DeletePushSub(endpoint)

	return e.JSON(http.StatusOK, map[string]any{"ok": true})
}

const maxStalePushEndpointsBatch = 100

type reportStalePushEndpointsRequest struct {
	Endpoint  string   `json:"endpoint"`
	Endpoints []string `json:"endpoints"`
}

// ReportStalePushEndpoints handles internal POST /live/push/stale.
// Authenticated strictly by X-Internal-Secret (no X-Device-Hash required, since
// the SOS dispatcher's device is not the stale recipient's device). Removes
// reported 404/410 push endpoints from both RAM and push_subscriptions.
func (h *TrailLiveHandler) ReportStalePushEndpoints(e *core.RequestEvent) error {
	if err := verifyLiveInternalSecret(e); err != nil {
		return err
	}
	e.Request.Body = http.MaxBytesReader(e.Response, e.Request.Body, maxPublicLiveJSONBodyBytes)

	var req reportStalePushEndpointsRequest
	if err := e.BindBody(&req); err != nil {
		return e.BadRequestError("Invalid JSON body", err)
	}

	capHint := len(req.Endpoints) + 1
	if capHint > maxStalePushEndpointsBatch {
		capHint = maxStalePushEndpointsBatch
	}
	endpoints := make([]string, 0, capHint)
	seen := make(map[string]struct{}, capHint)
	addEndpoint := func(raw string) {
		if len(endpoints) >= maxStalePushEndpointsBatch {
			return
		}
		ep := strings.TrimSpace(raw)
		if ep == "" {
			return
		}
		if _, dup := seen[ep]; dup {
			return
		}
		seen[ep] = struct{}{}
		endpoints = append(endpoints, ep)
	}
	addEndpoint(req.Endpoint)
	for _, raw := range req.Endpoints {
		addEndpoint(raw)
		if len(endpoints) >= maxStalePushEndpointsBatch {
			break
		}
	}
	if len(endpoints) == 0 {
		return e.BadRequestError("Missing endpoint", nil)
	}

	store := h.readyStore(e.App)
	_, colErr := e.App.FindCachedCollectionByNameOrId("push_subscriptions")
	hasCol := colErr == nil

	for _, ep := range endpoints {
		store.DeletePushSub(ep)
	}

	var deleted int64
	if hasCol && len(endpoints) > 0 {
		epArgs := make([]any, len(endpoints))
		for i, ep := range endpoints {
			epArgs[i] = ep
		}
		res, err := e.App.DB().Delete("push_subscriptions", dbx.In("endpoint", epArgs...)).Execute()
		if err != nil {
			return err
		}
		if n, err := res.RowsAffected(); err == nil && n > 0 {
			deleted = n
		}
	}

	return e.JSON(http.StatusOK, map[string]any{
		"ok":      true,
		"deleted": deleted,
	})
}

// Stream handles GET /live/stream?lat=...&lon=...&trailId=...
func (h *TrailLiveHandler) Stream(e *core.RequestEvent) error {
	if err := verifyLiveInternalSecret(e); err != nil {
		return err
	}

	q := e.Request.URL.Query()
	trailID := strings.TrimSpace(q.Get("trailId"))
	deviceHash := readDeviceHash(e.Request, true)

	var lat, lon float64
	hasCoords := false
	latRaw := strings.TrimSpace(q.Get("lat"))
	lonRaw := strings.TrimSpace(q.Get("lon"))
	if latRaw != "" && lonRaw != "" {
		parsedLat, errLat := strconv.ParseFloat(latRaw, 64)
		parsedLon, errLon := strconv.ParseFloat(lonRaw, 64)
		if errLat != nil || errLon != nil || validateLatLon(&parsedLat, &parsedLon) != nil {
			return e.BadRequestError("Invalid lat/lon query parameters", nil)
		}
		lat = parsedLat
		lon = parsedLon
		hasCoords = true
	}

	groupCode := ""
	if rawGroup := strings.TrimSpace(q.Get("groupCode")); rawGroup != "" {
		normCode, ok := normalizeAndValidateGroupCode(rawGroup)
		if !ok || deviceHash == "" {
			return e.ForbiddenError("Group membership required for group stream", nil)
		}
		now := h.nowUTC()
		store := h.readyStore(e.App)
		if _, active := resolveActiveGroupCached(e.App, store, normCode, now); !active {
			return e.ForbiddenError("Group membership required for group stream", nil)
		}
		if _, isMember := store.GetGroupMember(normCode, deviceHash); !isMember {
			return e.ForbiddenError("Group membership required for group stream", nil)
		}
		groupCode = normCode
	}

	sub, unsubscribe, err := h.liveHub().TrySubscribeWithGroup(lat, lon, hasCoords, trailID, deviceHash, groupCode)
	if err != nil {
		return apierr.WriteRetry(e, http.StatusTooManyRequests, "rate_limited", "too_many_sse_connections", 5*time.Second)
	}
	defer unsubscribe()

	return h.liveHub().ServeSSE(e.Response, e.Request, sub)
}

// pushSubscriptionMaxIdle is how long a Web Push subscription may go without a
// subscribe or heartbeat from its device before the GC deletes it.
const (
	pushSubscriptionMaxIdle            = 60 * 24 * time.Hour
	disallowedPushDBSweepInterval      = time.Hour
	pushSubscriptionDeleteBatchSize    = 200
)

// purgeIdlePushSubscriptions deletes push_subscriptions not seen since cutoff
// (last_seen, else updated, else created for legacy empty last_seen rows) from
// SQLite and RAM. The query predicates on last_seen directly so SQLite uses
// idx_push_subscriptions_last_seen via MULTI-INDEX OR instead of a full scan.
// A row whose RAM entry was seen after cutoff is kept and its last_seen is
// written instead: RAM is the fresher source between flushes.
func purgeIdlePushSubscriptions(app core.App, store *live.LiveMemoryStore, cutoff time.Time) error {
	if _, err := app.FindCachedCollectionByNameOrId("push_subscriptions"); err != nil {
		return nil
	}
	cutoffStr := toPBDateTime(cutoff).String()
	type idleRow struct {
		ID       string `db:"id"`
		Endpoint string `db:"endpoint"`
	}
	var rows []idleRow
	if err := app.DB().NewQuery(
		"SELECT id, endpoint FROM push_subscriptions " +
			"WHERE (last_seen > '' AND last_seen < {:cutoff}) " +
			"OR (last_seen = '' AND COALESCE(NULLIF(updated, ''), created) < {:cutoff})",
	).Bind(dbx.Params{"cutoff": cutoffStr}).All(&rows); err != nil {
		return err
	}

	type reviveUpdate struct {
		id   string
		seen string
	}
	revives := make([]reviveUpdate, 0)
	deleteIDs := make([]any, 0, len(rows))
	deleteEndpoints := make([]string, 0, len(rows))

	for _, row := range rows {
		if mem, ok := store.GetPushSub(row.Endpoint); ok && !mem.LastSeen.Before(cutoff) {
			revives = append(revives, reviveUpdate{
				id:   row.ID,
				seen: toPBDateTime(mem.LastSeen).String(),
			})
			continue
		}
		deleteIDs = append(deleteIDs, row.ID)
		deleteEndpoints = append(deleteEndpoints, row.Endpoint)
	}

	// RAM entries idle past cutoff whose row is already gone (or never synced).
	staleMem := store.SweepStalePushSubs(cutoff)
	staleMemIDs := make([]any, 0, len(staleMem))
	for _, sub := range staleMem {
		if sub.ID != "" {
			staleMemIDs = append(staleMemIDs, sub.ID)
		}
	}

	if len(revives) > 0 || len(deleteIDs) > 0 || len(staleMemIDs) > 0 {
		if err := app.RunInTransaction(func(txApp core.App) error {
			for _, u := range revives {
				if _, err := txApp.DB().NewQuery(
					"UPDATE push_subscriptions SET last_seen = {:seen} WHERE id = {:id}",
				).Bind(dbx.Params{"seen": u.seen, "id": u.id}).Execute(); err != nil {
					return err
				}
			}
			for start := 0; start < len(deleteIDs); start += pushSubscriptionDeleteBatchSize {
				end := min(start+pushSubscriptionDeleteBatchSize, len(deleteIDs))
				if _, err := txApp.DB().Delete("push_subscriptions", dbx.In("id", deleteIDs[start:end]...)).Execute(); err != nil {
					return err
				}
			}
			for start := 0; start < len(staleMemIDs); start += pushSubscriptionDeleteBatchSize {
				end := min(start+pushSubscriptionDeleteBatchSize, len(staleMemIDs))
				if _, err := txApp.DB().Delete(
					"push_subscriptions",
					dbx.And(
						dbx.In("id", staleMemIDs[start:end]...),
						dbx.NewExp(
							"((last_seen > '' AND last_seen < {:cutoff}) OR (last_seen = '' AND COALESCE(NULLIF(updated, ''), created) < {:cutoff}))",
							dbx.Params{"cutoff": cutoffStr},
						),
					),
				).Execute(); err != nil {
					return err
				}
			}
			return nil
		}); err != nil {
			return err
		}
	}

	for _, ep := range deleteEndpoints {
		store.DeletePushSub(ep)
	}
	return nil
}

// purgeDisallowedPushSubscriptions removes push subscriptions whose endpoint
// fails util.IsAllowedWebPushEndpoint from both RAM and SQLite.
func purgeDisallowedPushSubscriptions(app core.App, store *live.LiveMemoryStore) error {
	if store != nil {
		store.SweepDisallowedPushSubs(util.IsAllowedWebPushEndpoint)
	}
	if _, err := app.FindCachedCollectionByNameOrId("push_subscriptions"); err != nil {
		return nil
	}
	type pushSubRow struct {
		ID       string `db:"id"`
		Endpoint string `db:"endpoint"`
	}
	var rows []pushSubRow
	if err := app.DB().NewQuery("SELECT id, endpoint FROM push_subscriptions").All(&rows); err != nil {
		return err
	}
	badIDs := make([]any, 0)
	badEndpoints := make([]string, 0)
	for _, row := range rows {
		if util.IsAllowedWebPushEndpoint(row.Endpoint) {
			continue
		}
		badIDs = append(badIDs, row.ID)
		badEndpoints = append(badEndpoints, row.Endpoint)
	}
	if len(badIDs) > 0 {
		if err := app.RunInTransaction(func(txApp core.App) error {
			for start := 0; start < len(badIDs); start += pushSubscriptionDeleteBatchSize {
				end := min(start+pushSubscriptionDeleteBatchSize, len(badIDs))
				if _, err := txApp.DB().Delete("push_subscriptions", dbx.In("id", badIDs[start:end]...)).Execute(); err != nil {
					return err
				}
			}
			return nil
		}); err != nil {
			return err
		}
		if store != nil {
			for _, ep := range badEndpoints {
				store.DeletePushSub(ep)
			}
		}
	}
	return nil
}

// RunTrailLiveGC cleans stale 30-minute presence rows and resolves expired
// temporary trail_reports. SOS alerts are never touched. Permanent landmarks (is_permanent=true,
// expires_at="") are never expired. Push subscriptions idle for 60 days are purged.
func RunTrailLiveGC(app core.App, hub *live.TrailLiveHub, now time.Time) error {
	now = now.UTC()
	store := storeForHub(hub)
	_ = HydrateLiveMemoryStore(app, store)

	// 1. Sweep ephemeral RAM presence (>30m), prune >14d hourly crowd buckets, and flush coarse-drifted push_subscriptions.
	store.SweepStalePresence(now)
	store.SweepHourlyCrowd(now)
	store.SweepGroupsGC(groupStaleMemberGCWindow, now)
	_ = flushDirtyPushSubsToDB(app, store)

	// 1b. Purge push subscriptions not seen for 60 days (DB + RAM). A failure
	// here is logged and must not stop the report/tombstone/group/hazard steps.
	if err := purgeIdlePushSubscriptions(app, store, now.Add(-pushSubscriptionMaxIdle)); err != nil {
		app.Logger().Warn("trail live GC: purging idle push subscriptions failed; continuing", "error", err)
	}

	// 1c. Always sweep disallowed push endpoints from RAM; run the full SQLite
	// table scan on startup and at most once per hour instead of every 2 minutes.
	store.SweepDisallowedPushSubs(util.IsAllowedWebPushEndpoint)
	if store.ShouldRunDisallowedPushDBSweep(now, disallowedPushDBSweepInterval) {
		if err := purgeDisallowedPushSubscriptions(app, store); err != nil {
			app.Logger().Warn("trail live GC: purging disallowed push subscriptions failed; continuing", "error", err)
		}
	}

	nowStr := toPBDateTime(now).String()

	// 2. Mark expired temporary trail_reports as resolved (never touch permanent landmarks).
	expiredReports, err := app.FindRecordsByFilter(
		"trail_reports",
		"is_permanent = false && (condition_status = 'active' || condition_status = 'dry_or_closed') && expires_at != '' && expires_at < {:now}",
		"",
		0,
		0,
		dbx.Params{"now": nowStr},
	)
	if err != nil {
		return err
	}
	for _, rep := range expiredReports {
		if meta, ok := reportCategories[rep.GetString("category")]; ok && meta.IsPermanent {
			continue
		}
		rep.Set("condition_status", "resolved")
		if err := app.Save(rep); err != nil {
			return err
		}
		store.RemoveReport(rep.Id)
		if hub != nil {
			dto := toTrailReportDto(rep)
			hub.BroadcastReportUpdate(live.GeoTarget{
				TrailID:   dto.TrailID,
				Lat:       dto.Lat,
				Lon:       dto.Lon,
				HasCoords: true,
			}, dto)
		}
	}

	// 3. Active sos_alerts are NEVER closed by time: only the hiker or rescuers
	// close them explicitly.

	// 3b. Prune expired SOS tombstones (sosTombstoneTTL, 24h).
	if err := pruneSosTombstones(app, now); err != nil {
		return err
	}

	// 4. Clean up expired trail_groups (< now) and stale trail_group_members (< now - 2h).
	if err := cleanTrailGroupsGC(app, store, now); err != nil {
		return err
	}

	// 5. Purge expired env_hazards rows.
	if _, colErr := app.FindCachedCollectionByNameOrId("env_hazards"); colErr == nil {
		if _, err := app.DB().NewQuery(
			"DELETE FROM env_hazards WHERE expires_at != '' AND expires_at < {:now}",
		).Bind(dbx.Params{"now": nowStr}).Execute(); err != nil {
			return err
		}
	}

	return nil
}
