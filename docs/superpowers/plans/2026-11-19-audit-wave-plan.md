# Accounts Round 3 + Audit Waves — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans. Steps use checkbox (`- [ ]`) syntax.
>
> **Execution (Antigravity is the orchestrator):** Branch `feat/accounts`, working tree contains the accounts implementation + review fixes (uncommitted). The plan has **waves that run one after another**. Inside a wave, start the listed streams **in parallel**; give each subagent this file's Global Constraints, the wave's ownership table and ONLY its own stream section. A subagent edits only files its stream owns; if it must touch another file it stops and reports. TDD: every behaviour change gets a failing test first. After each wave run the wave's Integration block and print a report per stream (files changed, tests pass/fail counts, items skipped and why). **Run Wave A only, then stop for review.** Waves B, C, D start only when the user says so. Nobody commits, pushes or merges.

**Goal:** Close the security and data-loss defects found in round-2 review (Wave A, blocks deploy), then apply the simplification audit, quick protocol fixes and quick "hidden feature" wins (Wave B). Wave C (protocol rewrites) and Wave D (features behind the canvas) are backlog that each need a short design OK from the user.

**Spec:** `docs/superpowers/plans/2026-11-19-accounts-guest-mode.md` + `docs/superpowers/plans/2026-11-19-accounts-review-fixes.md` (still authoritative) + this file.

## Global Constraints

- Everything in the Global Constraints of the two plans above still applies (no wanderer.to, server fixed at `kDefaultServerUrl = https://trasee.skillfy.ro`, app usable without account, Romanian copy plain and short).
- Do not touch `app/ios/Podfile.lock`.
- No commit / push / merge / deploy.
- Test commands: `cd db && go vet ./... && go test ./<pkg> -count=1` (root package needs `-timeout 40m`), `cd web && npx vitest run <files>` + `npm run check`, `cd app && flutter analyze` (0 issues) + `flutter test <files>`.
- Known environment failures to ignore: web `sanitize_html.test.ts`, `http.test.ts` (undici import); timing tests `slope_aspect.test.ts` "< 35 ms", `tcx_stream.test.ts` "beyond what a DOM could hold", `request_body.node.test.ts` 413 fail only under heavy machine load — re-run alone before reporting. App `route_anchor_provider_test.dart` "deleteAnchor … Valhalla" is flaky under load.
- New user-visible strings go into `app_en.arb`/`app_ro.arb` (app) or `en.json`/`ro.json` (web). No new `isRo ? … : …` ternaries.

### Contract changes in this round (shared by all streams)

| Endpoint | Change |
|---|---|
| `GET /api/v1/account` | response gains `"missing_consents": ["privacy"\|"terms", …]` (empty array when all current versions are accepted). |
| `POST /api/v1/account/delete` | body `{ "password"?: string }`. Rule: if `users.password_set == true` the password is **always** required (wrong → `400 {"error":"invalid_password"}`). If `password_set == false` (account created by OAuth) the server requires `users.last_strong_auth_at` within 5 min, else `403 {"error":"reauth_required"}`. Token age (`iat`/`exp`) is no longer used. |
| `POST /api/v1/auth/token` (API key exchange) | returns a **non-refreshable** token (`NewStaticAuthToken`, 1 h). Any `/account/*` request whose token has `refreshable == false` → `401 {"error":"api_key_not_allowed"}`. |
| App-internal: `sessionValidatedProvider` (A3 adds it in `auth_provider.dart`) | `bool`: false while a cached session is being checked in the background, true after `_validateInBackground` finished OK or when signed in fresh; guests: true. A4 reads it, never writes. |
| `GET /api/v1/live/groups/{code}` and group SSE subscribe | only for a caller whose device hash is a member; non-members get `200 {"code","member_count"}` only (GET) or `403` (SSE). |

---

## Wave A — must land before deploy (4 parallel streams)

### Ownership (Wave A)

| Stream | Owns |
|---|---|
| A1 Go | `db/routes/account.go`, `db/routes/account_test.go`, `db/routes/auth_token.go` (+ test), `db/routes/legal_test.go`, `db/migrations/1792500000_accounts_profile_consents.go`, new migration `db/migrations/1792600000_users_strong_auth.go` (+ tests), `db/routes/trail_live_groups.go`, `db/routes/trail_live_public.go`, `db/routes/trail_live.go` (group SSE + SOS limiter call only), `db/services/live/rate_limiter.go`, their tests |
| A2 Web | `web/src/lib/util/consent_util.ts` (+test), `web/src/routes/consent/**`, `web/src/routes/login/**`, `web/src/routes/privacy/**`, `web/src/routes/terms/**`, `web/src/routes/settings/account/**`, `web/src/hooks.server.ts`, `web/src/lib/models/trail.ts`, `web/src/routes/api/v1/trail/filter/**`, `web/src/lib/i18n/locales/en.json`, `ro.json` |
| A3 App auth | `app/lib/provider/auth_provider.dart`, `app/lib/provider/account_provider.dart`, `app/lib/services/account_api.dart`, `app/lib/routes/register_screen.dart`, `app/lib/routes/login_screen.dart`, `app/lib/routes/consent_screen.dart`, `app/lib/routes/settings_account_screen.dart`, `app/lib/provider/router_provider.dart`, `app/lib/util/account_gate.dart`, `app/lib/components/trail/like_button.dart`, `app/lib/provider/profile/follow_provider.dart`, `app/lib/routes/profile_screen.dart`, `app/lib/main.dart`, their tests incl. `app/test/provider/auth_session_lifecycle_test.dart` |
| A4 App guest data | `app/lib/models/trail.dart` (`toFilterText` only), `app/lib/provider/trail/map_trail_search_provider.dart`, `map_cluster_search_provider.dart`, `trail_search_provider.dart`, `app/lib/services/guest_upload_service.dart`, `app/lib/store/local_trail_store.dart`, `app/lib/provider/trail/trail_library_provider.dart`, `app/lib/provider/trail/trail_sync_provider.dart`, `app/lib/components/base/wanderer_layout.dart`, `app/lib/routes/library_screen.dart`, `app/lib/util/local/local_photo_store.dart` (if that is where `deleteUnsyncedPhotoDir` lives), `app/lib/i18n/*.arb` + gen-l10n output, their tests |

A3 needs new strings: it lists them in its report and A4 adds them to the arb files (A4 owns arb). Keys for A3: `session_expired_message` = RO "Sesiunea a expirat, intră din nou în cont." / EN "Your session expired, please sign in again."; `delete_account_reauth` = RO "Pentru siguranță, intră din nou în cont și apoi șterge contul." / EN "For your safety, sign in again and then delete the account.". A4 adds both at the start so A3 can use them.

