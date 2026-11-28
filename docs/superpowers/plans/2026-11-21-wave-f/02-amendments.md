# Wave F — amendments after cross-review

> Part of [Wave F](../2026-11-21-wave-f-field-test-fixes.md). Written after the seven stream files and [01-references.md](01-references.md) were finished and compared with each other and with the code.
>
> **Order of authority:** this file → the stream file (`g*.md`) → [00-contracts.md](00-contracts.md) → the main plan. Where two of them disagree, the one earlier in this list wins. Each stream file starts with "Corrections to the main plan" and "Contract notes"; those are already decided and are not repeated here.
>
> Nothing in this folder has been run with `flutter test` or `flutter analyze` (planning only). G1a ran its pure-Dart code in plain-Dart copies; every other test in these files is unverified until the implementer runs it. A test that fails for a reason other than the one its step predicts is a plan error: stop and report it, do not bend the code to the test.

## 1. Conflicts between stream files, resolved

| # | Conflict | Decision |
|---|---|---|
| R-1 | G1b (A10) and G5 (E2) both added `DemTileGrid.snapshotAround` with different signatures. Dart has no overloading. | G5 keeps `snapshotAround(int x, int y)` (3×3 tiles for the tile renderer). G1b's method is **`terrainSnapshotAround(double lat, double lon, {double radiusMeters})`**; already renamed everywhere in `g1b-compass-baro-peaks.md`. |
| R-2 | G1a says the error log cannot be one zip ("no `archive` package"). G5 zips it with `package:archive`. | `archive: ^4.0.9` **is** in `app/pubspec.yaml:10`. G5's `buildErrorLogBundle` (zip) wins. Ignore G1a Integration note 7; use G5 Integration I-9, which passes `NavTrace.instance.files()` as extra files. |
| R-3 | G1a replaces `mountain_power_engine.dart` as a whole file. G1b step 14b adds a guard to `ingestMotionEvent` so 20 Hz `rot` events do not keep the engine "moving". | G1 is one stream: do G1a first, then G1b. G1a's engine already returns early for `baro` and `rot`. When G1b reaches step 14b, check that this early return exists and add the guard only if it does not. |
| R-4 | G1a owns the parser in `mountain_motion_channel.dart`. G1b needs a shared event stream (`_sharedRawStreams`), `detach()` and the field `displayRotationDeg`. | G1b applies its own Integration notes I-5 and I-6 itself, right after G1a's A4. They are not left for Integration. Without the shared stream, opening the peak finder during navigation cuts the power engine off its motion events. |
| R-5 | Main plan E3 asks for texture-layer hybrid composition on Android and for keeping the map tab's map alive during navigation. G5, the references and G6 all argue against both. | **Both are dropped.** Navigation keeps `androidMode: hc`, `androidTextureMode: false`. The map tab does not keep a second live map (G6.2 gives the hike's position to the main map instead). E3 is reduced to G5's Integration I-7 (reroute fallback off the UI thread, worker retry). |
| R-6 | G2 Integration note 4 said "G6's NavTrace API". | Typo, fixed in the file: `NavTrace` is G1's (C-6). |
| R-7 | G2 (B4) returns `FusedGpsSource.consensusHold` and describes in prose what G1's per-fix handler must do with it. G1a's handler does not know the value. | Exact code in section 3, item I-A. |
| R-8 | Two sources for "the last raw accepted own fix" used by reports and SOS: G3's `_trackProgress.positionForReports()` and G1a's `_fixPipeline.lastAcceptedRaw`. | Use G3's `positionForReports()` at every call site (G3 Integration note 5). `lastAcceptedRaw` stays for G1's own use (peak finder position). |
| R-9 | G6 needs three things from G3: restore must not rewrite `trailId`/`trailName`; the replaced-route layer must come back when the map is rebuilt; the stored reason string must be `switchTrail`. | All three hold in `g3-route-switch.md`: `replaceActiveRoute` does not save on `RouteReplaceReason.restore`; `setActiveRouteOverride` is re-applied on every style load by `addTrailOutline`; the stored value is `reason.name`. Nothing to change. |
| R-10 | G4 keeps the live stream open in the background, which needs a change in G2's `nav_live_sync_controller.dart`. G6 (Phase 2) also edits that file. | Phase 1 Integration applies G4 Integration note 1 (`keepSseInBackground`). G6 runs later on the integrated file. |
| R-11 | `lib/main.dart` is G4's file, but G5 (crash logging, crash-loop guard), G3 („Continui tura?”) and G6 (mini bar, host) all need lines in it. | G4 edits it in Phase 1. Integration then applies, in this order: G5 I-1, G3 Integration note 6. G6 edits it in Phase 2. |

