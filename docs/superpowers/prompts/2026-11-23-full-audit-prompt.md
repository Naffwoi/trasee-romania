# Prompt: full independent audit of Wanderer RO (for an external integrator)

> Copy everything below the line into the other tool. It is self-contained. Do **not** paste our own audit (`docs/superpowers/plans/2026-11-23-wave-g-audit-simplify.md`) into it — we want an independent read; compare the two afterwards.

---

You are a senior staff engineer doing an **independent, read-only audit** of a production monorepo. You will not edit, format, commit, push, deploy or run migrations. You may read any file, run `git log/diff/status`, run static analysis and the existing test suites locally, and write your report to one new file. If a command could change state (network writes, `pod install`, `flutter pub upgrade`, docker, anything hitting the production server `trasee.skillfy.ro`), do not run it.

## 1. What the product is

Wanderer RO is a fork of the open-source hiking app *wanderer* (AGPL-3.0), adapted for the Romanian mountains. Hikers use it to find trails, navigate offline, record tracks, hike in live groups and call for help (SOS) — often with no mobile signal, low battery, cold hands and gloves. **A failure here can hurt someone**: navigation, offline maps, group position, SOS (internet, SMS fallback, Bluetooth relay between phones) and Salvamont (mountain rescue) contact are life-safety paths. Judge everything with that weight.

The owner is non-technical in UX terms and wants the app "dead simple": plain Romanian words, one main action per screen, icon-only round buttons, no jargon, minimal SOS with pinned coordinates. All user text must live in `.arb` files (app) or the web i18n files, not inline.

## 2. Repository map

Repo root: the current directory. Branch `feat/accounts` (main branch is `main`). There may be large uncommitted work in the tree — audit the working tree as it is, and note in the report which findings sit in uncommitted files (`git status`).

| Path | What | Stack |
|---|---|---|
| `app/` | Mobile app (iOS + Android), ~165k lines in `app/lib` | Flutter, Riverpod (+generator), `maplibre 0.3.7`, ObjectBox, geolocator, tracelet, flutter_local_notifications, Freezed; native plugins in `app/android/.../MountainMotionPlugin.kt`, `MainActivity.kt`, `app/ios/Runner/MountainMotionPlugin.swift`, `AppDelegate.swift` |
| `web/` | Website + web navigation, ~130k lines in `web/src` | SvelteKit (Svelte 5 runes), TypeScript, MapLibre GL, Chart.js, TipTap, Vitest, Playwright |
| `db/` | Backend, ~150k lines | Go, PocketBase v0.38 (routes, hooks, services/live in-memory store, SSE hub, Web Push/VAPID, federation/ActivityPub, importer, migrations) |
| `scripts/` | Data pipelines | Python: OSM trail/peak extraction, cell towers, DEM elevation, Salvamont directory, Wikimedia photo enrichment, PocketBase import |
| `contracts/`, `fixtures/` | Shared API error envelopes, GPX corpus | JSON |
| `deploy/`, `docker-compose.yml`, `Makefile`, `.github/workflows/` | Build and CI | |
| `docs/` | Astro docs site; `docs/superpowers/plans/` holds past implementation plans (read the most recent 3–4 to understand intent and recent changes, but do not trust their claims — verify in code) |
| `graphify-out/GRAPH_REPORT.md` | A generated knowledge-graph summary (god nodes, communities). Useful orientation, may be stale. |

Production: backend runs on a small Linux laptop behind an nginx VPS proxy. Assume limited CPU/RAM, one instance, no horizontal scaling.

Key domain areas to locate yourself:
- Navigation: `app/lib/routes/navigation_screen.dart`, `app/lib/services/navigation/`, `app/lib/util/navigation/` (GPS fix pipeline, Kalman/step filter, plausibility gate, off-trail router with grid A*, alternate-route detector, trail switch, maneuver synthesizer, ETA); web mirror in `web/src/lib/navigation/` and `web/src/routes/map/trail/[handle]/[id]/navigate/+page.svelte`.
- SOS & safety: `app/lib/services/sos/`, `app/lib/services/ble/` (SOS crypto + outbox + BLE relay), `app/lib/components/navigation/sos_*`, `app/lib/routes/incoming_sos_screen.dart`, `db/routes/trail_live*.go`, `db/services/live/`, web `web/src/lib/live/`, `web/src/lib/emergency/`.
- Groups (live position sharing): `app/lib/provider/group_session_provider.dart`, `app/lib/services/group_session_store.dart`, `db/routes/trail_live_groups.go`.
- Offline: tile proxy server, map style JSON, offline archives (`resumable_archive_downloader.dart`), local trail store (`app/lib/store/local_trail_store.dart`), upload outbox and sync drain.
- Accounts/auth: `app/lib/provider/auth_provider.dart`, `account_scope_invalidation.dart`, `web/src/hooks.server.ts`, `db/routes/account*.go`, device sessions.

## 3. How to work

