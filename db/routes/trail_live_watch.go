package routes

import (
	"crypto/rand"
	"crypto/sha256"
	"encoding/base64"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"strings"
	"time"

	"github.com/pocketbase/dbx"
	"github.com/pocketbase/pocketbase/core"

	"pocketbase/internal/apierr"
	"pocketbase/services/live"
	"pocketbase/util"
)

const (
	watchTokenRandomBytes = 32
	maxWatchExtendMinutes = 240
)

func formatWatchStatusBanner(st live.WatchEtaState) string {
	if st.CurrentEtaAt.IsZero() {
		return ""
	}
	hhmm := st.CurrentEtaAt.UTC().Format("15:04")
	if st.ExtendedMinutes > 0 {
		return fmt.Sprintf("ETA prelungit cu +%d min · sosire estimată %s UTC", st.ExtendedMinutes, hhmm)
	}
	return fmt.Sprintf("Sosire estimată %s UTC", hhmm)
}

// WatchTokenResponseDto is returned on POST /api/v1/live/groups/{code}/watch (201).
type WatchTokenResponseDto struct {
	Token     string `json:"token"`
	URL       string `json:"url"`
	ExpiresAt string `json:"expiresAt"`
	EtaAt     string `json:"eta_at,omitempty"`
}

// WatchEtaUpdateResponseDto is returned on POST /api/v1/live/groups/{code}/watch (200)
// when extending or updating an active watch session's ETA.
type WatchEtaUpdateResponseDto struct {
	EtaAt           string `json:"eta_at"`
	EtaAtCamel      string `json:"etaAt"`
	ExtendedMinutes int    `json:"extendedMinutes"`
	StatusBanner    string `json:"statusBanner,omitempty"`
}

// WatchMemberDto is the privacy-minimized public family view of one active group member.
// Deliberately omits memberId, deviceHash, and internal group metadata.
type WatchMemberDto struct {
	DisplayName  string  `json:"displayName"`
	ColorHex     string  `json:"colorHex"`
	Lat          float64 `json:"lat"`
	Lon          float64 `json:"lon"`
	UpdatedAt    string  `json:"updatedAt"`
	InNavigation bool    `json:"inNavigation"`
	OffTrail     bool    `json:"offTrail"`
	Stationary   bool    `json:"stationary"`
}

// WatchResponseDto is returned on GET /api/v1/live/watch/{token}.
type WatchResponseDto struct {
	TrailID         string           `json:"trailId,omitempty"`
	TrailName       string           `json:"trailName,omitempty"`
	ExpiresAt       string           `json:"expiresAt"`
	EtaAt           string           `json:"eta_at,omitempty"`
	ExtendedMinutes int              `json:"extendedMinutes,omitempty"`
	StatusBanner    string           `json:"statusBanner,omitempty"`
	Members         []WatchMemberDto `json:"members"`
}

type watchPostBodyDto struct {
	EtaAt           string `json:"eta_at"`
	EtaAtCamel      string `json:"etaAt"`
	ExtendMinutes   int    `json:"extendMinutes"`
	ExtendMinutesSn int    `json:"extend_minutes"`
	Rotate          bool   `json:"rotate"`
}

func parseWatchPostBody(r *http.Request) (watchPostBodyDto, error) {
	if r == nil || r.Body == nil {
		return watchPostBodyDto{}, nil
	}
	raw, err := io.ReadAll(io.LimitReader(r.Body, 4096))
	if err != nil {
		return watchPostBodyDto{}, err
	}
	trimmed := strings.TrimSpace(string(raw))
	if trimmed == "" || trimmed == "{}" {
		return watchPostBodyDto{}, nil
	}
	var dto watchPostBodyDto
	if err := json.Unmarshal([]byte(trimmed), &dto); err != nil {
		return watchPostBodyDto{}, err
	}
	return dto, nil
}

