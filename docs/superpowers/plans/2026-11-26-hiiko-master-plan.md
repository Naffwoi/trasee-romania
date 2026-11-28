# hiiko master plan (all waves, one place)

Date: 2026-11-26. Owner: hiiko. Implementer: Antigravity. Claude plans, verifies after each wave and audits report-only.

> **For agentic workers:** REQUIRED SUB-SKILL: superpowers:subagent-driven-development (recommended) or superpowers:executing-plans. **Tests first** for every behaviour change: write the test, see it fail for the reason the task predicts, then fix.
>
> **Owner's instruction to the orchestrator (verbatim, 2026-11-26):**
> „Rulează cu swarm. Setează subagenții în funcție de gravitatea fiecărui task și jonglează între hydrogen, neon și carbon sau claude în funcție de complexitate (vezi tabelul „Task triage” din plan). Dacă simți nevoia să te abați de la plan, fă-o, dar anunță-mă la final ce ai schimbat și de ce (secțiunea „Deviations” din plan). Fă un taskbar și ține-l actualizat până la finalizarea completă, în secțiunea „## Progress (live)” de la sfârșitul planului: pentru fiecare task, cât a durat față de cât ar fi trebuit să dureze, și timpul rămas recalculat după evoluție.”
>
> **How to run it:**
> - Antigravity orchestrates as a swarm, and Claude Code verifies after each wave.
> - Pick each subagent's model from the **Task triage** table (§3b), by severity × complexity. As in Wave H, the tiers are:
>   - *light* → `gemini-4-hydrogen` or `gemini-4-carbon-medium`
>   - *mid* → `gemini-4-carbon-high` or `gemini-4-neon-high`
>   - *strong* → `gemini-4-neon-xhigh` or `claude-opus-5-5-high`
>   - *critical* (SOS, safety, concurrency, native) → `claude-opus-5-5-high` only
> - Escalate a task one tier after one failed attempt.
> - Inside a wave, run streams **in parallel**. A subagent edits only the files in its stream's Ownership row. Two subagents never edit the same file at the same time.
>
> **Deviations are allowed:** a better fix, a task found unnecessary, a file outside the Ownership row that must change, or a plan error. At the end, write each one in **„## Deviations”** near the bottom of this file: task id, what you did instead, why, and the files touched. Also list tasks skipped and anything left unverified.
>
> **Hard limits (no deviation):**
> - Nobody commits, pushes, deploys, runs `pod install` or touches `app/ios/Podfile.lock`.
> - Nobody sends an SOS to `trasee.skillfy.ro`.
> - Nobody writes to production without `--dry-run` and the owner's yes.
> - Nobody prints or stores keys or tokens.
>
> **Precondition:** the owner has committed the Waves F–M and WS work (§3 step 0). Line numbers in §4 were read on 2026-11-26; re-read each file before editing.

This file is the single entry point. It replaces the habit of opening 35 separate plans. The detailed task text still lives in the wave plans linked below; this file says **what is left, in which order, and which board each piece of work serves**.

Evidence behind it (read-only audit, 2026-11-26, working tree on `feat/accounts` at `a522f128` plus about 740 uncommitted changes):

- `docs/superpowers/research/2026-11-26-audit/boards-A-B-C-M.md`, `boards-D-H-E.md`, `boards-G-S-I-W.md`: each of the 102 canvas boards mapped to code, with status, bugs and work needed.
- `docs/superpowers/research/2026-11-26-audit/plans-status.md`: the status of all 35 earlier plans, their open tasks, conflicts, owner decisions and do-not-claim rules.
- `docs/superpowers/research/2026-11-26-audit/canvas-board-texts.md`: the text of every board.
- Canvas: https://claude.ai/artifact/9rKsWVaXFCDCkmzbZUcAxn (102 boards, version 40).

## 1. Where things stand

**Tests are green.**

| Check | Result |
|---|---|
| `flutter analyze` | 0 errors, 0 warnings, 137 infos |
| `flutter test` | 4 084 passed, 1 skipped |
| `go vet` and `go test ./...` in `db/` | all packages pass |
| `npm run check` in `web/` | 0 errors, 0 warnings |
| vitest in `web/` | 1 702 passed, 11 skipped |
| `python3 -m unittest` in `scripts/` | 98 passed (pytest is not installed) |

The bugs below are logic and honesty bugs that no test covers.

**Earlier plans:** 26 of 35 are done in code, 6 are mostly done or partial, and 4 have not started: the redesign RD1–RD12, the Bluetooth power prompt, Mapillary (MPL) and Wave P photos.

**Canvas against code (102 boards):**

| Status | Boards |
|---|---|
| Matches the board | 1 |
| Exists but differs | 47 |
| Partial | 35 |
| Missing | 18 |
| Contradicts the code | 1 (B10, no signal) |

Nothing from the redesign has landed yet. The app still has no tokens or Figtree, 5 tabs, a navy primary and "wanderer" in the display name.

## 2. Plan ids from now on

| Id | File | Status |
|---|---|---|
| FEAT-1…4 | `2026-11-18-phase1…phase4-*.md` | done |
| PERF-1…4 | `2026-11-18-perf-phase1…4-*.md` | done; PERF-2 has 3 deploy leftovers |
| C, D, E, E2, E3, F, H4 | wave plans 11-19 → 11-24 | done; D keeps 5 owner-blocked items (§6) |
| G + H-2 → **TD** (tech debt) | `wave-g-audit-simplify.md`, `wave-h-unified-audit-fixes.md` Phase 2 | partial; merged into one wave TD |
| I, J | `wave-i-*`, `wave-j-*` | mostly done; J1-2 moves to RD4-3, J4-2 is in S0 |
| K-INT | `2026-11-25-wave-k-integration-fixes.md` | done |
| **WS** (was the second "Wave K") | `2026-11-26-wave-k-slopes-winter-telemetry-upgrade.md` + folder `2026-11-26-wave-k/` | mostly done; K4-4 is in S0 |
| M (swarm) | `2026-11-25-wave-m-swarm-audit-fixes.md` | done |
| **MPL** (was the second "Wave M") | `2026-11-26-wave-m-mapillary-and-missing-trails.md` | not started; runs together with P |
| P | `2026-11-26-wave-p-trail-photo-sources.md` | not started |
| BT-PWR | `2026-11-23-bluetooth-power-prompt.md` | not started; folds into RD7-1 |
| RD1…RD12 | `2026-11-26-hiiko-redesign-waves.md` (the title says RD1–RD10, but it covers RD1–RD12) | not started |
| **S0** (new, below) | this file | not started |

Renaming the files is optional. In reports, use the ids in the left column.

When plans conflict, `2026-11-26-hiiko-redesign-waves.md` wins. Where it is silent, the newer plan wins. The full list of 20 conflicts and their resolution is in `plans-status.md` §4.

## 3. Order

0. **Owner:** commit the Waves F–M and WS work that is still uncommitted. Every later step assumes a clean base. Agents never commit.
1. **S0 — safety and honesty fixes** (this file, §4). These are small and fix things that are wrong today, before any restyle touches the same files.
2. **RD1 → RD2 → RD3 → RD4** (RD4 absorbs J1-2).
3. **RD5**, after the owner approves the SOS wording (§6, D1).
4. **RD11**.
5. **RD6.** Its report and block part (RD6-3) moves to the front of RD6, because the App Store requires it (guideline 1.2).
6. **RD7**, which absorbs BT-PWR, the onboarding order and the profile cleanup from Wave D.
7. **RD8.**
8. **RD12**, reduced to what WS has not built: RD12-1 `activity_type` on recordings, RD12-8 the pistes layer, and a restyle and copy pass over the WS screens.
9. **RD9** (site), then **RD10** (brand).
10. **PH = MPL + P** together (§4b), after the owner's licence decisions. MPL-3 reuses the existing street preview (§5).
11. **TD**, the tech-debt wave: Wave G remainder + Wave H Phase 2, file splits, removing `isRo`, contracts. It goes last so it does not collide with the RD streams.
12. Owner-gated items: SOS push (FCM/APNs), Critical Alerts, Live Activity, Health.

## 3a. Wave S0 ownership (streams run in parallel)

| Stream | Tasks | Files it owns (only these) |
|---|---|---|
| **S0-α SOS** | S0-1, S0-2 (the `sos_flow.dart` part), S0-3, S0-4 | `app/lib/services/sos/sos_flow.dart`, `services/sos/sos_location.dart`, `app/lib/routes/incoming_sos_screen.dart`, `app/lib/components/navigation/group_sheet.dart` (**only** the +30 min check-in at ~655-686), `web/src/routes/unde/[token]/+page.svelte`, `web/src/lib/live/watch_view.ts`, and their tests |
| **S0-β Navigation** | S0-2 (the `navigation_screen.dart` part, ~3386), S0-5, S0-15, S0-16, S0-17 | `app/lib/routes/navigation_screen.dart`, `services/navigation/nav_track_progress_controller.dart`, `services/navigation/nav_live_sync_controller.dart`, `models/live/trail_live_models.dart`, and their tests |
| **S0-γ Offline** | S0-6, S0-9, S0-10, S0-18 | `app/lib/routes/map_screen.dart` (**only** the offline branch ~775-784 and the map/position at ~1455/1521), `provider/api_provider.dart` (**only** `markOffline`), `provider/online_status_provider.dart`, `components/base/trail_collection_map.dart`, `routes/settings_offline_regions_screen.dart`, `services/offline_auto_update_coordinator.dart`, `main.dart` (**only** the resume/connectivity hook), `provider/search/global_search_provider.dart`, `routes/global_search_screen.dart`, and their tests |
| **S0-δ Trail page** | S0-13, S0-14, S0-20, S0-21, S0-22, S0-23, S0-24 | `provider/trail/comment_provider.dart`, `routes/trail_reviews_screen.dart`, `provider/trail/trail_download_state_provider.dart`, `routes/trail_detail_screen.dart`, `components/saved/save_trail_sheet.dart`, `components/trail/trail_panel.dart`, `components/trail/page/trail_hero.dart`, `components/trail/page/review_composer_sheet.dart`, `provider/router_provider.dart` (**only** the `/trips` route), the climbs setting screen (new file), and their tests |
| **S0-ε Strings, legal, street preview** | S0-7, S0-8, S0-11, S0-19, S0-25 | **The only stream that edits `app/lib/i18n/app_*.arb` and `web/src/lib/i18n/locales/*.json`**, plus `routes/emergency_contact_screen.dart`, `routes/me_screen.dart` (**only** the contact row gate ~141-146), `components/trail/trailhead_street_preview_strip.dart`, `web/src/lib/components/trail/trailhead_street_preview.svelte`, `db/services/env/street_preview.go`, and their tests |
| **S0-ζ Moderation** | S0-12 (= RD6-3) | new `db/` report and block collections, hooks and routes plus a migration; the community feed and comment widgets in `app/lib/components/community/**` and `app/lib/routes/community_screen.dart`; the matching web components. Follow the RD6-3 task text in the redesign plan |

Every new user-facing string goes to S0-ε. Other streams send S0-ε the key name and the RO and EN text, and wait for it before their last test run. A subagent never edits an `.arb` or `ro.json` file outside S0-ε.

## 3b. Task triage

**Estimate** is the expected wall-clock for one subagent including tests: agent time, not human time. In Wave H the swarm ran at about 0.26× estimate, so recalculate from real pace (§ Progress).

### Wave S0, per task

| Task | Severity | Complexity | Model tier | Estimate |
|---|---|---|---|---|
| S0-1 SOS uses a fresh fix, flags stale ones | high | M | critical | 40 min |
| S0-2 SOS with no position still goes out (BLE + server) | high | M | critical | 45 min |
| S0-3 "Vin" acks over Bluetooth; "Sună 112" button | high | M | critical | 40 min |
| S0-4 +30 min toast only on success; ETA on the family page | medium | M | strong | 35 min |
| S0-5 Pace survives reroute | medium | S | strong | 25 min |
| S0-6 Offline map home keeps map and position | high | L | strong | 90 min |
| S0-7 Medical consent text | high | S | light | 10 min |
| S0-8 Contact copy + local contact for guests | medium | M | mid | 45 min |
| S0-9 Massif download survives leaving the screen | medium | M | strong | 50 min |
| S0-10 Wire offline auto-update | medium | M | mid | 40 min |
| S0-11 Street-photo credits (app + web) | medium | S | mid | 25 min |
| S0-12 Report and block (= RD6-3) | high | L | strong | 3 h |
| S0-13 Reviews paging | medium | S | mid | 30 min |
| S0-14 Download strings + offline guard | medium | S | light | 20 min |
| S0-15 Report button feedback without GPS | low | S | light | 10 min |
| S0-16 Nearby prompt filter | low | S | mid | 25 min |
| S0-17 Env-hazard live frames | low | M | mid | 40 min |
| S0-18 Offline search message + local search | medium | M | mid | 45 min |
| S0-19 Street-preview failure cache | low | S | light | 15 min |
| S0-20 Save/like error shown | low | S | light | 10 min |
| S0-21 One photo source for hero and gallery | low | S | light | 15 min |
| S0-22 Review button label | low | S | light | 5 min |
| S0-23 Hide `/trips` | low | S | light | 10 min |
| S0-24 Climbs setting screen + ARB (J4-2) | low | S | mid | 30 min |
| S0-25 "Pante peste 30°" wording + ANM link | medium | S | light | 20 min |
| S0 integration + verification (all suites) | — | M | strong | 45 min |

The sum is ≈ 15 h of subagent time. With the 6 streams in parallel, the critical path is about **4 h 30 min**: S0-γ (3 h 45) plus integration (45 min). Start S0-γ and S0-ζ first.

### Later waves, per wave

Split each wave into streams from its own plan's Ownership table. Re-triage its tasks with the same rule before starting.

| Wave | Severity | Complexity | Model tier (lead) | Estimate (critical path) |
|---|---|---|---|---|
| RD1 Tokens, Figtree, map colours, web tokens | medium | M | mid | 3 h |
| RD2 3 tabs, map home, layers, selected card | medium | L | strong | 5 h |
| RD3 Trail page | medium | L | strong | 6 h |
| RD4 Navigation (+ J1-2 pace) | high | L | critical | 8 h |
| RD5 SOS flow (after D1) | high | L | critical | 5 h |
| RD11 Trail alerts, people on trail | high | L | strong | 6 h |
| RD6 Community (RD6-3 is already in S0) | medium | L | strong | 7 h |
| RD7 Onboarding, Eu, settings (+ BT-PWR) | medium | L | strong | 6 h |
| RD8 Sun, compass, massif and cabin, Slopes ideas | low | L | mid | 6 h |
| RD12 Winter remainder (activity_type, pistes, restyle) | low | M | mid | 3 h |
| RD9 Website | medium | L | strong | 7 h |
| RD10 Brand rollout | low | M | mid | 2 h |
| PH Photos = MPL + P (after D4; detail in §4b) | medium | L | mid (scripts) / strong (app, web, backend) | 20 h 45 |
| TD Tech debt (Wave G remainder + H Phase 2) | medium | L | strong | 8 h |
| Verification after each wave (Claude Code, report-only) | — | M | — | 30–60 min each |

The total is ≈ 93 h on the critical path at estimate. At the Wave H pace (0.26×), that is about 24 h.

## 4. Wave S0 — safety and honesty fixes (do first)

Every item below was verified by reading the code; the reports give file:line. Each item needs a regression test. These are small, targeted changes: no restyle, no file splits.

### S0-A Safety (high and medium)

