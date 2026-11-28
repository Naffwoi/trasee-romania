# Accounts & Guest Mode — Review Fixes Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans. Steps use checkbox (`- [ ]`) syntax.
>
> **Execution (Antigravity is the orchestrator):** Branch `feat/accounts`, working tree already contains the first implementation of `2026-11-19-accounts-guest-mode.md` (uncommitted). Start **four subagents in parallel** (F1–F4). Give each one: this file's Global Constraints, the File ownership table and ONLY its own section. Each subagent edits only the files it owns; if it must touch another stream's file it stops and reports. TDD: every fix below that changes behaviour gets a failing test first. When all four finish, run the Integration checks and print a report per stream (files changed, tests with pass/fail counts, anything skipped). Nobody commits, pushes or merges; Claude Code reviews afterwards.

**Goal:** Fix the defects found in review of the accounts / guest-mode implementation, so that guests see trails, sign-in from a gate returns to where the user was, registration works with real names, account deletion is complete and GDPR-safe, and collection rules can't bypass the server checks.

**Spec:** `docs/superpowers/plans/2026-11-19-accounts-guest-mode.md` (still authoritative) + this file.

## Global Constraints

- Everything in the Global Constraints of the original plan still applies.
- Do not touch `app/ios/Podfile.lock`.
- Decision (was open): an account created only with OAuth (no own password) can delete itself by proving a **recent login**: the auth token was issued less than 5 minutes ago (`iat`). The app/web show "Pentru siguranță, intră din nou în cont și apoi șterge contul." when the server answers `403 {"error":"reauth_required"}`.
- Decision: the shared contract gets one more documented error: `POST /account/consents` → `409 {"error":"version_mismatch","expected_version":"…"}`; clients re-fetch `/legal/{doc}` and retry once.
- Test commands: `cd db && go test ./routes ./migrations -count=1`, `cd web && npx vitest run <files>` + `npm run check`, `cd app && flutter analyze` (0 issues) + `flutter test <files>`.

## File ownership

| Stream | Owns |
|---|---|
| F1 Go | `db/routes/account.go`, `db/routes/account_test.go`, `db/migrations/1792500000_accounts_profile_consents.go`, `db/migrations/accounts_profile_consents_test.go` |
| F2 Web | everything under `web/` touched by the original S3, plus `web/src/routes/api/v1/user/[id]/+server.ts`, `web/src/routes/api/v1/trail/filter/**`, `web/src/lib/i18n/locales/en.json`, `web/src/lib/i18n/locales/ro.json` |
| F3 App auth & gate | `app/lib/util/account_gate.dart`, `app/lib/provider/router_provider.dart`, `app/lib/routes/login_screen.dart`, `app/lib/routes/register_screen.dart`, `app/lib/routes/consent_screen.dart`, `app/lib/provider/auth_provider.dart`, `app/lib/main.dart`, `app/lib/provider/account_provider.dart`, `app/lib/components/trail/like_button.dart`, `app/lib/provider/profile/follow_provider.dart`, `app/lib/routes/welcome_screen.dart`, their tests |
| F4 App guest data | `app/lib/services/guest_upload_service.dart`, `app/lib/store/local_trail_store.dart`, `app/lib/provider/trail/local_trail_provider.dart`, `app/lib/provider/trail/trail_library_provider.dart`, `app/lib/provider/trail/trail_sync_provider.dart`, `app/lib/components/base/wanderer_layout.dart`, `app/lib/models/trail.dart` (+ its generated `.g.dart`/`.freezed.dart`), `app/lib/routes/emergency_contact_screen.dart`, `app/lib/i18n/app_en.arb`, `app/lib/i18n/app_ro.arb` (+ gen-l10n output), their tests |

---

### F1 — Go server

