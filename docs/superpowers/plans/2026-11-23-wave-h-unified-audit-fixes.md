# Wave H — Real issues from both 2026-11-23 audits — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans. Steps use checkbox (`- [ ]`) syntax. **Tests first** for every behaviour change: write the test, see it fail for the reason the step predicts, then fix.
>
> **Owner's instruction to the orchestrator (verbatim):**
> „Rulează cu swarm. Setează subagenții în funcție de gravitatea fiecărui task și jonglează între hydrogen, neon și carbon sau claude în funcție de complexitate. Dacă simți nevoia să te abați de la plan, fă-o, dar anunță-mă la final ce ai schimbat și de ce.”
>
> **Execution in this repo:** Antigravity orchestrates as a swarm; Claude Code verifies afterwards. Pick each subagent's model from the **Task triage** table below (severity × complexity). **Phase 1** = streams H1–H6, run **in parallel**; inside a stream, tasks that touch different files may also run in parallel. Each subagent edits the files in its Ownership row (and, for shared files, the functions named). **Phase 2** starts only after Phase 1 is integrated and verified.
>
> **Deviations are allowed** (a better fix, a task found unnecessary, a file outside the Ownership row that must change, a plan error). Rules: never let two subagents edit the same file at the same time; keep tests-first; and at the end write a **„Deviations”** section at the bottom of this file listing each change: task ID, what you did instead, why, files touched. Also list tasks skipped and tests that fail.
>
> **Hard limits (no deviation):** nobody commits, pushes, deploys, runs `pod install`, touches `app/ios/Podfile.lock`, or sends an SOS to `trasee.skillfy.ro`.
>
> **Precondition:** Wave F (uncommitted on `feat/accounts`) is verified and committed first. Line numbers below were read on the Wave F working tree on 2026-11-23; re-read each file before editing. The Bluetooth power prompt plan (`2026-11-23-bluetooth-power-prompt.md`) is separate and may run before or after this wave, but not at the same time as H3/H4 (it edits `request_start_permissions.dart`, `ble_mesh_engine.dart` and the `.arb` files).

**Goal:** Fix the issues that are real after checking both audits against the code: the ones that can make an SOS silently fail or stop, leave navigation half torn down, lose a hiker's photos, mislead about 112 signal, or expose the website to stored XSS / SSRF. Then add the guards that stop these classes of bugs from coming back.

**Sources (read when a task says "see"):**
- `docs/superpowers/plans/2026-11-23-wave-g-audit-simplify.md` — our audit (IDs S*, P*, R*, X*, C*).
- `docs/superpowers/audits/2026-11-23-external-audit.md` — external audit (IDs F-NN). Its severities are inflated; use the severities in this plan.
- `docs/superpowers/audits/2026-11-23-external-audit-verification.md` — per-finding check of the external audit, with what it got wrong.

**Order of authority:** this file → Wave G file → external audit. Where they differ, this file wins (several external claims were wrong or already mitigated; those are excluded here on purpose).

**Not in this wave (explicitly rejected or deferred):** F-03, F-04 (no data leak; hardening only), F-11 (licence: owner decision, see Open questions), F-57, F-59, F-60, F-61, F-64 (claims wrong or unreachable), IP-limiting the SOS route (carrier NAT would block real hikers).

---

## Task triage (pick the subagent model from this)

Severity = harm if it stays broken. Complexity = how hard the change is to get right. **Model tier** is a recommendation: *light* for mechanical, well-specified edits; *mid* for normal code with tests; *strong* for cross-file, concurrency, native or safety-critical logic. Map the tiers to hydrogen / neon / carbon / claude as you judge best (the strongest you have for *strong*), and escalate a task one tier if its first attempt fails its tests twice.

**Estimate** = expected wall-clock for one subagent including tests (rough, agent time, not human time).

| Task | Severity | Complexity | Model tier | Estimate |
|---|---|---|---|---|
| H1.1 Push SSRF | high | M | strong | 40 min |
| H1.2 Zero-copy XSS + migration | high | M | strong | 45 min |
| H1.3 Hazards bbox | medium | S | mid | 25 min |
| H1.4 Body cap | medium | S | light | 15 min |
| H1.5 SOS quota after commit | high | M | strong | 30 min |
| H1.6 Store lock order + push TTL | medium | M | strong | 45 min |
| H2.1 Web SOS failure shown | high | S | mid | 30 min |
| H2.2 SSR trail store | medium | S | mid | 25 min |
| H2.3 Push without fake 0,0 | low | S | light | 10 min |
| H2.4 Web 112 "unknown" | high | M | mid | 35 min |
| H3.1 `ref` in dispose (+ guard test) | high | S | mid | 30 min |
| H3.2 BLE SOS resolved outside nav | high | M | strong | 40 min |
| H3.3 Peer positions vs my matcher | medium | M | strong | 35 min |
| H3.4 SSE silence watchdog | medium | M | strong | 40 min |
| H3.5 Radio backoff success flag | low | S | light | 15 min |
| H4.1 SOS button 56 dp | medium | S | light | 15 min |
| H4.2 One locale rule + `.arb` select | high | M | mid | 45 min |
| H4.3 Approximate location prompt | medium | M | mid | 40 min |
| H5.1 Publish wipes photos | high | S | mid | 25 min |
| H5.2 Startup ids only | low | S | light | 15 min |
| H5.3 Salvamont card no fake terrain | high | M | mid | 30 min |
| H5.4 Scripts fail instead of overwrite | medium | S | light | 25 min |
| H6.1 Restore Dart lints | medium | S | light | 20 min |
| H6.2 CI for scripts / race / app tests | medium | S | light | 20 min |
| Phase 1 integration + verification | — | M | strong | 45 min |