### A1 — Go

- [ ] **Strong-auth tracking (fixes delete bypass via token refresh, and password skipped for accounts that have one).** New migration `1792600000_users_strong_auth.go`: add hidden fields to `users`: `password_set` (bool) and `last_strong_auth_at` (date). Backfill `password_set = true` for every existing user (safe default: existing OAuth-only users can set a password through "forgot password"). Hooks (register in `account.go` route setup, bound once — guard with a package-level `sync.Once`): `OnRecordAuthWithPasswordRequest("users")` → set `last_strong_auth_at = now`; `OnRecordAuthWithOAuth2Request("users")` → set `last_strong_auth_at = now`, and when `e.IsNewRecord` set `password_set = false`; `OnRecordCreateRequest("users")` (email/password sign-up) → `password_set = true`; password reset/change (`OnRecordConfirmPasswordResetRequest`, and the update path that changes `password`) → `password_set = true`. Auth-refresh must **not** update `last_strong_auth_at`.
- [ ] **Delete rule** (`account.go` ~944-961): replace the external-auth + token-`iat` logic with the contract rule above. Delete `claimUnixTime` and the token-age code. Tests: (a) password user + linked OAuth, empty password, fresh token → 400 `invalid_password`; (b) OAuth-only user, `last_strong_auth_at` 2 min ago → 202; (c) OAuth-only, 10 min ago, then `auth-refresh` → still 403 `reauth_required`; (d) password user wrong password → 400 `invalid_password` (not `reauth_required`).
- [ ] **API key tokens** (`auth_token.go`): use `userRecord.NewStaticAuthToken(time.Hour)`; add the missing nil/err check on `FindRecordById` (return 401 if the user is gone); throttle `last_used` writes to once per hour. In the `/account/*` middleware parse the token claims and reject `refreshable == false` with `401 {"error":"api_key_not_allowed"}`. Test: exchange a real `api_tokens` row → `GET /account/export` → 401; `auth-refresh` with the static token fails.
- [ ] **`missing_consents` in `GET /account`**: reuse `missingRequiredConsents`. Test with one outdated consent.
- [ ] **Export completeness**: add `summit_logs.json` and each summit log GPX file, `lists.json`, `comments.json` written by the user's actor. Test that another user's summit logs/comments are absent.
- [ ] **Delete leftovers**: delete `trail_report_votes` whose `report_id` belongs to the deleted user's reports (inside the transaction). Document in a code comment that the federation `Delete` activity keeps the actor IRI by design.
- [ ] **Down migration** of `1792500000`: only delete `emergency_contacts`, `consents`, `legal_documents` if this migration created them (record that in the same saved state used for the fields). When no saved delete rule exists, leave `users.deleteRule` unchanged instead of hard-coding a value.
- [ ] **Group privacy (P6)**: `GetGroup` returns full members only if the caller's device hash is a member; otherwise `{code, member_count}`. Group SSE subscription requires a member device token (403 otherwise). Add a per-device + per-IP limiter for failed `GET /groups/{code}` lookups (10 / 10 min). New groups get 8-character codes (keep accepting existing 6-char codes). Tests for member / non-member / limiter.
- [ ] **SOS retry not rate-limited**: in the SOS create handler, check the `clientSosId` de-duplication **before** `limiters.Sos.Allow`; a replay of an existing `clientSosId` returns the existing alert with 200 and does not consume the limit. Test: 5 replays of one id → all 200.
- [ ] `legal_test.go`: use `setupAccountTestMux`/`doJSONReq`; delete the empty `ensureAccountSchemaForTest` stub.

### A2 — Web

