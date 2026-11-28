# Wave H — verification (Claude Code, 2026-11-23)

Verified against `docs/superpowers/plans/2026-11-23-wave-h-unified-audit-fixes.md` after Antigravity reported Phase 1 at 100 %.
Report-only: no code was changed by this verification.

## Test results (re-run independently)

| Suite | Result |
|---|---|
| `go vet ./... && go test -count=1 ./...` | all packages pass; one flaky `TestInboxDeleteKeepsFeedForReusedItemIdentity` (TempDir cleanup "directory not empty"), passes on rerun ×2 — not Wave H |
| `flutter analyze --no-fatal-infos` | 183 info, 0 warnings, 0 errors (matches plan) |
| `flutter test` | 3382 passed, 1 skipped |
| `npm run check` | 0 errors, 0 warnings |
| `npx vitest run` | 3 failed files / 2 failed tests — same pre-existing Node 22.14 environment failures as the baseline |
| `make scripts-test` | 58/58 |

Hard limits: no new commit (HEAD still `a522f128`), `Podfile.lock` untouched since Wave F (mtime 2026-11-20 02:17), no pod install.

## Verdict per task

| Task | Verdict | Note |
|---|---|---|
| H1.1 | partial | Go path correct (https + public-IP dial + no redirects + owner check). Node `web-push` sender has no dial-time IP check; `PushSubscribe` can rewrite an existing endpoint's `device_hash` |
| H1.2 | done | placeholder exemption is by reader type, not filename — cannot be forged |
| H1.3 | done | |
| H1.4 | done | cap skipped for `multipart/*` Content-Type (spoofable) |
| H1.5 | partial | peek-then-consume lets parallel requests exceed 5 SOS / 15 min (plan design flaw, not implementer error) |
| H1.6 | done | no grid→shard path, purge runs in GC cron |
| H2.1 | partial | no timeout on SOS POST; SOS button shares `liveBusy` with votes/reports |
| H2.2 / H2.3 / H2.4 | done | |
| H3.1 | partial | `map_screen.dart:343` reads `ref` in dispose via `_cancelGpsSeed()`; guard test does not follow helpers |
| H3.2 | partial | BLE resolve OK; online resolve outside navigation never cancels the notification |
| H3.3 / H3.4 | done | H3.4: reconnect timer not rescheduled if no fix when it fires |
| H3.5 | done | side effect: empty burst (no fix) now counts as failure → longer backoff |
| H4.1 | done | |
| H4.2 | partial | `sendHeartbeat` default `isRo = true` → nearby-SOS notification in Romanian for everyone off-navigation; RO string ungrammatical |
| H4.3 | done | `ro.lproj/InfoPlist.strings` lacks `NavigationPreciseLocation` |
| H5.1 / H5.2 | done | |
| H5.3 | partial | fake terrain removed, but no visible "nu știm" text; `trail_panel.dart:518` passes no `demGrid` so the trail-page signal check never runs |
| H5.4 | done | empty-but-successful online result still overwrites real data with seed only |
| H6.1 | done | |
| H6.2 | done | CI `db-test-race` (~17 min locally) likely exceeds the 20 min limit on GitHub runners |

## Wave H.1 — fixes for Antigravity (tests first, same hard limits)

Order = severity. One owner per file.

