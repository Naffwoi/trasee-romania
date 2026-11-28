# Wave F — Fixes from the 2026-11-21 field test (Predeal – Gârbova – Azuga, 3 phones) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.
>
> **Execution in this repo:** Antigravity orchestrates; Claude Code verifies afterwards. **Phase 1:** do **Step 0** serially, then run the five streams G1–G5 **in parallel**, then Integration. **Phase 2** (stream G6, main map during a hike) starts only after Phase 1 is integrated and verified, because it builds on G3's `replaceActiveRoute` and edits files G4/G5 own in Phase 1. In both phases each subagent edits ONLY the files (and, for `navigation_screen.dart`, ONLY the methods) its Ownership row gives it, tests written before code.  Nobody commits, pushes, deploys, runs `pod install` or touches `app/ios/Podfile.lock`. Nobody sends an SOS to `trasee.skillfy.ro`.

**Goal:** Fix what the owner hit on the first real group hike: the position jumps (worst when standing still), the recorded track has holes and keeps impossible jumps, the group got lost and had to be recreated twice, the app froze with a black screen, there is no „Schimbă ruta” when you take another path to the same place, and a received SOS is only a plain notification. Add a step counter as a motion check, and make the group's phones actually help each other's position.

**Architecture:** Targeted changes on `feat/accounts`. No new pub dependency, no migration, no ObjectBox change (new persisted state goes in small JSON files next to the existing ones). Native code changes only in the existing `MountainMotionPlugin` (Kotlin/Swift) and `MainActivity.kt`. One new Android permission (`USE_FULL_SCREEN_INTENT`) and, per DF-1, `ACTIVITY_RECOGNITION`.

**Tech Stack:** Flutter (Riverpod, `maplibre: 0.3.7`, `flutter_local_notifications 18.0.1`, `geolocator`, tracelet), Kotlin/Swift plugins, Go PocketBase v0.38.

**Spec:** the owner's message of 2026-11-21: „este mega enervat cum sare semnalul, era vorba ca în grup să se unească semnalele pentru o mai bună precizie, se poate conecta cu pedometrul? și dacă o iei pe un alt drum să îți spună «schimbă ruta» dacă vede că duce în același loc, dacă vede că există un drum dacă te abați să te redirecționeze pe el, aplicația se blochează și face blackscreen, plus problemele de grup. în plus la SOS, doar primești notificare, nu îți apare pe ecran.” Plus: „a avut și Strava un rateu când am stat pe loc.”

## Detail files

This file is the overview: findings, decisions, ownership and a summary of every task. The steps an implementer follows, with complete code, tests and line numbers checked against the working tree, are in [`2026-11-21-wave-f/`](2026-11-21-wave-f/):

| File | Content |
|---|---|
| [00-contracts.md](2026-11-21-wave-f/00-contracts.md) | Names, types and file paths shared between streams. Fixed. |
| [01-references.md](2026-11-21-wave-f/01-references.md) | Open-source projects, official docs and papers behind the choices, with licences (the repo is AGPL-3.0: MIT, BSD, Apache-2.0 and GPL-3.0 code may be copied; GPL-2.0-only code and non-commercial artwork may not). |
| [02-amendments.md](2026-11-21-wave-f/02-amendments.md) | Conflicts between the stream files and how they are settled, changes taken from the references, the complete Step 0 list, the integration order. **Read before any stream file.** |
| [g1a-gps-pipeline.md](2026-11-21-wave-f/g1a-gps-pipeline.md) | G1: gate, steps, Kalman, trace, stationary authority, pipeline, replay (A1–A5, A7, A9). |
| [g1b-compass-baro-peaks.md](2026-11-21-wave-f/g1b-compass-baro-peaks.md) | G1: compass, barometer, peak finder (A6, A8, A10). |
| [g2-group.md](2026-11-21-wave-f/g2-group.md) | G2: group that survives, consensus fusion (B1–B4). |
| [g3-route-switch.md](2026-11-21-wave-f/g3-route-switch.md) | G3: „Schimbă ruta”, reroute on paths, saved-session safety, dot on the trail (C1–C8). |
| [g4-sos.md](2026-11-21-wave-f/g4-sos.md) | G4: incoming SOS on screen (D1–D4). |
| [g5-crashes.md](2026-11-21-wave-f/g5-crashes.md) | G5: safe camera, crash loops, resume, crash log, mock id (E0–E5). |
| [g6-main-map-switch-trail.md](2026-11-21-wave-f/g6-main-map-switch-trail.md) | Phase 2, G6: main map during a hike, mini bar, switch trail. |

**Owner decisions, 2026-11-22:** the behaviour questions are answered in [02-amendments.md](2026-11-21-wave-f/02-amendments.md) section 6. Three differ from the defaults: Back on the visible hike hides it (no „Termini tura?”), the trail-switch limit is 3 km, and Bluetooth SOS is heard whenever the app is open (AM-5). Every question not listed there keeps the default in its stream file.

**Order of authority when two files disagree:** 02-amendments → stream file → 00-contracts → this file. Each stream file opens with "Corrections to the main plan"; where a task summary below says something else (a line number, an API that does not exist, a rule the replay disproved), the correction is what gets built.

**Not run.** These are plans. Apart from G1a's pure-Dart code, which was run in plain-Dart copies together with the replay on the real fixtures, no test or analyzer result in the detail files has been checked. A test that fails for a reason its step does not predict is a plan error to report, not something to work around.


## What the field test showed (server data + Strava, 2026-11-21, times are Romania time)

Sources: PocketBase `data.db` and `auxiliary.db` (`_logs`) on the backend laptop, the app's only saved recording (`summit_logs/ix2s4aaghqiyj85`, `track_g8bjuyvsqo.gpx`), the owner's Strava activity 21071941500 (iPhone, 1 Hz, 24 274 points) and the trail GPX `1507328_ghwcy7s2gs.gpx`. Phones were not connected; crash logs from the phones are still to be collected (see „Phone logs” at the end).

