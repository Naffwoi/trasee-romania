package routes

import (
	"strings"
	"testing"

	"github.com/pocketbase/pocketbase/core"
	"pocketbase/util"
)

func TestActorFromUserTrimsTrailingSlashAndKeepsUsersIconPath(t *testing.T) {
	t.Setenv("ORIGIN", "https://local.example/")
	t.Setenv("POCKETBASE_ENCRYPTION_KEY", "0123456789abcdef0123456789abcdef")
	app, _, _ := setupAccountTestMux(t)
	user, _ := createAccountTestUser(t, app, "slashuser", "slash@example.com", "strongpass123")
	user.Set("avatar", "pic_abc.png")

	settingsCol, err := app.FindCollectionByNameOrId("settings")
	if err != nil {
		t.Fatal(err)
	}
	if existing, _ := app.FindFirstRecordByData("settings", "user", user.Id); existing == nil {
		s := core.NewRecord(settingsCol)
		s.Set("user", user.Id)
		if err := app.Save(s); err != nil {
			t.Fatal(err)
		}
	}

	actor, err := util.ActorFromUser(app, user)
	if err != nil {
		t.Fatal(err)
	}
	for _, f := range []string{"iri", "inbox", "outbox"} {
		if v := actor.GetString(f); strings.Contains(v, "//api") || !strings.HasPrefix(v, "https://local.example/api/") {
			t.Errorf("%s = %q", f, v)
		}
	}
	want := "https://local.example/api/v1/files/users/" + user.Id + "/pic_abc.png"
	if got := actor.GetString("icon"); got != want {
		t.Errorf("icon = %q, want %q", got, want)
	}
}
