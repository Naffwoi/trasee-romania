package routes

import (
	"database/sql"
	"encoding/base64"
	"encoding/json"
	"errors"
	"fmt"
	"math"
	"net/http"
	"strconv"
	"strings"

	"pocketbase/hooks"
	"pocketbase/internal/apierr"
	"pocketbase/util"

	"github.com/pocketbase/dbx"
	"github.com/pocketbase/pocketbase/core"
	"github.com/pocketbase/pocketbase/tools/types"
	"github.com/twpayne/go-polyline"
)

const (
	defaultCommunityReelsLimit    = 20
	maxCommunityReelsLimit        = 50
	defaultCommunityNearbyRadiusM = 50000.0
	minCommunityNearbyRadiusM     = 1000.0
	maxCommunityNearbyRadiusM     = 500000.0
)

// CommunityReelItemDto is the JSON row returned by GET /community/reels.
type CommunityReelItemDto struct {
	ID             string   `json:"id"`
	SummitLogID    string   `json:"summitLogId"`
	TrailID        string   `json:"trailId"`
	TrailName      string   `json:"trailName"`
	Location       string   `json:"location"`
	PhotoURL       string   `json:"photoUrl"`
	PhotoIndex     int      `json:"photoIndex"`
	PhotoCount     int      `json:"photoCount"`
	Polyline       string   `json:"polyline"`
	ShowStart      bool     `json:"showStart"`
	ActivityType   string   `json:"activityType"`
	AuthorID       string   `json:"authorId"`
	AuthorName     string   `json:"authorName"`
	AuthorHandle   string   `json:"authorHandle"`
	AuthorAvatar   string   `json:"authorAvatar"`
	Created        string   `json:"created"`
	DistanceM      *float64 `json:"distanceM,omitempty"`
	ElevationGainM *float64 `json:"elevationGainM,omitempty"`
	DurationS      *float64 `json:"durationS,omitempty"`
	Text           string   `json:"text"`
	LikeCount      int      `json:"likeCount"`
	LikedByMe      bool     `json:"likedByMe"`
	CommentCount   int      `json:"commentCount"`
}

// CommunityReelsResponse is the paginated response envelope for GET /community/reels.
type CommunityReelsResponse struct {
	Items      []CommunityReelItemDto `json:"items"`
	NextCursor string                 `json:"nextCursor"`
	HasMore    bool                   `json:"hasMore"`
}

// SummitLogLikeResponse is returned by PUT /community/summit-log-like and
// POST /community/summit-log-like/delete.
type SummitLogLikeResponse struct {
	SummitLogID string `json:"summitLogId"`
	LikedByMe   bool   `json:"likedByMe"`
	LikeCount   int    `json:"likeCount"`
}

type summitLogLikeRequest struct {
	SummitLogID      string `json:"summitLogId"`
	SummitLogSnake   string `json:"summit_log"`
	SummitLogIDSnake string `json:"summit_log_id"`
}

type reelCursorPayload struct {
	Created    string `json:"created"`
	ID         string `json:"id"`
	PhotoIndex int    `json:"photoIndex"`
}

// RegisterCommunityFeedRoutes mounts community reels and summit-log like endpoints
// on both internal (/community/*) and public (/api/v1/community/*) prefixes.
func RegisterCommunityFeedRoutes(se *core.ServeEvent) {
	if se == nil || se.Router == nil {
		return
	}

	se.Router.GET("/community/reels", CommunityReelsList)
	se.Router.GET("/api/v1/community/reels", CommunityReelsList)

	se.Router.PUT("/community/summit-log-like", CommunitySummitLogLikePut).BindFunc(RequireCookieOrBearerAuth)
	se.Router.PUT("/api/v1/community/summit-log-like", CommunitySummitLogLikePut).BindFunc(RequireCookieOrBearerAuth)

	se.Router.POST("/community/summit-log-like/delete", CommunitySummitLogLikeDelete).BindFunc(RequireCookieOrBearerAuth)
	se.Router.POST("/api/v1/community/summit-log-like/delete", CommunitySummitLogLikeDelete).BindFunc(RequireCookieOrBearerAuth)
}

