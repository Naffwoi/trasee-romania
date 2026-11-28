package hooks

import (
	"fmt"

	"github.com/pocketbase/pocketbase/core"
	"pocketbase/util"
)

func CreateWaypointHandler() func(e *core.RecordRequestEvent) error {
	return func(e *core.RecordRequestEvent) error {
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
			e.Record.Set("iri", fmt.Sprintf("%s/api/v1/waypoint/%s", origin, e.Record.Id))
		}

		return e.App.UnsafeWithoutHooks().Save(e.Record)
	}
}
