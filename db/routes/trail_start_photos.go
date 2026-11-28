package routes

import (
	"database/sql"
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"strings"
	"unicode/utf8"

	"pocketbase/internal/apierr"
	"pocketbase/services/env"
	"pocketbase/util"

	"github.com/pocketbase/dbx"
	"github.com/pocketbase/pocketbase/apis"
	"github.com/pocketbase/pocketbase/core"
	"github.com/pocketbase/pocketbase/tools/filesystem"
)

const (
	maxVisibleStartPhotosPerTrail = 3
	startPhotoAutoHideReports     = 2
	maxStartPhotoReportReasonLen  = 120
)

var startPhotoStreetPreviewService = env.DefaultStreetPreviewService

// TrailStartPhotoDto is the public JSON shape for a trail start photo.
type TrailStartPhotoDto struct {
	ID         string `json:"id"`
	Trail      string `json:"trail"`
	Author     string `json:"author"`
	AuthorName string `json:"author_name"`
	PhotoURL   string `json:"photo_url"`
	ThumbURL   string `json:"thumb_url"`
	Created    string `json:"created"`
	Status     string `json:"status"`
}

// RegisterTrailStartPhotoRoutes wires public/authenticated trail start photo endpoints.
func RegisterTrailStartPhotoRoutes(se *core.ServeEvent) {
	if se == nil || se.Router == nil {
		return
	}

	se.Router.GET("/api/v1/trails/{id}/start-photos", trailStartPhotosList)
	se.Router.GET("/trails/{id}/start-photos", trailStartPhotosList)

	se.Router.POST("/api/v1/trails/{id}/start-photos", trailStartPhotoCreate).Bind(apis.RequireAuth())
	se.Router.POST("/trails/{id}/start-photos", trailStartPhotoCreate).Bind(apis.RequireAuth())

	se.Router.POST("/api/v1/trail-start-photos/{id}/report", trailStartPhotoReport).Bind(apis.RequireAuth())
	se.Router.POST("/trail-start-photos/{id}/report", trailStartPhotoReport).Bind(apis.RequireAuth())
}

func startPhotoURLs(recordID, filename string) (string, string) {
	cleaned := strings.TrimSpace(filename)
	if cleaned == "" || recordID == "" {
		return "", ""
	}
	base := "/api/v1/files/trail_start_photos/" + recordID + "/" + cleaned
	return base, base + "?thumb=300x300"
}

func loadUserDisplayNamesMap(app core.App, userIDs []string) map[string]string {
	unique := make([]string, 0, len(userIDs))
	seen := make(map[string]struct{}, len(userIDs))
	for _, id := range userIDs {
		id = strings.TrimSpace(id)
		if id == "" {
			continue
		}
		if _, ok := seen[id]; ok {
			continue
		}
		seen[id] = struct{}{}
		unique = append(unique, id)
	}
	out := make(map[string]string, len(unique))
	if len(unique) == 0 {
		return out
	}
	recs, err := app.FindRecordsByIds("users", unique)
	if err != nil {
		return out
	}
	for _, u := range recs {
		name := strings.TrimSpace(u.GetString("name"))
		if name == "" {
			name = strings.TrimSpace(u.GetString("username"))
		}
		if name != "" {
			out[u.Id] = name
		}
	}
	return out
}

func toTrailStartPhotoDto(rec *core.Record, userNames map[string]string) TrailStartPhotoDto {
	authorID := strings.TrimSpace(rec.GetString("author"))
	photoURL, thumbURL := startPhotoURLs(rec.Id, rec.GetString("photo"))
	return TrailStartPhotoDto{
		ID:         rec.Id,
		Trail:      strings.TrimSpace(rec.GetString("trail")),
		Author:     authorID,
		AuthorName: userNames[authorID],
		PhotoURL:   photoURL,
		ThumbURL:   thumbURL,
		Created:    recordCreatedRFC3339(rec),
		Status:     strings.TrimSpace(rec.GetString("status")),
	}
}