- [ ] **Open redirect** (`consent_util.ts` `sanitizeNextPath`): resolve with `new URL(next, "https://x.invalid")`; accept only when `origin` stays `https://x.invalid` and the raw value starts with a single `/`; reject any `\`, control characters (`/[\u0000-\u001f\u007f]/`) and `%5c`/`%09` after one decode. Tests: `/\evil.com`, `/%5Cevil.com`, `/\t/evil.com`, `//evil.com`, `https://evil.com`, `javascript:alert(1)` → fallback `/`; `/trail/abc?x=1` → kept.
- [ ] **Consent page loop**: `consent/+page.ts` loads `GET /api/v1/account` and shows only documents in `missing_consents`; if empty, redirect to `next` immediately. `next` equal to `/consent…` → `/`. `hooks.server.ts` login redirect keeps the query string (`url.pathname + url.search`). Test: already-accepted user → redirect, no POST.
- [ ] **API key tokens**: in `hooks.server.ts`, when the request was authenticated via a `wanderer_key` exchange, skip the later `authRefresh` (static tokens can't refresh) — keep a local `viaApiKey` flag. Test with a mocked `pb.send`.
- [ ] Delete dialog: `400 invalid_password` → existing "wrong password" message; `403 reauth_required` → existing re-auth text with a "Intră din nou" button that logs out and opens `/login?r=/settings/account`.
- [ ] Emergency consent version: post the current privacy version (read via `/api/v1/legal/privacy`) instead of `"0.1-draft"` (`settings/account/+page.svelte:172`).
- [ ] i18n leftovers: `privacy/+page.ts:13`, `terms/+page.ts:13` fallback titles; "Error updating email" toast (`settings/account/+page.svelte:348`).
- [ ] Fix the type typo `min_durtation` → `min_duration` in `web/src/lib/models/trail.ts:327` and remove the cast in `trail/filter/+server.ts`.

### A3 — App auth

- [ ] **H1 (high): gated register must not confirm the guest-upload dialog.** In `register_screen.dart` (and `login_screen.dart` for symmetry) close the screen with `Navigator.of(context).pop(true)` on the screen's own route, not `context.pop`. Coordinate: A4 also delays the prompt while an auth route is on top. Test: guest with 2 local hikes → gate → register succeeds → hikes still `owner == null` and prompt visible after the register screen closes.
- [ ] **Consent after restart (M1)**: `_validateInBackground` reads `GET /account` (new `missing_consents`) and fills `pendingConsentsProvider`. Test: cached user + server says `["terms"]` → pending set, account features gated, map still open.
- [ ] **Failed consent at register (M2)**: on failure set `pendingConsentsProvider` to `privacy, terms` instead of swallowing. Test.
- [ ] **Signup disabled (M3)**: the gate sheet hides "Creează cont" when `authMethodsProvider` reports signup disabled; with `gate=1` the guest redirect must not replace the stack. Test.
- [ ] **Expired session (L1 + F4 defect 1)**: in `_expireSession` and in the "no cookie" path call `releaseUnsyncedTrailsToGuest(store, expiredUserId)` before removing `UserEntity`, and store `lastAccountId` in local settings so `shouldPurgeForIncomingUser` still purges when a *different* account signs in. Use `session_expired_message` from arb. Test both.
- [ ] **Like after gate (L2)**: after the gate, re-read state and apply the user's intended action (like *or* unlike); check `context.mounted`/`ref.mounted` after every await.
- [ ] **Follow during loading (L3)**: queue the tap until the state is loaded instead of dropping it.
- [ ] **Warm-start import on /login (L4)** (`main.dart:449-455`): `/login?gate=1` is not "handled"; open the pending import after the gate pops.
- [ ] **Profile sign-in (L5)**: `profile_screen.dart:175,181` push `/login?gate=1` / `/register?gate=1` and stay on Profile after success.
- [ ] Delete account in app: map `400 invalid_password` and `403 reauth_required` (text `delete_account_reauth`, button signs out and opens login).
- [ ] Add `sessionValidatedProvider` per the contract table. Test.
- [ ] **Failing test**: `auth_session_lifecycle_test.dart` "expired session (_validateInBackground gets 401)" waits a fixed 50 ms. Replace with waiting until `sessionExpiredProvider` is true (poll with a 5 s cap). Must pass on a loaded machine.

### A4 — App guest data

- [ ] **CRITICAL — guests see no trails (found in the simulator, production server):** the map search and cluster calls pass `actor: user?.actorId ?? ""`, so a guest gets `actor == ""` and the filter contains `((public = TRUE OR author = ) OR shares = )`. Meilisearch rejects it (`invalid_search_filter`) and the proxy answers 500 → "Something went wrong" on the map. Fix: pass `actor: user?.actorId` (nullable) in `map_trail_search_provider.dart:84`, `map_cluster_search_provider.dart:111`, `trail_search_provider.dart:62`, and in `TrailFilter.toFilterText` treat an empty `actor` like `null` (`if (actor != null && actor.isNotEmpty)`). Tests: `toFilterText(actor: null)` and `toFilterText(actor: "")` contain no `author =` / `shares =`; a provider test with no user sends a filter without them.

- [ ] Add the arb keys listed above for A3, plus `guest_trails_section_title` fixed: RO "Ture fără cont" / EN "Hikes without an account" (today it says "Continuă fără cont").
- [ ] **Prompt timing**: `wanderer_layout.dart` — don't show the guest-upload prompt while the top route is `/login`, `/register` or `/account/consent`; show it after that route closes. Persist "Mai târziu" per account (local settings key `guestUploadDismissedFor = <accountId>`) so it is not asked on every launch; the library section remains the way to upload.
- [ ] **Rows from another server** (F4 defect 2): when reassigning a guest row whose `id` is not a local id, reset `id = localId` and clear server ids of its waypoints so the drain creates it again. Test.
- [ ] **Upload auth check**: `trail_sync_provider` skips the drain until `sessionValidatedProvider` (added by A3, see contract) is true. A 401 during drain must not count as a failed attempt. Until A3 lands, write the test against an override of that provider.
- [ ] **Stale guest list**: `guestLocalTrailsProvider` watches the trail store change stream (same pattern as the other library providers) instead of manual invalidation.
- [ ] **Drafts stay drafts**: reassignment keeps `draft` rows as drafts (owner changes, state stays) and keeps `originalGpxData`.
- [ ] **Photo dir cleanup**: after upload of a reassigned guest row also delete `unsynced/_guest/<localId>`.
- [ ] **Guest section ignores library filters** (always visible when guest rows exist).
- [ ] Integration test against a real ObjectBox store (use the existing test store helper) for `releaseUnsyncedTrailsToGuest` and the reassignment.

### Integration (Wave A)

1. `git status --short` — report any file edited outside its stream.
2. `cd db && go vet ./... && go test ./routes ./migrations ./services/live -count=1 && go test . -count=1 -timeout 40m`
3. `cd web && npx vitest run && npm run check`
4. `cd app && flutter analyze && flutter test`
5. Report per stream. **Stop.**

---

## Wave A2 — fixes found when verifying Wave A (3 parallel streams, must land before deploy)

> Run only this wave, then stop for review. Same rules: TDD (failing test first), each stream edits only its own files, no commit/push/deploy. Every item below was reproduced or confirmed in code by the verifier; file:line refs are from the tree after Wave A.

### Contract changes (Wave A2)

| What | Change |
|---|---|
| Group codes | Server generates **8** chars; server, web and app **accept 6 or 8** (`^[A-HJ-NP-Z2-9]{6}([A-HJ-NP-Z2-9]{2})?$`). New offline codes from the app are 8 chars. |
| `POST /api/collections/users/auth-with-oauth2` with an `Authorization` header | Static (API-key) token → `401 {"error":"api_key_not_allowed"}`. Normal token (= linking a provider) → allowed, but **does not** set `last_strong_auth_at`. |
| `emergency_contacts`, `consents` collections | List/View rules become superuser-only (`nil`); data is served only through `/api/v1/account/*`. |

### Ownership (Wave A2)

| Stream | Owns |
|---|---|
| F1 Go | `db/routes/account.go`, `db/routes/account_test.go`, `db/routes/trail_live_groups.go`, `db/routes/trail_live_groups_test.go`, `db/routes/trail_live.go`, `db/routes/trail_live_public.go`, `db/services/live/rate_limiter*.go`, new `db/migrations/1792700000_account_collections_lock.go` + test, `db/main.go` |
| F2 Web | `web/src/lib/util/consent_util*.ts`, `web/src/routes/consent/**`, `web/src/routes/login/**`, `web/src/routes/+layout.svelte`, `web/src/lib/live/live_client*.ts`, `web/src/lib/server/live/device_identity*.ts` |
| F3 App | `app/lib/provider/auth_provider.dart`, `app/lib/main.dart`, `app/lib/provider/trail/trail_sync_provider.dart`, `app/lib/store/local_trail_store.dart`, `app/lib/objectbox*` + `objectbox-model.json` (regenerated), entity file of `TrailEntity`, `app/lib/services/guest_upload_service.dart`, `app/lib/models/trail.dart`, `app/lib/models/list.dart`, `app/lib/routes/library_screen.dart`, `app/lib/routes/profile_screen.dart`, `app/lib/components/navigation/group_sheet.dart`, `app/lib/routes/navigation_screen.dart` (group-code generation only), their tests |

### F1 — Go

1. **HIGH – OAuth2 link bypass (D1).** PocketBase `apis/record_auth_with_oauth2.go:40-43,129-131` uses the caller's token user (`e.Auth`) as the record when the OAuth identity is not linked yet. Today an attacker holding an API key does `/auth/token` → static JWT → `auth-with-oauth2` with their own Google code + that JWT: their Google gets linked to the victim, our hook (`account.go:284-297`) stamps `last_strong_auth_at`, and they receive a refreshable token. Fix in the OAuth2 request hook, **before** `e.Next()`: if `isRequestAPIKeyToken(e.RequestEvent)` → `401 api_key_not_allowed`; remember `linking := e.Auth != nil`. After `e.Next()`: stamp `last_strong_auth_at` only when `!linking`. Tests: (a) static token + OAuth2 → 401, no ExternalAuth row created; (b) normal token + OAuth2 link → 200, `last_strong_auth_at` unchanged; (c) plain OAuth2 login → stamped (existing).
2. **HIGH – group lookup limiter is one global bucket (D3).** `GetGroup` (`trail_live_groups.go:497-509`) peeks the fail limiter **before** the membership check, and the IP key comes from `e.RealIP()` which, behind Caddy/SvelteKit with no PocketBase trusted-proxy setting, is the proxy IP for everyone. Fix: (a) resolve the group and membership first; a member is never limited; (b) count a failure only for invalid/unknown codes, keyed by device hash, and by IP only when a real client IP is known; (c) in `db/main.go` on serve, if `settings.TrustedProxy.Headers` is empty set it to `["X-Forwarded-For"]` with `UseLeftmostIP=false` and log it — and add a comment that PocketBase must only be reachable through Caddy (check `docker-compose*.yml`; report if port 8090 is published publicly). Test: 20 failed lookups from device A do not block device B nor a member of an existing group.
3. **HIGH (shared with F2/F3) – 8-char codes.** Keep server generation at 8, accept 6 or 8 everywhere in Go (`normalizeAndValidateGroupCode`, `CreateGroup` `preferredCode` at `:391`). `preferredCode` that already exists → `409 {"error":"code_taken"}` with no member data.
4. **MEDIUM – API-key token can read medical notes through the collection API (D4).** New migration `1792700000_account_collections_lock.go`: set `ListRule`, `ViewRule` (and keep Create/Update/Delete) of `emergency_contacts` and `consents` to `nil`; down restores `user = @request.auth.id`. Verified that neither web nor app reads these collections directly. Test: a user token gets 403/404 on `GET /api/collections/emergency_contacts/records`; `/api/v1/account/emergency` still works.
5. **MEDIUM – enumeration through join/ping (D5).** Apply the same failed-lookup accounting to `POST /groups/{code}/join` and `/ping` when the code is unknown/expired (not when it exists — knowing the code is the invite).
6. Leave for Wave B (note only): in-RAM members lost on restart (D6), MFA OAuth users can't delete (D7).

### F2 — Web

1. **HIGH – open redirect via dot segments.** `sanitizeNextPath` (`consent_util.ts:123-160`) validates the raw string but returns `URL.pathname`, which turns `/.//evil.com`, `/a/..//evil.com`, `/%2e//evil.com` into `//evil.com`. Fix: after resolving, return `"/"` if `resolved.pathname` starts with `//` (and the same for the decoded variant); cap input at 2048 chars. Add all of these to `consent_util.test.ts`: `/.//evil.com`, `/..//evil.com`, `/a/..//evil.com`, `/%2e//evil.com`, `/%2e%2e//evil.com`, and `buildPostLoginRedirect(["terms"], "/.//evil.com")` → next is `/`.
2. **MEDIUM – re-auth for delete loses the way back for OAuth users.** The OAuth button on `/login` must carry `r` through the OAuth state, and `login/redirect/+page.svelte:82` must use it (through `sanitizeNextPath`) instead of `null`, so `reauth_required` → sign in again → back on `/settings/account`.
3. **LOW – consent double submit.** `consent/+page.svelte` `handleSubmit`: `if (saving) return;` and don't reset `saving` after a successful submit (navigation follows).
4. **LOW – `routes/+layout.svelte:37`** builds `goto("/login?r=" + pathname)` unencoded and drops the query: use `encodeURIComponent(pathname + search)`.
5. **Group codes:** `GROUP_CODE_RE` in `live_client.ts:104` and `device_identity.ts:10` → accept 6 or 8 (regex in the contract table); input fields `maxlength` 8. Tests for 6, 8, 7 (reject).

### F3 — App

1. **HIGH – uploads stop after start-up.** Two causes, one fix family:
   - `_validateInBackground` (`auth_provider.dart:238-248`): on a network/5xx error it returns and `sessionValidatedProvider` stays false for the whole run, so `trail_sync_provider.dart:220` skips every drain. Fix: on a non-auth error, schedule a retry when connectivity comes back and on app resume (reuse the existing connectivity/lifecycle hooks), with backoff 5 s → 5 min; still never write `markValidated` without a successful check. Update the test at `auth_session_lifecycle_test.dart:653` to the new behaviour (offline start → back online → validated → drain runs).
   - `main.dart:409-415` cold-start drain fires before validation finishes and is one-shot. Fix: listen to `sessionValidatedProvider`; on the false→true edge call `trailSyncProvider.notifier.drainIfOnline()`. Remove the one-shot kick or make it a no-op when not validated.
   Tests: cached session + validation succeeds after 1 s → exactly one drain after it; offline start → reconnect → drain.
2. **MEDIUM – an expired account's hikes are offered to a different account.** Add a nullable `releasedFromAccountId` field to `TrailEntity` (regenerate ObjectBox code; it's additive). `releaseUnsyncedTrailsToGuest` sets it. The guest-upload prompt and `reassignGuestTrailEntitiesToAccount` only take rows where `releasedFromAccountId == null || == accountId`; rows from another account stay in "Ture fără cont" on the device. Move `lastAccountId` out of `mapOverlaysJson` (`auth_provider.dart:38-68`) into its own field on the settings entity in the same model change.
3. **MEDIUM – a half-uploaded hike is duplicated.** In `reassignGuestTrailEntitiesToAccount` (`local_trail_store.dart:1851-1866`) keep the server ids (trail and waypoints) when `releasedFromAccountId == accountId` (same account came back, same server); reset only otherwise. Test: release a row with server id S for account A, sign A back in, reassign → id stays S and sync updates it instead of creating a new trail.
4. **LOW-MEDIUM – guest author filter ignored.** `trail.dart:375-410`: the `author = X` clause from the filter screen must be added regardless of the actor; only the `(public OR author = actor OR shares = actor)` group depends on the actor. Test both.
5. **LOW – list filter for guests.** `list.dart:109-135` produces `author = null` / `shares = null` when `actorId` is null. For a null/empty actor emit only `public = true` (and the explicit `author` filter if set). Test.
6. **LOW – "Mai târziu" saved without the dialog showing** (`guest_upload_service.dart:405,432`): save the dismissal only when the user actually answered.
7. **LOW – library uses an eager `ListView`**: go back to `ListView.builder`/slivers in `library_screen.dart`.
8. **LOW – guest Profile shows "Creează cont" when signup is off** (`profile_screen.dart:176-179`): hide it like the gate sheet does.
9. **Group codes:** `group_sheet.dart:191,625` regex → 6 or 8, `maxLength: 8`; offline code generation in `navigation_screen.dart` (≈`:3503`) → 8 chars.