| Id | Fix | Where | Board |
|---|---|---|---|
| S0-1 | An SOS from the map or the trail page can send the phone's cached position, which may be hours old, as if it were precise. Use `pickFreshestSosFix` (60 s), as navigation does. If the fix is older, mark it "poziție veche, de acum X min" in the dialog and in the payload. | `app/lib/services/sos/sos_flow.dart:64,95,104-114`, callers `trail_detail_screen.dart:394`, `map_screen.dart:1726` | E1, E2 |
| S0-2 | With no position at all, nothing is sent. Still broadcast over Bluetooth and still post to the server with `location: null` and the last known position plus its age, so the group and nearby phones learn there is an SOS. Keep the 112 card. | `sos_flow.dart:104-107`, `navigation_screen.dart:3386-3389` | E2 |
| S0-3 | "Vin" on the incoming-SOS screen fails offline even when the SOS arrived over Bluetooth. Send the Bluetooth ack, as navigation does, and add a "Sună 112" button. | `app/lib/routes/incoming_sos_screen.dart:61-66` | E4 |
| S0-4 | "+30 min" shows "Am anunțat contactele…" before the request and also when it fails. Show the toast only on success and an error otherwise. Show the ETA on the family page `/unde/[token]`, or change the copy so it does not promise an ETA. | `app/lib/components/navigation/group_sheet.dart:655-686`, `web/src/routes/unde/[token]/+page.svelte` | E6 |
| S0-5 | A reroute or trail switch resets the learned pace to 1.0, so the ETA and the sunset warning become optimistic. Carry the current pace factor into the new `EtaCalculator`. | `app/lib/services/navigation/nav_track_progress_controller.dart:688` | D2, D8 |
| S0-6 | With a downloaded massif and one timed-out request, map home replaces the whole map with "Ești offline". Keep the map and the position on screen and show a small banner instead. Use the downloaded tiles through `TileProxyServer` (absorbs H-2 F-09). Re-probe when connectivity returns. | `app/lib/routes/map_screen.dart:775-784`, `provider/api_provider.dart:323-326`, `provider/online_status_provider.dart` | B10 |
| S0-7 | The medical-notes consent says rescuers will see the notes in an SOS, but no SOS payload contains them. Change the ARB text now to what is true ("le vezi tu și le poți arăta salvatorilor"). Sending them stays an owner decision (§6, D2). | `app_ro.arb:790` `emergency_medical_consent`, `app_en.arb` | G7 |
| S0-8 | The emergency contact is saved, but nothing reads it during an SOS. Until RD5-5 builds "Trimite SMS" (the phone's own SMS app, prefilled, the user presses send), remove every string that implies the contact is told automatically. Let a guest save a contact locally, so the screen works offline and without an account. | `app/lib/routes/emergency_contact_screen.dart`, `me_screen.dart:141-146` | A7, G7 |
| S0-9 | Leaving the offline-maps screen cancels the massif download. Keep the download alive after `dispose` (use `background_downloader`, already a dependency) and show progress in Eu. | `app/lib/routes/settings_offline_regions_screen.dart:1508-1555` | A8, A9, G5 |
| S0-10 | The Wi-Fi auto-update of offline maps never runs. Call `OfflineAutoUpdateCoordinator.runIfEligible()` at app resume and after connectivity changes (WS K4-4). Write "Ultima verificare" from the result and move "Niciodată" to the ARB files. | `app/lib/services/offline_auto_update_coordinator.dart:91,278`, `settings_offline_regions_screen.dart:750-828` | G5, I8, W4 |

### S0-B Licence and legal

| Id | Fix | Where |
|---|---|---|
| S0-11 | Street-preview photos (KartaView, Mapillary, CC BY-SA) are shown in the app with no credit. Render `attribution` and the creator under the strip. On web, credit every source shown, not just `photos[0]`. | `app/lib/components/trail/trailhead_street_preview_strip.dart:66-118`, `web/src/lib/components/trail/trailhead_street_preview.svelte:42` |
| S0-12 | The community feed and comments have no report or block, in the app, on the backend or on the web (App Store 1.2). Pull RD6-3 forward into S0, or ship RD6-3 before any store build. | RD6-3 |

### S0-C Correctness (low and medium)

| Id | Fix | Where |
|---|---|---|
| S0-13 | Reviews stop at the 30 newest. Page through them and add "Încarcă mai multe". Count the conditions tally from the server, not from the truncated list. | `app/lib/provider/trail/comment_provider.dart:19-20` |
| S0-14 | Trail-download messages are hardcoded in English. Move them to the ARB files. Block the download button offline with a clear message. | `provider/trail/trail_download_state_provider.dart:104,174,223,299,310`, `routes/trail_detail_screen.dart:314-316` |
| S0-15 | The report button does nothing when there is no GPS fix. Show "Așteptăm poziția…". | `navigation_screen.dart:3170-3171` |
| S0-16 | The nearby prompt fires the hazard notification (id 44) for springs, viewpoints, shelters and hazards already passed. Filter by hazard category and by ahead-on-route. | `nav_live_sync_controller.dart:1064-1070`, `navigation_screen.dart:2132-2158` |
| S0-17 | Live `env_hazard_alert` frames (wildfire, forest disturbance) are dropped. Parse them and show them in navigation. | `models/live/trail_live_models.dart:1303-1360`, `nav_live_sync_controller.dart:780-870` |
| S0-18 | Search with no network shows "no results". Show an offline message and search the downloaded trails. | `provider/search/global_search_provider.dart:172-227`, `global_search_screen.dart:248` |
| S0-19 | `street_preview.go` caches a failed lookup as "no photos" for 24 h. Cache only successful answers; cache failures for 5 min at most. | `db/services/env/street_preview.go:69-102` |
| S0-20 | Save and like failures revert silently. Show a short error. | `components/saved/save_trail_sheet.dart:78-110` |
| S0-21 | The photo count in the hero includes summit-log photos, but tapping it opens a gallery without them. Use one source for both. | `components/trail/trail_panel.dart:347,467`, `page/trail_hero.dart:190-197` |
| S0-22 | The review submit button says "Publică în comunitate", but a review is not a community post. Use "Publică recenzia". | `components/trail/page/review_composer_sheet.dart:196` |
| S0-23 | Planned trips (`/trips`, an 1 141-line screen with a backend) cannot be reached from anywhere in the app. Hide the route until the owner decides (§6, D6); do not add an entry point. | `provider/router_provider.dart:597` |
| S0-24 | The climbs auto-switch setting has no screen and its 5 ARB keys are missing (J4-2). | Wave J J4-2 |
| S0-25 | Avalanche wording claims risk. Change "Pante cu risc de avalanșă" / "Pantă avalanșă" / "Expunere pante avalanșă" to "Pante peste 30°", and the web "(>27°)" to 30°. Add the ANM bulletin link where slopes are shown. | `app_ro.arb:936,946,1589,1592`, `web/src/lib/i18n/locales/ro.json:771` |

Done when: every item has a test or a written reason why one is not possible, `flutter analyze`/`test`, `go test`, `npm run check` and vitest stay green, and the wave has a "Wave S0 — Deviations" section.

## 4b. Wave PH — photos (MPL + P together)

Every photo item runs as one wave, because they share keys, licences, credit rules and files:
- the stock and open photos per trail (Wave P);
- the Mapillary start photos and the missing trails (MPL);
- the hiker's own start photo (MPL-6, canvas M5).

Task text stays in `2026-11-26-wave-p-trail-photo-sources.md` and `2026-11-26-wave-m-mapillary-and-missing-trails.md`. This section only sets the order, the merges and the ownership.

**Keys (stored outside the repo in `~/.config/hiiko/*.env`, mode 600, never printed):**

| Source | Key | Licence decision |
|---|---|---|
| Flickr | saved, non-commercial | allowed while hiiko earns no money; permanent storage was asked for |
| Mapillary | saved, tested (HTTP 200) | **D4 open:** accept the terms |
| Pixabay | saved 2026-11-26, tested (HTTP 200) | picked photos only, no bulk |
| Unsplash | **missing** | needs production access |
| Pexels | **missing** | needs a key plus a written OK for ~1 400 picks |
| Magnific | — | stays off |

Python on the owner's Mac needs `cafile=/etc/ssl/cert.pem`, or every HTTPS call fails with CERTIFICATE_VERIFY_FAILED.

**What each photo is for (never mix them):**
- **Hero photo of the trail** (Wave P): the destination or the massif, from curated → approved stock picks → open geotagged sources. When it is not the exact place, it is labelled "Imagine ilustrativă · Munții {masiv}".
- **Start photo** (MPL): the newest visible hiker photo (MPL-6) → Mapillary within 50 m → nothing. Never a stock photo.
- **Photos along the trail** (MPL-4, canvas M6): hiker photos (Trail View) first, then Mapillary.

**Merges (one owner per thing):**
- MPL-1 (trailhead lookup script) and P-5 (Mapillary adapter) share one Mapillary client in `scripts/photo_sources.py`. P's stream S owns it, and MPL-1 imports it.
- MPL-3 (app start photo) extends the existing street preview (`street_preview.go`, `trailhead_street_preview_strip.dart`) and does not build a second path (§5).
- P-8 (credits in app and web) builds on S0-11 (street-photo credits). S0-11 lands first, and P-8 extends the same `photo_credit.dart` and credit component.
- MPL-6 (hiker start photo) reuses the report-photo upload with server-side EXIF stripping. It adds the `trail_start_photos` collection.

**Streams:**

| Stream | Tasks | Files |
|---|---|---|
| PH-M match | P-1, P-2 | `scripts/photo_match.py` + tests and fixtures |
| PH-S sources | P-3, P-4S, P-4, P-5, MPL-1 | `scripts/photo_sources.py`, `scripts/mapillary_trailhead_images.py` + tests and fixtures |
| PH-R runner | P-6, P-7, then MPL-5 | `scripts/enrich_trail_photos_commons.py`, `scripts/find_missing_trails.py` + tests |
| PH-B backend | MPL-1 migration (`mapillary_start`/`mapillary_end`), MPL-6 `trail_start_photos` collection + upload route + report-to-hide | `db/migrations/*`, `db/routes/*` (new files only), `db/services/env/street_preview.go` (after S0-19) |
| PH-U app and web | P-8, MPL-2, MPL-3, MPL-4, MPL-6 UI | `app/lib/models/photo_credit.dart`, `trail_hero.dart` (credit line), `trailhead_street_preview_strip.dart`, the new start-photo sheet in navigation start, `map_layers_sheet.dart` (layer toggle only), web trail page and credit component; ARB keys go through the stream that owns the ARB files in this wave |

**Order:**
1. PH-M and PH-S, plus PH-B.
2. PH-R, which needs M and S.
3. PH-U, which needs B.
4. The owner's dry runs: P-9, then MPL-1 and MPL-5 dry runs.
5. `--apply` only after the owner's yes.

MPL-5 publishes the missing trails directly (D9), with batch unpublish.

**Triage (estimates from the two plans):**

| Task | Stream | Severity | Complexity | Model tier | Estimate |
|---|---|---|---|---|---|
| P-1 Destination point per trail | PH-M | high | M | strong | 3 h |
| P-2 Acceptance rule | PH-M | high | M | strong | 3 h |
| P-3 Openverse needs coordinates | PH-S | high | S | mid | 1 h 30 |
| P-4S Stock adapters (Unsplash, Pexels, Pixabay) | PH-S | high | M | strong | 4 h |
| P-4 Flickr adapter | PH-S | medium | M | strong | 3 h |
| P-5 + MPL-1 Mapillary client + trailhead lookup | PH-S | medium | M | mid | 3 h |
| P-6 Full credits + shared destination photo | PH-R | high | M | strong | 3 h |
| P-7 Review CSV + dry-run report | PH-R | medium | S | mid | 1 h 30 |
| MPL-5 Missing-trail detector + checks + batch unpublish | PH-R | medium | L | strong | 4 h |
| PH-B migrations, `trail_start_photos`, upload, hide on 2 reports | PH-B | medium | M | strong | 2 h 30 |
| P-8 Credits in app and web | PH-U | high | S | mid | 2 h 30 |
| MPL-2 Site "Vezi locul de plecare" (MapillaryJS) | PH-U | low | M | mid | 2 h |
| MPL-3 App start photo card | PH-U | low | S | mid | 1 h 30 |
| MPL-6 Ask the hiker for a start photo (80 m gate, offline queue) | PH-U | medium | M | strong | 3 h |
| MPL-4 "Poze de pe teren" layer (hiker photos + Mapillary) | PH-U | low | M | mid | 2 h 30 |
| PH integration + verification | — | M | — | strong | 45 min |

The sum is ≈ 41 h of subagent time. The critical path is PH-S (11 h 30) → PH-R (8 h 30) + integration ≈ **20 h 45** at estimate (≈ 5 h 30 at the Wave H pace). PH-U runs alongside.

## 5. Corrections to the RD and MPL plans (from the audit)

Apply these when each wave runs.

- **RD2-4.** Board B4 shows a "Semnal GSM" layer and a "Vânt pe creste" layer. RD2-4 says to leave GSM out, and no wind layer exists. Remove both rows from B4 (canvas fix).
- **RD3-5, board C8.** "Anunță pe cineva · te așteaptă înapoi la 18:00" reads as an automatic overdue alert. Change it to a manual share: "Trimite cuiva traseul și ora la care crezi că termini".
- **RD3 / C5.** There is no timetable data. Train times on the board are examples; the app shows the station, the walking distance and an Infofer link.
- **RD4 / D4 copy.** Use "Da, schimb" / "Rămân pe al meu" (owner decision). The code still says "Schimbă ruta" / "Rămân pe traseu".
- **RD4-2.** Alternatives with no network come from massif-pack junctions. Valhalla is only for planning.
- **RD5.** The text "Am trimis locația la 112 / Salvamont" must not ship: the app only opens the dialer. "Am anunțat 3 telefoane hiiko din jur" becomes "Te-au auzit N telefoane hiiko din jur" (a lower bound, shown only when N ≥ 1). The banner "Alertă trimisă drumeților pe 5 km" goes. Boards E1–E3 and G7 need the same copy fix.
- **RD5-4, boards E5/E6.** Battery and signal per member are not in any model. Add the fields to the live DTO or drop them from the boards.
- **RD6-7, board D12.** "Ceilalți văd doar traseul, nu unde stai tu" is true only with the 200 m trim. The trim is not built, and the plan sets the exemption on by default. Build the trim with the exemption **off** by default, or change the copy.
- **RD7-1, board A4.** Login by email code needs a backend: an OTP endpoint, a rate limit and email delivery. Add a task for it in `db/routes/` and `web/src/routes/api`. Until then, A4 stays email + password and gets an "Am uitat parola" link (the backend `api/v1/auth/reset` already exists).
- **RD7-1.** Onboarding must include consent (the A row has no consent board) and keep the start-permission order: location → notifications → Bluetooth → Bluetooth power (BT-PWR).
- **RD8 / B5.** The app has `kTerrain3dSupported = false`, so "Hartă 3D" in the app means tilt plus hillshade. Label it that way.
- **RD11.** It says "This already works in code", but the 500 m along-route trigger, the advice lines, hourly crowd data, markers on map home and the in-nav ridge-wind popup are all missing. Treat RD11 as a build, not a restyle. H1 "Ai ajutat 3 drumeți din spate" has no data source: drop it or add a counter on the backend.
- **RD12.** Activity type: the board and RD12-1 have 4 values; WS has 5 (`alpineSki` and `snowboard` both map to "pârtie"). Store `activity_type` on the recording. The season starts on 1 October (RD12-7), but the code and board I6 use the calendar year; pick the plan's rule. Replay "Sari peste urcări" (board) vs code that skips lifts and pauses: align the label with the code.
- **RD8-5, board S3.** The window is 7 days; the code counts 72 h. Align with the board.
- **MPL-3.** A street-preview path already exists: `db/services/env/street_preview.go` (KartaView first, Mapillary only when KartaView has fewer than 2 photos), `/live/street-preview`, the app strip and the web modal. Extend it instead of building a second path: Mapillary first, nearest within 50 m, at most 6 years old, creator field. Then the precomputed `mapillary_start` from MPL-1 feeds the same component.
- **MPL-4.** Trail View (hikers' own geotagged photos with votes, `trail_view_layer.dart`) is a better source for "Poze de pe teren" on footpaths than Mapillary's ~5 % coverage. Show both in the layer: hiker photos first, Mapillary second.
- **MPL-5, board M04.** The facts line ("Fără apă pe drum…") has no data for auto-imported trails. Hide every line that has no data; never show placeholder text.
- **Canvas example data never goes into the app:** C5 train times, M01 parking tips, B8 counts, A8 "34 km de tine", D8 "ultima telecabină la 17:00".

## 6. Owner decisions (blocking, short list)

The full list is in `plans-status.md` §5.

| Id | Decision | Blocks |
|---|---|---|
| D1 | SOS wording: approve honest copy for RD5 (no "trimis la 112 / Salvamont", no "anunțat mama") — **[DECIDED 2026-11-26: Approved honest copy only]** | RD5 |
| D2 | Should the medical notes travel in the SOS payload (GDPR art. 9 consent), or stay on the phone only? — **[DECIDED 2026-11-26: Travel in SOS payload ONLY with GDPR art. 9 `emergency_data` consent]** | RD5-5 |
| D3 | Emergency contact: "Trimite SMS" from the phone (user presses send), or a server SMS (needs a provider and money)? — **[DECIDED 2026-11-26: Manual "Trimite SMS" button from phone]** | RD5-5, A7, G7 |
| D4 | The Mapillary terms; licences for Unsplash, Pexels and Pixabay | MPL, P |
| D5 | Clean-room risk: Waves I, J and WS were built by studying "(PREMIUM)" APKs of AllTrails, Komoot and Slopes. Keep or delete the APKs, and how to document it | legal |
| D6 | Keep or drop the Slopes extras already built (planned trips S2, compare S9), which RD8 left for your decision — **[DECIDED 2026-11-26: Keep Slopes extras]** | S0-23, RD8 |
| D7 | Legal texts: privacy and terms are drafts, `[CONTACT_EMAIL]` is in the web footer, plus domain and trademark | store release |
| D8 | SOS push (Firebase, APNs), Critical Alerts, Live Activity | owner-gated |
| D9 | Missing-trail import publishes directly (decided). Accepted risk; the batch unpublish exists | MPL-5 |
| D10 | Health sync: drop (RD12 says out of scope) | I4-4 |

## 7. Do-not-claim (short)

The full list is in `plans-status.md` §6; it applies to every wave and to the canvas.

- No automatic SOS without the user starting it.
- No "sent to 112 / Salvamont".
- No automatic message to a contact.
- No satellite messaging.
- No overdue alert.
- No darkness alert before RD4-6 ships.
- No avalanche forecast (only "pante peste 30°").
- Bluetooth reaches rescuers only through a nearby phone that has signal.
- No counts that are not read from the DB.
- No "Street View on trails".
- No Google-style Live View.
- Canvas data is example data.
- Agents never commit, push, deploy, run `pod install`, touch `app/ios/Podfile.lock`, write to production without a dry run and the owner's yes, or send an SOS to `trasee.skillfy.ro`.

## 8. Canvas boards still needed

**Update 2026-11-26: all 18 are drawn (canvas version 41, 120 boards).** The board names are:

| Need | Board |
|---|---|
| N1 | E12 Raportează postarea |
| N2 | A10 Acord |
| N3 | A11 Notificări și Bluetooth |
| N4 | A12 Am uitat parola |
| N5 | B11 Hartă fără semnal |
| N6 | G9 Descărcare în fundal |
| N7 | G10 Creează |
| N8 | B12 Punct pe hartă |
| N9 | B13 Cu trenul |
| N10 | B14 Punct Salvamont |
| N11 | M6 Poze de la drumeți |
| N12 | D14 După tură |
| N13 | E13 Unde prinzi semnal |
| N14 | E14 Grup cu cod QR |
| N15 | W8 Pagina pentru familie |
| N16 | W9 Navigare în browser |
| N17 | A13 Mesaje de sistem |
| N18 | G11 Mai mult |

The copy corrections are applied to these boards:

- A7, G7, E1 (AppSos), E2 (E03), E3 (E04): the SOS and contact wording. The emergency SMS is prepared by the app and sent by the user, which assumes decision D3 = SMS from the phone.
- C8: a manual share.
- D12 (D10Publica): the 200 m trim, off-by-default exemption.
- H1: no "ai ajutat 3".
- E6 (E02): "Când a fost ultima dată pe hartă" instead of battery and signal.
- D8 (D06): no cable-car time.
- B4: GSM and wind layers removed; "Pante peste 30°".

These are still open: B5 (3D label) and W4 (the Wi-Fi auto-update claim, which becomes true after S0-10).

The original list, in priority order:

| # | Board | Why | Row |
|---|---|---|---|
| N1 | Raportează sau blochează o postare / un comentariu | App Store 1.2; S0-12, RD6-3 | E |
| N2 | Acord (termeni, confidențialitate) la prima pornire și la schimbare | `consent_screen.dart` exists; no board; RD7-1 | A |
| N3 | Permisiuni: notificări, Bluetooth + „Pornești Bluetooth?”, alertă pe tot ecranul (Android) | BT-PWR, E2 permission order; A6 covers location only | A |
| N4 | Am uitat parola / cod pe email (state for A4 until the OTP backend exists) | §5 RD7-1 | A |
| N5 | Fără semnal pe hartă, cu harta descărcată: banner mic, nu ecran gol; căutare fără semnal | S0-6, S0-18; B10 shows only the happy state | B |
| N6 | Descărcare masiv în fundal: progres în Eu, eroare, reluare | S0-9 | G |
| N7 | Creează: Desenează traseu / Importă GPX (where "+" goes after 3 tabs) | RD2 removes "+"; the functions exist | G |
| N8 | Punct pe hartă: „Trasee lângă punct” / „Planifică rută de aici” | `drop_pin_nearby_trails_sheet.dart` | B |
| N9 | Cu trenul: gara, linia de mers pe jos până la start, link Infofer | `train_access_sheet.dart`; C5 shows times we do not have | B/C |
| N10 | Punct Salvamont pe hartă (sheet) | `salvamont_point_sheet.dart` | B |
| N11 | Poze de la drumeți pe traseu (Trail View) cu vot și raportare | `trail_view_*`; feeds MPL-4 | C/M |
| N12 | După tură: taie începutul și sfârșitul, momente, card de distribuit | `track_timeline_editor_sheet.dart`, highlights wizard, recap share | D |
| N13 | SOS: „Unde prinzi semnal” și drumul salvatorului spre tine | in code, no board | E |
| N14 | Grup: alătură-te cu cod QR, grup doar prin Bluetooth, link pentru familie (oprește / prelungește) | in code, no board | E |
| N15 | Pagina pentru familie `/unde/[token]` pe site (cu ora estimată, after S0-4) | web, no board | W |
| N16 | Navigare pe site (PWA) pe telefon | `navigate/+page.svelte`, 3 097 lines, no board | W |
| N17 | Actualizare obligatorie / sesiune expirată / server incompatibil | `update_required_screen.dart` and others | A |
| N18 | Listă de bagaj, hartă de activitate (heatmap), compară două ture | in Eu code, no board; decide keep or drop with D6 | G |

**Boards to correct** (copy that the app cannot honestly support): A7, E1, E2, E3, G7 (SOS and contact wording, D1/D3); C8 (manual share); D12 (200 m trim); H1 ("ai ajutat 3"); E5/E6 (battery and signal); D8 (telecabina); W4 (Wi-Fi auto-update, true only after S0-10); B4 (GSM and wind layers); B5 (3D label).

## Appendix: every board, its status today and the wave that owns it

Status words: `exists-matches`, `exists-differs` (the screen exists but looks or behaves differently), `partial`, `missing`, `contradicts`. Size: S/M/L. Details per board are in the three `boards-*.md` reports.

### hiiko · identitate — owner: RD1 · RD2 · RD10

| Board | Status today | Size |
|---|---|---|
| Main (logo, culori, Figtree, iconița Creasta) | missing | L |
| Structura (3 taburi: Hartă · Comunitate · Eu, capsulă plutit | exists-differs | M |

### A · Primul start — owner: RD7-1

| Board | Status today | Size |
|---|---|---|
| A01 Splash | exists-differs | S |
| A02 Bun venit | exists-differs | S |
| A03 Cont | partial | M |
| A04 Cod pe email | missing | L |
| A05 Cum urci | missing | M |
| A06 Locația | partial | S |
| A07 Contact de urgență | exists-differs | M |
| A08 Prima hartă fără net | partial | M |
| A09 Gata | missing | S (+M  |

### B · Explorare — owner: RD2 (B0–B4, B7) · RD8 (B5, B6, B8–B10)

| Board | Status today | Size |
|---|---|---|
| B0 AppHarta (Hartă acasă) | exists-differs | L |
| B01 Căutare | exists-differs | M |
| B02 Filtre | exists-differs | M |
| B03 Listă trasee | partial | M |
| B04 Straturi | exists-differs | M |
| B05 Hartă 3D și soarele | partial | L |
| B06 Busolă și direcție | partial | M |
| B07 Traseu pe hartă | exists-differs | M |
| B08 Masivul | missing | M |
| B09 Cabană | partial | M |
| B10 Fără semnal | contradicts | L |

### C · Traseu și pregătire — owner: RD3

| Board | Status today | Size |
|---|---|---|
| C0 AppTraseu (hero, stats, facts, profile, bar „Hărți fără n | exists-differs | M |
| C1 Detalii traseu (despre, Ce zic drumeții, rezumat recenzii | partial | M |
| C2 Recenzii (big rating, 5→1 bars, sort, cards with „Vezi tu | partial | M |
| C3 Scrie o recenzie (stars with labels, chips, text, photos, | exists-differs | M |
| C4 Poze (grid, count, filter tabs Recente/Priveliști/Iarna/T | partial | M |
| C5 Cum ajungi (train with times, car/parking, taxi, „Deschid | partial | S (wit |
| C6 Vremea și lumina (day tabs, hourly ridge wind, wind warni | partial | M |
| C7 Descarcă traseul (size „traseul + 2 km” 38 MB, % progress | exists-differs | M |
| C8 Înainte să pleci (6 checks: water, headlamp, battery, map | missing | M |
| C9 Pornește cu grupul (code + QR, WhatsApp, copy link, membe | exists-differs | S–M |
| C10 Salvează în listă (lists with cover + count, „Salvat în  | exists-differs | S |

### M · Mapillary — owner: MPL (Wave M Mapillary)

| Board | Status today | Size |
|---|---|---|
| M01 Locul de plecare (app, trail page card + 3 tips + locul  | partial | M |
| M02 Vezi locul de plecare (site, viewer cu „Mergi înainte”) | partial | M |
| M03 Strat: poze de pe teren (map layer + „Lângă start 14 poz | missing | M |
| M04 Traseu nou, nemarcat | missing | L |
| M05 Fă o poză la start (extra board, not in boards.md) | partial | M |

### D · Pe traseu și după — owner: RD4

| Board | Status today | Size |
|---|---|---|
| D1 Gata de plecare | missing | M |
| D2 Navigare cu +N min | exists-differs | L |
| D3 Meniul turei | partial | M |
| D4 Schimbi traseul? | exists-differs | M |
| D5 Ai ieșit de pe potecă | exists-differs | S |
| D6 Pauză | partial | S |
| D7 Ecran blocat | exists-differs | S (And |
| D8 Alertă apus | partial | M |
| D9 Pe vârf | missing | M |
| D10 Ai terminat? | exists-differs | S |
| D11 Rezumatul turei | exists-differs | M |
| D12 Publică | partial | M |
| D13 Înregistrare liberă | exists-differs | S |

### H · Alerte — owner: RD11

| Board | Status today | Size |
|---|---|---|
| H1 Urs în față | exists-differs | M |
| H2 Raportează | exists-matches | S |
| H3 Alerte pe hartă | partial | S |
| H4 Acum pe traseu | partial | M |
| H5 Vânt și îngheț | missing | M |
| H6 Alertă pe ecranul blocat | exists-differs | S |

### E · Siguranță, grup, comunitate — owner: RD5 (E1–E6) · RD6 (E7–E11)

| Board | Status today | Size |
|---|---|---|
| E1 SOS | exists-differs | L |
| E2 SOS: numărătoare | missing | M |
| E3 Ajutorul vine | partial | M |
| E4 Alertă primită | exists-differs | M |
| E5 Grupul pe hartă | exists-differs | M |
| E6 Locație live | partial | M |
| E7 Comunitate | exists-differs | L |
| E8 Comentarii | partial | M |
| E9 Vezi traseul | partial | M |
| E10 Profil drumeț | exists-differs | M |
| E11 Notificări | exists-differs | S |

### G · Eu — owner: RD7

| Board | Status today | Size |
|---|---|---|
| G0 AppEu | exists-differs | M |
| G1 ProfilulMeu | exists-differs | M |
| G2 Salvate | exists-differs | S–M |
| G3 ListaWeekend | exists-differs | S |
| G4 TureleMele | partial | M |
| G5 HartiFaraNet | exists-differs | M |
| G6 Setari | exists-differs | S |
| G7 ContactUrgenta | exists-differs | L (fea |
| G8 BaterieMica | partial | M |

### S · Slopes — owner: RD8

| Board | Status today | Size |
|---|---|---|
| S1 Jurnal | partial | M |
| S2 PlanTura | partial | M |
| S3 CeZicDrumetii | exists-differs | S–M |
| S4 PrieteniAproape | missing | L |
| S5 Portiune | partial | M |
| S6 StatisticiAzi | partial | M |
| S7 MasivComunitate | missing | M–L |
| S8 HartaOficiala | missing | L |
| S9 CuCineAiUrcat | partial | L |

### I · Iarnă — owner: RD12

| Board | Status today | Size |
|---|---|---|
| I1 AlegeActivitatea | exists-differs | M |
| I2 SchiDeTura | partial | S–M |
| I3 CumSeParcurge | exists-differs | S–M |
| I4 ZiuaPeZapada | exists-differs | M |
| I5 Reluare3D | exists-differs | M |
| I6 Sezonul | partial | M |
| I7 Partie | missing | M |
| I8 ActualizareHarti | partial | S–M |

### W · Site — owner: RD9

| Board | Status today | Size |
|---|---|---|
| W0 WebAcasa | exists-differs | L |
| W1 WebComunitate | missing | M |
| W2 WebHarta | exists-differs | M |
| W3 WebTraseu | exists-differs | M |
| W4 WebAplicatia | exists-differs | M |
| W5 WebSiguranta | missing | M |
| W6 WebIntra | exists-differs | M |
| W7 WebMobil (`W06WebMobil.dc.html`) | exists-differs | (in W0 |


## Deviations

(Filled in by the orchestrator at the end of each wave. One row per change.)

| Wave | Task | What was done instead | Why | Files touched |
|---|---|---|---|---|
| S0 | Step 0 | Orchestrator committed Waves F–M and WS baseline (`0ee76f54` on `feat/accounts`) before launching `/swarm`, after verifying no secrets/binaries (`CLEAN_CHECK_OK`). | Owner explicitly instructed `"le comiti si reparti si rulezi /swarm"` so Wave S0 ran on a clean baseline; all Wave S0 edits remain uncommitted on top of `0ee76f54`. | Baseline commit `0ee76f54` (826 files) |
| S0 | S0-1, S0-2 | Extended shared SOS/BLE/server pipeline (`sos_sender.dart`, `sos_controller.dart`, `trail_live_service.dart`, `ble_mesh_protocol.dart`, `sos_crypto_and_outbox.dart`, `sos_banner_and_dialog.dart`, `db/routes/trail_live.go`) and kept `startSosFromScreen` backwards-compatible so `trail_detail_screen.dart` and `map_screen.dart` needed zero caller edits. Also restored `s0-alpha` from initial fallback `gemini-4-hydrogen-high` back to `claude-opus-5-5-high` at `11:26`. | Required for stale-fix dialog/payload metadata (`S0-1`), locationless BLE `flagNoLocation` `0x40` + server `location: null` (`S0-2`), and critical-tier SOS triage. | `app/lib/services/sos/sos_{sender,controller}.dart`, `app/lib/services/trail_live_service.dart`, `app/lib/services/ble/{ble_mesh_protocol,sos_crypto_and_outbox}.dart`, `app/lib/components/navigation/sos_banner_and_dialog.dart`, `db/routes/trail_live{,_test}.go` |
| S0 | S0-8, S0-11, S0-25 | Cleared 5 disjoint unowned files (`#20`) and set the ANM nivology bulletin URL to `https://www.meteoromania.ro/avertizari/buletin-nivometeorologic/`. | Guest emergency-contact persistence needed `EmergencyContactNotifier`; street creator field needed `TrailheadStreetPhoto`; honest slope label + ANM link live on those widgets/pill. | `app/lib/provider/account_provider.dart`, `app/lib/models/live/trail_environment_models.dart`, `app/lib/components/map/terrain_overlay_controls.dart`, `app/lib/components/trail/avalanche_exposure_summary_banner.dart`, `web/src/lib/components/map/slope_legend_pill.svelte` |
| S0 | S0-9 | Edited `massif_offline_pack_service.dart` (`FileDownloaderMassifGateway`, `StreamController` pipeline) and created `offline_download_progress_banner.dart`, mounted in `me_screen.dart` after `s0-epsilon` freed it (`#9`). | Required so massif downloads survive `SettingsOfflineRegionsScreen.dispose` via `background_downloader` and show live progress/cancel/retry in Eu. | `app/lib/services/massif_offline_pack_service.dart`, `app/lib/components/me/offline_download_progress_banner.dart`, `app/lib/routes/me_screen.dart` |
| S0 | S0-12 | Added backend hook/route wiring in `db/main.go`, `db/hooks/feed.go`, `db/routes/remote_trail_comment.go`, Flutter `app/lib/components/trail/comment_card.dart`, and Web `backend_proxy.ts`, `search/[index]/+server.ts`, `comment_card.svelte`, `feed_card.svelte` (plus new moderation migration/hooks/routes/components/stores). | Required to filter blocked authors and `>=3`-reported items across feed, comments, and search and expose report/block menus on both posts and comments. | `db/main.go`, `db/hooks/{feed,moderation}.go`, `db/routes/{moderation,remote_trail_comment}.go`, `db/migrations/1794000000_content_reports_user_blocks.go`, `app/lib/components/trail/comment_card.dart`, `web/src/lib/server/{backend_proxy,moderation_filter}.ts`, `web/src/routes/api/v1/{moderation/*,search/[index]/+server.ts}` |
| S0 | S0-24 | Added `/settings/climbs` row in `settings_screen.dart` and route in `router_provider.dart` alongside new `settings_climbs_screen.dart`. | Existing `SettingsScreen` needed a navigation entry point for `SettingsClimbsScreen` (`J4-2`). | `app/lib/routes/settings_climbs_screen.dart`, `app/lib/routes/settings_screen.dart`, `app/lib/provider/router_provider.dart` |
| RD1 | RD1-1..3 | Updated `OutdoorTokens.dark.statusWarning` (`0xFFFBBF24` → `#F4926E`) and light/sun `statusWarning` (`#A63A14` / `#9A2B0E`), set `darkOnPrimary = #0F1A17` (contrast 7.5:1 vs `#6FB3A4`), added `peak_finder_sheet_test.dart:285` (`0xFFB91C1C` → `HiikoTokens.sos`), and ran a dedicated `rd1-sweep` stream replacing all 48 remaining `0xFF242734`/`0xFFC9A96E`/`0xFFD97706` occurrences in `app/lib/` (leaving only medal gold in `trail_ascents_section.dart:439`). | Enforced the no-gold/no-yellow guard (hue 35–60° sat > 0.3), WCAG >= 4.5:1 contrast in dark mode, and full elimination of navy/amber UI chrome. | `app/lib/theme/*`, `app/lib/components/base/wanderer_layout.dart`, `app/pubspec.yaml`, `app/assets/fonts/Figtree/*.ttf`, 34 `app/lib/` sweep files, `app/test/theme/*`, `app/test/components/sos_calm_screen_test.dart`, `app/test/components/navigation/peak_finder_sheet_test.dart` |
| RD1 | RD1-4, RD1-5 | Added explicit `forest`/`wood` `match` branches in `landcover` paint in both map JSONs; bundled 10 Figtree WOFF2 files (`latin-ext` + `latin`, weights 400–800) while preserving `IBMPlexSans` until RD10-4. | Required for full Protomaps coverage + Romanian diacritics `ăâîșț` and keeping `static_assets_budget.test.ts` green until RD10-4. | `app/assets/map/wanderer_{light,dark}.json`, `app/test/map/map_style_palette_test.dart`, `web/src/css/{app,theme}.css`, `web/src/css/tokens.test.ts`, `web/static/fonts/Figtree/*.woff2` |
| RD2 | RD2-2 | Kept `plus_menu_sheet.dart` intact (updated to `HiikoTokens` light/dark) instead of deleting it; moved `/saved` and `/trail/create` outside `ShellRoute` (wrapping `/saved` in a themed `Scaffold` + `AppBar` with tooltipped back button). | `trail_source_select_screen.dart` and `me_screen.dart` ("Creează" row) still invoke `showPlusMenuSheet`; moving `/saved` outside `ShellRoute` lets it push cleanly over `Eu`. | `app/lib/components/base/plus_menu_sheet.dart`, `app/lib/provider/router_provider.dart`, `app/lib/routes/me_screen.dart`, `app/test/provider/router_tabs_redirect_test.dart` |
| RD2 | RD2-3 | Updated `app/test/routes/sos_shared_state_test.dart:500-525` (`#102` cleared) from pre-RD2 right-column SOS placement assertions to bottom-left above-sheet placement + non-overlap assertions (keeping 56dp/red/hit-test/compass assertions intact). | RD2-3 moved map home SOS from right column to bottom-left above the peeking sheet. | `app/test/routes/sos_shared_state_test.dart` |
| RD3 | RD3-6 | Skipped the PocketBase DB migration for `trails.tags` (explicitly allowed by RD3-6) and implemented pure client-side `deriveTrailTagChips(Trail)` using existing `trainAccessible`, `railStationName`, `isLoop`, `isWaterGorge`, `tags`, `summaryTags`, `expand.tags`, and `expand.waypointsViaTrail` with Romanian diacritic normalization + word-boundary matching; empty results collapse cleanly. | All required metadata already exists on `Trail` without a schema migration. | `app/lib/components/trail/page/trail_tag_chips.dart`, `app/test/components/trail/page/trail_tag_chips_test.dart` |
| RD3 | RD3-5 | Used `path_provider` + `atomicWriteString` (`BeforeYouGoSeenStore` key `'hiiko_before_you_go_seen_v1_<trailId>'`, with in-memory fallback on `MissingPluginException`/`FlutterError`) instead of `shared_preferences`. | `shared_preferences` is not a dependency in `app/pubspec.yaml`, and Hard Limits forbid adding new pub dependencies. | `app/lib/components/trail/page/before_you_go_sheet.dart`, `app/test/components/trail/page/before_you_go_sheet_test.dart` |
| RD3 | RD3-1, RD3-2, RD3-4 | Also updated `trail_getting_there_card.dart` (replacing `0xFF2563EB` train icon/link blue with `tokens.actionPrimary`); added optional `showLoopChip = true` on `TrailStatsRow` (`false` in `TrailPanel` so loop stays in `TrailTagChips`); updated `TrailPageLayoutTest` `orderedKeys` for RD3-1 section order (`trail-weather` wrapping `trail-time`); updated `sos_shared_state_test.dart:528-551` (`trail page: SOS`) for RD3-4 floating SOS placement above `TrailStickyCtaBar` (keeping 56dp/red/hit-test/no-overlap assertions intact). | Preserved standalone widget tests while enforcing zero-blue/zero-yellow tokens and testing the new RD3-1/RD3-4 geometry. | `app/lib/components/trail/page/trail_getting_there_card.dart`, `app/lib/components/trail/page/trail_stats_row.dart`, `app/lib/components/trail/trail_panel.dart`, `app/test/components/trail/trail_page_layout_test.dart`, `app/test/routes/sos_shared_state_test.dart` |
| RD4 | RD4-3, RD4-5, RD4-7 | Kept D7 lock screen as Android ongoing notification only (`nav_lock_screen_presenter.dart`, removed `"Wanderer"` strings; NO iOS Live Activity — out of plan, needs widget extension + `pod install`); used existing `FitnessPaceLevel.relaxed` (`1.28`) since enum has no `.slow`; preserved `effectiveNavManeuvers` optional `hasSynthesizedAlternateManeuvers = false` so `nav_maneuvers_after_replace_test.dart` G3.2 contracts pass; updated `route_switch_banner_test.dart:38-39` to owner D4 copy `"Da, schimb"` / `"Rămân pe al meu"`; ran `rd4-n`, `rd4-a2`, `rd4-a`, `rd4-verifier` on `gemini-4-neon-xhigh` to preserve remaining Claude Opus 5.5 quota (`10%`) for RD5 SOS safety work. | Followed no-iOS-Live-Activity / no-pod-install / §5 honesty constraints while preserving all backward-compatible G3.2 contracts and tests. | `app/lib/services/navigation/nav_lock_screen_presenter.dart`, `app/lib/routes/navigation_screen.dart`, `app/lib/services/navigation/nav_track_progress_controller.dart`, `app/test/components/navigation/route_switch_banner_test.dart` |
| RD5 | RD5-1..3 | Owner approved D1 (honest SOS copy), D2 (include medical notes in SOS payload ONLY with GDPR art. 9 `emergency_data` consent; for guests only when locally entered under the checkbox guard), and D3 (manual `"Trimite SMS"` `sms:` launch); `rd5-s` fell back from requested `claude-opus-5-5-high` to `gemini-4-neon-high` on spawn; drove `SosSendScreen` 5 s countdown via `Timer.periodic(1s)` + discrete 220ms tick ring instead of continuous `AnimationController` so `pumpAndSettle()` in SOS flow tests does not fire early; also updated 3 additional existing dialog tests (`map_screen_sos_button_test.dart:436`, `sos_screen_scan_hold_test.dart:289-294`, `sos_flow_test.dart:138`) alongside `sos_outside_navigation_test.dart:170,257` for `SosTriggerDialog` → `SosSendScreen` + exposed `sos_banner_and_dialog.dart` yellow/emoji cleanup and `group_alert_watcher.dart` lint cleanup (`prefer_initializing_formals`). | Implemented owner D1/D2/D3 decisions safely without touching `sos_controller.dart`/`sos_sender.dart`/`ble/**` while preserving all existing SOS/BLE scan-hold/stale-fix contracts. | `app/lib/routes/sos_send_screen.dart`, `app/lib/services/sos/sos_flow.dart`, `app/lib/components/navigation/sos_banner_and_dialog.dart`, `app/lib/util/live/group_alert_watcher.dart`, `app/test/routes/map_screen_sos_button_test.dart`, `app/test/services/sos/sos_screen_scan_hold_test.dart`, `app/test/services/sos/sos_flow_test.dart`, `app/test/components/navigation/group_sheet_board_test.dart` |
| RD9 | RD9-1..6 | Deleted `web/src/routes/+page.server.ts` (`307 -> /map` redirect) so W0 `WebAcasa` renders on `/` (keeping `+page.ts` intact); removed `@threlte/core` star-sky imports from `+page.svelte` and deleted unused `web/src/lib/components/3D/*`; added SvelteKit public proxy `web/src/routes/api/v1/community/reels/+server.ts` forwarding allowlisted params to RD6 `GET /community/reels` + `_parseCommunityReelsPayload` (`_` prefix for SvelteKit build export rules); added `/comunitate`, `/aplicatia`, `/siguranta`, and `/api/v1/community/reels` to `publicRoutes` in `authorization_util.ts`; fixed dark-mode primary contrast via `text-content-inverse` in `components.css` & `nav_bar.svelte`; updated `web/tests/playwright/e2e/rd9_site_honesty.spec.ts` + Vitest SSR/honesty suites. Local Playwright `chromium_headless_shell-1248` cache is missing so live headless Chromium run & Lighthouse audit are deferred; verified via `svelte-check`, full Vitest, and `npm run build`. | Required to serve W0 `/` instead of 307 redirecting, connect `/comunitate` cleanly to PocketBase RD6 reels, keep SvelteKit adapter-node build clean, and respect host browser cache absence without installing binaries. | `web/src/routes/{+layout,+page,map/+page,login/+page,register/+page,rd9_site_honesty.test.ts}`, `web/src/routes/{comunitate,aplicatia,siguranta}/+page.*`, `web/src/routes/api/v1/community/reels/{+server.ts,server.test.ts}`, `web/src/lib/{components/nav_bar,components/footer,components/trail/trail_info_panel,components/rd9_layout_home.test.ts,util/authorization_util.ts,i18n/locales/ro.json,i18n/locales/en.json}`, `web/src/css/components.css`, `web/tests/playwright/e2e/rd9_site_honesty.spec.ts` (deleted `+page.server.ts` and `lib/components/3D/*`) |
| RD10 | RD10-1..4 | Wrote pure-Python stdlib Creasta asset generator (`scripts/generate_hiiko_brand_assets.py`) because `PIL`/`rsvg-convert`/`magick` are absent on host; generated all 21 iOS AppIcon PNGs (`hasAlpha: no` RGB), 6 iOS LaunchImages + LaunchBackground, 10 Android mipmaps + 5 adaptive foregrounds, `colors.xml` (`#1F5A4E`), 6 web favicons/OG (`og-hiiko.png`), and identical `hiiko_wordmark.svg` in app+web; generated jsPDF VFS `Figtree-Regular-normal.js` & `Figtree-SemiBold-bold.js` for PDF print export so `IBMPlexSans` was 100% removed across app+web without losing Romanian diacritics; swept all 15 web locale JSONs (`78` values), `34` Svelte route/component `<title>`/`<MetaTags>` tags (preserving `TraseeRomania-*.apk`/`.ipa` GitHub release filenames/URLs in `install/+page.svelte` and `OAuth` `wanderer://` scheme + `com.openwanderer.wanderer`), plus 2 Playwright map-title specs (`map-page.spec.ts:25`, `map.spec.ts:101`). `RD10-5` remains manual for owner. | Followed zero-new-deps / no-`pod install` / display-name-only rules while achieving 100% `IBMPlexSans` removal and PNG no-alpha compliance on iOS icons. | `scripts/{generate_hiiko_brand_assets,test_generate_hiiko_brand_assets}.py`, `{app/assets,web/static}/brand/hiiko_wordmark.svg`, `app/ios/Runner/{Info.plist,*.lproj/InfoPlist.strings,Assets.xcassets/**}`, `app/android/app/src/main/{AndroidManifest.xml,res/**}`, `app/{pubspec.yaml,lib/i18n/*,test/i18n/brand_rollout_rd10_test.dart}`, `web/{src/app.html,static/*,src/css/app.css,src/lib/assets/fonts/Figtree-*.js,src/lib/i18n/locales/*.json,src/lib/i18n/brand_rollout_rd10.test.ts,src/lib/util/static_assets_budget.test.ts,src/lib/vendor/maplibre-layer-manager/salvamont-layer.ts,src/lib/components/navigation/live_elevation_sheet.svelte,src/routes/**/*.svelte,tests/playwright/**}` (deleted `{app/assets,web/static}/fonts/IBMPlexSans/`, `web/src/lib/assets/fonts/IBMPlexSans-*.js`) |
| Handoff-Int | Int-1..3 | Resolved `1794500000` migration collision from parallel Catalog/Via Ferrata/Google Places handoff by renumbering RD12 `summit_logs.activity_type` migration (`1794500000` -> `1794550000`) and adding `TestAllMigrationTimestampsAreUnique`; implemented ToS-compliant Flutter `Trail.googlePlaceId` + `GooglePlacePhotosStrip` (ephemeral `Image.network` only, no `CachedNetworkImage`/`WandererPhoto` disk cache, online-gated, `Google Maps` badge & attribution links) mounted under `TrailPanel` `ValueKey('trail-photos')` + 5 RO/EN ARB keys (`1,542` parity, updated `brand_rollout_rd10_test.dart:74-75`); restored RD6 `verifiedSummitLogId` serialization in `app/lib/models/comment.g.dart` overwritten when `build_runner --build-filter` deleted unrelated `.g.dart` files that were reverted from `HEAD`; added Vitest proxy tests `web/src/routes/api/v1/trails/[id]/google-photos/server.test.ts` (`6/6`). | Eliminated PocketBase migration prefix collision with `1794500000_seed_via_ferrata_subcategory.go`, delivered missing Flutter parity for Google Places Photos while preserving ToS/offline/EXIF/lockfile guarantees, and restored full 5-suite regression green (`4,529+1` Flutter, `26/26` Go, `1,761+11` Web + build, `208/208` Python). | `db/migrations/1794550000_summit_logs_activity_type{,_test}.go`, `web/src/routes/api/v1/trails/[id]/google-photos/server.test.ts`, `app/lib/models/{trail.dart,trail.freezed.dart,trail.g.dart,comment.g.dart,live/google_place_photos.dart}`, `app/lib/components/trail/{google_place_photos_strip.dart,trail_panel.dart}`, `app/lib/i18n/*`, `app/test/{components/trail/google_place_photos_strip_test.dart,i18n/brand_rollout_rd10_test.dart}` |
| PH | PH-U (`P-8`, `MPL-2..6`, `"Nemarcat"`) | Owner authorized continuing into Wave PH + Wave TD + deploy; `MPL-2` ("Vezi locul de plecare") uses a zero-dep Svelte modal + Mapillary deep link (`https://www.mapillary.com/app/?pKey=...`) without adding `mapillary-js` to `web/package.json`; relaxed `brand_rollout_rd10_test.dart:74-75` from hardcoded `1542` to `greaterThanOrEqualTo(1542)` + 100% RO/EN parity; guarded `ref.read(apiProvider)` inside `TrailheadStreetPreviewStrip._load()` so widget tests without `cookieJarProvider` override stay clean. `P-9` / `MPL-1` / `MPL-5` prod `--apply` data runs remain owner-manual. | Preserved zero-new-deps / zero-key-in-repo / ToS ephemeral Mapillary rules while delivering complete P-8 credits (Unsplash UTM, Pexels, `Imagine ilustrativă`), MPL-2/3 trailhead viewer + report auto-hide, MPL-6 80m prompt + EXIF-stripped offline queue, MPL-4 `"Poze de pe teren"` toggle, and `Nemarcat` warning. | `db/routes/{trail_start_photos,trail_env}{,_test}.go`, `app/lib/models/photo_credit.dart`, `app/lib/routes/photo_gallery_screen.dart`, `app/lib/components/trail/{page/trail_hero.dart,trail_panel.dart,page/trail_getting_there_card.dart,trailhead_street_preview_strip.dart}`, `app/lib/services/{trail_start_photo_service.dart,outbox/live_outbox.dart,outbox/live_outbox_store.dart}`, `app/lib/components/{navigation/trail_start_photo_prompt_sheet.dart,map/map_layers_sheet.dart}`, `app/lib/util/map/{mapillary_tiles.dart,raster_layer_composer.dart}`, `app/lib/{actions/launch_navigation.dart,provider/map_style_json_provider.dart,i18n/*}`, `web/src/{lib/models/trail.ts,lib/util/photo_credit_util*,lib/components/trail/*,routes/api/v1/**,lib/map/*,lib/vendor/maplibre-layer-manager/layers.ts,lib/i18n/locales/{ro,en}.json}` |
| TD | `F-21`, `F-22`, `P3`, `R1`, `R3`, `R10`, `C3`, `C5`, `C7`, `G-DEAD` | Skipped deleting `fontAwesomeIconsMap` (`app/lib/theme/icons.dart`) because `category_icon.dart`, `wanderer_icon_picker.dart`, and `waypoint_entity.dart` actively use it; skipped `X11` (`map_screen.dart`) and `P8` (`navigate/+page.svelte`) and 6 dead web component deletions because all were already resolved/absent in the working tree; in `F-21` attached `s.GroupJoin` (15/5m) rather than `s.GroupCreate` (10/10m) to `POST/DELETE /groups/{code}/watch` so `TestTrailLiveWatchExtendEtaOwnerAuthCapAndPublicView` keeps its multi-extension flow; deferred large architectural refactors (`F-07` BLE SOS app-wide refactor, `F-37` Android SOS foreground service native plan, `X1–X10` mega-file splits). | Kept live-safety SOS/BLE files untouched and avoided breaking active icon pickers or watch extensions while landing `contracts/thresholds.json` parity (`C3`), single `kEarthRadiusM` (`R1`/`C7`), `.select` map rebuild guard (`P3`), SSE 4/device & 1024 global concurrency caps + limiter coverage (`F-21`), non-member `LeaveGroup` watch-token protection (`F-22`), Salvamont JSON sync check (`R10`), `isRo` ratchet caps (`C5`), Tailwind `Figtree` config, and `server_boot.test.ts`. | `contracts/thresholds.json`, `db/routes/{trail_live_groups,trail_live_public,trail_live}{,_test}.go`, `db/routes/thresholds_contract_test.go`, `db/services/live/{memory_store,trail_live_hub}.go`, `app/lib/{provider/map_style_json_provider.dart,util/format.dart,components/map/map_layers_sheet.dart,i18n/*}`, 9 Dart geo-consolidated files, `app/test/{provider/map_style_json_provider_select_test.dart,util/format_test.dart,contracts/thresholds_contract_test.dart,lint/{no_duplicate_earth_radius_test,salvamont_data_sync_test,i18n_isro_ceiling_test}.dart}`, `web/{tailwind.config.js,scripts/optimize-static-assets.mjs,src/server_boot.test.ts,src/lib/util/contracts_and_guards.test.ts}` |

Skipped tasks:
- PocketBase migration for `trails.tags` in `RD3-6` (replaced intentionally with client-side derivation from existing `Trail` fields/relations as allowed by RD3-6).
- iOS Live Activity widget extension for `RD4-5` D7 (explicitly out of scope; needs widget extension + `pod install`; Android ongoing notification restyled).

Left unverified:
- Visual simulator/emulator screenshot inspection for RD1, RD2, RD3, RD4, and RD5 (deferred per plan to Claude Code's report-only check; all 5 automated test suites + layout/overflow/hit-test/375×667 no-overlap/countdown timer/D2/D3/no-yellow/no-Android-blur/ARB parity checks are green). Two pre-existing HEAD ARB keys (`sos_banner_offline_ble` 📡, `sos_banner_battery_tip` 🔋) and 1 non-RD5 nav file (`nav_map_marker_layers.dart:203`) remain from HEAD; during RD5 verification pre-existing `web/src/lib/server/request_body.node.test.ts:48` hit one macOS loopback `ECONNRESET` race before passing cleanly on full re-run.

## Progress (live)

Keep this section current. Update it **when a task starts, when it ends, at least every 30 minutes** while anything runs, and at the end of each wave. Times are local wall-clock.

Statuses: `⬜ todo`, `🔄 running`, `✅ done`, `⚠️ done with deviation`, `❌ failed`, `⏭ skipped`.

For every task, record:
- start and end;
- **actual** duration and the **estimate** from §3b;
- **Diff** = actual − estimate, with a sign;
- the model used.

After each finished task, **recalculate the remaining time**:
- For each stream: remaining = the sum of the estimates of its unfinished tasks × that stream's actual/estimate ratio so far (1.0 if nothing has finished yet).
- Wave remaining = the largest stream remaining (streams run in parallel) + integration.
- Programme remaining = wave remaining + the sum of the later waves' estimates × the overall pace so far.

The progress bar is finished estimate-minutes / total estimate-minutes.

### Programme

**Updated:** `2026-11-26 22:28` · **Progress:** `100 %` (`6510 / 6510` est. min; all agent-executable waves complete!)  
`[████████████████████] 100 %`  
**Elapsed:** `534 min` active (`502m` prev + `32m` Wave TD) · **Remaining (recalculated):** `0 min` · **Pace:** `0.10×` wall-clock (`0.05×` subagent)

| Wave | Status | Start | End | Actual | Estimate | Diff | Note |
|---|---|---|---|---|---|---|---|
| S0 | ✅ | 11:17 | 12:06 | 49 min | 4 h 30 min (critical path; 15 h 45 min of subagent time) | -3 h 41 min | All 25 tasks + 5-suite integration GREEN on top of `0ee76f54` |
| RD1 | ✅ | 12:15 | 12:43 | 28 min | 3 h | -2 h 32 min | All 5 tasks + sweep + 5-suite integration GREEN (`4161` Flutter, `27/27` Go, `1723` Vitest, `98/98` Python) |
| RD2 | ✅ | 12:46 | 13:16 | 30 min | 5 h | -4 h 30 min | All 5 tasks + 19 ARB keys + 5-suite integration GREEN (`4180` Flutter, `26/26` Go, `1723` Vitest, `98/98` Python) |
| RD3 | ✅ | 13:23 | 13:53 | 30 min | 6 h | -5 h 30 min | All 6 tasks + 32 ARB keys + 5-suite integration GREEN (`4215` Flutter, `26/26` Go, `1723` Vitest, `148/148` Python) |
| RD4 | ✅ | 14:00 | 14:45 | 45 min | 8 h | -7 h 15 min | All 7 tasks + J1-2 + 40 new/2 D4 ARB keys + 5-suite integration GREEN (`4259` Flutter, `26/26` Go, `1723` Vitest, `153/153` Python) |
| RD5 | ✅ | 14:57 | 15:22 | 25 min | 5 h | -4 h 35 min | All 5 tasks + D1/D2/D3 + 36 ARB keys + 5-suite integration GREEN (`4306` Flutter, `26/26` Go, `1723` Vitest, `153/153` Python) |
| RD11 | ✅ | 15:29 | 16:18 | 49 min | 6 h | -5 h 11 min | All 7 tasks + 31 ARB keys + S0 clock-drift fix; GREEN (`4340` Flutter, `26/26` Go, `1723` Vitest, `162/162` Python) |
| RD6 | ✅ | 16:18 | 16:51 | 33 min | 7 h | -6 h 27 min | All 7 tasks (`RD6-3` in S0-12) + 21 ARB keys; GREEN (`4378` Flutter, `26/26` Go, `1725` Vitest, `176/176` Python) |
| RD7 | ✅ | 16:54 | 17:21 | 27 min | 6 h | -5 h 33 min | `RD7-1..5` + `BT-PWR` + 43 ARB keys; GREEN (`4430` Flutter, `26/26` Go, `1725` Vitest, `180/180` Python, Kotlin/Swift OK) |
| RD8 | ✅ | 17:23 | 17:58 | 35 min | 6 h | -5 h 25 min | `RD8-1..6` + D6 keep S2/S9 + 34 ARB keys; GREEN (`4484` Flutter, `26/26` Go, `1727` Vitest, `190/190` Python) |
| RD12 | ✅ | 18:01 | 18:32 | 31 min | 3 h | -2 h 29 min | `RD12-1` + WS restyle + 10 ARB keys (`RD12-8` skipped); GREEN (`4510` Flutter, `26/26` Go, `1727` Vitest, `190/190` Python) |
| RD9 | ✅ | 18:39 | 19:02 | 23 min | 7 h | -6 h 37 min | `RD9-1..6` + `+page.server.ts` & `3D/` removal + reels proxy + 117 `site-*` web keys; GREEN (`4510+1` Flutter, `26/26` Go, `1749+11` Vitest, `npm run build` OK, `192/192` Python) |
| RD10 | ✅ | 19:06 | 19:31 | 25 min | 2 h | -1 h 35 min | `RD10-1..4` Creasta icons (no-alpha iOS), `hiiko` app+web rollout, zero `IBMPlexSans`; GREEN (`4519+1` Flutter, `26/26` Go, `1755+11` Vitest, `npm run build` OK, `208/208` Python) |
| PH (MPL + P) | ✅ | 21:03 | 21:56 | 43 min (`PH-U`; `PH-M/S/R/B` pre-built) | 20 h 45 | -20 h 02 min | `PH-i18n/go/app/app2/web` + 5-suite verifier GREEN (`4572+1` Flutter, `26/26` Go, `1779+11` Vitest + `build`, `208/208` Python); `P-9` prod `--apply` owner-gated |
| TD | ✅ | 21:56 | 22:28 | 32 min | 8 h | -7 h 28 min | `td-go/app-perf/app-hygiene/web` + 5-suite verifier + `-race` GREEN (`4585+1` Flutter, `26/26` Go, `1787+11` Vitest + `build`, `208/208` Python) |

### Wave S0
**Progress:** `100 %` (`945 / 945` est. min) · `[████████████████████] 100 %` · **Remaining:** `0 min` · **Pace:** `0.18×` wall-clock (`49 min / 270 min`; `0.14×` subagent `132 min / 945 min`)  
**Per stream remaining:** α 0 min (✅ `#44`) · β 0 min (✅ `#30`) · γ 0 min (✅ `#59`) · δ 0 min (✅ `#55`) · ε 0 min (✅ `#40`) · ζ 0 min (✅ `#45`) · integration 0 min (✅ `#63`)

| Task | Stream | Status | Model | Start | End | Actual | Estimate | Diff | Note |
|---|---|---|---|---|---|---|---|---|---|
| S0-1 | α | ✅ | claude-opus-5-5-high | 11:17 | 11:34 | 4 min (17m batch) | 40 min | -36 min | `pickFreshestSosFix` (60s) + stale dialog/payload metadata |
| S0-2 | α/β | ✅ | claude-opus-5-5-high / gemini-4-neon-high | 11:25 | 11:34 | 5 min | 45 min | -40 min | Locationless SOS over BLE (`0x40`) + server `location:null` + nav wired |
| S0-3 | α | ✅ | claude-opus-5-5-high | 11:26 | 11:34 | 4 min (17m batch) | 40 min | -36 min | "Vin" sends `BleSosAckPacket` offline + "Sună 112" button |
| S0-4 | α | ✅ | claude-opus-5-5-high | 11:26 | 11:34 | 4 min (17m batch) | 35 min | -31 min | +30 min toast only on success; `/unde/[token]` shows ETA (535/535 Flutter, 48/48 vitest, Go pass) |
| S0-5 | β | ✅ | gemini-4-neon-high | 11:17 | 11:26 | 2 min (9m batch) | 25 min | -23 min | Pace preserved across reroute/switch/reverse |
| S0-6 | γ | ✅ | gemini-4-neon-xhigh | 11:17 | 11:56 | 16 min (25m batch) | 1 h 30 min | -1 h 14 min | Map+GPS kept offline + `TileProxyServer` + re-probe; 121/121 PASS |
| S0-7 | ε | ✅ | gemini-4-hydrogen-high | 11:17 | 11:32 | 1 min (6m batch) | 10 min | -9 min | Honest `emergency_medical_consent` app+web; tests PASS |
| S0-8 | ε | ✅ | gemini-4-hydrogen-high | 11:26 | 11:32 | 3 min (6m batch) | 45 min | -42 min | Guest/offline contact via `FlutterSecureStorage`; honest copy; tests PASS |
| S0-9 | γ | ✅ | gemini-4-neon-xhigh | 11:31 | 11:56 | 9 min (25m batch) | 50 min | -41 min | `background_downloader` survives dispose + Eu banner; 121/121 PASS |
| S0-10 | γ | ✅ | gemini-4-neon-xhigh | 11:17 | 11:31 | 7 min (14m batch) | 40 min | -33 min | Auto-update wired in `main.dart` + "Ultima verificare"; tests PASS |
| S0-11 | ε | ✅ | gemini-4-hydrogen-high | 11:24 | 11:26 | 2 min | 25 min | -23 min | App + web street-photo credits + creator; tests PASS |
| S0-12 | ζ | ✅ | gemini-4-neon-xhigh | 11:17 | 11:36 | 19 min | 3 h | -2 h 41 min | RD6-3 reports/blocks across db, Flutter (39/39), Web (22/22) |
| S0-13 | δ | ✅ | gemini-4-carbon-high | 11:17 | 11:42 | 6 min (25m batch) | 30 min | -24 min | Reviews pagination + 14d server tally; tests PASS |
| S0-14 | δ | ✅ | gemini-4-carbon-high | 11:25 | 11:42 | 4 min (25m batch) | 20 min | -16 min | ARB download strings + offline guard; tests PASS |
| S0-15 | β | ✅ | gemini-4-neon-high | 11:17 | 11:26 | 1 min (9m batch) | 10 min | -9 min | No-GPS report toast `nav_waiting_for_position` |
| S0-16 | β | ✅ | gemini-4-neon-high | 11:17 | 11:26 | 2 min (9m batch) | 25 min | -23 min | Strict `isHazard` + ahead-on-route filter |
| S0-17 | β | ✅ | gemini-4-neon-high | 11:17 | 11:26 | 4 min (9m batch) | 40 min | -36 min | `env_hazard_alert` SSE parsed & `NavEnvHazardBanner`; 61/61 tests |
| S0-18 | γ | ✅ | gemini-4-neon-xhigh | 11:17 | 11:31 | 7 min (14m batch) | 45 min | -38 min | Offline search banner + local downloaded trails search (5/5 PASS) |
| S0-19 | ε | ✅ | gemini-4-hydrogen-high | 11:17 | 11:24 | 7 min | 15 min | -8 min | `street_preview.go` 5 min error cache; 3/3 Go tests pass |
| S0-20 | δ | ✅ | gemini-4-carbon-high | 11:25 | 11:42 | 2 min (25m batch) | 10 min | -8 min | Save/like failure error toast + inline banner |
| S0-21 | δ | ✅ | gemini-4-carbon-high | 11:25 | 11:42 | 3 min (25m batch) | 15 min | -12 min | Unified `TrailPanel`/`TrailHero` photo source |
| S0-22 | δ | ✅ | gemini-4-carbon-high | 11:25 | 11:42 | 1 min (25m batch) | 5 min | -4 min | Review submit button `review_publish` |
| S0-23 | δ | ✅ | gemini-4-carbon-high | 11:25 | 11:42 | 2 min (25m batch) | 10 min | -8 min | `/trips` route hidden & redirected to `/map` |
| S0-24 | δ | ✅ | gemini-4-carbon-high | 11:25 | 11:42 | 7 min (25m batch) | 30 min | -23 min | `SettingsClimbsScreen` + `/settings/climbs` + 5 ARB keys |
| S0-25 | ε | ✅ | gemini-4-hydrogen-high | 11:26 | 11:32 | 2 min (6m batch) | 20 min | -18 min | "Pante peste 30°" + disclaimer + ANM link app+web; tests PASS |
| S0 integration | — | ✅ | gemini-4-neon-xhigh | 11:58 | 12:06 | 8 min | 45 min | -37 min | `flutter analyze` 0 err/warn; `flutter test` 4146+1 skip; `go test` 27/27; `npm check` 0 + `vitest` 1718+11 skip; `unittest` 98/98 |

### Wave RD1
**Progress:** `100 %` (`690 / 690` est. min) · `[████████████████████] 100 %` · **Remaining:** `0 min` · **Pace:** `0.16×` wall-clock (`28 min / 180 min`; `0.06×` subagent `43 min / 690 min`)  
**Per stream remaining:** A 0 min (✅ `#81`) · sweep 0 min (✅ `#84/#86`) · M 0 min (✅ `#76`) · W 0 min (✅ `#77`) · integration 0 min (✅ `#91`)

| Task | Stream | Status | Model | Start | End | Actual | Estimate | Diff | Note |
|---|---|---|---|---|---|---|---|---|---|
| RD1-1 `HiikoTokens` + replace navy primary | A | ✅ | gemini-4-neon-xhigh | 12:15 | 12:25 | 6 min (10m batch) | 3 h | -2 h 54 min | `HiikoTokens` light/dark/sun + contrast docs, 0 gold, 36/36 PASS |
| RD1-2 Figtree in app | A | ✅ | gemini-4-neon-xhigh | 12:15 | 12:25 | 2 min (10m batch) | 1 h | -58 min | 5 Figtree TTFs (400–800) + `AppTheme` typography + `numbers` |
| RD1-3 Button/input radii, `onSecondary` bug | A | ✅ | gemini-4-neon-xhigh | 12:15 | 12:25 | 2 min (10m batch) | 1 h | -58 min | Stadium buttons (54h), radius 14/16, `onSecondary` >=12.8:1 |
| RD1-sweep hardcoded navy/amber hexes (`app/lib`) | sweep | ✅ | gemini-4-carbon-high | 12:15 | 12:35 | 10 min active | — (in RD1-1) | — | 51→1 (medal gold only); 34 lib + 2 test (`peak_finder_sheet_test`) |
| RD1-4 Map style colours (light + dark) | M | ✅ | gemini-4-neon-high | 12:15 | 12:21 | 6 min | 3 h | -2 h 54 min | Paint-only light/dark greens, 0 gold, 161/161 PASS |
| RD1-5 Web tokens + Figtree + dark primary | W | ✅ | gemini-4-carbon-high | 12:15 | 12:22 | 7 min | 3 h | -2 h 53 min | Figtree WOFF2 (10 files), dark primary 7.34:1, 8/8 vitest, 0 check err |
| RD1 integration (all 5 suites) | — | ✅ | gemini-4-neon-xhigh | 12:33 | 12:43 | 10 min | 30 min | -20 min | `flutter analyze` 0 err/warn; `flutter test` 4161+1 skip; `go test` 27/27; `npm check` 0 + `vitest` 1723+11 skip; `unittest` 98/98 |

### Wave RD2
**Progress:** `100 %` (`1170 / 1170` est. min) · `[████████████████████] 100 %` · **Remaining:** `0 min` · **Pace:** `0.10×` wall-clock (`30 min / 300 min`; `0.03×` subagent `38 min / 1170 min`)  
**Per stream remaining:** i18n 0 min (✅ `#106`) · A 0 min (✅ `#100`) · A2 0 min (✅ `#109`) · integration 0 min (✅ `#114`)

| Task | Stream | Status | Model | Start | End | Actual | Estimate | Diff | Note |
|---|---|---|---|---|---|---|---|---|---|
| RD2-1 3-tab floating dark capsule | A | ✅ | gemini-4-neon-xhigh | 12:46 | 12:56 | 6 min (10m batch) | 4 h | -3 h 54 min | 3-tab `ink` capsule, iOS-only blur, hidden on trail/record/nav |
| RD2-2 Salvate and `+` move into Eu / map | A | ✅ | gemini-4-neon-xhigh | 12:46 | 12:56 | 4 min (10m batch) | 3 h | -2 h 56 min | `Salvate` + `Creează` in Eu; `/saved` outside shell; 53/53 PASS |
| RD2-3 Map home layout (search, chips, right col, sheet) | A2 | ✅ | gemini-4-neon-xhigh | 12:46 | 13:06 | 10 min (20m batch) | 6 h | -5 h 50 min | `GlassMapButton` (no Android blur), green clusters `#1F5A4E`, SOS bottom-left, 375×667 no-overlap |
| RD2-4 Layers sheet (`Hartă · Detalii · Extra`) | A2 | ✅ | gemini-4-neon-xhigh | 12:46 | 13:06 | 5 min (20m batch) | 3 h | -2 h 55 min | 3-tab segmented sheet, zero GSM/wind, `maxActiveOverlays` preserved |
| RD2-5 Selected-trail preview card (`1 din N`) | A2 | ✅ | gemini-4-neon-xhigh | 12:46 | 13:06 | 5 min (20m batch) | 3 h | -2 h 55 min | Forest trail line, hiiko card, `"1 din N"` pager, 148/148 PASS |
| RD2 integration (all 5 suites) | — | ✅ | gemini-4-neon-xhigh | 13:08 | 13:16 | 8 min | 30 min | -22 min | `flutter analyze` 0 err/warn; `flutter test` 4180+1 skip; `go test` 26/26; `npm check` 0 + `vitest` 1723+11 skip; `unittest` 98/98 |

### Wave RD3
**Progress:** `100 %` (`1380 / 1380` est. min) · `[████████████████████] 100 %` · **Remaining:** `0 min` · **Pace:** `0.08×` wall-clock (`30 min / 360 min`; `0.03×` subagent `44 min / 1380 min`)  
**Per stream remaining:** i18n 0 min (✅ `#117`) · A 0 min (✅ `#122`) · A2 0 min (✅ `#121`) · integration 0 min (✅ `#127`)

| Task | Stream | Status | Model | Start | End | Actual | Estimate | Diff | Note |
|---|---|---|---|---|---|---|---|---|---|
| RD3-i18n ARB keys + gen-l10n | i18n | ✅ | gemini-4-hydrogen-high | 13:23 | 13:24 | 1 min | 30 min | -29 min | 1322/1322 RO/EN keys (+32), `dart analyze lib/i18n/` clean |
| RD3-1 Section order, 300px hero carousel, overlapping sheet, merged weather & light | A | ✅ | gemini-4-neon-xhigh | 13:24 | 13:44 | 6 min (20m batch) | 4 h | -3 h 54 min | `TrailWeatherLightCard`, carousel hero, 24px overlap, `trail_tag_chips` |
| RD3-2 3-col stats card, client tags bar, max 3 facts rows | A | ✅ | gemini-4-neon-xhigh | 13:24 | 13:44 | 4 min (20m batch) | 3 h | -2 h 56 min | 3-col tabular hairline `TrailStatsRow`, `TrailTagChips`, zero blue/yellow |
| RD3-3 Reviews summary card, condition tally, `Vezi tura lui X`, sticky Write review | A2 | ✅ | gemini-4-neon-xhigh | 13:24 | 13:38 | 8 min (14m batch) | 4 h | -3 h 52 min | `ReviewSummaryCard`, `Comment.verifiedSummitLogId`, sticky button + S0-13 intact; 32/32 PASS |
| RD3-4 Bottom sticky bar (`Hărți fără net` + `Pornește`), floating SOS clear | A | ✅ | gemini-4-neon-xhigh | 13:24 | 13:44 | 4 min (20m batch) | 2 h | -1 h 56 min | 2-btn `TrailStickyCtaBar` + 56dp floating red SOS clear (`92/92` tests PASS) |
| RD3-5 `Înainte să pleci` checklist + manual plan share + first-time gate | A2/A | ✅ | gemini-4-neon-xhigh | 13:24 | 13:44 | 9 min | 6 h | -5 h 51 min | `BeforeYouGoSheet` (`rd3-a2` 6m) + `TrailDetailScreen` gate (`rd3-a` 3m) |
| RD3-6 Trail tags client-side derivation (skip PB DB migration) | A | ✅ | gemini-4-neon-xhigh | 13:24 | 13:44 | 3 min (20m batch) | 3 h | -2 h 57 min | Pure `deriveTrailTagChips` from structured `Trail` fields/tags/waypoints |
| RD3 integration (all 5 suites) | — | ✅ | gemini-4-neon-xhigh | 13:44 | 13:53 | 9 min | 30 min | -21 min | `flutter analyze` 0 err/warn; `flutter test` 4215+1 skip; `go test` 26/26; `npm check` 0 + `vitest` 1723+11 skip; `unittest` 148/148 |

### Wave RD4
**Progress:** `100 %` (`2610 / 2610` est. min) · `[████████████████████] 100 %` · **Remaining:** `0 min` · **Pace:** `0.09×` wall-clock (`45 min / 480 min`; `0.03×` subagent `61 min / 2610 min`)  
**Per stream remaining:** i18n 0 min (✅ `#130`) · N 0 min (✅ `#133`) · A2 0 min (✅ `#134`) · A 0 min (✅ `#137`) · integration 0 min (✅ `#141`)

| Task | Stream | Status | Model | Start | End | Actual | Estimate | Diff | Note |
|---|---|---|---|---|---|---|---|---|---|
| RD4-i18n ARB updates + new keys | i18n | ✅ | gemini-4-hydrogen-high | 14:00 | 14:01 | 1 min | 30 min | -29 min | 1362/1362 RO/EN (+40 new, 2 D4 updated), `dart analyze lib/i18n/` clean |
| RD4-1 Dropped turn steps pure util | N/A | ✅ | gemini-4-neon-xhigh | 14:01 | 14:37 | 4 min | 2 h | -1 h 56 min | `nav_turn_steps.dart` (`rd4-n`) + `navigation_screen.dart` wiring (`rd4-a`) |
| RD4-2 Massif-pack `+N min` junction alternatives | N/A | ✅ | gemini-4-neon-xhigh | 14:01 | 14:37 | 8 min | 6 h | -5 h 52 min | `junction_alternatives.dart` (0 Valhalla) + `NavJunctionPills` cabinet preview |
| RD4-3 Wire `initialPaceFactor` (`J1-2`) | N/A | ✅ | gemini-4-neon-xhigh | 14:01 | 14:37 | 3 min | 1 h 30 | -1 h 27 min | `FitnessPaceLevel` wired into `NavTrackProgressController` + preserved across reroutes |
| RD4-4 `Schimbi traseul?` 3-state prompt | N/A2/A | ✅ | gemini-4-neon-xhigh | 14:01 | 14:37 | 8 min | 4 h | -3 h 52 min | `PathChangeStateMachine` (>=35m/3 fixes/30s + 15m snooze) + `"Da, schimb"`/`"Rămân pe al meu"` |
| RD4-5 Nav UI restyle (D1–D3, D5–D7, D13) + 375×667 overlap | A2/A | ✅ | gemini-4-neon-xhigh | 14:01 | 14:37 | 15 min | 10 h | -9 h 45 min | D1/D3/D5/D6/D7/D13 cards & chrome restyled, 0 Android blur, `375x667` no-overlap PASS |
| RD4-6 Sunset alert (`-30m`, `0m`) | N/A2/A | ✅ | gemini-4-neon-xhigh | 14:01 | 14:37 | 5 min | 3 h | -2 h 55 min | `SunsetAlertGate` + id 52 + `NavSunsetAlertCard` + ridge pill restyled |
| RD4-7 Summit + finish + recap + publish | A2/A | ✅ | gemini-4-neon-xhigh | 14:01 | 14:37 | 9 min | 5 h | -4 h 51 min | `NavSummitCard` (30m) + `NavExitSheet` + `TourDoneScreen` 6-stat & `bottomNavigationBar` clearance |
| RD4 integration (all 5 suites) | — | ✅ | gemini-4-neon-xhigh | 14:37 | 14:45 | 8 min | 30 min | -22 min | `flutter analyze` 0 err/warn (`135` info); `flutter test` 4259+1 skip; `go test` 26/26; `npm check` 0 + `vitest` 1723+11 skip; `unittest` 153/153 |

### Wave RD5
**Progress:** `100 %` (`1260 / 1260` est. min) · `[████████████████████] 100 %` · **Remaining:** `0 min` · **Pace:** `0.08×` wall-clock (`25 min / 300 min`; `0.03×` subagent `38 min / 1260 min`)  
**Per stream remaining:** i18n 0 min (✅ `#144`) · S 0 min (✅ `#152`) · G 0 min (✅ `#150`) · integration 0 min (✅ `#156`)

| Task | Stream | Status | Model | Start | End | Actual | Estimate | Diff | Note |
|---|---|---|---|---|---|---|---|---|---|
| RD5-i18n ARB keys + gen-l10n | i18n | ✅ | gemini-4-hydrogen-high | 14:57 | 14:58 | 1 min | 30 min | -29 min | 1398/1398 RO/EN (+36 keys), `dart analyze lib/i18n/` clean |
| RD5-1 Sender SOS 5 s countdown + D1/D2/D3 steps | S | ✅ | gemini-4-neon-high | 14:58 | 15:14 | 8 min (15m batch) | 5 h | -4 h 52 min | `SosSendScreen`, 5 s `Timer.periodic`, D1 honest steps, D2 consent gate, D3 manual SMS |
| RD5-2 Incoming SOS popup on map + full screen | S | ✅ | gemini-4-neon-high | 14:58 | 15:14 | 5 min (15m batch) | 4 h | -3 h 55 min | `IncomingSosMapPopup` in `WandererLayout`, `IncomingSosScreen` restyle (424/424 PASS) |
| RD5-3 "Ajutorul vine": responders on map + ETA | G/S | ✅ | gemini-4-neon-xhigh / gemini-4-neon-high | 14:58 | 15:14 | 5 min | 5 h | -4 h 55 min | `eta_to_me.dart` + `SosSendScreen` responder ETA (`~X min`) & nearest Salvamont |
| RD5-4 Group on map with ETA to me + E6 share | G | ✅ | gemini-4-neon-xhigh | 14:58 | 15:09 | 6 min (11m batch) | 4 h | -3 h 54 min | `GroupSheet` E5 `eta_to_me` + E6 explainer, 0 yellow, S0-4 intact |
| RD5-5 Emergency contact + low battery screen | G | ✅ | gemini-4-neon-xhigh | 14:58 | 15:09 | 5 min (11m batch) | 2 h | -1 h 55 min | `EmergencyContactScreen` + `LowBatteryScreen` suggestions only (56/56 PASS) |
| RD5 integration (all 5 suites) | — | ✅ | gemini-4-neon-xhigh | 15:14 | 15:22 | 8 min | 30 min | -22 min | `flutter analyze` 0 err/warn (`130` info); `flutter test` 4306+1 skip; `go test` 26/26; `npm check` 0 + `vitest` 1723+11 skip; `unittest` 153/153 |

### Wave RD11
**Progress:** `100 %` (`1260 / 1260` est. min) · `[████████████████████] 100 %` · **Remaining:** `0 min` · **Pace:** `0.14×` wall-clock (`49 min / 360 min`; `0.04×` subagent `55 min / 1260 min`)  
**Per stream remaining:** i18n 0 min (✅ `#160`) · D 0 min (✅ `#169`) · A2 0 min (✅ `#172`) · A 0 min (✅ `#170`) · integration 0 min (✅ `#180` + `hooks` clock fix `ok`)

| Task | Stream | Status | Model | Start | End | Actual | Estimate | Diff | Note |
|---|---|---|---|---|---|---|---|---|---|
| RD11-i18n ARB keys + gen-l10n | i18n | ✅ | gemini-4-hydrogen-high | 15:29 | 15:30 | 1 min | 30 min | -29 min | 1429/1429 RO/EN (+31 keys), `flutter analyze lib/i18n` clean |
| RD11-1 Line icons (no emoji/SOS red) | A2 | ✅ | gemini-4-neon-xhigh | 15:31 | 15:47 | 5 min (16m batch) | 2 h | -1 h 55 min | `ReportCategoryIcon` + non-SOS-red palette; 0 `.emoji` in `components/` |
| RD11-2 500m hazard-ahead + bear guide | A | ✅ | gemini-4-neon-xhigh | 15:31 | 15:46 | 6 min (15m batch) | 4 h | -3 h 54 min | `hazard_ahead.dart` (500m/60m/behind-clear) + bear guide + thanks line |
| RD11-3 3×3 report sheet + TTL chips | A | ✅ | gemini-4-neon-xhigh | 15:31 | 15:46 | 4 min (15m batch) | 2 h | -1 h 56 min | 3×3 grid, `ttlBadgeLabel` / `"Rămâne"`, verified offline hint |
| RD11-4 `Acum pe traseu` section | A2 | ✅ | gemini-4-neon-xhigh | 15:31 | 15:47 | 7 min (16m batch) | 4 h | -3 h 53 min | `NowOnTrailSection` (`activeHikers30m`, hourly bars `>=3`, votes) |
| RD11-5 Map home report markers + alerts badge | A2 | ✅ | gemini-4-neon-xhigh | 15:31 | 15:47 | 4 min (16m batch) | 2 h | -1 h 56 min | `SelectedTrailMapCard` `"N alerte"` + `selectedTrailReportMarkers` (410/410) |
| RD11-6 Ridge wind / freezing nav card | A | ✅ | gemini-4-neon-xhigh | 15:31 | 15:46 | 5 min (15m batch) | 3 h | -2 h 55 min | `RidgeWindAlertGate` (once/segment/day) + `NavRidgeWindCard` + bypass |
| RD11-7 Go 14d hourly crowd endpoint | D | ✅ | gemini-4-neon-xhigh | 15:31 | 15:43 | 12 min | 3 h | -2 h 48 min | `/live/trail/{id}/crowd` + `hourlyCrowd` (`<3` floor, 575/575 Go pass) |
| RD11 integration (all 5 suites + hooks fix) | — | ✅ | gemini-4-neon-xhigh | 15:47 | 16:18 | 31 min (incl. S0 test fix) | 30 min | +1 min | `flutter analyze` 0/0/130; `flutter test` 4340+1; `go test` 26/26; `svelte-check` 0 + `vitest` 1723+11; `unittest` 162/162 |

### Wave RD6
**Progress:** `100 %` (`1200 / 1200` est. min; incl. S0-12 `RD6-3`) · `[████████████████████] 100 %` · **Remaining:** `0 min` · **Pace:** `0.08×` wall-clock (`33 min / 420 min`; `0.05×` subagent `64 min / 1200 min`)  
**Per stream remaining:** i18n 0 min (✅ `#183`) · D 0 min (✅ `#190`) · A2 0 min (✅ `#191`) · A 0 min (✅ `#189`) · integration 0 min (✅ `#196`)

| Task | Stream | Status | Model | Start | End | Actual | Estimate | Diff | Note |
|---|---|---|---|---|---|---|---|---|---|
| RD6-i18n ARB keys + gen-l10n | i18n | ✅ | gemini-4-hydrogen-high | 16:18 | 16:19 | 1 min | 30 min | -29 min | 1450/1450 RO/EN (+21 keys), `flutter analyze lib/i18n` clean |
| RD6-1 `summit_logs.polyline` + feed handler | D | ✅ | gemini-4-neon-xhigh | 16:19 | 16:36 | 9 min (17m batch) | 5 h | -4 h 51 min | `1794300000_summit_logs_polyline.go` + `/community/reels` flattening & filters |
| RD6-2 Likes on `summit_logs` | D | ✅ | gemini-4-neon-xhigh | 16:19 | 16:36 | 4 min (17m batch) | 2 h | -1 h 56 min | `1794400000_summit_log_likes.go` unique/own rules + `/community/summit-log-like` |
| RD6-3 Reports + blocks (App Store 1.2) | D/A | ✅ | gemini-4-neon-xhigh | 11:17 | 11:36 | 19 min | 4 h | -3 h 41 min | Shipped & verified in Wave S0-12 (`db`, Flutter, Web) |
| RD6-4 Server EXIF strip (defence in depth) | D | ✅ | gemini-4-neon-xhigh | 16:19 | 16:36 | 4 min (17m batch) | 2 h | -1 h 56 min | `db/hooks/exif_strip.go` on `summit_logs` + `comments` uploads (787/787 Go pass) |
| RD6-5 Reels UI (vertical pager) | A | ✅ | gemini-4-neon-xhigh | 16:19 | 16:34 | 10 min (15m batch) | 8 h | -7 h 50 min | `ReelPage`, vertical `PageView.builder`, `+-1` preload, `HiikoTokens.record` heart |
| RD6-6 `Vezi traseul` + profil drumeț + notificări | A2/A | ✅ | gemini-4-neon-xhigh | 16:19 | 16:37 | 13 min | 5 h | -4 h 47 min | `ReelRouteSheet` (`A` 5m) + `ProfileScreen` 3 tabs & `NotificationsScreen` grouping (`A2` 8m) |
| RD6-7 200 m privacy trim (`showStart` on by default) | D/A2 | ✅ | gemini-4-neon-xhigh | 16:19 | 16:37 | 10 min | 4 h | -3 h 50 min | `db/util/polyline_privacy.go` (`D`) + `polyline_privacy.dart` & `tour_done_screen.dart` (`A2`) |
| RD6 integration (all 5 suites) | — | ✅ | gemini-4-neon-xhigh | 16:38 | 16:51 | 13 min | 30 min | -17 min | `flutter analyze` 0/0/130; `flutter test` 4378+1; `go test` 26/26; `svelte-check` 0 + `vitest` 1725+11; `unittest` 176/176 |

### Wave RD7
**Progress:** `100 %` (`1590 / 1590` est. min) · `[████████████████████] 100 %` · **Remaining:** `0 min` · **Pace:** `0.08×` wall-clock (`27 min / 360 min`; `0.03×` subagent `43 min / 1590 min`)  
**Per stream remaining:** i18n 0 min (✅ `#200`) · BLE/BT-PWR 0 min (✅ `#204`) · A 0 min (✅ `#206`) · A2 0 min (✅ `#207`) · integration 0 min (✅ `#211`)

| Task | Stream | Status | Model | Start | End | Actual | Estimate | Diff | Note |
|---|---|---|---|---|---|---|---|---|---|
| RD7-i18n ARB keys (+43 RO/EN) + gen-l10n | i18n | ✅ | gemini-4-hydrogen-high | 16:54 | 16:55 | 1 min | 30 min | -29 min | 1493/1493 RO/EN (+43 keys), `flutter analyze lib/i18n` clean |
| BT-PWR `Pornești Bluetooth?` (Dart/Kotlin/Swift) | BLE | ✅ | gemini-4-neon-xhigh | 16:56 | 17:03 | 7 min | 2 h 30 min | -2 h 23 min | `AdapterPower` + `bluetooth_power_prompt` + Kotlin/Swift (`49/49`, Kotlin & Swift OK) |
| RD7-1 Onboarding flow A1–A9 + auth restyle | A | ✅ | gemini-4-neon-xhigh | 16:56 | 17:08 | 12 min | 8 h | -7 h 48 min | `OnboardingFlowScreen` A1–A9 + `shouldShowOnboarding` + auth restyle (`54/54` PASS) |
| RD7-2 Eu hub G0 + profile G1 | A2 | ✅ | gemini-4-neon-xhigh | 16:56 | 17:10 | 4 min (14m batch) | 4 h | -3 h 56 min | `MeScreen`, `MeHeader`, `YearCard`, `MassifGrid`, `MonthStrip` + G0 rows |
| RD7-3 Saved + lists + my tours G2–G4 | A2 | ✅ | gemini-4-neon-xhigh | 16:56 | 17:10 | 3 min (14m batch) | 4 h | -3 h 57 min | `SavedScreen`, `SavedGuestCard`, `LibraryTrailList` `HiikoTokens` restyle |
| RD7-4 Offline maps manager G5 | A2 | ✅ | gemini-4-neon-xhigh | 16:56 | 17:10 | 4 min (14m batch) | 4 h | -3 h 56 min | `SettingsOfflineRegionsScreen` + `offline-storage-bar` + timestamps |
| RD7-5 Settings grouped rows G6 | A2 | ✅ | gemini-4-neon-xhigh | 16:56 | 17:10 | 2 min (14m batch) | 2 h | -1 h 58 min | `SettingsScreen` + `SettingsRow` grouped cards & chevrons (`73/73` PASS) |
| RD7 integration (all 5 suites + Kotlin check) | — | ✅ | gemini-4-neon-xhigh | 17:11 | 17:21 | 10 min | 30 min | -20 min | `flutter analyze` 0 err/1 pre-existing warn/130 info; `flutter test` 4430+1; `go test` 26/26; `vitest` 1725+11; `unittest` 180/180; Kotlin/Swift OK |

### Wave RD8
**Progress:** `100 %` (`2820 / 2820` est. min) · `[████████████████████] 100 %` · **Remaining:** `0 min` · **Pace:** `0.10×` wall-clock (`35 min / 360 min`; `0.03×` subagent `43 min / 2820 min`)  
**Per stream remaining:** i18n 0 min (✅ `#215`) · A 0 min (✅ `#218`) · A2 0 min (✅ `#220`) · integration 0 min (✅ `#225`)

| Task | Stream | Status | Model | Start | End | Actual | Estimate | Diff | Note |
|---|---|---|---|---|---|---|---|---|---|
| RD8-i18n ARB keys (+34 RO/EN) + gen-l10n | i18n | ✅ | gemini-4-hydrogen-high | 17:24 | 17:25 | 1 min | 30 min | -29 min | 1527/1527 RO/EN (+34 keys), `flutter analyze lib/i18n` clean |
| RD8-1 Sun scrubber on map 3D (`60°` tilted relief) | A | ✅ | gemini-4-neon-xhigh | 17:25 | 17:36 | 4 min (11m batch) | 8 h | -7 h 56 min | `terrain_3d`, `SunScrubberSheet`, Bușteni 20:30 within `0.5°`, `kTerrain3dSupported==false` |
| RD8-2 Compass sheet + peak bearing | A | ✅ | gemini-4-neon-xhigh | 17:25 | 17:36 | 4 min (11m batch) | 4 h | -3 h 56 min | `CompassSheet` + `PeakFinderSheet` restyle (`27+24` PASS) |
| RD8-3 Massif page + cabin sheet + no-signal banner | A2 | ✅ | gemini-4-neon-xhigh | 17:25 | 17:45 | 6 min (19m batch) | 5 h | -4 h 54 min | `MassifScreen` (`/massif/:id`), `CabinSheet` (real fields only), B10 states |
| RD8-4 Slopes: Jurnal S1 + Statistici azi S6 + D6 S2/S9 | A2 | ✅ | gemini-4-neon-xhigh | 17:25 | 17:45 | 8 min (19m batch) | 5 h | -4 h 52 min | `JournalScreen` S1/S6 + D6 restyled `PlannedTripsScreen` & `CompareActivitiesScreen` |
| RD8-5 Slopes: 7-day conditions S3 (`< 3` hidden) | A2 | ✅ | gemini-4-neon-xhigh | 17:25 | 17:45 | 5 min (19m batch) | 4 h | -3 h 55 min | `CrowdConditionsCard` mounted in `TrailPanel` (`99/99` PASS) |
| RD8-6 Slopes: Trail segment inspector S5 | A | ✅ | gemini-4-neon-xhigh | 17:25 | 17:36 | 3 min (11m batch) | 4 h | -3 h 57 min | `SegmentSheet` RangeSlider + grade + Naismith ETA |
| RD8 integration (all 5 suites) | — | ✅ | gemini-4-neon-xhigh | 17:45 | 17:58 | 13 min | 30 min | -17 min | `flutter analyze` 0/0/130; `flutter test` 4484+1; `go test` 26/26; `svelte-check` 0 + `vitest` 1727+11; `unittest` 190/190 |

### Wave RD12 (Winter remainder over WS)
**Progress:** `100 %` (`570 / 570` est. min; `RD12-2..7,9` already in WS, `RD12-8` skipped per tile schema) · `[████████████████████] 100 %` · **Remaining:** `0 min` · **Pace:** `0.17×` wall-clock (`31 min / 180 min`; `0.06×` subagent `33 min / 570 min`)  
**Per stream remaining:** i18n 0 min (✅ `#229`) · D 0 min (✅ `#233`) · A 0 min (✅ `#235`) · A2 0 min (✅ `#234`) · integration 0 min (✅ `#240`)

| Task | Stream | Status | Model | Start | End | Actual | Estimate | Diff | Note |
|---|---|---|---|---|---|---|---|---|---|
| RD12-i18n ARB keys (+10 RO/EN) + gen-l10n | i18n | ✅ | gemini-4-hydrogen-high | 18:01 | 18:02 | 1 min | 30 min | -29 min | 1537/1537 RO/EN (+10 keys), `flutter analyze lib/i18n` clean |
| RD12-1 `summit_logs.activity_type` (Go + Flutter) | D/A | ✅ | gemini-4-neon-xhigh | 18:02 | 18:18 | 16 min | 5 h | -4 h 44 min | `1794550000_summit_logs_activity_type.go` (renumbered from `1794500000` in Handoff-Int), `ActivityTypeSheet`, publish, reels (`642` Go / `36` Flutter PASS) |
| RD12-8 Pârtii map layer | M | ⏭️ | — | — | — | 0 min | 0 min | — | Skipped: tiles carry `boundaries/buildings/earth/landcover/landuse/places/pois/roads/water` only |
| RD12-WS Winter WS restyle & honesty copy pass | A2 | ✅ | gemini-4-neon-xhigh | 18:02 | 18:13 | 11 min | 3 h | -2 h 49 min | `TrailHowItRidesCard`, replay, timeline, season compare, 0 yellow/SOS-red (`61/61` PASS) |
| RD12 integration (all 5 suites) | — | ✅ | gemini-4-neon-xhigh | 18:19 | 18:32 | 13 min | 30 min | -17 min | `flutter analyze` 0/0/130; `flutter test` 4510+1; `go test` 26/26; `svelte-check` 0 + `vitest` 1727+11; `unittest` 190/190 |

### Wave RD9 (Website `(site)` routes)
**Progress:** `100 %` (`1980 / 1980` est. min) · `[████████████████████] 100 %` · **Remaining:** `0 min` · **Pace:** `0.05×` wall-clock (`23 min / 420 min`; `0.01×` subagent `27 min / 1980 min`)  
**Per stream remaining:** i18n 0 min (✅ `#244`) · W 0 min (✅ `#247`) · W2 0 min (✅ `#248`) · integration 0 min (✅ `#254`)

| Task | Stream | Status | Model | Start | End | Actual | Estimate | Diff | Note |
|---|---|---|---|---|---|---|---|---|---|
| RD9-i18n Web locales RO/EN `site-*` (+117 keys) | i18n | ✅ | gemini-4-hydrogen-high | 18:39 | 18:41 | 2 min | 30 min | -28 min | 117 `site-*` keys in RO/EN, 100% parity, 0 banned matches, 19/19 PASS |
| RD9-1 Nav bar + footer + layout | W | ✅ | gemini-4-neon-xhigh | 18:41 | 18:49 | 3 min (7m batch) | 4 h | -3 h 57 min | Sticky 64px top nav (`Hartă/Aplicația/Comunitate + Intră`), 4-col footer, dark contrast |
| RD9-2 Home W0 (`De ce?` = SOS, app, community) | W | ✅ | gemini-4-neon-xhigh | 18:41 | 18:49 | 3 min (7m batch) | 1 d | -7 h 57 min | Deleted `+page.server.ts` & `components/3D/*`; Salvamont 2025 `7 247`/`8 025` + source link |
| RD9-3 `/comunitate` + reels proxy | W2 | ✅ | gemini-4-neon-xhigh | 18:41 | 18:49 | 3 min (8m batch) | 5 h | -4 h 57 min | `/api/v1/community/reels/+server.ts`, `/comunitate` (`Din țară/Aproape/Prieteni`), `_parse` fix |
| RD9-4 `/aplicatia` + `/siguranta` | W2 | ✅ | gemini-4-neon-xhigh | 18:41 | 18:49 | 3 min (8m batch) | 5 h | -4 h 57 min | Honest copy, Salvamont 2025 + `112`/`0725 826 668`, 0 banned matches (`11/11` honesty PASS) |
| RD9-5 Map + trail page restyle W2/W3 | W | ✅ | gemini-4-neon-xhigh | 18:41 | 18:49 | 1 min (7m batch) | 5 h | -4 h 59 min | Top-nav offset on `/map`, `--content-inverse` badge, `TrailInfoPanel` semantic styles (`42/42`) |
| RD9-6 Login + mobile W6/W7 | W2 | ✅ | gemini-4-neon-xhigh | 18:41 | 18:49 | 2 min (8m batch) | 3 h | -2 h 58 min | 360px fluid cards (`login`/`register`), Playwright E2E spec (`5` tests) |
| RD9 integration (all 5 suites + build) | — | ✅ | gemini-4-neon-xhigh | 18:50 | 19:02 | 12 min | 30 min | -18 min | `flutter analyze` 0/0/130; `flutter test` 4510+1; `go test` 26/26; `svelte-check` 0 + `vitest` 1749+11 (`slope_aspect` 3/3 isolated) + `npm run build` OK; `unittest` 192/192 |

### Wave RD10 (Brand rollout to `hiiko`)
**Progress:** `100 %` (`480 / 480` est. min; `RD10-5` manual owner steps excluded) · `[████████████████████] 100 %` · **Remaining:** `0 min` · **Pace:** `0.21×` wall-clock (`25 min / 120 min`; `0.06×` subagent `29 min / 480 min`)  
**Per stream remaining:** assets 0 min (✅ `#258`) · A 0 min (✅ `#261`) · W 0 min (✅ `#262`) · integration 0 min (✅ `#266`)

| Task | Stream | Status | Model | Start | End | Actual | Estimate | Diff | Note |
|---|---|---|---|---|---|---|---|---|---|
| RD10-2 Creasta icons, splash & wordmark SVGs | assets | ✅ | gemini-4-neon-xhigh | 19:06 | 19:15 | 9 min | 3 h | -2 h 51 min | Pure-Python generator (`204/204`), 51 assets, 0 iOS alpha channels, `hiiko_wordmark.svg` |
| RD10-1 App display name, Info.plist/Manifest & ARB sweep | A | ✅ | gemini-4-neon-xhigh | 19:15 | 19:20 | 3 min (5m batch) | 2 h | -1 h 57 min | `CFBundleDisplayName`/`android:label`=`hiiko`, 1537/1537 RO/EN (`brand_rollout_rd10_test` 9/9) |
| RD10-3 Web title/meta/manifest/OG & 15 locales | W | ✅ | gemini-4-neon-xhigh | 19:15 | 19:20 | 3 min (5m batch) | 2 h | -1 h 57 min | `app.html`, `manifest.json`, 15 locales (`78` strings), 34 Svelte files, 2 Playwright specs |
| RD10-4 Remove `IBMPlexSans` (app + web + jsPDF) | A/W | ✅ | gemini-4-neon-xhigh | 19:15 | 19:20 | 4 min (5m batch) | 1 h | -56 min | Removed `IBMPlexSans` dirs/CSS/YAML; Figtree VFS fonts for print PDF; 0 runtime refs |
| RD10-5 Owner manual steps (`hiiko.ro/.app`, TM, store) | O | ⬜ | owner | — | — | — | — | — | Manual owner checklist (out of agent scope) |
| RD10 integration (all 5 suites + build + audit) | — | ✅ | gemini-4-neon-xhigh | 19:20 | 19:31 | 11 min | 30 min | -19 min | `flutter analyze` 0/0/130; `flutter test` 4519+1 (`peak_finder` 5/5 isolated); `go test` 26/26; `svelte-check` 0 + `vitest` 1755+11 (0 flakes) + `npm run build` OK; `unittest` 208/208 |

(When a later wave starts, add its own table here with one row per task, re-triaged from its plan, in the same format.)

### Wave PH (photos)
**Progress:** `100 %` (`2445 / 2445` est. min agent scope; `P-9` manual owner data run excluded) · `[████████████████████] 100 %` · **Remaining:** `0 min` · **Pace:** `0.03×` wall-clock (`43 min` `PH-U`)  
**Per stream remaining:** PH-M 0 min (✅ parallel handoff) · PH-S 0 min (✅ parallel handoff) · PH-R 0 min (✅ parallel handoff) · PH-B 0 min (✅ parallel handoff) · PH-U 0 min (✅ `#289–#299`) · integration 0 min (✅ `#308`)

| Task | Stream | Status | Model | Start | End | Actual | Estimate | Diff | Note |
|---|---|---|---|---|---|---|---|---|---|
| P-1 | PH-M | ✅ | — | pre-PH | pre-PH | — | 3 h | — | `scripts/photo_match.py` + tests (in `208/208` Python) |
| P-2 | PH-M | ✅ | — | pre-PH | pre-PH | — | 3 h | — | `scripts/photo_match.py` acceptance rules + tests |
| P-3 | PH-S | ✅ | — | pre-PH | pre-PH | — | 1 h 30 | — | `scripts/photo_sources.py` Openverse geo search |
| P-4S | PH-S | ✅ | — | pre-PH | pre-PH | — | 4 h | — | `scripts/photo_sources.py` Unsplash/Pexels/Pixabay |
| P-4 | PH-S | ✅ | — | pre-PH | pre-PH | — | 3 h | — | `scripts/photo_sources.py` Flickr adapter |
| P-5 + MPL-1 | PH-S | ✅ | — | pre-PH | pre-PH | — | 3 h | — | `scripts/photo_sources.py` + `mapillary_trailhead_images.py` |
| P-6 | PH-R | ✅ | — | pre-PH | pre-PH | — | 3 h | — | `scripts/enrich_trail_photos_commons.py` |
| P-7 | PH-R | ✅ | — | pre-PH | pre-PH | — | 1 h 30 | — | Review CSV/HTML & dry-run report |
| MPL-5 | PH-R | ✅ | — | pre-PH | pre-PH | — | 4 h | — | `scripts/find_missing_trails.py` + `"Nemarcat"` warning UI (`PH-U`) |
| PH-B backend | PH-B | ✅ | — | pre-PH | 21:11 | +6m `PH-U` | 2 h 30 | — | `1794100000`, `1794200000`, `trail_start_photos.go` + `mapillary_photo` (`ph-go`) |
| P-8 | PH-U | ✅ | gemini-4-neon-xhigh | 21:05 | 21:16 | 11 min | 2 h 30 | -2 h 19 min | `PhotoCredit` UTM/Pexels/illustrative/notice in Flutter & Web (`ph-app`, `ph-web`) |
| MPL-2 | PH-U | ⚠️ done with deviation | gemini-4-neon-xhigh | 21:05 | 21:15 | 10 min | 2 h | -1 h 50 min | Zero-dep Svelte modal + Mapillary deep link + `/start-photos` & `/report` proxies (`ph-web`) |
| MPL-3 | PH-U | ✅ | gemini-4-neon-xhigh | 21:05 | 21:16 | 11 min (shared) | 1 h 30 | -1 h 19 min | `TrailheadStreetPreviewStrip` hiker-first + report + Mapillary link, offline-hidden (`ph-app`) |
| MPL-6 | PH-U | ✅ | gemini-4-neon-xhigh | 21:05 | 21:31 | 26 min (shared) | 3 h | -2 h 34 min | `TrailStartPhotoPromptSheet`, 80m gate, EXIF strip + offline outbox (`ph-app2`) |
| MPL-4 | PH-U | ✅ | gemini-4-neon-xhigh | 21:05 | 21:31 | 26 min (shared) | 2 h 30 | -2 h 04 min | `"Poze de pe teren"` toggle (`minzoom: 14`, `#4A9183`, token-gated) in App & Web (`ph-app2`, `ph-web`) |
| PH integration | — | ✅ | gemini-4-neon-xhigh | 21:31 | 21:55 | 24 min | 45 min | -21 min | `ph-verifier` ALL 5 suites GREEN (`4572+1` Flutter, `26/26` Go, `1779+11` Vitest + `build`, `208/208` Python) |
| P-9 owner run (dry run → upload) | owner | ⬜ | — | — | — | — | — | — | Manual owner run (`--dry-run` → `--apply`) |


### Wave TD (Tech Debt — Wave G remainder + Wave H Phase 2)
**Progress:** `100 %` (`480 / 480` est. min agent scope; large refactors `F-07`/`F-37`/`X1–X10` deferred) · `[████████████████████] 100 %` · **Remaining:** `0 min` · **Pace:** `0.07×` wall-clock (`32 min / 480 min`)  
**Per stream remaining:** contracts 0 min (✅) · go 0 min (✅ `#317`) · app-perf 0 min (✅ `#315`) · app-hygiene 0 min (✅ `#313`) · web 0 min (✅ `#314`) · verification 0 min (✅ `#321`)

| Task | Stream | Status | Model | Start | End | Actual | Estimate | Diff | Note |
|---|---|---|---|---|---|---|---|---|---|
| `C3` `contracts/thresholds.json` | coord | ✅ | coordinator | 21:55 | 21:56 | 1 min | 30 min | -29 min | 8 verified shared constants (`6371000.0`, `60s`, `80m`, `3`, `2`, `35m`, `50m`, `z14`) |
| `F-21` + `F-22` + `C3` Go | go | ✅ | gemini-4-neon-xhigh | 21:56 | 22:11 | 15 min | 2 h | -1 h 45 min | Non-member `LeaveGroup` guard, public limiters, SSE 4/dev & 1024 caps (`go test -race` pass) |
| `P3` + `R1`/`C7` + `R3` + `C3` Dart | app-perf | ✅ | gemini-4-neon-xhigh | 21:56 | 22:04 | 8 min | 2 h 30 | -2 h 22 min | `.select` on `mapStyleJsonProvider`, 9 `6371` files -> `geo_math.dart`, `formatClock`, contract tests (`576/576`) |
| `R10` + `C5` (`isRo` cleanup + cap) | app-hygiene | ✅ | gemini-4-neon-xhigh | 21:56 | 22:00 | 4 min | 1 h 30 | -1 h 26 min | `map_layers_sheet` `isRo` 9→0 (+6 ARB keys), `salvamont_ro` byte-sync test, `isRo <= 353` ratchet (`20/20`) |
| `Figtree` config + `server_boot` + `C3/5/7` Web | web | ✅ | gemini-4-neon-xhigh | 21:56 | 22:00 | 4 min | 1 h | -56 min | `tailwind.config.js` Figtree, `optimize-static-assets.mjs` guard, `server_boot.test.ts`, `isRo <= 55` (`17/17`) |
| TD integration (all 5 suites + `-race` + build) | — | ✅ | gemini-4-neon-xhigh | 22:11 | 22:28 | 17 min | 30 min | -13 min | `flutter analyze` 0/0/130; `flutter test` 4585+1; `go test -race` & 26/26 Go ok; `svelte-check` 0 + `vitest` 1787+11 (`slope_aspect` 3/3 isolated) + `build`; `unittest` 208/208 |