func unmarshalTrailMapillaryStart(trailRec *core.Record) map[string]any {
	if trailRec == nil {
		return nil
	}
	raw := strings.TrimSpace(trailRec.GetString("mapillary_start"))
	if raw == "" || raw == "null" || raw == "{}" {
		return nil
	}
	var parsed map[string]any
	if err := trailRec.UnmarshalJSONField("mapillary_start", &parsed); err != nil || len(parsed) == 0 {
		return nil
	}
	return parsed
}

func trailStartPhotosList(e *core.RequestEvent) error {
	trailID := strings.TrimSpace(e.Request.PathValue("id"))
	if trailID == "" {
		return apierr.Write(e, http.StatusBadRequest, "bad_request", "Missing trail id", nil)
	}

	trailRec, err := e.App.FindRecordById("trails", trailID)
	if err != nil || trailRec == nil {
		if err == nil || errors.Is(err, sql.ErrNoRows) {
			return apierr.Write(e, http.StatusNotFound, "not_found", "Trail not found", nil)
		}
		return err
	}

	var recs []*core.Record
	if err := e.App.RecordQuery("trail_start_photos").
		AndWhere(dbx.HashExp{"trail": trailID, "status": "visible"}).
		OrderBy("created DESC", "rowid DESC").
		Limit(10).
		All(&recs); err != nil {
		return err
	}

	authorIDs := make([]string, 0, len(recs))
	for _, r := range recs {
		authorIDs = append(authorIDs, r.GetString("author"))
	}
	userNames := loadUserDisplayNamesMap(e.App, authorIDs)

	dtos := make([]TrailStartPhotoDto, 0, len(recs))
	for _, r := range recs {
		dtos = append(dtos, toTrailStartPhotoDto(r, userNames))
	}

	mapillaryStart := unmarshalTrailMapillaryStart(trailRec)
	visibleCount := len(dtos)
	needsPhoto := visibleCount == 0 && len(mapillaryStart) == 0
	canContribute := visibleCount < maxVisibleStartPhotosPerTrail

	var mapillaryPhoto *env.StreetPhotoDto
	if len(mapillaryStart) > 0 && startPhotoStreetPreviewService != nil {
		if resolved, resolveErr := startPhotoStreetPreviewService.ResolvePrecomputedMapillary(
			e.Request.Context(),
			mapillaryStart,
			trailRec.GetFloat("lat"),
			trailRec.GetFloat("lon"),
		); resolveErr == nil {
			mapillaryPhoto = resolved
		}
	}

	return e.JSON(http.StatusOK, map[string]any{
		"photos":          dtos,
		"visible_count":   visibleCount,
		"needs_photo":     needsPhoto,
		"can_contribute":  canContribute,
		"mapillary_start": mapillaryStart,
		"mapillary_photo": mapillaryPhoto,
	})
}

var (
	errStartPhotoAlreadyUploaded = errors.New("already_uploaded")
	errStartPhotosFull           = errors.New("start_photos_full")
	errStartPhotoNotFound        = errors.New("start_photo_not_found")
)

func checkStartPhotoUploadEligibility(app core.App, trailID, userID string) error {
	existing, err := app.FindFirstRecordByFilter(
		"trail_start_photos",
		"trail = {:trail} && author = {:author}",
		dbx.Params{"trail": trailID, "author": userID},
	)
	if err != nil && !errors.Is(err, sql.ErrNoRows) {
		return err
	}
	if existing != nil {
		return errStartPhotoAlreadyUploaded
	}

	var visibleCount int
	if err := app.DB().
		NewQuery("SELECT COUNT(*) FROM trail_start_photos WHERE trail = {:trail} AND status = 'visible'").
		Bind(dbx.Params{"trail": trailID}).
		Row(&visibleCount); err != nil {
		return err
	}
	if visibleCount >= maxVisibleStartPhotosPerTrail {
		return errStartPhotosFull
	}
	return nil
}