## 2. Changes taken from the references, checked against the code

### AM-1 — camera calls wait until the map is laid out and its style is loaded (G5, E0)

**Why.** G5's `safe_camera.dart` checks the values. That is needed but not sufficient. `maplibre_ios-0.3.7/lib/src/map_state.dart:230-251` (`moveCamera`) reads `mapView.camera`, whose altitude MapLibre derives from the view's frame, and calls `setCamera` with no check. `animateCamera` in the same file (`:147-159`) already skips when the frame is 0×0, with a comment naming this exact native abort; `moveCamera` has no such check. The navigation follow camera uses `moveCamera` about 30 times a second. A map view that was just created (restored session, return from the minimised state in G6) starts at size zero. This matches T5 (abort 5–10 s after a restored session opens) and T12. Upstream report: maplibre-native issue 4796 (see 01-references §8). It is a second, independent way to reach the same abort as the non-finite values G5 found; the plan must close both.

**Change.** In `app/lib/util/map/safe_camera.dart` (G5, E0 step 3), add the gate below and route the three safe methods through it.

Add to the imports:

```dart
import 'dart:async';

import 'package:flutter/widgets.dart' show EdgeInsets, RenderBox, State;
```

(the second line replaces the existing `show EdgeInsets` import).

Add below `_report`:

```dart
/// How long the map must have been laid out with a loaded style before the
/// first camera call. The native view gets its frame a few frames after
/// Flutter's layout.
const Duration kSafeCameraSettle = Duration(milliseconds: 120);
const Duration kSafeCameraRetryEvery = Duration(milliseconds: 120);
const int kSafeCameraMaxRetries = 25; // 3 s

/// True when [c] can take a camera call. Replaceable in tests.
///
/// MapLibre iOS aborts the process when the camera is set while the native
/// view is still 0×0 (it derives a NaN zoom from the frame), even with valid
/// coordinates.
bool Function(ml.MapController c) cameraReadyProbe = defaultCameraReadyProbe;

final Expando<DateTime> _readySince = Expando<DateTime>('safeCameraReadySince');
final Expando<Timer> _pendingRetry = Expando<Timer>('safeCameraRetry');

bool defaultCameraReadyProbe(ml.MapController c) {
  // Test fakes are plain objects; only the real controller is a widget State.
  if (c is! State) return true;
  final state = c as State;
  if (!state.mounted) return false;
  final box = state.context.findRenderObject();
  if (box is! RenderBox || !box.hasSize) return false;
  final size = box.size;
  // `>` is false for NaN too.
  if (!(size.width > 0 && size.height > 0)) return false;
  return c.style != null;
}

bool _isCameraReady(ml.MapController c) {
  if (!cameraReadyProbe(c)) {
    _readySince[c] = null;
    return false;
  }
  final now = safeCameraClock();
  final since = _readySince[c] ??= now;
  if (identical(cameraReadyProbe, defaultCameraReadyProbe) && c is! State) {
    return true;
  }
  return now.difference(since) >= kSafeCameraSettle;
}

/// Runs [call] now when the map is ready. Otherwise keeps only the latest
/// call per controller and retries it for up to 3 s, so a recenter or a fit
/// requested during start-up is not lost and a 30 Hz follow camera does not
/// queue up.
Future<void> _runWhenReady(
  ml.MapController c,
  String tag,
  Future<void> Function() call,
) async {
  _pendingRetry[c]?.cancel();
  _pendingRetry[c] = null;
  if (_isCameraReady(c)) return call();
  _report(tag, 'not_ready', const <String, Object?>{});
  var attempts = 0;
  _pendingRetry[c] = Timer.periodic(kSafeCameraRetryEvery, (timer) {
    attempts++;
    final gone = c is State && !(c as State).mounted;
    if (gone || attempts > kSafeCameraMaxRetries) {
      timer.cancel();
      _pendingRetry[c] = null;
      return;
    }
    if (_isCameraReady(c)) {
      timer.cancel();
      _pendingRetry[c] = null;
      unawaited(call());
    }
  });
}
```

