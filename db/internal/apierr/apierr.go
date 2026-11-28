package apierr

import (
	"maps"
	"math"
	"net/http"
	"strconv"
	"strings"
	"time"

	"github.com/pocketbase/pocketbase/core"
)

// CodeForStatus maps an HTTP error status code to the unified API error code.
func CodeForStatus(status int) string {
	switch status {
	case http.StatusBadRequest:
		return "bad_request"
	case http.StatusUnauthorized:
		return "unauthorized"
	case http.StatusForbidden:
		return "forbidden"
	case http.StatusNotFound:
		return "not_found"
	case http.StatusConflict:
		return "conflict"
	case http.StatusMethodNotAllowed:
		return "method_not_allowed"
	case http.StatusRequestEntityTooLarge:
		return "payload_too_large"
	case http.StatusTooManyRequests:
		return "rate_limited"
	default:
		if status >= 500 {
			return "internal_error"
		}
		if status >= 400 {
			return "bad_request"
		}
		return "internal_error"
	}
}

// Write writes the unified error envelope along with the additive legacy "error" field.
func Write(e *core.RequestEvent, status int, code, message string, details map[string]any) error {
	return WriteWithLegacy(e, status, code, message, details, nil)
}

// WriteWithLegacy writes the unified error envelope plus caller-supplied legacy top-level keys.
// The unified keys ("code", "message", and optional "details") always take precedence over
// colliding legacy keys, while "error" defaults to code unless legacy already provides one.
func WriteWithLegacy(
	e *core.RequestEvent,
	status int,
	code, message string,
	details map[string]any,
	legacy map[string]any,
) error {
	if code == "" {
		code = CodeForStatus(status)
	}
	payload := make(map[string]any, 4+len(legacy))
	if len(legacy) > 0 {
		maps.Copy(payload, legacy)
	}
	if _, hasLegacyError := payload["error"]; !hasLegacyError {
		payload["error"] = code
	}
	payload["code"] = code
	payload["message"] = message
	if len(details) > 0 {
		payload["details"] = details
	}
	return e.JSON(status, payload)
}

// WriteRetry writes a rate-limit / retryable error envelope with Retry-After and retryAfterSec.
func WriteRetry(e *core.RequestEvent, status int, code, message string, retryAfter time.Duration) error {
	if code == "" {
		code = CodeForStatus(status)
	}
	secs := int(math.Ceil(retryAfter.Seconds()))
	if secs < 1 {
		secs = 1
	}
	if e.Response != nil {
		e.Response.Header().Set("Retry-After", strconv.Itoa(secs))
		expose := e.Response.Header().Get("Access-Control-Expose-Headers")
		if expose == "" {
			e.Response.Header().Set("Access-Control-Expose-Headers", "Retry-After")
		} else if !strings.Contains(strings.ToLower(expose), "retry-after") {
			e.Response.Header().Set("Access-Control-Expose-Headers", expose+", Retry-After")
		}
	}
	return e.JSON(status, map[string]any{
		"code":          code,
		"message":       message,
		"error":         code,
		"retryAfterSec": secs,
	})
}