1. **Orient (do not skip).** Read `README.md`, `CONTRIBUTING.md`, `Makefile`, CI workflows, `app/pubspec.yaml`, `web/package.json`, `db/go.mod`, `GRAPH_REPORT.md`, and the last 3–4 plans in `docs/superpowers/plans/`. Run `git log --oneline -30`. Produce a one-page mental model before auditing.
2. **Measure.** Collect facts with commands, not impressions: file sizes (`wc -l`, top 30 per package), test counts per package, `flutter analyze`, `dart run custom_lint` if configured, `npm run check`/`svelte-check`, `go vet ./...`, `staticcheck` if available, `go test -race ./...` on `db/services/live` and `db/routes` (local only), `flutter test` and `npx vitest run` if they finish in reasonable time. Record what you ran, what passed, what failed, and what you could not run and why.
3. **Audit by dimension** (section 4). Split the work among parallel sub-agents if your tool supports it — one per package × dimension group is a good split — but every finding in the final report must be re-verified by reading the code at the cited line. Drop anything you cannot verify or mark it clearly as unverified.
4. **Trace the critical flows end-to-end** (section 5), across app → backend → web, rather than file by file.
5. **Brainstorm** (section 6) after you understand the code.
6. **Write the report** (section 7).

## 4. Audit dimensions

For every dimension: concrete file:line, what is wrong, the concrete cost or failure scenario, the fix, effort (S/M/L), confidence (verified / likely / speculative).

### 4.1 Correctness and life-safety
- SOS: can an SOS be lost, duplicated, delayed or blocked? Check retries, outbox persistence across app kill/reboot, rate limits (is a failed attempt counted against the user?), transaction boundaries, offline → online handover, SMS fallback, BLE relay dedupe and expiry, notification/full-screen intent on both OSes, lock-screen behaviour, behaviour when the app is backgrounded or killed.
- Navigation: GPS jumps when standing still, holes in recorded tracks, wrong off-trail alerts, wrong "switch route" offers, rescue route quality, behaviour at track start/end and on loops/out-and-back trails, wrong ETA, unit handling, time zones.
- Groups: membership survives restarts, network loss, server restarts; member position freshness; stale members; group expiry.
- Data integrity: local trail store and sync (conflicts, partial uploads, account switching, guest → account migration, orphan photo sweep), ObjectBox schema evolution, PocketBase migrations.
- Concurrency: Go maps and mutexes in `services/live`, lock ordering, goroutine leaks, SSE subscriber lifecycle; Dart async races (setState after dispose, unawaited futures, listeners never removed); Svelte effect loops.

### 4.2 Security and privacy
- AuthN/AuthZ on every backend route (who can read/write a group, an SOS, a trail, a live position?), device tokens, internal proxy secret, CSRF on web, cookie flags.
- SSRF (any server-side fetch of a client-supplied URL, including Web Push endpoints), request body size limits, rate limiting, input validation, filter-string injection in PocketBase/Meilisearch queries, path traversal in file uploads.
- Location privacy: who can see live positions, how long they are stored, logs containing coordinates or tokens, EXIF stripping on photos, crash logs content.
- Secrets in the repo or in the app bundle; certificate handling (user CA trust on Android).
- SOS crypto: algorithm choice, nonce reuse, key handling, replay protection.
- Server-side rendering leaks (module-level stores shared across requests in SvelteKit).

### 4.3 Reliability and resilience (field conditions)
- No signal / flaky signal, airplane mode, captive portals, slow 2G.
- Low battery, battery saver, Android Doze/OEM killers (Samsung, Motorola), iOS background limits; is the foreground service correctly declared?
- Low storage, corrupted local files (is there quarantine?), crash loops (is there a guard?), app updates mid-hike, OS permission revoked mid-hike, Bluetooth off, location set to "approximate".
- Server down or slow: timeouts, backoff, user-visible state, no infinite spinners.
- Clock skew between phones and server.

### 4.4 Efficiency (battery, CPU, memory, network)
- Per-GPS-fix work: anything O(track length) or O(members × track) per fix; work done several times per fix; rebuild storms.
- UI-isolate blocking (grid A*, big JSON decode, file I/O) — especially during SOS.
- Startup: everything before the first frame; sequential awaits that could be parallel.
- Map: style JSON re-parsed, sources/layers re-added instead of `setData`, per-frame handlers.
- Memory: unbounded lists (breadcrumbs, caches, in-memory server stores without TTL), closures capturing large scopes.
- Network: N+1 queries, sequential independent requests, missing caching, polling where SSE exists, payload sizes.
- Backend hot paths: heartbeats, nearby counts, leaderboard, hazards; DB indexes for every filter used in a hot route.
- Bundle size (web) and app size; heavy imports used only for types.

### 4.5 Simplicity and maintainability (the /simplify rubric)
- **Reuse:** logic re-implemented instead of calling an existing helper (geo math, formatting, atomic file writes, error handling, locale resolution, network-failure classification). Name the helper to use.
- **Simplification:** god files/classes (list the 15 largest and propose concrete split seams), redundant or derivable state, copy-paste with small variations, deep nesting, nested ternaries, dead code, unused files/dependencies.
- **Altitude:** symptom patches layered on shared infrastructure; the same field bug patched separately in app, web and backend; special cases that hint the mechanism is wrong.
- **Layering:** providers/services importing UI components, utilities returning localized strings, screens doing persistence.
- **Cross-language drift:** logic duplicated in Dart, TypeScript and Go (and Python) without shared fixtures or test vectors.