In `safeMoveCamera`, `safeAnimateCamera` and `safeFitBounds`, wrap the existing final `try { await moveCamera(…) } catch (e) { _report(…) }` block (the native call with its catch, unchanged) in a closure and pass it to the gate. For `safeMoveCamera`:

```dart
    await _runWhenReady(this, tag, () async {
      try {
        await moveCamera(
          center: v.center,
          zoom: v.zoom,
          bearing: v.bearing,
          pitch: v.pitch,
          padding: v.padding,
        );
      } catch (e) {
        _report(tag, 'moveCamera threw', <String, Object?>{
          ..._values(center, zoom, bearing, pitch),
          'error': '$e',
        });
      }
    });
```

Do the same in the other two methods with their own native call. The value checks stay in front of the gate, so an unusable value is still dropped at once.

Add to `app/test/util/map/safe_camera_test.dart` (inside `main`, next to the existing groups; `fake_async` is already a dev dependency through `flutter_test`):

```dart
  group('ready gate (AM-1)', () {
    tearDown(() {
      cameraReadyProbe = defaultCameraReadyProbe;
      safeCameraClock = DateTime.now;
    });

    test('a call made before the map is ready runs once it is', () {
      fakeAsync((async) {
        // DateTime.now() does not advance under fakeAsync; the gate's settle
        // time must read the fake clock.
        safeCameraClock = async.getClock(DateTime(2026, 11, 22)).now;
        var ready = false;
        cameraReadyProbe = (_) => ready;
        final c = _NativeLikeController();
        c.safeMoveCamera(
          center: const ml.Geographic(lat: 45.5, lon: 25.5),
          tag: 'gate',
        );
        async.elapse(const Duration(milliseconds: 500));
        expect(c.calls, isEmpty);
        ready = true;
        async.elapse(const Duration(milliseconds: 500));
        expect(c.calls, hasLength(1));
      });
    });

    test('only the latest waiting call is applied', () {
      fakeAsync((async) {
        // DateTime.now() does not advance under fakeAsync; the gate's settle
        // time must read the fake clock.
        safeCameraClock = async.getClock(DateTime(2026, 11, 22)).now;
        var ready = false;
        cameraReadyProbe = (_) => ready;
        final c = _NativeLikeController();
        c.safeMoveCamera(
          center: const ml.Geographic(lat: 45.0, lon: 25.0),
          tag: 'gate',
        );
        c.safeMoveCamera(
          center: const ml.Geographic(lat: 46.0, lon: 26.0),
          tag: 'gate',
        );
        ready = true;
        async.elapse(const Duration(seconds: 1));
        expect(c.calls, hasLength(1));
        expect((c.calls.single['center']! as ml.Geographic).lat, 46.0);
      });
    });

    test('gives up after 3 s and never calls native', () {
      fakeAsync((async) {
        // DateTime.now() does not advance under fakeAsync; the gate's settle
        // time must read the fake clock.
        safeCameraClock = async.getClock(DateTime(2026, 11, 22)).now;
        cameraReadyProbe = (_) => false;
        final c = _NativeLikeController();
        c.safeMoveCamera(
          center: const ml.Geographic(lat: 45.5, lon: 25.5),
          tag: 'gate',
        );
        async.elapse(const Duration(seconds: 10));
        expect(c.calls, isEmpty);
      });
    });
  });
```

with `import 'package:fake_async/fake_async.dart';` at the top of the test file. With a replaced probe the settle time still applies, which is why each test lets 500 ms or more pass.