- [ ] **display_name** (`account.go` ~307-325, 418-421): map `display_name` to `users.name` (max 80, trimmed) for GET and PATCH; never write `users.username`. Test: PATCH `"Ion Popescu Brașov"` → 200, `name` set, `username` and the actor's `username/preferred_username` unchanged.
- [ ] **Delete via actor cascade** (`account.go` ~849-882): inside the transaction delete the user's `activitypub_actors` record with `txApp.Delete(actor)` FIRST so the existing actor hooks collect federation recipients and the relations cascade (follows, comments, summit_logs, trail_like, trails, lists — all `cascadeDelete:true` on the actor); then delete `emergency_contacts`, `consents`, `trail_reports` where `author_actor` = the actor id, then the user. Remove the per-collection loop and the raw `activitypub_activities` delete. Files cleanup after commit stays. Tests: a second user with a trail, follow and emergency contact survives; the first user's records are gone; the actor-delete hook is invoked (bind hooks in the test app or assert via a spy).
- [ ] **OAuth-only delete**: if the user has external auths and the token `iat` is within 5 minutes, skip the password check; if the user has external auths, no usable password and an older token → `403 {"error":"reauth_required"}`. Test both.
- [ ] **Lock collection writes**: migration sets `emergency_contacts.createRule/updateRule = nil` and `consents.createRule = nil` (writes only through `/account/*`), and `users.deleteRule = nil` (deletion only through `/account/delete`); down migration restores the previous values. Update the migration test to expect 403/404 for direct collection writes and user delete.
- [ ] **Down migration** only removes fields this migration added (track which existed before).
- [ ] **Reject API keys** on `/account/*`: tokens starting with `wanderer_key` → 401. Test.
- [ ] **Export after headers**: once the zip headers are written, log errors and close the zip; never write a JSON error into the stream.
- [ ] **Consent check simplification**: one lookup per document for `user = uid && document = doc && version = current`.
- [ ] **Emergency upsert race**: on unique-index failure retry as update once.
- [ ] Remove `ensureAccountSchemaForTest` duplicate schema from `account_test.go`; rely on the real migration.
- [ ] Add tests: export contains no data of another user; delete rate-limit window resets after 15 minutes (use the injectable clock).

### F2 — Web

- [ ] **Register logout bug** (`web/src/routes/register/+page.svelte` ~28-36): remove the `Authorization` header and token from `recordConsents()`; use a plain same-origin `fetch` so the cookie authenticates. Handle `409 version_mismatch` by re-fetching `/api/v1/legal/{doc}` and retrying once. Test (vitest or component-level): consent posting sends no Authorization header.
- [ ] **Old delete path**: `DELETE /api/v1/user/[id]` → return `410 {"error":"use /api/v1/account/delete"}`; nothing in `web/src` may call it (grep and fix callers).
- [ ] **Re-auth message** for `403 reauth_required` on the delete dialog.
- [ ] **i18n**: move every new string from register, settings/account, footer, privacy, terms into `en.json`/`ro.json` keys used through `$_()`; delete the `isRo ? … : …` ternaries; remove the no-op `{isRo ? "Legal" : "Legal"}`.
- [ ] **Safe load** (`settings/account/+page.ts` ~30-39): treat only 404 as "empty"; on other errors show an error and disable that section's Save.
- [ ] **Settings fixes**: language select starts from the stored value (no default `ro` written on first save); "Not specified" experience can be saved (send `""`); when emergency consent is present always send `medical_notes`; explain in the UI that unticking does not withdraw the consent on the server (text key).
- [ ] **Export proxy**: don't forward `Content-Length`; raise the timeout for this route to 120 s.
- [ ] **Legal**: restrict `[doc]` to `privacy|terms` (404 otherwise); show the draft text once (banner only when body is the placeholder).
- [ ] **Guest trail filter**: `GET /api/v1/trail/filter` must always return `min_duration` and `max_duration` (and every field `TrailFilterValues` needs), also for anonymous requests. Test the anonymous response shape.
- [ ] Web login: if `X-Consent-Required` is present after login, redirect to a simple consent page (reuse `/privacy`/`/terms` links + accept button that POSTs consents).

### F3 — App auth, gate, router

