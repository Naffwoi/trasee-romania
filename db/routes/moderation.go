package routes

import (
	"database/sql"
	"encoding/json"
	"errors"
	"net/http"
	"slices"
	"strings"
	"unicode/utf8"

	"pocketbase/hooks"
	"pocketbase/internal/apierr"

	"github.com/pocketbase/dbx"
	"github.com/pocketbase/pocketbase/apis"
	"github.com/pocketbase/pocketbase/core"
	"github.com/pocketbase/pocketbase/tools/types"
)

type createContentReportRequest struct {
	TargetType string `json:"target_type"`
	TargetID   string `json:"target_id"`
	Reason     string `json:"reason"`
	Note       string `json:"note"`
}

type createContentReportResponse struct {
	ID              string `json:"id"`
	TargetType      string `json:"target_type"`
	TargetID        string `json:"target_id"`
	Reason          string `json:"reason"`
	Status          string `json:"status"`
	OpenReportCount int    `json:"open_report_count"`
	Hidden          bool   `json:"hidden"`
	AlreadyReported bool   `json:"already_reported"`
}

type createUserBlockRequest struct {
	Blocked string `json:"blocked"`
}

type userBlockItemResponse struct {
	ID                string `json:"id"`
	Blocked           string `json:"blocked"`
	Username          string `json:"username,omitempty"`
	PreferredUsername string `json:"preferred_username,omitempty"`
	Domain            string `json:"domain,omitempty"`
	Icon              string `json:"icon,omitempty"`
	Created           string `json:"created"`
}

// RegisterModerationRoutes wires /moderation/* endpoints onto PocketBase's router.
func RegisterModerationRoutes(se *core.ServeEvent) {
	if se == nil || se.Router == nil {
		return
	}
	authed := se.Router.Group("/moderation")
	authed.Bind(apis.RequireAuth())
	authed.POST("/reports", ModerationReportCreate)
	authed.GET("/blocks", ModerationBlocksList)
	authed.POST("/blocks", ModerationBlockCreate)
	authed.DELETE("/blocks/{blockedId}", ModerationBlockDelete)

	// Optional-auth endpoint used by search proxy to exclude blocked authors & hidden trails.
	se.Router.GET("/moderation/hidden", ModerationHiddenSummary)
}

func requireRegularUserAuth(e *core.RequestEvent) (*core.Record, error) {
	if e.Auth == nil || e.Auth.Id == "" || (e.Auth.Collection() != nil && e.Auth.Collection().Name != "users") {
		return nil, apierr.Write(e, http.StatusUnauthorized, "unauthorized", "Authentication required", nil)
	}
	return e.Auth, nil
}