func optionalRegularUserAuth(e *core.RequestEvent) *core.Record {
	if e == nil {
		return nil
	}
	if e.Auth != nil && e.Auth.Id != "" && (e.Auth.Collection() == nil || e.Auth.Collection().Name == "users") {
		return e.Auth
	}
	if e.Request != nil {
		if u := ResolveAuthUserRecordFromRequest(e.App, e.Request); u != nil && u.Id != "" && (u.Collection() == nil || u.Collection().Name == "users") {
			return u
		}
	}
	return nil
}

func encodeReelCursor(created, logID string, photoIndex int) string {
	raw, err := json.Marshal(reelCursorPayload{
		Created:    created,
		ID:         logID,
		PhotoIndex: photoIndex,
	})
	if err != nil {
		return ""
	}
	return base64.RawURLEncoding.EncodeToString(raw)
}

func decodeReelCursor(raw string) (reelCursorPayload, error) {
	trimmed := strings.TrimSpace(raw)
	if trimmed == "" {
		return reelCursorPayload{}, nil
	}

	// Primary format: base64url JSON {"created","id","photoIndex"}.
	for _, enc := range []*base64.Encoding{base64.RawURLEncoding, base64.URLEncoding, base64.StdEncoding} {
		decoded, err := enc.DecodeString(trimmed)
		if err != nil {
			continue
		}
		var payload reelCursorPayload
		if jsonErr := json.Unmarshal(decoded, &payload); jsonErr == nil && strings.TrimSpace(payload.Created) != "" {
			if dt, dtErr := types.ParseDateTime(payload.Created); dtErr == nil && !dt.IsZero() {
				payload.Created = dt.String()
			}
			payload.ID = strings.TrimSpace(payload.ID)
			return payload, nil
		}
	}

	// Fallback format: "<iso-or-pb-timestamp>|<logId>" or bare timestamp.
	parts := strings.SplitN(trimmed, "|", 2)
	dt, err := types.ParseDateTime(strings.TrimSpace(parts[0]))
	if err != nil || dt.IsZero() {
		return reelCursorPayload{}, errors.New("invalid cursor")
	}
	payload := reelCursorPayload{
		Created:    dt.String(),
		PhotoIndex: -1,
	}
	if len(parts) == 2 {
		payload.ID = strings.TrimSpace(parts[1])
		payload.PhotoIndex = math.MaxInt32
	}
	return payload, nil
}

func communityFileURL(collectionName, recordID, raw string) string {
	cleaned := strings.TrimSpace(raw)
	if cleaned == "" {
		return ""
	}
	lower := strings.ToLower(cleaned)
	if strings.HasPrefix(lower, "http://") || strings.HasPrefix(lower, "https://") || strings.HasPrefix(cleaned, "/") {
		return cleaned
	}
	if collectionName == "" || recordID == "" {
		return ""
	}
	return "/api/v1/files/" + collectionName + "/" + recordID + "/" + cleaned
}

func resolveTrailCoverPhotoURL(trail *core.Record) string {
	if trail == nil {
		return ""
	}
	rawPhotos := trail.GetStringSlice("photos")
	photos := make([]string, 0, len(rawPhotos))
	for _, p := range rawPhotos {
		if cleaned := strings.TrimSpace(p); cleaned != "" {
			photos = append(photos, cleaned)
		}
	}
	if len(photos) == 0 {
		return ""
	}

	thumbRaw := strings.TrimSpace(trail.GetString("thumbnail"))
	if thumbRaw != "" {
		if idx, err := strconv.Atoi(thumbRaw); err == nil {
			if idx >= 0 && idx < len(photos) {
				return communityFileURL("trails", trail.Id, photos[idx])
			}
		} else {
			return communityFileURL("trails", trail.Id, thumbRaw)
		}
	}
	return communityFileURL("trails", trail.Id, photos[0])
}

