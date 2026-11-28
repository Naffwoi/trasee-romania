package routes

import (
	"database/sql"
	"encoding/json"
	"errors"
	"io/fs"
	"net/http"
	"strconv"
	"strings"
	"time"

	validation "github.com/go-ozzo/ozzo-validation/v4"
	"github.com/pocketbase/pocketbase/core"
	"github.com/pocketbase/pocketbase/tools/router"

	"pocketbase/internal/apierr"
)

const defaultRateLimitRetryAfter = 60 * time.Second

// ErrorEnvelopeMiddleware wraps route errors into the unified error envelope
// `{code, message, details?, retryAfterSec?}` while preserving additive legacy
// keys (`error`, and PocketBase's `data`).
func ErrorEnvelopeMiddleware(e *core.RequestEvent) error {
	err := e.Next()
	if err == nil || e == nil || e.Written() {
		return err
	}

	status := http.StatusInternalServerError
	message := http.StatusText(http.StatusInternalServerError)
	var details map[string]any

	apiErr := envelopeApiError(err)
	if apiErr != nil {
		if apiErr.Status >= 400 && apiErr.Status <= 599 {
			status = apiErr.Status
		}
		if msg := strings.TrimSpace(apiErr.Message); msg != "" {
			message = msg
		} else {
			message = http.StatusText(status)
		}
		details = extractApiErrorDetails(apiErr)
	}

	code := apierr.CodeForStatus(status)
	if status == http.StatusTooManyRequests {
		retryAfter := resolveRetryAfter(e, details)
		return apierr.WriteRetry(e, status, code, message, retryAfter)
	}

	legacyData := details
	if legacyData == nil {
		legacyData = map[string]any{}
	}
	legacy := map[string]any{
		"data": legacyData,
	}
	return apierr.WriteWithLegacy(e, status, code, message, details, legacy)
}

// envelopeApiError mirrors PocketBase's router.ToApiError for the cases where
// the error class is unambiguous (validation failures are client errors, a
// missing row or file is a 404) but, unlike PocketBase, keeps every other
// unknown error as a 500 so genuine server faults are not reported as 4xx.
func envelopeApiError(err error) *router.ApiError {
	var apiErr *router.ApiError
	if errors.As(err, &apiErr) && apiErr != nil {
		return apiErr
	}
	var verr validation.Errors
	if errors.As(err, &verr) && len(verr) > 0 {
		return router.NewBadRequestError("", verr)
	}
	if errors.Is(err, sql.ErrNoRows) || errors.Is(err, fs.ErrNotExist) {
		return router.NewNotFoundError("", err)
	}
	return nil
}

func extractApiErrorDetails(apiErr *router.ApiError) map[string]any {
	if apiErr == nil {
		return nil
	}
	if len(apiErr.Data) > 0 {
		return apiErr.Data
	}
	raw := apiErr.RawData()
	if raw == nil {
		return nil
	}
	if rawErr, isErr := raw.(error); isErr {
		var verr validation.Errors
		if errors.As(rawErr, &verr) && len(verr) > 0 {
			converted := router.NewApiError(apiErr.Status, apiErr.Message, verr)
			if len(converted.Data) > 0 {
				return converted.Data
			}
		}
		return nil
	}
	if m, ok := raw.(map[string]any); ok {
		if len(m) > 0 {
			return m
		}
		return nil
	}
	b, err := json.Marshal(raw)
	if err != nil {
		return nil
	}
	var decoded map[string]any
	if err := json.Unmarshal(b, &decoded); err != nil || len(decoded) == 0 {
		return nil
	}
	return decoded
}

func resolveRetryAfter(e *core.RequestEvent, details map[string]any) time.Duration {
	if e != nil && e.Response != nil {
		if raw := strings.TrimSpace(e.Response.Header().Get("Retry-After")); raw != "" {
			if secs, err := strconv.Atoi(raw); err == nil && secs > 0 {
				return time.Duration(secs) * time.Second
			}
			if t, err := http.ParseTime(raw); err == nil {
				if d := time.Until(t); d > 0 {
					return d
				}
			}
		}
	}
	if details != nil {
		switch v := details["retryAfterSec"].(type) {
		case int:
			if v > 0 {
				return time.Duration(v) * time.Second
			}
		case float64:
			if v > 0 {
				return time.Duration(v) * time.Second
			}
		}
	}
	return defaultRateLimitRetryAfter
}
