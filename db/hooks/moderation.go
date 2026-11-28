package hooks

import (
	"database/sql"
	"errors"
	"net/http"
	"strings"
	"time"

	"pocketbase/internal/apierr"

	"github.com/pocketbase/dbx"
	"github.com/pocketbase/pocketbase/core"
	"github.com/pocketbase/pocketbase/tools/types"
)

const (
	// ContentReportDailyLimit caps per-user content reports per rolling 24h window.
	ContentReportDailyLimit = 20
	// ContentReportAutoHideThreshold hides a target once it accumulates this many open reports.
	ContentReportAutoHideThreshold = 3
)

// ModerationNow returns the current UTC time; overrideable in tests.
var ModerationNow = func() time.Time {
	return time.Now().UTC()
}

// AllowedContentReportTargetTypes lists the valid content_reports.target_type values.
var AllowedContentReportTargetTypes = map[string]string{
	"trail":      "trails",
	"summit_log": "summit_logs",
	"list":       "lists",
	"comment":    "comments",
}

// AllowedContentReportReasons lists the valid content_reports.reason values.
var AllowedContentReportReasons = map[string]bool{
	"inappropriate":  true,
	"dangerous_info": true,
	"privacy":        true,
	"spam":           true,
	"harassment":     true,
}

func isAuthenticatedUserRecord(auth *core.Record) bool {
	return auth != nil && auth.Id != "" && (auth.Collection() == nil || auth.Collection().Name == "users")
}

// CountRecentReportsByUser counts content_reports filed by userID in the past 24h.
func CountRecentReportsByUser(app core.App, userID string, now time.Time) (int, error) {
	if userID == "" {
		return 0, nil
	}
	if _, err := app.FindCollectionByNameOrId("content_reports"); err != nil {
		return 0, nil
	}
	cutoff := now.UTC().Add(-24 * time.Hour).Format(types.DefaultDateLayout)
	var count int
	err := app.DB().
		Select("COUNT(*)").
		From("content_reports").
		Where(dbx.NewExp("reporter = {:reporter} AND created >= {:cutoff}", dbx.Params{
			"reporter": userID,
			"cutoff":   cutoff,
		})).
		Row(&count)
	return count, err
}

// CountOpenReportsForTarget returns how many open content_reports exist for (targetType, targetID).
func CountOpenReportsForTarget(app core.App, targetType, targetID string) (int, error) {
	if targetType == "" || targetID == "" {
		return 0, nil
	}
	if _, err := app.FindCollectionByNameOrId("content_reports"); err != nil {
		return 0, nil
	}
	var count int
	err := app.DB().
		Select("COUNT(*)").
		From("content_reports").
		Where(dbx.HashExp{
			"target_type": targetType,
			"target_id":   targetID,
			"status":      "open",
		}).
		Row(&count)
	return count, err
}

// BlockedActorIDsForUser returns the set of activitypub_actors IDs blocked by userID.
// Fails open with an empty set when the user_blocks collection is absent (minimal test fixtures).
func BlockedActorIDsForUser(app core.App, userID string) (map[string]struct{}, error) {
	out := map[string]struct{}{}
	if userID == "" {
		return out, nil
	}
	if _, err := app.FindCollectionByNameOrId("user_blocks"); err != nil {
		return out, nil
	}
	var rows []struct {
		Blocked string `db:"blocked"`
	}
	err := app.DB().
		Select("blocked").
		From("user_blocks").
		Where(dbx.HashExp{"blocker": userID}).
		All(&rows)
	if err != nil {
		return nil, err
	}
	for _, r := range rows {
		if id := strings.TrimSpace(r.Blocked); id != "" {
			out[id] = struct{}{}
		}
	}
	return out, nil
}

// HiddenTargetIDsByType returns target IDs of targetType with >= ContentReportAutoHideThreshold open reports.
// Fails open with an empty set when content_reports is absent (minimal test fixtures).
func HiddenTargetIDsByType(app core.App, targetType string) (map[string]struct{}, error) {
	out := map[string]struct{}{}
	if targetType == "" {
		return out, nil
	}
	if _, err := app.FindCollectionByNameOrId("content_reports"); err != nil {
		return out, nil
	}
	var rows []struct {
		TargetID string `db:"target_id"`
	}
	err := app.DB().
		Select("target_id").
		From("content_reports").
		Where(dbx.HashExp{
			"target_type": targetType,
			"status":      "open",
		}).
		GroupBy("target_id").
		Having(dbx.NewExp("COUNT(*) >= {:threshold}", dbx.Params{"threshold": ContentReportAutoHideThreshold})).
		All(&rows)
	if err != nil {
		return nil, err
	}
	for _, r := range rows {
		if id := strings.TrimSpace(r.TargetID); id != "" {
			out[id] = struct{}{}
		}
	}
	return out, nil
}

// HiddenTargetsByTypes returns a nested map[target_type]map[target_id]struct{} for the given types.
func HiddenTargetsByTypes(app core.App, targetTypes ...string) (map[string]map[string]struct{}, error) {
	out := make(map[string]map[string]struct{}, len(targetTypes))
	if len(targetTypes) == 0 {
		return out, nil
	}
	if _, err := app.FindCollectionByNameOrId("content_reports"); err != nil {
		return out, nil
	}
	anyTypes := make([]any, len(targetTypes))
	for i, t := range targetTypes {
		anyTypes[i] = t
	}
	var rows []struct {
		TargetType string `db:"target_type"`
		TargetID   string `db:"target_id"`
	}
	err := app.DB().
		Select("target_type", "target_id").
		From("content_reports").
		Where(dbx.And(
			dbx.HashExp{"status": "open"},
			dbx.In("target_type", anyTypes...),
		)).
		GroupBy("target_type", "target_id").
		Having(dbx.NewExp("COUNT(*) >= {:threshold}", dbx.Params{"threshold": ContentReportAutoHideThreshold})).
		All(&rows)
	if err != nil {
		return nil, err
	}
	for _, r := range rows {
		if out[r.TargetType] == nil {
			out[r.TargetType] = map[string]struct{}{}
		}
		out[r.TargetType][r.TargetID] = struct{}{}
	}
	return out, nil
}