### Integration (Wave A2)

`cd db && go vet ./... && go test ./routes ./migrations ./services/... -count=1` and root package with `-timeout 40m`; `cd web && npx vitest run` + `npm run check`; `cd app && flutter analyze && flutter test`. Report per stream, then stop.

---

## Wave B — simplification + quick wins (5 parallel streams, only after the user OKs)

Findings come from the audit of 2026-11-19. Every item: same behaviour unless marked **BC** (behaviour change). Each item lands with tests green; mechanical moves need no new tests if existing ones cover them.

### Ownership (Wave B)

| Stream | Owns |
|---|---|
| B1 Go | everything under `db/` |
| B2 Web | everything under `web/` |
| B3 App accounts & infra | `app/lib/provider/api_provider.dart`, `auth_provider.dart`, `account_provider.dart`, `welcome/**`, `app/lib/util/server_*.dart`, `app/lib/util/recent_servers.dart`, `app/lib/models/server_instance.dart`, `account_gate.dart`, `router_provider.dart`, `login/register/consent/emergency_contact` screens, `account_api.dart`, `guest_upload_service.dart`, `local_trail_store.dart`, `trail_sync_provider.dart`, `trail_library_provider.dart`, `wanderer_layout.dart`, `oauth_provider_buttons.dart`, `online_status_provider.dart`, `actions/launch_navigation.dart`, card widgets in A8 except those owned by B4/B5, all `.arb` files |
| B4 App navigation | `app/lib/routes/navigation_screen.dart`, new files under `app/lib/components/navigation/` and `app/lib/services/navigation/`, `nav_alert_notification_service.dart`, `trail_live_service.dart`, `download_notification_service.dart`, new `services/local_notifications_bootstrap.dart`, `util/navigation/**`, `sos_banner_and_dialog.dart`, `trail_salvamont_card.dart`, `salvamont_point_sheet.dart`, new `util/emergency/phone_dialer.dart` |
| B5 App map & trail UI | `app/lib/routes/map_screen.dart`, `trail_detail_screen.dart`, `app/lib/components/trail/trail_panel.dart`, `trail_list_item.dart`, `app/lib/components/map/selected_trail_map_card.dart`, `active_hikers_badge.dart`, `trail_live_models.dart`, `map_layers_sheet.dart`, `trail_create_screen.dart` (photo picker only) |

