package routes

import (
	"cmp"
	"errors"
	"fmt"
	"io"
	"math"
	"net/http"
	"slices"
	"strconv"
	"strings"
	"sync"
	"time"
	"unicode/utf8"

	"github.com/pocketbase/dbx"
	"github.com/pocketbase/pocketbase/core"
	"github.com/pocketbase/pocketbase/tools/filesystem"
	"github.com/twpayne/go-polyline"

	"pocketbase/hooks"
	"pocketbase/internal/apierr"
	"pocketbase/services/live"
	"pocketbase/util"
)

const (
	maxTrailViewPhotoBytes     int64 = 5242880 // 5 MB
	highlightGpsVerifyMaxDistM       = 50.0
	highlightAutoHideReports         = 3
	minHighlightTipWords             = 4
	maxHighlightTipRunes             = 280
	maxTipsPerHighlight              = 10
)

var (
	errTrailViewPhotoEmpty       = errors.New("empty photo payload")
	errTrailViewPhotoTooLarge    = errors.New("photo exceeds 5 MB limit")
	errTrailViewUnsupportedPhoto = errors.New("photo must be JPEG, PNG, or WebP")
	errTrailViewCorruptContainer = errors.New("corrupt image container")
	errHighlightTargetNotFound   = errors.New("highlight vote target not found")
)

var allowedHighlightKinds = map[string]bool{
	"point":   true,
	"segment": true,
}

var allowedHighlightCategories = map[string]bool{
	"summit":        true,
	"viewpoint":     true,
	"spring":        true,
	"shelter":       true,
	"scrambling":    true,
	"exposed_ridge": true,
	"photo_spot":    true,
	"hazard":        true,
}

var allowedSeasonTags = map[string]bool{
	"spring": true,
	"summer": true,
	"autumn": true,
	"winter": true,
	"all":    true,
}

var seasonMonthsMap = map[string][]int{
	"winter": {12, 1, 2},
	"spring": {3, 4, 5},
	"summer": {6, 7, 8},
	"autumn": {9, 10, 11},
}

var voteTargetCollections = map[string]string{
	"highlight": "trail_highlights",
	"tip":       "trail_highlight_tips",
	"photo":     "trail_view_photos",
}

var allowedHighlightVotes = map[string]bool{
	"up":     true,
	"report": true,
}

type highlightRateLimiterGroup struct {
	Read   *live.SlidingWindowLimiter
	ReadIP *live.SlidingWindowLimiter
	Write  *live.SlidingWindowLimiter
	Vote   *live.SlidingWindowLimiter
}

var (
	highlightLimitersBySet sync.Map // map[*live.LiveRateLimiterSet]*highlightRateLimiterGroup
	defaultHighlightLimits = newHighlightRateLimiterGroup()
)

func newHighlightRateLimiterGroup() *highlightRateLimiterGroup {
	return &highlightRateLimiterGroup{
		Read:   live.NewSlidingWindowLimiter(60, time.Minute),
		ReadIP: live.NewSlidingWindowLimiter(180, time.Minute),
		Write:  live.NewSlidingWindowLimiter(25, 10*time.Minute),
		Vote:   live.NewSlidingWindowLimiter(40, 5*time.Minute),
	}
}

func highlightLimitersFor(set *live.LiveRateLimiterSet) *highlightRateLimiterGroup {
	if set == nil {
		return defaultHighlightLimits
	}
	if v, ok := highlightLimitersBySet.Load(set); ok {
		return v.(*highlightRateLimiterGroup)
	}
	fresh := newHighlightRateLimiterGroup()
	actual, _ := highlightLimitersBySet.LoadOrStore(set, fresh)
	return actual.(*highlightRateLimiterGroup)
}

// TrailHighlightTipDto is the wire representation of a community tip on a trail highlight.
type TrailHighlightTipDto struct {
	ID          string `json:"id"`
	HighlightID string `json:"highlightId"`
	Author      string `json:"author,omitempty"`
	AuthorName  string `json:"authorName,omitempty"`
	Tip         string `json:"tip"`
	SeasonTag   string `json:"seasonTag"`
	Upvotes     int    `json:"upvotes"`
	ReportCount int    `json:"reportCount"`
	GpsVerified bool   `json:"gpsVerified"`
	CreatedAt   string `json:"createdAt"`
}

// TrailHighlightDto is the wire representation of a trail highlight point or segment.
type TrailHighlightDto struct {
	ID                 string                 `json:"id"`
	TrailID            string                 `json:"trailId"`
	Kind               string                 `json:"kind"`
	Category           string                 `json:"category"`
	Title              string                 `json:"title"`
	Description        string                 `json:"description"`
	Lat                float64                `json:"lat"`
	Lon                float64                `json:"lon"`
	Ele                float64                `json:"ele"`
	AlongTrackStartM   float64                `json:"alongTrackStartM"`
	AlongTrackEndM     float64                `json:"alongTrackEndM"`
	Author             string                 `json:"author,omitempty"`
	AuthorName         string                 `json:"authorName,omitempty"`
	Upvotes            int                    `json:"upvotes"`
	ReportCount        int                    `json:"reportCount"`
	GpsVerified        bool                   `json:"gpsVerified"`
	PrivateLandWarning bool                   `json:"privateLandWarning"`
	Tips               []TrailHighlightTipDto `json:"tips"`
	CreatedAt          string                 `json:"createdAt"`
}