func hashWatchToken(rawToken string) string {
	sum := sha256.Sum256([]byte(rawToken))
	return hex.EncodeToString(sum[:])
}

func generateWatchToken() (token string, hash string, err error) {
	var buf [watchTokenRandomBytes]byte
	if _, err = rand.Read(buf[:]); err != nil {
		return "", "", err
	}
	token = base64.RawURLEncoding.EncodeToString(buf[:])
	return token, hashWatchToken(token), nil
}

// hydrateGroupWatchTokens loads persisted watch_token_hash values from trail_groups
// into RAM once per store instance so family watch links survive server restarts.
func hydrateGroupWatchTokens(app core.App, store *live.LiveMemoryStore) error {
	return store.EnsureWatchTokensHydrated(func(s *live.LiveMemoryStore) error {
		records, err := app.FindRecordsByFilter(
			"trail_groups",
			"watch_token_hash != ''",
			"",
			0,
			0,
			nil,
		)
		if err != nil {
			return err
		}
		for _, g := range records {
			code := strings.TrimSpace(g.GetString("code"))
			hash := strings.TrimSpace(g.GetString("watch_token_hash"))
			if code == "" || hash == "" {
				continue
			}
			createdAt := g.GetDateTime("watch_created_at").Time().UTC()
			if _, ok := s.SetGroupWatchToken(code, hash, createdAt); !ok {
				s.UpsertGroup(live.CachedGroup{
					RecordID:        g.Id,
					Code:            code,
					TrailID:         g.GetString("trail_id"),
					OwnerDeviceHash: g.GetString("owner_device_hash"),
					WatchTokenHash:  hash,
					WatchCreatedAt:  createdAt,
					ExpiresAt:       g.GetDateTime("expires_at").Time().UTC(),
					LastDBSyncAt:    g.GetDateTime("updated").Time().UTC(),
				})
			}
		}
		return nil
	})
}

func (h *TrailLiveHandler) resolveWatchGroup(app core.App, store *live.LiveMemoryStore, tokenHash string, now time.Time) (live.CachedGroup, bool) {
	_ = hydrateGroupWatchTokens(app, store)
	if meta, ok := store.GetActiveGroupByWatchHash(tokenHash, now); ok {
		return meta, true
	}
	rec, err := app.FindFirstRecordByData("trail_groups", "watch_token_hash", tokenHash)
	if err != nil || rec == nil {
		return live.CachedGroup{}, false
	}
	expDT := rec.GetDateTime("expires_at")
	if !expDT.IsZero() && expDT.Time().Before(now) {
		return live.CachedGroup{}, false
	}
	meta := live.CachedGroup{
		RecordID:        rec.Id,
		Code:            rec.GetString("code"),
		TrailID:         rec.GetString("trail_id"),
		OwnerDeviceHash: rec.GetString("owner_device_hash"),
		WatchTokenHash:  strings.TrimSpace(rec.GetString("watch_token_hash")),
		WatchCreatedAt:  rec.GetDateTime("watch_created_at").Time().UTC(),
		ExpiresAt:       expDT.Time().UTC(),
		LastDBSyncAt:    now,
	}
	store.UpsertGroup(meta)
	return meta, true
}

func resolveGroupOwnerHash(app core.App, meta live.CachedGroup) string {
	if h := strings.TrimSpace(meta.OwnerDeviceHash); h != "" {
		return h
	}
	if rec, err := app.FindFirstRecordByData("trail_groups", "code", meta.Code); err == nil && rec != nil {
		return strings.TrimSpace(rec.GetString("owner_device_hash"))
	}
	return ""
}