B4 and B5 send new arb strings to B3 in their report; B3 adds them first thing (list them in the B3 kickoff).

### B1 — Go (audit G1–G15)
- [ ] G1 `requireAccountUser` → trust `e.Auth` from the group middleware (keep the api-key test from Wave A).
- [ ] G2 id-only queries for file prefixes in `DeleteAccount`. G3 single trails query in export. G4 one SQL for missing consents.
- [ ] G5 emergency upsert inside `RunInTransaction`, delete `isUniqueConstraintError` (keep the race test).
- [ ] G6 `FindFirstRecordByData` for emergency contacts; `findLegalDocument(app, doc)`; one `requiredLegalDocs` list with `slices.Contains`.
- [ ] G7 `saveErrorResponse`; G9 `pruneBefore`; G10 `errorCode(e, status, code, extra...)`.
- [ ] G8 dead code: collection-exists guards, `get/setUserDisplayName`, unreachable fallbacks.
- [ ] G11 migration field list + single `ownerRule`. G12 test stub cleanup (if not done in A1).
- [ ] G13 shared test schema package `db/internal/realschema` (takes the migration list as a parameter) used by the 13 copies.
- [ ] G14 `CountRecords("categories")`. G15 `util.UserAvatarURL`, single origin helper.
- [ ] P8 (server half): keep Go as the only live implementation (no change needed in Go); stop accepting the device token in the SSE query string — header only — after B4 switches the app (B4 lands first in the same wave; B1 keeps query support behind a TODO-free compatibility branch that logs a deprecation, removal is Wave C).

### B2 — Web (audit W1–W14)
- [ ] W1 shared `lib/server/backend_proxy.ts` (account + legal routes). W2 `withConsentRequiredHeader`. W3 one legal page component. W4 `proxyPbSend` for the nine plugin routes.
- [ ] W5 **BC (headers only)**: `Cache-Control: public, max-age=300, stale-while-revalidate=600` on legal GET; consent page fetches only required docs.
- [ ] W6 `apiErrorFromResponse`/`ensureOk` — migrate `user_store.ts` and the account stores only (others later).
- [ ] W7 `saveAs`, `DEFAULT_LEGAL_VERSION`, single consent `some()`. W8 `LEGAL_DOC_NAMES`. W9 one `truncateTrailDates`. W10 defaults loop.
- [ ] W11 = P12 server half: cluster bbox via Supercluster `map`/`reduce`, no `getLeaves(Infinity)`; drop `description` from the map hit list payload when the request has `map=1`.
- [ ] W12 dead code (country_code_util.ts, three unused helpers, orphan i18n keys after a grep for dynamic keys). W13 shared consent checkbox.
- [ ] W14 **BC**: Meilisearch `invalid_search_filter` / `invalid_search_sort` errors from `/search/trails` and `/search/trails/cluster` → 400 (not 500); `{message}` everywhere, cluster bad JSON → 400, `fetch: event.fetch` on the plugins route.
- [ ] P8 (web half): SvelteKit live stream forwards `Last-Event-ID` (or is removed if Caddy always routes `/api/v1/live` to Go in `deploy/Caddyfile`; check and document which).