func trailCoordinatesForNearby(trail *core.Record) (float64, float64, bool) {
	if trail == nil {
		return 0, 0, false
	}
	lat := trail.GetFloat("lat")
	lon := trail.GetFloat("lon")
	if lat != 0 || lon != 0 {
		return lat, lon, true
	}
	minLat := trail.GetFloat("min_lat")
	maxLat := trail.GetFloat("max_lat")
	minLon := trail.GetFloat("min_lon")
	maxLon := trail.GetFloat("max_lon")
	if minLat != 0 || maxLat != 0 || minLon != 0 || maxLon != 0 {
		return (minLat + maxLat) * 0.5, (minLon + maxLon) * 0.5, true
	}
	if poly := strings.TrimSpace(trail.GetString("polyline")); poly != "" {
		if coords, _, err := polyline.DecodeCoords([]byte(poly)); err == nil && len(coords) > 0 {
			return coords[0][0], coords[0][1], true
		}
	}
	return 0, 0, false
}

func positiveFloatPtr(vals ...float64) *float64 {
	for _, v := range vals {
		if !math.IsNaN(v) && !math.IsInf(v, 0) && v > 0 {
			out := v
			return &out
		}
	}
	return nil
}

func loadAcceptedFolloweeIDs(app core.App, userID string) ([]string, error) {
	actor, err := app.FindFirstRecordByData("activitypub_actors", "user", userID)
	if err != nil {
		if errors.Is(err, sql.ErrNoRows) {
			return nil, nil
		}
		return nil, err
	}
	if actor == nil || actor.Id == "" {
		return nil, nil
	}

	var rows []struct {
		Followee string `db:"followee"`
	}
	if err := app.DB().
		Select("followee").
		From("follows").
		Where(dbx.HashExp{
			"follower": actor.Id,
			"status":   "accepted",
		}).
		All(&rows); err != nil {
		return nil, err
	}

	seen := make(map[string]struct{}, len(rows))
	ids := make([]string, 0, len(rows))
	for _, r := range rows {
		id := strings.TrimSpace(r.Followee)
		if id == "" {
			continue
		}
		if _, dup := seen[id]; dup {
			continue
		}
		seen[id] = struct{}{}
		ids = append(ids, id)
	}
	return ids, nil
}

func loadSummitLogLikeSummary(
	app core.App,
	logIDs []string,
	viewerUserID string,
) (counts map[string]int, likedByMe map[string]bool, err error) {
	counts = make(map[string]int, len(logIDs))
	likedByMe = make(map[string]bool, len(logIDs))
	if len(logIDs) == 0 {
		return counts, likedByMe, nil
	}
	if _, findErr := app.FindCollectionByNameOrId("summit_log_likes"); findErr != nil {
		return counts, likedByMe, nil
	}

	anyIDs := make([]any, len(logIDs))
	for i, id := range logIDs {
		anyIDs[i] = id
	}

	var countRows []struct {
		SummitLog string `db:"summit_log"`
		Total     int    `db:"total"`
	}
	if err := app.DB().
		Select("summit_log", "COUNT(*) AS total").
		From("summit_log_likes").
		Where(dbx.In("summit_log", anyIDs...)).
		GroupBy("summit_log").
		All(&countRows); err != nil {
		return nil, nil, err
	}
	for _, row := range countRows {
		counts[row.SummitLog] = row.Total
	}

	if viewerUserID != "" {
		var mineRows []struct {
			SummitLog string `db:"summit_log"`
		}
		if err := app.DB().
			Select("summit_log").
			From("summit_log_likes").
			Where(dbx.And(
				dbx.HashExp{"user": viewerUserID},
				dbx.In("summit_log", anyIDs...),
			)).
			All(&mineRows); err != nil {
			return nil, nil, err
		}
		for _, row := range mineRows {
			likedByMe[row.SummitLog] = true
		}
	}

	return counts, likedByMe, nil
}

