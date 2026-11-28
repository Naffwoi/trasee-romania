package routes

import (
	"net/http"
	"strings"
	"time"

	"github.com/pocketbase/dbx"
	"github.com/pocketbase/pocketbase/core"
)

// sosTombstoneTTL is how long a resolved/cancelled clientSosId is remembered so a
// create that arrives afterwards (offline owner, delayed BLE relay) cannot
// resurrect it. 24 h covers chains of mules that each hold a packet up to 6 h.
const sosTombstoneTTL = 24 * time.Hour

// sosMaxPacketAgeSec (24 h, same as tombstones) is the longest a RELAYED packet
// may have been held, measured on a single device's clock, before the server
// refuses it. Owner creates are never rejected for age.
const sosMaxPacketAgeSec = int64(sosTombstoneTTL / time.Second)

// findSosTombstone returns the unexpired tombstone for (clientSosID, claimHash), or nil.
// Tombstones are bound to the claim that created them: one made by someone who merely
// heard the clientSosId over BLE (a different claim) never matches the owner's claim.
// A missing collection (pre-migration schema) is treated as "no tombstone".
func findSosTombstone(app core.App, clientSosID, claimHash string, now time.Time) (*core.Record, error) {
	if _, err := app.FindCachedCollectionByNameOrId("sos_tombstones"); err != nil {
		return nil, nil
	}
	normHash, ok := normalizeLowerHexFixed(claimHash, 16)
	if !ok {
		return nil, nil
	}
	cutoff := toPBDateTime(now.Add(-sosTombstoneTTL)).String()
	rec, err := app.FindFirstRecordByFilter(
		"sos_tombstones",
		"client_sos_id = {:cid} && claim_hash = {:ch} && resolved_at >= {:cutoff}",
		dbx.Params{"cid": clientSosID, "ch": normHash, "cutoff": cutoff},
	)
	if err != nil || rec == nil {
		return nil, nil
	}
	return rec, nil
}

// recordSosTombstone upserts the tombstone for (clientSosID, claimHash). Several
// tombstones with different claim hashes may coexist for one clientSosId, so an
// attacker's tombstone can neither overwrite nor shadow the owner's.
func recordSosTombstone(app core.App, clientSosID, claimHash string, now time.Time) error {
	col, err := app.FindCachedCollectionByNameOrId("sos_tombstones")
	if err != nil {
		return err
	}
	normHash, ok := normalizeLowerHexFixed(claimHash, 16)
	if !ok {
		return errSosRelayForbidden
	}
	existing, _ := app.FindFirstRecordByFilter(
		"sos_tombstones",
		"client_sos_id = {:cid} && claim_hash = {:ch}",
		dbx.Params{"cid": clientSosID, "ch": normHash},
	)
	if existing != nil {
		existing.Set("resolved_at", toPBDateTime(now))
		return app.Save(existing)
	}
	rec := core.NewRecord(col)
	rec.Set("client_sos_id", clientSosID)
	rec.Set("claim_hash", normHash)
	rec.Set("resolved_at", toPBDateTime(now))
	return app.Save(rec)
}

// pruneSosTombstones deletes tombstones older than the TTL.
func pruneSosTombstones(app core.App, now time.Time) error {
	if _, err := app.FindCachedCollectionByNameOrId("sos_tombstones"); err != nil {
		return nil
	}
	_, err := app.DB().NewQuery(
		"DELETE FROM sos_tombstones WHERE resolved_at < {:cutoff}",
	).Bind(dbx.Params{"cutoff": toPBDateTime(now.Add(-sosTombstoneTTL)).String()}).Execute()
	return err
}

func isSosResolutionStatus(st string) bool {
	st = strings.ToLower(strings.TrimSpace(st))
	return st == "resolved" || st == "cancelled"
}

// isSosExpiredStatus reports the auto-expired terminal-until-owner-reclaims status.
func isSosExpiredStatus(st string) bool {
	return strings.ToLower(strings.TrimSpace(st)) == "expired"
}

// respondSosTombstoned is the uniform response for resolve-without-record and
// create-after-resolve. It never carries an alert, so clients treat it as done.
func respondSosTombstoned(e *core.RequestEvent, clientSosID string) error {
	return e.JSON(http.StatusOK, map[string]any{
		"status":      "resolved",
		"tombstoned":  true,
		"clientSosId": clientSosID,
	})
}

// isStaleSosPacketAge reports whether a packet's age is past the 24 h relay
// limit. The age must have been measured on ONE device's clock (sender
// retry: now - createdAt; mule: muleNow - receivedAt). Absolute epochs are never
// compared with server time because phone clocks can be arbitrarily wrong.
// A missing age is never stale.
func isStaleSosPacketAge(ageSec *int64) bool {
	return ageSec != nil && *ageSec > sosMaxPacketAgeSec
}

// respondSosExpired is the uniform answer for a create/relay of an SOS that is
// already past its lifetime: no alert, no push, no broadcast, no rate-limit use.
func respondSosExpired(e *core.RequestEvent, clientSosID string) error {
	out := map[string]any{"status": "expired"}
	if clientSosID != "" {
		out["clientSosId"] = clientSosID
	}
	return e.JSON(http.StatusOK, out)
}

type mySosItem struct {
	ID          string `json:"id"`
	ClientSosID string `json:"clientSosId"`
	Status      string `json:"status"`
	CreatedAt   string `json:"createdAt"`
	LastSeenAt  string `json:"lastSeenAt"`
}

// sosMineWindow is how long a non-active (resolved/cancelled/legacy expired)
// alert stays listed by /sos/mine. Active alerts are always listed.
const sosMineWindow = 24 * time.Hour

// MySos handles GET /live/sos/mine: alerts owned by the calling device created,
// expiring or updated within the last 24 hours, with their effective status
// (active/expired/resolved/cancelled). Strictly read-only (no presence, no location, no broadcast).
// Returns 503 (never an empty list) when the backing store cannot be read.
func (h *TrailLiveHandler) MySos(e *core.RequestEvent) error {
	if err := verifyLiveInternalSecret(e); err != nil {
		return err
	}
	deviceHash, err := requireDeviceHash(e)
	if err != nil {
		return err
	}
	if err := HydrateLiveMemoryStore(e.App, h.memoryStore()); err != nil {
		return e.JSON(http.StatusServiceUnavailable, map[string]any{"message": "live_store_unavailable"})
	}
	now := h.nowUTC()
	recs, err := e.App.FindRecordsByFilter(
		"sos_alerts",
		"device_hash = {:dh} && (status = 'active' || created >= {:cutoff} || updated >= {:cutoff})",
		"-created",
		50,
		0,
		dbx.Params{"dh": deviceHash, "cutoff": toPBDateTime(now.Add(-sosMineWindow)).String()},
	)
	if err != nil {
		return e.JSON(http.StatusServiceUnavailable, map[string]any{"message": "live_store_unavailable"})
	}
	out := make([]mySosItem, 0, len(recs))
	for _, r := range recs {
		status := r.GetString("status")
		out = append(out, mySosItem{
			ID:          r.Id,
			ClientSosID: r.GetString("client_sos_id"),
			Status:      status,
			CreatedAt:   r.GetDateTime("created").Time().UTC().Format(time.RFC3339),
			LastSeenAt:  sosRecordLastSeen(r).Format(time.RFC3339),
		})
	}
	e.Response.Header().Set("Cache-Control", "no-store")
	return e.JSON(http.StatusOK, map[string]any{"active": out})
}
