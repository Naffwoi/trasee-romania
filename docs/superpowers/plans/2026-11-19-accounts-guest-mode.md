# Own Accounts, Guest Mode and No wanderer.to — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans. Steps use checkbox (`- [ ]`) syntax.
>
> **Execution (Antigravity is the orchestrator):** Work on branch `feat/accounts` (already created from the committed UX phase 1). You, the orchestrating agent, (1) do Step 0 yourself, serially; (2) then start **six subagents in parallel**, one per stream S1–S6, giving each subagent: this file's Global Constraints, the Shared contract, the File ownership table, and ONLY its own stream section; (3) each subagent edits ONLY the files its stream owns (if it believes it must touch another stream's file, it stops and reports instead); (4) when all six finish, you run the Integration checks (section at the end) and fix only integration breakages; (5) print a final report per stream: files changed, tests run with pass/fail counts, anything skipped or unsure. Nobody commits, pushes or merges — Claude Code reviews the result afterwards and commits.
>
> Because all streams share one working tree, file ownership is the isolation mechanism: S1/S2 work only in `db/`, S3 only in `web/`, S4/S5/S6 only in their listed `app/` files. Run each stream's own tests inside the stream; run the full suites only during Integration.

**Goal:** The app works fully without an account; accounts live only on our server (trasee.skillfy.ro, PocketBase) with registration, email confirmation, password reset, consent records, profile + emergency contact data, GDPR export and account deletion; every runtime dependency on wanderer.to is removed.

**Architecture:** Keep PocketBase as the auth store (it already runs on our server); keep existing email+password and OAuth login. Add new PocketBase fields/collections (S1) and Go routes under `/account/*` and `/legal/*` (S2). SvelteKit proxies them as `/api/v1/account/*` and `/api/v1/legal/*` and gets register/consent/privacy/account pages (S3). The Flutter app pins the server, removes server selection, adds guest mode and an "account needed" gate (S4), account screens (S5), and guest-to-account data upload (S6).

**Tech Stack:** Go + PocketBase v0.38 (`db/`), SvelteKit + vitest (`web/`), Flutter + Riverpod + go_router + ObjectBox (`app/`).

**Spec:** User requirements of 2026-11-19 (this conversation): no mandatory account; own server-side accounts; store profile, hikes/GPS and emergency contact; consent + privacy policy pages (legal text written later); drop wanderer.to entirely; 5–6 parallel workers.

## Global Constraints

- Server URL is fixed: `https://trasee.skillfy.ro` (Dart constant `kDefaultServerUrl` from Step 0).
- No runtime request to `wanderer.to` may remain in `app/`, `web/` or `db/` (comments and the GPX XML namespace id excepted, see S4/S3).
- Guest (no account) can: browse map and trails, open trail pages, navigate, record hikes locally, use SOS, download offline maps. Account needed for: publishing/syncing trails, comments, likes, reviews, follows, creating a group, profile.
- Personal data collected: profile (display name, email, phone, city, language, experience level, avatar), hikes and GPS tracks the user saves, emergency contact (name, phone, relation) and optional medical notes. Medical notes require the explicit `emergency_data` consent; nothing else is collected.
- Every stored consent records: document (`privacy` | `terms` | `emergency_data`), version string, accepted_at (server time). Legal documents have a version; changing the version re-asks consent at next login.
- Legal pages show placeholder text `Textul politicii este în lucru.` until the real text is written; the version is `0.1-draft`.
- App strings only through `app/lib/i18n/app_en.arb` + `app_ro.arb` (keys are all added in Step 0 — streams must not add new arb keys; if one is truly missing, list it in the final summary instead).
- Tests: Go `cd db && go test ./...` (relevant packages), web `cd web && npx vitest run <files>`, app `cd app && flutter analyze` (0 issues) + `flutter test` on touched areas. Baselines are recorded in Step 0.
- Do not commit, push, merge, or touch `app/ios/Podfile.lock`.

## Shared contract (all streams code against this)

REST, JSON, authenticated with the existing PocketBase token (`Authorization` header as the app/web already send):

