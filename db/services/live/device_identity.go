package live

import (
	"crypto/hmac"
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"net/http"
	"os"
	"strings"
)

const (
	// FallbackHMACSecret matches FALLBACK_HMAC_SECRET in web/src/lib/server/live/device_identity.ts.
	FallbackHMACSecret   = "hiiko-live-fallback"
	DeviceTokenMinLength = 24
	DeviceTokenMaxLength = 128
)

// ErrInvalidDeviceToken signals a missing or malformed X-Device-Token (HTTP 400).
var ErrInvalidDeviceToken = errors.New("invalid_device_token")

// IsValidDeviceToken checks that raw is 24..128 strictly printable non-whitespace ASCII bytes (0x21..0x7E).
func IsValidDeviceToken(raw string) bool {
	n := len(raw)
	if n < DeviceTokenMinLength || n > DeviceTokenMaxLength {
		return false
	}
	for i := 0; i < n; i++ {
		b := raw[i]
		if b < 0x21 || b > 0x7E {
			return false
		}
	}
	return true
}

// ComputeDeviceHash computes lowercase hex HMAC-SHA256(secret, strings.TrimSpace(rawToken)).
func ComputeDeviceHash(rawToken string, secretOverride string) (string, error) {
	trimmed := strings.TrimSpace(rawToken)
	if !IsValidDeviceToken(trimmed) {
		return "", ErrInvalidDeviceToken
	}

	hmacKey := secretOverride
	if hmacKey == "" {
		hmacKey = os.Getenv("POCKETBASE_PROXY_SECRET")
	}
	if hmacKey == "" {
		hmacKey = FallbackHMACSecret
	}

	mac := hmac.New(sha256.New, []byte(hmacKey))
	_, _ = mac.Write([]byte(trimmed))
	var sum [sha256.Size]byte
	return hex.EncodeToString(mac.Sum(sum[:0])), nil
}

// ExtractRawDeviceTokenWithSource reads X-Device-Token first and optionally
// falls back to ?deviceToken= for compatibility. The second return value is
// true only when the token came from the deprecated query-string fallback.
func ExtractRawDeviceTokenWithSource(r *http.Request, allowQueryToken bool) (string, bool) {
	if r == nil {
		return "", false
	}
	if hdr := strings.TrimSpace(r.Header.Get("X-Device-Token")); hdr != "" {
		return hdr, false
	}
	if allowQueryToken && r.URL != nil {
		if q := strings.TrimSpace(r.URL.Query().Get("deviceToken")); q != "" {
			return q, true
		}
	}
	return "", false
}

// ExtractRawDeviceToken reads X-Device-Token header and optionally ?deviceToken= query param.
func ExtractRawDeviceToken(r *http.Request, allowQueryToken bool) string {
	tok, _ := ExtractRawDeviceTokenWithSource(r, allowQueryToken)
	return tok
}

// ResolveRequestDeviceHashWithSource extracts and validates anonymous device
// identity, reporting whether the token came from the query-string compatibility
// fallback.
func ResolveRequestDeviceHashWithSource(
	r *http.Request,
	optional bool,
	allowQueryToken bool,
	secretOverride string,
) (string, bool, error) {
	raw, fromQuery := ExtractRawDeviceTokenWithSource(r, allowQueryToken)
	if raw == "" {
		if optional {
			return "", false, nil
		}
		return "", false, ErrInvalidDeviceToken
	}
	hash, err := ComputeDeviceHash(raw, secretOverride)
	if err != nil {
		return "", fromQuery, err
	}
	return hash, fromQuery, nil
}

// ResolveRequestDeviceHash extracts and validates anonymous device identity.
func ResolveRequestDeviceHash(
	r *http.Request,
	optional bool,
	allowQueryToken bool,
	secretOverride string,
) (string, error) {
	hash, _, err := ResolveRequestDeviceHashWithSource(r, optional, allowQueryToken, secretOverride)
	return hash, err
}
