package routes

import (
	"context"
	"math"
	"time"

	"github.com/pocketbase/pocketbase/core"
)

type sosRouteSaveCtxKey struct{}

// saveSosFromRoute saves an sos_alerts record on behalf of a /live route. The
// route itself updates the memory store, broadcasts and writes tombstones, so the
// admin-sync hook skips saves carrying this context flag (no double broadcast).
func saveSosFromRoute(app core.App, rec *core.Record) error {
	return app.SaveWithContext(context.WithValue(context.Background(), sosRouteSaveCtxKey{}, true), rec)
}

func isSosRouteSave(ctx context.Context) bool {
	if ctx == nil {
		return false
	}
	v, _ := ctx.Value(sosRouteSaveCtxKey{}).(bool)
	return v
}

// setSosLastSeenForward sets last_seen_at only when t is strictly later than the
// stored value: it never moves backward, whatever the write path or clock.
func setSosLastSeenForward(rec *core.Record, t time.Time) {
	cur := rec.GetDateTime("last_seen_at")
	if !cur.IsZero() && !t.After(cur.Time()) {
		return
	}
	rec.Set("last_seen_at", toPBDateTime(t))
}

// registerSosAdminSyncHook keeps the live memory store coherent with sos_alerts
// changes that did NOT come through a /live route (e.g. a superuser closing an
// alert in the PocketBase admin UI). A change to resolved/cancelled is then
// handled like an owner resolve: store updated, status broadcast to live streams
// and nearby lists, tombstone written for (clientSosId, claimHash).
func (h *TrailLiveHandler) registerSosAdminSyncHook(app core.App) {
	app.OnRecordAfterUpdateSuccess("sos_alerts").BindFunc(func(e *core.RecordEvent) error {
		if err := e.Next(); err != nil {
			return err
		}
		if isSosRouteSave(e.Context) {
			return nil
		}
		h.syncSosAfterExternalSave(e.App, e.Record)
		return nil
	})
}

func (h *TrailLiveHandler) syncSosAfterExternalSave(app core.App, rec *core.Record) {
	now := h.nowUTC()
	store := h.readyStore(app)
	store.UpsertSos(recordToCachedSos(rec))

	if !isSosResolutionStatus(rec.GetString("status")) {
		return
	}
	// Only the transition into a terminal status is announced.
	if orig := rec.Original(); orig != nil && isSosResolutionStatus(orig.GetString("status")) {
		return
	}
	cid := rec.GetString("client_sos_id")
	claim := rec.GetString("sos_claim_hash")
	if cid != "" && claim != "" {
		if err := recordSosTombstone(app, cid, claim, now); err != nil {
			app.Logger().Warn("sos admin close: tombstone failed", "id", rec.Id, "error", err)
		}
	}
	responding, _ := loadActiveRespondersMap(app, rec.Id, now)
	if responding == nil {
		responding = map[string]bool{}
	}
	h.broadcastSosRecord(rec, responding)
}

// ownerPacketEpoch returns the owner's own packet stamp (unix seconds) when it is
// a sane positive value. It is deliberately not clamped to server time: it is the
// owner's stamp sequence, which relays echo unchanged.
func ownerPacketEpoch(raw *float64) (int64, bool) {
	if raw == nil || math.IsNaN(*raw) || math.IsInf(*raw, 0) || *raw <= 0 || *raw > 4102444800 {
		return 0, false
	}
	return int64(math.Round(*raw)), true
}