| Method & path (SvelteKit → Go) | Body | Response |
|---|---|---|
| `GET /api/v1/account` → `GET /account` | – | `{id, email, verified, display_name, phone, city, language, experience_level, avatar_url, created}` |
| `PATCH /api/v1/account` → `PATCH /account` | any subset of `display_name, phone, city, language, experience_level` | updated profile |
| `GET /api/v1/account/emergency` → `GET /account/emergency` | – | `{name, phone, relation, medical_notes}` or `404` |
| `PUT /api/v1/account/emergency` → `PUT /account/emergency` | `{name, phone, relation, medical_notes?}` | saved object; `409 {"error":"consent_required"}` if `medical_notes` non-empty without `emergency_data` consent |
| `GET /api/v1/account/consents` → `GET /account/consents` | – | `[{document, version, accepted_at}]` |
| `POST /api/v1/account/consents` → `POST /account/consents` | `{document, version}` | created consent |
| `GET /api/v1/account/export` → `GET /account/export` | – | `application/zip`: `profile.json`, `emergency.json`, `consents.json`, `trails.json`, `gpx/*.gpx` |
| `POST /api/v1/account/delete` → `POST /account/delete` | `{password}` | `202`; account and all owned records removed |
| `GET /api/v1/legal/{doc}` → `GET /legal/{doc}` (public) | – | `{document, version, title, body_md}` |

`experience_level` ∈ `beginner | intermediate | advanced`. `language` ∈ `ro | en`.

## File ownership (no two streams touch the same file)

| Stream | Owns |
|---|---|
| S1 | `db/migrations/1792500000_accounts_profile_consents.go` + its test |
| S2 | `db/routes/account.go`, `db/routes/legal.go`, their tests, `db/main.go` (route registration only), `db/routes/nodeinfo.go` |
| S3 | `web/src/routes/api/v1/account/**`, `web/src/routes/api/v1/legal/**`, `web/src/routes/register/**`, `web/src/routes/privacy/**`, `web/src/routes/terms/**`, `web/src/routes/settings/account/**`, `web/src/lib/components/footer.svelte`, `web/src/routes/settings/+layout.svelte`, `web/src/routes/settings/plugins/+page.svelte` |
| S4 | `app/lib/provider/router_provider.dart`, `app/lib/routes/welcome_screen.dart`, `app/lib/routes/server_selection_screen.dart`, `app/lib/provider/welcome/**`, `app/lib/components/welcome/**`, `app/lib/util/server_url.dart`, `app/lib/util/account_gate.dart` (implementation), `app/lib/main.dart` |
| S5 | `app/lib/services/account_api.dart`, `app/lib/provider/account_provider.dart`, `app/lib/routes/register_screen.dart`, `app/lib/routes/settings_account_screen.dart`, new `app/lib/routes/account_profile_screen.dart`, `app/lib/routes/emergency_contact_screen.dart`, `app/lib/routes/consent_screen.dart`, `app/lib/routes/legal_document_screen.dart`, `app/lib/provider/auth_provider.dart` |
| S6 | `app/lib/services/guest_upload_service.dart`, the widgets that host like / comment / review / follow / add-to-list / publish actions (find them with grep; any file NOT owned by S4 or S5), `app/lib/routes/trail_create_screen.dart`, `app/lib/components/navigation/group_sheet.dart` (create-group path only). The signed-out Profile tab belongs to S4. |

Routes for new S5 screens are registered by S4 in `router_provider.dart` using the paths in Step 0.

---

### Step 0 (serial, the orchestrator does it before starting the subagents)

**Files:** `app/lib/i18n/app_en.arb`, `app/lib/i18n/app_ro.arb` (+ gen-l10n output), `app/lib/util/app_config.dart`, `app/lib/util/account_gate.dart`, `app/lib/util/account_routes.dart`

- [ ] **0.1 Record baselines:** `cd db && go test ./... 2>&1 | tail -3`; `cd web && npx vitest run 2>&1 | tail -3`; `cd app && flutter test test/routes test/components test/util test/provider 2>&1 | tail -1`.
- [ ] **0.2 Config constant** `app/lib/util/app_config.dart`:

