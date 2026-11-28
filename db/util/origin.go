package util

import (
	"fmt"
	"os"
	"strings"

	"github.com/pocketbase/pocketbase/core"
)

// DefaultServerOrigin is the canonical fallback origin when ORIGIN is unset.
const DefaultServerOrigin = "https://trasee.skillfy.ro"

// Origin returns the trimmed ORIGIN environment variable without trailing slashes,
// or "" if unset.
func Origin() string {
	return strings.TrimRight(strings.TrimSpace(os.Getenv("ORIGIN")), "/")
}

// OriginOrDefault returns Origin(), falling back to DefaultServerOrigin when unset.
func OriginOrDefault() string {
	if origin := Origin(); origin != "" {
		return origin
	}
	return DefaultServerOrigin
}

// UserAvatarURL builds the public avatar file URL for user at origin.
// Returns "" if user is nil, origin is empty, or user has no avatar.
func UserAvatarURL(origin string, user *core.Record) string {
	if user == nil {
		return ""
	}
	origin = strings.TrimRight(strings.TrimSpace(origin), "/")
	avatar := strings.TrimSpace(user.GetString("avatar"))
	if origin == "" || avatar == "" {
		return ""
	}
	colID := "_pb_users_auth_"
	if user.Collection() != nil && user.Collection().Id != "" {
		colID = user.Collection().Id
	}
	return fmt.Sprintf("%s/api/v1/files/%s/%s/%s", origin, colID, user.Id, avatar)
}

// ActorIconURL builds the icon URL stored on a local ActivityPub actor. It keeps the
// historical "/files/users/…" form so stored actor icons never change.
// Returns "" if user is nil, origin is empty, or user has no avatar.
func ActorIconURL(origin string, user *core.Record) string {
	if user == nil {
		return ""
	}
	origin = strings.TrimRight(strings.TrimSpace(origin), "/")
	avatar := strings.TrimSpace(user.GetString("avatar"))
	if origin == "" || avatar == "" {
		return ""
	}
	return fmt.Sprintf("%s/api/v1/files/users/%s/%s", origin, user.Id, avatar)
}
