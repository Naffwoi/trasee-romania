package migrations

import (
	"database/sql"
	"encoding/json"
	"errors"
	"slices"

	"github.com/pocketbase/dbx"
	"github.com/pocketbase/pocketbase/core"
	m "github.com/pocketbase/pocketbase/migrations"
	"github.com/pocketbase/pocketbase/tools/types"
)

const (
	accountsMigrationStateParamID1792500000 = "migration_1792500000_accounts_profile_consents"
	accountOwnerRule                        = `@request.auth.id != "" && user = @request.auth.id`
)

type accountsMigrationState1792500000 struct {
	AddedUserFields        []string `json:"added_user_fields"`
	CreatedCollections     []string `json:"created_collections"`
	PreviousUserDeleteRule *string  `json:"previous_user_delete_rule"`
}

func init() {
	m.Register(upAccountsProfileConsents1792500000, downAccountsProfileConsents1792500000)
}

func loadAccountsMigrationState1792500000(app core.App) (*accountsMigrationState1792500000, bool, error) {
	var raw string
	err := app.DB().
		NewQuery("SELECT value FROM _params WHERE id = {:id}").
		Bind(dbx.Params{"id": accountsMigrationStateParamID1792500000}).
		Row(&raw)
	if err != nil {
		if errors.Is(err, sql.ErrNoRows) {
			return nil, false, nil
		}
		return nil, false, err
	}
	var state accountsMigrationState1792500000
	if err := json.Unmarshal([]byte(raw), &state); err != nil {
		return nil, false, err
	}
	return &state, true, nil
}

func saveAccountsMigrationState1792500000(app core.App, state accountsMigrationState1792500000) error {
	b, err := json.Marshal(state)
	if err != nil {
		return err
	}
	_, err = app.DB().
		NewQuery("INSERT OR IGNORE INTO _params (id, value) VALUES ({:id}, {:val})").
		Bind(dbx.Params{
			"id":  accountsMigrationStateParamID1792500000,
			"val": string(b),
		}).
		Execute()
	return err
}

func deleteAccountsMigrationState1792500000(app core.App) error {
	_, err := app.DB().
		NewQuery("DELETE FROM _params WHERE id = {:id}").
		Bind(dbx.Params{"id": accountsMigrationStateParamID1792500000}).
		Execute()
	return err
}

func upAccountsProfileConsents1792500000(app core.App) error {
	_, hasState, err := loadAccountsMigrationState1792500000(app)
	if err != nil {
		return err
	}

	usersCol, addedFields, prevDeleteRule, err := addProfileFieldsToUsers1792500000(app)
	if err != nil {
		return err
	}

	var createdCollections []string
	ecCreated, err := createEmergencyContactsCollection1792500000(app, usersCol.Id)
	if err != nil {
		return err
	}
	if ecCreated {
		createdCollections = append(createdCollections, "emergency_contacts")
	}

	consentsCreated, err := createConsentsCollection1792500000(app, usersCol.Id)
	if err != nil {
		return err
	}
	if consentsCreated {
		createdCollections = append(createdCollections, "consents")
	}

	legalCreated, err := createLegalDocumentsCollection1792500000(app)
	if err != nil {
		return err
	}
	if legalCreated {
		createdCollections = append(createdCollections, "legal_documents")
	}

	if !hasState {
		if err := saveAccountsMigrationState1792500000(app, accountsMigrationState1792500000{
			AddedUserFields:        addedFields,
			CreatedCollections:     createdCollections,
			PreviousUserDeleteRule: prevDeleteRule,
		}); err != nil {
			return err
		}
	}

	return seedLegalDocuments1792500000(app)
}

func downAccountsProfileConsents1792500000(app core.App) error {
	state, hasState, err := loadAccountsMigrationState1792500000(app)
	if err != nil {
		return err
	}

	if hasState && state != nil {
		for _, name := range []string{"legal_documents", "consents", "emergency_contacts"} {
			if !slices.Contains(state.CreatedCollections, name) {
				continue
			}
			col, err := app.FindCollectionByNameOrId(name)
			if err != nil || col == nil {
				continue
			}
			if err := app.Delete(col); err != nil {
				return err
			}
		}
	}

	usersCol, err := app.FindCollectionByNameOrId("users")
	if err != nil || usersCol == nil {
		return deleteAccountsMigrationState1792500000(app)
	}

	if hasState && state != nil {
		for _, name := range state.AddedUserFields {
			usersCol.Fields.RemoveByName(name)
		}
		usersCol.DeleteRule = state.PreviousUserDeleteRule
	} else {
		for _, name := range []string{"phone", "city", "language", "experience_level"} {
			usersCol.Fields.RemoveByName(name)
		}
	}

	if err := app.Save(usersCol); err != nil {
		return err
	}
	return deleteAccountsMigrationState1792500000(app)
}

func addProfileFieldsToUsers1792500000(app core.App) (*core.Collection, []string, *string, error) {
	col, err := app.FindCollectionByNameOrId("users")
	if err != nil {
		return nil, nil, nil, err
	}

	var prevDeleteRule *string
	if col.DeleteRule != nil {
		v := *col.DeleteRule
		prevDeleteRule = &v
	}

	profileFields := []core.Field{
		&core.TextField{Name: "name", Max: 80},
		&core.TextField{Name: "phone", Max: 32},
		&core.TextField{Name: "city", Max: 80},
		&core.SelectField{Name: "language", Values: []string{"ro", "en"}, MaxSelect: 1},
		&core.SelectField{Name: "experience_level", Values: []string{"beginner", "intermediate", "advanced"}, MaxSelect: 1},
	}

	changed := false
	var addedFields []string
	for _, field := range profileFields {
		if col.Fields.GetByName(field.GetName()) == nil {
			col.Fields.Add(field)
			addedFields = append(addedFields, field.GetName())
			changed = true
		}
	}

	if col.DeleteRule != nil {
		col.DeleteRule = nil
		changed = true
	}

	if changed {
		if err := app.Save(col); err != nil {
			return nil, nil, nil, err
		}
	}
	return col, addedFields, prevDeleteRule, nil
}