```dart
/// The only server this app talks to.
const String kDefaultServerUrl = 'https://trasee.skillfy.ro';
const String kServerDisplayName = 'Trasee România';
```

- [ ] **0.3 Route paths** `app/lib/util/account_routes.dart`:

```dart
abstract final class AccountRoutes {
  static const welcome = '/welcome';
  static const login = '/login';
  static const register = '/register';
  static const consent = '/account/consent';
  static const profile = '/account/profile';
  static const emergency = '/account/emergency';
  static const legal = '/legal'; // + '/:doc' (privacy | terms)
}
```

- [ ] **0.4 Account gate stub** `app/lib/util/account_gate.dart` (S4 replaces the body, signature is fixed):

```dart
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Why the user is asked to sign in; picks the explanation text.
enum AccountReason { publish, comment, like, review, follow, createGroup, profile }

/// Returns true when the user is signed in (immediately) or signs in / creates
/// an account from the prompt; false when they dismiss it.
Future<bool> requireAccount(
  BuildContext context,
  WidgetRef ref,
  AccountReason reason,
) async {
  throw UnimplementedError('S4 implements requireAccount');
}
```

- [ ] **0.5 All new strings** (EN in `app_en.arb` with `@` descriptions, RO in `app_ro.arb`), then `flutter gen-l10n`:

| key | en | ro |
|---|---|---|
| `welcome_continue_guest` | Continue without an account | Continuă fără cont |
| `welcome_sign_in` | Sign in | Intră în cont |
| `welcome_create_account` | Create account | Creează cont |
| `welcome_tagline` | Trails, navigation and SOS for Romania's mountains | Trasee, navigare și SOS pentru munții din România |
| `account_needed_title` | You need an account | Ai nevoie de un cont |
| `account_needed_publish` | Create an account to publish your hike. | Creează un cont ca să-ți publici tura. |
| `account_needed_comment` | Create an account to leave a comment. | Creează un cont ca să lași un comentariu. |
| `account_needed_like` | Create an account to save favourites everywhere. | Creează un cont ca să-ți păstrezi favoritele peste tot. |
| `account_needed_review` | Create an account to rate this trail. | Creează un cont ca să dai o notă traseului. |
| `account_needed_follow` | Create an account to follow other hikers. | Creează un cont ca să urmărești alți drumeți. |
| `account_needed_group` | Create an account to start a group. | Creează un cont ca să pornești un grup. |
| `account_needed_profile` | Create an account to see your hikes and stats. | Creează un cont ca să-ți vezi turele și statisticile. |
| `account_not_now` | Not now | Nu acum |
| `register_title` | Create account | Creează cont |
| `register_display_name` | Name | Nume |
| `register_email` | Email | Email |
| `register_password` | Password | Parolă |
| `register_password_hint` | At least 8 characters | Minimum 8 caractere |
| `register_accept_terms` | I agree to the Terms | Sunt de acord cu Termenii |
| `register_accept_privacy` | I have read the Privacy policy | Am citit Politica de confidențialitate |
| `register_submit` | Create account | Creează cont |
| `register_check_email` | Check your email to confirm the account. | Verifică emailul ca să confirmi contul. |
| `consent_updated_title` | Our policies changed | Politicile noastre s-au schimbat |
| `consent_accept` | I agree | Sunt de acord |
| `legal_privacy` | Privacy policy | Politica de confidențialitate |
| `legal_terms` | Terms | Termeni |
| `legal_draft_notice` | This text is still being written. | Textul politicii este în lucru. |
| `profile_title` | Your profile | Profilul tău |
| `profile_phone` | Phone | Telefon |
| `profile_city` | City | Oraș |
| `profile_language` | Language | Limbă |
| `profile_experience` | Hiking experience | Experiență pe munte |
| `experience_beginner` | Beginner | Începător |
| `experience_intermediate` | Intermediate | Mediu |
| `experience_advanced` | Advanced | Avansat |
| `emergency_title` | Emergency contact | Contact de urgență |
| `emergency_name` | Contact name | Numele persoanei |
| `emergency_phone` | Contact phone | Telefonul persoanei |
| `emergency_relation` | Relation | Relație |
| `emergency_medical` | Medical notes (optional) | Informații medicale (opțional) |
| `emergency_medical_consent` | I agree that these notes are stored and shown to rescuers in an SOS. | Sunt de acord ca aceste informații să fie păstrate și arătate salvatorilor într-un SOS. |
| `account_export` | Download my data | Descarcă datele mele |
| `account_delete` | Delete account | Șterge contul |
| `account_delete_confirm` | This deletes your account, hikes and photos for good. Enter your password to confirm. | Contul, turele și pozele tale se șterg definitiv. Scrie parola ca să confirmi. |
| `guest_upload_title` | Save your hikes to your account? | Salvezi turele în cont? |
| `guest_upload_body` | You recorded {count} hikes without an account. | Ai înregistrat {count} ture fără cont. |
| `guest_upload_yes` | Save them | Salvează-le |
| `guest_upload_later` | Later | Mai târziu |

