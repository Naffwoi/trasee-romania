package routes

import (
	"crypto/rand"
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"net/http"
	"sort"
	"strings"
	"time"

	"github.com/pocketbase/dbx"
	"github.com/pocketbase/pocketbase/core"

	"pocketbase/internal/apierr"
	"pocketbase/services/live"
)

const (
	plannedTripMaxTitleRunes       = 120
	plannedTripMaxNotesRunes       = 500
	plannedTripMaxIDRunes          = 128
	plannedTripMaxSportRunes       = 32
	plannedTripMaxDisplayNameRunes = 32
	plannedTripMaxDateLen          = 32
)

// PlannedTripMemberDto is the wire representation of a planned trip participant.
// Never exposes actor_key.
type PlannedTripMemberDto struct {
	TripID      string `json:"tripId"`
	DisplayName string `json:"displayName"`
	Status      string `json:"status"`
	IsOwner     bool   `json:"isOwner"`
	CreatedAt   string `json:"createdAt,omitempty"`
}

// PlannedTripDto is the camelCase wire representation of a collaborative planned trip.
type PlannedTripDto struct {
	ID              string                 `json:"id"`
	Title           string                 `json:"title"`
	TrailID         string                 `json:"trailId"`
	MassifID        string                 `json:"massifId"`
	StartDate       string                 `json:"startDate"`
	EndDate         string                 `json:"endDate"`
	InviteCode      string                 `json:"inviteCode"`
	LiveGroupCode   string                 `json:"liveGroupCode"`
	SportMode       string                 `json:"sportMode"`
	Notes           string                 `json:"notes"`
	IsOwner         bool                   `json:"isOwner"`
	CompanionsCount int                    `json:"companionsCount"`
	Members         []PlannedTripMemberDto `json:"members"`
}

type createPlannedTripRequest struct {
	Title       string `json:"title"`
	TrailID     string `json:"trailId"`
	MassifID    string `json:"massifId"`
	StartDate   string `json:"startDate"`
	EndDate     string `json:"endDate"`
	SportMode   string `json:"sportMode"`
	Notes       string `json:"notes"`
	DisplayName string `json:"displayName"`
}

type joinPlannedTripRequest struct {
	InviteCode  string `json:"inviteCode"`
	DisplayName string `json:"displayName"`
}

type activatePlannedTripGroupRequest struct {
	DisplayName string `json:"displayName"`
}

func parsePlannedTripDate(raw string) (time.Time, string, bool) {
	trimmed := strings.TrimSpace(raw)
	if trimmed == "" || len(trimmed) > plannedTripMaxDateLen {
		return time.Time{}, "", false
	}
	for _, layout := range []string{time.RFC3339Nano, time.RFC3339, "2006-01-02"} {
		if t, err := time.Parse(layout, trimmed); err == nil {
			return t.UTC(), trimmed, true
		}
	}
	return time.Time{}, "", false
}

func generateUniqueTripInviteCode(app core.App) (string, error) {
	buf := make([]byte, groupCodeLength)
	out := make([]byte, groupCodeLength)

	for attempt := 0; attempt < 16; attempt++ {
		if _, err := rand.Read(buf); err != nil {
			return "", err
		}
		for i, b := range buf {
			out[i] = groupCodeAlphabet[int(b)&31]
		}
		code := string(out)
		if existing, err := app.FindFirstRecordByData("planned_trips", "invite_code", code); err != nil || existing == nil {
			return code, nil
		}
	}
	return "", errors.New("failed to generate unique trip invite code")
}

func resolvePlannedTripDisplayName(app core.App, rawName, actorID string) string {
	if clean := sanitizePlainText(rawName, plannedTripMaxDisplayNameRunes); clean != "" {
		return clean
	}
	if actorID != "" {
		if names := loadActorNamesMap(app, []string{actorID}); names[actorID] != "" {
			if clean := sanitizePlainText(names[actorID], plannedTripMaxDisplayNameRunes); clean != "" {
				return clean
			}
		}
	}
	return groupDefaultDisplayName
}

func groupDeviceHashForTripActor(deviceHash, actorKey string) string {
	if deviceHash != "" {
		return deviceHash
	}
	sum := sha256.Sum256([]byte("planned-trip-device:" + actorKey))
	return hex.EncodeToString(sum[:])
}