func loadModeratedTrailCommentCounts(
	app core.App,
	trailIDs []string,
	blockedActors map[string]struct{},
	hiddenComments map[string]struct{},
) (map[string]int, error) {
	counts := make(map[string]int, len(trailIDs))
	if len(trailIDs) == 0 {
		return counts, nil
	}
	if _, findErr := app.FindCollectionByNameOrId("comments"); findErr != nil {
		return counts, nil
	}

	anyIDs := make([]any, len(trailIDs))
	for i, id := range trailIDs {
		anyIDs[i] = id
	}

	if len(blockedActors) == 0 && len(hiddenComments) == 0 {
		var rows []struct {
			Trail string `db:"trail"`
			Total int    `db:"total"`
		}
		if err := app.DB().
			Select("trail", "COUNT(*) AS total").
			From("comments").
			Where(dbx.In("trail", anyIDs...)).
			GroupBy("trail").
			All(&rows); err != nil {
			return nil, err
		}
		for _, row := range rows {
			counts[row.Trail] = row.Total
		}
		return counts, nil
	}

	var rows []struct {
		ID     string `db:"id"`
		Trail  string `db:"trail"`
		Author string `db:"author"`
	}
	if err := app.DB().
		Select("id", "trail", "author").
		From("comments").
		Where(dbx.In("trail", anyIDs...)).
		All(&rows); err != nil {
		return nil, err
	}
	for _, row := range rows {
		if _, hidden := hiddenComments[row.ID]; hidden {
			continue
		}
		if _, blocked := blockedActors[strings.TrimSpace(row.Author)]; blocked {
			continue
		}
		counts[row.Trail]++
	}
	return counts, nil
}

type reelAuthorInfo struct {
	Name   string
	Handle string
	Avatar string
}

func loadReelAuthorsMap(app core.App, authorIDs []string) map[string]reelAuthorInfo {
	out := make(map[string]reelAuthorInfo, len(authorIDs))
	if len(authorIDs) == 0 {
		return out
	}

	actors, err := app.FindRecordsByIds("activitypub_actors", authorIDs)
	if err != nil {
		return out
	}

	userFallbackIDs := make([]string, 0)
	actorByID := make(map[string]*core.Record, len(actors))
	for _, a := range actors {
		if a == nil {
			continue
		}
		actorByID[a.Id] = a
		name := strings.TrimSpace(a.GetString("name"))
		username := strings.TrimSpace(a.GetString("username"))
		preferred := strings.TrimSpace(a.GetString("preferred_username"))
		if name == "" {
			name = username
		}
		if name == "" {
			name = preferred
		}
		handle := preferred
		if handle == "" {
			handle = username
		}
		avatarRaw := strings.TrimSpace(a.GetString("avatar"))
		if avatarRaw == "" {
			avatarRaw = strings.TrimSpace(a.GetString("icon"))
		}
		avatar := communityFileURL("activitypub_actors", a.Id, avatarRaw)
		if avatar == "" {
			if uid := strings.TrimSpace(a.GetString("user")); uid != "" {
				userFallbackIDs = append(userFallbackIDs, uid)
			}
		}
		out[a.Id] = reelAuthorInfo{
			Name:   name,
			Handle: handle,
			Avatar: avatar,
		}
	}

	if len(userFallbackIDs) > 0 {
		if users, uErr := app.FindRecordsByIds("users", uniqueStrings(userFallbackIDs)); uErr == nil {
			userAvatarByID := make(map[string]string, len(users))
			for _, u := range users {
				if av := strings.TrimSpace(u.GetString("avatar")); av != "" {
					userAvatarByID[u.Id] = communityFileURL("users", u.Id, av)
				}
			}
			for actorID, a := range actorByID {
				info := out[actorID]
				if info.Avatar == "" {
					if av := userAvatarByID[strings.TrimSpace(a.GetString("user"))]; av != "" {
						info.Avatar = av
						out[actorID] = info
					}
				}
			}
		}
	}

	return out
}

func uniqueStrings(in []string) []string {
	seen := make(map[string]struct{}, len(in))
	out := make([]string, 0, len(in))
	for _, v := range in {
		v = strings.TrimSpace(v)
		if v == "" {
			continue
		}
		if _, ok := seen[v]; ok {
			continue
		}
		seen[v] = struct{}{}
		out = append(out, v)
	}
	return out
}

type reelCandidate struct {
	log        *core.Record
	trail      *core.Record
	photoURL   string
	photoIndex int
	photoCount int
}