func trailStartPhotoCreate(e *core.RequestEvent) error {
	user, err := requireRegularUserAuth(e)
	if err != nil {
		return err
	}

	trailID := strings.TrimSpace(e.Request.PathValue("id"))
	if trailID == "" {
		return apierr.Write(e, http.StatusBadRequest, "bad_request", "Missing trail id", nil)
	}

	if _, err := e.App.FindRecordById("trails", trailID); err != nil {
		if errors.Is(err, sql.ErrNoRows) {
			return apierr.Write(e, http.StatusNotFound, "not_found", "Trail not found", nil)
		}
		return err
	}

	if err := checkStartPhotoUploadEligibility(e.App, trailID, user.Id); err != nil {
		switch {
		case errors.Is(err, errStartPhotoAlreadyUploaded):
			return apierr.Write(e, http.StatusConflict, "already_uploaded", "You have already uploaded a start photo for this trail", nil)
		case errors.Is(err, errStartPhotosFull):
			return apierr.Write(e, http.StatusConflict, "start_photos_full", "This trail already has the maximum number of start photos", nil)
		default:
			return err
		}
	}

	ct := strings.ToLower(e.Request.Header.Get("Content-Type"))
	if !strings.HasPrefix(ct, "multipart/form-data") {
		return apierr.Write(e, http.StatusBadRequest, "bad_request", "Content-Type must be multipart/form-data", nil)
	}

	if e.Response != nil && e.Request.Body != nil {
		e.Request.Body = http.MaxBytesReader(e.Response, e.Request.Body, util.MaxReportPhotoBytes+256*1024)
	}
	if err := e.Request.ParseMultipartForm(util.MaxReportPhotoBytes + 64*1024); err != nil {
		var maxErr *http.MaxBytesError
		if errors.As(err, &maxErr) {
			return apierr.Write(e, http.StatusRequestEntityTooLarge, "payload_too_large", "Photo exceeds size limit", nil)
		}
		return apierr.Write(e, http.StatusBadRequest, "bad_request", "Invalid multipart form", nil)
	}

	f, _, fErr := e.Request.FormFile("photo")
	if fErr != nil || f == nil {
		return apierr.Write(e, http.StatusBadRequest, "bad_request", "photo file is required", nil)
	}
	defer f.Close()

	limited := io.LimitReader(f, util.MaxReportPhotoBytes+1)
	rawBytes, rErr := io.ReadAll(limited)
	if rErr != nil {
		var maxErr *http.MaxBytesError
		if errors.As(rErr, &maxErr) {
			return apierr.Write(e, http.StatusRequestEntityTooLarge, "payload_too_large", "Photo exceeds size limit", nil)
		}
		return apierr.Write(e, http.StatusBadRequest, "bad_request", "Failed reading photo", nil)
	}

	cleanBytes, ext, _, sErr := util.StripImageMetadata(rawBytes)
	if sErr != nil {
		if errors.Is(sErr, util.ErrPhotoTooLarge) {
			return apierr.Write(e, http.StatusRequestEntityTooLarge, "payload_too_large", sErr.Error(), nil)
		}
		return apierr.Write(e, http.StatusBadRequest, "bad_request", sErr.Error(), nil)
	}

	pbFile, nErr := filesystem.NewFileFromBytes(cleanBytes, "start_photo"+ext)
	if nErr != nil {
		return nErr
	}

	col, err := e.App.FindCachedCollectionByNameOrId("trail_start_photos")
	if err != nil {
		return err
	}

	var savedRec *core.Record
	txErr := e.App.RunInTransaction(func(txApp core.App) error {
		if err := checkStartPhotoUploadEligibility(txApp, trailID, user.Id); err != nil {
			return err
		}
		rec := core.NewRecord(col)
		rec.Set("trail", trailID)
		rec.Set("author", user.Id)
		rec.Set("photo", pbFile)
		rec.Set("status", "visible")
		rec.Set("report_count", 0)
		if err := txApp.Save(rec); err != nil {
			return err
		}
		savedRec = rec
		return nil
	})
	if txErr != nil {
		switch {
		case errors.Is(txErr, errStartPhotoAlreadyUploaded):
			return apierr.Write(e, http.StatusConflict, "already_uploaded", "You have already uploaded a start photo for this trail", nil)
		case errors.Is(txErr, errStartPhotosFull):
			return apierr.Write(e, http.StatusConflict, "start_photos_full", "This trail already has the maximum number of start photos", nil)
		default:
			return txErr
		}
	}

	userNames := loadUserDisplayNamesMap(e.App, []string{user.Id})
	return e.JSON(http.StatusCreated, map[string]any{
		"photo": toTrailStartPhotoDto(savedRec, userNames),
	})
}