// TrailViewPhotoDto is the wire representation of a geolocated Trail View photo.
type TrailViewPhotoDto struct {
	ID            string  `json:"id"`
	TrailID       string  `json:"trailId"`
	HighlightID   string  `json:"highlightId,omitempty"`
	PhotoUrl      string  `json:"photoUrl"`
	PhotoThumbUrl string  `json:"photoThumbUrl"`
	Caption       string  `json:"caption"`
	Lat           float64 `json:"lat"`
	Lon           float64 `json:"lon"`
	Ele           float64 `json:"ele"`
	AlongTrackM   float64 `json:"alongTrackM"`
	CapturedMonth int     `json:"capturedMonth"`
	Season        string  `json:"season"`
	GpsVerified   bool    `json:"gpsVerified"`
	Upvotes       int     `json:"upvotes"`
	ReportCount   int     `json:"reportCount"`
	Author        string  `json:"author,omitempty"`
	AuthorName    string  `json:"authorName,omitempty"`
	CreatedAt     string  `json:"createdAt"`
}

type voteHighlightResponse struct {
	TargetType   string `json:"targetType"`
	TargetID     string `json:"targetId"`
	Vote         string `json:"vote"`
	Upvotes      int    `json:"upvotes"`
	ReportCount  int    `json:"reportCount"`
	Hidden       bool   `json:"hidden"`
	AlreadyVoted bool   `json:"alreadyVoted"`
}

func (h *TrailLiveHandler) resolveCallerIdentity(e *core.RequestEvent) (deviceHash, actorID string) {
	deviceHash = readDeviceHash(e.Request, false)
	actorID = strings.TrimSpace(e.Request.Header.Get("X-Actor-Id"))
	// On public routes, wrapPublicLiveRoute already stripped spoofed headers and
	// resolved X-Actor-Id when policy.resolveActor=true. On internal /live/* routes,
	// allow resolving from Authorization header if X-Actor-Id wasn't forwarded.
	if actorID == "" && !isTrustedPublicLiveRequest(e.Request) && strings.TrimSpace(e.Request.Header.Get("Authorization")) != "" {
		actorID = ResolveOptionalActorID(e, h.ActorCache)
	}
	return deviceHash, actorID
}

func (h *TrailLiveHandler) requireHighlightActorIdentity(e *core.RequestEvent) (deviceHash, actorID string, err error) {
	deviceHash, actorID = h.resolveCallerIdentity(e)
	if deviceHash == "" && actorID == "" {
		return "", "", e.BadRequestError("Missing X-Device-Hash header", nil)
	}
	return deviceHash, actorID, nil
}

func highlightActorKey(actorID, deviceHash string) string {
	if actorID != "" {
		return "actor:" + actorID
	}
	return "device:" + deviceHash
}

func recordCreatedRFC3339(rec *core.Record) string {
	if dt := rec.GetDateTime("created"); !dt.IsZero() {
		return dt.Time().UTC().Format(time.RFC3339)
	}
	return time.Now().UTC().Format(time.RFC3339)
}

func loadActorNamesMap(app core.App, authorIDs []string) map[string]string {
	unique := make([]string, 0, len(authorIDs))
	seen := make(map[string]struct{}, len(authorIDs))
	for _, id := range authorIDs {
		id = strings.TrimSpace(id)
		if id == "" {
			continue
		}
		if _, ok := seen[id]; ok {
			continue
		}
		seen[id] = struct{}{}
		unique = append(unique, id)
	}
	out := make(map[string]string, len(unique))
	if len(unique) == 0 {
		return out
	}
	recs, err := app.FindRecordsByIds("activitypub_actors", unique)
	if err != nil {
		return out
	}
	for _, r := range recs {
		name := strings.TrimSpace(r.GetString("preferred_username"))
		if name == "" {
			name = strings.TrimSpace(r.GetString("username"))
		}
		if name != "" {
			out[r.Id] = name
		}
	}
	return out
}

func monthToSeason(month int) string {
	switch month {
	case 12, 1, 2:
		return "winter"
	case 3, 4, 5:
		return "spring"
	case 6, 7, 8:
		return "summer"
	case 9, 10, 11:
		return "autumn"
	default:
		return "all"
	}
}

func trailViewPhotoURLs(recordID, photoFile string) (string, string) {
	cleaned := strings.TrimSpace(photoFile)
	if cleaned == "" || recordID == "" {
		return "", ""
	}
	full := "/api/v1/files/trail_view_photos/" + recordID + "/" + cleaned + "?thumb=600x0"
	thumb := "/api/v1/files/trail_view_photos/" + recordID + "/" + cleaned + "?thumb=300x300"
	return full, thumb
}

func toTrailHighlightTipDto(rec *core.Record, actorNames map[string]string) TrailHighlightTipDto {
	author := strings.TrimSpace(rec.GetString("author"))
	season := strings.TrimSpace(rec.GetString("season_tag"))
	if season == "" {
		season = "all"
	}
	return TrailHighlightTipDto{
		ID:          rec.Id,
		HighlightID: rec.GetString("highlight_id"),
		Author:      author,
		AuthorName:  actorNames[author],
		Tip:         rec.GetString("tip"),
		SeasonTag:   season,
		Upvotes:     rec.GetInt("upvotes"),
		ReportCount: rec.GetInt("report_count"),
		GpsVerified: rec.GetBool("gps_verified"),
		CreatedAt:   recordCreatedRFC3339(rec),
	}
}

func toTrailHighlightDto(rec *core.Record, tips []TrailHighlightTipDto, actorNames map[string]string) TrailHighlightDto {
	author := strings.TrimSpace(rec.GetString("author"))
	kind := strings.TrimSpace(rec.GetString("kind"))
	if kind == "" {
		kind = "point"
	}
	if tips == nil {
		tips = make([]TrailHighlightTipDto, 0)
	}
	return TrailHighlightDto{
		ID:                 rec.Id,
		TrailID:            rec.GetString("trail_id"),
		Kind:               kind,
		Category:           rec.GetString("category"),
		Title:              rec.GetString("title"),
		Description:        rec.GetString("description"),
		Lat:                rec.GetFloat("lat"),
		Lon:                rec.GetFloat("lon"),
		Ele:                rec.GetFloat("ele"),
		AlongTrackStartM:   rec.GetFloat("along_track_start_m"),
		AlongTrackEndM:     rec.GetFloat("along_track_end_m"),
		Author:             author,
		AuthorName:         actorNames[author],
		Upvotes:            rec.GetInt("upvotes"),
		ReportCount:        rec.GetInt("report_count"),
		GpsVerified:        rec.GetBool("gps_verified"),
		PrivateLandWarning: rec.GetBool("private_land_warning"),
		Tips:               tips,
		CreatedAt:          recordCreatedRFC3339(rec),
	}
}