// CreateGroupWatch handles POST /live/groups/{code}/watch and /api/v1/live/groups/{code}/watch.
//
// - With empty body (or initial eta_at when no watch link is active): mints/rotates a 32-byte
//   random base64url family watch token (storing only its SHA-256 hash) and returns 201 Created.
// - With extendMinutes / eta_at on an active watch session (and rotate != true): extends/updates
//   the active watch session's ETA (strictly owner-authenticated, capped at +240 min cumulative)
//   without rotating the token, returning 200 OK.
func (h *TrailLiveHandler) CreateGroupWatch(e *core.RequestEvent) error {
	if err := verifyLiveInternalSecret(e); err != nil {
		return err
	}
	deviceHash, err := requireDeviceHash(e)
	if err != nil {
		return err
	}

	code, ok := normalizeAndValidateGroupCode(e.Request.PathValue("code"))
	if !ok {
		return apierr.Write(e, http.StatusBadRequest, "bad_request", "Invalid group code", nil)
	}

	bodyDto, bodyErr := parseWatchPostBody(e.Request)
	if bodyErr != nil {
		return apierr.Write(e, http.StatusBadRequest, "bad_request", "Invalid JSON payload", nil)
	}

	rawEta := strings.TrimSpace(bodyDto.EtaAt)
	if rawEta == "" {
		rawEta = strings.TrimSpace(bodyDto.EtaAtCamel)
	}
	extMin := bodyDto.ExtendMinutes
	if extMin == 0 {
		extMin = bodyDto.ExtendMinutesSn
	}

	var parsedEta time.Time
	if rawEta != "" {
		t, err := time.Parse(time.RFC3339, rawEta)
		if err != nil {
			return apierr.Write(e, http.StatusBadRequest, "bad_request", "Invalid eta_at RFC3339 timestamp", nil)
		}
		parsedEta = t.UTC()
	}

	now := h.nowUTC()
	store := h.readyStore(e.App)
	meta, active := resolveActiveGroupCached(e.App, store, code, now)
	if !active {
		return apierr.Write(e, http.StatusNotFound, "not_found", "Group not found or expired", nil)
	}

	activeWatchHash := strings.TrimSpace(meta.WatchTokenHash)
	if activeWatchHash == "" {
		if rec, err := e.App.FindFirstRecordByData("trail_groups", "code", code); err == nil && rec != nil {
			activeWatchHash = strings.TrimSpace(rec.GetString("watch_token_hash"))
		}
	}

	isEtaExtendOrUpdate := extMin != 0 || (rawEta != "" && activeWatchHash != "" && !bodyDto.Rotate)
	if isEtaExtendOrUpdate {
		ownerHash := resolveGroupOwnerHash(e.App, meta)
		if ownerHash == "" || deviceHash != ownerHash {
			return apierr.Write(e, http.StatusForbidden, "forbidden", "Only the watch session owner can extend ETA", nil)
		}
		if activeWatchHash == "" {
			return apierr.Write(e, http.StatusNotFound, "not_found", "No active watch session", nil)
		}
		if extMin < 0 {
			return apierr.Write(e, http.StatusBadRequest, "bad_request", "extendMinutes must be positive", nil)
		}

		if meta.WatchTokenHash != activeWatchHash {
			store.SetGroupWatchToken(code, activeWatchHash, meta.WatchCreatedAt)
		}

		st, _ := store.GetGroupWatchEta(code, activeWatchHash)
		if extMin > 0 {
			if st.ExtendedMinutes+extMin > maxWatchExtendMinutes {
				return apierr.Write(
					e,
					http.StatusBadRequest,
					"max_eta_extension_exceeded",
					fmt.Sprintf("Cumulative ETA extension cannot exceed +%d minutes", maxWatchExtendMinutes),
					nil,
				)
			}
			base := st.CurrentEtaAt
			if base.IsZero() {
				if !parsedEta.IsZero() {
					base = parsedEta
				} else {
					base = now
				}
			}
			if st.BaseEtaAt.IsZero() {
				st.BaseEtaAt = base.UTC()
			}
			st.CurrentEtaAt = base.Add(time.Duration(extMin) * time.Minute).UTC()
			st.ExtendedMinutes += extMin
		} else {
			if st.BaseEtaAt.IsZero() {
				st.BaseEtaAt = parsedEta
				st.CurrentEtaAt = parsedEta
				st.ExtendedMinutes = 0
			} else {
				diffMin := int(parsedEta.Sub(st.BaseEtaAt).Round(time.Minute) / time.Minute)
				if diffMin < 0 {
					return apierr.Write(e, http.StatusBadRequest, "bad_request", "eta_at cannot move earlier than baseline", nil)
				}
				if diffMin > maxWatchExtendMinutes {
					return apierr.Write(
						e,
						http.StatusBadRequest,
						"max_eta_extension_exceeded",
						fmt.Sprintf("Cumulative ETA extension cannot exceed +%d minutes", maxWatchExtendMinutes),
						nil,
					)
				}
				st.CurrentEtaAt = parsedEta
				st.ExtendedMinutes = diffMin
			}
		}

		store.SetGroupWatchEta(code, activeWatchHash, st)
		etaStr := st.CurrentEtaAt.UTC().Format(time.RFC3339)
		return e.JSON(http.StatusOK, WatchEtaUpdateResponseDto{
			EtaAt:           etaStr,
			EtaAtCamel:      etaStr,
			ExtendedMinutes: st.ExtendedMinutes,
			StatusBanner:    formatWatchStatusBanner(st),
		})
	}

	if _, isMember := store.GetGroupMember(code, deviceHash); !isMember {
		return apierr.Write(e, http.StatusForbidden, "forbidden", "Group membership required", nil)
	}

	token, tokenHash, err := generateWatchToken()
	if err != nil {
		return e.InternalServerError("Failed to generate watch token", err)
	}

	if _, err := e.App.DB().NewQuery(
		"UPDATE trail_groups SET watch_token_hash = {:hash}, watch_created_at = {:created} WHERE code = {:code}",
	).Bind(dbx.Params{
		"hash":    tokenHash,
		"created": toPBDateTime(now).String(),
		"code":    code,
	}).Execute(); err != nil {
		return err
	}

	if updated, ok := store.SetGroupWatchToken(code, tokenHash, now); ok {
		meta = updated
	}

	var initialEtaStr string
	if !parsedEta.IsZero() {
		store.SetGroupWatchEta(code, tokenHash, live.WatchEtaState{
			BaseEtaAt:       parsedEta,
			CurrentEtaAt:    parsedEta,
			ExtendedMinutes: 0,
		})
		initialEtaStr = parsedEta.UTC().Format(time.RFC3339)
	}

	expiresStr := now.Add(groupDefaultTTL).UTC().Format(time.RFC3339)
	if !meta.ExpiresAt.IsZero() {
		expiresStr = meta.ExpiresAt.UTC().Format(time.RFC3339)
	}

	return e.JSON(http.StatusCreated, WatchTokenResponseDto{
		Token:     token,
		URL:       util.OriginOrDefault() + "/unde/" + token,
		ExpiresAt: expiresStr,
		EtaAt:     initialEtaStr,
	})
}

