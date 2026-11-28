package util

import (
	"testing"

	"github.com/pocketbase/pocketbase/core"
)

func TestOriginAndOriginOrDefault(t *testing.T) {
	t.Setenv("ORIGIN", "")
	if got := Origin(); got != "" {
		t.Fatalf("Origin() = %q, want empty", got)
	}
	if got := OriginOrDefault(); got != DefaultServerOrigin {
		t.Fatalf("OriginOrDefault() = %q, want %q", got, DefaultServerOrigin)
	}

	t.Setenv("ORIGIN", "  https://maps.example.org///  ")
	if got := Origin(); got != "https://maps.example.org" {
		t.Fatalf("Origin() = %q, want %q", got, "https://maps.example.org")
	}
	if got := OriginOrDefault(); got != "https://maps.example.org" {
		t.Fatalf("OriginOrDefault() = %q, want %q", got, "https://maps.example.org")
	}
}

func TestUserAvatarURL(t *testing.T) {
	col := core.NewAuthCollection("users")
	col.Id = "_pb_users_auth_"
	col.Fields.Add(&core.FileField{Name: "avatar"})

	user := core.NewRecord(col)
	user.Id = "usr123456789012"

	if got := UserAvatarURL("https://trasee.skillfy.ro", nil); got != "" {
		t.Fatalf("nil user = %q, want empty", got)
	}
	if got := UserAvatarURL("https://trasee.skillfy.ro", user); got != "" {
		t.Fatalf("empty avatar = %q, want empty", got)
	}

	user.Set("avatar", "pic_abc.png")
	if got := UserAvatarURL("", user); got != "" {
		t.Fatalf("empty origin = %q, want empty", got)
	}

	want := "https://trasee.skillfy.ro/api/v1/files/_pb_users_auth_/usr123456789012/pic_abc.png"
	if got := UserAvatarURL("https://trasee.skillfy.ro/", user); got != want {
		t.Fatalf("UserAvatarURL() = %q, want %q", got, want)
	}
}

func TestActorIconURLKeepsUsersCollectionPath(t *testing.T) {
	col := core.NewAuthCollection("users")
	col.Id = "_pb_users_auth_"
	col.Fields.Add(&core.FileField{Name: "avatar"})
	user := core.NewRecord(col)
	user.Id = "usr123456789012"

	if got := ActorIconURL("https://trasee.skillfy.ro", user); got != "" {
		t.Fatalf("empty avatar = %q, want empty", got)
	}
	user.Set("avatar", "pic_abc.png")
	want := "https://trasee.skillfy.ro/api/v1/files/users/usr123456789012/pic_abc.png"
	if got := ActorIconURL("https://trasee.skillfy.ro/", user); got != want {
		t.Fatalf("ActorIconURL() = %q, want %q", got, want)
	}
}