func toTrailViewPhotoDto(rec *core.Record, actorNames map[string]string) TrailViewPhotoDto {
	author := strings.TrimSpace(rec.GetString("author"))
	month := rec.GetInt("captured_month")
	fullURL, thumbURL := trailViewPhotoURLs(rec.Id, rec.GetString("photo"))
	return TrailViewPhotoDto{
		ID:            rec.Id,
		TrailID:       rec.GetString("trail_id"),
		HighlightID:   rec.GetString("highlight_id"),
		PhotoUrl:      fullURL,
		PhotoThumbUrl: thumbURL,
		Caption:       rec.GetString("caption"),
		Lat:           rec.GetFloat("lat"),
		Lon:           rec.GetFloat("lon"),
		Ele:           rec.GetFloat("ele"),
		AlongTrackM:   rec.GetFloat("along_track_m"),
		CapturedMonth: month,
		Season:        monthToSeason(month),
		GpsVerified:   rec.GetBool("gps_verified"),
		Upvotes:       rec.GetInt("upvotes"),
		ReportCount:   rec.GetInt("report_count"),
		Author:        author,
		AuthorName:    actorNames[author],
		CreatedAt:     recordCreatedRFC3339(rec),
	}
}

func hasVerifiedSummitLogOnTrail(app core.App, trailID, actorID string) bool {
	if app == nil || trailID == "" || actorID == "" {
		return false
	}
	recs, err := app.FindRecordsByFilter(
		"summit_logs",
		"trail = {:trail} && author = {:author} && (gps_verified = true || ascent_verified = true)",
		"",
		1,
		0,
		dbx.Params{"trail": trailID, "author": actorID},
	)
	return err == nil && len(recs) > 0
}

func loadTrailTrackCoords(app core.App, store *live.LiveMemoryStore, trailID string) [][2]float64 {
	if app == nil || trailID == "" {
		return nil
	}
	if store != nil {
		if cached, ok := store.GetTrailCorridor(trailID); ok && len(cached) >= 2 {
			return cached
		}
	}
	trailRec, err := app.FindRecordById("trails", trailID)
	if err != nil || trailRec == nil {
		return nil
	}
	// Prefer pre-simplified trails.polyline (10m tolerance, well inside 50m GPS verify radius)
	// and populate the shared bounded corridor LRU so writes avoid XML-parsing GPX from disk.
	if poly := strings.TrimSpace(trailRec.GetString("polyline")); poly != "" {
		if decoded, _, decErr := polyline.DecodeCoords([]byte(poly)); decErr == nil && len(decoded) >= 2 {
			out := make([][2]float64, len(decoded))
			for i, pt := range decoded {
				out[i] = [2]float64{pt[0], pt[1]}
			}
			if store != nil {
				store.PutTrailCorridor(trailID, out)
			}
			return out
		}
	}
	if pts, gpxErr := hooks.ReadRecordGPXPoints(app, trailRec); gpxErr == nil && len(pts) > 0 {
		out := make([][2]float64, 0, len(pts))
		for _, p := range pts {
			if !math.IsNaN(p.Lat) && !math.IsInf(p.Lat, 0) && !math.IsNaN(p.Lon) && !math.IsInf(p.Lon, 0) {
				out = append(out, [2]float64{p.Lat, p.Lon})
			}
		}
		if len(out) > 0 {
			if store != nil {
				store.PutTrailCorridor(trailID, out)
			}
			return out
		}
	}
	return nil
}

func projectPointOntoTrack(pts [][2]float64, lat, lon float64) (minDistM float64, alongTrackM float64, ok bool) {
	if len(pts) == 0 {
		return 0, -1, false
	}
	if len(pts) == 1 {
		return util.HaversineDistanceMeters(lat, lon, pts[0][0], pts[0][1]), 0, true
	}

	cumDistM := 0.0
	bestDistM := math.Inf(1)
	bestAlongM := 0.0

	for i := 1; i < len(pts); i++ {
		a, b := pts[i-1], pts[i]
		segLen := util.HaversineDistanceMeters(a[0], a[1], b[0], b[1])
		cosLat := math.Max(0.01, math.Cos(a[0]*math.Pi/180.0))

		bx := (b[1] - a[1]) * cosLat
		by := b[0] - a[0]
		px := (lon - a[1]) * cosLat
		py := lat - a[0]

		ab2 := bx*bx + by*by
		t := 0.0
		if ab2 > 0 {
			t = (px*bx + py*by) / ab2
			if t < 0 {
				t = 0
			} else if t > 1 {
				t = 1
			}
		}
		projLat := a[0] + t*(b[0]-a[0])
		projLon := a[1] + t*(b[1]-a[1])
		d := util.HaversineDistanceMeters(lat, lon, projLat, projLon)
		if d < bestDistM {
			bestDistM = d
			bestAlongM = cumDistM + t*segLen
		}
		cumDistM += segLen
	}
	return bestDistM, bestAlongM, true
}

// evaluateTrailGpsVerification determines gps_verified strictly server-side:
// true iff author has a verified summit_log on trailID OR coordinate is <= 50 m
// from the trail track. Client-supplied gpsVerified flags are never trusted.
func evaluateTrailGpsVerification(app core.App, store *live.LiveMemoryStore, trailID, actorID string, lat, lon float64, hasCoords bool) (gpsVerified bool, alongTrackM float64) {
	alongTrackM = -1.0
	verifiedByLog := hasVerifiedSummitLogOnTrail(app, trailID, actorID)

	verifiedByProximity := false
	if hasCoords {
		if trackPts := loadTrailTrackCoords(app, store, trailID); len(trackPts) > 0 {
			if minDistM, projAlongM, ok := projectPointOntoTrack(trackPts, lat, lon); ok {
				alongTrackM = math.Round(projAlongM*100) / 100
				if minDistM <= highlightGpsVerifyMaxDistM {
					verifiedByProximity = true
				}
			}
		}
	}

	return verifiedByLog || verifiedByProximity, alongTrackM
}