// DeleteGroupWatch handles DELETE /live/groups/{code}/watch and /api/v1/live/groups/{code}/watch.
// Revokes the active family watch link for the group.
func (h *TrailLiveHandler) DeleteGroupWatch(e *core.RequestEvent) error {
	if err := verifyLiveInternalSecret(e); err != nil {
		return err
	}
	deviceHash, err := requireDeviceHash(e)
	if err != nil {
		return err
	}

	code, ok := normalizeAndValidateGroupCode(e.Request.PathValue("code"))
	if !ok {
		return apierr.Write(e, http.StatusBadRequest, "bad_request", "Invalid group code", nil)
	}

	now := h.nowUTC()
	store := h.readyStore(e.App)
	if _, active := resolveActiveGroupCached(e.App, store, code, now); !active {
		return apierr.Write(e, http.StatusNotFound, "not_found", "Group not found or expired", nil)
	}
	if _, isMember := store.GetGroupMember(code, deviceHash); !isMember {
		return apierr.Write(e, http.StatusForbidden, "forbidden", "Group membership required", nil)
	}

	if _, err := e.App.DB().NewQuery(
		"UPDATE trail_groups SET watch_token_hash = '', watch_created_at = '' WHERE code = {:code}",
	).Bind(dbx.Params{"code": code}).Execute(); err != nil {
		return err
	}

	store.SetGroupWatchToken(code, "", time.Time{})
	return e.NoContent(http.StatusNoContent)
}