// ModerationReportCreate handles POST /moderation/reports.
func ModerationReportCreate(e *core.RequestEvent) error {
	user, err := requireRegularUserAuth(e)
	if err != nil {
		return err
	}

	var req createContentReportRequest
	if err := json.NewDecoder(http.MaxBytesReader(nil, e.Request.Body, 16<<10)).Decode(&req); err != nil {
		return apierr.Write(e, http.StatusBadRequest, "bad_request", "Invalid JSON body", nil)
	}

	req.TargetType = strings.TrimSpace(req.TargetType)
	req.TargetID = strings.TrimSpace(req.TargetID)
	req.Reason = strings.TrimSpace(req.Reason)
	req.Note = strings.TrimSpace(req.Note)

	targetCollection, validType := hooks.AllowedContentReportTargetTypes[req.TargetType]
	if !validType {
		return apierr.Write(e, http.StatusBadRequest, "bad_request", "Invalid target_type", nil)
	}
	if req.TargetID == "" || len(req.TargetID) > 128 {
		return apierr.Write(e, http.StatusBadRequest, "bad_request", "Invalid target_id", nil)
	}
	if !hooks.AllowedContentReportReasons[req.Reason] {
		return apierr.Write(e, http.StatusBadRequest, "bad_request", "Invalid reason", nil)
	}
	if utf8.RuneCountInString(req.Note) > 500 {
		return apierr.Write(e, http.StatusBadRequest, "bad_request", "Note exceeds 500 characters", nil)
	}

	// Verify target exists.
	if _, err := e.App.FindRecordById(targetCollection, req.TargetID); err != nil {
		if errors.Is(err, sql.ErrNoRows) {
			return apierr.Write(e, http.StatusNotFound, "not_found", "Target content not found", nil)
		}
		return err
	}

	// Idempotent check for duplicate report by same reporter on same target.
	existing, err := e.App.FindFirstRecordByFilter(
		"content_reports",
		"reporter = {:reporter} && target_type = {:tt} && target_id = {:tid}",
		dbx.Params{
			"reporter": user.Id,
			"tt":       req.TargetType,
			"tid":      req.TargetID,
		},
	)
	if err != nil && !errors.Is(err, sql.ErrNoRows) {
		return err
	}
	if existing != nil {
		openCount, err := hooks.CountOpenReportsForTarget(e.App, req.TargetType, req.TargetID)
		if err != nil {
			return err
		}
		return e.JSON(http.StatusOK, createContentReportResponse{
			ID:              existing.Id,
			TargetType:      req.TargetType,
			TargetID:        req.TargetID,
			Reason:          existing.GetString("reason"),
			Status:          existing.GetString("status"),
			OpenReportCount: openCount,
			Hidden:          openCount >= hooks.ContentReportAutoHideThreshold,
			AlreadyReported: true,
		})
	}

	// Enforce 20/day rolling rate limit per user.
	now := hooks.ModerationNow().UTC()
	recentCount, err := hooks.CountRecentReportsByUser(e.App, user.Id, now)
	if err != nil {
		return err
	}
	if recentCount >= hooks.ContentReportDailyLimit {
		return apierr.Write(
			e,
			http.StatusTooManyRequests,
			"rate_limited",
			"Daily report limit reached",
			map[string]any{"limit": hooks.ContentReportDailyLimit},
		)
	}

	col, err := e.App.FindCollectionByNameOrId("content_reports")
	if err != nil {
		return err
	}
	rec := core.NewRecord(col)
	rec.Set("reporter", user.Id)
	rec.Set("target_type", req.TargetType)
	rec.Set("target_id", req.TargetID)
	rec.Set("reason", req.Reason)
	rec.Set("note", req.Note)
	rec.Set("status", "open")
	if dt, dtErr := types.ParseDateTime(now); dtErr == nil && !dt.IsZero() {
		rec.Set("created", dt)
	}
	if err := e.App.Save(rec); err != nil {
		return err
	}

	openCount, err := hooks.CountOpenReportsForTarget(e.App, req.TargetType, req.TargetID)
	if err != nil {
		return err
	}

	return e.JSON(http.StatusCreated, createContentReportResponse{
		ID:              rec.Id,
		TargetType:      req.TargetType,
		TargetID:        req.TargetID,
		Reason:          req.Reason,
		Status:          "open",
		OpenReportCount: openCount,
		Hidden:          openCount >= hooks.ContentReportAutoHideThreshold,
		AlreadyReported: false,
	})
}

// ModerationBlocksList handles GET /moderation/blocks.
func ModerationBlocksList(e *core.RequestEvent) error {
	user, err := requireRegularUserAuth(e)
	if err != nil {
		return err
	}

	records, err := e.App.FindRecordsByFilter(
		"user_blocks",
		"blocker = {:blocker}",
		"-created",
		500,
		0,
		dbx.Params{"blocker": user.Id},
	)
	if err != nil {
		return err
	}

	blockedIDs := make([]string, 0, len(records))
	for _, r := range records {
		if id := strings.TrimSpace(r.GetString("blocked")); id != "" {
			blockedIDs = append(blockedIDs, id)
		}
	}

	actorsByID := map[string]*core.Record{}
	if len(blockedIDs) > 0 {
		if actors, findErr := e.App.FindRecordsByIds("activitypub_actors", blockedIDs); findErr == nil {
			for _, a := range actors {
				actorsByID[a.Id] = a
			}
		}
	}

	items := make([]userBlockItemResponse, 0, len(records))
	for _, r := range records {
		bid := strings.TrimSpace(r.GetString("blocked"))
		item := userBlockItemResponse{
			ID:      r.Id,
			Blocked: bid,
			Created: r.GetString("created"),
		}
		if a := actorsByID[bid]; a != nil {
			item.Username = a.GetString("username")
			item.PreferredUsername = a.GetString("preferred_username")
			item.Domain = a.GetString("domain")
			item.Icon = a.GetString("icon")
		}
		items = append(items, item)
	}

	return e.JSON(http.StatusOK, map[string]any{
		"items":             items,
		"blocked_actor_ids": blockedIDs,
	})
}