1. **H.1-1 Web SOS timeout** (`web/src/lib/live/live_client.ts`, navigate page): SOS create/relay POST uses `AbortSignal.timeout(12000)`; on abort return null → modal shows „Nu am putut trimite SOS. Sună la 112.” Test: a never-resolving fetch shows the error within the timeout.
2. **H.1-2 SOS not blocked by other actions** (navigate `+page.svelte`, `sos_modal_and_banner.svelte`): separate `sosBusy` flag; SOS button ignores `liveBusy`. Test: pending vote + SOS click → SOS request sent.
3. **H.1-3 Online resolve outside navigation** (`app/lib/services/trail_live_service.dart`): in `sendHeartbeat`, for previously notified SOS keys that are now resolved/absent, call `cancelForKey` + `bus.resolve`. Test: notified SOS then heartbeat without it / with status resolved → notification cancelled.
4. **H.1-4 Heartbeat locale** (`trail_live_service.dart`, `foreground_position_stream_provider.dart`): remove `isRo = true` defaults (make the parameter required or derive via `resolveAppLocale`); pass the app locale from the provider. `local_notifications_bootstrap.dart:53`: pass the chosen app language. Test: `de` device → English notification text.
5. **H.1-5 ref in dispose via helper** (`app/lib/routes/map_screen.dart`): cache the `foregroundPositionStreamProvider.notifier` in `initState`/when seeding; `_cancelGpsSeed` uses the cached notifier. Extend `test/lint/no_ref_in_dispose_test.dart` to follow same-class private methods called from `dispose()`.
6. **H.1-6 SOS quota race** (`db/routes/trail_live.go`): reserve with `Check` before saving, refund (or `Peek`+`Check` under a per-device mutex) on failure. Test: 20 parallel creates from one device → at most 5 succeed.
7. **H.1-7 Scripts empty result guard** (3 Python scripts): online result below a minimum count (e.g. < 50 % of the current file's rows) → `SystemExit(1)` without writing.
8. **H.1-8 Salvamont card unknown signal** (`trail_salvamont_card.dart`, `trail_panel.dart`, `.arb`): show „Semnal: nu știm (lipsesc datele de teren)”; pass `demGrid` from the trail page when available.
9. **H.1-9 Small**:
   - `app_ro.arb` `off_trail_body_side`: „în apropierea ta” (move „ta” inside the branches).
   - `ro.lproj/InfoPlist.strings`: add `NavigationPreciseLocation`.
   - `radio_sync_scheduler.dart`: a burst with nothing to send is neutral (no backoff change).
   - `nav_live_sync_controller.dart`: reschedule SSE reconnect when there is no fix.
   - `trail_live.go` `RunTrailLiveGC`: log purge error and continue.
   - `PushSubscribe`: do not overwrite `device_hash` of an existing endpoint owned by another device.
   - body cap: apply to JSON routes regardless of Content-Type.
   - `go.yml`: give `db-test-race` its own job with `timeout-minutes: 40`.
   - Node `web/src/lib/server/live/vapid_push.ts`: re-validate endpoint with the same public-https rule before sending.

## Wave H.1 — Deviations

- **H.1-1 (`wh1-web-sos`)**: (1) `/api/v1/live/sos/relay` has no client-side helper (`relay` is server-only in `web/src/routes/api/v1/live/sos/relay/+server.ts`), so the `12_000 ms` `AbortSignal.timeout` was added only to `triggerSos` in `web/src/lib/live/live_client.ts` (leaving `updateSos`/`respondToSos` unchanged); (2) because Node 22.14.0 breaks `jsdom` (`undici`), the `"Nu am putut trimite SOS. Sună la 112."` fallback was extracted to `runSosSend` in `web/src/lib/emergency/sos_actions.ts` and tested via unit + `svelte/server` SSR render tests.
- **H.1-2 (`wh1-web-sos`)**: Extracted `BusyFlag` / `runWithBusyFlag` in `web/src/lib/emergency/sos_actions.ts`; busy-state UI isolation is covered via unit tests + `SosModalAndBanner` SSR render (`submitting={false}`) + source assertion of `navigate/+page.svelte` because `WazeNearbyPrompt`/`WazeReportSheet` require full client `svelte-i18n` context under SSR.
- **H.1-4 (`wh1-app-live`)**: (1) Changed `bool isRo = true` -> `bool? isRo, Locale? chosenLocale` (plus `setChosenLocale` / `setLocalNotificationsAppLocale` and `@visibleForTesting deviceLocale`/`deviceLocaleOverride` seams) instead of breaking callers; (2) updated `_RecordingHelper.showNearbySosNotification` (`app/test/services/sos/incoming_sos_bus_test.dart:35`), `_FakeTrailLiveService` (`nav_live_sync_controller_test.dart:42,86`), and 2 existing RO-only unit tests to pass `isRo: true`; (3) hooked `setLocalNotificationsAppLocale` in `app/lib/main.dart:1073` checked in Integration.
- **H.1-5 (`wh1-map-dispose`)**: Cached notifier type is `ForegroundPositionStream` (class name in `foreground_position_stream_provider.dart`, rather than `ForegroundPositionStreamNotifier`), and added widget/dispose coverage in `app/test/routes/map_screen_dispose_test.dart`; extended lint flagged 0 other `ConsumerState` files.
- **H.1-6 (`wh1-go-sos`)**: Refactored test helper `buildSosQuotaTestMux` into `buildSosQuotaTestMuxWithLimiter(t, lim)` in `db/routes/trail_live_sos_quota_test.go` to inject failed-save/race scenarios cleanly (`Check` now delegates to `Reserve`).
- **H.1-9b (`wh1-salvamont`)**: Added `"NavigationPreciseLocation"` to both `app/ios/Runner/ro.lproj/InfoPlist.strings` and `app/ios/Runner/en.lproj/InfoPlist.strings` (which was also missing the localized key present in `Info.plist`).
- **H.1-9c (`wh1-app-radio`)**: Updated `Future<bool>` -> `Future<bool?>` helper signature in `app/test/services/navigation/nav_live_sync_group_wave_f_test.dart:136` and updated the H3.5 no-op assertion (`isFalse` -> `isNull`) in `app/test/services/navigation/nav_live_sync_controller_test.dart:629` for neutral empty bursts.
- **H.1-9d (`wh1-app-radio`)**: Rescheduled when `pos == null` inside `scheduleLiveSseReconnect()`'s timer callback (`nav_live_sync_controller.dart:589-597`, where `_currentGeoFix()` is polled) rather than changing `connectLiveSse(ml.Geographic pos)`'s non-nullable parameter signature.
- **H.1-INT (`wh1-integrator`)**: Hooked `setLocalNotificationsAppLocale(chosenLocale)` in `app/lib/main.dart` alongside `ref.watch(localeProvider)` so any app-wide notification bootstrap call knows the user's selected locale even before presence/permissions run. Also `wh1-go-cap-ci` was nudged once (`#86`) after parking silently; it completed cleanly on `gemini-4-carbon-high` without model escalation.

## Wave H.1 — Progress (live)

**Updated:** `2026-11-23 15:40` · **Progress:** `100 %` (`355 / 355` est. min)  
`[████████████████████] 100 %`  
**Elapsed:** `45 min` (`14:55`–`15:40`) · **Remaining (recalculated):** `0 min` · **Pace:** `0.28× estimate` (`101 / 355` cumulative task-min)

| Task | Status | Worker | Model | Start | End | Actual | Estimate | Diff | Note |
|---|---|---|---|---|---|---|---|---|---|
| H.1-1 | ⚠️ done with deviation | wh1-web-sos | claude-opus-5-5-high | 14:56 | 14:58 | 2 min | 20 min | -18 | `SOS_REQUEST_TIMEOUT_MS = 12_000` (`73` tests pass); relay is server-only |
| H.1-2 | ⚠️ done with deviation | wh1-web-sos | claude-opus-5-5-high | 14:58 | 15:01 | 3 min | 20 min | -17 | `sosBusy` decoupled from `liveBusy`; `npm run check` 0 err, `78` tests pass |
| H.1-3 | ✅ done | wh1-app-live | gemini-4-neon-xhigh | 14:56 | 15:01 | 5 min | 30 min | -25 | `_onlineNotifiedSosKeys` resolve/cancel (keeps BLE-only; `20/20` pass) |
| H.1-4 | ⚠️ done with deviation | wh1-app-live | gemini-4-neon-xhigh | 15:01 | 15:11 | 10 min | 30 min | -20 | `bool? isRo` + `chosenLocale` + `deviceLocale` seams (`+120` tests pass) |
| H.1-5 | ⚠️ done with deviation | wh1-map-dispose | gemini-4-hydrogen-high | 14:56 | 15:01 | 5 min | 25 min | -20 | Cached `ForegroundPositionStream? _gpsSeedNotifier`; `no_ref_in_dispose` transitive (`22/22`) |
| H.1-6 | ⚠️ done with deviation | wh1-go-sos | claude-opus-5-5-high | 14:56 | 15:02 | 6 min | 30 min | -24 | Atomic `Reserve`/`Refund` (`sync.Once`); 20-parallel `-race` passes |
| H.1-7 | ✅ done | wh1-scripts | gemini-4-hydrogen-high | 14:56 | 15:00 | 4 min | 25 min | -21 | Empty & `<50%` online guard in 3 scripts (`make scripts-test` `73/73`) |
| H.1-8 | ✅ done | wh1-salvamont | claude-sonnet-5-5-high | 14:56 | 14:57 | 1 min | 30 min | -29 | `salvamont_signal_unknown` + `TrailPanel` `demGrid` (`31` tests pass) |
| H.1-9a | ✅ done | wh1-salvamont | claude-sonnet-5-5-high | 14:57 | 14:58 | 1 min | 10 min | -9 | `app_ro.arb` `off_trail_body_side` („apropierea ta”, `gen-l10n`) |
| H.1-9b | ⚠️ done with deviation | wh1-salvamont | claude-sonnet-5-5-high | 14:58 | 14:59 | 1 min | 10 min | -9 | Added `NavigationPreciseLocation` to `ro.lproj` + `en.lproj` `InfoPlist.strings` |
| H.1-9c | ⚠️ done with deviation | wh1-app-radio | gemini-4-neon-high | 14:56 | 15:01 | 5 min | 15 min | -10 | `Future<bool?>` neutral empty burst (`31/31` pass) |
| H.1-9d | ⚠️ done with deviation | wh1-app-radio | gemini-4-neon-high | 15:01 | 15:03 | 2 min | 15 min | -13 | Rescheduled in `scheduleLiveSseReconnect` timer (`139/139` pass) |
| H.1-9e | ✅ done | wh1-go-sos | claude-opus-5-5-high | 15:02 | 15:05 | 3 min | 10 min | -7 | `RunTrailLiveGC` warns on purge failure & continues (`2/2` `-race` pass) |
| H.1-9f | ✅ done | wh1-go-sos | claude-opus-5-5-high | 15:05 | 15:08 | 3 min | 15 min | -12 | `PushSubscribe` 403 on foreign `device_hash` (`-race` `8` tests + `4` subtests) |
| H.1-9g | ✅ done | wh1-go-cap-ci | gemini-4-carbon-high | 14:56 | 15:08 | 12 min | 15 min | -3 | `allowMultipart` only on `/reports`; JSON 64 KiB cap (`3/3` `-race`) |
| H.1-9h | ✅ done | wh1-go-cap-ci | gemini-4-carbon-high | 15:08 | 15:09 | 1 min | 10 min | -9 | `go.yml`: parallel `db-test-race` job (`timeout-minutes: 40`, YAML ok) |
| H.1-9i | ✅ done | wh1-web-vapid | gemini-4-carbon-medium | 14:56 | 15:04 | 8 min | 15 min | -7 | `isPublicHttpsPushEndpoint` + `BlockList` (`npm run check` 0, `29/29` pass) |
| H.1-INT | ⚠️ done with deviation | wh1-integrator | gemini-4-neon-xhigh | 15:11 | 15:40 | 29 min | 30 min | -1 | Hooked `main.dart` locale; Go `-race`/full, Web (`83/83`), App (`3417`), Scripts (`73/73`) pass |

---

# Wave H.1 — verification (Claude Code, 2026-11-23, second pass)

Tests re-run: Go `vet` + `test ./...` all pass (26 packages) · Flutter analyze 184 info / 0 warn / 0 err · `flutter test` 3417 pass, 1 skip · `npm run check` 0/0 · vitest: same 2 Node 22.14 env failures + 1 timing test (`slope_aspect` < 35 ms, machine under parallel load) · scripts 73/73. No commit, `Podfile.lock` untouched.

| Task | Verdict |
|---|---|
| H.1-1 | partial — timeout OK, but web never sends `clientSosId` → a timed-out request still saved server-side + retry = duplicate SOS and burnt quota |
| H.1-2, H.1-5, H.1-9a/b/c/d/e/g/h, H.1-7 | done |
| H.1-3 | **wrong, dangerous** — an SOS *missing* from a heartbeat is resolved (`trail_live_service.dart:683-700`): alarm stops, screen says „nu mai are nevoie de ajutor” while the SOS is still active. Missing ≠ closed (scope differs: trail / 5 km / rounded coords). Plan wording „resolved/absent” was mine — the error is in the spec |
| H.1-4 | partial — only ro/en for notifications; SOS widgets still default `isRo = true` (`sos_banner_and_dialog.dart`, `my_sos_overlay.dart:26`) |
| H.1-6 | partial — no `defer` refund on panic |
| H.1-8 | partial — „nu știm” shown, but `terrainDemGrid` exists only during navigation, so trail page always shows unknown |
| H.1-9f | partial — 403 also hits a legit browser whose device token was reset (same endpoint) — registration stuck |
| H.1-9i | partial — Node check is literal-IP only, no DNS resolution |

## Wave H.2 — fixes for Antigravity (tests first, same hard limits)

1. **H.2-1 (critical) Never resolve an SOS because it is absent** (`app/lib/services/trail_live_service.dart`): cancel notification + `bus.resolve` only when the server returns that SOS with a closed/resolved status (or SSE `sos_update` resolved). Absent keys: keep the notified entry (just stop tracking after 24 h). Tests: notified SOS + heartbeat without it → nothing cancelled; + heartbeat with it `resolved` → cancelled; empty-body 200 → nothing cancelled. If the presence heartbeat never returns closed alerts, add a cheap `GET /live/sos/{id}` status check for tracked keys (Go route, read-only, rate-limited) instead of inferring from absence.
2. **H.2-2 Web `clientSosId`** (navigate `+page.svelte`): one UUID per SOS modal session, reused on every retry; cleared after success. Test: two sends after timeout carry the same id.
3. **H.2-3 Push re-register after token change** (`db/routes/trail_live.go` `PushSubscribe` + `web/src/lib/live/live_client.ts`): on 403 the browser calls `pushManager.getSubscription().unsubscribe()` and subscribes again (new endpoint). Test with mocked pushManager.
4. **H.2-4 Push SSRF via DNS** (`web/src/lib/server/live/vapid_push.ts` and Go `IsPublicHTTPSURL` at subscribe): allow only known push-service hosts (`fcm.googleapis.com`, `*.push.services.mozilla.com`, `*.notify.windows.com`, `web.push.apple.com`, `*.push.apple.com`) — simpler and safer than resolving DNS. Tests for allowed/blocked hosts.
5. **H.2-5 Quota refund on panic** (`trail_live.go`): `defer` refund unless committed.
6. **H.2-6 SOS widgets locale** (`sos_banner_and_dialog.dart`, `my_sos_overlay.dart`, `nav_lock_screen_presenter.dart`, `trail_salvamont_card.dart`): drop `isRo = true` / `Locale('ro')` defaults, use `resolveAppLocale`; notifications use the app's `.arb` strings for every supported language, not only ro/en.
7. **H.2-7 Trail page signal** (`trail_panel.dart`): either load the DEM grid for the trail bbox off the UI thread when offline tiles exist, or hide the signal line entirely on the trail page (decision: hide unless the grid is available — no permanent „nu știm”).
8. **H.2-8 Small**: stale push cleanup from `web/.../sos/+server.ts` (404/410) — let Go delete stale endpoints server-side and remove the web DELETE call; fix the „3” comment to 5 in `sos/+server.ts:22`; script `--online --seed-curated` must not replace real data on fetch failure.

## Wave H.2 — Deviations

- **H.2-1a (`wh2-go-sos`)**: `GetSosStatus` returns the alert's stored status lowercased (so legacy `expired` alerts return `"expired"`, handled alongside `"resolved"` / `"cancelled"`).
- **H.2-2 (`wh2-web-sos`)**: Sent a paired 16-hex `clientSosId` + 32-hex `sosClaimSecret` (generated via `crypto.getRandomValues`) instead of a 36-char hyphenated UUID because SvelteKit (`device_identity.ts`) and Go (`trail_live.go`) require 16-hex + 32-hex claim secret together; left `sos_modal_and_banner.svelte` untouched since `navigate/+page.svelte` resets the tracker via `$effect` on `sosModalOpen`.
- **H.2-3 (`wh2-web-sos`)**: Added status-aware `liveJsonFetchWithStatus` in `web/src/lib/live/live_client.ts` and decoded `applicationServerKey` up front in `subscribeWebPushIfSupported` so initial and 403 re-subscribe paths share the same key.
- **H.2-4a (`wh2-go-sos`)**: Updated 1-line `push.example` fixture in `db/routes/trail_live_heartbeat_presence_test.go:43` (approved on board) alongside `trail_live_test.go` and `trail_live_sos_relay_test.go` to `fcm.googleapis.com`; `IsAllowedWebPushEndpoint` allows `*.push.apple.com` in addition to `web.push.apple.com` per spec; ran targeted `-race` suite (`86` pass) before full sequential integration.
- **H.2-6b & H.2-7 (`wh2-app-widgets`)**: (1) Added public `sosL10nOf(context, bool? ro)` (`sos_banner_and_dialog.dart`); updated `MyActiveSosBanner`/`NearbySosResponderBanner` explicit `isRo: true` args in `app/test/services/trail_live_models_test.dart` (offline RO test that relied on the removed default) — left `MySosOverlay` unchanged since it already used `resolveAppLocale`; (2) replaced the two H.1-8 null-DEM assertions that expected `"nu știm"` in `trail_salvamont_card_test.dart` / `trail_panel_salvamont_demgrid_test.dart` with hidden-signal checks.
- **H.2-INT (`wh2-integrator`)**: Zero code changes or deviations; `pocketbase/routes` `-race` hit 1 unrelated 5 s timing flake (`TestInboxKnownKeyWaitingDeletionSharesConfirmation/Service_Unavailable/retained-key` at `activitypub_known_key_waiter_test.go:75`), confirmed green (`95.453s`, 9 subtests) on isolated `-race` rerun, and full `npx vitest run` matched the known 2-file Node 22.14 `undici` baseline (`sanitize_html.test.ts`, `http.test.ts`).

## Wave H.2 — Progress (live)

**Updated:** `2026-11-23 17:15` · **Progress:** `100 %` (`280 / 280` est. min)  
`[████████████████████] 100 %`  
**Elapsed:** `50 min` (`16:25`–`17:15`) · **Remaining (recalculated):** `0 min` · **Pace:** `0.28× estimate` (`79 / 280` cumulative task-min)

| Task | Status | Worker | Model | Start | End | Actual | Estimate | Diff | Note |
|---|---|---|---|---|---|---|---|---|---|
| H.2-1a | ⚠️ done with deviation | wh2-go-sos | claude-opus-5-5-high | 16:26 | 16:32 | 6 min | 25 min | -19 | `GET /sos/{id}` (`SosStatus` 60/m, no PII, `51` `-race` tests pass) |
| H.2-1b | ✅ done | wh2-app-sos-live | gemini-4-neon-xhigh | 16:26 | 16:33 | 7 min | 30 min | -23 | Never resolve on absence/empty 200; 24 h drop; `GET /live/sos/{id}` (`78/78`) |
| H.2-2 | ⚠️ done with deviation | wh2-web-sos | claude-opus-5-5-high | 16:26 | 16:28 | 2 min | 25 min | -23 | Paired 16-hex `clientSosId` + 32-hex `sosClaimSecret` (`27/27` pass) |
| H.2-3 | ⚠️ done with deviation | wh2-web-sos | claude-opus-5-5-high | 16:28 | 16:29 | 1 min | 20 min | -19 | 403 → `unsubscribe()` + re-`subscribe()` + 1 retry (`88/88` pass) |
| H.2-4a | ⚠️ done with deviation | wh2-go-sos | claude-opus-5-5-high | 16:32 | 16:36 | 4 min | 20 min | -16 | `util.IsAllowedWebPushEndpoint` + 400 + stale purge (`86` `-race` tests) |
| H.2-4b | ✅ done | wh2-web-server | gemini-4-hydrogen-high | 16:26 | 16:28 | 2 min | 15 min | -13 | Push host allowlist (`vapid_push` `7/7`, `live_api` `24/24`) |
| H.2-5 | ✅ done | wh2-go-sos | claude-opus-5-5-high | 16:36 | 16:43 | 7 min | 15 min | -8 | `CreateSos` `defer` panic quota refund (`TestSosQuota*` `3/3`, `6` subtests `-race`) |
| H.2-6a | ✅ done | wh2-app-sos-live | gemini-4-neon-xhigh | 16:33 | 16:37 | 4 min | 20 min | -16 | All 16 supported `.arb` locales in `showNearbySosNotification` (`86/86`) |
| H.2-6b | ⚠️ done with deviation | wh2-app-widgets | claude-sonnet-5-5-high | 16:26 | 16:33 | 7 min | 30 min | -23 | `sosL10nOf` / `bool? isRo` / `resolveAppLocale` (`356/356` pass) |
| H.2-7 | ⚠️ done with deviation | wh2-app-widgets | claude-sonnet-5-5-high | 16:33 | 16:34 | 1 min | 20 min | -19 | `_TrailSignalStatus.hidden` when `demGrid == null` (`356/356` pass) |
| H.2-8a | ✅ done | wh2-web-server | gemini-4-hydrogen-high | 16:28 | 16:29 | 1 min | 15 min | -14 | Web `DELETE /push/subscribe` dropped, `3→5` fix, `GET /sos/[id]` (`npm check` 0, `34/34`) |
| H.2-8c | ✅ done | wh2-scripts | gemini-4-carbon-high | 16:26 | 16:31 | 5 min | 15 min | -10 | `--online --seed-curated` preserves existing rows (`make scripts-test` `79/79`) |
| H.2-INT | ✅ done | wh2-integrator | gemini-4-neon-xhigh | 16:43 | 17:15 | 32 min | 30 min | +2 min (`1.07×`) | All 8 checks PASS (routes `-race` unrelated flake rerun green; Go 26/26; web check 0/0; vitest 173+14/14 targeted; flutter 3525/1 skip; scripts 79/79) |

---

# Wave H.2 — verification (Claude Code, 2026-11-23, third pass)

Tests: Go 25/26 packages pass; `hooks` failed once on TempDir cleanup ("directory not empty", same flaky pattern as before), passes ×3 isolated · Flutter analyze 184 info / 0 err · `flutter test` one run 3524 pass / 1 fail (unidentified, flaky), full rerun green · `npm run check` 0/0 · vitest same 3 baseline/timing files · scripts 79/79. No commit, `Podfile.lock` untouched.

| Task | Verdict |
|---|---|
| H.2-1a/b | **done (critical fixed)** — absence / empty 200 / 404 / network error never resolve; only confirmed closed status (heartbeat, SSE, BLE, GET) does |
| H.2-2, H.2-3, H.2-5, H.2-7, H.2-8c | done |
| H.2-4 | partial — allowlist correct in Go and web; non-allowlisted stored endpoints only skipped, not purged |
| H.2-6a | partial — `setChosenLocale` is never called; navigation heartbeat/SSE/BLE pass only `isRo` → non-ro users get English |
| H.2-8a | partial — web-originated SOS pushes have no 404/410 cleanup callback |

## Wave H.3 — last fixes before commit (tests first, same hard limits)

1. **H.3-1 SOS notification language in navigation** (`trail_live_service.dart`, `trail_live_service_provider` / `nav_live_sync_controller.dart`, `incoming_sos_bus.dart`): call `setChosenLocale` from the app's `localeProvider` (listen, update on change); remove the `Locale(isRo ? 'ro' : 'en')` fallback in favour of `resolveAppLocale(chosen, device)`. Test: chosen `de` → German nearby-SOS text from navigation heartbeat, SSE and BLE paths.
2. **H.3-2 Tracked SOS survive restart** (`trail_live_service.dart`): persist `_onlineNotifiedSosKeys` with the existing notified-ids store; refresh `trackedAt` each time the SOS is seen active. Test: restart with tracked key → closed status still cancels.
3. **H.3-3 Closure checks bounded** (`trail_live_service.dart`): run the `GET /live/sos/{id}` checks after the heartbeat returns (unawaited), at most 5 per heartbeat, each key at most once per 2 min.
4. **H.3-4 Web SOS id survives reload** (navigate `+page.svelte`): keep `clientSosId` + `sosClaimSecret` in `sessionStorage` (try/catch) until success; reuse on reopen/reload.
5. **H.3-5 Dead push endpoints on the web path** (`web/src/routes/api/v1/live/sos/+server.ts`, `relay/+server.ts`, Go internal route): web reports 404/410 endpoints to a Go internal `POST /live/push/stale` that deletes them; GC also deletes rows failing `IsAllowedWebPushEndpoint`.
6. **H.3-6 Small**: lowercase `status` in `SosAlertModel` parsing; `--pbf <missing> --seed-curated` must not replace real data (`extract_romania_peaks.py`, `build_salvamont_ro.py`); web `GET /api/v1/live/sos/[id]` gets the same 60/min limiter.

Out of scope (Phase 2 i18n): leftover `isRo = true` defaults in non-SOS widgets (`group_sheet`, `waze_*`, `salvamont_map_layer`, `salvamont_point_sheet`, `sos_signal_card`, `rescue_coordinates_and_signal_card`).

## Wave H.3 — Deviations

- **H.3-4 (`wh3-web-sos`)**: Replaced the H.2-2 `!sosModalOpen` reset assertion in `web/src/lib/components/navigation/sos_modal_and_banner.test.ts` with H.3-4 persistence & `if (created)` `markSucceeded()` checks, and exported `SosAttemptTrackerOptions` in `sos_actions.ts`.
- **H.3-5b (`wh3-web-server`)**: Updated H.2-8a assertion in `web/src/lib/server/live/live_api.test.ts` (replaced 2-arg `dispatchSosPushNotifications` check expecting `undefined` 3rd arg with callback assertions verifying `DELETE /push/subscribe` is never called and 404/410 endpoints report to internal `POST /live/push/stale` with `X-Internal-Secret`).
- **H.3-6b (`wh3-scripts`)**: Proactively applied the same `--pbf <missing> --seed-curated` non-overwrite guard (`_read_existing_emergency_counts`) and regression tests to `scripts/extract_romania_cell_towers.py` / `test_extract_romania_cell_towers.py` alongside `extract_romania_peaks.py` and `build_salvamont_ro.py`.
- **H.3-1 & H.3-3 (`wh3-app-sos`)**: (1) Updated legacy `isRo: true` / override tests in `app/test/services/trail_live_service_sos_notify_test.dart` to use `chosenLocale: const Locale('ro')` and assert `isRo` is ignored in favour of `resolveAppLocale`; added `@visibleForTesting Locale? get chosenLocaleForTest` on `TrailLiveService`; made `isRo` optional (`bool Function()?`) on `NavLiveSyncController`; wrapped `ref.read(localeProvider)` in `try/catch` in `incomingSosBleBridgeProvider` for test harnesses. (2) Added `await s.flushPendingSosClosureChecksForTest()` in existing H.2-1b & H.3-2 tests after `sendHeartbeat` where background `GET /live/sos/{id}` resolution is verified.
- **H.3-INT (`wh3-integrator`)**: Zero code changes or deviations; `go test -race` passed with zero flakes (`pocketbase/util` cached while tested uncached in `go test -count=1 ./...`), and full `npx vitest run` matched the known 2-file Node 22.14 `undici` baseline (`sanitize_html.test.ts`, `http.test.ts`).

## Wave H.3 — Progress (live)

**Updated:** `2026-11-23 18:20` · **Progress:** `100 %` (`185 / 185` est. min)  
`[████████████████████] 100 %`  
**Elapsed:** `46 min` (`17:34`–`18:20`) · **Remaining (recalculated):** `0 min` · **Pace:** `0.37× estimate` (`68 / 185` cumulative task-min)

| Task | Status | Worker | Model | Start | End | Actual | Estimate | Diff | Note |
|---|---|---|---|---|---|---|---|---|---|
| H.3-1 | ⚠️ done with deviation | wh3-app-sos | gemini-4-neon-xhigh | 17:34 | 17:44 | 10 min | 25 min | -15 | `localeProvider` -> `setChosenLocale`, drop `isRo` fallback (`86/86` pass) |
| H.3-2 | ✅ done | wh3-app-sos | gemini-4-neon-xhigh | 17:44 | 17:46 | 2 min | 20 min | -18 | Persisted `_onlineNotifiedSosKeys` + `trackedAt` refresh (`46/46` pass) |
| H.3-3 | ⚠️ done with deviation | wh3-app-sos | gemini-4-neon-xhigh | 17:46 | 17:49 | 3 min | 20 min | -17 | Unawaited bounded `GET /live/sos/{id}` checks (`≤5`, `2 min` cooldown, `49/49`) |
| H.3-4 | ⚠️ done with deviation | wh3-web-sos | gemini-4-hydrogen-xhigh | 17:34 | 17:38 | 4 min | 20 min | -16 | `sessionStorage` SOS attempt persistence (`npm run check` 0/0, `38/38` + `6/6` pass) |
| H.3-5a | ✅ done | wh3-go-push | gemini-4-neon-xhigh | 17:34 | 17:41 | 7 min | 25 min | -18 | Internal `POST /live/push/stale` + GC disallowed host purge (`30/30` + `10/10` `-race`) |
| H.3-5b | ⚠️ done with deviation | wh3-web-server | gemini-4-hydrogen-high | 17:34 | 17:37 | 3 min | 12 min | -9 | `reportStalePushEndpoint` on 404/410 (`npm check` 0/0, `36/36` pass) |
| H.3-6a | ✅ done | wh3-app-sos | gemini-4-neon-xhigh | 17:49 | 17:52 | 3 min | 10 min | -7 | Lowercase `status` in `SosAlertModel.fromJson` (`116/116` + `249/249`, `0/0` analyze) |
| H.3-6b | ⚠️ done with deviation | wh3-scripts | gemini-4-carbon-high | 17:34 | 17:40 | 6 min | 15 min | -9 | `--pbf <missing> --seed-curated` non-overwrite guard (+ `cell_towers`, `85/85`) |
| H.3-6c | ✅ done | wh3-web-server | gemini-4-hydrogen-high | 17:37 | 17:39 | 2 min | 8 min | -6 | `GET /api/v1/live/sos/[id]` `60/min` limiter (`live_api.test.ts` `28/28`) |
| H.3-INT | ✅ done | wh3-integrator | gemini-4-neon-xhigh | 17:52 | 18:20 | 28 min | 30 min | -2 (`0.93×`) | All 8 checks PASS (Go `-race` 0 flakes; Go 26/26; web check 0/0; vitest 173+14/14 targeted 141/141; flutter 3538/1 skip; scripts 85/85) |

# Wave H.3 — verification (Claude Code + Sonnet subagents, 2026-11-24, fourth pass)

Report-only. HEAD still `a522f128`, `Podfile.lock` untouched (2026-11-20 02:17).

| Suite | Result |
|---|---|
| `go vet` + `go test -count=1 ./...` | all ok |
| `flutter analyze` | 185 info, 0 warnings, 0 errors (+1 info: `fake_async` not in pubspec, `safe_camera_test.dart`) |
| `flutter test` | 3538 passed, 1 skipped |
| `npm run check` | 0 / 0 |
| `vitest` | only known Node 22.14 baseline (sanitize_html, http) + timing flake `slope_aspect.test.ts` (<35 ms) — passes alone |
| `make scripts-test` | 85/85 |

| Task | Verdict |
|---|---|
| H.3-1 | done — `ref.listen(localeProvider, fireImmediately)` → `setChosenLocale`; heartbeat/SSE/BLE use `resolveAppLocale` |
| H.3-2 | done — `__trackedOnline` persisted, `trackedAt` refreshed, 24 h prune |
| H.3-3 | done — unawaited, ≤5/heartbeat, 2 min cooldown, in-flight dedupe |
| H.3-4 | **partial** — stored attempt never expires / never reset (see H.4-1) |
| H.3-5a / H.3-5b | done |
| H.3-6a / H.3-6b / H.3-6c | done (6b stricter than needed, see H.4-3) |

## Wave H.4 — fixes for Antigravity (tests first, same hard limits)

1. **H.4-1 Stale web SOS identity can swallow a new emergency** (`web/src/lib/emergency/sos_actions.ts`, navigate `+page.svelte`, `sos_modal_and_banner.test.ts`). Today: a POST that reached Go but timed out leaves `clientSosId`+secret in `sessionStorage` forever; a later SOS in the same tab reuses it, Go finds the row (`db/routes/trail_live.go:1129`), and if it is resolved/cancelled it stays terminal → no new alert. Fix: store `{identity, trailId, createdAt}`; reuse only if same trail and < 10 min old; `reset()` on own-SOS resolve/cancel (`handleResolveMySos`). Update the source-regex test that forbids `reset(`. Tests: expired / other-trail stored identity → new id; resolve → storage cleared.
2. **H.4-2 Internal `/live/push/stale` body cap** (`db/routes/trail_live.go:~1962`): `http.MaxBytesReader` 64 KiB like the public routes. Test: oversize body → 413/400.
3. **H.4-3 Scripts guard too strict** (`extract_romania_peaks.py:495`, `build_salvamont_ro.py:745`, `extract_romania_cell_towers.py:697`): refuse only when the existing count exceeds the seed count, so re-emitting the seed over a seed-only file works. Test for both cases.
4. **H.4-4 Small**: web `reportStalePushEndpoint` logs non-2xx and consumes the body (`device_identity.ts:292-306`); app `_verifyAbsentSosClosures` persists in a `finally` (`trail_live_service.dart:880-893`); `fake_async` → `dev_dependencies`.