func buildPlannedTripDto(
	tripRec *core.Record,
	memberRecs []*core.Record,
	callerActorKey string,
) PlannedTripDto {
	ownerActor := tripRec.GetString("owner_actor")
	members := make([]PlannedTripMemberDto, 0, len(memberRecs))
	for _, m := range memberRecs {
		status := strings.TrimSpace(m.GetString("status"))
		if status != "going" && status != "invited" {
			status = "going"
		}
		displayName := strings.TrimSpace(m.GetString("display_name"))
		if displayName == "" {
			displayName = groupDefaultDisplayName
		}
		var createdAt string
		if dt := m.GetDateTime("created"); !dt.IsZero() {
			createdAt = dt.Time().UTC().Format(time.RFC3339)
		}
		members = append(members, PlannedTripMemberDto{
			TripID:      tripRec.Id,
			DisplayName: displayName,
			Status:      status,
			IsOwner:     ownerActor != "" && m.GetString("actor_key") == ownerActor,
			CreatedAt:   createdAt,
		})
	}

	return PlannedTripDto{
		ID:              tripRec.Id,
		Title:           tripRec.GetString("title"),
		TrailID:         tripRec.GetString("trail_id"),
		MassifID:        tripRec.GetString("massif_id"),
		StartDate:       tripRec.GetString("start_date"),
		EndDate:         tripRec.GetString("end_date"),
		InviteCode:      tripRec.GetString("invite_code"),
		LiveGroupCode:   tripRec.GetString("live_group_code"),
		SportMode:       tripRec.GetString("sport_mode"),
		Notes:           tripRec.GetString("notes"),
		IsOwner:         callerActorKey != "" && ownerActor == callerActorKey,
		CompanionsCount: len(members),
		Members:         members,
	}
}

func loadMembersForTrips(app core.App, tripIDs []string) (map[string][]*core.Record, error) {
	byTrip := make(map[string][]*core.Record, len(tripIDs))
	if len(tripIDs) == 0 {
		return byTrip, nil
	}

	args := make([]any, 0, len(tripIDs))
	for _, id := range tripIDs {
		args = append(args, id)
	}

	var memberRecs []*core.Record
	err := app.RecordQuery("planned_trip_members").
		AndWhere(dbx.In("trip_id", args...)).
		OrderBy("created ASC", "id ASC").
		All(&memberRecs)
	if err != nil {
		return nil, err
	}

	for _, rec := range memberRecs {
		tid := rec.GetString("trip_id")
		byTrip[tid] = append(byTrip[tid], rec)
	}
	return byTrip, nil
}

func loadHydratedTripDto(app core.App, tripRec *core.Record, callerActorKey string) (PlannedTripDto, error) {
	byTrip, err := loadMembersForTrips(app, []string{tripRec.Id})
	if err != nil {
		return PlannedTripDto{}, err
	}
	return buildPlannedTripDto(tripRec, byTrip[tripRec.Id], callerActorKey), nil
}

// ListPlannedTrips handles GET /live/trips and GET /api/v1/live/trips.
func (h *TrailLiveHandler) ListPlannedTrips(e *core.RequestEvent) error {
	if err := verifyLiveInternalSecret(e); err != nil {
		return err
	}
	deviceHash, actorID, err := h.requireHighlightActorIdentity(e)
	if err != nil {
		return err
	}
	actorKey := highlightActorKey(actorID, deviceHash)

	ownedRecs, err := e.App.FindRecordsByFilter(
		"planned_trips",
		"owner_actor = {:ak}",
		"start_date",
		200,
		0,
		dbx.Params{"ak": actorKey},
	)
	if err != nil {
		return err
	}

	memberLinks, err := e.App.FindRecordsByFilter(
		"planned_trip_members",
		"actor_key = {:ak}",
		"-created",
		200,
		0,
		dbx.Params{"ak": actorKey},
	)
	if err != nil {
		return err
	}

	tripsByID := make(map[string]*core.Record, len(ownedRecs)+len(memberLinks))
	for _, rec := range ownedRecs {
		tripsByID[rec.Id] = rec
	}

	var missingIDs []string
	for _, link := range memberLinks {
		tid := strings.TrimSpace(link.GetString("trip_id"))
		if tid == "" {
			continue
		}
		if _, exists := tripsByID[tid]; !exists {
			missingIDs = append(missingIDs, tid)
		}
	}

	if len(missingIDs) > 0 {
		extraTrips, findErr := e.App.FindRecordsByIds("planned_trips", missingIDs)
		if findErr != nil {
			return findErr
		}
		for _, rec := range extraTrips {
			tripsByID[rec.Id] = rec
		}
	}

	tripList := make([]*core.Record, 0, len(tripsByID))
	tripIDs := make([]string, 0, len(tripsByID))
	for id, rec := range tripsByID {
		tripList = append(tripList, rec)
		tripIDs = append(tripIDs, id)
	}

	sort.Slice(tripList, func(i, j int) bool {
		si := tripList[i].GetString("start_date")
		sj := tripList[j].GetString("start_date")
		if si != sj {
			return si < sj
		}
		return tripList[i].Id < tripList[j].Id
	})

	membersByTrip, err := loadMembersForTrips(e.App, tripIDs)
	if err != nil {
		return err
	}

	dtos := make([]PlannedTripDto, 0, len(tripList))
	for _, rec := range tripList {
		dtos = append(dtos, buildPlannedTripDto(rec, membersByTrip[rec.Id], actorKey))
	}

	return e.JSON(http.StatusOK, map[string]any{
		"trips": dtos,
	})
}