- [ ] **Gate returns after sign-in** (`account_gate.dart` ~128, `router_provider.dart` ~230): push `/login?gate=1` and `/register?gate=1`; the redirect must NOT replace the stack when `gate=1` is present; `LoginScreen`/`RegisterScreen` call `context.pop(true)` on success when opened with `gate=1`. `requireAccount` returns true after a real sign-in and the user stays on the trail page / group sheet. Add a router test using the real `resolveRouterRedirect` and the real `LoginScreen` pop path (fake auth backend).
- [ ] **Register consent flow** (`register_screen.dart` ~63-91, `auth_provider.dart` ~229): during `register()` ignore `X-Consent-Required` for its internal sign-in; post both consents, then clear `pendingConsentsProvider`; show `register_check_email` from a widget that is still mounted (e.g. after navigation via a snackbar on the root scaffold). No duplicate consent records.
- [ ] **Username from real names** (`register_screen.dart` ~193): keep the typed name as `display_name`; generate `username` from the email local part, lower-cased, diacritics stripped, `[^a-z0-9_.]` removed, min 3 chars, append `_` + 4 random digits on `invalid-username`/taken and retry once. Test with `Ștefan Ionescu` / `ion.popescu@example.com`.
- [ ] **OAuth buttons**: render `OAuthProviderButtons(serverUrl: kDefaultServerUrl)` on `login_screen.dart`.
- [ ] **Consent screen is not a trap**: add `account_not_now` (keeps using the app as signed-in but with account features gated) and a sign-out action; the router must never redirect map, trail pages, navigation or SOS routes to `/account/consent` — only account features (profile, publish, like, follow, group create) are blocked until consent.
- [ ] **Expired session** (`auth_provider.dart` ~79): when the stored user exists but the cookie/token is gone or invalid, show a one-time "Sesiunea a expirat, intră din nou în cont" snackbar and treat the app as guest; `currentAccountId()` must return null in that state (coordinate with F4: F4's upload queue reads auth validity through the existing provider).
- [ ] **Reset from another server** (`main.dart` ~86-92, `auth_provider.dart` ~66): before deleting the stale `UserEntity`, set its unsynced local captures to `owner = null` via a `LocalTrailStore` method F4 adds: `Future<int> releaseToGuest(String ownerAccountId)`. Call it; do not implement it here.
- [ ] **Like/Follow after gate**: after `requireAccount` returns true, re-read the trail like state / invalidate `followProvider` before toggling, so no duplicate like/follow. `followProvider` watches `authProvider`.
- [ ] **Account providers** (`account_provider.dart`): watch `authProvider` so they refresh after sign-in.
- [ ] **First-launch import**: `continueAsGuest` and the welcome redirect keep a pending file import / deep link and resume it after leaving `/welcome`.
- [ ] Tests for each item above (gate return, consent flow, username slug, consent screen escape, expired session → guest).

### F4 — App guest data

- [ ] **Guest crash: no trails for guests** (`models/trail.dart` `TrailFilterValues`): make every numeric field default to `0` when missing (`@Default(0)`), regenerate code (`dart run build_runner build --delete-conflicting-outputs` scoped to models if possible). Test: `TrailFilterValues.fromJson` with the anonymous server payload `{"min_distance":0,"max_distance":20000,"min_elevation_gain":0,"max_elevation_gain":4000,"min_elevation_loss":0,"max_elevation_loss":4000}` parses.
- [ ] **Guest upload by reassignment** (`guest_upload_service.dart`): on "Salvează-le" set the guest rows to `owner = accountId`, state pending (photo paths unchanged), then trigger `trailSyncProvider`'s normal upload queue. Remove the custom create/retire path. Test: N guest rows become owned + pending; nothing is deleted.
- [ ] **`LocalTrailStore.releaseToGuest(String ownerAccountId)`**: sets `owner = null` on that owner's unsynced captures, returns the count. Test.
- [ ] **Guest trails visible after "Mai târziu"**: the library (signed in) lists guest rows in a "Ture fără cont" section with an upload action that runs the reassignment.
- [ ] **Upload queue checks auth validity**, not just the store row: skip uploads while the session is expired (read the auth provider F3 exposes; do not edit `auth_provider.dart`).
- [ ] **Prompt scheduling** (`wanderer_layout.dart`): check for guest trails once per sign-in event via `ref.listen(authProvider, …)`, not on every build.
- [ ] **Emergency 409** (`emergency_contact_screen.dart` ~135): on `ConsentRequiredException` post the `emergency_data` consent again and retry the save once; read the consent version from the server legal endpoint instead of the hard-coded `0.1-draft` (for `emergency_data` any non-empty version works — use the privacy document version).
- [ ] **Plural**: change `guest_upload_body` in `app_en.arb`/`app_ro.arb` to an ICU plural (`=1 {1 hike} other {{count} hikes}` / `=1 {o tură} few {{count} ture} other {{count} de ture}`), run `flutter gen-l10n`.
- [ ] Remove the unused `enter_server_url_hint` key from every `.arb` file and regenerate.

---

## Integration (orchestrator)

1. `git status --short` — confirm no stream edited a file outside its ownership; report violations.
2. `cd db && go vet ./... && go test ./...`; `cd web && npx vitest run && npm run check`; `cd app && flutter analyze && flutter test`.
   Known before this round: `web` `sanitize_html.test.ts` and `http.test.ts` fail at import inside `node_modules/undici` (environment, unrelated); `app` `route_anchor_provider_test.dart` "deleteAnchor … dispatches a Valhalla resolve" is flaky under full-suite load and passes alone.
3. Report per stream.