// GetWatch handles GET /live/watch/{token} and /api/v1/live/watch/{token}.
// Public read-only family view requiring no device token or cookies.
func (h *TrailLiveHandler) GetWatch(e *core.RequestEvent) error {
	e.Response.Header().Set("Cache-Control", "no-store")
	e.Response.Header().Set("X-Robots-Tag", "noindex")

	if err := verifyLiveInternalSecret(e); err != nil {
		return err
	}

	token := strings.TrimSpace(e.Request.PathValue("token"))
	if len(token) < 16 || len(token) > 128 {
		return apierr.Write(e, http.StatusNotFound, "not_found", "Watch link not found or expired", nil)
	}

	now := h.nowUTC()
	store := h.readyStore(e.App)
	tokenHash := hashWatchToken(token)
	meta, active := h.resolveWatchGroup(e.App, store, tokenHash, now)
	if !active {
		return apierr.Write(e, http.StatusNotFound, "not_found", "Watch link not found or expired", nil)
	}

	trailName := ""
	if trailID := strings.TrimSpace(meta.TrailID); trailID != "" {
		if trailRec, err := e.App.FindRecordById("trails", trailID); err == nil && trailRec != nil {
			trailName = strings.TrimSpace(trailRec.GetString("name"))
		}
	}

	rawMembers := store.ListActiveGroupMembers(meta.Code, groupActiveMemberWindow, now)
	members := make([]WatchMemberDto, 0, len(rawMembers))
	for _, m := range rawMembers {
		// Members who joined but never sent a position sit at (0,0): omit them.
		if m.Lat == 0 && m.Lon == 0 {
			continue
		}
		updatedStr := now.UTC().Format(time.RFC3339)
		if !m.LastSeen.IsZero() {
			updatedStr = m.LastSeen.UTC().Format(time.RFC3339)
		}
		displayName := strings.TrimSpace(m.DisplayName)
		if displayName == "" {
			displayName = groupDefaultDisplayName
		}
		colorHex := m.ColorHex
		if colorHex == "" {
			colorHex = groupMemberPalette[0]
		}
		members = append(members, WatchMemberDto{
			DisplayName:  displayName,
			ColorHex:     colorHex,
			Lat:          m.Lat,
			Lon:          m.Lon,
			UpdatedAt:    updatedStr,
			InNavigation: m.InNavigation,
			OffTrail:     m.OffTrail,
			Stationary:   m.Stationary,
		})
	}

	expiresStr := now.Add(groupDefaultTTL).UTC().Format(time.RFC3339)
	if !meta.ExpiresAt.IsZero() {
		expiresStr = meta.ExpiresAt.UTC().Format(time.RFC3339)
	}

	var etaStr, statusBanner string
	var extendedMin int
	if st, hasEta := store.GetGroupWatchEta(meta.Code, tokenHash); hasEta && !st.CurrentEtaAt.IsZero() {
		etaStr = st.CurrentEtaAt.UTC().Format(time.RFC3339)
		extendedMin = st.ExtendedMinutes
		statusBanner = formatWatchStatusBanner(st)
	}

	return e.JSON(http.StatusOK, WatchResponseDto{
		TrailID:         strings.TrimSpace(meta.TrailID),
		TrailName:       trailName,
		ExpiresAt:       expiresStr,
		EtaAt:           etaStr,
		ExtendedMinutes: extendedMin,
		StatusBanner:    statusBanner,
		Members:         members,
	})
}