// CommunityReelsList handles GET /community/reels and GET /api/v1/community/reels.
func CommunityReelsList(e *core.RequestEvent) error {
	q := e.Request.URL.Query()

	tab := strings.ToLower(strings.TrimSpace(q.Get("tab")))
	if tab == "" {
		tab = "country"
	}
	if tab != "friends" && tab != "nearby" && tab != "country" {
		return apierr.Write(e, http.StatusBadRequest, "bad_request", "Invalid tab parameter", nil)
	}

	limit := defaultCommunityReelsLimit
	if rawLimit := strings.TrimSpace(q.Get("limit")); rawLimit != "" {
		parsed, err := strconv.Atoi(rawLimit)
		if err != nil {
			return apierr.Write(e, http.StatusBadRequest, "bad_request", "Invalid limit parameter", nil)
		}
		if parsed > 0 {
			limit = parsed
		}
	}
	if limit > maxCommunityReelsLimit {
		limit = maxCommunityReelsLimit
	}

	var (
		hasCursor bool
		cur       reelCursorPayload
	)
	if rawCursor := strings.TrimSpace(q.Get("cursor")); rawCursor != "" {
		parsed, err := decodeReelCursor(rawCursor)
		if err != nil {
			return apierr.Write(e, http.StatusBadRequest, "bad_request", "Invalid cursor parameter", nil)
		}
		hasCursor = true
		cur = parsed
	}

	var (
		hasNearbyCenter bool
		nearbyLat       float64
		nearbyLon       float64
		nearbyRadiusM   = defaultCommunityNearbyRadiusM
	)
	rawLat := strings.TrimSpace(q.Get("lat"))
	rawLon := strings.TrimSpace(q.Get("lon"))
	if rawLat != "" || rawLon != "" {
		if rawLat == "" || rawLon == "" {
			return apierr.Write(e, http.StatusBadRequest, "bad_request", "Both lat and lon are required when filtering nearby", nil)
		}
		lat, latErr := strconv.ParseFloat(rawLat, 64)
		lon, lonErr := strconv.ParseFloat(rawLon, 64)
		if latErr != nil || lonErr != nil ||
			math.IsNaN(lat) || math.IsInf(lat, 0) || lat < -90 || lat > 90 ||
			math.IsNaN(lon) || math.IsInf(lon, 0) || lon < -180 || lon > 180 {
			return apierr.Write(e, http.StatusBadRequest, "bad_request", "Invalid lat/lon coordinates", nil)
		}
		hasNearbyCenter = true
		nearbyLat = lat
		nearbyLon = lon
	}
	if rawRadius := strings.TrimSpace(q.Get("radiusM")); rawRadius != "" {
		if r, err := strconv.ParseFloat(rawRadius, 64); err == nil && !math.IsNaN(r) && !math.IsInf(r, 0) {
			if r < minCommunityNearbyRadiusM {
				r = minCommunityNearbyRadiusM
			} else if r > maxCommunityNearbyRadiusM {
				r = maxCommunityNearbyRadiusM
			}
			nearbyRadiusM = r
		}
	}

	viewerUser := optionalRegularUserAuth(e)
	viewerUserID := ""
	if viewerUser != nil {
		viewerUserID = viewerUser.Id
	}

	var followeeIDs []string
	if tab == "friends" {
		if viewerUserID == "" {
			return e.JSON(http.StatusOK, CommunityReelsResponse{
				Items:      []CommunityReelItemDto{},
				NextCursor: "",
				HasMore:    false,
			})
		}
		var err error
		followeeIDs, err = loadAcceptedFolloweeIDs(e.App, viewerUserID)
		if err != nil {
			return err
		}
		if len(followeeIDs) == 0 {
			return e.JSON(http.StatusOK, CommunityReelsResponse{
				Items:      []CommunityReelItemDto{},
				NextCursor: "",
				HasMore:    false,
			})
		}
	}

	var blockedActors map[string]struct{}
	if viewerUserID != "" {
		var err error
		blockedActors, err = hooks.BlockedActorIDsForUser(e.App, viewerUserID)
		if err != nil {
			return err
		}
	}

	hiddenByType, err := hooks.HiddenTargetsByTypes(e.App, "summit_log", "trail", "comment")
	if err != nil {
		return err
	}
	hiddenLogs := hiddenByType["summit_log"]
	hiddenTrails := hiddenByType["trail"]
	hiddenComments := hiddenByType["comment"]

	var followeeAny []any
	if tab == "friends" {
		followeeAny = make([]any, 0, len(followeeIDs))
		for _, id := range followeeIDs {
			if _, blocked := blockedActors[id]; blocked {
				continue
			}
			followeeAny = append(followeeAny, id)
		}
		if len(followeeAny) == 0 {
			return e.JSON(http.StatusOK, CommunityReelsResponse{
				Items:      []CommunityReelItemDto{},
				NextCursor: "",
				HasMore:    false,
			})
		}
	}

	batchSize := int64(limit + 20)
	if batchSize < 40 {
		batchSize = 40
	}

	scanCreated := ""
	scanID := ""
	strictAfter := false
	if hasCursor {
		scanCreated = cur.Created
		scanID = cur.ID
		strictAfter = cur.ID == ""
	}

	candidates := make([]reelCandidate, 0, limit+1)
	const maxScanBatches = 50

	for batchNum := 0; batchNum < maxScanBatches && len(candidates) <= limit; batchNum++ {
		query := e.App.RecordQuery("summit_logs")
		if tab == "friends" {
			query = query.AndWhere(dbx.In("author", followeeAny...))
		}
		if scanCreated != "" {
			if scanID == "" {
				query = query.AndWhere(dbx.NewExp("created < {:curCreated}", dbx.Params{"curCreated": scanCreated}))
			} else if strictAfter {
				query = query.AndWhere(dbx.NewExp(
					"(created < {:curCreated} OR (created = {:curCreated} AND id < {:curID}))",
					dbx.Params{"curCreated": scanCreated, "curID": scanID},
				))
			} else {
				query = query.AndWhere(dbx.NewExp(
					"(created < {:curCreated} OR (created = {:curCreated} AND id <= {:curID}))",
					dbx.Params{"curCreated": scanCreated, "curID": scanID},
				))
			}
		}

		var logs []*core.Record
		if err := query.OrderBy("created DESC", "id DESC").Limit(batchSize).All(&logs); err != nil {
			return err
		}
		if len(logs) == 0 {
			break
		}

		lastLog := logs[len(logs)-1]
		scanCreated = lastLog.GetString("created")
		scanID = lastLog.Id
		strictAfter = true

		// Pre-filter logs against moderation before loading trails.
		eligibleLogs := make([]*core.Record, 0, len(logs))
		trailIDs := make([]string, 0, len(logs))
		for _, logRec := range logs {
			if logRec == nil {
				continue
			}
			if _, isHidden := hiddenLogs[logRec.Id]; isHidden {
				continue
			}
			authorID := strings.TrimSpace(logRec.GetString("author"))
			if _, isBlocked := blockedActors[authorID]; authorID != "" && isBlocked {
				continue
			}
			trailID := strings.TrimSpace(logRec.GetString("trail"))
			if trailID == "" {
				continue
			}
			if _, isHidden := hiddenTrails[trailID]; isHidden {
				continue
			}
			eligibleLogs = append(eligibleLogs, logRec)
			trailIDs = append(trailIDs, trailID)
		}

		trailsByID := map[string]*core.Record{}
		if uniqueTrailIDs := uniqueStrings(trailIDs); len(uniqueTrailIDs) > 0 {
			trails, findErr := e.App.FindRecordsByIds("trails", uniqueTrailIDs)
			if findErr != nil {
				return findErr
			}
			for _, tr := range trails {
				if tr != nil {
					trailsByID[tr.Id] = tr
				}
			}
		}

		for _, logRec := range eligibleLogs {
			trailRec := trailsByID[strings.TrimSpace(logRec.GetString("trail"))]
			if trailRec == nil || !trailRec.GetBool("public") {
				continue
			}

			if tab == "nearby" && hasNearbyCenter {
				tLat, tLon, ok := trailCoordinatesForNearby(trailRec)
				if !ok || util.HaversineDistanceMeters(nearbyLat, nearbyLon, tLat, tLon) > nearbyRadiusM {
					continue
				}
			}

			rawPhotos := logRec.GetStringSlice("photos")
			photoURLs := make([]string, 0, len(rawPhotos))
			for _, p := range rawPhotos {
				if u := communityFileURL("summit_logs", logRec.Id, p); u != "" {
					photoURLs = append(photoURLs, u)
				}
			}
			if len(photoURLs) == 0 {
				if cover := resolveTrailCoverPhotoURL(trailRec); cover != "" {
					photoURLs = append(photoURLs, cover)
				}
			}
			if len(photoURLs) == 0 {
				continue
			}

			for photoIdx, photoURL := range photoURLs {
				if hasCursor && cur.ID != "" && logRec.Id == cur.ID && photoIdx <= cur.PhotoIndex {
					continue
				}
				candidates = append(candidates, reelCandidate{
					log:        logRec,
					trail:      trailRec,
					photoURL:   photoURL,
					photoIndex: photoIdx,
					photoCount: len(photoURLs),
				})
				if len(candidates) > limit {
					break
				}
			}
			if len(candidates) > limit {
				break
			}
		}

		if len(logs) < int(batchSize) {
			break
		}
	}

	hasMore := len(candidates) > limit
	if hasMore {
		candidates = candidates[:limit]
	}

	logIDs := make([]string, 0, len(candidates))
	trailIDs := make([]string, 0, len(candidates))
	authorIDs := make([]string, 0, len(candidates))
	for _, c := range candidates {
		logIDs = append(logIDs, c.log.Id)
		trailIDs = append(trailIDs, c.trail.Id)
		authorIDs = append(authorIDs, c.log.GetString("author"))
	}

	authorsMap := loadReelAuthorsMap(e.App, uniqueStrings(authorIDs))
	likeCounts, likedByMe, err := loadSummitLogLikeSummary(e.App, uniqueStrings(logIDs), viewerUserID)
	if err != nil {
		return err
	}
	commentCounts, err := loadModeratedTrailCommentCounts(e.App, uniqueStrings(trailIDs), blockedActors, hiddenComments)
	if err != nil {
		return err
	}

	items := make([]CommunityReelItemDto, 0, len(candidates))
	for _, c := range candidates {
		authorID := strings.TrimSpace(c.log.GetString("author"))
		author := authorsMap[authorID]
		activityType := strings.TrimSpace(c.log.GetString("activity_type"))
		if activityType == "" {
			activityType = "hike"
		}

		items = append(items, CommunityReelItemDto{
			ID:             fmt.Sprintf("%s:%d", c.log.Id, c.photoIndex),
			SummitLogID:    c.log.Id,
			TrailID:        c.trail.Id,
			TrailName:      strings.TrimSpace(c.trail.GetString("name")),
			Location:       strings.TrimSpace(c.trail.GetString("location")),
			PhotoURL:       c.photoURL,
			PhotoIndex:     c.photoIndex,
			PhotoCount:     c.photoCount,
			Polyline:       strings.TrimSpace(c.log.GetString("polyline")),
			ShowStart:      c.log.GetBool("show_start"),
			ActivityType:   activityType,
			AuthorID:       authorID,
			AuthorName:     author.Name,
			AuthorHandle:   author.Handle,
			AuthorAvatar:   author.Avatar,
			Created:        recordCreatedRFC3339(c.log),
			DistanceM:      positiveFloatPtr(c.log.GetFloat("distance"), c.trail.GetFloat("distance")),
			ElevationGainM: positiveFloatPtr(c.log.GetFloat("elevation_gain"), c.trail.GetFloat("elevation_gain")),
			DurationS:      positiveFloatPtr(c.log.GetFloat("ascent_seconds"), c.log.GetFloat("duration"), c.trail.GetFloat("duration")),
			Text:           strings.TrimSpace(c.log.GetString("text")),
			LikeCount:      likeCounts[c.log.Id],
			LikedByMe:      likedByMe[c.log.Id],
			CommentCount:   commentCounts[c.trail.Id],
		})
	}

	nextCursor := ""
	if hasMore && len(candidates) > 0 {
		last := candidates[len(candidates)-1]
		nextCursor = encodeReelCursor(last.log.GetString("created"), last.log.Id, last.photoIndex)
	}

	return e.JSON(http.StatusOK, CommunityReelsResponse{
		Items:      items,
		NextCursor: nextCursor,
		HasMore:    hasMore,
	})
}