### 4.6 UX and accessibility (code-level)
- Hardcoded Romanian or English strings outside `.arb`/i18n; `isRo ? … : …` branches; what non-Romanian/non-English users actually see (16 locales are shipped).
- Glove-friendly tap targets, contrast in sunlight, dark mode, screen reader labels on icon-only buttons, text scaling.
- Overlapping floating controls, more than one primary action per screen, jargon in labels.
- Error and empty states written as a hiker would understand them.

### 4.7 Tests, CI and tooling
- What critical flows have no tests? Which tests assert hand-written numbers that would not catch drift between the Dart and TS ports?
- Which test suites never run in CI (check Python script tests, contract tests)?
- Generated files policy (`*.freezed.dart`, `*.g.dart`, `app_localizations*.dart`): tracked? regenerated and checked in CI?
- Dependency health: outdated or abandoned packages, duplicates, unused deps, unpinned versions (`any`), licence compatibility with AGPL-3.0.
- Repo hygiene: large binaries in git, `.gitignore` gaps.

### 4.8 Operations
- Logging and observability on the backend (can the owner reconstruct what happened during a field test?), crash reporting on the app, log retention and PII.
- Backups of PocketBase data, migration safety, deploy process, rollback.
- Cron/GC jobs: what runs, how often, cost, failure handling.

## 5. Critical flows to trace end-to-end

For each: draw the sequence (component → component), list every failure point and what the user sees, and say whether a test covers it.

1. Cold start with no network, previously downloaded offline area, start navigation on a downloaded trail.
2. Hiker leaves the trail → off-trail alert → rescue/rejoin route → returns to trail; and takes another path to the same place → "switch route".
3. Hiker presses SOS with (a) internet, (b) no internet but SMS, (c) nothing but another phone nearby via Bluetooth. Follow the message to the receiving phone's screen and to the backend, including the push to subscribed devices.
4. Three phones in a group; one loses signal for 20 minutes, one restarts the app, the server restarts.
5. Record a hike offline for 6 hours → regain signal → upload with photos → account switch before upload finishes.
6. Web user opens a trail page (SSR) and starts web navigation.

## 6. Brainstorming (required, after the audit)

Think freely but stay concrete and tied to this codebase. For each idea: what, why (which finding or risk it addresses), expected gain, cost, risk, and a first small step.

- **Efficiency:** the 10 biggest wins for battery, startup time, server CPU on a laptop, and data usage. Estimate order of magnitude where you can.
- **Problem prevention:** guards that would have prevented the classes of bugs you found — shared golden fixtures/test vectors across Dart/TS/Go (SOS crypto, off-trail router, ETA, maneuvers, geo distance, thresholds), field-replay tests from real recorded tracks in CI, lint rules (e.g. forbid `6371` outside the geo module, forbid inline Romanian literals), CI caps on untranslated strings, generated-file diff checks, race detector in CI, contract tests on every API the app uses.
- **Architecture:** where one source of truth would remove whole bug classes (one active-route object, one geo kernel per language, one persistence helper, one locale resolver, one data pipeline for Salvamont/cell towers with generated app/web copies).
- **Field-test readiness:** a checklist and tooling the owner can use before and after a real hike (what to log, how to pull logs from the phones and the server, how to replay them).
- **Failure-mode pre-mortem:** "It is six months from now and a hiker could not get help because of this app. Write the 10 most likely reasons." Rank by likelihood × severity and map each to a prevention.
- **Things to delete:** features, code paths or dependencies whose cost exceeds their value.

## 7. Report format

Write a single Markdown file at `docs/superpowers/audits/2026-11-23-external-audit.md` (create the folder). Structure:

1. **Executive summary** (≤ 15 lines): overall health, the 5 things to fix this week, the 5 biggest structural risks.
2. **What I ran**: commands, results, what could not run.
3. **Findings table** sorted by severity, then value. Columns: ID, severity (critical / high / medium / low), dimension, file:line, problem, failure scenario or cost, fix, effort (S/M/L), confidence (verified / likely / speculative), in uncommitted file (yes/no). Aim for depth over count: 40–80 well-verified findings is better than 200 shallow ones.
4. **Critical flow traces** (section 5), one subsection per flow.
5. **Largest files and split proposals** (top 15).
6. **Duplication map**: concept → every implementation (file:line) → proposed single home.
7. **Brainstorming** (section 6).
8. **Proposed work plan**: waves ordered by risk reduction, each with independent streams that touch disjoint files so they can run in parallel, and the tests each stream must add first.
9. **Open questions for the owner** (product decisions you must not make yourself).

Rules for the report: plain language; every claim tied to a file:line or a command output; no invented numbers; say "not verified" when you are not sure; do not pad. Write the report in English; the owner will translate what he needs.
