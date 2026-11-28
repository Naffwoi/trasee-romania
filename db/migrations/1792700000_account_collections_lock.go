package migrations

import (
	"database/sql"
	"errors"

	"github.com/pocketbase/pocketbase/core"
	m "github.com/pocketbase/pocketbase/migrations"
	"github.com/pocketbase/pocketbase/tools/types"
)

func init() {
	m.Register(upAccountCollectionsLock1792700000, downAccountCollectionsLock1792700000)
}

// accountHiddenUserFields are personal profile fields served only by
// /api/v1/account; hiding them keeps them out of the users collection API
// (and the pb_auth cookie record) that API keys can read. "language" stays
// visible: the web hooks read it from the auth record for locale.
var accountHiddenUserFields1792700000 = []string{"phone", "city", "name", "experience_level"}

func setUserProfileFieldsHidden1792700000(app core.App, hidden bool) error {
	users, err := app.FindCollectionByNameOrId("users")
	if err != nil {
		if errors.Is(err, sql.ErrNoRows) {
			return nil
		}
		return err
	}
	changed := false
	for _, name := range accountHiddenUserFields1792700000 {
		f := users.Fields.GetByName(name)
		if f == nil || f.GetHidden() == hidden {
			continue
		}
		f.SetHidden(hidden)
		changed = true
	}
	if !changed {
		return nil
	}
	return app.Save(users)
}

func upAccountCollectionsLock1792700000(app core.App) error {
	if err := setUserProfileFieldsHidden1792700000(app, true); err != nil {
		return err
	}
	for _, name := range []string{"emergency_contacts", "consents"} {
		col, err := app.FindCollectionByNameOrId(name)
		if err != nil {
			if errors.Is(err, sql.ErrNoRows) {
				continue
			}
			return err
		}
		if col.ListRule != nil || col.ViewRule != nil || col.DeleteRule != nil {
			col.ListRule = nil
			col.ViewRule = nil
			if name == "emergency_contacts" {
				col.DeleteRule = nil
			}
			if err := app.Save(col); err != nil {
				return err
			}
		}
	}
	return nil
}

func downAccountCollectionsLock1792700000(app core.App) error {
	if err := setUserProfileFieldsHidden1792700000(app, false); err != nil {
		return err
	}
	for _, name := range []string{"emergency_contacts", "consents"} {
		col, err := app.FindCollectionByNameOrId(name)
		if err != nil {
			if errors.Is(err, sql.ErrNoRows) {
				continue
			}
			return err
		}
		col.ListRule = types.Pointer(accountOwnerRule)
		col.ViewRule = types.Pointer(accountOwnerRule)
		if name == "emergency_contacts" {
			col.DeleteRule = types.Pointer(accountOwnerRule)
		}
		if err := app.Save(col); err != nil {
			return err
		}
	}
	return nil
}