// CreatePlannedTrip handles POST /live/trips and POST /api/v1/live/trips.
func (h *TrailLiveHandler) CreatePlannedTrip(e *core.RequestEvent) error {
	if err := verifyLiveInternalSecret(e); err != nil {
		return err
	}
	deviceHash, actorID, err := h.requireHighlightActorIdentity(e)
	if err != nil {
		return err
	}
	actorKey := highlightActorKey(actorID, deviceHash)

	var req createPlannedTripRequest
	if err := e.BindBody(&req); err != nil {
		return apierr.Write(e, http.StatusBadRequest, "bad_request", "invalid_json_body", nil)
	}

	title := sanitizePlainText(req.Title, plannedTripMaxTitleRunes)
	if title == "" {
		return apierr.Write(e, http.StatusBadRequest, "bad_request", "invalid_title", nil)
	}

	startTime, startDate, ok := parsePlannedTripDate(req.StartDate)
	if !ok {
		return apierr.Write(e, http.StatusBadRequest, "bad_request", "invalid_start_date", nil)
	}

	endRaw := strings.TrimSpace(req.EndDate)
	if endRaw == "" {
		endRaw = startDate
	}
	endTime, endDate, ok := parsePlannedTripDate(endRaw)
	if !ok || endTime.Before(startTime) {
		return apierr.Write(e, http.StatusBadRequest, "bad_request", "invalid_end_date", nil)
	}

	trailID := sanitizePlainText(req.TrailID, plannedTripMaxIDRunes)
	massifID := sanitizePlainText(req.MassifID, plannedTripMaxIDRunes)
	sportMode := sanitizePlainText(req.SportMode, plannedTripMaxSportRunes)
	if sportMode == "" {
		sportMode = "hiking"
	}
	notes := sanitizePlainText(req.Notes, plannedTripMaxNotesRunes)
	displayName := resolvePlannedTripDisplayName(e.App, req.DisplayName, actorID)

	tripsCol, err := e.App.FindCachedCollectionByNameOrId("planned_trips")
	if err != nil {
		return err
	}
	membersCol, err := e.App.FindCachedCollectionByNameOrId("planned_trip_members")
	if err != nil {
		return err
	}

	inviteCode, err := generateUniqueTripInviteCode(e.App)
	if err != nil {
		return err
	}

	var tripRec *core.Record
	if txErr := e.App.RunInTransaction(func(txApp core.App) error {
		tripRec = core.NewRecord(tripsCol)
		tripRec.Set("title", title)
		tripRec.Set("trail_id", trailID)
		tripRec.Set("massif_id", massifID)
		tripRec.Set("start_date", startDate)
		tripRec.Set("end_date", endDate)
		tripRec.Set("owner_actor", actorKey)
		tripRec.Set("invite_code", inviteCode)
		tripRec.Set("sport_mode", sportMode)
		tripRec.Set("notes", notes)
		if err := txApp.Save(tripRec); err != nil {
			return err
		}

		memberRec := core.NewRecord(membersCol)
		memberRec.Set("trip_id", tripRec.Id)
		memberRec.Set("actor_key", actorKey)
		memberRec.Set("display_name", displayName)
		memberRec.Set("status", "going")
		return txApp.Save(memberRec)
	}); txErr != nil {
		return txErr
	}

	dto, err := loadHydratedTripDto(e.App, tripRec, actorKey)
	if err != nil {
		return err
	}
	return e.JSON(http.StatusOK, dto)
}