// ModerationBlockCreate handles POST /moderation/blocks.
func ModerationBlockCreate(e *core.RequestEvent) error {
	user, err := requireRegularUserAuth(e)
	if err != nil {
		return err
	}

	var req createUserBlockRequest
	if err := json.NewDecoder(http.MaxBytesReader(nil, e.Request.Body, 4<<10)).Decode(&req); err != nil {
		return apierr.Write(e, http.StatusBadRequest, "bad_request", "Invalid JSON body", nil)
	}
	req.Blocked = strings.TrimSpace(req.Blocked)
	if req.Blocked == "" {
		return apierr.Write(e, http.StatusBadRequest, "bad_request", "Missing blocked actor id", nil)
	}

	actor, err := e.App.FindRecordById("activitypub_actors", req.Blocked)
	if err != nil {
		if errors.Is(err, sql.ErrNoRows) {
			return apierr.Write(e, http.StatusNotFound, "not_found", "Actor not found", nil)
		}
		return err
	}
	if actor.GetString("user") == user.Id {
		return apierr.Write(e, http.StatusBadRequest, "cannot_block_self", "You cannot block yourself", nil)
	}

	existing, err := e.App.FindFirstRecordByFilter(
		"user_blocks",
		"blocker = {:blocker} && blocked = {:blocked}",
		dbx.Params{"blocker": user.Id, "blocked": actor.Id},
	)
	if err != nil && !errors.Is(err, sql.ErrNoRows) {
		return err
	}
	if existing != nil {
		return e.JSON(http.StatusOK, userBlockItemResponse{
			ID:                existing.Id,
			Blocked:           actor.Id,
			Username:          actor.GetString("username"),
			PreferredUsername: actor.GetString("preferred_username"),
			Domain:            actor.GetString("domain"),
			Icon:              actor.GetString("icon"),
			Created:           existing.GetString("created"),
		})
	}

	col, err := e.App.FindCollectionByNameOrId("user_blocks")
	if err != nil {
		return err
	}
	rec := core.NewRecord(col)
	rec.Set("blocker", user.Id)
	rec.Set("blocked", actor.Id)
	if err := e.App.Save(rec); err != nil {
		return err
	}

	return e.JSON(http.StatusCreated, userBlockItemResponse{
		ID:                rec.Id,
		Blocked:           actor.Id,
		Username:          actor.GetString("username"),
		PreferredUsername: actor.GetString("preferred_username"),
		Domain:            actor.GetString("domain"),
		Icon:              actor.GetString("icon"),
		Created:           rec.GetString("created"),
	})
}

// ModerationBlockDelete handles DELETE /moderation/blocks/{blockedId}.
// Matches either the blocked actor ID or the user_blocks record ID owned by the caller.
func ModerationBlockDelete(e *core.RequestEvent) error {
	user, err := requireRegularUserAuth(e)
	if err != nil {
		return err
	}

	blockedID := strings.TrimSpace(e.Request.PathValue("blockedId"))
	if blockedID == "" {
		return apierr.Write(e, http.StatusBadRequest, "bad_request", "Missing blockedId", nil)
	}

	rec, err := e.App.FindFirstRecordByFilter(
		"user_blocks",
		"blocker = {:blocker} && (blocked = {:target} || id = {:target})",
		dbx.Params{"blocker": user.Id, "target": blockedID},
	)
	if err != nil {
		if errors.Is(err, sql.ErrNoRows) {
			return apierr.Write(e, http.StatusNotFound, "not_found", "Block not found", nil)
		}
		return err
	}

	if err := e.App.Delete(rec); err != nil {
		return err
	}
	return e.JSON(http.StatusOK, map[string]any{"acknowledged": true})
}

// ModerationHiddenSummary handles GET /moderation/hidden.
// Returns auto-hidden trail IDs (>= 3 open reports) and, when authenticated,
// the caller's blocked actor IDs so search proxies can exclude them cleanly.
func ModerationHiddenSummary(e *core.RequestEvent) error {
	blockedIDs := []string{}
	if e.Auth != nil && e.Auth.Id != "" && (e.Auth.Collection() == nil || e.Auth.Collection().Name == "users") {
		blockedMap, err := hooks.BlockedActorIDsForUser(e.App, e.Auth.Id)
		if err != nil {
			return err
		}
		for id := range blockedMap {
			blockedIDs = append(blockedIDs, id)
		}
		slices.Sort(blockedIDs)
	}

	hiddenMap, err := hooks.HiddenTargetIDsByType(e.App, "trail")
	if err != nil {
		return err
	}
	hiddenTrailIDs := make([]string, 0, len(hiddenMap))
	for id := range hiddenMap {
		hiddenTrailIDs = append(hiddenTrailIDs, id)
	}
	slices.Sort(hiddenTrailIDs)

	return e.JSON(http.StatusOK, map[string]any{
		"blocked_actor_ids": blockedIDs,
		"hidden_trail_ids":  hiddenTrailIDs,
	})
}
