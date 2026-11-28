package hooks

import (
	"database/sql"
	"errors"
	"math"
	"strings"
	"time"

	"pocketbase/util"

	"github.com/meilisearch/meilisearch-go"
	"github.com/pocketbase/dbx"
	"github.com/pocketbase/pocketbase/core"
)

const commentVerificationLookback = 30 * 24 * time.Hour

// ClientIDCreateGuardCollections lists the collections protected by ClientIDCreateGuard.
var ClientIDCreateGuardCollections = []string{"trails", "waypoints", "summit_logs", "comments"}

type authorRatingRow struct {
	Author string `db:"author"`
	Rating int    `db:"rating"`
}

// RecomputeTrailRating considers each author's latest created comment with rating 1..5
// on trailId, computes the 1-decimal rounded average and count, persists them onto
// the trail with UnsafeWithoutHooks, and pushes a partial Meilisearch update.
func RecomputeTrailRating(app core.App, trailId string, clients ...meilisearch.ServiceManager) error {
	trailId = strings.TrimSpace(trailId)
	if app == nil || trailId == "" {
		return nil
	}

	trail, err := app.FindRecordById("trails", trailId)
	if err != nil {
		if errors.Is(err, sql.ErrNoRows) {
			return nil
		}
		return err
	}

	var rows []authorRatingRow
	err = app.DB().NewQuery(
		"SELECT author, rating FROM comments WHERE trail = {:trailId} AND rating >= 1 AND rating <= 5 AND author != '' ORDER BY created DESC, rowid DESC",
	).Bind(dbx.Params{"trailId": trailId}).All(&rows)
	if err != nil {
		return err
	}

	seenAuthors := make(map[string]struct{}, len(rows))
	sum := 0
	count := 0
	for _, r := range rows {
		if _, exists := seenAuthors[r.Author]; exists {
			continue
		}
		seenAuthors[r.Author] = struct{}{}
		sum += r.Rating
		count++
	}

	ratingAvg := 0.0
	if count > 0 {
		avg := float64(sum) / float64(count)
		ratingAvg = math.Round(avg*10) / 10
	}

	trail.Set("rating_avg", ratingAvg)
	trail.Set("rating_count", count)
	if err := app.UnsafeWithoutHooks().Save(trail); err != nil {
		return err
	}

	var client meilisearch.ServiceManager
	if len(clients) > 0 {
		client = clients[0]
	}
	if client != nil {
		if err := util.UpdateTrailRating(trailId, ratingAvg, count, client); err != nil {
			app.Logger().Warn("failed to update trail rating in search index", "trail", trailId, "error", err)
		}
	}

	return nil
}

// UpdateTrailRatingOnCommentHandler recomputes a trail's rating on comment create/update/delete.
func UpdateTrailRatingOnCommentHandler(client meilisearch.ServiceManager) func(*core.RecordEvent) error {
	return func(e *core.RecordEvent) error {
		if e.Record != nil {
			trailId := strings.TrimSpace(e.Record.GetString("trail"))
			if err := RecomputeTrailRating(e.App, trailId, client); err != nil {
				return err
			}
			if orig := e.Record.Original(); orig != nil {
				origTrailId := strings.TrimSpace(orig.GetString("trail"))
				if origTrailId != "" && origTrailId != trailId {
					if err := RecomputeTrailRating(e.App, origTrailId, client); err != nil {
						return err
					}
				}
			}
		}
		return e.Next()
	}
}

// GuardTrailServerFields prevents clients from spoofing server-computed trail aggregates
// (rating_avg, rating_count, ascent_count) on create or update requests.
func GuardTrailServerFields() func(*core.RecordRequestEvent) error {
	return func(e *core.RecordRequestEvent) error {
		if e.Record != nil {
			if e.Record.IsNew() || e.Record.Original() == nil {
				e.Record.Set("rating_avg", 0)
				e.Record.Set("rating_count", 0)
				e.Record.Set("ascent_count", 0)
			} else {
				orig := e.Record.Original()
				e.Record.Set("rating_avg", orig.GetFloat("rating_avg"))
				e.Record.Set("rating_count", orig.GetInt("rating_count"))
				e.Record.Set("ascent_count", orig.GetInt("ascent_count"))
			}
		}
		return e.Next()
	}
}