// JoinPlannedTrip handles POST /live/trips/{id}/join and POST /api/v1/live/trips/{id}/join.
func (h *TrailLiveHandler) JoinPlannedTrip(e *core.RequestEvent) error {
	if err := verifyLiveInternalSecret(e); err != nil {
		return err
	}
	deviceHash, actorID, err := h.requireHighlightActorIdentity(e)
	if err != nil {
		return err
	}
	actorKey := highlightActorKey(actorID, deviceHash)

	var req joinPlannedTripRequest
	if err := bindOptionalGroupBody(e, &req); err != nil {
		return err
	}

	tripIDParam := strings.TrimSpace(e.Request.PathValue("id"))
	inviteParam := strings.ToUpper(strings.TrimSpace(req.InviteCode))

	var tripRec *core.Record
	if tripIDParam != "" {
		if found, findErr := e.App.FindRecordById("planned_trips", tripIDParam); findErr == nil && found != nil {
			tripRec = found
		}
	}

	if tripRec != nil {
		if inviteParam != "" && !strings.EqualFold(inviteParam, tripRec.GetString("invite_code")) {
			return apierr.Write(e, http.StatusForbidden, "forbidden", "invalid_invite_code", nil)
		}
	} else {
		lookupCode := inviteParam
		if lookupCode == "" {
			lookupCode = strings.ToUpper(tripIDParam)
		}
		if lookupCode != "" {
			if found, findErr := e.App.FindFirstRecordByData("planned_trips", "invite_code", lookupCode); findErr == nil && found != nil {
				tripRec = found
			}
		}
	}

	if tripRec == nil {
		return apierr.Write(e, http.StatusNotFound, "not_found", "trip_not_found", nil)
	}

	membersCol, err := e.App.FindCachedCollectionByNameOrId("planned_trip_members")
	if err != nil {
		return err
	}

	cleanInputName := sanitizePlainText(req.DisplayName, plannedTripMaxDisplayNameRunes)
	if txErr := e.App.RunInTransaction(func(txApp core.App) error {
		existing, findErr := txApp.FindFirstRecordByFilter(
			"planned_trip_members",
			"trip_id = {:tid} && actor_key = {:ak}",
			dbx.Params{"tid": tripRec.Id, "ak": actorKey},
		)
		if findErr == nil && existing != nil {
			if cleanInputName != "" && existing.GetString("display_name") != cleanInputName {
				existing.Set("display_name", cleanInputName)
			}
			if existing.GetString("status") != "going" {
				existing.Set("status", "going")
			}
			return txApp.Save(existing)
		}

		displayName := cleanInputName
		if displayName == "" {
			displayName = resolvePlannedTripDisplayName(txApp, "", actorID)
		}
		memberRec := core.NewRecord(membersCol)
		memberRec.Set("trip_id", tripRec.Id)
		memberRec.Set("actor_key", actorKey)
		memberRec.Set("display_name", displayName)
		memberRec.Set("status", "going")
		return txApp.Save(memberRec)
	}); txErr != nil {
		return txErr
	}

	dto, err := loadHydratedTripDto(e.App, tripRec, actorKey)
	if err != nil {
		return err
	}
	return e.JSON(http.StatusOK, dto)
}

// DeletePlannedTrip handles DELETE /live/trips/{id} and DELETE /api/v1/live/trips/{id}.
func (h *TrailLiveHandler) DeletePlannedTrip(e *core.RequestEvent) error {
	if err := verifyLiveInternalSecret(e); err != nil {
		return err
	}
	deviceHash, actorID, err := h.requireHighlightActorIdentity(e)
	if err != nil {
		return err
	}
	actorKey := highlightActorKey(actorID, deviceHash)

	tripID := strings.TrimSpace(e.Request.PathValue("id"))
	if tripID == "" {
		return apierr.Write(e, http.StatusBadRequest, "bad_request", "invalid_trip_id", nil)
	}

	tripRec, err := e.App.FindRecordById("planned_trips", tripID)
	if err != nil || tripRec == nil {
		return apierr.Write(e, http.StatusNotFound, "not_found", "trip_not_found", nil)
	}

	if tripRec.GetString("owner_actor") != actorKey {
		return apierr.Write(e, http.StatusForbidden, "forbidden", "only_owner_can_delete", nil)
	}

	if txErr := e.App.RunInTransaction(func(txApp core.App) error {
		if _, err := txApp.DB().NewQuery(
			"DELETE FROM planned_trip_members WHERE trip_id = {:tid}",
		).Bind(dbx.Params{"tid": tripRec.Id}).Execute(); err != nil {
			return err
		}
		return txApp.Delete(tripRec)
	}); txErr != nil {
		return txErr
	}

	return e.JSON(http.StatusOK, map[string]any{
		"ok": true,
		"id": tripRec.Id,
	})
}