type trailStartPhotoReportRequest struct {
	Reason string `json:"reason"`
}

func trailStartPhotoReport(e *core.RequestEvent) error {
	user, err := requireRegularUserAuth(e)
	if err != nil {
		return err
	}

	photoID := strings.TrimSpace(e.Request.PathValue("id"))
	if photoID == "" {
		return apierr.Write(e, http.StatusBadRequest, "bad_request", "Missing photo id", nil)
	}

	var req trailStartPhotoReportRequest
	if e.Request.Body != nil {
		decErr := json.NewDecoder(http.MaxBytesReader(nil, e.Request.Body, 4<<10)).Decode(&req)
		if decErr != nil && !errors.Is(decErr, io.EOF) {
			return apierr.Write(e, http.StatusBadRequest, "bad_request", "Invalid JSON body", nil)
		}
	}
	req.Reason = strings.TrimSpace(req.Reason)
	if utf8.RuneCountInString(req.Reason) > maxStartPhotoReportReasonLen {
		return apierr.Write(e, http.StatusBadRequest, "bad_request", "Reason exceeds 120 characters", nil)
	}

	reportsCol, err := e.App.FindCachedCollectionByNameOrId("trail_start_photo_reports")
	if err != nil {
		return err
	}

	var (
		alreadyReported bool
		reportCount     int
		status          string
	)
	txErr := e.App.RunInTransaction(func(txApp core.App) error {
		photoRec, findErr := txApp.FindRecordById("trail_start_photos", photoID)
		if findErr != nil || photoRec == nil {
			if findErr == nil || errors.Is(findErr, sql.ErrNoRows) {
				return errStartPhotoNotFound
			}
			return findErr
		}

		existing, dupErr := txApp.FindFirstRecordByFilter(
			"trail_start_photo_reports",
			"photo_id = {:pid} && reporter = {:reporter}",
			dbx.Params{"pid": photoID, "reporter": user.Id},
		)
		if dupErr != nil && !errors.Is(dupErr, sql.ErrNoRows) {
			return dupErr
		}
		if existing != nil {
			alreadyReported = true
			reportCount = photoRec.GetInt("report_count")
			status = photoRec.GetString("status")
			return nil
		}

		repRec := core.NewRecord(reportsCol)
		repRec.Set("photo_id", photoID)
		repRec.Set("reporter", user.Id)
		repRec.Set("reason", req.Reason)
		if err := txApp.Save(repRec); err != nil {
			return err
		}

		if err := txApp.DB().
			NewQuery("SELECT COUNT(*) FROM trail_start_photo_reports WHERE photo_id = {:pid}").
			Bind(dbx.Params{"pid": photoID}).
			Row(&reportCount); err != nil {
			return err
		}

		status = photoRec.GetString("status")
		if reportCount >= startPhotoAutoHideReports {
			status = "hidden"
		}
		photoRec.Set("report_count", reportCount)
		photoRec.Set("status", status)
		return txApp.Save(photoRec)
	})
	if txErr != nil {
		if errors.Is(txErr, errStartPhotoNotFound) {
			return apierr.Write(e, http.StatusNotFound, "not_found", "Start photo not found", nil)
		}
		return txErr
	}

	httpStatus := http.StatusCreated
	if alreadyReported {
		httpStatus = http.StatusOK
	}
	return e.JSON(httpStatus, map[string]any{
		"already_reported": alreadyReported,
		"report_count":     reportCount,
		"status":           status,
		"hidden":           status == "hidden",
	})
}