// ResolveCommentVerification derives comments.gps_verified, coverage_ratio, and
// verified_summit_log_id strictly server-side from the author's verified
// summit_logs on the same trail within the last 30 days. Any client-supplied
// gps_verified or coverage_ratio values are always overwritten.
func ResolveCommentVerification(app core.App, record *core.Record, authUserID string) error {
	if record == nil {
		return nil
	}

	requestedLogID := strings.TrimSpace(record.GetString("verified_summit_log_id"))
	record.Set("gps_verified", false)
	record.Set("coverage_ratio", 0.0)
	record.Set("verified_summit_log_id", "")

	if app == nil {
		return nil
	}

	trailID := strings.TrimSpace(record.GetString("trail"))
	authorID := strings.TrimSpace(record.GetString("author"))
	if trailID == "" || authorID == "" {
		return nil
	}

	if authUserID != "" {
		if actorsCol, err := app.FindCollectionByNameOrId("activitypub_actors"); err == nil && actorsCol != nil {
			actorRec, err := app.FindRecordById("activitypub_actors", authorID)
			if err != nil || actorRec == nil || strings.TrimSpace(actorRec.GetString("user")) != authUserID {
				return nil
			}
		}
	}

	if logsCol, err := app.FindCollectionByNameOrId("summit_logs"); err != nil || logsCol == nil {
		return nil
	}

	cutoff := time.Now().UTC().Add(-commentVerificationLookback)
	isQualifying := func(logRec *core.Record) bool {
		if logRec == nil {
			return false
		}
		if strings.TrimSpace(logRec.GetString("trail")) != trailID {
			return false
		}
		if strings.TrimSpace(logRec.GetString("author")) != authorID {
			return false
		}
		if !logRec.GetBool("ascent_verified") && !logRec.GetBool("gps_verified") {
			return false
		}
		created := logRec.GetDateTime("created").Time()
		return !created.IsZero() && !created.Before(cutoff)
	}

	if requestedLogID != "" {
		if logRec, err := app.FindRecordById("summit_logs", requestedLogID); err == nil && isQualifying(logRec) {
			record.Set("gps_verified", true)
			record.Set("coverage_ratio", ClampCoverageRatio(logRec.GetFloat("coverage_ratio")))
			record.Set("verified_summit_log_id", logRec.Id)
			return nil
		}
	}

	logs, err := app.FindRecordsByFilter(
		"summit_logs",
		"author = {:author} && trail = {:trail}",
		"-created",
		50,
		0,
		dbx.Params{"author": authorID, "trail": trailID},
	)
	if err != nil {
		return err
	}

	var best *core.Record
	bestRatio := -1.0
	for _, logRec := range logs {
		if !isQualifying(logRec) {
			continue
		}
		ratio := ClampCoverageRatio(logRec.GetFloat("coverage_ratio"))
		if best == nil || ratio > bestRatio {
			best = logRec
			bestRatio = ratio
		}
	}

	if best != nil {
		record.Set("gps_verified", true)
		record.Set("coverage_ratio", ClampCoverageRatio(best.GetFloat("coverage_ratio")))
		record.Set("verified_summit_log_id", best.Id)
	}
	return nil
}

// GuardCommentVerificationFields prevents client spoofing of comments.gps_verified
// and coverage_ratio on create/update requests by always deriving them server-side.
func GuardCommentVerificationFields() func(*core.RecordRequestEvent) error {
	return func(e *core.RecordRequestEvent) error {
		if e.Record != nil {
			authUserID := ""
			if e.Auth != nil {
				authUserID = e.Auth.Id
			}
			if err := ResolveCommentVerification(e.App, e.Record, authUserID); err != nil {
				return err
			}
		}
		return e.Next()
	}
}
