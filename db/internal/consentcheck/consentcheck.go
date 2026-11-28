package consentcheck

import (
	"slices"

	"github.com/pocketbase/dbx"
	"github.com/pocketbase/pocketbase/core"
)

// RequiredLegalDocs lists the legal documents that every account must accept at
// their currently published version.
var RequiredLegalDocs = []string{"privacy", "terms"}

// MissingRequiredConsents returns the ordered slice of required legal documents
// whose current non-empty version has not yet been accepted by userID.
func MissingRequiredConsents(app core.App, userID string) ([]string, error) {
	reqDocs := make([]any, len(RequiredLegalDocs))
	for i, doc := range RequiredLegalDocs {
		reqDocs[i] = doc
	}
	var rows []string
	err := app.DB().
		Select("ld.document").
		From("legal_documents ld").
		Where(dbx.And(
			dbx.In("ld.document", reqDocs...),
			dbx.NewExp("TRIM(ld.version) != ''"),
			dbx.NewExp(
				"NOT EXISTS (SELECT 1 FROM consents c WHERE c.user = {:uid} AND c.document = ld.document AND c.version = TRIM(ld.version))",
				dbx.Params{"uid": userID},
			),
		)).
		Column(&rows)
	if err != nil {
		return nil, err
	}
	missing := make([]string, 0, len(rows))
	for _, doc := range RequiredLegalDocs {
		if slices.Contains(rows, doc) {
			missing = append(missing, doc)
		}
	}
	return missing, nil
}