func validateAndSanitizeTip(raw string) (string, error) {
	clean := sanitizePlainText(raw, 0)
	if len(strings.Fields(clean)) < minHighlightTipWords {
		return "", errors.New("tip must contain at least 4 words")
	}
	if utf8.RuneCountInString(clean) > maxHighlightTipRunes {
		return "", errors.New("tip must not exceed 280 characters")
	}
	return clean, nil
}

func sanitizeFiniteFloat(ptr *float64, fallback float64) float64 {
	if ptr == nil || math.IsNaN(*ptr) || math.IsInf(*ptr, 0) {
		return fallback
	}
	return *ptr
}

// GetTrailHighlights handles GET /live/trail/{id}/highlights and /api/v1/live/trail/{id}/highlights.
func (h *TrailLiveHandler) GetTrailHighlights(e *core.RequestEvent) error {
	if err := verifyLiveInternalSecret(e); err != nil {
		return err
	}
	trailID := strings.TrimSpace(e.Request.PathValue("id"))
	if trailID == "" {
		return e.BadRequestError("Missing trail id", nil)
	}

	hlRecords, err := e.App.FindRecordsByFilter(
		"trail_highlights",
		"trail_id = {:trailId} && hidden = false",
		"",
		500,
		0,
		dbx.Params{"trailId": trailID},
	)
	if err != nil {
		return err
	}

	slices.SortFunc(hlRecords, func(a, b *core.Record) int {
		if ua, ub := a.GetInt("upvotes"), b.GetInt("upvotes"); ua != ub {
			return cmp.Compare(ub, ua)
		}
		if aa, ab := a.GetFloat("along_track_start_m"), b.GetFloat("along_track_start_m"); aa != ab {
			return cmp.Compare(aa, ab)
		}
		if ca, cb := a.GetDateTime("created").Time(), b.GetDateTime("created").Time(); !ca.Equal(cb) {
			if ca.After(cb) {
				return -1
			}
			return 1
		}
		return cmp.Compare(a.Id, b.Id)
	})

	authorIDs := make([]string, 0, len(hlRecords)*2)
	hlIDs := make([]any, 0, len(hlRecords))
	for _, r := range hlRecords {
		hlIDs = append(hlIDs, r.Id)
		if a := strings.TrimSpace(r.GetString("author")); a != "" {
			authorIDs = append(authorIDs, a)
		}
	}

	tipsByHighlight := make(map[string][]*core.Record, len(hlRecords))
	if len(hlIDs) > 0 {
		// Bound tips per highlight in SQL using ROW_NUMBER() so we never hydrate
		// unbounded tip rows or look up authors for discarded tips.
		placeholders := make([]string, len(hlIDs))
		params := dbx.Params{"maxTips": maxTipsPerHighlight}
		for i, id := range hlIDs {
			key := fmt.Sprintf("h%d", i)
			placeholders[i] = "{:" + key + "}"
			params[key] = id
		}
		type tipIDRow struct {
			ID string `db:"id"`
		}
		var rankedTipIDs []tipIDRow
		qSQL := "SELECT id FROM (" +
			"SELECT id, ROW_NUMBER() OVER (PARTITION BY highlight_id ORDER BY upvotes DESC, created DESC, id ASC) AS rn " +
			"FROM trail_highlight_tips WHERE hidden = 0 AND highlight_id IN (" + strings.Join(placeholders, ",") + ")" +
			") WHERE rn <= {:maxTips}"
		if tipErr := e.App.DB().NewQuery(qSQL).Bind(params).All(&rankedTipIDs); tipErr != nil {
			return tipErr
		}
		if len(rankedTipIDs) > 0 {
			ids := make([]string, len(rankedTipIDs))
			for i, row := range rankedTipIDs {
				ids[i] = row.ID
			}
			tipRecords, tipErr := e.App.FindRecordsByIds("trail_highlight_tips", ids)
			if tipErr != nil {
				return tipErr
			}
			for _, tr := range tipRecords {
				hid := tr.GetString("highlight_id")
				tipsByHighlight[hid] = append(tipsByHighlight[hid], tr)
				if a := strings.TrimSpace(tr.GetString("author")); a != "" {
					authorIDs = append(authorIDs, a)
				}
			}
		}
	}

	actorNames := loadActorNamesMap(e.App, authorIDs)

	dtos := make([]TrailHighlightDto, 0, len(hlRecords))
	for _, hlRec := range hlRecords {
		rawTips := tipsByHighlight[hlRec.Id]
		slices.SortFunc(rawTips, func(a, b *core.Record) int {
			if ua, ub := a.GetInt("upvotes"), b.GetInt("upvotes"); ua != ub {
				return cmp.Compare(ub, ua)
			}
			if ca, cb := a.GetDateTime("created").Time(), b.GetDateTime("created").Time(); !ca.Equal(cb) {
				if ca.After(cb) {
					return -1
				}
				return 1
			}
			return cmp.Compare(a.Id, b.Id)
		})
		limit := min(maxTipsPerHighlight, len(rawTips))
		tipDtos := make([]TrailHighlightTipDto, 0, limit)
		for i := 0; i < limit; i++ {
			tipDtos = append(tipDtos, toTrailHighlightTipDto(rawTips[i], actorNames))
		}
		dtos = append(dtos, toTrailHighlightDto(hlRec, tipDtos, actorNames))
	}

	viewCount, err := e.App.CountRecords(
		"trail_view_photos",
		dbx.NewExp("trail_id = {:trailId} AND hidden = 0", dbx.Params{"trailId": trailID}),
	)
	if err != nil {
		return err
	}

	return e.JSON(http.StatusOK, map[string]any{
		"trailId":        trailID,
		"highlights":     dtos,
		"trailViewCount": viewCount,
	})
}