// ActivatePlannedTripGroup handles POST /live/trips/{id}/activate-group and
// POST /api/v1/live/trips/{id}/activate-group.
func (h *TrailLiveHandler) ActivatePlannedTripGroup(e *core.RequestEvent) error {
	if err := verifyLiveInternalSecret(e); err != nil {
		return err
	}
	deviceHash, actorID, err := h.requireHighlightActorIdentity(e)
	if err != nil {
		return err
	}
	actorKey := highlightActorKey(actorID, deviceHash)

	tripID := strings.TrimSpace(e.Request.PathValue("id"))
	if tripID == "" {
		return apierr.Write(e, http.StatusBadRequest, "bad_request", "invalid_trip_id", nil)
	}

	tripRec, err := e.App.FindRecordById("planned_trips", tripID)
	if err != nil || tripRec == nil {
		return apierr.Write(e, http.StatusNotFound, "not_found", "trip_not_found", nil)
	}

	var req activatePlannedTripGroupRequest
	if err := bindOptionalGroupBody(e, &req); err != nil {
		return err
	}

	memberRec, memberErr := e.App.FindFirstRecordByFilter(
		"planned_trip_members",
		"trip_id = {:tid} && actor_key = {:ak}",
		dbx.Params{"tid": tripRec.Id, "ak": actorKey},
	)
	isOwner := tripRec.GetString("owner_actor") == actorKey
	isMember := memberErr == nil && memberRec != nil
	if !isOwner && !isMember {
		return apierr.Write(e, http.StatusForbidden, "forbidden", "not_a_trip_member", nil)
	}

	displayName := sanitizePlainText(req.DisplayName, 24)
	if displayName == "" && memberRec != nil {
		displayName = sanitizePlainText(memberRec.GetString("display_name"), 24)
	}
	if displayName == "" {
		displayName = resolvePlannedTripDisplayName(e.App, "", actorID)
	}

	now := h.nowUTC()
	store := h.readyStore(e.App)
	groupDeviceHash := groupDeviceHashForTripActor(deviceHash, actorKey)

	existingCode := strings.TrimSpace(tripRec.GetString("live_group_code"))
	if existingCode != "" {
		if normalized, ok := normalizeAndValidateGroupCode(existingCode); ok {
			if meta, active := resolveActiveGroupCached(e.App, store, normalized, now); active {
				upsertGroupMemberInStore(store, meta.Code, groupDeviceHash, groupMemberUpsertInput{
					DisplayName:            displayName,
					ReplaceOptionalMetrics: false,
				}, now)
				dto, dtoErr := loadHydratedTripDto(e.App, tripRec, actorKey)
				if dtoErr != nil {
					return dtoErr
				}
				return e.JSON(http.StatusOK, map[string]any{
					"liveGroupCode": meta.Code,
					"trip":          dto,
				})
			}
		}
	}

	groupsCol, err := e.App.FindCachedCollectionByNameOrId("trail_groups")
	if err != nil {
		return err
	}

	code, err := generateUniqueGroupCode(e.App, store, now)
	if err != nil {
		return err
	}
	newExp := now.Add(groupDefaultTTL)
	trailID := strings.TrimSpace(tripRec.GetString("trail_id"))

	var groupRec *core.Record
	if txErr := e.App.RunInTransaction(func(txApp core.App) error {
		groupRec = core.NewRecord(groupsCol)
		groupRec.Set("code", code)
		groupRec.Set("trail_id", trailID)
		groupRec.Set("owner_device_hash", groupDeviceHash)
		groupRec.Set("expires_at", toPBDateTime(newExp))
		if err := txApp.Save(groupRec); err != nil {
			return err
		}

		tripRec.Set("live_group_code", code)
		return txApp.Save(tripRec)
	}); txErr != nil {
		return txErr
	}

	meta := live.CachedGroup{
		RecordID:        groupRec.Id,
		Code:            code,
		TrailID:         trailID,
		OwnerDeviceHash: groupDeviceHash,
		ExpiresAt:       newExp,
		LastDBSyncAt:    now,
	}
	store.UpsertGroup(meta)
	upsertGroupMemberInStore(store, code, groupDeviceHash, groupMemberUpsertInput{
		DisplayName:            displayName,
		ReplaceOptionalMetrics: true,
	}, now)

	dto, err := loadHydratedTripDto(e.App, tripRec, actorKey)
	if err != nil {
		return err
	}
	return e.JSON(http.StatusOK, map[string]any{
		"liveGroupCode": code,
		"trip":          dto,
	})
}
