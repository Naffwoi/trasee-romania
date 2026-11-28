package hooks

import (
	"errors"
	"io"
	"net/http"

	"pocketbase/internal/apierr"
	"pocketbase/util"

	"github.com/pocketbase/pocketbase/core"
	"github.com/pocketbase/pocketbase/tools/filesystem"
)

// MaxUploadExifStripBytes is the upper size bound (15 MB) for photo uploads
// processed by StripUploadExifHook on summit_logs and comments (RD6-4).
const MaxUploadExifStripBytes = 15 * 1024 * 1024

var exifStripPhotoFields = []string{"photos", "image", "photo"}

// StripUploadExifHook inspects unsaved image uploads on "photos", "image", and
// "photo" file fields before record create/update persists them to disk.
// Metadata (EXIF, GPS, XMP, IPTC, ICC, comments) is losslessly stripped via
// util.StripImageMetadataWithOptions and each unsaved file is replaced in-place.
// Corrupt, oversized, or non-image payloads are rejected cleanly before saving.
func StripUploadExifHook() func(e *core.RecordRequestEvent) error {
	return func(e *core.RecordRequestEvent) error {
		if e == nil || e.Record == nil {
			if e != nil {
				return e.Next()
			}
			return nil
		}

		col := e.Record.Collection()
		if col == nil {
			return e.Next()
		}

		for _, fieldName := range exifStripPhotoFields {
			if _, ok := col.Fields.GetByName(fieldName).(*core.FileField); !ok {
				continue
			}

			uploads := e.Record.GetUnsavedFiles(fieldName)
			if len(uploads) == 0 {
				continue
			}

			for _, f := range uploads {
				if f == nil || f.Reader == nil {
					continue
				}

				rc, openErr := f.Reader.Open()
				if openErr != nil {
					return apierr.Write(e.RequestEvent, http.StatusBadRequest, "invalid_photo", "Failed to read uploaded photo", nil)
				}
				raw, readErr := io.ReadAll(io.LimitReader(rc, MaxUploadExifStripBytes+1))
				_ = rc.Close()
				if readErr != nil {
					return apierr.Write(e.RequestEvent, http.StatusBadRequest, "invalid_photo", "Failed to read uploaded photo", nil)
				}

				clean, _, _, stripErr := util.StripImageMetadataWithOptions(raw, MaxUploadExifStripBytes, true, true)
				if stripErr != nil {
					if errors.Is(stripErr, util.ErrPhotoTooLarge) {
						return apierr.Write(e.RequestEvent, http.StatusRequestEntityTooLarge, "payload_too_large", "Photo exceeds 15 MB limit", nil)
					}
					return apierr.Write(e.RequestEvent, http.StatusBadRequest, "invalid_photo", stripErr.Error(), nil)
				}

				origName := f.OriginalName
				if origName == "" {
					origName = f.Name
				}
				cleanFile, newErr := filesystem.NewFileFromBytes(clean, origName)
				if newErr != nil {
					return newErr
				}

				f.Reader = cleanFile.Reader
				f.Size = cleanFile.Size
				if f.Name == "" {
					f.Name = cleanFile.Name
				}
				if f.OriginalName == "" {
					f.OriginalName = cleanFile.OriginalName
				}
			}
		}

		return e.Next()
	}
}