type createHighlightRequest struct {
	Kind               string   `json:"kind"`
	Category           string   `json:"category"`
	Title              string   `json:"title"`
	Description        string   `json:"description"`
	Lat                *float64 `json:"lat"`
	Lon                *float64 `json:"lon"`
	Ele                *float64 `json:"ele"`
	AlongTrackStartM   *float64 `json:"alongTrackStartM"`
	AlongTrackEndM     *float64 `json:"alongTrackEndM"`
	PrivateLandWarning bool     `json:"privateLandWarning"`
	Tip                string   `json:"tip"`
	SeasonTag          string   `json:"seasonTag"`
	GpsVerified        bool     `json:"gpsVerified"` // deliberately ignored
}

// CreateTrailHighlight handles POST /live/trail/{id}/highlights and /api/v1/live/trail/{id}/highlights.
func (h *TrailLiveHandler) CreateTrailHighlight(e *core.RequestEvent) error {
	if err := verifyLiveInternalSecret(e); err != nil {
		return err
	}
	deviceHash, actorID, err := h.requireHighlightActorIdentity(e)
	if err != nil {
		return err
	}
	trailID := strings.TrimSpace(e.Request.PathValue("id"))
	if trailID == "" {
		return e.BadRequestError("Missing trail id", nil)
	}

	var req createHighlightRequest
	if err := e.BindBody(&req); err != nil {
		return e.BadRequestError("Invalid JSON body", err)
	}
	if err := validateLatLon(req.Lat, req.Lon); err != nil {
		return e.BadRequestError(err.Error(), nil)
	}

	kind := strings.TrimSpace(req.Kind)
	if kind == "" {
		kind = "point"
	}
	if !allowedHighlightKinds[kind] {
		return e.BadRequestError("Invalid highlight kind", nil)
	}

	category := strings.TrimSpace(req.Category)
	if !allowedHighlightCategories[category] {
		return e.BadRequestError("Invalid highlight category", nil)
	}

	cleanTitle := sanitizePlainText(req.Title, 100)
	cleanDesc := sanitizePlainText(req.Description, 400)

	var cleanTip string
	hasTip := strings.TrimSpace(req.Tip) != ""
	seasonTag := strings.ToLower(strings.TrimSpace(req.SeasonTag))
	if seasonTag == "" {
		seasonTag = "all"
	}
	if hasTip {
		validatedTip, tipErr := validateAndSanitizeTip(req.Tip)
		if tipErr != nil {
			return e.BadRequestError(tipErr.Error(), nil)
		}
		if !allowedSeasonTags[seasonTag] {
			return e.BadRequestError("Invalid seasonTag", nil)
		}
		cleanTip = validatedTip
	}

	gpsVerified, computedAlongM := evaluateTrailGpsVerification(e.App, h.memoryStore(), trailID, actorID, *req.Lat, *req.Lon, true)

	alongStart := sanitizeFiniteFloat(req.AlongTrackStartM, -1.0)
	if alongStart < 0 {
		if computedAlongM >= 0 {
			alongStart = computedAlongM
		} else {
			alongStart = 0
		}
	}
	alongEnd := sanitizeFiniteFloat(req.AlongTrackEndM, -1.0)
	if alongEnd < 0 {
		alongEnd = alongStart
	}
	if kind == "segment" && alongEnd < alongStart {
		alongStart, alongEnd = alongEnd, alongStart
	}

	ele := sanitizeFiniteFloat(req.Ele, 0.0)

	hlCol, err := e.App.FindCachedCollectionByNameOrId("trail_highlights")
	if err != nil {
		return err
	}
	tipsCol, err := e.App.FindCachedCollectionByNameOrId("trail_highlight_tips")
	if err != nil {
		return err
	}

	var hlRec *core.Record
	var tipRec *core.Record
	if txErr := e.App.RunInTransaction(func(txApp core.App) error {
		hlRec = core.NewRecord(hlCol)
		hlRec.Set("trail_id", trailID)
		hlRec.Set("kind", kind)
		hlRec.Set("category", category)
		hlRec.Set("title", cleanTitle)
		hlRec.Set("description", cleanDesc)
		hlRec.Set("lat", *req.Lat)
		hlRec.Set("lon", *req.Lon)
		hlRec.Set("ele", ele)
		hlRec.Set("along_track_start_m", alongStart)
		hlRec.Set("along_track_end_m", alongEnd)
		hlRec.Set("author", actorID)
		hlRec.Set("device_hash", deviceHash)
		hlRec.Set("upvotes", 0)
		hlRec.Set("gps_verified", gpsVerified)
		hlRec.Set("private_land_warning", req.PrivateLandWarning)
		hlRec.Set("report_count", 0)
		hlRec.Set("hidden", false)
		if err := txApp.Save(hlRec); err != nil {
			return err
		}

		if hasTip {
			tipRec = core.NewRecord(tipsCol)
			tipRec.Set("highlight_id", hlRec.Id)
			tipRec.Set("author", actorID)
			tipRec.Set("device_hash", deviceHash)
			tipRec.Set("tip", cleanTip)
			tipRec.Set("season_tag", seasonTag)
			tipRec.Set("upvotes", 0)
			tipRec.Set("report_count", 0)
			tipRec.Set("hidden", false)
			tipRec.Set("gps_verified", gpsVerified)
			if err := txApp.Save(tipRec); err != nil {
				return err
			}
		}
		return nil
	}); txErr != nil {
		return txErr
	}

	actorNames := loadActorNamesMap(e.App, []string{actorID})
	tips := make([]TrailHighlightTipDto, 0, 1)
	var tipDtoPtr *TrailHighlightTipDto
	if tipRec != nil {
		tDto := toTrailHighlightTipDto(tipRec, actorNames)
		tips = append(tips, tDto)
		tipDtoPtr = &tDto
	}

	resp := map[string]any{
		"highlight": toTrailHighlightDto(hlRec, tips, actorNames),
	}
	if tipDtoPtr != nil {
		resp["tip"] = tipDtoPtr
	}
	return e.JSON(http.StatusOK, resp)
}