`guest_upload_body` has placeholder `count` (int).

- [ ] **0.6** `flutter analyze` 0 issues. Do not commit. Only now start the six subagents.

---

### S1 — Database schema (PocketBase migration)

**Files:** Create `db/migrations/1792500000_accounts_profile_consents.go`, `db/migrations/accounts_profile_consents_test.go` (follow existing migration tests, e.g. `migrations_env_rail_test.go`, and `real_schema_test_util_test.go`).

- [ ] Add to `users`: `phone` (text, max 32), `city` (text, max 80), `language` (select `ro|en`, default empty), `experience_level` (select `beginner|intermediate|advanced`). Keep existing fields.
- [ ] New collection `emergency_contacts`: `user` (relation → users, required, unique index), `name` (text, required, max 80), `phone` (text, required, max 32), `relation` (text, max 40), `medical_notes` (text, max 1000). Rules: list/view/update/delete `user = @request.auth.id`; create `@request.auth.id != "" && user = @request.auth.id`.
- [ ] New collection `consents`: `user` (relation → users, required), `document` (select `privacy|terms|emergency_data`, required), `version` (text, required, max 32), `accepted_at` (autodate on create). Rules: list/view `user = @request.auth.id`; create `@request.auth.id != "" && user = @request.auth.id`; update/delete: none (admin only).
- [ ] New collection `legal_documents`: `document` (select `privacy|terms`, unique), `version` (text), `title` (text), `body_md` (editor/text). Rules: list/view public; write admin only. Seed two rows: `privacy` and `terms`, version `0.1-draft`, body `Textul politicii este în lucru.`
- [ ] Cascade: deleting a user deletes their `emergency_contacts` and `consents` (relation `cascadeDelete: true`).
- [ ] Down migration removes all of the above.
- [ ] Test: migration applies on the real schema fixture; rules reject another user's read of `emergency_contacts`; seed rows exist.

### S2 — Server routes (Go)

**Files:** Create `db/routes/account.go`, `db/routes/legal.go`, `db/routes/account_test.go`, `db/routes/legal_test.go`; modify `db/main.go` (registration lines next to `/user/email`), `db/routes/nodeinfo.go` (homepage → `https://trasee.skillfy.ro`). Use collection/field names from S1 exactly.