func createEmergencyContactsCollection1792500000(app core.App, usersCollectionID string) (bool, error) {
	if existing, err := app.FindCollectionByNameOrId("emergency_contacts"); err == nil && existing != nil {
		if existing.CreateRule != nil || existing.UpdateRule != nil {
			existing.CreateRule = nil
			existing.UpdateRule = nil
			return false, app.Save(existing)
		}
		return false, nil
	}

	col := core.NewBaseCollection("emergency_contacts")
	col.ListRule = types.Pointer(accountOwnerRule)
	col.ViewRule = types.Pointer(accountOwnerRule)
	col.CreateRule = nil
	col.UpdateRule = nil
	col.DeleteRule = types.Pointer(accountOwnerRule)

	col.Fields.Add(
		&core.RelationField{
			Name:          "user",
			CollectionId:  usersCollectionID,
			Required:      true,
			MaxSelect:     1,
			CascadeDelete: true,
		},
		&core.TextField{
			Name:     "name",
			Required: true,
			Max:      80,
		},
		&core.TextField{
			Name:     "phone",
			Required: true,
			Max:      32,
		},
		&core.TextField{
			Name: "relation",
			Max:  40,
		},
		&core.TextField{
			Name: "medical_notes",
			Max:  1000,
		},
		&core.AutodateField{Name: "created", OnCreate: true},
		&core.AutodateField{Name: "updated", OnCreate: true, OnUpdate: true},
	)

	col.AddIndex("idx_emergency_contacts_user", true, "`user`", "")

	if err := app.Save(col); err != nil {
		return false, err
	}
	return true, nil
}

func createConsentsCollection1792500000(app core.App, usersCollectionID string) (bool, error) {
	if existing, err := app.FindCollectionByNameOrId("consents"); err == nil && existing != nil {
		if existing.CreateRule != nil || existing.UpdateRule != nil || existing.DeleteRule != nil {
			existing.CreateRule = nil
			existing.UpdateRule = nil
			existing.DeleteRule = nil
			return false, app.Save(existing)
		}
		return false, nil
	}

	col := core.NewBaseCollection("consents")
	col.ListRule = types.Pointer(accountOwnerRule)
	col.ViewRule = types.Pointer(accountOwnerRule)
	col.CreateRule = nil
	col.UpdateRule = nil
	col.DeleteRule = nil

	col.Fields.Add(
		&core.RelationField{
			Name:          "user",
			CollectionId:  usersCollectionID,
			Required:      true,
			MaxSelect:     1,
			CascadeDelete: true,
		},
		&core.SelectField{
			Name:      "document",
			Values:    []string{"privacy", "terms", "emergency_data"},
			Required:  true,
			MaxSelect: 1,
		},
		&core.TextField{
			Name:     "version",
			Required: true,
			Max:      32,
		},
		&core.AutodateField{
			Name:     "accepted_at",
			OnCreate: true,
		},
	)

	col.AddIndex("idx_consents_user_document", false, "`user`, `document`", "")

	if err := app.Save(col); err != nil {
		return false, err
	}
	return true, nil
}

func createLegalDocumentsCollection1792500000(app core.App) (bool, error) {
	if _, err := app.FindCollectionByNameOrId("legal_documents"); err == nil {
		return false, nil
	}

	col := core.NewBaseCollection("legal_documents")
	col.ListRule = types.Pointer("")
	col.ViewRule = types.Pointer("")
	col.CreateRule = nil
	col.UpdateRule = nil
	col.DeleteRule = nil

	col.Fields.Add(
		&core.SelectField{
			Name:      "document",
			Values:    []string{"privacy", "terms"},
			Required:  true,
			MaxSelect: 1,
		},
		&core.TextField{
			Name:     "version",
			Required: true,
			Max:      32,
		},
		&core.TextField{
			Name: "title",
			Max:  200,
		},
		&core.TextField{
			Name: "body_md",
			Max:  200000,
		},
		&core.AutodateField{Name: "created", OnCreate: true},
		&core.AutodateField{Name: "updated", OnCreate: true, OnUpdate: true},
	)

	col.AddIndex("idx_legal_documents_document", true, "`document`", "")

	if err := app.Save(col); err != nil {
		return false, err
	}
	return true, nil
}

func seedLegalDocuments1792500000(app core.App) error {
	col, err := app.FindCollectionByNameOrId("legal_documents")
	if err != nil {
		return err
	}

	seeds := []struct {
		document string
		version  string
		title    string
		bodyMD   string
	}{
		{
			document: "privacy",
			version:  "0.1-draft",
			title:    "Politica de confidențialitate",
			bodyMD:   "Textul politicii este în lucru.",
		},
		{
			document: "terms",
			version:  "0.1-draft",
			title:    "Termeni și condiții",
			bodyMD:   "Textul politicii este în lucru.",
		},
	}

	for _, seed := range seeds {
		existing, err := app.FindFirstRecordByFilter("legal_documents", "document = {:doc}", dbx.Params{"doc": seed.document})
		if err == nil && existing != nil {
			continue
		}
		record := core.NewRecord(col)
		record.Set("document", seed.document)
		record.Set("version", seed.version)
		record.Set("title", seed.title)
		record.Set("body_md", seed.bodyMD)
		if err := app.Save(record); err != nil {
			return err
		}
	}

	return nil
}