Sum ≈ 12 h of subagent time; with the six streams in parallel the critical path is about **3 h** (H1 ≈ 3 h 20 min is the longest stream; start it first).

## Progress taskbar (keep updated until everything is finished)

The orchestrator keeps this section current: update it **when a task starts, when it ends, and at least every 30 minutes** while anything runs, and at the end. Times are wall-clock, local time. Statuses: `⬜ todo`, `🔄 running`, `✅ done`, `⚠️ done with deviation`, `❌ failed`, `⏭ skipped`.

For every task record: start, end, **actual** duration, the **estimate** from the triage table, the **difference** (actual − estimate, with +/−), and the model used. After each finished task, **recalculate the remaining time**: for each stream, remaining = sum of the estimates of its unfinished tasks × (that stream's actual/estimate ratio so far, or 1.0 if nothing finished yet); total remaining = the largest stream remaining (streams run in parallel) + integration. Show the progress bar as finished estimate-minutes / total estimate-minutes.

```
Wave H — Phase 1            [██████░░░░░░░░░░░░░░] 30 %   updated: 2026-11-2X HH:MM
Elapsed: 1 h 05 min   Remaining (recalculated): ~2 h 10 min   Pace: 1.15× estimate

| Task | Status | Model | Start | End | Actual | Estimate | Diff | Note |
|---|---|---|---|---|---|---|---|---|
| H1.1 | ✅ | carbon | 10:00 | 10:48 | 48 min | 40 min | +8 | redirect test added |
| H1.2 | 🔄 | carbon | 10:48 | — | 17 min so far | 45 min | — | |
| H2.1 | ⬜ | | | | | 30 min | | |
...
| Integration | ⬜ | | | | | 45 min | | |

Per stream remaining: H1 ~1 h 40 · H2 ~55 · H3 ~1 h 20 · H4 ~50 · H5 ~45 · H6 done
```

(The block above is an example of the format; replace it with the real table, one row per task in the triage table, and keep it at the bottom of this file under a heading `## Progress (live)`.)

## Phase 1 — Ownership

| Stream | Area | Files it owns (only these) |
|---|---|---|
| **H1** | Backend security & robustness | `db/services/live/vapid_push.go`, `db/routes/trail_live.go` (**only** `PushSubscribe`, `PushUnsubscribe`, `CreateSos`), `db/routes/trail_live_public.go`, `db/routes/trail_env.go`, `db/routes/public_files_and_regions.go`, `db/services/live/memory_store.go`, one new migration in `db/migrations/`, their `_test.go` files |
| **H2** | Web SOS, SSR, web 112 signal | `web/src/routes/map/trail/[handle]/[id]/navigate/+page.svelte` (**only** `handleTriggerSos`-area code at ~1440-1481 and `handleResolveMySos`), `web/src/lib/components/navigation/sos_modal_and_banner.svelte`, `web/src/lib/live/live_client.ts` (**only** `ensurePushSubscription`), `web/src/lib/stores/trail_store.ts`, `web/src/lib/emergency/gsm_viewshed.ts` and the components that render its status, web i18n files for new strings, their tests |
| **H3** | App: navigation teardown, BLE SOS outside navigation, group sync | `app/lib/routes/navigation_screen.dart` (**only** `initState` field caching and `dispose`), `app/lib/routes/profile_trail_map_screen.dart` (**only** `dispose`), `app/lib/services/sos/incoming_sos_bus.dart`, `app/lib/services/trail_live_service.dart` (**only** the SOS-resolve path ~`:228` and `:474`), `app/lib/services/navigation/nav_live_sync_controller.dart`, their tests |
| **H4** | App: SOS reachability, language, location accuracy | `app/lib/routes/map_screen.dart` (**only** the SOS button ~`:1520`), `app/lib/services/sos/sos_flow.dart`, `app/lib/components/navigation/my_sos_overlay.dart`, `app/lib/provider/group_session_provider.dart` (**only** the locale lines `:101`, `:627-628`), `app/lib/services/local_notifications_bootstrap.dart` (locale only), `app/lib/routes/trail_detail_screen.dart` (locale only, ~`:213`), `app/lib/actions/launch_navigation.dart`, new `app/lib/util/app_locale.dart`, `app/lib/i18n/app_en.arb`, `app/lib/i18n/app_ro.arb` (+ regenerated `app_localizations*.dart`), their tests |
| **H5** | App data & offline 112 card; data scripts | `app/lib/provider/trail/tour_publish_provider.dart`, `app/lib/main.dart` (**only** the `unsyncedLocalIds` call ~`:490`), `app/lib/store/local_trail_store.dart` (**only** `unsyncedLocalIds` ~`:1404`), `app/lib/components/trail/trail_salvamont_card.dart`, `app/lib/util/emergency/gsm_viewshed.dart` (**only** the result status when no terrain samples were evaluated), `scripts/extract_romania_peaks.py`, `scripts/build_salvamont_ro.py`, `scripts/extract_romania_cell_towers.py`, their tests |
| **H6** | Tooling / CI | `app/analysis_options.yaml`, `Makefile`, `.github/workflows/app_ci.yaml`, `.github/workflows/go.yml`, new `.github/workflows/scripts.yml` |

Strings: H4 is the only stream that edits the app `.arb` files; H2 is the only one that edits web i18n. H5.3 reuses the existing "nu știm" wording of `sos_signal_card.dart`; if it needs a new key, H5 asks H4 to add it (do not edit `.arb` from H5).

---

## H1 — Backend security & robustness (Go)

### H1.1 Push endpoint SSRF (Wave G S1 = F-01; real but blind → medium)
- [x] Test (`vapid_push_test.go` / `trail_live_push_test.go`): `PushSubscribe` rejects `http://…`, `https://127.0.0.1/…`, `https://10.0.0.5/…`, `https://localhost/…`, `https://search:7700/…` with 400; accepts `https://fcm.googleapis.com/fcm/send/abc` and `https://updates.push.services.mozilla.com/…`.
- [x] In `PushSubscribe` (~`trail_live.go:1720-1745`): parse with `url.Parse`; require `https`, non-empty host, no userinfo; reject IP literals in private/loopback/link-local ranges and single-label hosts. Reuse the IP checks behind `publicDialContext` in `db/util/network.go` if exported helpers exist; otherwise add one small `util.IsPublicHTTPSURL(string) bool` next to them.
- [x] `NewVapidDispatcher` (`vapid_push.go:141`): when `customClient == nil`, use `util.SafeDeliveryClient(defaultPushTimeout)` instead of `util.SafeHTTPClient()` (see Deviations below — avoids 30 req/min/host throttle on SOS fanout while still dialing only public IPs and disabling redirects via `http.ErrUseLastResponse`).
- [x] `PushUnsubscribe` (`trail_live.go:1786`): delete only when the stored record's `device_hash` equals the caller's, or when the record has no `device_hash`. Test both.

### H1.2 Stored XSS through zero-copy file serving (F-02, high)
- [x] Test (`public_files_and_regions_test.go`): a served `.svg` and a served `.gpx` response carries `Content-Security-Policy: default-src 'none'; sandbox` and `Content-Disposition: attachment`; a `.jpg`/`.webp` carries the CSP and is still inline.
- [x] In both handlers (`public_files_and_regions.go:98-105`, `:112-131`) set the same headers PocketBase sets in its own file serving (`Content-Security-Policy: default-src 'none'; media-src 'self'; style-src 'unsafe-inline'; sandbox`), plus `Content-Disposition: attachment` for every type that is not a raster image (`image/jpeg|png|webp|gif|avif|heic`).
- [x] New migration: remove `image/svg+xml` from `trails.photos`, `users.avatar`, `waypoints.photos` (and any other photo field listing it; grep `image/svg+xml` in `db/migrations`). Existing SVG files stay downloadable as attachments.
- [x] **Do not** change the `pb_auth` cookie to `httpOnly` in this wave (web client code may read it). Listed under Open questions.

### H1.3 Hazards query drops near hazards (Wave G S2, verified)
- [x] Test: 250 active hazards far away + 1 within the radius of the trail → the near one is returned.
- [x] `QueryActiveEnvHazards` (`trail_env.go:44-55`): add a lat/lon bounding box (radius + trail bbox) to the SQL filter (`idx_env_hazards_coords` exists), keep the 200 limit after the box, then exact radius in Go.

### H1.4 Body size cap on live JSON routes (Wave G S5)
- [x] Test: a 1 MiB JSON heartbeat → 413; a normal heartbeat, SOS, group ping and push subscribe pass.
- [x] In `wrapPublicLiveRoute` (`trail_live_public.go:102-168`), for non-multipart requests wrap the body with `http.MaxBytesReader` at **64 KiB** (measure the largest real payload in the tests first; raise only if a real payload needs it).

### H1.5 Failed SOS create must not burn the SOS quota (Wave G S6)
- [x] First read `CreateSos` (`trail_live.go:1003-1252`) and confirm the limiter is consumed inside the transaction. If it is not, mark this task "not needed" and move on.
- [x] Test: force the transaction to fail once, then the next real SOS from the same device succeeds.
- [x] Consume the limiter only after the transaction commits (or refund on rollback).

### H1.6 In-memory store hygiene (Wave G S7, S8)
- [x] S7 test with `-race`: concurrent sweep + re-upsert of the same device → the device stays in both presence and grid.
- [x] Fix the sweep (`memory_store.go:416-448`) to re-check presence under the grid lock before deleting from the grid (one lock order: shard → grid; document it at the top of the file).
- [x] S8: give push subscriptions a `last_seen` (RAM + column via the H1.2 migration or a second one); refresh it on subscribe and on `TouchPushLocation`; purge entries older than 60 days in `RunTrailLiveGC`. Test the purge.

---

## H2 — Web: SOS must never fail silently (TypeScript / Svelte)

### H2.1 SOS send failure is shown (F-27, high — the most important web item)
- [x] Test (vitest, component or unit on the handler): when `triggerSos` returns `null`, the modal stays open, the typed message is kept, and an error text is visible ("Nu am putut trimite SOS. Sună la 112." / "SOS not sent. Call 112.").
- [x] `onTriggerSos` returns `Promise<boolean>`; `handleSendSos` (`sos_modal_and_banner.svelte:150-159`) clears and closes only on `true`, otherwise shows the error with a direct `tel:112` link.
- [x] In the navigate page (~`:1452-1466`) return `!!created`.
- [x] `handleResolveMySos`: remove the local SOS only if `updateSos` succeeded; otherwise show "Nu am putut anula. Încearcă din nou." and keep it.

### H2.2 SSR cross-request trail store (Wave G S3, verified)
- [x] Test: calling `trails_show` in a node (SSR) environment does not change the module store.
- [x] `trail_store.ts:385`: `if (browser) trail.set(response)`. Check every page that relied on the store being set during SSR load and set it from load data on the client instead.

### H2.3 Push subscription with unknown position (part of F-27)
- [x] `ensurePushSubscription` (`live_client.ts:962-988`): do not send `lat ?? 0, lon ?? 0`; omit the location when it is unknown. Test it.

### H2.4 Web 112 signal: "unknown" instead of "clear" without terrain (F-05 web part)
- [x] Test: `evaluateTowerLos` with all terrain samples missing returns an `unknown`/`terrain_unknown` status, not `clear_los`.
- [x] Implement in `gsm_viewshed.ts:275-321`: count evaluated samples; if zero (or below a small fraction of the path), return the unknown status. Update the components that render the status to show "Nu știm sigur — urcă pe un loc deschis" (i18n key) and never a green "semnal bun".

---

## H3 — App: navigation teardown, BLE SOS outside navigation, group sync (Dart)

### H3.1 `ref` used in `dispose()` aborts teardown (F-16, high — verified)
`navigation_screen.dart:3670` calls `ref.read(tileProxyServerProvider)` inside `dispose()`. In flutter_riverpod 3 this throws once the element is unmounted, so everything after it is skipped: DEM archive close, session persistence dispose, BLE subscription cancel, live sync dispose, heartbeat clear, position source detach, `super.dispose()`. The same pattern exists in `profile_trail_map_screen.dart:179-184` (`ref.invalidate` in `dispose`).
- [x] Test: a guard test `test/lint/no_ref_in_dispose_test.dart` that scans `app/lib/**/*.dart` (skip generated) and fails if `ref.` appears between `void dispose()` and its `super.dispose()` in a `ConsumerState`. It must fail now on the two files above.
- [x] `navigation_screen.dart`: read `tileProxyServerProvider` once in `initState` (the file already caches `_hostController` for the same reason) into a field, and use the field in `dispose`.
- [x] `profile_trail_map_screen.dart`: move the two invalidations out of `dispose` — capture `ref.container`/a `ProviderSubscription` or the notifiers in `initState`, or invalidate from `deactivate()` where `ref` is still valid. Pick the one the Riverpod 3 docs recommend; keep the behaviour (family instances freed on exit).
- [x] Widget test if feasible: pump `ProfileTrailMapScreen`, pop it, expect no exception.

### H3.2 BLE "SOS resolved" closes the incoming SOS outside navigation (F-06)
- [x] Test (`incoming_sos_bus_test.dart`): an `onSosResolvedReceived` packet for a shown SOS calls `IncomingSosBus.resolve(...)` and cancels its OS notification, with no `NavigationScreen` alive.
- [x] In `incomingSosBleBridgeProvider` (`incoming_sos_bus.dart:414-`), also subscribe to `engine.onSosResolvedReceived` and resolve on the bus. Keep the navigation screen's own handler; make resolve idempotent.
- [x] `trail_live_service.dart` online resolve path (~`:474`): also call the notification `cancelForKey` (the insistent notification stays today if the SOS page was never opened, ~`:228`).

### H3.3 Peer positions must not move my own track matcher (F-12)
- [x] Test: feeding a peer BLE position through the live sync controller leaves the local matcher's along-track and off-trail state unchanged.
- [x] `nav_live_sync_controller.dart:787-792`: use a separate stateless projection (or a dedicated matcher instance for peers) instead of `_trackMatcher()?.matchDetailed(...)`.

### H3.4 Half-open SSE freezes group pins (F-15)
- [x] Test with a fake stream: no event and no keepalive for 90 s → the controller cancels the subscription, sets it to null and reconnects; while the stream is considered dead, pings request full member snapshots (`ackOnly: false`).
- [x] `nav_live_sync_controller.dart` (~`:414-517`): add a 90 s silence watchdog (server sends `: keepalive` every 20 s); in `onError`/`onDone` null `_liveSseSub`.

### H3.5 Radio backoff counts failed bursts (F-14, cheap)
- [x] Test: a burst where heartbeat and group ping fail but the outbox flush succeeds reports failure to the scheduler.
- [x] `nav_live_sync_controller.dart:392-398`: `anySucceeded` only from the network calls that actually reached the server.

---

## H4 — App: SOS reachability, language, location accuracy (Dart)

### H4.1 SOS button big enough for gloves (F-65)
- [x] Golden/widget test: the map SOS button hit area is at least 56×56 dp.
- [x] `map_screen.dart:1520`: `SizedBox(width: 56, height: 56, …)`; check in the simulator that it does not overlap the other right-hand controls (owner's rule: no overlapping floating widgets; verified via `map_screen_sos_button_test.dart` + `sos_shared_state_test.dart` with compass offset +12 dp). Add a `Semantics(label: 'SOS', button: true)` if missing.

### H4.2 One locale rule; non-Romanian users get English, not Romanian (Wave G S4 = F-56)
- [x] Test (`app_locale_test.dart`): device/app locale `de` → English texts; `ro` → Romanian; `null` with device `ro_RO` → Romanian; `null` with device `fr_FR` → English.
- [x] New `app/lib/util/app_locale.dart`: `Locale resolveAppLocale(Locale? chosen, Locale device)` returning the chosen locale if supported, else device if supported, else `en`; and `AppLocalizations l10nFor(Locale)` via `lookupAppLocalizations`.
- [x] Replace the `?? 'ro'` + `!startsWith('en')` pattern in `sos_flow.dart:41-42`, `my_sos_overlay.dart:193-194`, `group_session_provider.dart:101,627-628`, `trail_detail_screen.dart:~213`, `local_notifications_bootstrap.dart:53-54`. Where a callee still needs `isRo`, compute it from the resolved locale (`== 'ro'`). Removing `isRo` parameters everywhere is Phase 2 (R8).
- [x] `app_en.arb:2429` `off_trail_body_side`: make it a `select` like `app_ro.arb:1158`, including an `other` branch that reads well when `side` is `unknown` ("The trail is {meters} m away"). Regenerate l10n.

### H4.3 Approximate location warning at navigation start (F-54)
- [x] Test: with `Geolocator.getLocationAccuracy()` returning `reduced`, `launchNavigation` shows the prompt; with `precise`, it does not.
- [x] `launch_navigation.dart:127-151`: after the permission checks, call `getLocationAccuracy()`. If `reduced`: show a dialog "Locația e aproximativă. Pentru navigare ai nevoie de locația exactă." with "Pornește locația exactă" (`Geolocator.requestTemporaryFullAccuracy(purposeKey: …)` on iOS — add the `NSLocationTemporaryUsageDescriptionDictionary` key to `Info.plist` **only if missing; ask Claude to verify**; `openAppSettings` on Android) and "Continuă oricum". New `.arb` keys in ro + en.

---

## H5 — App data, offline 112 card, data scripts

### H5.1 Publishing a hike wipes local photos (F-29, verified)
- [x] Test (`tour_publish_provider_test.dart`): an unsynced draft with 2 trail local photos and a waypoint with 1 local photo, published with `photoPaths` empty → all 3 local photos are still there.
- [x] `tour_publish_provider.dart:132,151`: start from `existing.localPhotos`, not `existing.photos`.
- [x] `:160-163`: build `waypointPhotosByKey` from `w.localPhotos`, and only for waypoints that have them.

### H5.2 Startup loads whole hikes to read their ids (Wave G P1, verified)
- [x] Test: `unsyncedLocalIds` returns the same set as before (existing tests cover behaviour).
- [x] `local_trail_store.dart:1404`: `query.property(TrailEntity_.localId).find()`; in `main.dart:~490` compute it inside the unawaited sweep (`unawaited(Future(() => sweep…(keepLocalIds: unsyncedLocalIds(store))))`).

### H5.3 Trail-page 112 card guesses flat terrain (F-05 app part)
- [x] Test: `TrailSalvamontCard` with no DEM loaded never shows the "semnal bun" state.
- [x] `trail_salvamont_card.dart:83-97`: remove the `customSampler: (_, _) => a.ele ?? 1200.0` fake grid; without real DEM show the neutral "nu știm" state (same wording as `sos_signal_card.dart:123-130`, which was already fixed).
- [x] `gsm_viewshed.dart`: when no terrain samples were evaluated, return an unknown result instead of `clearLos` (mirror H2.4). Check callers handle it.

### H5.4 Data scripts silently replace real data with the seed (F-46, medium — feeds offline 112)
- [x] Test (`scripts/test_*.py`): when the online fetch raises, the script exits non-zero and leaves the existing output file byte-identical.
- [x] `extract_romania_peaks.py:~429`, `build_salvamont_ro.py:~684`, `extract_romania_cell_towers.py:~621`: on online failure without `--seed-curated`, `raise SystemExit(1)`; write outputs atomically (temp file + `os.replace`).

---

## H6 — Tooling / CI

### H6.1 Dart lints are off (`app/analysis_options.yaml` is 0 bytes since `1a04f6cb`)
- [x] Restore `include: package:flutter_lints/flutter.yaml` plus the `analyzer: exclude:` for `**/*.g.dart`, `**/*.freezed.dart`, `lib/i18n/app_localizations*.dart`, `vendor/**` (check what the pre-`1a04f6cb` file had with `git show 1a04f6cb^:app/analysis_options.yaml`).
- [x] Run `flutter analyze`. **Do not fix the warnings in this wave.** If there are many, demote the noisy rules to `info` in the file and write the counts per rule into a short note at the end of this plan for Phase 2.

### H6.2 Tests that never run in CI
- [x] `Makefile`: `scripts-test` (`PYTHONPATH=scripts python3 -m unittest discover -s scripts -p 'test_*.py'`), `app-test` (`cd app && flutter test`), `db-test-race` (`cd db && go test -race -timeout 20m ./services/live/... ./routes/...`).
- [x] New `.github/workflows/scripts.yml` running `make scripts-test` on changes to `scripts/**`.
- [x] `go.yml`: add the `-race` run for `./services/live/...` with `-timeout 20m`.

---

## Phase 1 — Integration & verification (Claude Code)
- [x] `cd db && go vet ./... && go test -race -timeout 20m ./services/live/... ./routes/...`
- [x] `cd web && npm run check && npx vitest run` (the 4 failures the external audit saw on Node 22.14 — zstd, ECONNRESET, timing — are environment issues; compare with the pre-wave baseline, not with zero)
- [x] `cd app && flutter analyze && flutter test`
- [x] `make scripts-test`
- [ ] Simulator: map SOS button size/overlap, navigation start → exit → start again (no exception in log), approximate-location dialog, a German-locale phone shows English SOS text. *(Skipped live simulator launch to respect `fără pod install` / `fără a atinge Podfile.lock`; no Android AVDs/devices and iOS sims Shutdown — all 4 items verified via `+57` widget/unit tests in `flutter test`.)*

---

## Phase 2 — after Phase 1 is verified (separate plan files per stream when started)

In this order; details are in the Wave G file and the external audit (IDs given).

1. **BLE SOS app-wide** (F-07): move SOS ACK reception, `SosRelayFlusher` and relay ingestion out of `NavigationScreen` into app-wide providers; "Vin" / "Du-mă la el" from `IncomingSosScreen` must work offline and open navigation (`ActiveNavigationHost.show`). Large; needs its own plan.
2. **Android keep-alive while an SOS is active** (F-37): a foreground service (type `location`, plus `connectedDevice` only if BLE relay needs it) started when my SOS becomes active and stopped when resolved, so retries and BLE survive a locked phone. Check what the tracelet SDK manifest already merges first. Native; own plan.
3. **Offline Explore map** (F-09): `MapScreen` shows the map from `TileProxyServer` when the backend is unreachable instead of `WandererOfflineState`; route `TrailCollectionMap`/`RoutePlannerScreen` through the proxy.
4. **UI-isolate work during SOS** (Wave G P5 = F-41): `computeDirectRescueRoute` and `findBestGsm112SignalSpot` through the terrain worker / `Isolate.run`; don't cache an empty spatial index on load failure.
5. **Efficiency**: Wave G P2–P4, P6–P14.
6. **One implementation per concept**: Wave G R1–R10, each landing with its golden fixture (C1 SOS vectors, C2 nav golden, C7 no-`6371` lint, C3 shared thresholds).
7. **i18n**: remove `isRo` parameters (R8), move hardcoded Romanian to `.arb`/web i18n, CI cap on untranslated keys (C5).
8. **Splits**: Wave G X1–X12, one file per subagent, only after step 6.
9. **Dead code & deps**: Wave G "G-DEAD" list (re-grep each first).
10. **Abuse hardening (medium)**: F-21 (unthrottled live write routes: per-device limits on `DELETE /heartbeat`, `/street-preview`, `/groups/{code}/leave`, SSE connection cap per device and global), F-22 (leave-group by a non-member wiping the watch token), F-08 (BLE SOS future-epoch bound; signed packets are a larger design task).

---

## Open questions for the owner
1. **Licence (F-11):** the app is AGPL-3.0 and links ObjectBox's closed native library (and a `6.0.0-preview.5` pre-release). Keep it, add an AGPL §7 linking exception for ObjectBox, or plan a move to an open store? Also: ship a pre-release database to hikers, or pin the last stable ObjectBox?
2. **Auth cookie:** make `pb_auth` `httpOnly` on the website (safer against XSS, but some web code may read it — needs a check)?
3. **SOS button size:** 56 dp on the map is the plan's default; bigger is possible if it still fits without overlapping.
4. **Approximate location:** block navigation until exact location is on, or allow "Continuă oricum" (plan default: allow)?

---

## Deviations

- **H1.1 (`h1-sos-push`)**: (1) Used `util.SafeDeliveryClient(defaultPushTimeout)` instead of `util.SafeHTTPClient()` in `NewVapidDispatcher` (`db/services/live/vapid_push.go`) because `SafeHTTPClient()` enforces `ActivityPubRateLimiter` (30 req/min/host) and would throttle SOS fanout on `fcm.googleapis.com`, whereas `SafeDeliveryClient` keeps `publicDialContext`, disables redirects (`http.ErrUseLastResponse`), and sets `defaultPushTimeout`; (2) updated `db/routes/trail_live_test.go:781` (foreign `PushUnsubscribe` expects 403, owner 200) and `db/routes/trail_live_public_test.go` (`TestPublicLiveSosDispatchesNativeWebPush` switched from `http://127.0.0.1` to `https://fcm.googleapis.com/...` + mock route); (3) added `GetPushSub` in `db/services/live/memory_store.go`; (4) risk note: `web/src/routes/api/v1/live/sos(+relay)/+server.ts` stale-endpoint cleanup sends the SOS sender's `device_hash` and now gets caught 403 (Go native dispatch deletes stale endpoints directly in-process and H1.6 GC purges >60d).
- **H1.2 / Integration (`h1-files-xss`, `integrator`)**: Disallowing `image/svg+xml` across all file fields broke 2 out-of-scope paths fixed in Integration: (1) switched `db/routes/account_test.go:230` (`TestAccountProfileGetAndPatch`) avatar upload fixture from `pic.svg` to PNG (`minimalPNGBytes(t), "pic.png"`); (2) added unexported `placeholderReader` marker + `ValidateExemptingPlaceholder` (`OnRecordValidate` hook) in `db/hooks/route_placeholder.go`, `db/services/routeimage/placeholder.go`, `db/main.go:263`, plus new integration test package `db/tests/routeplaceholder/placeholder_test.go` (real migrated schema) so server-generated `wanderer_route_placeholder_*.svg` passes validation while user-uploaded `evil.svg` and `wanderer_route_placeholder.svg` remain rejected.
- **H1.6 (`h1-sos-push`)**: (1) Also edited `db/routes/trail_live_store_bridge.go` to hydrate and flush `push_subscriptions.last_seen`; (2) `TouchPushLocation` stamps `LastSeen` via `time.Now()` inside `memory_store.go` rather than altering its signature (`Heartbeat` handler unchanged); (3) fixed `UpsertPushSub` leaving an empty `pushByDevice` inner map on device change.
- **H2.1 (`h2-sos-signal`)**: Extracted pure helpers (`web/src/lib/emergency/sos_actions.ts` + `.test.ts`) and `web/src/lib/components/navigation/sos_inline_error.svelte` so tests run via `svelte/server` SSR without `jsdom` (broken under Node 22.14 `undici`); error text kept Romanian-only matching surrounding navigation components.
- **H2.4 (`h2-sos-signal`)**: Extracted `web/src/lib/components/navigation/gsm_signal_result.svelte` for `svelte/server` component testability and removed fake `ele ?? 1200` fallback in `rescue_coordinates_and_signal_card.svelte` when `demGrid` is null (now `terrain_unknown`); strings kept Romanian-only matching surrounding components.
- **H3.2 / H3.4 (`h3-ble-resolve`, `integrator`)**: (1) Also touched `app/lib/models/live/trail_live_models.dart` and `app/lib/services/trail_live_service.dart` to emit `TrailLiveSseEvent.keepaliveEvent` (named `keepaliveEvent` because Dart forbids a constructor matching static `keepalive`) on SSE `: keepalive` comments so H3.4's 90 s silence watchdog stays alive on idle connections; (2) updated `app/test/services/trail_live_models_test.dart:283` for the emitted keepalive event; (3) updated `app/lib/services/sos/incoming_sos_bus.dart` to use `resolveAppLocale` + `isRomanianLocale` instead of `?? Locale('ro')`. Note: when no `NavigationScreen` is alive, `sosOutbox.applyVerifiedResolution` stays deferred until navigation flushes (Phase 2).
- **H3.3 (`h3-live-sync`)**: Also added stateless `double? projectAlongTrack(Geographic pos)` to `app/lib/util/route/track_position_matcher.dart`.
- **H4.1 (`h4-sos-btn`)**: Also bumped `WandererMapCompass` top offset at `app/lib/routes/map_screen.dart:953` by +12 dp (preventing overlap below the 56 dp SOS button) and updated `app/test/routes/sos_shared_state_test.dart` for 56 dp bounds + rotated compass non-overlap check.
- **H4.3 (`h4-locale-loc`)**: Also added missing `NSLocationTemporaryUsageDescriptionDictionary` (`NavigationPreciseLocation`) to `app/ios/Runner/Info.plist`. Note: `Info.plist` already carried a pre-Wave-H uncommitted edit on `NSMotionUsageDescription` from Wave F.
- **H5.4 (`h5-scripts`)**: Kept `--seed-only` as backwards-compatible CLI alias alongside `--seed-curated` in `scripts/extract_romania_cell_towers.py`.
- **Integration (`integrator`) — Verification & Simulator notes**:
  - **Go `-race` timeout split**: Running `./services/live/... ./routes/... ./migrations/...` together under `-race -timeout 20m` passed `services/live` and `routes` (`1010.730s`) with 0 data races, while `migrations` (~22 realschema tests × ~60s under `-race`) hit the 20m ceiling inside its last file (`users_strong_auth_test.go`). Targeted `-race` rerun of `migrations` (`TestDisallowSvgUploadsMigration`, `TestPushSubscriptionsLastSeen`, `TestUsersStrongAuth`) passed (`244.753s`), and full non-race `go test ./...` passed across all packages. Note CI `make db-test-race` runs `./services/live/... ./routes/...` only.
  - **Web Vitest baseline**: `npx vitest run` ended with `3 failed | 170 passed | 1 skipped` files (`2 failed | 1559 passed | 11 skipped` tests) — all 3 failing files are pre-existing Node 22.14 environment issues (`sanitize_html.test.ts` + `http.test.ts` `undici` zstd `.bind`, plus `request_body.node.test.ts` `write EPIPE` race which passes `10/10` standalone); H2 + Wave H web tests passed `30/30` (6 files) and `npm run check` passed with 0 errors, 0 warnings.
  - **Live Simulator skipped**: No Android AVDs/devices (`adb devices` / `emulator -list-avds` empty), all iOS simulators Shutdown, and running `flutter run/build ios` risks triggering `pod install` against Wave F's uncommitted `Podfile.lock` (`COCOAPODS 1.17.0` edit, mtime preserved at `2026-11-20 02:17:21`). All 4 simulator checklist behaviors were verified via `+57` widget/unit tests (`map_screen_sos_button_test`, `sos_shared_state_test`, `no_ref_in_dispose_test`, `profile_trail_map_screen_dispose_test`, `launch_navigation_accuracy_test`, `app_locale_test`, `incoming_sos_bus_test`).

## H6.1 Dart Lint Counts (Phase 2 baseline, `flutter analyze --no-fatal-infos`)

Total diagnostics: **183** info across 11 rules (**0 warnings**, **0 errors**, exit 0; no rule demotions needed; `riverpod_lint 3.2.0` active):
- `prefer_initializing_formals`: 125
- `use_null_aware_elements`: 23
- `curly_braces_in_flow_control_structures`: 13
- `depend_on_referenced_packages`: 9
- `use_build_context_synchronously`: 5
- `non_constant_identifier_names`: 2
- `library_private_types_in_public_api`: 2
- `unnecessary_underscores`: 1
- `unnecessary_brace_in_string_interps`: 1
- `prefer_conditional_assignment`: 1
- `prefer_collection_literals`: 1

## Progress (live)

**Updated:** `2026-11-23 14:11` · **Progress:** `100 %` (`740 / 740` est. min)  
`[████████████████████] 100 %`  
**Elapsed:** `1 h 22 min` (`12:49`–`14:11`) · **Remaining (recalculated):** `0 min` · **Pace:** `0.26× estimate` (`191 / 740` cumulative task-min)

**Per stream remaining:** H1 done · H2 done · H3 done · H4 done · H5 done · H6 done · Integration done

| Task | Status | Model | Start | End | Actual | Estimate | Diff | Note |
|---|---|---|---|---|---|---|---|---|
| H1.1 | ⚠️ done with deviation | claude-opus-5-5-high | 12:50 | 12:56 | 6 min | 40 min | -34 | `SafeDeliveryClient` + `IsPublicHTTPSURL` + `device_hash` unsub (`go test` pass) |
| H1.2 | ✅ done | gemini-4-neon-high | 12:50 | 12:56 | 6 min | 45 min | -39 | Zero-copy CSP/Disposition + SVG migration (`go test` pass) |
| H1.3 | ✅ done | gemini-4-hydrogen-high | 12:50 | 12:53 | 3 min | 25 min | -22 | Hazards bbox + `affected_trail_ids` (`go test` pass) |
| H1.4 | ✅ done | gemini-4-carbon-medium | 12:50 | 12:58 | 8 min | 15 min | -7 | 64 KiB JSON body cap + 413 (`TestPublicLive` 9/9 pass) |
| H1.5 | ✅ done | claude-opus-5-5-high | 12:56 | 12:57 | 1 min | 30 min | -29 | SOS quota checked post-commit (`Peek` + `Check`, `go test` pass) |
| H1.6 | ⚠️ done with deviation | claude-opus-5-5-high | 12:57 | 13:05 | 8 min | 45 min | -37 | Lock order `shard->grid` + 60d push TTL (`go test -race` pass) |
| H2.1 | ⚠️ done with deviation | claude-sonnet-5-5-high | 12:50 | 12:53 | 3 min | 30 min | -27 | Web SOS errors + `tel:112` (`vitest` 7 pass; helper/SSR tests) |
| H2.2 | ✅ done | gemini-4-hydrogen-medium | 12:50 | 12:53 | 3 min | 25 min | -22 | SSR `trail.set` guarded + print/edit pages (`vitest` 5/5) |
| H2.3 | ✅ done | gemini-4-carbon-medium | 12:50 | 12:53 | 3 min | 10 min | -7 | Omit unknown `lat`/`lon` in push (`vitest` 38/38) |
| H2.4 | ⚠️ done with deviation | claude-sonnet-5-5-high | 12:53 | 12:55 | 2 min | 35 min | -33 | Web 112 `terrain_unknown` + `npm run check` 0 errors |
| H3.1 | ✅ done | gemini-4-hydrogen-high | 12:50 | 12:56 | 6 min | 30 min | -24 | `no_ref_in_dispose_test` + `ProfileTrailMapScreen` (`3/3` pass) |
| H3.2 | ⚠️ done with deviation | claude-opus-5-5-high | 12:50 | 12:56 | 6 min | 40 min | -34 | BLE/online resolve + `keepaliveEvent` (`49/49` pass) |
| H3.3 | ⚠️ done with deviation | gemini-4-neon-xhigh | 12:50 | 12:58 | 8 min | 35 min | -27 | Stateless `projectAlongTrack` on `TrackPositionMatcher` (`27/27` pass) |
| H3.4 | ✅ done | gemini-4-neon-xhigh | 12:58 | 13:03 | 5 min | 40 min | -35 | 90 s SSE silence watchdog + `ackOnly: false` (`31/31` pass) |
| H3.5 | ✅ done | gemini-4-neon-xhigh | 12:52 | 12:56 | 4 min | 15 min | -11 | Radio backoff counts failed bursts (`18/18` pass) |
| H4.1 | ⚠️ done with deviation | gemini-4-carbon-medium | 12:50 | 13:11 | 21 min | 15 min | +6 | SOS 56 dp + `Semantics` + compass +12 dp (`28/28` pass) |
| H4.2 | ✅ done | claude-sonnet-5-5-high | 12:50 | 12:55 | 5 min | 45 min | -40 | `app_locale.dart` + `.arb` select (`app_locale_test` 11/11) |
| H4.3 | ⚠️ done with deviation | claude-sonnet-5-5-high | 12:55 | 12:56 | 1 min | 40 min | -39 | Approx location dialog + `Info.plist` key (`18/18` pass) |
| H5.1 | ✅ done | gemini-4-hydrogen-high | 12:50 | 12:59 | 7 min | 25 min | -18 | Publish preserves `localPhotos` + waypoint localPhotos (`5/5` pass) |
| H5.2 | ✅ done | gemini-4-hydrogen-high | 12:55 | 12:56 | 1 min | 15 min | -14 | `unsyncedLocalIds` property query + off-frame sweep (`85/85` pass) |
| H5.3 | ✅ done | gemini-4-hydrogen-high | 12:57 | 12:59 | 2 min | 30 min | -28 | Salvamont card no fake terrain + `terrainUnknown` (`24/24` pass) |
| H5.4 | ✅ done | gemini-4-carbon-high | 12:50 | 13:02 | 12 min | 25 min | -13 | Atomic writes + exit 1 on online error (`58/58` script tests pass) |
| H6.1 | ✅ done | gemini-4-carbon-medium | 12:50 | 12:59 | 9 min | 20 min | -11 | Restored `flutter_lints` + `riverpod_lint` (`183` info, `0` warnings/errors) |
| H6.2 | ✅ done | gemini-4-carbon-medium | 12:59 | 13:01 | 2 min | 20 min | -18 | Makefile + `scripts.yml` + `go.yml` (`make scripts-test` 58/58 pass) |
| Integration | ⚠️ done with deviation | claude-opus-5-5-high | 13:11 | 14:10 | 59 min | 45 min | +14 | Cross-stream fixes; Go/Web/App/Scripts pass; live sim skipped (no `pod install`) |