type createHighlightTipRequest struct {
	Tip         string   `json:"tip"`
	SeasonTag   string   `json:"seasonTag"`
	Lat         *float64 `json:"lat"`
	Lon         *float64 `json:"lon"`
	GpsVerified bool     `json:"gpsVerified"` // deliberately ignored
}

// CreateHighlightTip handles POST /live/highlights/{id}/tips and /api/v1/live/highlights/{id}/tips.
func (h *TrailLiveHandler) CreateHighlightTip(e *core.RequestEvent) error {
	if err := verifyLiveInternalSecret(e); err != nil {
		return err
	}
	deviceHash, actorID, err := h.requireHighlightActorIdentity(e)
	if err != nil {
		return err
	}
	highlightID := strings.TrimSpace(e.Request.PathValue("id"))
	if highlightID == "" {
		return e.BadRequestError("Missing highlight id", nil)
	}

	hlRec, err := e.App.FindRecordById("trail_highlights", highlightID)
	if err != nil || hlRec == nil || hlRec.GetBool("hidden") {
		return e.NotFoundError("Highlight not found", nil)
	}

	var req createHighlightTipRequest
	if err := e.BindBody(&req); err != nil {
		return e.BadRequestError("Invalid JSON body", err)
	}

	cleanTip, tipErr := validateAndSanitizeTip(req.Tip)
	if tipErr != nil {
		return e.BadRequestError(tipErr.Error(), nil)
	}

	seasonTag := strings.ToLower(strings.TrimSpace(req.SeasonTag))
	if seasonTag == "" {
		seasonTag = "all"
	}
	if !allowedSeasonTags[seasonTag] {
		return e.BadRequestError("Invalid seasonTag", nil)
	}

	var lat, lon float64
	hasCoords := false
	if req.Lat != nil && req.Lon != nil {
		if err := validateLatLon(req.Lat, req.Lon); err != nil {
			return e.BadRequestError(err.Error(), nil)
		}
		lat = *req.Lat
		lon = *req.Lon
		hasCoords = true
	}

	gpsVerified, _ := evaluateTrailGpsVerification(
		e.App,
		h.memoryStore(),
		hlRec.GetString("trail_id"),
		actorID,
		lat,
		lon,
		hasCoords,
	)

	tipsCol, err := e.App.FindCachedCollectionByNameOrId("trail_highlight_tips")
	if err != nil {
		return err
	}

	tipRec := core.NewRecord(tipsCol)
	tipRec.Set("highlight_id", hlRec.Id)
	tipRec.Set("author", actorID)
	tipRec.Set("device_hash", deviceHash)
	tipRec.Set("tip", cleanTip)
	tipRec.Set("season_tag", seasonTag)
	tipRec.Set("upvotes", 0)
	tipRec.Set("report_count", 0)
	tipRec.Set("hidden", false)
	tipRec.Set("gps_verified", gpsVerified)
	if err := e.App.Save(tipRec); err != nil {
		return err
	}

	actorNames := loadActorNamesMap(e.App, []string{actorID})
	return e.JSON(http.StatusOK, map[string]any{
		"tip": toTrailHighlightTipDto(tipRec, actorNames),
	})
}

// GetTrailView handles GET /live/trail/{id}/trail-view and /api/v1/live/trail/{id}/trail-view.
func (h *TrailLiveHandler) GetTrailView(e *core.RequestEvent) error {
	if err := verifyLiveInternalSecret(e); err != nil {
		return err
	}
	trailID := strings.TrimSpace(e.Request.PathValue("id"))
	if trailID == "" {
		return e.BadRequestError("Missing trail id", nil)
	}

	season := strings.ToLower(strings.TrimSpace(e.Request.URL.Query().Get("season")))
	if season == "" {
		season = "all"
	}
	if !allowedSeasonTags[season] {
		return e.BadRequestError("Invalid season filter", nil)
	}

	query := e.App.RecordQuery("trail_view_photos").
		AndWhere(dbx.HashExp{"trail_id": trailID}).
		AndWhere(dbx.NewExp("hidden = 0"))

	if months, ok := seasonMonthsMap[season]; ok {
		vals := make([]any, len(months))
		for i, m := range months {
			vals[i] = m
		}
		query = query.AndWhere(dbx.In("captured_month", vals...))
	}

	var photoRecs []*core.Record
	if err := query.All(&photoRecs); err != nil {
		return err
	}

	slices.SortFunc(photoRecs, func(a, b *core.Record) int {
		if aa, ab := a.GetFloat("along_track_m"), b.GetFloat("along_track_m"); aa != ab {
			return cmp.Compare(aa, ab)
		}
		if ua, ub := a.GetInt("upvotes"), b.GetInt("upvotes"); ua != ub {
			return cmp.Compare(ub, ua)
		}
		if ca, cb := a.GetDateTime("created").Time(), b.GetDateTime("created").Time(); !ca.Equal(cb) {
			if ca.After(cb) {
				return -1
			}
			return 1
		}
		return cmp.Compare(a.Id, b.Id)
	})

	authorIDs := make([]string, 0, len(photoRecs))
	for _, r := range photoRecs {
		if a := strings.TrimSpace(r.GetString("author")); a != "" {
			authorIDs = append(authorIDs, a)
		}
	}
	actorNames := loadActorNamesMap(e.App, authorIDs)

	dtos := make([]TrailViewPhotoDto, 0, len(photoRecs))
	for _, rec := range photoRecs {
		dtos = append(dtos, toTrailViewPhotoDto(rec, actorNames))
	}

	return e.JSON(http.StatusOK, map[string]any{
		"trailId": trailID,
		"season":  season,
		"photos":  dtos,
	})
}