**Device check (added to G5's checklist).** iPhone: start navigation, kill the app, reopen it ten times in a row with a saved session; then send the app to the background and back ten times. No abort. The error log may contain `bad_camera` lines with `not_ready` in the first second after each open; that is the gate working.

**Also applies to G6.1.** The map rebuilt when the hike returns from the minimised state gets a new controller, so the gate starts closed for it. Nothing to add in G6.

### AM-2 — iOS must not pause location updates by itself (G1a, A3)

**Why.** `tracelet_ios-3.8.8/.../TraceletSDK/ConfigManager.swift:574` defaults `pausesLocationUpdatesAutomatically` to `true`, and `LocationEngine.swift:937` applies it to the tracking location manager. The app passes no `IosConfig`, so the default is live. Apple documents that a manager paused this way does not resume on its own. This may explain part of the 3–16 minute holes on the iPhone (T2). It is a likely contributor, not a confirmed cause.

**Change.** Already written into `g1a-gps-pipeline.md` (A3, `buildConfigForTier`): `ios: const tl.IosConfig(pausesLocationUpdatesAutomatically: false, activityType: tl.LocationActivityType.otherNavigation)`, with a unit test in the `buildConfigForTier` group. `IosConfig` and `LocationActivityType.otherNavigation` exist in tracelet 3.8.8 (`lib/src/models/ios_config.dart:115-124`, `tracelet_platform_interface-3.8.8/lib/src/types/enums.dart:223-231`).

### AM-3 — tracelet's own Kalman filter is switched off (G1a, A3/A7)

**Why.** The app sets `useKalmanFilter: true` (`services/tracelet_position_source.dart:99`). A7 would then filter fixes that are already smoothed, and its innovation test assumes independent fixes. The A9 replay runs on unsmoothed positions, so with the native filter on, the phone would behave differently from what the replay measured.

**Change.** Already written into `g1a-gps-pipeline.md` (`locationFilterFor`): `useKalmanFilter: false`, with a unit test.

**Field check.** The first walk after this change is also the first time A7 sees raw phone fixes. If `nav_trace.jsonl` shows the dot noticeably jumpier than Strava's line while walking, report it before tuning anything.

### AM-4 — DF-4 on a muted iPhone (G4, D3; owner note)

A Time Sensitive notification does not sound when the iPhone's ring switch is on silent. Only Critical Alerts do, and they need an entitlement Apple grants on request. So in Wave F:

- **Android:** rings on the alarm stream (`AudioAttributesUsage.alarm`, already in G4) and can cover the lock screen.
- **iPhone, app open on the SOS page:** the in-app alarm plays even with the ring switch on silent (not when the volume is at 0).
- **iPhone, locked and on silent:** banner and vibration only. No loud sound until Critical Alerts are approved.

The main plan's DF-4 text is corrected to say this. G4's open question 4 (apply to Apple now) is the way out.

## 3. Integration items no stream file carries

**I-A — the group vetoes a jump (`consensusHold`).** In G1a's per-fix handler (`navigation_screen.dart`, A2), right after the `final fused = _trackProgress.fuseIncomingFix(…);` statement and before `final effectiveLat = …`:

```dart
        // The group, standing together, says this fix is a jump (B4): keep
        // the dot where it is; nothing is recorded and no distance is added.
        if (fused?.source == FusedGpsSource.consensusHold) {
          NavTrace.instance.dot(
            DotSource.frozen,
            _cameraFollow.latestLat ?? f.lat,
            _cameraFollow.latestLon ?? f.lon,
          );
          return;
        }
```

Also pass G2's adapter instead of building the observation by hand (G2 Integration note 3): `_lastRawSelfFix = selfObservationFromFilteredFix(f);`.

**I-B — order of the Integration notes.** Apply them in this order, each from its own file: G5 I-1…I-10 (crash log and safe camera first, so every later change is logged) → G1a 1…10 → G1b I-1, I-2, I-4 (I-3, I-5, I-6 were already done inside G1, see R-3 and R-4) → G3 1…9 → G2 1…7 → G4 1…6 → I-A above. Then run the whole suite and the A9 replay.

**I-C — files more than one stream writes to.** The implementer of the later stream must re-read the file instead of pasting a "before" block from the plan:

| File | Writers, in order |
|---|---|
| `routes/navigation_screen.dart` | every stream, each in the methods its Ownership row names; then Integration |
| `services/power/mountain_motion_channel.dart` | G1a, then G1b |
| `services/power/mountain_power_engine.dart` | G1a (whole file), then G1b (check only) |
| `services/navigation/nav_camera_follow_controller.dart` | G1a (hold and guards), G1b (`headingAccuracy`), then Integration (`moveMarker`, G3 note 3) |
| `provider/navigation_stats_provider.dart` | G1a (distance, speed), G1b (elevation block) |
| `util/navigation/dem_tile_grid.dart` | G5 (E2), G1b (A10); see R-1 |
| `services/navigation/nav_track_progress_controller.dart` | G3, then Integration (G2 note 2) |
| `services/navigation/nav_live_sync_controller.dart` | G2, then Integration (G4 note 1), then G6 |
| `services/navigation/nav_map_sources_controller.dart` | G3, then Integration (G5 I-6), then G6 (`detachStyle`) |
| `util/navigation/cooperative_gps_fusion.dart` | G2, then Integration (adapter, G2 note 3) |
| `lib/main.dart` | G4, then Integration (G5 I-1, G3 note 6), then G6 |
| native `MountainMotionPlugin.kt` / `.swift` | G1a (steps), then G1b (attitude, barometer) |
| `android/.../MainActivity.kt`, `ios/Runner/AppDelegate.swift` | G4 only |

## 4. Step 0, complete list of additions

Everything the stream files ask Step 0 to add on top of the main plan's Step 0. RO text is final copy.

**arb keys** (`app_en.arb` template and `app_ro.arb`):

| Key | Placeholders | EN | RO | For |
|---|---|---|---|---|
| `steps_permission_allow` | — | Allow | Permite | G1a |
| `group_waiting_network` | — | Waiting for signal to reconnect the group | Aștept semnal ca să reconectez grupul | G2 |
| `route_switch_offline_yes` | — | Yes | Da | G3 |
| `route_switch_offline_no` | — | No | Nu | G3 |
| `route_switch_destination_fallback` | — | your destination | destinație | G3 |
| `nav_continue_session_yes` | — | Yes, continue | Da, continui | G3 |
| `nav_continue_session_no` | — | No, end the hike | Nu, închei tura | G3 |
| `incoming_sos_someone` | — | Someone | Cineva | G4 |
| `incoming_sos_resolved` | `name` String | {name} doesn't need help anymore | {name} nu mai are nevoie de ajutor | G4 |
| `incoming_sos_coming_sent` | — | We told them you're coming | I-am spus că vii | G4 |
| `incoming_sos_coming_failed` | — | Couldn't send it. Try again when you have signal. | Nu am putut trimite. Încearcă iar când ai semnal. | G4 |
| `incoming_sos_channel_name` | — | SOS from other hikers | SOS de la alți drumeți | G4 |
| `incoming_sos_channel_description` | — | Rings when someone near you asks for help | Sună când cineva de lângă tine cere ajutor | G4 |
| `incoming_sos_fullscreen_reason` | — | So SOS alerts can cover the whole screen, even when the phone is locked | Ca alertele SOS să apară peste tot ecranul, chiar și cu telefonul blocat | G4 |
| `incoming_sos_fullscreen_allow` | — | Allow | Permite | G4 |
| `nav_mini_bar_recording` | `km` String | Recording · {km} km | Înregistrezi · {km} km | G6 |
| `trail_switch_too_far` | `km` String | This trail is {km} km away. Start it when you're closer. | Traseul ăsta e la {km} km de tine. Pornește-l când ești mai aproape. | G6 |
| `trail_switch_no_position` | — | Waiting for your GPS position. Try again in a moment. | Încă așteptăm poziția GPS. Încearcă din nou imediat. | G6 |
| `trail_switch_straight_line` | — | No route found: we show the straight line to the trail. Watch your step. | N-am găsit drum: îți arătăm linia dreaptă până la traseu. Ai grijă pe unde calci. | G6 |
| `trail_switch_failed` | — | Couldn't switch the trail. | N-am putut schimba traseul. | G6 |
| `trail_switch_approach` | — | Walk to the trail | Mergi până la traseu | G6 |

**Placeholder types for keys the main plan already lists:** `route_switch_title` and `route_switch_offline`: `destination` String. `route_switch_body`: `extraKm` String, `extraMin` int. `route_switch_body_shorter`: `savedKm` String. `group_rejoin_last`: `code` String. `group_member_last_seen`: `minutes` int. `peak_finder_on_peak`: `name` String, `ele` int. `nav_mini_bar`: `trail` String, `km` String.

**Android:**
- `AndroidManifest.xml:42-45`: **replace** `<uses-permission android:name="android.permission.ACTIVITY_RECOGNITION" tools:node="remove" />` with `<uses-permission android:name="android.permission.ACTIVITY_RECOGNITION" />` and rewrite the comment above it (text in G1a, Additions for Step 0). Adding a second element next to the `remove` one does nothing.
- `res/raw/keep.xml`: add `@raw/sos_alarm` to `tools:keep`. Without it a release build strips the alarm sound.
- Do **not** add `android:showWhenLocked` / `android:turnScreenOn` to the manifest; G4's D4 sets them at run time, only for an SOS.

**iOS:**
- `Info.plist` `NSMotionUsageDescription`, RO: „Folosim senzorii telefonului ca să știm când stai pe loc și să nu sară poziția, încotro privești (busola) și cât urci (barometrul).” The barometer (`CMAltimeter`) aborts the app without this key.
- `ios/Runner/sos_alarm.caf` must be **28 s** long (a notification sound cannot loop; Apple's limit is 30 s). The Android `.ogg` stays 4 s.

**Persisted files to add to the table in 00-contracts.md:** `nav_stride.json` (G1), `nav_trace.jsonl` + `nav_trace.1.jsonl` (G1), `group_session_last.json` (G2). The table there is updated.

**Owner actions outside the code:** the Play Console "Full-screen intent" declaration before the first release that contains D3; the request to Apple for the Critical Alerts entitlement (AM-4).

## 5. Reference recommendations not taken in Wave F

| Recommendation | Why not now |
|---|---|
| GPS noise as `(accuracy / 1.515)²` in A7 instead of `accuracy²` | The maths is right for a true 68 % radius, but phones report optimistic accuracy under trees, and G1a's constants and tests were tuned and run with `accuracy²` on the real hike. Changing it invalidates those numbers. Decide from the first field trace after Wave F. |
| Organic Maps' overlap rule and 10 m minimum step for the recorded track | G1a's rule (`max(5 m, accuracy / 2)` plus the step counter) reads within 3 % of the true path on the replay. |
| Send `heading` / `heading_tolerance` and ask for `alternates` in the Valhalla request (C2) | A hiker turns around for free and the course of someone standing still is noise; C1 needs one candidate, not several. |
| A one-time "set battery to unrestricted" hint on Samsung and Motorola | T11 was the app's own tier logic, not the system killing the app (the process stayed alive all day). Revisit if a field trace shows the process being killed. |
| Extra replay metrics (mean innovation, 95th percentile distance to the reference line, 10 s / 30 s subsampling) | Useful, but each needs its own measured threshold. Later wave. |
| Android GPS altitude is above the ellipsoid, about 40 m off sea level in Romania (figure from memory, not re-checked) | A8 takes altitude from the barometer anchored to the terrain model, and the peak finder never uses GPS altitude. Only a phone without a barometer, before the first terrain anchor, still shows it. |
| "Died before the first map render" instead of "died within 30 s" for the crash-loop guard | G5's 30 s rule with `markBackgrounded` is simpler and matches the 5–10 s loops seen. |

---

## 6. Owner decisions, 2026-11-22

The owner went through the behaviour questions the stream files left open. Twelve were asked; nine kept the default. The other open questions (technical ones: Android re-subscription, 3 m background filter, compass rate, hold cap of 10 min, safe-start threshold and the like) were not asked and **keep the recommended default written in each stream file**.

| # | Question | Decision | Default? | Where it is applied |
|---|---|---|---|---|
| G6.1 | Back on the visible hike | **hides the hike** (mini bar + Explore map); „Termini tura?” only from the Stop button | no | `g6-main-map-switch-trail.md`: `_onBack`, behaviour table, test „back while visible hides the hike…”, checklist |
| G6.2 | Back at a tab root while minimised | brings the hike back | yes | unchanged |
| G6.4 | Switch limit | **3 km** | no | `g6-main-map-switch-trail.md`: `kTrailSwitchMaxApproachM = 3000.0` |
| G6.6 | Elevation chart after a switch | the new trail's full profile | yes | unchanged |
| G6.7 | Mini bar | on every screen | yes | unchanged |
| G6.8 | Map button target | the Explore map | yes | unchanged; Back uses the same target |
| G2.1 | Unknown group code (404) | „grupul s-a încheiat”, nothing created | yes | unchanged |
| G2.3 | Members not seen for 3 min | grey in the sheet only | yes | unchanged |
| G3.2 | Steps after „Schimbă ruta” | none; line + distance + ETA | yes | unchanged |
| G4.1 | Small map on the SOS page | not this wave | yes | unchanged |
| G4.2 | Bluetooth SOS outside navigation | **listen whenever the app is open** | no | AM-5 below |
| G1b.5 | Peak list distance | 35 km with „neverificat” | yes | unchanged |

Note on G6.1 + G6.2 together: on Android, Back now toggles between the hike and the Explore map and never leaves the app while a hike runs. Leaving the app is done with Home; ending the hike with Stop.

### AM-5 — Bluetooth SOS is heard whenever the app is open (G4, owner decision)

**What the owner asked:** a phone that only has the app open (no hike, no recording) must also hear a colleague's Bluetooth SOS.

**What already exists:** `BleRadioMode.passiveTrailGuard` (scan only, documented at about 1.5 %/h, `services/ble/ble_mesh_engine.dart:36-38`), `checkPermissions()` that never shows a system dialog (`:322`), and the counted `retainFeature` / `releaseFeature` (`:416-438`). G4 D1 already moves the receiving side to app level, so a packet reaches `IncomingSosBus` whenever the radio runs. Only a holder is missing.

**Limits, to be said plainly:**
- "Open" means in the foreground. In the background both systems throttle or stop scanning; this change does not try to work around that.
- It never asks for the Bluetooth permission. A user who has not granted it yet (granted the first time a hike with a group or an SOS is started) hears nothing until then.
- The battery cost with the app in the foreground is **not measured**. The 1.5 %/h figure is the code comment's estimate for navigation. Measure it in the next field test (checklist below).

**Owner:** G4 writes the new file and its test. The two edits outside G4's files go through integration (`ble_mesh_engine.dart` is G2's area for the mesh; `main.dart` is in I-C).

**1. `app/lib/services/ble/ble_mesh_engine.dart`** — one more radio user, started the same way as the SOS sheet's scan:

```dart
enum BleRadioFeature {
  // … existing values unchanged …

  /// Passive scan while the app is in the foreground, so a nearby SOS is
  /// heard without a hike (02-amendments AM-5).
  appSosListen,
}
```

```dart
  void retainFeature(BleRadioFeature feature) {
    if (_disposed) return;
    _featureHolds[feature] = (_featureHolds[feature] ?? 0) + 1;
    if ((feature == BleRadioFeature.sosScreenScan ||
            feature == BleRadioFeature.appSosListen) &&
        _radioMode.value == BleRadioMode.idleOff &&
        _isSupportedPlatform) {
      unawaited(setRadioMode(BleRadioMode.passiveTrailGuard));
    }
  }
```

Nothing else changes: when navigation or an own SOS raises the mode, this hold is just one more count; when they let go, `_restingMode` already falls back to `passiveTrailGuard`.

**2. Create `app/lib/services/sos/sos_passive_listen.dart`:**

```dart
import 'dart:async';

import 'package:flutter/widgets.dart';

/// Holds the Bluetooth radio in its passive scan while the app is in the
/// foreground, so a nearby SOS reaches the app-wide bus without a hike
/// (02-amendments AM-5). Never asks for a permission.
class SosPassiveListen {
  SosPassiveListen({
    required Future<bool> Function() hasPermission,
    required void Function() retain,
    required Future<void> Function() release,
  }) : _hasPermission = hasPermission,
       _retain = retain,
       _release = release;

  final Future<bool> Function() _hasPermission;
  final void Function() _retain;
  final Future<void> Function() _release;

  bool _held = false;
  bool _foreground = false;
  int _check = 0;

  bool get isHeld => _held;

  /// Call with the state at start-up and on every lifecycle change.
  Future<void> onLifecycle(AppLifecycleState state) async {
    if (state == AppLifecycleState.resumed) {
      _foreground = true;
      if (_held) return;
      final check = ++_check;
      final granted = await _hasPermission();
      // The app may have left the foreground, or a newer check may have
      // started, while the platform call was in flight.
      if (!granted || !_foreground || check != _check || _held) return;
      _held = true;
      _retain();
      return;
    }
    if (state == AppLifecycleState.inactive) return; // a system sheet, a call
    _foreground = false;
    _check++;
    if (!_held) return;
    _held = false;
    await _release();
  }

  Future<void> dispose() => onLifecycle(AppLifecycleState.detached);
}
```

**3. Create `app/test/services/sos/sos_passive_listen_test.dart`:**

```dart
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wanderer/services/sos/sos_passive_listen.dart';

void main() {
  late int retains;
  late int releases;
  late bool granted;

  SosPassiveListen build({Future<bool> Function()? hasPermission}) =>
      SosPassiveListen(
        hasPermission: hasPermission ?? () async => granted,
        retain: () => retains++,
        release: () async => releases++,
      );

  setUp(() {
    retains = 0;
    releases = 0;
    granted = true;
  });

  test('resumed with the permission holds the radio once', () async {
    final l = build();
    await l.onLifecycle(AppLifecycleState.resumed);
    await l.onLifecycle(AppLifecycleState.resumed);
    expect(retains, 1);
    expect(l.isHeld, isTrue);
  });

  test('without the permission nothing is held', () async {
    granted = false;
    final l = build();
    await l.onLifecycle(AppLifecycleState.resumed);
    expect(retains, 0);
    expect(l.isHeld, isFalse);
  });

  test('the permission granted later is picked up on the next resume', () async {
    granted = false;
    final l = build();
    await l.onLifecycle(AppLifecycleState.resumed);
    granted = true;
    await l.onLifecycle(AppLifecycleState.paused);
    await l.onLifecycle(AppLifecycleState.resumed);
    expect(retains, 1);
  });

  test('paused releases, inactive does not', () async {
    final l = build();
    await l.onLifecycle(AppLifecycleState.resumed);
    await l.onLifecycle(AppLifecycleState.inactive);
    expect(releases, 0);
    await l.onLifecycle(AppLifecycleState.paused);
    expect(releases, 1);
    await l.onLifecycle(AppLifecycleState.paused);
    expect(releases, 1);
    expect(l.isHeld, isFalse);
  });

  test('leaving the foreground during the permission check holds nothing', () async {
    final gate = Completer<bool>();
    final l = build(hasPermission: () => gate.future);
    final resume = l.onLifecycle(AppLifecycleState.resumed);
    await l.onLifecycle(AppLifecycleState.paused);
    gate.complete(true);
    await resume;
    expect(retains, 0);
    expect(releases, 0);
  });

  test('dispose releases a held radio', () async {
    final l = build();
    await l.onLifecycle(AppLifecycleState.resumed);
    await l.dispose();
    expect(releases, 1);
  });
}
```

Run: `flutter test test/services/sos/sos_passive_listen_test.dart` — expected: 6 tests pass. **Not run** (like the rest of this file).

**4. Integration, `app/lib/main.dart`** — next to where G4's app-level SOS presenter is created (same lifecycle observer G4 adds; if G4's observer is a `WidgetsBindingObserver`, call from its `didChangeAppLifecycleState`):