- [ ] Implement every `/account/*` and `/legal/{doc}` route of the shared contract. All `/account/*` require auth (`e.Auth != nil`, else 401).
- [ ] `PUT /account/emergency`: upsert by user; if `medical_notes` non-empty and the user has no `emergency_data` consent → 409 `{"error":"consent_required"}`.
- [ ] `POST /account/consents`: `document` must be one of the three, `version` must equal the current `legal_documents.version` for privacy/terms (any non-empty for `emergency_data`).
- [ ] `GET /account/export`: zip with `profile.json`, `emergency.json`, `consents.json`, `trails.json` (all trails authored by the user's actor) and `gpx/<trail-id>.gpx` (the stored GPX files). Stream it; set `Content-Disposition: attachment; filename="trasee-romania-date.zip"`.
- [ ] `POST /account/delete`: verify password (`record.ValidatePassword`); delete user's trails (and their files), lists, comments, activities, emergency contact, consents, then the user and its actor, in one transaction where PocketBase allows; return 202. Rate-limit to 5 attempts / 15 min per user.
- [ ] Also: on login (existing `/auth/token` flow or a `OnRecordAuthRequest` hook for `users`) add response header `X-Consent-Required: privacy,terms` when the user's latest consent version is older than `legal_documents.version` (S5 reads it).
- [ ] `db/main.go:48` message: replace the wanderer.to URL with a neutral hint (`see deploy/README`).
- [ ] Tests (Go, use the existing test app helpers): 401 without auth; profile get/patch; emergency 409 without consent and 200 with it; consent version check; export zip contains the five entries for a user with one trail; delete with wrong password 403, right password 202 and records gone; legal returns seeded doc.

### S3 — Web (SvelteKit)

**Files:** see ownership table.

- [ ] Proxy routes `web/src/routes/api/v1/account/+server.ts` (GET, PATCH), `account/emergency/+server.ts` (GET, PUT), `account/consents/+server.ts` (GET, POST), `account/export/+server.ts` (GET, streams zip), `account/delete/+server.ts` (POST), `legal/[doc]/+server.ts` (GET, public). Follow the proxy pattern of `web/src/routes/api/v1/user/+server.ts` (pass the user's token, forward status/body). Vitest for each: forwards auth, maps 401/409.
- [ ] `/register`: add the two required consent checkboxes linking to `/terms` and `/privacy`; on success POST both consents with the current versions from `/api/v1/legal/*`.
- [ ] `/privacy`, `/terms`: render `body_md` from `/api/v1/legal/{doc}`, show version and `Textul politicii este în lucru.` banner while version ends with `-draft`.
- [ ] `/settings/account`: sections Profile (phone, city, language, experience), Emergency contact (+ medical notes only after ticking the emergency-data consent, which POSTs the consent), Download my data, Delete account (password confirm dialog).
- [ ] Remove wanderer.to: `footer.svelte` links → `/privacy`, `/terms`, contact `mailto:` placeholder `[CONTACT_EMAIL]`; `settings/+layout.svelte:31` and `settings/plugins/+page.svelte` docs links → remove or point to `/help` if it exists, else remove the link. `web/src/lib/util/gpx_segment_util.ts` namespace: keep reading the old `https://wanderer.to/xmlns/gpx/1` and also accept `https://trasee.skillfy.ro/xmlns/gpx/1`; write the new one.
- [ ] `cd web && npx vitest run` — no new failures vs baseline; `npm run check` if present.

### S4 — App: fixed server, welcome, guest mode, account gate

**Files:** see ownership table.

- [ ] Remove server selection: delete the wanderer.to `servers.json` fetch (`server_selection_provider.dart`), the server picker UI (`server_selection_screen.dart`, `components/welcome/server_selctor.dart`, `server_compatibility_alert.dart` if only used there) and point everything at `kDefaultServerUrl`. Existing installs that saved another server keep working only if it equals `kDefaultServerUrl`; otherwise reset to it.
- [ ] `app/lib/util/server_url.dart` doc comment: drop the wanderer.to example.
- [ ] Welcome screen (first launch only, remembered in local settings): logo, `welcome_tagline`, buttons `welcome_continue_guest` (primary), `welcome_sign_in`, `welcome_create_account`; no server card.
- [ ] Router: signed-out users are NOT redirected to `/welcome` after the first launch. Keep the splash hold logic. Register S5 routes: `AccountRoutes.register`, `.consent`, `.profile`, `.emergency`, `'${AccountRoutes.legal}/:doc'`. Profile tab when signed out shows a guest card with `account_needed_profile` + sign-in/create buttons instead of redirecting.
- [ ] Implement `requireAccount` (keep the exact signature): signed in → true; else modal bottom sheet with `account_needed_title`, the reason text, buttons Create account / Sign in / `account_not_now`; resolves true only after a successful sign-in.
- [ ] GPX namespace in `app/lib/util/gpx/route_anchor_marks.dart`: read both old and new namespace, write `https://trasee.skillfy.ro/xmlns/gpx/1`.
- [ ] Tests: router test that a signed-out user lands on the map (not `/welcome`) on second launch; widget test for `requireAccount` sheet (signed out shows sheet, `account_not_now` returns false); update tests that referenced server selection.

### S5 — App: account screens and API client

**Files:** see ownership table.

- [ ] `account_api.dart`: Dio client for every contract route (base `kDefaultServerUrl`, existing auth interceptor). Models with `fromJson/toJson` for profile, emergency, consent, legal doc.
- [ ] `account_provider.dart`: Riverpod providers for profile, emergency contact, consents, legal docs.
- [ ] `register_screen.dart`: name, email, password (min 8), two required consent checkboxes (links open `legal_document_screen`); after `auth_provider.register` succeeds POST both consents; show `register_check_email`.
- [ ] `consent_screen.dart`: shown after login when the server sent `X-Consent-Required` (read it in `auth_provider.dart` sign-in path); lists the changed documents with links and `consent_accept`.
- [ ] `account_profile_screen.dart`, `emergency_contact_screen.dart` (medical notes field enabled only after the `emergency_medical_consent` checkbox, which POSTs `emergency_data` consent), `legal_document_screen.dart` (markdown + draft notice).
- [ ] `settings_account_screen.dart`: entries Profile, Emergency contact, Privacy policy, Terms, Download my data (save zip via share sheet), Delete account (password dialog, then sign out and go to map as guest).
- [ ] Remove any OAuth button wording that mentions wanderer; keep OAuth providers the server returns.
- [ ] Tests: API client with a mocked Dio adapter (each route, 401, 409); register screen blocks submit until both boxes ticked; emergency screen disables medical notes until consent.

### S6 — App: guest features and guest-to-account upload

**Files:** see ownership table.

- [ ] Audit every action that currently assumes a signed-in user (grep `authProvider` reads that `!`-unwrap the user or early-return) in trail detail, comments, likes, list add, follow, group create, trail create/publish. Skip the Profile tab (S4) and settings/account screens (S5). Replace hard failures/redirects with `await requireAccount(context, ref, AccountReason.x)`.
- [ ] Guest recording: recording and saving a hike works signed out; the trail is stored locally (existing local trail store / ObjectBox) with `owner = null` and is listed in Salvate/Bibliotecă.
- [ ] `guest_upload_service.dart`: after a successful sign-in or registration, if local guest trails exist, show `guest_upload_title`/`guest_upload_body(count)` with `guest_upload_yes` / `guest_upload_later`; on yes upload them through the existing trail upload path and mark them synced.
- [ ] Group sheet: joining a group with a code works as guest using a typed name; creating a group calls `requireAccount(... createGroup)`.
- [ ] Tests: signed-out like/comment triggers the gate (mock gate); guest upload service uploads N local trails and marks them synced (fake repository); recording save as guest stores locally.

---

## Integration (orchestrator, after all six subagents finish)

1. Check that no stream edited a file it does not own: `git status --short` and compare with the File ownership table; report any violation.
2. Full runs, compared with the Step 0.1 baselines: `cd db && go test ./...`, `cd web && npx vitest run`, `cd app && flutter analyze && flutter test test/routes test/components test/util test/provider`. Fix only breakages caused by combining the streams.
3. (Claude Code, after the run) Simulator: fresh install → welcome → "Continuă fără cont" → map loads, open trail, navigate, record and save a hike, tap like → account sheet; create account → consent boxes → guest upload prompt; settings → profile, emergency (medical locked until consent), export, delete.
4. `grep -rn "wanderer\.to" app/lib web/src db --include=*.dart --include=*.ts --include=*.svelte --include=*.go` → only comments / the old GPX namespace reader.
5. Deploy notes: run the S1 migration on the server, set SMTP for confirmation emails (PocketBase settings), redeploy web + db.
