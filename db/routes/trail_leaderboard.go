package routes

import (
	"cmp"
	"net/http"
	"slices"
	"strconv"
	"strings"
	"sync"
	"time"
	_ "time/tzdata"

	"github.com/pocketbase/dbx"
	"github.com/pocketbase/pocketbase/core"

	"pocketbase/hooks"
	"pocketbase/internal/apierr"
	"pocketbase/services/live"
)

var (
	bucharestOnce sync.Once
	bucharestZone *time.Location
)

func bucharestLocation() *time.Location {
	bucharestOnce.Do(func() {
		loc, err := time.LoadLocation("Europe/Bucharest")
		if err != nil {
			loc = time.FixedZone("EET", 2*3600)
		}
		bucharestZone = loc
	})
	return bucharestZone
}

type leaderboardSummitDto struct {
	Lat float64 `json:"lat"`
	Lon float64 `json:"lon"`
	Ele float64 `json:"ele"`
}

type leaderboardActorDto struct {
	ID                string `json:"id"`
	Username          string `json:"username"`
	PreferredUsername string `json:"preferred_username"`
	Domain            string `json:"domain"`
	Icon              string `json:"icon"`
}

type leaderboardRowDto struct {
	Rank          int                 `json:"rank"`
	Actor         leaderboardActorDto `json:"actor"`
	SummitLog     string              `json:"summit_log"`
	Date          string              `json:"date"`
	AscentSeconds int                 `json:"ascent_seconds"`
}

type leaderboardMeDto struct {
	Rank            int  `json:"rank"`
	Total           int  `json:"total"`
	BestSeconds     int  `json:"best_seconds"`
	LastSeconds     *int `json:"last_seconds"`
	PreviousSeconds *int `json:"previous_seconds"`
}

type trailLeaderboardResponseDto struct {
	Trail        string                `json:"trail"`
	Period       string                `json:"period"`
	TotalAscents int                   `json:"total_ascents"`
	Summit       *leaderboardSummitDto `json:"summit"`
	Rows         []leaderboardRowDto   `json:"rows"`
	Me           *leaderboardMeDto     `json:"me"`
}

type verifiedAscentEntry struct {
	logID         string
	authorID      string
	ascentSeconds int
	effectiveTime time.Time
	createdTime   time.Time
	dateFormatted string
}

func summitLogEffectiveTime(rec *core.Record) (time.Time, string) {
	dt := rec.GetDateTime("date")
	if !dt.IsZero() {
		t := dt.Time().UTC()
		return t, t.Format(time.RFC3339)
	}
	ct := rec.GetDateTime("created")
	if !ct.IsZero() {
		t := ct.Time().UTC()
		return t, t.Format(time.RFC3339)
	}
	return time.Time{}, ""
}

func resolveLeaderboardCallerActorID(e *core.RequestEvent, cache *ActorIDCache) string {
	var userRec *core.Record
	if e.Auth != nil && e.Auth.Collection() != nil && e.Auth.Collection().Name == "users" {
		userRec = e.Auth
	} else {
		userRec = ResolveAuthUserRecordFromRequest(e.App, e.Request)
	}
	if userRec == nil {
		return ""
	}
	nowNs := time.Now().UnixNano()
	if cache != nil {
		if cached, ok := cache.get(userRec.Id, nowNs); ok {
			return cached
		}
	}
	actors, err := e.App.FindRecordsByFilter(
		"activitypub_actors",
		"user = {:uid}",
		"-is_local",
		1,
		0,
		dbx.Params{"uid": userRec.Id},
	)
	if err != nil || len(actors) == 0 {
		return ""
	}
	actorID := actors[0].Id
	if cache != nil {
		cache.set(userRec.Id, actorID, nowNs)
	}
	return actorID
}