func parseSummitLogLikeID(e *core.RequestEvent) (string, error) {
	var req summitLogLikeRequest
	if err := json.NewDecoder(http.MaxBytesReader(nil, e.Request.Body, 4<<10)).Decode(&req); err != nil {
		return "", apierr.Write(e, http.StatusBadRequest, "bad_request", "Invalid JSON body", nil)
	}
	for _, candidate := range []string{req.SummitLogID, req.SummitLogSnake, req.SummitLogIDSnake} {
		if id := strings.TrimSpace(candidate); id != "" {
			return id, nil
		}
	}
	return "", apierr.Write(e, http.StatusBadRequest, "bad_request", "Missing summitLogId", nil)
}

func countSummitLogLikes(app core.App, summitLogID string) (int, error) {
	var count int
	err := app.DB().
		Select("COUNT(*)").
		From("summit_log_likes").
		Where(dbx.HashExp{"summit_log": summitLogID}).
		Row(&count)
	return count, err
}

// CommunitySummitLogLikePut handles PUT /community/summit-log-like and
// PUT /api/v1/community/summit-log-like (idempotent like for e.Auth.Id).
func CommunitySummitLogLikePut(e *core.RequestEvent) error {
	user, err := requireRegularUserAuth(e)
	if err != nil {
		return err
	}

	summitLogID, err := parseSummitLogLikeID(e)
	if err != nil {
		return err
	}

	if _, err := e.App.FindRecordById("summit_logs", summitLogID); err != nil {
		if errors.Is(err, sql.ErrNoRows) {
			return apierr.Write(e, http.StatusNotFound, "not_found", "Summit log not found", nil)
		}
		return err
	}

	existing, err := e.App.FindFirstRecordByFilter(
		"summit_log_likes",
		"user = {:user} && summit_log = {:log}",
		dbx.Params{"user": user.Id, "log": summitLogID},
	)
	if err != nil && !errors.Is(err, sql.ErrNoRows) {
		return err
	}

	if existing == nil {
		col, colErr := e.App.FindCollectionByNameOrId("summit_log_likes")
		if colErr != nil {
			return colErr
		}
		rec := core.NewRecord(col)
		rec.Set("user", user.Id)
		rec.Set("summit_log", summitLogID)
		if saveErr := e.App.Save(rec); saveErr != nil {
			// Concurrent duplicate insert: re-verify row exists before surfacing error.
			if recheck, reErr := e.App.FindFirstRecordByFilter(
				"summit_log_likes",
				"user = {:user} && summit_log = {:log}",
				dbx.Params{"user": user.Id, "log": summitLogID},
			); reErr != nil || recheck == nil {
				return saveErr
			}
		}
	}

	count, err := countSummitLogLikes(e.App, summitLogID)
	if err != nil {
		return err
	}
	return e.JSON(http.StatusOK, SummitLogLikeResponse{
		SummitLogID: summitLogID,
		LikedByMe:   true,
		LikeCount:   count,
	})
}

