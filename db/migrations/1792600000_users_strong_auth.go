package migrations

import (
	"database/sql"
	"encoding/json"
	"errors"
	"slices"

	"github.com/pocketbase/dbx"
	"github.com/pocketbase/pocketbase/core"
	m "github.com/pocketbase/pocketbase/migrations"
)

const usersStrongAuthMigrationStateParamID1792600000 = "migration_1792600000_users_strong_auth"

type usersStrongAuthMigrationState1792600000 struct {
	AddedUserFields []string `json:"added_user_fields"`
}

func init() {
	m.Register(upUsersStrongAuth1792600000, downUsersStrongAuth1792600000)
}

func loadUsersStrongAuthMigrationState1792600000(app core.App) (*usersStrongAuthMigrationState1792600000, bool, error) {
	var raw string
	err := app.DB().
		NewQuery("SELECT value FROM _params WHERE id = {:id}").
		Bind(dbx.Params{"id": usersStrongAuthMigrationStateParamID1792600000}).
		Row(&raw)
	if err != nil {
		if errors.Is(err, sql.ErrNoRows) {
			return nil, false, nil
		}
		return nil, false, err
	}
	var state usersStrongAuthMigrationState1792600000
	if err := json.Unmarshal([]byte(raw), &state); err != nil {
		return nil, false, err
	}
	return &state, true, nil
}

func saveUsersStrongAuthMigrationState1792600000(app core.App, state usersStrongAuthMigrationState1792600000) error {
	b, err := json.Marshal(state)
	if err != nil {
		return err
	}
	_, err = app.DB().
		NewQuery("INSERT OR IGNORE INTO _params (id, value) VALUES ({:id}, {:val})").
		Bind(dbx.Params{
			"id":  usersStrongAuthMigrationStateParamID1792600000,
			"val": string(b),
		}).
		Execute()
	return err
}

func deleteUsersStrongAuthMigrationState1792600000(app core.App) error {
	_, err := app.DB().
		NewQuery("DELETE FROM _params WHERE id = {:id}").
		Bind(dbx.Params{"id": usersStrongAuthMigrationStateParamID1792600000}).
		Execute()
	return err
}

func upUsersStrongAuth1792600000(app core.App) error {
	col, err := app.FindCollectionByNameOrId("users")
	if err != nil {
		return err
	}

	_, hasState, err := loadUsersStrongAuthMigrationState1792600000(app)
	if err != nil {
		return err
	}

	strongAuthFields := []core.Field{
		&core.BoolField{Name: "password_set", Hidden: true},
		&core.DateField{Name: "last_strong_auth_at", Hidden: true},
	}

	var addedFields []string
	changed := false
	for _, field := range strongAuthFields {
		if col.Fields.GetByName(field.GetName()) == nil {
			col.Fields.Add(field)
			addedFields = append(addedFields, field.GetName())
			changed = true
		}
	}
	addedPasswordSet := slices.Contains(addedFields, "password_set")

	if !hasState {
		if err := saveUsersStrongAuthMigrationState1792600000(app, usersStrongAuthMigrationState1792600000{
			AddedUserFields: addedFields,
		}); err != nil {
			return err
		}
	}

	if changed {
		if err := app.Save(col); err != nil {
			return err
		}
	}

	if addedPasswordSet {
		// Safe default for existing accounts: treat them as having a password set
		// (existing OAuth-only users can set a password via "forgot password").
		if _, err := app.DB().NewQuery("UPDATE users SET password_set = 1").Execute(); err != nil {
			return err
		}
	}

	return nil
}

func downUsersStrongAuth1792600000(app core.App) error {
	state, hasState, err := loadUsersStrongAuthMigrationState1792600000(app)
	if err != nil {
		return err
	}

	col, err := app.FindCollectionByNameOrId("users")
	if err != nil || col == nil {
		return deleteUsersStrongAuthMigrationState1792600000(app)
	}

	fieldsToRemove := []string{"password_set", "last_strong_auth_at"}
	if hasState && state != nil {
		fieldsToRemove = state.AddedUserFields
	}

	changed := false
	for _, name := range fieldsToRemove {
		if col.Fields.GetByName(name) != nil {
			col.Fields.RemoveByName(name)
			changed = true
		}
	}

	if changed {
		if err := app.Save(col); err != nil {
			return err
		}
	}

	return deleteUsersStrongAuthMigrationState1792600000(app)
}