### B3 — App accounts & infra (audit A1–A16)
- [ ] First: add the arb strings requested by B4/B5 (see their sections).
- [ ] A1 API client uses `kDefaultServerUrl` from the start; delete `kUnconfiguredApiHost`, `updateBaseUrl`, `isConfigured`, `_ensureApiConfigured` and their guards (update `online_status_provider_test`).
- [ ] A2 delete multi-server remnants (keep the ObjectBox field `recentServersJson`). A3 argument-free compatibility/auth-methods providers. A4 delete `IncompatibleServerException`. A5 delete the duplicate stale-server branch and the `LocalTrailStore` wrapper class.
- [ ] A6 account providers watch `authProvider.select((a) => a.value?.id)`; delete the test-only marker and the redundant invalidates.
- [ ] A7 one consent helper (`resolveLegalVersion`, `recordLegalConsents`), no double retry.
- [ ] A8 `kDefaultServerUrl` instead of `user.serverUrl ?? …` in the cards it owns. A9 simple drain auth check. A10 one reassign function. A11 slim `GuestUploadService`, move `accountGateProvider`. A12 gate helpers + delete unused reasons/keys. A13 **BC** one `authErrorMessage` helper, no double toast. A14 dead `AccountApi` code. A15 router helpers. A16 delete server-picker arb keys, `.select` in two providers.
- [ ] P2 retry policy: connection errors, timeouts, 5xx, 401, 408, 429 don't consume an attempt; only 4xx validation does; parked rows retry once a day and on Wi-Fi.

### B4 — App navigation (audit N1–N15)
- [ ] **N1 BC (user-reported overlap)**: compute `_sheetMinSize` from pixels (peek 120 nav / 86 record + 80 button row + bottom inset, × text scale, clamp 0.2–0.4); use it at all 7 places; stats snap `max(_kSheetStatsSize, _sheetMinSize + 0.06)`. Widget test at 375×667 and 430×932: the X/pause/chart buttons don't intersect the stats row or the battery chip.
- [ ] N2 narrow the stats `Consumer`. N3 `MediaQuery.sizeOf/paddingOf`. N4 guard waypoint `setState`, solar scrubber `ValueNotifier`. N5 strip as `ConsumerWidget`.
- [ ] N6 split UI pieces out of `navigation_screen.dart` into the 10 files listed in the audit (one move per step, tests after each).
- [ ] N7 controllers split — **only** `nav_camera_follow_controller.dart` and `nav_session_persistence.dart` in this wave; SOS/live controllers wait for Wave C.
- [ ] N8 use `heading_math.dart`. N9 `ensureLocalNotificationsInitialized`. N10 `dialPhone` + `kSalvamontNationalPhone`. N11 `_rawFixNotifier` for the SOS dialog. N12 `MoveOrElapsedGate`. N13 `_resyncTerrainIntel`. N14 dead solar throttle + duplicate auto-expand. N15 **BC** elevation button race; `_isLaunching` try/finally (in `trail_detail_screen.dart` → hand to B5).
- [ ] **H16 BC**: always show sunset as a stat ("apus 17:05 · ai timp" / "apus 17:05 · grăbește-te"); not only when unsafe. Strings via B3.
- [ ] P8 (app half): send the live device token as a header, not in the query string.

### B5 — App map & trail UI (quick hidden features + map items)
- [ ] **H1 BC — people on the trail**: `ActiveHikersBadge` shows "Nimeni acum" when 0 (on the trail page), refreshes every 60 s while visible, and is added to `SelectedTrailMapCard` and `TrailListItem` (hidden at 0 in lists). Keep "în ultimele 30 min" out of the copy — the server window is 2–10 min; text: "{n} drumeți acum".
- [ ] **H2 BC — trail conditions**: on the trail page, under the title, show the last 3 reports and env hazards from the same `/live/trail/{id}/summary` call ("Starea traseului azi"); parse `envHazards` in `TrailLiveSummary`.
- [ ] **H12 BC — SOS outside navigation**: render the existing `SosFloatingButton` on the map screen and trail page (bottom-left, above the nav bar); it opens the same SOS dialog (no GPS fix needed — fallback chain from phase 1).
- [ ] **H19**: avalanche-slope and shadow toggles work on the main map (reuse the navigation layer code via the B4-extracted helper) or are hidden outside navigation — pick hiding if reuse needs more than ~80 lines.
- [ ] N3 + N14 map parts in `map_screen.dart` (MediaQuery, redundant `.then` searches).
- [ ] **P12 app half**: cancel in-flight map searches with a `CancelToken` / sequence id; send `map=1`.
- [ ] **P3**: `pickMultiImage(maxWidth: 2560, imageQuality: 85)` in `trail_create_screen.dart`.
- [ ] `trail_detail_screen.dart`: `_isLaunching` try/finally; remove duplicate `Semantics` labels.

### Integration (Wave B)
Same as Wave A, plus a manual simulator pass (Claude Code does it): navigation sheet collapsed on iPhone SE size, SOS from the map, people badge on a trail.

---

## Wave A3 — fixes found when verifying Wave A2 + Wave B (4 parallel streams, must land before deploy)

> Run only this wave, then stop for review. Same rules: TDD (failing test first), each stream edits only its own files, no commit/push/deploy. Every item was reproduced in code, by a probe test or in the simulator (iPhone 17) by the verifier.

### Contract changes (Wave A3)