// CreateTrailViewPhoto handles POST /live/trail/{id}/trail-view and /api/v1/live/trail/{id}/trail-view.
func (h *TrailLiveHandler) CreateTrailViewPhoto(e *core.RequestEvent) error {
	if err := verifyLiveInternalSecret(e); err != nil {
		return err
	}
	deviceHash, actorID, err := h.requireHighlightActorIdentity(e)
	if err != nil {
		return err
	}
	trailID := strings.TrimSpace(e.Request.PathValue("id"))
	if trailID == "" {
		return e.BadRequestError("Missing trail id", nil)
	}

	ct := strings.ToLower(e.Request.Header.Get("Content-Type"))
	if !strings.HasPrefix(ct, "multipart/form-data") {
		return e.BadRequestError("Content-Type must be multipart/form-data", nil)
	}

	if e.Response != nil && e.Request.Body != nil {
		e.Request.Body = http.MaxBytesReader(e.Response, e.Request.Body, maxTrailViewPhotoBytes+256*1024)
	}
	if err := e.Request.ParseMultipartForm(maxTrailViewPhotoBytes + 64*1024); err != nil {
		var maxErr *http.MaxBytesError
		if errors.As(err, &maxErr) {
			return apierr.Write(e, http.StatusRequestEntityTooLarge, "payload_too_large", "request_body_too_large", nil)
		}
		return e.BadRequestError("Invalid multipart form", err)
	}

	parseOptFloat := func(keys ...string) (*float64, error) {
		for _, k := range keys {
			raw := strings.TrimSpace(e.Request.FormValue(k))
			if raw == "" {
				continue
			}
			v, pErr := strconv.ParseFloat(raw, 64)
			if pErr != nil {
				return nil, pErr
			}
			return &v, nil
		}
		return nil, nil
	}

	latPtr, errLat := parseOptFloat("lat")
	lonPtr, errLon := parseOptFloat("lon")
	if errLat != nil || errLon != nil {
		return e.BadRequestError("Invalid coordinates", nil)
	}
	if err := validateLatLon(latPtr, lonPtr); err != nil {
		return e.BadRequestError(err.Error(), nil)
	}
	elePtr, errEle := parseOptFloat("ele")
	if errEle != nil {
		return e.BadRequestError("Invalid elevation", nil)
	}
	alongPtr, errAlong := parseOptFloat("alongTrackM", "along_track_m")
	if errAlong != nil {
		return e.BadRequestError("Invalid alongTrackM", nil)
	}

	monthRaw := strings.TrimSpace(e.Request.FormValue("capturedMonth"))
	if monthRaw == "" {
		monthRaw = strings.TrimSpace(e.Request.FormValue("captured_month"))
	}
	capturedMonth, monthErr := strconv.Atoi(monthRaw)
	if monthErr != nil || capturedMonth < 1 || capturedMonth > 12 {
		return e.BadRequestError("captured_month must be between 1 and 12", nil)
	}

	highlightID := strings.TrimSpace(e.Request.FormValue("highlightId"))
	if highlightID == "" {
		highlightID = strings.TrimSpace(e.Request.FormValue("highlight_id"))
	}
	if highlightID != "" {
		hlRec, findErr := e.App.FindRecordById("trail_highlights", highlightID)
		if findErr != nil || hlRec == nil || hlRec.GetBool("hidden") || hlRec.GetString("trail_id") != trailID {
			return e.BadRequestError("Invalid highlightId", nil)
		}
	}

	f, _, fErr := e.Request.FormFile("photo")
	if fErr != nil || f == nil {
		return e.BadRequestError("photo file is required", nil)
	}
	defer f.Close()

	limited := io.LimitReader(f, maxTrailViewPhotoBytes+1)
	rawBytes, rErr := io.ReadAll(limited)
	if rErr != nil {
		var maxErr *http.MaxBytesError
		if errors.As(rErr, &maxErr) {
			return apierr.Write(e, http.StatusRequestEntityTooLarge, "payload_too_large", "request_body_too_large", nil)
		}
		return e.BadRequestError("Failed reading photo", rErr)
	}
	cleanBytes, ext, _, sErr := stripTrailViewPhotoMetadata(rawBytes)
	if sErr != nil {
		if errors.Is(sErr, errTrailViewPhotoTooLarge) {
			return apierr.Write(e, http.StatusRequestEntityTooLarge, "payload_too_large", "request_body_too_large", nil)
		}
		return e.BadRequestError(sErr.Error(), nil)
	}
	pbFile, nErr := filesystem.NewFileFromBytes(cleanBytes, "trailview"+ext)
	if nErr != nil {
		return e.BadRequestError("Invalid photo file", nErr)
	}

	gpsVerified, computedAlongM := evaluateTrailGpsVerification(e.App, h.memoryStore(), trailID, actorID, *latPtr, *lonPtr, true)
	alongTrackM := sanitizeFiniteFloat(alongPtr, -1.0)
	if alongTrackM < 0 {
		if computedAlongM >= 0 {
			alongTrackM = computedAlongM
		} else {
			alongTrackM = 0
		}
	}
	ele := sanitizeFiniteFloat(elePtr, 0.0)
	cleanCaption := sanitizePlainText(e.Request.FormValue("caption"), 160)

	photosCol, err := e.App.FindCachedCollectionByNameOrId("trail_view_photos")
	if err != nil {
		return err
	}

	rec := core.NewRecord(photosCol)
	rec.Set("trail_id", trailID)
	rec.Set("highlight_id", highlightID)
	rec.Set("photo", pbFile)
	rec.Set("caption", cleanCaption)
	rec.Set("lat", *latPtr)
	rec.Set("lon", *lonPtr)
	rec.Set("ele", ele)
	rec.Set("along_track_m", alongTrackM)
	rec.Set("captured_month", capturedMonth)
	rec.Set("gps_verified", gpsVerified)
	rec.Set("upvotes", 0)
	rec.Set("report_count", 0)
	rec.Set("hidden", false)
	rec.Set("author", actorID)
	rec.Set("device_hash", deviceHash)
	if err := e.App.Save(rec); err != nil {
		return err
	}

	actorNames := loadActorNamesMap(e.App, []string{actorID})
	return e.JSON(http.StatusOK, map[string]any{
		"photo": toTrailViewPhotoDto(rec, actorNames),
	})
}