```dart
final engine = ref.read(bleMeshEngineProvider);
_sosPassiveListen = SosPassiveListen(
  hasPermission: engine.checkPermissions,
  retain: () => engine.retainFeature(BleRadioFeature.appSosListen),
  release: () => engine.releaseFeature(BleRadioFeature.appSosListen),
);
// First frame counts as resumed, as in G4's presenter.
unawaited(_sosPassiveListen.onLifecycle(
  WidgetsBinding.instance.lifecycleState ?? AppLifecycleState.resumed,
));
```

```dart
// in didChangeAppLifecycleState(state):
unawaited(_sosPassiveListen.onLifecycle(state));
```

`bleMeshEngineProvider` is in `services/sos/sos_controller.dart:33`. Add this step to I-B after G4.

**5. Verification on devices (add to G4's checklist):**
- [ ] Two phones, both with the Bluetooth permission granted, airplane mode + Bluetooth on. Phone A: app open on the Explore tab, no hike. Phone B: sends an SOS in a test group **against the local backend, never `trasee.skillfy.ro`**. Phone A shows the red page.
- [ ] Phone A with the app in the background: nothing is expected over Bluetooth (documented limit).
- [ ] Phone A, fresh install without the Bluetooth permission: no system dialog appears on opening the app.
- [ ] Battery: app open on the Explore tab for 60 min, screen on, with and without this change; note both percentages in the field-test report.