// CommunitySummitLogLikeDelete handles POST /community/summit-log-like/delete and
// POST /api/v1/community/summit-log-like/delete (idempotent unlike for e.Auth.Id).
func CommunitySummitLogLikeDelete(e *core.RequestEvent) error {
	user, err := requireRegularUserAuth(e)
	if err != nil {
		return err
	}

	summitLogID, err := parseSummitLogLikeID(e)
	if err != nil {
		return err
	}

	if _, err := e.App.FindRecordById("summit_logs", summitLogID); err != nil {
		if errors.Is(err, sql.ErrNoRows) {
			return apierr.Write(e, http.StatusNotFound, "not_found", "Summit log not found", nil)
		}
		return err
	}

	existing, err := e.App.FindFirstRecordByFilter(
		"summit_log_likes",
		"user = {:user} && summit_log = {:log}",
		dbx.Params{"user": user.Id, "log": summitLogID},
	)
	if err != nil && !errors.Is(err, sql.ErrNoRows) {
		return err
	}
	if existing != nil {
		if delErr := e.App.Delete(existing); delErr != nil {
			return delErr
		}
	}

	count, err := countSummitLogLikes(e.App, summitLogID)
	if err != nil {
		return err
	}
	return e.JSON(http.StatusOK, SummitLogLikeResponse{
		SummitLogID: summitLogID,
		LikedByMe:   false,
		LikeCount:   count,
	})
}