| # | Finding | Evidence | Fixed in |
|---|---|---|---|
| T1 | **Position jumps and impossible steps are kept.** The app's GPX has steps of 374 m in 67 s and 34 m in 5 s (20–25 km/h on foot); 90 of 454 points are > 50 m from the Strava line, while the median distance is 0 m (same iPhone GPS). Strava itself added ≈2.5 km while the group stood still (3 h 17 min – 3 h 40 min into the hike, steps of 60–400 m, „max speed” 73 km/h). | GPX analysis | G1 |
| T2 | **Recording holes of 3–16 min** (09:33 start; gaps at 10:04–10:07, 10:08–10:13, 10:16–10:19, **10:19–10:35**, 10:39–10:42). Only 72 min / 2.6 km were saved (10:45); the rest of the day (Strava: 16.7 km, 7 h 16 min) never reached the server. | GPX + `summit_logs` | G1 |
| T3 | **The group was lost twice.** The owner's phone created `9TY47T25` (09:31, 1 join), `C7QUSH47` (09:43, 2 joins, used until ≈12:20) and `87J8WZEM` (12:20, 2 joins, used until ≈17:00). The server keeps a group 12 h, so the app forgot it (process death), it was not expired. | `trail_groups`, `_logs` | G2 |
| T4 | **Group pings faded** from ≈70 per 10 min to 2–10 per 10 min for long stretches. | `_logs` | G2 (+ G1 stationary) |
| T5 | **Freeze / black screen = native crash in MapLibre, in crash loops.** The owner's iPhone 15 Pro (app 0.2.1 build 33) has 10 crash reports for 2026-11-21, all with the **same stack**: Dart → `MLNMapView setCamera:withDuration:animationTimingFunction:edgePadding:completionHandler:` (+692) → C++ `__cxa_throw` → `abort()` (SIGABRT), main thread, from a run-loop timer (a per-frame camera tick). In `maplibre_ios-0.3.7` this selector is called with `withDuration: 0` by `moveCamera` (`lib/src/map_state.dart:246`). MapLibre's `mbgl::LatLng` throws `std::domain_error` for a NaN / non-finite / out-of-range coordinate, and an uncaught C++ exception aborts the app. Timeline: 09:31 launch → crash 09:32; then three relaunch loops where the app died **5–10 s after every start**: 11:19:05, :10, :21, :32, 11:20:45, :50 and 15:33:54, 15:34:00, :06 (so a *restored* state feeds the bad value straight back). Every crash kills the process, which is also what wiped the in-memory group (T3). No crash handler exists in the app, so nothing reached the server. **The third phone (a Samsung, Android) also crashed repeatedly and only worked again after the app was reinstalled**, i.e. after its saved data was wiped: the bad value lives in persisted state that is reloaded at start (saved navigation session / hibernation, `nav_session_persistence.dart`, ObjectBox `ActiveNavigationEntity`), not only in a live GPS fix. The Motorola had no crash. | iPhone `.ips` reports, owner report (Samsung) | G5 (E0, E0b), G3 (C7), G1 (A3) |
| T6 | **Walked another path to the same end.** Planned 9.5 km; walked 16.7 km. From km 1.6 to 6.4 and 10.4 to 14.8 the group was up to 900 m off the planned line but ended at Azuga. The app could only nag them back to the planned line. | Strava vs trail | G3 |
| T7 | **Incoming SOS = a plain notification.** 4 test SOS (08:18–08:21, two phones) were created and resolved correctly, but receivers got only a notification; nothing opens on screen, and outside the navigation screen BLE SOS packets reach no listener. | code | G4 |
| T9 | **The dot was ≈300 m away while the group sat still, with GPS reading ±9 m.** Owner's screenshots at 12:16: Google Maps puts him at Terasa Clăbucet; Strava (same iPhone) is stopped there at 45.48395, 25.59129, 1450 m for the whole break. The app's dot sits on a line ≈300 m WSW, and the „Priveliște” report he added at 12:15 was saved there (`trail_reports/te6gcilesufvl9y`: 45.48244, 25.58798; the Strava track never passes closer than 252 m to it). Navigation also showed „688 m până la potecă” from that wrong place. | screenshots + Strava + `trail_reports` | G3 (C6), G1 (A5) |
| T10 | **The heading cone points the wrong way.** Owner's screenshot at 09:39 in Predeal: walking north along Bulevardul Mihail Săulescu with the phone pointing ahead, the cone points north-west; the owner read it as „mă trimite greșit”. | screenshot + code | G1 (A6) |
| T11 | **On Android the app stopped asking for satellite fixes for 131 of the 291 minutes logged (12:18–17:09), partly while walking.** The phone's location setting stayed on the whole time (the owner confirms it); what stopped is the app's own high-accuracy request. Motorola edge 50 neo, Android 16, app 0.2.1: the app process ran all day without a crash or ANR (`dumpsys activity exit-info`, dropbox), but `dumpsys location` shows the satellite request made for the app (through Play Services' fused provider, work source `com.openwanderer.wanderer`) going `OFF`, with no network-location request for the app in those windows either (a Play Services geofence or passive listener would not appear in this log, so the app may still have received occasional fixes), for 12:18–12:25, **12:57–13:26 (29 min)**, 14:16–14:21, **14:27–15:05 (37 min)**, **15:07–15:31 (24 min)**, 15:44–15:49, **15:58–16:13 (15 min)**, 16:54–16:59, 17:01–17:07 (earlier hours rotated out of the log). Strava shows one long break (≈56 min, matching 14:27–15:05), but the group was walking during most of the other off periods. The GPS also restarted 40+ times (every tier change re-registers the request). While off, the phone sent stale positions to the group, which is what other phones then tethered to (T9). | Android `dumpsys location` vs Strava | G1 (A3, A4), G3 (C6) |
| T13 | **„Ce vârf văd în față?” is very wrong on the iPhone and fairly good on Android** (owner report). Same cause as T10: the sheet turns the panorama with `liveCompassProvider` (`components/navigation/peak_finder_sheet.dart:35`), and on iOS that heading is not referenced to north. Two smaller causes on both phones: (a) the heading is the Euler azimuth of the phone's top edge (`flutter_rotation_sensor` `Matrix3.toEulerAngles`, `atan2(-b, e)`), which becomes unstable when the phone is held upright to look at a mountain (the top edge points at the sky); (b) the panorama is computed once, from the raw fix (`routes/navigation_screen.dart:2634-2652`), with observer height = max(GPS altitude, DEM), and terrain is fetched for only 9 tiles at zoom 12 (`util/navigation/dem_tile_grid.dart:151-152`, ≈ 10 km around you), so ridges farther than that don't hide the peaks behind them. | owner report + code | G1 (A6, A10) |
| T12 | **Leaving the app during navigation and coming back: the app throws you out and stays stuck.** Owner report. Fits the iOS crashes in T5: the 11:19 and 15:33 loops are relaunches that died within 5–10 s. On resume, navigation pushes the whole breadcrumb to the native map in one call and restarts the camera/position tweens at once (`routes/navigation_screen.dart:2751-2830`), and while backgrounded the map tab's native map has been destroyed (`map_screen.dart:697-704`), so coming back rebuilds GL surfaces under load. If iOS killed the suspended app for memory, the next start restores the saved session (T5/Samsung) straight into the crash. | owner report + code | G5 (E5), G5 (E0, E0b), G3 (C7) |
| N1 | **Request: browse the main map during a hike and switch to another trail.** Today `NavigationScreen` is a full-screen route (`/trail/:id/navigate`, `/record`, `provider/router_provider.dart:552-690`) that owns every live controller (GPS pipeline, matcher, group sync, camera); leaving it ends the hike, and while it is mounted the map tab gives up its map (`provider/nav_session_hibernation_provider.dart`). | owner request | **G6 (Phase 2)** |
| T8 | 78 requests for `mock-trail-id` (comments + leaderboard, all 404). | `_logs` | G5 |

Root causes found in code (file:line as of `a522f128` + working tree):

- **T1:** tracelet's native speed gate is 15 m/s (`services/tracelet_position_source.dart:96`), made for vehicles; there is no Dart gate before the breadcrumb (`provider/navigation_provider.dart:163-171`) or the stats (`provider/navigation_stats_provider.dart:205-210`, raw fix, no accuracy check, no minimum step); fixes are stamped with `DateTime.now()` instead of the fix's own time (`tracelet_position_source.dart:325`, `navigation_provider.dart:168`); the first fix after every tier change (`setConfig`, `:251-281`) is usually poor and is kept. The stats freeze meant to start after 15 s still starts at 90 s, because `setStationary` is only called on a state change (`routes/navigation_screen.dart:531`). GPS displacement overrides „hardware says still” (`services/power/mountain_power_engine.dart:169-173`). The blue dot has no hold while still (`services/navigation/nav_camera_follow_controller.dart:128-161`).
- **T2:** two stationary machines fight: tracelet's own stationary mode (one coarse fix every 300 s after 90 s still, `tracelet_position_source.dart:110-113`) and the app's sleep tier (250 m / 500 m distance filter, `:136-139`). Leaving either needs a fix with speed or a significant-motion wake.
- **T9:** standing still makes the phone stop delivering fixes (distance filter, then tracelet's stationary mode). After 6 s without an own fix, `NavTrackProgressController.onCoasterTick` (`services/navigation/nav_track_progress_controller.dart:351-404`, every 1 s) moves the dot anyway: first **group tether** to the group members' positions (`CooperativeGpsFusion.fuse` → `groupTether`, `:364-386`), otherwise **coasting along the trail at walking pace** for up to 180 s (`GpsPaceCoaster.tickCoasting`, `util/navigation/gps_pace_coaster.dart:21-22`). The coaster only stops in the power engine's stationary *sleep* (after 90 s) or when stats are frozen (`:334-347`), and nothing asks whether the user is actually walking. When a real fix arrives, the dot snaps back: the „jumping”. Reports (`trail_reports`) take the dot position, so they inherit the error.
- **T10:** the compass comes from `flutter_rotation_sensor 0.2.0` (`provider/compass_heading_stream_provider.dart:25-39`, Euler azimuth of the display frame). On iOS that plugin calls `motionManager.startDeviceMotionUpdates(to:)` **without a reference frame** (`flutter_rotation_sensor-0.2.0/ios/Classes/FlutterRotationSensorPlugin.swift:39`), so Core Motion uses `.xArbitraryZVertical`: yaw is measured from an arbitrary direction fixed when the stream starts, not from north. The cone is therefore off by a random angle on every iPhone, every time. On Android `TYPE_ROTATION_VECTOR` is referenced to magnetic north, but there is no declination (≈ +6° in Romania), no handling of a phone held upright (Euler azimuth is unstable near 90° pitch) and no accuracy check (the cone is always drawn with accuracy 0, `nav_camera_follow_controller.dart:140`).
- **Group fusion never ran:** recording disables it (`services/navigation/nav_track_progress_controller.dart:314`, `isRecording ? null`); while navigating it returns your own fix whenever your accuracy is ≤ 12 m (`util/navigation/cooperative_gps_fusion.dart:190`), and peers are „fresh” only for 12 s (`:79`) while a still peer sends every 15–120 s; a peer without timestamp counts as fresh (`navigation_screen.dart:880`).
- **No step counter anywhere.** `MountainMotionPlugin` has accelerometer variance on Android (`MountainMotionPlugin.kt:128-170`) and `CMMotionActivityManager` on iOS (`MountainMotionPlugin.swift:89-107`); `NSMotionUsageDescription` already exists (`Info.plist:128`); `ACTIVITY_RECOGNITION` was removed from the manifest (`AndroidManifest.xml:33-46`).
- **T3:** the group lives only in memory: `provider/group_session_provider.dart:19-32` starts at `null`, nothing is saved; `nav_session_persistence.dart` / `entities/active_navigation_entity.dart` have no group. A 404 on ping is swallowed (`nav_live_sync_controller.dart:294`); create/join silently fall back to an offline Bluetooth group with a random code on any error (`navigation_screen.dart:1572-1577`, `:1609-1614`; `group_session_provider.dart:97-103`, `:135-140`).
- **T5, confirmed on iOS:** no value passed to MapLibre's camera is checked. Navigation's follow camera calls `_controller?.moveCamera(center: Geographic(lat, lon), bearing: …)` on every animation frame (`routes/navigation_screen.dart:407-412`, fed by `NavCameraFollowController._pushCamera`, `services/navigation/nav_camera_follow_controller.dart:301-311`); the marker target comes unchecked from `onFix` / `animateMarkerTo` (`:127-162`), which receive the raw fix, the fused fix, the pace coaster and the group tether. The map-tab follow (`components/map/location_follow_controller.dart:194, 252`) and `trail_map.dart:371` do the same. Bearing math is guarded (`util/map/heading_math.dart:7-26`); positions and zoom are not. Exact producer of the bad value not yet identified (fusion and pace-coaster interpolation are guarded); E0 logs it when it is caught.
- **Other freeze suspects (not seen in the iOS logs):** slope and cast-shadow images rendered synchronously on the UI isolate (`services/tile_proxy_server.dart:363-376`); DEM PNG decode on the UI isolate (`util/navigation/dem_tile_grid.dart:429, 452, 513-515`); off-trail A* falls back to the UI thread when the terrain worker did not start (`nav_track_progress_controller.dart:893-915`); the map-tab map is destroyed when navigation opens and recreated after (`routes/map_screen.dart:697-704, 755`), and navigation uses Android Hybrid Composition (`navigation_screen.dart:3291-3292`), a known black-surface pattern; no `FlutterError.onError` / `PlatformDispatcher.onError` anywhere.
- **T6:** every reroute targets the planned trail ahead of you (`util/navigation/off_trail_router.dart:273-281`); the active route can't be replaced (`nav_track_progress_controller.dart:220, 238` return early). Online, Valhalla (backend `/api/v1/valhalla/route`, answers 200) already follows real paths; offline the A* walks over terrain only, ignoring paths.
- **T7:** all channels end in `TrailLiveService._maybeNotifyNearbySos` (`services/trail_live_service.dart:362-411`) → one notification on channel `sos_emergency_alerts` (`:117-136`) without `fullScreenIntent`, alarm category or payload; iOS without interruption level. Tap on it does nothing SOS-specific (`nav_alert_notification_service.dart:48-55`). The only received-SOS UI is a banner inside navigation (`components/navigation/sos_banner_and_dialog.dart:1299`). BLE `onSosAlertReceived` is only listened to in `navigation_screen.dart:623`. No server push exists (no FCM/APNs).
- **T8:** `Trail.mock()` (`models/trail.dart:206-207`) is mounted under the skeleton while a trail loads; `trail_panel.dart:496-536` mounts comments and leaderboard for it; the guard `isLiveSummaryTrailId()` (`trail_live_summary_provider.dart:17-24`) is used only by the weather section.

## Global Constraints

- No new pub dependency, no migration, no ObjectBox schema change, no server change except where a task says so (none in this wave).
- Only Step 0 edits arb files, `AndroidManifest.xml`, `Info.plist`, `Runner.entitlements`, adds raw/bundled sound files and runs `flutter gen-l10n`.
- `app/lib/routes/navigation_screen.dart` is shared: each stream edits **only the methods listed in its Ownership row**. If a stream needs another spot, it leaves `// TODO(wave-f-integration): …` and lists it in its report; Integration wires it.
- Tests first. At Integration: `flutter analyze` 0 issues, `flutter test` green (baseline count + new tests), `go vet ./...` clean.
- No SOS is sent to the production server during tests or simulator passes. The incoming-SOS screen is checked with widget tests and with a fake event on the bus.
- User-facing copy in Romanian as you'd say it on a mountain, in the arb files (never `isRo ? … : …`).

## Owner decisions (defaults in bold)

> **Applied on the owner's go-ahead „fă planul complet” (2026-11-21): every default below, DF-1 through DF-9.** Streams treat them as decided; the owner can still change one before Antigravity starts.

| # | Decision |
|---|---|
| DF-1 | **Step counter on both platforms.** iOS: `CMPedometer` (no new permission prompt beyond Motion, already declared). Android: `TYPE_STEP_COUNTER`, which needs `ACTIVITY_RECOGNITION` (Android 10+): asked once, when navigation or recording starts, with the reason „Ca să știm când stai pe loc și să nu sară poziția”. If refused, the app keeps today's accelerometer check. Play Console note: the permission must be declared in the Data safety form („Fitness info – not collected/not shared”); not a Health-apps declaration. |
| DF-2 | **Group fusion rejects outliers, it does not average.** Phones next to each other have correlated errors, so averaging buys little; the value is: when my fix disagrees with where the group (and my steps) say I can be, my fix is dropped or pulled back. |
| DF-3 | **„Schimbă ruta” only when the new path is at most 25 % or 1 km longer than what's left of the planned trail** (whichever is larger), checked online through Valhalla. Offline the app can't draw the new path; it only stops nagging („Pari pe altă potecă spre Azuga. Oprim alertele?”). |
| DF-4 | **Incoming SOS takes over the screen like an incoming call** (Android full-screen intent + alarm sound, looping until „Am văzut”; iOS time-sensitive notification + loud sound now; **critical alerts after Apple approves the entitlement**, which the owner requests at developer.apple.com/contact/request/notifications-critical-alerts-entitlement). **Corrected after review:** on an iPhone with the ring switch on silent a Time Sensitive notification makes no sound; it only shows and vibrates. A locked, muted iPhone rings only once Apple grants the Critical Alerts entitlement (owner applies now, enabled in a later wave). With the app open on the SOS page the in-app alarm does play on a muted iPhone. |
| DF-5 | **No server push in this wave.** A killed app still can't be woken for an SOS; that needs FCM/APNs (separate wave). This wave makes SOS reach the screen whenever the app is alive (foreground, background with navigation, BLE). |
| DF-6 | **Crash log stays on the phone** (`crash_log.jsonl`, last 200 entries) and can be shared from Eu → Despre → „Trimite jurnalul de erori” (system share sheet). No crash service, no upload. |
| DF-7 | **Today's real tracks stay local.** `app/test/fixtures/field/2026-11-21/` (Strava stream every 10 s, the app's recording, the trail GPX) is in `.gitignore` because it is the owner's location data and the repo is an open-source fork. Replay tests (A9) `skip` with a clear message when the folder is missing, so CI stays green. |
| DF-8 | **Position = step-aided Kalman filter**, not just a gate: steps decide moving/still (zero-velocity when still), the filter weighs each GPS fix by its accuracy and rejects fixes that don't fit statistically, the stride length is learned from good GPS. When navigating a trail and the match is confident, the **dot** is drawn on the trail; the **recorded track** keeps the filtered (not snapped) position. Elevation from the barometer, anchored to the terrain model. Group: outlier rejection (DF-2), no averaging. |
| DF-9 | **Main map during a hike (G6):** a map button on the navigation screen minimises the hike instead of ending it; the hike keeps running (GPS, recording, group, SOS, alerts) and a slim bar on top of every tab shows „În tură · {trail} · {km} km” with a tap to return. On any trail page during a hike, the main button becomes „Schimbă pe traseul ăsta”: after a confirm, the app routes you from where you are to the nearest point of the new trail and continues on it; what you walked so far stays in the same recording, the group stays the same. |

## Ownership

| Stream | Owns |
|---|---|
| **G1** Clean GPS + steps | `services/tracelet_position_source.dart`, `services/power/mountain_power_engine.dart`, `services/power/mountain_motion_channel.dart`, `provider/navigation_provider.dart`, `provider/navigation_stats_provider.dart`, `services/navigation/nav_camera_follow_controller.dart`, `provider/compass_heading_stream_provider.dart`, `util/map/heading_math.dart`, `components/navigation/peak_finder_sheet.dart`, `util/navigation/peak_finder_engine.dart`, `util/navigation/dem_tile_grid.dart` (new `prefetchRadius` only), `navigation_screen.dart` `_openPeakFinderSheet` (≈ `:2634-2672`), new `util/navigation/fix_plausibility_gate.dart`, new `util/navigation/step_kalman_filter.dart`, new `util/navigation/nav_trace.dart`, new `test/field_replay/**`, `android/app/src/main/kotlin/**/MountainMotionPlugin.kt`, `ios/Runner/MountainMotionPlugin.swift`; in `navigation_screen.dart` only the per-fix handler (≈ `:754-841`) and the stationary push (≈ `:531`); new tests under `test/util/navigation/`, `test/services/power/`, `test/provider/navigation_stats_*` |
| **G2** Group that survives + fusion | `provider/group_session_provider.dart`, `components/navigation/group_sheet.dart`, `services/navigation/nav_live_sync_controller.dart`, `util/navigation/cooperative_gps_fusion.dart`, `services/power/radio_sync_scheduler.dart`, new `services/group_session_store.dart`; in `navigation_screen.dart` only group create/join (≈ `:1559-1614`), group sync listener (≈ `:648-660`) and peer list for fusion (≈ `:860-884`); tests `test/provider/group_session_*`, `test/util/navigation/cooperative_gps_fusion_test.dart`, `test/services/navigation/nav_live_sync_*` |
| **G3** „Schimbă ruta” + reroute on paths | `services/navigation/nav_track_progress_controller.dart`, `util/navigation/off_trail_router.dart`, `services/navigation/nav_terrain_worker_isolate.dart`, `services/navigation/nav_map_sources_controller.dart`, `services/navigation/nav_session_persistence.dart`, new `util/navigation/alternate_route_detector.dart`, new `components/navigation/route_switch_banner.dart`, `components/navigation/off_trail_sheet.dart`; in `navigation_screen.dart` only the off-trail handlers (≈ `:885-1000`) and the mount of the new banner; tests under `test/util/navigation/` (new files only), `test/services/navigation/nav_track_progress_*` |
| **G4** SOS on screen | `services/trail_live_service.dart` (`SosLocalNotificationHelper` and `_maybeNotifyNearbySos` only), `services/local_notifications_bootstrap.dart`, `services/nav_alert_notification_service.dart` (response routing only), new `services/sos/incoming_sos_bus.dart`, new `routes/incoming_sos_screen.dart`, `provider/router_provider.dart`, `lib/main.dart`, `android/app/src/main/kotlin/**/MainActivity.kt`, `actions/request_start_permissions.dart`; in `navigation_screen.dart` only `_onBleSosAlertReceived` (≈ `:2208-2290`), its subscription (≈ `:623`) and the lifecycle SSE disconnect (≈ `:2810-2819`); tests `test/services/sos/incoming_sos_bus_test.dart`, `test/routes/incoming_sos_screen_test.dart`, `test/services/trail_live_service_sos_notify_test.dart` |
| **G5** Crashes, freezes, crash log, mock id | new `util/map/safe_camera.dart`, `components/map/location_follow_controller.dart` (camera calls only), `components/base/trail_map.dart` (camera call at `:371` only), `services/tile_proxy_server.dart`, `util/navigation/dem_tile_grid.dart`, `routes/map_screen.dart` (map keep-alive and camera calls only), new `util/crash_log.dart`, new `util/crash_loop_guard.dart`, the „Despre” screen under `routes/` that lists the app version (add one row), `components/trail/trail_panel.dart`, `provider/trail/comment_provider.dart`, `provider/trail/trail_leaderboard_provider.dart`; in `navigation_screen.dart` only the camera callbacks in `initState` (≈ `:405-420`), the other `animateCamera` calls (≈ `:1662, 1706, 1716, 2618, 2664`), `didChangeAppLifecycleState` (≈ `:2751-2830`) and the `MapLibreMap` platform-view options (≈ `:3285-3295`); tests `test/util/map/safe_camera_test.dart`, `test/util/crash_log_test.dart`, `test/util/crash_loop_guard_test.dart`, `test/services/tile_proxy_*`, `test/provider/trail/comment_provider_mock_test.dart` |

`nav_track_progress_controller.dart:314` (fusion guard) belongs to **G3**; G2 documents the expected change and G3 applies it (task C5).

---

## Step 0 — orchestrator, serial

> **Complete list of additions asked for by the streams (arb keys with final RO copy, manifest, `keep.xml`, plist text, 28 s alarm file):** [02-amendments.md](2026-11-21-wave-f/02-amendments.md), section 4. Do those together with the items below.

- [ ] **0.1 Baseline:** `cd app && flutter analyze && flutter test 2>&1 | tail -3`; `cd db && go vet ./...`; save outputs.
- [ ] **0.2 Manifest / plist / entitlements:**
  - `AndroidManifest.xml`: add `<uses-permission android:name="android.permission.USE_FULL_SCREEN_INTENT"/>` and `<uses-permission android:name="android.permission.ACTIVITY_RECOGNITION"/>`; update the comment at `:33-46` (the permission is back, for the step counter, DF-1). On `.MainActivity` add `android:showWhenLocked="true"` and `android:turnScreenOn="true"` (G4 clears them at runtime when no SOS is showing, see D4).
  - `ios/Runner/Runner.entitlements`: add `com.apple.developer.usernotifications.time-sensitive` = true. Do **not** add critical-alerts yet (DF-4).
  - `Info.plist`: check `NSMotionUsageDescription` mentions steps: RO „Folosim pașii ca să știm când stai pe loc și să nu sară poziția pe hartă.”
- [ ] **0.3 Alarm sound:** generate a 4 s two-tone alarm (880 Hz / 660 Hz, 0.25 s each, −3 dBFS) with `ffmpeg` into `android/app/src/main/res/raw/sos_alarm.ogg` and `ios/Runner/sos_alarm.caf` (`ffmpeg … -acodec ima4 sos_alarm.caf`); add the `.caf` to the Runner target's Copy Bundle Resources in `project.pbxproj`.
- [ ] **0.4 arb keys** (`app_en.arb` template + `app_ro.arb`, then `flutter gen-l10n`):

| Key | EN | RO |
|---|---|---|
| `steps_permission_reason` | So we know when you're standing still and your dot stops jumping | Ca să știm când stai pe loc și să nu sară poziția |
| `group_rejoin_last` (`{code}`) | Rejoin group {code} | Intră iar în grupul {code} |
| `group_expired` | This group has ended. Make a new one. | Grupul ăsta s-a terminat. Fă unul nou. |
| `group_offline_fallback` | No internet. The group works over Bluetooth only, with phones close by. | Nu e internet. Grupul merge doar prin Bluetooth, cu telefoanele aproape. |
| `group_member_last_seen` (`{minutes}`) | seen {minutes} min ago | văzut acum {minutes} min |
| `route_switch_title` | Another path to {destination} | Altă potecă spre {destination} |
| `route_switch_body` (`{extraKm}`, `{extraMin}`) | {extraKm} km and {extraMin} min more than the planned trail | Cu {extraKm} km și {extraMin} min mai mult decât traseul ales |
| `route_switch_body_shorter` (`{savedKm}`) | {savedKm} km shorter than the planned trail | Cu {savedKm} km mai scurt decât traseul ales |
| `route_switch_accept` | Switch route | Schimbă ruta |
| `route_switch_keep` | Keep my trail | Rămân pe traseu |
| `route_switch_offline` (`{destination}`) | Looks like another path to {destination}. Stop the alerts? | Pari pe altă potecă spre {destination}. Oprim alertele? |
| `incoming_sos_title` (`{name}`) | {name} needs help | {name} are nevoie de ajutor |
| `incoming_sos_distance` (`{distance}`) | {distance} from you | La {distance} de tine |
| `incoming_sos_navigate` | Go to them | Du-mă la el |
| `incoming_sos_coming` | I'm coming | Vin |
| `incoming_sos_seen` | Seen | Am văzut |
| `crash_log_share` | Send error log | Trimite jurnalul de erori |
| `compass_calibrate_hint` | Calibrate the compass: move the phone in a figure 8 | Calibrează busola: mișcă telefonul în formă de 8 |
| `nav_continue_session_title` | Continue your hike? | Continui tura? |
| `nav_continue_session_body` | The app closed unexpectedly twice. | Aplicația s-a închis de două ori. |
| `nav_safe_start_banner` | The app closed twice. Map follow is off; tap the arrow to turn it on. | Aplicația s-a închis de două ori. Am pornit-o fără urmărirea hărții. Apasă săgeata ca s-o pornești. |
| `nav_minimize_map` (tooltip) | Map | Hartă |
| `nav_mini_bar` (`{trail}`, `{km}`) | On a hike · {trail} · {km} km left | În tură · {trail} · {km} km |
| `nav_mini_bar_return` | Back to the hike | Înapoi la tură |
| `trail_switch_to_this` | Switch to this trail | Schimbă pe traseul ăsta |
| `trail_switch_confirm_title` | Switch trail? | Schimbi traseul? |
| `trail_switch_confirm_body` | What you walked so far stays saved. We'll take you the shortest way to the new trail. | Ce ai mers până acum rămâne salvat. Te ducem pe cel mai scurt drum până la noul traseu. |
| `trail_switch_confirm_yes` | Switch | Schimbă |
| `trail_switch_confirm_no` | Keep mine | Rămân pe al meu |
| `peak_finder_title` | Which peak is in front of me? | Ce vârf văd în față? |
| `peak_finder_on_peak` (`{name}`, `{ele}`) | You're on {name} ({ele} m) | Ești pe {name} ({ele} m) |
| `peak_finder_show_on_map` | On the map | Pe hartă |
| `peak_unverified` | unverified | neverificat |

  Step 0 also checks that `app/test/fixtures/field/` is in the root `.gitignore` (added on 2026-11-21) and that the three fixture files exist locally (DF-7).

  `{destination}` in `route_switch_title` / `route_switch_offline` is the last part of the trail name after the final „–” (for „Predeal - Cabana Gârbova - Azuga” → „Azuga”), falling back to „destinație”.
- [ ] **0.5** `cd app && flutter analyze` → 0 issues. Start the streams.

---

## G1 — Clean GPS + steps (T1, T2, DF-1)

> **Detailed steps:** [g1a-gps-pipeline.md](2026-11-21-wave-f/g1a-gps-pipeline.md) (A1, A4, A7, A5, A3, A2, A9, in that order) and then [g1b-compass-baro-peaks.md](2026-11-21-wave-f/g1b-compass-baro-peaks.md) (A6, A8, A10). Do all of g1a except A9 first, then g1b, then A9. The detail files win over the summary below.

### Task A1: plausibility gate in Dart

**Files:** new `util/navigation/fix_plausibility_gate.dart`; Test new `test/util/navigation/fix_plausibility_gate_test.dart`.

`FixPlausibilityGate` takes `(lat, lon, accuracyM, fixTime, speedMps?)` and returns `accept | reject(reason)`. Rules, in order:
1. Reject accuracy > 50 m (navigation) / > 35 m (recording).
2. Reject the first fix after a tier change (`markTierChange()` sets a flag) unless accuracy ≤ 15 m.
3. `dt = fixTime − lastAcceptedTime` (fix's own time). Reject when `distance > max(2 × accuracy, vmax × dt + accuracy)`, `vmax = 3.5 m/s` hiking (configurable for cycling 15 m/s).
4. If a step rate is known (Task A4): reject when `distance > steps × 0.9 m + accuracy` over the same `dt` and `dt ≥ 5 s`.
5. Three rejected fixes in a row that agree with each other (within 2 × accuracy) → accept the third and re-anchor (a real jump after a tunnel/gap must not lock us out).

- [ ] Tests first: the two field jumps (374 m / 67 s, 34 m / 5 s) are rejected; a normal 1.2 m/s walk is accepted; a 400 m jump while 0 steps is rejected; three agreeing far fixes re-anchor; first fix after tier change with 40 m accuracy rejected.
- [ ] Implement.

### Task A2: wire the gate; fix timestamps

**Files:** `tracelet_position_source.dart`, `navigation_provider.dart`, `navigation_stats_provider.dart`, `navigation_screen.dart` (per-fix handler).

- [ ] Use the fix's own timestamp (`location.timestamp`) at `tracelet_position_source.dart:325` and in the breadcrumb (`navigation_provider.dart:168`).
- [ ] Lower tracelet's native speed gate to 6 m/s for hiking (`:96`), keep 15 m/s for cycling.
- [ ] Call `gate.markTierChange()` whenever `setConfig` runs.
- [ ] In the per-fix handler: run the gate before `fuseIncomingFix`, `onPosition`, the stats and `_cameraFollow.onFix`. Rejected fixes still go to the power engine (it needs them to detect movement) but nowhere else.
- [ ] Stats (`navigation_stats_provider.dart:205-210`): ignore steps < max(3 m, accuracy/2), never sum while frozen.
- [ ] Write a gap marker in the GPX (new `<trkseg>`) when two accepted fixes are > 120 s apart, instead of a straight line across the gap.
- [ ] Tests: provider tests for timestamp, min-step, new segment on gap.

### Task A3: one stationary state, dot holds still

**Files:** `mountain_power_engine.dart`, `tracelet_position_source.dart`, `nav_camera_follow_controller.dart`, `navigation_screen.dart` (stationary push).

- [ ] Turn tracelet's own stationary detection off (`:110-113`, `stationaryTrackingMode` continuous / disabled) so `MountainPowerEngine` is the only one deciding.
- [ ] Sleep tier distance filter (`:136-139`): 25 m on both platforms (was 250 / 500 m).
- [ ] On `stepWake` (steps resume or significant motion) force the moving tier at once.
- [ ] **GPS watchdog (T11):** while navigating/recording, if the GPS request is off (sleep tier) and ≥ 15 steps arrive within 20 s, or the accelerometer variance says walking for 20 s, force the moving tier even if no significant-motion event came (Motorola did not wake for up to 29 min while walking). Never leave GPS off for more than 10 min during navigation; after that, take one high-accuracy fix every 2 min to check.
- [ ] Do not re-register the GPS request on every tier change when only the distance filter changes; change the interval in place (`tracelet_position_source.dart:251-281`). Target: < 10 re-registrations per hour (Android showed 40+ in 5 h).
- [ ] Group pings carry the fix's own age; a phone whose last fix is > 60 s old sends `stale: true` so others neither tether to it nor fuse it (G2 B4 reads it).
- [ ] `mountain_power_engine.dart:169-173`: GPS displacement alone no longer sets `_hardwareMoving`; require 3 consecutive accepted displaced fixes, or steps.
- [ ] Push `isStatsFrozen` on every `evaluateTick` (fixes the 90 s instead of 15 s freeze, `navigation_screen.dart:531`).
- [ ] `nav_camera_follow_controller.onFix`: while frozen, the dot stays where it is; it moves again on the first accepted fix after unfreeze.
- [ ] `nav_camera_follow_controller.onFix` / `animateMarkerTo` (T5): ignore any lat/lon/accuracy that is not finite or out of range, and never let `_animStartLat/_animStartLon` become non-finite (reset them to the target). Test: `animateMarkerTo(double.nan, 25.5, 10)` leaves the marker and camera untouched; a valid fix afterwards moves them.
- [ ] Tests: engine test „GPS jitter of 60–400 m with 0 steps stays stationary for 25 min” (replays the Strava pattern); „steps resume → moving within one tick”.

### Task A4: step counter

**Files:** `MountainMotionPlugin.kt`, `MountainMotionPlugin.swift`, `mountain_motion_channel.dart`, `mountain_power_engine.dart`.

- [ ] Android: register `Sensor.TYPE_STEP_COUNTER` when `ACTIVITY_RECOGNITION` is granted (check at start; no prompt from the plugin); emit `{"type":"steps","total":n,"t":ms}` on the existing event channel. Fall back silently to the accelerometer when not granted or the sensor is missing.
- [ ] iOS: `CMPedometer.startUpdates(from:)`; emit the same event shape (`numberOfSteps`, `currentCadence` when available).
- [ ] Dart: `MountainMotionEvent.steps(total, at)`; the engine keeps a 30 s window → `stepsPerSecond`; 0 steps for 15 s while not in a vehicle → stationary; exposes `recentSteps(Duration)` for the gate (A1 rule 4).
- [ ] Permission: asked in `request_start_permissions.dart` flow at navigation/recording start (G4 owns that file → G1 adds the call through `// TODO(wave-f-integration)`; Integration wires it with `steps_permission_reason`).
- [ ] Tests: engine tests with fake step events.

### Task A6: a compass that points north (T10)

**Files:** `ios/Runner/MountainMotionPlugin.swift`, `android/app/src/main/kotlin/**/MountainMotionPlugin.kt`, `services/power/mountain_motion_channel.dart`, `provider/compass_heading_stream_provider.dart`, `services/navigation/nav_camera_follow_controller.dart`; tests `test/provider/compass_heading_stream_provider_test.dart`.

- [ ] **iOS:** `CMMotionManager.startDeviceMotionUpdates(using: .xTrueNorthZVertical)` (fall back to `.xMagneticNorthZVertical` + declination from the last fix when true north is not available), 20 Hz; send the attitude rotation matrix `{"type":"rot","m":[9 values],"accuracy":…}` with the accuracy taken from `CLLocationManager.startUpdatingHeading()` → `headingAccuracy` (heading updates run only for the accuracy). No new permission (location is already granted when navigating).
- [ ] **Android:** from `TYPE_ROTATION_VECTOR`, `SensorManager.getRotationMatrixFromVector`, rotated by `GeomagneticField(lat, lon, alt, now).declination` (last known fix) to true north; send the same `rot` event with the sensor's accuracy (`SENSOR_STATUS_*` → 10° / 20° / 45° / unknown).
- [ ] **Both, in Dart:** one pure function `headingFromRotationMatrix(m)` in `util/map/heading_math.dart`: phone flat or tilted less than 45° → direction of the top edge; held upright (more than 45°) → direction the back camera looks (the device −Z axis projected on the ground), with a 10° hysteresis band so it doesn't flip at 45°. The map cone and the peak finder both use it, so the two platforms behave the same.
- [ ] **Dart:** `compass_heading_stream_provider.dart` reads the new `heading` events from `MountainMotionChannel` instead of `flutter_rotation_sensor` (keep the dependency for now; remove it in a later cleanup). Readings with accuracy > 35° or unknown → `CompassHeadingReading(heading, accuracy)` with the real accuracy, so the cone gets wide (`coneHalfAngleFromAccuracy`, `util/map/heading_math.dart:29`) and a small „Calibrează busola: mișcă telefonul în formă de 8” hint appears once per session.
- [ ] **While walking** (steps > 0 and GPS speed > 0.8 m/s with accuracy ≤ 20 m for 5 s) the cone and heading-up map use the GPS course instead of the magnetometer (what Google Maps does on foot); back to the compass when still.
- [ ] `nav_camera_follow_controller.dart:140`: pass the real heading accuracy instead of `0`.
- [ ] Tests: provider maps a `rot` event to a reading with its accuracy; course takes over when walking and hands back when still; Android remap is covered by a Kotlin-free pure function `headingFromRotationMatrix(m)` in Dart test vectors (phone flat facing north → 0°, upright facing east → 90°).
- [ ] Add `arb` key in Step 0: `compass_calibrate_hint` — EN „Calibrate the compass: move the phone in a figure 8” / RO „Calibrează busola: mișcă telefonul în formă de 8”.

### Task A7: step-aided Kalman filter (DF-8)

**Files:** new `util/navigation/step_kalman_filter.dart`, `navigation_screen.dart` (per-fix handler); test new `test/util/navigation/step_kalman_filter_test.dart`.

Pure Dart, no dependency. State in a local east/north frame (metres) around the first fix: `[e, n, ve, vn]`, covariance 4×4 (hand-written 4×4 ops are enough).

- [ ] **Predict** every fix and every 1 s tick: constant velocity. Process noise from motion: still (0 steps for 15 s, or engine says stationary) → velocity forced to 0 and position noise ≈ 0.05 m²/s (**zero-velocity update**: the dot cannot drift while you sit); walking → acceleration noise ≈ 0.5 m²/s³ and the speed prior `stepsPerSecond × stride` (pseudo-measurement on |v| with σ = 0.3 m/s); vehicle/cable car (GPS speed > 3 m/s on 3 consistent fixes, few steps) → acceleration noise 3 m²/s³, no speed prior.
- [ ] **Update** with each fix that passed the A1 gate: measurement noise R = diag(acc², acc²) with acc = max(reported accuracy, 4 m); inflate ×4 for the first fix after a tier change.
- [ ] **Innovation gate:** Mahalanobis distance d² of the fix against the prediction; d² > 9.21 (χ², 2 dof, 99 %) → reject; 3 rejected fixes that agree with each other → reset the filter on them (same rule as A1.5).
- [ ] **Stride learning:** while walking with accuracy ≤ 10 m for ≥ 60 s, stride = GPS distance / steps, clamped 0.45–1.0 m, smoothed (α = 0.1); default 0.72 m; kept per device in shared preferences.
- [ ] Output `FilteredFix {lat, lon, accuracyM (from covariance), speedMps, headingDeg?}` → feeds fusion (G2), breadcrumb, stats, dot and pings instead of the raw fix. The raw fix stays in the nav trace (A5).
- [ ] Tests (synthetic): still + GPS jitter of ±60 m (and two 300 m jumps) → output moves < 5 m in 10 min; straight walk at 1.2 m/s with σ = 8 m noise → output error RMS < 4 m; a real 400 m jump after a tunnel (3 agreeing fixes) → reset within 3 fixes; cable car at 5 m/s with 0 steps → follows.

### Task A8: barometric altitude

**Files:** `MountainMotionPlugin.swift` (`CMAltimeter.startRelativeAltitudeUpdates`), `MountainMotionPlugin.kt` (`Sensor.TYPE_PRESSURE`, absent sensor → no events), `mountain_motion_channel.dart`, `navigation_stats_provider.dart`; test `test/provider/navigation_stats_baro_test.dart`.

- [ ] Event `{"type":"baro","relM":…}` (iOS relative altitude; Android `SensorManager.getAltitude(PRESSURE_STANDARD_ATMOSPHERE, hPa)` differences).
- [ ] Altitude = baro relative + offset; the offset is learned slowly (τ ≈ 10 min) from the terrain-model elevation at fixes with accuracy ≤ 10 m (DEM sampler already used by navigation), so weather drift is absorbed but steps of noise are not.
- [ ] Elevation gain/loss in the stats and the breadcrumb `ele` use this altitude when baro is present (hysteresis 3 m), GPS/DEM otherwise.
- [ ] Test: replay with baro noise ±0.3 m and a 1 hPa drift over 2 h → gain within 5 % of truth.

### Task A9: replay tests on today's hike (DF-7)

**Files:** new `test/field_replay/field_2026_11_21_test.dart`, new `test/field_replay/replay_harness.dart`.

- [ ] Harness: feeds the Strava stream (`strava_stream_10s.json`, points 10 s apart, `[lat, lon, ele, distM]`) as „truth”, adds realistic phone noise (σ = 6 m, plus the stop pattern measured today: 60–400 m jumps while still, 3–16 min gaps), and runs gate → Kalman → (when navigating) matcher on `trail_predeal_garbova_azuga.gpx`.
- [ ] Assertions: total distance within 5 % of Strava's moving distance (16.7 km minus the stop drift); during the 56 min break the dot moves < 15 m; at the 12:10–12:22 stop at Terasa Clăbucet (45.48395, 25.59129) the dot stays within 25 m; the km 1.6–6.4 detour produces a „Schimbă ruta” offer (C1, run with a fake Valhalla that returns the Strava segment).
- [ ] Also replay `app_recording.gpx`: the 374 m / 67 s and 34 m / 5 s jumps are rejected.
- [ ] Skip with `markTestSkipped('field fixtures not present (DF-7)')` when the folder is missing.

### Task A10: „Ce vârf văd în față?” that matches what you see (T13)

**Files:** `components/navigation/peak_finder_sheet.dart`, `util/navigation/peak_finder_engine.dart`, `util/navigation/dem_tile_grid.dart` (new `prefetchRadius` only), `navigation_screen.dart` (`_openPeakFinderSheet` only, ≈ `:2634-2672`); tests `test/util/navigation/peak_finder_engine_test.dart`, `test/components/navigation/peak_finder_sheet_test.dart`.

- [ ] The sheet turns with the A6 heading (camera direction when the phone is upright). While the accuracy is worse than 25°, show `compass_calibrate_hint` above the panorama and the list stays as it is (no jumping labels).
- [ ] Position: the A7 filtered fix; observer height: barometer altitude (A8) when present, else DEM, **never** GPS altitude (it was up to +60 m off today).
- [ ] Terrain: new `DemTileGrid.prefetchRadius(center, radiusM: 25000)` (zoom 11 for 8–25 km, zoom 12 inside 8 km, at most 30 tiles, uses the same disk cache) called when the sheet opens online; offline, peaks whose line of sight crosses a tile we don't have are marked „neverificat” (today's `unverified`, label `peak_unverified`) instead of shown as visible.
- [ ] Recompute the panorama in the background (`compute`) when you move more than 150 m with the sheet open.
- [ ] Field of view 60° (what you actually see in front, not 90°); the drag offset resets when the sheet closes.
- [ ] Hard-coded Romanian strings in the sheet (`'Ce vârf văd în față?'`, `'Ești pe …'`, `'Pe hartă'`, `'DEM parțial'`) move to `arb` keys `peak_finder_title`, `peak_finder_on_peak`, `peak_finder_show_on_map`, `peak_unverified` (Step 0; RO „Ce vârf văd în față?”, „Ești pe {name} ({ele} m)”, „Pe hartă”, „neverificat”).
- [ ] Tests: synthetic DEM with a 2 000 m ridge at 12 km in front of a 2 400 m peak at 20 km → peak hidden; same peak with the ridge's tiles missing → `unverified`; heading 90° with the phone upright facing east → the east peaks are in the middle of the panorama.
- [ ] Device check at verification (Claude, iPhone): from a known spot (e.g. Predeal, looking at Bucegi), the panorama names Vârful Omu / Caraiman in the right direction within 5°.

### Task A5: field trace, so the next hike explains itself

**Files:** new `util/navigation/nav_trace.dart`, `navigation_screen.dart` (per-fix handler); test new `test/util/navigation/nav_trace_test.dart`.

- [ ] While navigating or recording, append one JSON line per event to `nav_trace.jsonl` (rotate at 5 MB, keep the last 2 files): every raw fix (time of fix, lat, lon, accuracy, speed, gate verdict), every dot update with its **source** (`raw | fused | tether | coast | frozen`), tier changes, steps every 10 s, group join/leave/404, SOS events. No other personal data.
- [ ] Shared together with the crash log from Eu → Despre → „Trimite jurnalul de erori” (one zip).
- [ ] Integration: `nav_track_progress_controller.dart` (G3) logs `tether` and `coast` updates through `NavTrace.dot(...)` (`TODO(wave-f-integration)`).

---

## G2 — Group that survives + useful fusion (T3, T4, DF-2)

> **Detailed steps:** [g2-group.md](2026-11-21-wave-f/g2-group.md). The detail file wins over the summary below.

### Task B1: persist the group

**Files:** new `services/group_session_store.dart`, `group_session_provider.dart`.

- [ ] `GroupSessionStore` saves `{code, selfMemberId, trailId, isOfflineBleGroup, displayName, expiresAt, savedAt}` as JSON in the app documents dir (`group_session.json`), atomic write (tmp + rename).
- [ ] Save on create, join and every successful sync that changes `expiresAt`; delete on `leaveGroup`.
- [ ] `build()`: load; if `now < expiresAt`, call `getGroup(code)` (or `joinGroup(code)` with the same member id). 200 → restore silently. 404 → delete and keep `null`. Network error → restore as „waiting for network” and retry on the scheduler.
- [ ] Tests: restore after a simulated process death; expired → cleared; 404 → cleared; offline → restored and retried.

### Task B2: no silent failures

**Files:** `nav_live_sync_controller.dart`, `navigation_screen.dart` (create/join), `group_session_provider.dart`, `group_sheet.dart`.

- [ ] Ping 404 (`:294`): try `joinGroup(code)` once; if that also 404s, clear the group and show `group_expired`.
- [ ] Create/join (`navigation_screen.dart:1572-1577, 1609-1614`; provider `:97-103, 135-140`): fall back to a Bluetooth-only group **only on a network error**, and say so with `group_offline_fallback`. A 404 on join shows `group_expired`.
- [ ] Group sheet: when a stored group exists for this trail and is not expired, show `group_rejoin_last` above „Creează”.
- [ ] Tests for each branch.

### Task B3: members don't vanish

**Files:** `nav_live_sync_controller.dart`, `group_sheet.dart`.

- [ ] Keep members the server stopped listing; draw them grey with `group_member_last_seen`; drop them after 2 h.
- [ ] Expire positions locally from `updatedAt` even while SSE is connected (ack-only pings, `:256, :278`).

### Task B4: fusion that helps

**Files:** `cooperative_gps_fusion.dart`, `nav_live_sync_controller.dart`, `radio_sync_scheduler.dart`, `navigation_screen.dart` (peer list).

- [ ] Peer freshness 12 s → 30 s (`:79`); peers without a timestamp are stale, not fresh (`navigation_screen.dart:880`).
- [ ] BLE group position every 5 s while in a group, also when still (`nav_live_sync_controller.dart:189`, keep 120 s in expedition mode only).
- [ ] New consensus rule (DF-2), applied **before** the `accuracy ≤ 12 m → own fix` shortcut (`:190`): when ≥ 1 fresh peer was within 30 m of me at my last accepted fix and my new fix moves > 40 m away from all of them while my steps say < 20 m, the fix is an outlier → return the previous position.
- [ ] Server ping interval while in a group and stationary: 60 s (was 300 s) so others still see you (`radio_sync_scheduler.dart:58-63`).
- [ ] Tests: the consensus rule with the field pattern; stale-timestamp peer ignored. Expected change at `nav_track_progress_controller.dart:314` is applied by G3 (C5).

---

## G3 — „Schimbă ruta” and reroute on real paths (T6, DF-3)

> **Detailed steps:** [g3-route-switch.md](2026-11-21-wave-f/g3-route-switch.md). The detail file wins over the summary below.

### Task C1: alternate route detector

**Files:** new `util/navigation/alternate_route_detector.dart`; test new `test/util/navigation/alternate_route_detector_test.dart`.

- [ ] Pure logic. Runs only while off-trail is confirmed and ≥ 120 m off; throttled by `MoveOrElapsedGate` (60 s or 250 m).
- [ ] Candidate trigger: straight-line distance to the trail's end shrank over the last 3 checks **and** heading is steady (±35°).
- [ ] With a candidate route (from C2): accept when `candidate ≤ max(1.25 × remaining, remaining + 1000 m)` and `candidate < rejoinCost + remaining`. Emits `RouteSwitchOffer(geometry, extraM, extraMin)`.
- [ ] Declined → snooze 15 min; accepted → stop until the next confirmed off-trail.
- [ ] Tests: replay the Strava km 1.6–6.4 section against the planned trail → an offer appears; walking away from the destination → no offer; offer declined → none for 15 min.

### Task C2: route to destination in the worker

**Files:** `nav_terrain_worker_isolate.dart`, `nav_track_progress_controller.dart`.

- [ ] New worker command `'alt_route'`: Valhalla pedestrian from current position to `trailPoints.last` (reuse `valhallaDio`, costing at `:806-818`), elevation from the existing sampler. Offline → returns `offline`.

### Task C3: replace the active route

**Files:** `nav_track_progress_controller.dart`, `nav_map_sources_controller.dart`, `nav_session_persistence.dart`.

- [ ] `replaceActiveRoute(List<NavTrackPoint>)`: rebuild matcher, ETA, pace coaster; respawn the worker corridor; `clearOffTrailState()`; reset the alert gate. Remove the early returns at `:220, :238` for this path only.
- [ ] Map: draw the new line as the active route; keep the original faded (40 % opacity) (`nav_map_sources_controller.dart:334`).
- [ ] Persist the replacement geometry in `active_route_override.json` next to the session (no ObjectBox change); a resumed session reloads it.

### Task C4: UI

**Files:** new `components/navigation/route_switch_banner.dart`, `off_trail_sheet.dart`, `navigation_screen.dart` (off-trail handlers + banner mount).

- [ ] Banner at the top (same slot as the off-trail banner, never both): `route_switch_title`, `route_switch_body` / `route_switch_body_shorter`, buttons `route_switch_accept` (primary) and `route_switch_keep`.
- [ ] Offline: `route_switch_offline` with „Da” → snooze off-trail alerts 30 min.
- [ ] Widget tests for both banners.

### Task C5: fusion during recording + reroute along paths offline

**Files:** `nav_track_progress_controller.dart`, `off_trail_router.dart`.

- [ ] `:314`: drop the `isRecording ? null` guard so fusion (G2 B4) also feeds recordings; the GPX stores the fused fix, the raw fix stays available for stats.
- [ ] `OffTrailRouter.compute` gets `List<List<Geographic>> preferredPaths`: rasterise them into the grid like obstacles (`:432-486`) and multiply `edgeCost` (`:545`) by 0.35 on path cells, so A* walks to the nearest path and follows it.
- [ ] Source of paths (offline): query the rendered map for `transportation` features (`class` in `path, track, footway`) in a 3 km box around the user (`queryRenderedFeatures` with a rect; if maplibre 0.3.7 has no rect query, sample a 9×9 grid of `featuresAtPoint`). Pass them with each `'reroute'` command. Online stays Valhalla.
- [ ] Tests: router with a synthetic path beside a straight line → route follows the path.

### Task C6: no coasting or tether while you stand still (T9)

**Files:** `nav_track_progress_controller.dart`; tests `test/services/navigation/nav_track_progress_coaster_test.dart` (new).

- [ ] **Test first** — replay the 12:15 situation: last own fix at the terrace with accuracy 9 m, then no fix for 5 min, a group member's last position 300 m away, steps = 0. Expected: the dot stays at the terrace the whole time; `gpsSignalState` stays `good` (old fix, still) instead of `coasting`/`cooperative`.
- [ ] `onCoasterTick`: coast or tether **only when the user is moving**: steps in the last 15 s > 0 (G1 A4, through `MountainPowerEngine.recentSteps`), or, without a step counter, the motion plugin says walking. With steps = 0 or „hardware still”, do nothing: a missing fix while still is not a weak signal.
- [ ] Tether additionally needs the own fix to be ≥ 30 s old (not 6 s) and the peer to have been within 30 m of the user at the last own fix (co-location), never just „a group member exists”.
- [ ] Coasting distance is capped by steps × 0.9 m when steps are known.
- [ ] Integration: trail reports, photos and SOS take the last **raw accepted** own fix (with its accuracy), not the dot, when it is ≤ 60 s old (`TODO(wave-f-integration)` at the report-creation call in `navigation_screen.dart`).

### Task C8: dot on the trail when the match is sure (DF-8)

**Files:** `nav_track_progress_controller.dart`; test `test/services/navigation/nav_display_snap_test.dart` (new).

- [ ] New `ValueListenable<DisplayPosition?> displayPosition`: when navigating (not recording), the HMM matcher (`util/route/map_matcher.dart`) has been on the same trail segment for ≥ 3 fixes and the filtered fix is within `max(15 m, accuracy)` of it, emit the projected point on the trail; otherwise emit the filtered fix itself. Hysteresis: leave the trail only after 2 fixes beyond `max(25 m, 1.5 × accuracy)`.
- [ ] Integration: G1's `nav_camera_follow_controller` draws the dot and moves the camera from `displayPosition` (`TODO(wave-f-integration)`); the breadcrumb, stats and pings keep the filtered (unsnapped) fix.
- [ ] Test: zig-zag noise of ±12 m along a straight trail → dot stays on the line; a real 60 m side step → dot leaves the line after 2 fixes.

### Task C7: a saved session can never brick the app (T5, Samsung)

**Files:** `nav_session_persistence.dart`, `nav_track_progress_controller.dart`; tests `test/services/navigation/nav_session_restore_validation_test.dart` (new).

- [ ] **Test first:** restoring a saved session whose last position, breadcrumb points, along-track metres, camera or route override contain NaN / infinite / out-of-range values must not throw and must not pass any of them on: bad breadcrumb points are dropped, a bad last position becomes „unknown” (wait for the first fix), a bad route override file is deleted.
- [ ] Validate every number on **save** as well (never write NaN/∞), and on **restore**; if the saved row cannot be parsed or fails validation, keep the breadcrumb that is valid, discard the rest, and write one line to the crash log (E1) with what was dropped.
- [ ] If the app crashed during the previous start (`CrashLoopGuard`, E0b) **twice**, restore offers „Continui tura?” instead of restoring silently; „Nu” clears the saved session (no reinstall needed).
- [ ] Integration: same validation for the group file (`group_session.json`, G2 B1) and the nav trace (A5).

---

## G4 — SOS on screen (T7, DF-4, DF-5)

> **Detailed steps:** [g4-sos.md](2026-11-21-wave-f/g4-sos.md). The detail file wins over the summary below.

### Task D1: app-wide incoming SOS bus

**Files:** new `services/sos/incoming_sos_bus.dart`, `trail_live_service.dart`, `navigation_screen.dart` (BLE handler), `lib/main.dart`.

- [ ] `incomingSosBusProvider`: a broadcast stream of `IncomingSos {id, name, reason, lat, lon, distanceM?, source}`; deduped by id (same persisted set as `wanderer_sos_notified.json`).
- [ ] Feed it from `_maybeNotifyNearbySos` right after the dedupe (`:389`).
- [ ] Move the BLE listener out of navigation: an app-level subscription to `bleMeshEngineProvider.onSosAlertReceived` in `main.dart` (move the filtering from `navigation_screen.dart:2208-2225` into the bus); navigation keeps its banner by listening to the bus.
- [ ] Keep the SSE alive in background while navigation runs (do not `disconnectLiveSse()` at `:2819` when the location foreground service is on).

### Task D2: full-screen screen

**Files:** new `routes/incoming_sos_screen.dart`, `router_provider.dart`, `main.dart`.

- [ ] Red full-screen page: `incoming_sos_title`, reason, `incoming_sos_distance`, small map with both positions, coordinates with copy. Buttons: `incoming_sos_navigate` (in-app route to them; fallback external directions), `incoming_sos_coming` (respond endpoint), `incoming_sos_seen` (stops sound + vibration, closes).
- [ ] Route `/sos/incoming` (allowed for guests at `router_provider.dart:286`).
- [ ] Global listener in `main.dart`: on a bus event while the app is resumed → push the screen through `navigatorKey`, whatever the current route; no duplicate notification while it is shown.
- [ ] Looping alarm sound + vibration while the screen is open (platform alarm stream), max 2 min.
- [ ] Widget tests: event on the bus opens the screen from the map tab; „Am văzut” stops and closes.

### Task D3: notification that behaves like a call

**Files:** `trail_live_service.dart` (`SosLocalNotificationHelper`), `local_notifications_bootstrap.dart`, `nav_alert_notification_service.dart`, `request_start_permissions.dart`.

- [ ] New Android channel `sos_alarm_v2` (channels can't be upgraded): `Importance.max`, sound `RawResourceAndroidNotificationSound('sos_alarm')`, `AudioAttributesUsage.alarm`, long vibration. Details: `fullScreenIntent: true`, `category: AndroidNotificationCategory.alarm`, `visibility: public`, `ongoing: true`, insistent flag (`additionalFlags: [4]`), actions „Du-mă la el” / „Am văzut”, `payload: {"type":"sos","id",…}`.
- [ ] iOS: `interruptionLevel: InterruptionLevel.timeSensitive`, sound `sos_alarm.caf`, category `sos_incoming` with the same two actions (registered in the bootstrap).
- [ ] Taps / actions / cold start (`getNotificationAppLaunchDetails()`) with `type == sos` → open `/sos/incoming`.
- [ ] Android 14+: if `canUseFullScreenIntent()` is false, ask once at start to allow it (system setting), copy „Ca alertele SOS să apară peste tot ecranul”.
- [ ] Tests: notification details built with the right flags (pure function), payload routing.

### Task D4: lock screen only during SOS

**Files:** `MainActivity.kt`.

- [ ] Method channel `setSosLockScreen(bool)`: `setShowWhenLocked` / `setTurnScreenOn` true while `/sos/incoming` is open, false otherwise (so the app doesn't normally show over the lock screen). Called from D2.

---

## G5 — Crashes, freezes, crash log, mock id (T5, T8, DF-6)

> **Detailed steps:** [g5-crashes.md](2026-11-21-wave-f/g5-crashes.md), plus AM-1 in [02-amendments.md](2026-11-21-wave-f/02-amendments.md) (camera calls wait until the map is laid out). The detail file wins over the summary below.

### Task E0 (first, highest priority): never hand MapLibre an invalid camera

**Files:** new `util/map/safe_camera.dart`, every camera call site listed in G5's Ownership row; Test new `test/util/map/safe_camera_test.dart`.

- [ ] **Test first:** `sanitizeCamera(center, zoom, bearing, pitch)` returns `null` (= skip the call) for a NaN or infinite lat/lon, |lat| > 85.05 (Web Mercator limit), |lon| > 180, non-finite zoom, and replaces a non-finite bearing/pitch with the current camera's value; a valid camera passes through unchanged. A fake `MapController` that throws on NaN (like the native side) must never be reached with one.
- [ ] Implement `extension SafeCamera on ml.MapController { Future<void> safeMoveCamera(...); Future<void> safeAnimateCamera(...); Future<void> safeFitBounds(...); }` using `sanitizeCamera`; bounds with any non-finite corner or zero area are skipped. Every skipped call writes one line to the crash log (E1) with the bad values and the caller tag (`'nav_follow'`, `'map_follow'`, `'trail_map'`, …), max one line per caller per minute, so the producer of the NaN shows up in the next field log.
- [ ] Replace every `moveCamera` / `animateCamera` / `fitBounds` call on the files G5 owns with the safe variants (navigation follow callbacks at `navigation_screen.dart:407-420` first). Files owned by other streams (`route_planner_screen.dart`, `profile_trail_map_screen.dart`, `terrain_3d.dart`, `map_ui_controls.dart`, `trail_detail_map_screen.dart`) are switched at Integration.
- [ ] Integration also adds a lint-style test: `grep` over `lib/` finds no direct `.moveCamera(` / `.animateCamera(` outside `safe_camera.dart`.

### Task E0b: break crash loops

**Files:** new `util/crash_loop_guard.dart`; Test new `test/util/crash_loop_guard_test.dart`.

- [ ] At start, `CrashLoopGuard` reads a small file `launches.json` (last 5 launch times + whether each reached 30 s alive). Two launches in a row that died before 30 s → **safe start**: the saved navigation session is still restored (track, group, recording keep going), but the map opens without follow camera and without terrain/overlays, and a banner says „Aplicația s-a închis de două ori. Am pornit-o fără urmărirea hărții. Apasă săgeata ca s-o pornești.” The flag clears after 2 min alive.
- [ ] Integration wires `CrashLoopGuard.onLaunch()` in `main.dart` and reads `isSafeStart` in `navigation_screen.dart` (`TODO(wave-f-integration)`).
- [ ] Tests: two short launches → safe start; one long launch in between → normal start.

### Task E5: coming back to the app doesn't freeze it (T12)

**Files:** `navigation_screen.dart` (`didChangeAppLifecycleState` only, ≈ `:2751-2830`), `tile_proxy_server.dart`, `dem_tile_grid.dart`; tests `test/routes/navigation_resume_test.dart` (new).

- [ ] On `resumed`: first let one frame render (`SchedulerBinding.instance.addPostFrameCallback`), then push the breadcrumb **simplified** (Douglas–Peucker, 3 m tolerance, at most 2 000 points to the native map; the stored breadcrumb is untouched), then the off-trail candidates; never in the same frame as the first camera move.
- [ ] Reset the camera tweens on resume: start from the current camera, not from the last pre-background position, and jump (`safeMoveCamera`, no animation) when the gap is > 200 m.
- [ ] On `paused`: clear the in-memory DEM tile cache and the tile proxy's render cache down to 20 MB, so iOS is less likely to kill the suspended app for memory. On `AppLifecycleState.hidden`/memory pressure (`WidgetsBindingObserver.didHaveMemoryPressure`) do the same.
- [ ] Widget test: pause for a fake 10 min with 3 000 breadcrumb points recorded in the background → resume pushes ≤ 2 000 points after the first frame and no `moveCamera` happens before it.
- [ ] Device check at verification (Claude): navigation on, switch to Camera and Strava for 5 min, come back → app on screen within 2 s, no crash report.

### Task E1: crash log

**Files:** new `util/crash_log.dart`, the „Despre” screen.

- [ ] `installCrashLogging()`: `FlutterError.onError`, `PlatformDispatcher.instance.onError`, `Isolate.current.addErrorListener`; plus lifecycle events (resume/pause/detached) and a „started” line with app version and whether the last run ended cleanly (flag file). Append JSON lines to `crash_log.jsonl`, keep the last 200.
- [ ] Row `crash_log_share` → share the file.
- [ ] Integration calls `installCrashLogging()` first thing in `main()` (G4 owns `main.dart`).
- [ ] Tests: entries written, trimmed at 200, unclean-exit detected.

### Task E2: work off the UI isolate

**Files:** `tile_proxy_server.dart`, `dem_tile_grid.dart`.

- [ ] Run `renderAvalancheSlopeRgba` / `renderCastShadowRgba` in `Isolate.run` (`:363-376`), passing DEM samples as `TransferableTypedData`.
- [ ] Run `_decodeImagePureDart` in `Isolate.run` (`dem_tile_grid.dart:429, 452`).
- [ ] Tests: same output bytes as before for a fixture tile.

### Task E3: maps that don't go black

> **Changed after review (02-amendments R-5):** navigation keeps Hybrid Composition (`androidMode: hc`, texture mode off) and the map tab does **not** keep a second live map. Texture mode measured 76 % of a core while panning in this repo, and nothing ties the black screen to Hybrid Composition (the iPhone reports are the MapLibre abort, fixed by E0 + AM-1). What remains of E3 is the reroute fallback off the UI thread and the worker retry (g5-crashes.md, Integration I-7).

**Files:** `map_screen.dart`, `navigation_screen.dart` (platform view options).

- [ ] Keep the map-tab map alive but paused (`Offstage` + `TickerMode(enabled: false)`) when navigation opens, instead of destroying it (`:697-704, 755`).
- [ ] Navigation map on Android: texture-layer hybrid composition instead of plain Hybrid Composition (`:3291`).
- [ ] Skip a reroute instead of running A* on the UI thread when the worker is missing, and retry starting the worker (coordinate with G3: G3 owns `nav_track_progress_controller.dart`; G5 leaves `TODO(wave-f-integration)` with the exact change at `:893`).

### Task E4: no more `mock-trail-id`

**Files:** `trail_panel.dart`, `comment_provider.dart`, `trail_leaderboard_provider.dart`.

- [ ] Gate the sections at `trail_panel.dart:496-536` on `isLiveSummaryTrailId(trail.id)`; both providers return empty at once for `kMockTrailId`.
- [ ] Test: provider with the mock id makes no request.

---

## Integration (orchestrator, after all streams)

> **Order of the integration notes, the extra item I-A and the table of files with several writers:** [02-amendments.md](2026-11-21-wave-f/02-amendments.md), section 3. Each stream file ends with its own "Integration notes" holding the exact code.

- [ ] Run the replay tests (A9) locally with the fixtures present and attach their numbers to the report.
- [ ] Resolve every `TODO(wave-f-integration)` (expected: G3 `displayPosition` → G1 camera follow (C8); G1 Kalman output → G2 fusion and G3 matcher (A7); G1 steps permission in the start flow; G5 `installCrashLogging()` and `CrashLoopGuard.onLaunch()` in `main.dart`; G5 safe start in `navigation_screen.dart`; G5 safe camera calls in files owned by other streams; G5 reroute guard at `nav_track_progress_controller.dart:893`).
- [ ] `flutter gen-l10n`, `flutter analyze` 0 issues, `flutter test` green, `go vet ./...`.
- [ ] Simulator (iPhone 17): navigation on „Predeal - Cabana Gârbova - Azuga” with a GPX replay of today's Strava track (`xcrun simctl location … start` with waypoints from the Strava stream) → no dot jumps while still; „Schimbă ruta” appears in the km 1.6–6.4 section; kill and reopen the app → the group is still there.
- [ ] Incoming SOS: fake event on the bus → full-screen page from the map tab and from navigation.
- [ ] Report: test counts, every TODO resolved, anything not done.

## Phase 2 — G6: main map during a hike, switch trail (N1, DF-9)

> **Detailed steps (complete code, tests, exact lines):** [g6-main-map-switch-trail.md](2026-11-21-wave-f/g6-main-map-switch-trail.md). The detail file wins over the summary below.

Starts after Phase 1 is integrated and verified. **G6 owns:** new `services/navigation/active_navigation_host.dart`, new `components/navigation/nav_mini_bar.dart`, `provider/router_provider.dart`, `lib/main.dart` (root builder only), `routes/navigation_screen.dart` (build method and minimise/return), `routes/map_screen.dart` (hibernation and mini bar), `provider/nav_session_hibernation_provider.dart`, `provider/foreground_position_stream_provider.dart`, `routes/trail_detail_screen.dart` and `routes/trail_detail_map_screen.dart` (the Navigate button only), `actions/launch_navigation.dart`; tests under `test/services/navigation/active_navigation_host_test.dart`, `test/components/navigation/nav_mini_bar_test.dart`, `test/routes/trail_switch_test.dart`.

**Approach (chosen over moving all controllers out of the 3 700-line screen):** keep the `NavigationScreen` *state* alive while the hike is minimised, and only drop its native map.

### Task G6.1: the hike lives above the router

- [ ] `ActiveNavigationHost`: a widget in the app's root builder (`main.dart`, `MaterialApp.router(builder: …)`) that owns at most one live `NavigationScreen` (with its `GlobalKey`). `/trail/:id/navigate` and `/record` no longer build the screen as a page: they ask the host to start (or show) the session and render an empty transparent page.
- [ ] Host states: `none | visible | minimised`. Visible: the screen is drawn above the shell. Minimised: the screen stays mounted but is wrapped in `Offstage` + `TickerMode(enabled: false)`, and **its `MapLibreMap` is not built** (frees the GL surface; everything else — GPS pipeline, Kalman, matcher, recording, group, SOS listeners, off-trail alerts and their notifications — keeps running, as it already does in background).
- [ ] Returning (`visible`): rebuild the map and re-push sources through the same path as resume (E5).
- [ ] Ending the hike (Stop / „Termini tura?”) disposes the screen and sets `none`.
- [ ] Tests: start → minimise → screen state survives (same `State` object, breadcrumb keeps growing from fake fixes) → return → map built again; ending clears the host.

### Task G6.2: one GPS for the whole app

- [ ] `nav_session_hibernation_provider.dart`: split into `navSessionActive` (a hike exists) and `navScreenVisible`. The map tab keeps its native map unless the hike is **visible** (today it drops it whenever a hike exists).
- [ ] While a hike is active, the map tab's blue dot and follow mode read the hike's filtered position (`displayPosition`, C8) instead of opening a second Geolocator stream (`foreground_position_stream_provider.dart`).

### Task G6.3: mini bar

- [ ] `NavMiniBar` on top of every tab while minimised: icon + `nav_mini_bar` + `nav_mini_bar_return`; red variant while an own SOS is active. Tap → host `visible`. One line, does not cover the search bar (sits under the status bar, pushes content down).
- [ ] Navigation screen: round icon-only map button (`nav_minimize_map` as tooltip) next to the existing controls, not overlapping them (check on iPhone 17 simulator).

### Task G6.4: switch to another trail

- [ ] Trail page and trail map page: while a hike is active, the main button shows `trail_switch_to_this` instead of `navigate` (same place, same style).
- [ ] Confirm sheet (`trail_switch_confirm_*`). On „Schimbă”: download the trail GPX if needed (same as `launchNavigation`), find the nearest point of the new trail to the current filtered position; if it is > 50 m away, get a Valhalla pedestrian route to it (offline: terrain router C5 with paths); new active route = approach + new trail from that point to its end → `replaceActiveRoute` (C3).
- [ ] Keep: breadcrumb, recording, stats, group code, SOS state. Change: trail id for ETA, live summary, environment and the notification text. The server group keeps its original `trail_id` (no server change); members just see your new line.
- [ ] Tests: switching keeps the breadcrumb length and group code, replaces the route, and the off-trail gate is reset; offline switch uses the terrain router.

### Phase 2 integration

- [ ] `flutter analyze` 0, `flutter test` green, A9 replay still green.
- [ ] Simulator: start the hike → map button → browse Explore and open another trail → „Schimbă pe traseul ăsta” → back in navigation on the new trail with the old breadcrumb drawn; mini bar return works from every tab; only one location stream is open (check the nav trace).

## Phone logs (Claude Code, when the phones are connected — not part of the streams)

- iPhone 15 Pro — **done 2026-11-21**: 10 `Runner-2026-11-21-*.ips`, all the MapLibre `setCamera` abort described in T5; the morning JetsamEvent only shows the app suspended, not killed. Symbolication used the matching `MapLibre.framework` (UUID `19E85E5A-837A-3278-87A6-FA63D4B799E5`) from `app/build/ios/Release-iphoneos` and its Objective-C method table (`otool -oV`).
- Android — **done 2026-11-21** (Motorola edge 50 neo, Android 16): no crash, no ANR, no app exit on 2026-11-21 (process up since 02:00); logcat had already rotated past the hike; `dumpsys location` gave the GPS on/off timeline in T11. Commands used, for the next field test: `adb bugreport`, `adb logcat -b crash -d`, `adb shell dumpsys activity exit-info <package>` for 2026-11-21 (ANR vs. low memory vs. crash).
- Samsung (third phone, crashed until reinstalled): not read yet. Reinstalling wipes the app's data but not the system's crash records; `adb shell dumpsys dropbox --print data_app_crash` and `data_app_native_crash` (kept a few days) should still hold the Java/native stack of those crashes.
- Add what they show to T5 and adjust G5 before or after the streams.

## Two-phone field check (owner, after verification)

1. Both phones in a group, stand still 10 min: dots don't move more than a few metres; group stays the same code after force-closing one app.
2. Walk 200 m on a side path that rejoins: „Schimbă ruta” or the offline question appears.
3. Phone A sends a test SOS **to a test trail on a local server, not production**: phone B, locked, rings and shows the red page.