type voteHighlightRequest struct {
	TargetType string `json:"targetType"`
	TargetID   string `json:"targetId"`
	Vote       string `json:"vote"`
	Reason     string `json:"reason"`
}

// VoteHighlight handles POST /live/highlights/vote and /api/v1/live/highlights/vote.
func (h *TrailLiveHandler) VoteHighlight(e *core.RequestEvent) error {
	if err := verifyLiveInternalSecret(e); err != nil {
		return err
	}
	deviceHash, actorID, err := h.requireHighlightActorIdentity(e)
	if err != nil {
		return err
	}

	var req voteHighlightRequest
	if err := e.BindBody(&req); err != nil {
		return e.BadRequestError("Invalid JSON body", err)
	}

	targetType := strings.TrimSpace(req.TargetType)
	targetColName, okTarget := voteTargetCollections[targetType]
	if !okTarget {
		return e.BadRequestError("Invalid targetType", nil)
	}
	targetID := strings.TrimSpace(req.TargetID)
	if targetID == "" {
		return e.BadRequestError("Missing targetId", nil)
	}
	vote := strings.TrimSpace(req.Vote)
	if !allowedHighlightVotes[vote] {
		return e.BadRequestError("Invalid vote type", nil)
	}
	cleanReason := sanitizePlainText(req.Reason, 120)
	actorKey := highlightActorKey(actorID, deviceHash)

	votesCol, err := e.App.FindCachedCollectionByNameOrId("trail_highlight_votes")
	if err != nil {
		return err
	}

	var resp voteHighlightResponse
	txErr := e.App.RunInTransaction(func(txApp core.App) error {
		targetRec, findErr := txApp.FindRecordById(targetColName, targetID)
		if findErr != nil || targetRec == nil {
			return errHighlightTargetNotFound
		}

		existingVote, vErr := txApp.FindFirstRecordByFilter(
			"trail_highlight_votes",
			"target_type = {:tt} && target_id = {:tid} && actor_key = {:ak}",
			dbx.Params{"tt": targetType, "tid": targetID, "ak": actorKey},
		)

		alreadyVoted := false
		if vErr == nil && existingVote != nil {
			if existingVote.GetString("vote") == vote {
				alreadyVoted = true
				if cleanReason != "" && existingVote.GetString("reason") != cleanReason {
					existingVote.Set("reason", cleanReason)
					if err := txApp.Save(existingVote); err != nil {
						return err
					}
				}
			} else {
				existingVote.Set("vote", vote)
				existingVote.Set("reason", cleanReason)
				if err := txApp.Save(existingVote); err != nil {
					return err
				}
			}
		} else {
			voteRec := core.NewRecord(votesCol)
			voteRec.Set("target_type", targetType)
			voteRec.Set("target_id", targetID)
			voteRec.Set("actor_key", actorKey)
			voteRec.Set("vote", vote)
			voteRec.Set("reason", cleanReason)
			if err := txApp.Save(voteRec); err != nil {
				return err
			}
		}

		allVotes, listErr := txApp.FindRecordsByFilter(
			"trail_highlight_votes",
			"target_type = {:tt} && target_id = {:tid}",
			"",
			0,
			0,
			dbx.Params{"tt": targetType, "tid": targetID},
		)
		if listErr != nil {
			return listErr
		}

		upvotes := 0
		reportCount := 0
		for _, v := range allVotes {
			switch v.GetString("vote") {
			case "up":
				upvotes++
			case "report":
				reportCount++
			}
		}

		hidden := targetRec.GetBool("hidden") || reportCount >= highlightAutoHideReports
		targetRec.Set("upvotes", upvotes)
		targetRec.Set("report_count", reportCount)
		targetRec.Set("hidden", hidden)
		if err := txApp.Save(targetRec); err != nil {
			return err
		}

		resp = voteHighlightResponse{
			TargetType:   targetType,
			TargetID:     targetID,
			Vote:         vote,
			Upvotes:      upvotes,
			ReportCount:  reportCount,
			Hidden:       hidden,
			AlreadyVoted: alreadyVoted,
		}
		return nil
	})
	if txErr != nil {
		if errors.Is(txErr, errHighlightTargetNotFound) {
			return e.NotFoundError("Target not found", nil)
		}
		return txErr
	}

	return e.JSON(http.StatusOK, resp)
}

func stripTrailViewPhotoMetadata(raw []byte) (clean []byte, ext string, mimeType string, err error) {
	clean, ext, mimeType, err = util.StripImageMetadataWithOptions(
		raw,
		int(maxTrailViewPhotoBytes),
		true,
		true,
	)
	if err != nil {
		switch {
		case errors.Is(err, util.ErrPhotoEmpty):
			return nil, "", "", errTrailViewPhotoEmpty
		case errors.Is(err, util.ErrPhotoTooLarge):
			return nil, "", "", errTrailViewPhotoTooLarge
		case errors.Is(err, util.ErrUnsupportedPhoto):
			return nil, "", "", errTrailViewUnsupportedPhoto
		case errors.Is(err, util.ErrCorruptContainer):
			return nil, "", "", errTrailViewCorruptContainer
		default:
			return nil, "", "", err
		}
	}
	return clean, ext, mimeType, nil
}