| What | Change |
|---|---|
| `Authorization` header parsing (Go + web) | The `Bearer ` prefix is matched **case-insensitively**, exactly like PocketBase `apis/middlewares.go:216` (`strings.EqualFold(token[:7], "Bearer ")`). Any request whose effective token is static (API-key) is rejected on `/account/*` and OAuth2 whatever the prefix casing. |
| Client IP | Caddy trusts Cloudflare only, takes `CF-Connecting-IP`, and sends it to Go as `X-Real-IP: {client_ip}`. PocketBase `TrustedProxy.Headers = ["X-Real-IP"]`. |
| `POST /live/groups` with existing `preferredCode` | stays `409 {"error":"code_taken"}`; the **app** then calls `joinGroup(code)`. |
| SSE device token in the query string | stays supported **without** a warning log (browsers' `EventSource` cannot send headers, so the web client must keep using it). Removal is cancelled. |
| `GET /api/v1/live/trail/{id}/summary` | gets a per-IP/device rate limit (60/min). |
| `/api/v1/legal/*` GET | served without auth processing: no `Set-Cookie`, `Cache-Control: public…` stays. |

### Ownership (Wave A3)

| Stream | Owns |
|---|---|
| G Go + deploy | everything under `db/`, `deploy/Caddyfile` |
| W Web | everything under `web/` |
| S App safety UI | `app/lib/routes/map_screen.dart`, `trail_detail_screen.dart`, `navigation_screen.dart`, `app/lib/components/navigation/**`, `app/lib/services/navigation/**`, new `app/lib/services/sos/**`, `app/lib/components/trail/active_hikers_badge.dart`, `trail_panel.dart`, `trail_list_item.dart`, `app/lib/components/map/selected_trail_map_card.dart`, `app/lib/provider/trail/trail_live_summary_provider.dart` (new), `app/lib/services/local_notifications_bootstrap.dart`, their tests |
| D App data & accounts | `app/lib/provider/trail/trail_sync_provider.dart`, `trail_library_provider.dart`, `app/lib/store/local_trail_store.dart`, `app/lib/util/local/sync_backoff.dart`, `app/lib/provider/auth_provider.dart`, `api_provider.dart`, `online_status_provider.dart`, `main.dart`, `app/lib/routes/library_screen.dart`, `emergency_contact_screen.dart`, `consent_screen.dart`, **all `.arb` files + generated localizations**, their tests |

S sends its new strings to D in its report; D adds them first (S may use temporary keys in tests only).

### G — Go + deploy

1. **HIGH – static token passes with `BEARER` prefix (verified by probe test).** `ExtractPocketBaseTokenFromRequest` (`db/routes/live_actor_auth.go:83`) only strips `"Bearer "`/`"bearer "`; PocketBase strips any casing. With `Authorization: BEARER <static JWT>` PocketBase loads `e.Auth` but `isRequestAPIKeyToken` sees an unparsable string → `/account/emergency`, `/account/export` and `auth-with-oauth2` (links attacker's Google, returns a refreshable token) all pass. Fix: same rule as PocketBase (`len>7 && strings.EqualFold(h[:7],"Bearer ")`). Tests: `BEARER`, `bEaReR`, `Bearer`, no prefix → static token rejected on GET `/account`, `/account/emergency`, `/account/export`, POST `/account/delete`, `auth-with-oauth2`, `auth-refresh`.
2. **HIGH – limiter keyed on Cloudflare edge IP.** Caddy doesn't trust Cloudflare, so Go sees the edge IP; 10 bad codes from anyone lock every non-member on that edge. Fix in `deploy/Caddyfile` global block: `servers { trusted_proxies static <Cloudflare IPv4+IPv6 ranges from https://www.cloudflare.com/ips/ with a dated comment> ; client_ip_headers CF-Connecting-IP }` and in every `reverse_proxy 127.0.0.1:8090` block `header_up X-Real-IP {client_ip}`. In `db/main.go` `ensureTrustedProxyDefaults` set `Headers = ["X-Real-IP"]` (test it). Also raise the per-IP failed-lookup threshold to 50/10 min (carrier NAT) and keep the per-device one at 10.
3. **LOW – `POST /groups` with `preferredCode`** counts toward the failed-lookup limiter when it returns 409.
4. **LOW – G15 left-overs.** Replace the ~20 remaining `os.Getenv("ORIGIN")` reads (`federation/follow.go`, `create.go`, `util/activitypub.go:217…`, `hooks/*`) with `util.Origin()` so IRIs are built one way (trailing slash trimmed everywhere). Revert actor icon URLs to `/files/users/…` (`federation/actor.go:310`, `util/activitypub.go:82`) so stored actor icons don't change. Nodeinfo `homepage` from `util.Origin()`, not hard-coded.
5. **LOW – SSE query token:** remove the Warn log (contract table). Make Peek+Check in the limiter one locked operation.
6. **NEW – rate limit `/live/trail/{id}/summary`** (60/min per device, 120/min per IP).

### W — Web

1. **HIGH (pair of G1)** – `resolveAuthHeader` (`web/src/lib/server/backend_proxy.ts:12`) forwards the raw header: normalise to `Bearer <token>` (case-insensitive prefix). Test with `BEARER`.
2. **LOW-MED – legal GET carries the session cookie with public cache.** Add `/api/v1/legal/` GET to the fast path in `hooks.server.ts:27-42` (no auth, no `Set-Cookie`). Test: signed-in request to `/api/v1/legal/privacy` has no `Set-Cookie`.
3. **LOW – consent 409 retry** (`consent_util.ts:114-117`): use the server's `expected_version` first; any re-read uses `cache: "no-store"`.
4. **LOW – `/search/multi`** (`search/multi/+server.ts:60`): map Meilisearch `invalid_search_filter`/`invalid_search_sort` to 400 like the other two routes (reuse the helper).
5. **INFO** – `group_sheet.svelte:58-65` `generatePlanCode` still makes 6-char display codes: make them 8 or remove if unused.

### S — App safety UI

1. **HIGH – SOS outside navigation fails silently and can't be cancelled** (`map_screen.dart:1321-1395`, `trail_detail_screen.dart:170-241` are stripped copies of `navigation_screen.dart:2459-2580`). Extract the navigation SOS send pipeline into `app/lib/services/sos/sos_sender.dart` (clientSosId + claim secret, outbox store, BLE broadcast when available, error mapping) and use it from all three screens. After sending from map/trail page, show the same active-SOS banner with **Anulează** (shared provider, so it is visible on any screen and navigation picks it up). On failure show a persistent message with buttons **Sună 112** and **Sună Salvamont** (via `dialPhone`). Double-tap safe (same clientSosId). Use the freshest position (live position if available, else last known, else screen-open fix) and pass a `livePositionListenable` to the dialog. Tests: failure shows the message; success shows the banner; double submit sends one id; cancel works from the map.
2. **HIGH (visual, seen in simulator) – SOS button placement/style.** On the map it covers the first trail card title; on the trail page it covers the description text; it is a pale white circle. Make it the red SOS style used in navigation (`#C8261B`, white bold "SOS", 44–48 px). Map: put it in the right-hand control column above the locate button (never over the sheet). Trail page: put it in the bottom action row next to download / navigate / group, or in the app bar — not floating over content. Widget tests: its rect doesn't intersect the sheet header / first card title / description at 375×667 and 430×932.
3. **HIGH – nav sheet still covers stats (user-reported bug class).** Seen in simulator: when expanded, the X / pause / chart buttons cover the elevation chart's x-axis labels; measured: at the stats snap the second stats row sits under the buttons on 375×667, 390×844, 430×932. Fix: give the sheet's scroll content a bottom padding equal to the button row height (80) + bottom inset, so no content can ever sit under the buttons at any snap; compute the stats snap from the measured content height (primary row + sunset + secondary row + padding) instead of `min + 0.06`; lift the 0.4 cap when text scale or landscape needs more (cap at 0.6). Widget test on the real `NavigationScreen` sheet at 375×667, 390×844, 430×932, landscape 844×390 and text scale 2.0, at every snap: no stats text or chart axis label intersects the button row.
4. **MEDIUM – people badge request storm.** Replace per-badge `Timer.periodic` with one `trailLiveSummaryProvider(trailId)` (autoDispose family, one shared poll per trail, 60 s) used by the badge, `_TrailLiveHeader` and the conditions card. Poll only on the trail page and the selected-trail map card; list items fetch once (no timer) and only when built; pause when the app is in background or a route is pushed on top (RouteAware). Skip local/mock ids (`mock-trail-id` was requested in the simulator, plus a 404 on `/environment`).
5. **LOW** – notifications bootstrap: real once-only guard (static Future), same permission flags for all callers. Chart button no-op on small screens (`computeNavSheetElevationSize` must exceed the stats size). Recenter animation back to the old duration unless intended.
6. **MEDIUM – offline group upgrade for members 2..N** (`navigation_screen.dart:3231-3258`): on `409 code_taken` call `joinGroup(code)` and merge the same way; don't swallow other errors silently (log).

### D — App data & accounts

1. **MEDIUM – rows that fail for a non-network reason never park** (`trail_sync_provider.dart:96`): `FileSystemException`, `FormatException`, JSON/type errors **consume** an attempt (park after 4). Test with a deleted photo file.
2. **LOW-MED – a parked row hit by a network error is un-parked** (`local_trail_store.dart:368`): keep it parked until its next daily / Wi-Fi window. A trail that gets 5xx every time parks after 4 attempts.
3. **MEDIUM – editing a released hike clears `releasedFromAccountId`** (`updateLocalTrail`, `local_trail_store.dart:624-640`): copy it back like owner/localId. Plus a one-time backfill at start-up: guest rows (`owner == null`) with a non-local server id and no marker get `releasedFromAccountId = lastAccountId` (if set).
4. **LOW – B sees A's released hikes with a dead upload button** (`trail_library_provider.dart:70-74`, `library_screen.dart:186-197`): exclude rows released from another account from the upload list; show them in "Ture fără cont" without the upload action.
5. **LOW – reconnection noticed only on backoff tick**: if `connectivity_plus` is already a dependency, retry session validation on connectivity change; otherwise leave as is (no new dependency).
6. **LOW – 401 during drain after validation**: trigger a session re-check (which expires the session on a real 401) instead of stalling silently.
7. **LOW – emergency consent double POST** (`emergency_contact_screen.dart:115,137`): in-flight guard; consent screen doesn't re-post documents that already succeeded.
8. **LOW – raw English errors in toasts**: `authErrorMessage` falls back to a localized generic message for Dio connection errors and OAuth cancel (cancel → no toast).
9. **i18n**: add S's strings; fix Romanian plural `active_hikers_count`: `{count, plural, =1{1 drumeț acum} few{{count} drumeți acum} other{{count} de drumeți acum}}`; move hard-coded `kSessionExpiredMessage` (`auth_provider.dart:84`) to arb; delete orphan `@welcome_to`, `@account_needed_comment`, `@account_needed_review`, unused `account_delete_reauth_required`.

### Integration (Wave A3)

Same as Wave A2, plus Claude Code's simulator pass: SOS from map and trail page (button placement, failure message with airplane mode, banner + cancel), nav sheet at every snap, request log shows one summary poll per minute on the trail page and none from list items.

---

## Wave C — protocol rewrites (backlog, each needs a short design OK before a detailed plan)

| Id | What | Lockstep | Effort |
|---|---|---|---|
| P1 + P4 | Idempotent split upload (client-generated PocketBase ids, photos one by one, resume by name), then OS background transfers | app only | M + M–L |
| P5 | Offline edits through the outbox with an `updated` precondition (409 → conflict UI) | server first | M |
| P7 | Presence outside navigation: coarse ~1 km cell or nothing | app only | S |
| P9 | Per-device revocable session token in Keychain/Keystore + proxy auth cache (drops 3 PocketBase calls per request, no 14-day silent logout) | proxy first, then app | M |
| P10 | Consent enforced on writes with `403 consent_required` + global app interceptor | app first, then server | S–M |
| P11 | Tile-based clusters `GET /trails/clusters/{z}/{x}/{y}` with ETag/CDN cache, list only when the sheet is open | server first | M–L |
| P13 | App-wide emergency outbox (SOS, reports, votes) alive outside navigation, OS background flush | app (+ server done in A1) | M |
| P14 | SOS "112-first": one tap opens the dialer/SMS with coordinates while the nearby-hiker alert goes out; honest label "Alertă drumeți din apropiere"; native push for nearby SOS later (L) | app | S (push L) |
| P15 | One error envelope `{code,message,details?,retryAfterSec?}`, recorded contract tests run through app `fromJson`, `X-Min-App-Version` | none | S–M |
| N7 rest | Split SOS / live-sync / track-progress / map-sources controllers out of `navigation_screen.dart` | app | L |

## Wave D — features that exist in code but not in the UI (goes into canvas phases 2–5)

H3 comments + reviews/ratings (TraseuPagina, Comunitate), H4 summit logs from the app + ascent-time leaderboard (Final, TraseuPagina), H5 notifications inbox, H6 follow feed (Comunitate), H7 profile stats (Profil), H8 list management (Salvate), H9 share link, H10 map-wide hazards layer, H11 native SOS push, H13 "Du-mă unde prinzi semnal" route, H14 Bluetooth peer count, H15 "Cu trenul" chip on Home + station on map, H17 three rejoin options (Abatere), H18 3D terrain (Harta3D), H20 lock-screen / Live Activity (Blocare), H21 restyle of already-built screens (Raport, AlertaWaze, Grup, PlusMeniu, Iesire, Salvamont card, weather), H22 Final screen, H23 cabins/parking/family link.

Dead code to delete when touching those areas: `trail_presence` collection (never written), `/live/env-hazards` routes if H10 is dropped.
