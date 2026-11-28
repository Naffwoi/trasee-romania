package hooks

import (
	"database/sql"
	"errors"
	"fmt"
	"pocketbase/federation"
	"pocketbase/util"
	"strconv"
	"strings"

	pub "github.com/go-ap/activitypub"
	"github.com/meilisearch/meilisearch-go"
	"github.com/pocketbase/pocketbase/core"
)

func parseExplicitShowStartBool(raw any) (bool, bool) {
	switch v := raw.(type) {
	case bool:
		return v, true
	case string:
		s := strings.TrimSpace(strings.ToLower(v))
		if s == "" {
			return false, false
		}
		b, err := strconv.ParseBool(s)
		if err != nil {
			return false, false
		}
		return b, true
	case float64:
		return v != 0, true
	case int:
		return v != 0, true
	case int64:
		return v != 0, true
	case []string:
		if len(v) > 0 {
			return parseExplicitShowStartBool(v[len(v)-1])
		}
		return false, false
	case []any:
		if len(v) > 0 {
			return parseExplicitShowStartBool(v[len(v)-1])
		}
		return false, false
	default:
		return false, false
	}
}

// resolveSummitLogShowStart resolves the RD6-7 show_start flag for a create request.
// Per owner decision, show_start defaults to ON (true) when omitted from an HTTP
// request; the 200m endpoint privacy trim applies only when explicitly turned off.
func resolveSummitLogShowStart(e *core.RecordRequestEvent) bool {
	if e == nil || e.Record == nil {
		return true
	}
	if e.Request != nil {
		if info, err := e.RequestInfo(); err == nil && info != nil && info.Body != nil {
			if raw, exists := info.Body["show_start"]; exists {
				if parsed, ok := parseExplicitShowStartBool(raw); ok {
					return parsed
				}
			}
			return true
		}
	}
	return e.Record.GetBool("show_start")
}

// prepareSummitLogPolylineOnCreate derives summit_logs.polyline from an uploaded GPX
// file when the client left polyline blank, honoring show_start without touching the
// raw GPX attachment.
func prepareSummitLogPolylineOnCreate(e *core.RecordRequestEvent) {
	if e == nil || e.Record == nil {
		return
	}
	col := e.Record.Collection()
	if col == nil {
		return
	}
	hasShowStart := col.Fields.GetByName("show_start") != nil
	hasPolyline := col.Fields.GetByName("polyline") != nil
	if !hasShowStart && !hasPolyline {
		return
	}

	showStart := resolveSummitLogShowStart(e)
	if hasShowStart {
		e.Record.Set("show_start", showStart)
	}

	if !hasPolyline || strings.TrimSpace(e.Record.GetString("polyline")) != "" {
		return
	}
	if len(e.Record.GetUnsavedFiles("gpx")) == 0 && strings.TrimSpace(e.Record.GetString("gpx")) == "" {
		return
	}

	coords, err := util.ExtractRecordGPXCoords(e.App, e.Record)
	if err != nil {
		e.App.Logger().Warn("failed to derive summit_log polyline from gpx", "error", err)
		return
	}
	if len(coords) < 2 {
		return
	}
	if derived := util.BuildPublicSummitPolyline(coords, showStart); derived != "" {
		e.Record.Set("polyline", derived)
	}
}

func CreateSummitLogHandler(client meilisearch.ServiceManager) func(e *core.RecordRequestEvent) error {
	return func(e *core.RecordRequestEvent) error {
		prepareSummitLogPolylineOnCreate(e)
		if e != nil && e.Record != nil {
			if col := e.Record.Collection(); col != nil && col.Fields.GetByName("activity_type") != nil {
				if strings.TrimSpace(e.Record.GetString("activity_type")) == "" {
					e.Record.Set("activity_type", "hike")
				}
			}
		}

		err := e.Next()
		if err != nil {
			return err
		}

		// add local iri
		origin := util.Origin()
		if origin == "" {
			return fmt.Errorf("ORIGIN not set")
		}
		if e.Record.GetString("iri") == "" {
			e.Record.Set("iri", fmt.Sprintf("%s/api/v1/summit-log/%s", origin, e.Record.Id))
		}
		err = e.App.UnsafeWithoutHooks().Save(e.Record)
		if err != nil {
			return err
		}

		userActor, err := e.App.FindFirstRecordByData("activitypub_actors", "user", e.Auth.Id)
		if err != nil {
			return err
		}

		ctx, err := util.GetSafeActorContext(e.Request, userActor)
		if err != nil {
			return err
		}

		trail, err := e.App.FindRecordById("trails", e.Record.GetString("trail"))
		if err != nil {
			return err
		}

		if err := util.IndexTrails(e.App, []*core.Record{trail}, client); err != nil {
			return err
		}

		err = federation.CreateSummitLogActivity(e.App, ctx, e.Record, pub.CreateType)
		if err != nil {
			return err
		}

		_, err = util.InsertIntoFeed(e.App, userActor.Id, userActor.Id, e.Record.Id, util.SummitLogFeed)
		if err != nil {
			return err
		}

		return nil
	}
}

func UpdateSummitLogHandler() func(e *core.RecordRequestEvent) error {
	return func(e *core.RecordRequestEvent) error {

		err := e.Next()
		if err != nil {
			return err
		}

		userActor, err := e.App.FindFirstRecordByData("activitypub_actors", "user", e.Auth.Id)
		if err != nil {
			return err
		}

		ctx, err := util.GetSafeActorContext(e.Request, userActor)
		if err != nil {
			return err
		}

		err = federation.CreateSummitLogActivity(e.App, ctx, e.Record, pub.UpdateType)
		if err != nil {
			return err
		}
		return nil
	}
}

// DeleteSummitLogHandler runs on OnRecordAfterDeleteSuccess rather than on the
// delete request, so that summit logs removed by a cascade — when their trail is
// deleted, or when their author's account is — also retract their federated
// copies. Inside a transaction these hooks are deferred until after it commits,
// so the record is already gone by the time this runs and an error here cannot
// roll the deletion back.
//
// The Delete goes out before the trail is reindexed, and a failed reindex is
// only logged: the log is gone either way, and its followers must not miss
// the Delete because the search index is unreachable.
func DeleteSummitLogHandler(client meilisearch.ServiceManager) func(e *core.RecordEvent) error {
	return func(e *core.RecordEvent) error {
		var feedErr error
		if _, colErr := e.App.FindCollectionByNameOrId("feed"); colErr == nil {
			feedErr = util.DeleteFromFeed(e.App, e.Record.Id)
		} else if !errors.Is(colErr, sql.ErrNoRows) {
			feedErr = colErr
		}

		err := errors.Join(
			federation.CreateSummitLogDeleteActivity(e.App, e.Record),
			federation.StripObjectActivities(e.App, e.Record.GetString("iri")),
			feedErr,
		)
		if err != nil {
			return err
		}

		trail, err := e.App.FindRecordById("trails", e.Record.GetString("trail"))
		switch {
		case err == nil:
			if err := util.IndexTrails(e.App, []*core.Record{trail}, client); err != nil {
				e.App.Logger().Warn("trail could not be reindexed after summit log deletion",
					"trail", trail.Id, "summit_log", e.Record.Id, "error", err)
			}
		case errors.Is(err, sql.ErrNoRows):
			// The trail went first and took this log with it. Nothing is left
			// to reindex.
		default:
			e.App.Logger().Warn("trail of a deleted summit log could not be looked up for reindexing",
				"summit_log", e.Record.Id, "error", err)
		}

		return e.Next()
	}
}