// CreateContentReportGuard enforces status=open, duplicate check, and the 20/day per-user rate limit
// on direct PocketBase create requests to content_reports.
func CreateContentReportGuard() func(e *core.RecordRequestEvent) error {
	return func(e *core.RecordRequestEvent) error {
		if !isAuthenticatedUserRecord(e.Auth) {
			return e.Next()
		}

		if strings.TrimSpace(e.Record.GetString("status")) == "" {
			e.Record.Set("status", "open")
		}
		if e.Record.GetString("status") != "open" {
			return apierr.Write(e.RequestEvent, http.StatusForbidden, "forbidden", "Report status must be open", nil)
		}

		targetType := strings.TrimSpace(e.Record.GetString("target_type"))
		targetID := strings.TrimSpace(e.Record.GetString("target_id"))
		e.Record.Set("target_id", targetID)

		if targetType != "" && targetID != "" {
			existing, err := e.App.FindFirstRecordByFilter(
				"content_reports",
				"reporter = {:reporter} && target_type = {:tt} && target_id = {:tid}",
				dbx.Params{
					"reporter": e.Auth.Id,
					"tt":       targetType,
					"tid":      targetID,
				},
			)
			if err == nil && existing != nil {
				return apierr.Write(
					e.RequestEvent,
					http.StatusConflict,
					"already_reported",
					"Content was already reported by this user",
					map[string]any{"id": existing.Id},
				)
			}
			if err != nil && !errors.Is(err, sql.ErrNoRows) {
				return err
			}
		}

		now := ModerationNow().UTC()
		recentCount, err := CountRecentReportsByUser(e.App, e.Auth.Id, now)
		if err != nil {
			return err
		}
		if recentCount >= ContentReportDailyLimit {
			return apierr.Write(
				e.RequestEvent,
				http.StatusTooManyRequests,
				"rate_limited",
				"Daily report limit reached",
				map[string]any{"limit": ContentReportDailyLimit},
			)
		}

		if dt, err := types.ParseDateTime(now); err == nil && !dt.IsZero() {
			e.Record.Set("created", dt)
		}

		return e.Next()
	}
}

// CreateUserBlockGuard prevents users from blocking their own actor on direct PocketBase requests.
func CreateUserBlockGuard() func(e *core.RecordRequestEvent) error {
	return func(e *core.RecordRequestEvent) error {
		if !isAuthenticatedUserRecord(e.Auth) {
			return e.Next()
		}
		blockedID := strings.TrimSpace(e.Record.GetString("blocked"))
		if blockedID != "" {
			actor, err := e.App.FindRecordById("activitypub_actors", blockedID)
			if err == nil && actor != nil && actor.GetString("user") == e.Auth.Id {
				return apierr.Write(
					e.RequestEvent,
					http.StatusBadRequest,
					"cannot_block_self",
					"You cannot block yourself",
					nil,
				)
			}
		}
		return e.Next()
	}
}

// applyModerationListFilter updates e.Records and e.Result consistently when items are filtered out.
func applyModerationListFilter(e *core.RecordsListRequestEvent, filtered []*core.Record) {
	removed := len(e.Records) - len(filtered)
	e.Records = filtered
	if e.Result != nil {
		e.Result.Items = filtered
		if removed > 0 {
			e.Result.TotalItems -= removed
			if e.Result.TotalItems < len(filtered) {
				e.Result.TotalItems = len(filtered)
			}
			if e.Result.PerPage > 0 {
				if e.Result.TotalItems == 0 {
					e.Result.TotalPages = 0
				} else {
					e.Result.TotalPages = (e.Result.TotalItems + e.Result.PerPage - 1) / e.Result.PerPage
				}
			}
		}
	}
}

// FilterModeratedCommentsHandler excludes comments written by authors the viewer blocked
// and comments with >= 3 open reports from PocketBase /api/collections/comments/records responses.
func FilterModeratedCommentsHandler() func(e *core.RecordsListRequestEvent) error {
	return func(e *core.RecordsListRequestEvent) error {
		if len(e.Records) == 0 {
			return e.Next()
		}

		var blocked map[string]struct{}
		var err error
		if isAuthenticatedUserRecord(e.Auth) {
			blocked, err = BlockedActorIDsForUser(e.App, e.Auth.Id)
			if err != nil {
				return err
			}
		}
		hiddenComments, err := HiddenTargetIDsByType(e.App, "comment")
		if err != nil {
			return err
		}

		if len(blocked) == 0 && len(hiddenComments) == 0 {
			return e.Next()
		}

		filtered := make([]*core.Record, 0, len(e.Records))
		for _, rec := range e.Records {
			if rec == nil {
				continue
			}
			if _, isHidden := hiddenComments[rec.Id]; isHidden {
				continue
			}
			if len(blocked) > 0 {
				if _, isBlocked := blocked[strings.TrimSpace(rec.GetString("author"))]; isBlocked {
					continue
				}
			}
			filtered = append(filtered, rec)
		}
		applyModerationListFilter(e, filtered)
		return e.Next()
	}
}