// TrailLeaderboard serves GET /live/trail/{id}/leaderboard and /api/v1/live/trail/{id}/leaderboard.
func (h *TrailLiveHandler) TrailLeaderboard(e *core.RequestEvent) error {
	if err := verifyLiveInternalSecret(e); err != nil {
		return err
	}

	trailID := strings.TrimSpace(e.Request.PathValue("id"))
	if trailID == "" {
		return apierr.Write(e, http.StatusNotFound, "not_found", "Trail not found", nil)
	}

	trailRec, err := e.App.FindRecordById("trails", trailID)
	if err != nil || trailRec == nil || !trailRec.GetBool("public") {
		return apierr.Write(e, http.StatusNotFound, "not_found", "Trail not found", nil)
	}

	q := e.Request.URL.Query()
	period := strings.ToLower(strings.TrimSpace(q.Get("period")))
	if period == "" {
		period = "month"
	}
	switch period {
	case "month", "all", "friends":
	default:
		return apierr.Write(e, http.StatusBadRequest, "bad_request", "Invalid period", nil)
	}

	limit := 20
	if rawLimit := strings.TrimSpace(q.Get("limit")); rawLimit != "" {
		if parsed, parseErr := strconv.Atoi(rawLimit); parseErr == nil {
			if parsed < 1 {
				limit = 1
			} else if parsed > 50 {
				limit = 50
			} else {
				limit = parsed
			}
		}
	}

	callerActorID := resolveLeaderboardCallerActorID(e, h.ActorCache)

	totalCount, err := e.App.CountRecords("summit_logs", dbx.HashExp{"trail": trailID})
	if err != nil {
		return err
	}

	store := h.memoryStore()
	var summit *leaderboardSummitDto
	if cached, ok := store.GetTrailSummit(trailID); ok {
		if cached.HasSummit {
			summit = &leaderboardSummitDto{
				Lat: cached.Lat,
				Lon: cached.Lon,
				Ele: cached.Ele,
			}
		}
	} else {
		var entry live.CachedTrailSummit
		if trailPts, gpxErr := hooks.ReadRecordGPXPoints(e.App, trailRec); gpxErr == nil && len(trailPts) > 0 {
			if sPt, _, ok := hooks.FindTrailSummit(trailPts); ok {
				entry = live.CachedTrailSummit{
					HasSummit: true,
					Lat:       sPt.Lat,
					Lon:       sPt.Lon,
					Ele:       sPt.Ele,
				}
				summit = &leaderboardSummitDto{
					Lat: sPt.Lat,
					Lon: sPt.Lon,
					Ele: sPt.Ele,
				}
			}
		}
		store.PutTrailSummit(trailID, entry)
	}

	// Anonymous friends view immediately returns empty rows and me: null.
	if period == "friends" && callerActorID == "" {
		return e.JSON(http.StatusOK, trailLeaderboardResponseDto{
			Trail:        trailID,
			Period:       period,
			TotalAscents: int(totalCount),
			Summit:       summit,
			Rows:         []leaderboardRowDto{},
			Me:           nil,
		})
	}

	var allowedFriends map[string]bool
	if period == "friends" {
		allowedFriends = map[string]bool{callerActorID: true}
		follows, followErr := e.App.FindAllRecords(
			"follows",
			dbx.NewExp("follower = {:caller} AND status = 'accepted'", dbx.Params{"caller": callerActorID}),
		)
		if followErr != nil {
			return followErr
		}
		for _, f := range follows {
			if followee := strings.TrimSpace(f.GetString("followee")); followee != "" {
				allowedFriends[followee] = true
			}
		}
	}

	loc := bucharestLocation()
	nowLocal := h.nowUTC().In(loc)

	var verifiedLogs []*core.Record
	switch period {
	case "month":
		monthStartLocal := time.Date(nowLocal.Year(), nowLocal.Month(), 1, 0, 0, 0, 0, loc)
		monthEndLocal := monthStartLocal.AddDate(0, 1, 0)
		// Pad SQL UTC bounds by 24h on each side so format/timezone edge cases
		// are never missed; exact Europe/Bucharest month filtering follows in Go.
		sqlStart := toPBDateTime(monthStartLocal.UTC().Add(-24 * time.Hour)).String()
		sqlEnd := toPBDateTime(monthEndLocal.UTC().Add(24 * time.Hour)).String()
		verifiedLogs, err = e.App.FindAllRecords(
			"summit_logs",
			dbx.NewExp(
				"trail = {:trail} AND ascent_verified = 1 AND ascent_seconds > 0 AND COALESCE(NULLIF(date, ''), created) >= {:start} AND COALESCE(NULLIF(date, ''), created) < {:end}",
				dbx.Params{"trail": trailID, "start": sqlStart, "end": sqlEnd},
			),
		)
	case "friends":
		friendIDs := make([]any, 0, len(allowedFriends))
		for fid := range allowedFriends {
			friendIDs = append(friendIDs, fid)
		}
		verifiedLogs, err = e.App.FindAllRecords(
			"summit_logs",
			dbx.And(
				dbx.NewExp("trail = {:trail} AND ascent_verified = 1 AND ascent_seconds > 0", dbx.Params{"trail": trailID}),
				dbx.In("author", friendIDs...),
			),
		)
	default:
		verifiedLogs, err = e.App.FindAllRecords(
			"summit_logs",
			dbx.NewExp("trail = {:trail} AND ascent_verified = 1 AND ascent_seconds > 0", dbx.Params{"trail": trailID}),
		)
	}
	if err != nil {
		return err
	}

	var callerChronological []verifiedAscentEntry
	bestByActor := make(map[string]verifiedAscentEntry)

	for _, rec := range verifiedLogs {
		authorID := strings.TrimSpace(rec.GetString("author"))
		sec := rec.GetInt("ascent_seconds")
		if authorID == "" || sec <= 0 || !rec.GetBool("ascent_verified") {
			continue
		}
		effTime, dateStr := summitLogEffectiveTime(rec)
		entry := verifiedAscentEntry{
			logID:         rec.Id,
			authorID:      authorID,
			ascentSeconds: sec,
			effectiveTime: effTime,
			createdTime:   rec.GetDateTime("created").Time().UTC(),
			dateFormatted: dateStr,
		}

		if period != "month" && callerActorID != "" && authorID == callerActorID {
			callerChronological = append(callerChronological, entry)
		}

		switch period {
		case "month":
			if effTime.IsZero() {
				continue
			}
			localT := effTime.In(loc)
			if localT.Year() != nowLocal.Year() || localT.Month() != nowLocal.Month() {
				continue
			}
		case "friends":
			if !allowedFriends[authorID] {
				continue
			}
		}

		prev, exists := bestByActor[authorID]
		if !exists || isBetterAscent(entry, prev) {
			bestByActor[authorID] = entry
		}
	}

	// For period=month, caller's last_seconds / previous_seconds still span all-time verified logs.
	if period == "month" && callerActorID != "" {
		callerLogs, cErr := e.App.FindAllRecords(
			"summit_logs",
			dbx.NewExp(
				"trail = {:trail} AND author = {:caller} AND ascent_verified = 1 AND ascent_seconds > 0",
				dbx.Params{"trail": trailID, "caller": callerActorID},
			),
		)
		if cErr != nil {
			return cErr
		}
		for _, rec := range callerLogs {
			sec := rec.GetInt("ascent_seconds")
			if sec <= 0 || !rec.GetBool("ascent_verified") {
				continue
			}
			effTime, dateStr := summitLogEffectiveTime(rec)
			callerChronological = append(callerChronological, verifiedAscentEntry{
				logID:         rec.Id,
				authorID:      callerActorID,
				ascentSeconds: sec,
				effectiveTime: effTime,
				createdTime:   rec.GetDateTime("created").Time().UTC(),
				dateFormatted: dateStr,
			})
		}
	}

	// Sort caller's verified ascents newest-first for last_seconds and previous_seconds.
	slices.SortFunc(callerChronological, func(a, b verifiedAscentEntry) int {
		if !a.effectiveTime.Equal(b.effectiveTime) {
			if a.effectiveTime.After(b.effectiveTime) {
				return -1
			}
			return 1
		}
		if !a.createdTime.Equal(b.createdTime) {
			if a.createdTime.After(b.createdTime) {
				return -1
			}
			return 1
		}
		return cmp.Compare(b.logID, a.logID)
	})

	actorIDs := make([]string, 0, len(bestByActor))
	for actorID := range bestByActor {
		actorIDs = append(actorIDs, actorID)
	}
	actorsByID := make(map[string]*core.Record, len(actorIDs))
	if len(actorIDs) > 0 {
		actorRecs, actorErr := e.App.FindRecordsByIds("activitypub_actors", actorIDs)
		if actorErr != nil {
			return actorErr
		}
		for _, a := range actorRecs {
			actorsByID[a.Id] = a
		}
	}

	ranked := make([]verifiedAscentEntry, 0, len(bestByActor))
	for actorID, entry := range bestByActor {
		if _, ok := actorsByID[actorID]; !ok {
			continue
		}
		ranked = append(ranked, entry)
	}
	slices.SortFunc(ranked, func(a, b verifiedAscentEntry) int {
		if a.ascentSeconds != b.ascentSeconds {
			return cmp.Compare(a.ascentSeconds, b.ascentSeconds)
		}
		if !a.effectiveTime.Equal(b.effectiveTime) {
			if a.effectiveTime.Before(b.effectiveTime) {
				return -1
			}
			return 1
		}
		return cmp.Compare(a.logID, b.logID)
	})

	var me *leaderboardMeDto
	if callerActorID != "" {
		for idx, entry := range ranked {
			if entry.authorID == callerActorID {
				var lastSec, prevSec *int
				if len(callerChronological) >= 1 {
					v := callerChronological[0].ascentSeconds
					lastSec = &v
				}
				if len(callerChronological) >= 2 {
					v := callerChronological[1].ascentSeconds
					prevSec = &v
				}
				me = &leaderboardMeDto{
					Rank:            idx + 1,
					Total:           len(ranked),
					BestSeconds:     entry.ascentSeconds,
					LastSeconds:     lastSec,
					PreviousSeconds: prevSec,
				}
				break
			}
		}
	}

	visibleCount := min(limit, len(ranked))
	rows := make([]leaderboardRowDto, 0, visibleCount)
	for i := 0; i < visibleCount; i++ {
		entry := ranked[i]
		actorRec := actorsByID[entry.authorID]
		domain := ""
		if !actorRec.GetBool("is_local") {
			domain = actorRec.GetString("domain")
		}
		rows = append(rows, leaderboardRowDto{
			Rank: i + 1,
			Actor: leaderboardActorDto{
				ID:                actorRec.Id,
				Username:          actorRec.GetString("username"),
				PreferredUsername: actorRec.GetString("preferred_username"),
				Domain:            domain,
				Icon:              actorRec.GetString("icon"),
			},
			SummitLog:     entry.logID,
			Date:          entry.dateFormatted,
			AscentSeconds: entry.ascentSeconds,
		})
	}

	return e.JSON(http.StatusOK, trailLeaderboardResponseDto{
		Trail:        trailID,
		Period:       period,
		TotalAscents: int(totalCount),
		Summit:       summit,
		Rows:         rows,
		Me:           me,
	})
}

func isBetterAscent(candidate, incumbent verifiedAscentEntry) bool {
	if candidate.ascentSeconds != incumbent.ascentSeconds {
		return candidate.ascentSeconds < incumbent.ascentSeconds
	}
	if !candidate.effectiveTime.Equal(incumbent.effectiveTime) {
		return candidate.effectiveTime.Before(incumbent.effectiveTime)
	}
	return candidate.logID < incumbent.logID
}
