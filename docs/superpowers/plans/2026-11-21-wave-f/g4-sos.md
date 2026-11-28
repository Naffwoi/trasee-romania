# Wave F — G4 SOS on screen — detailed steps

> Part of [Wave F](../2026-11-21-wave-f-field-test-fixes.md). Names shared with other streams come from [`00-contracts.md`](00-contracts.md) (contract **C-10**). All Dart paths are under `app/lib/` unless they start with `app/`; package name `wanderer`.

> **Read [02-amendments.md](02-amendments.md) first.** It settles the conflicts between the stream files and overrides this file where they differ.

This stream fixes **T7** ("a received SOS is only a plain notification") under owner decisions **DF-4** (incoming SOS takes over the screen like a call) and **DF-5** (no server push in this wave). It delivers: one app-wide `IncomingSosBus` that every SOS source (heartbeat summary, SSE, Bluetooth) feeds exactly once per alert, deduped with the existing `wanderer_sos_notified.json` (D1); a full-screen red page `/sos/incoming` with a looping alarm and vibration, plain Romanian copy, big buttons and an offline fallback (D2); an OS notification on a new alarm channel that rings like a call (Android full-screen intent + insistent alarm sound, iOS time-sensitive + 28 s sound) and opens the page from a tap, an action or a cold start (D3); and lock-screen display only while an SOS page is open (D4). Nothing here sends an SOS or calls the production server; every check uses a fake bus, fake plugins or widget tests.

## Corrections to the main plan

1. **`canUseFullScreenIntent()` does not exist in `flutter_local_notifications 18.0.1`.** The Dart API only has `AndroidFlutterLocalNotificationsPlugin.requestFullScreenIntentPermission()` (`flutter_local_notifications-18.0.1/lib/src/platform_flutter_local_notifications.dart:174-175`), which checks `NotificationManager.canUseFullScreenIntent()` natively and, when it is false, *immediately opens the system settings page* (`android/.../FlutterLocalNotificationsPlugin.java:1861-1888`). There is no check-only method. D3/D4 add a check-only method `canUseFullScreenIntent` to the new `MainActivity.kt` method channel and call the plugin's request only after the user said "Permite" in our own dialog.
2. **"allowed for guests at `router_provider.dart:286`" — there is no guest allow-list.** `resolveRouterRedirect` (`provider/router_provider.dart:232-298`) returns `null` (no redirect) for every path when signed out except `/` and a disabled `/register` (`:273-279`); consent gating only covers `_consentGatedAccountRoutes` (`:181-186`); the update-required redirect only fires from `/` and `/map` (`:256-264`). `/sos/incoming` therefore needs **no redirect change**, only the route itself. The real trap is the splash: a route pushed while the router is still on `/` is discarded when the splash redirect fires (documented at `main.dart:756-772`). The presenter waits until the router has left `/` before pushing (same rule as `_resumeWhenRouterSettled`, `main.dart:772-800`).
3. **"navigation keeps its banner by listening to the bus" does not work as written.** The bus emits each alert **once** (deduped by id), but the navigation banner needs every update of the same alert (new position, `lastSeenAt`, hop count) and the BLE handler also stores the packet for store-and-forward relay (`navigation_screen.dart:2290-2306`, `_sosOutboxStore.upsertRelayedAlert`). So navigation **keeps** its own `onSosAlertReceived` subscription for the banner, the rescue route and the relay queue; it only **stops notifying** (that moves to the app-level bridge), and it additionally listens to the bus's `actions` so „Vin” / „Du-mă la el” pressed on the SOS page run navigation's existing `_handleRespondComing` (route + BLE ack + outbox + server).
4. **"Feed it from `_maybeNotifyNearbySos` right after the dedupe (`:389`)"** — the right spot is after `if (already) return;` (`services/trail_live_service.dart:390`) **and after** the distance is computed (`:392-401`), because the bus event carries `distanceM`. Line `:389` is the persist call.
5. **Outside navigation, Bluetooth SOS packets are not received at all, not only "not listened to".** The radio only runs while a feature holds it (`services/ble/ble_mesh_engine.dart:105-117`, `retainFeature` `:416-424`): navigation mesh, the own SOS advert, the cancel advert, or the SOS sheet's passive scan. Moving the listener to app level (D1) makes BLE SOS reach the bus whenever the radio runs (navigation, own SOS, SOS sheet open, and later G6's minimised hike); it does not make a phone that only has the Explore tab open hear BLE. See Open questions.
6. **Line references checked against the working tree:** `_maybeNotifyNearbySos` is `trail_live_service.dart:362-411` (correct); `SosLocalNotificationHelper` `:69-145`; channel at `:117-136` (correct). BLE subscription `navigation_screen.dart:621-626` (the `onSosAlertReceived` line is `:623`, correct); `_onBleSosAlertReceived` `:2208-2306`; the filtering is `:2210-2225` (correct); the notification part is `:2259-2284`; the SSE disconnect is `:2819` inside `didChangeAppLifecycleState` `:2750-2821`. The fallback notifier fields used only by that handler are `navigation_screen.dart:343-345`.
7. **"small map with both positions" on the SOS page is not planned.** A second native MapLibre view stacked above navigation's own map is exactly the GL load and camera path behind T5/T12 (G5's E3 is busy keeping the existing maps alive), and in a widget test a `MapLibreMap` cannot be pumped. The page shows the distance, the coordinates with copy, and „Du-mă la el” draws the route on navigation's map (in-app) or opens an external map app. Recorded as an Open question with this as the default.
8. **The insistent Android alarm needs an explicit stop.** `FLAG_INSISTENT` repeats the sound "until the notification is cancelled or the notification window is opened" (plugin doc at `notification_details.dart:353-357`). The main plan's "max 2 min" only covers the in-app page; D3 adds a 2-minute re-post of the same notification as `silent: true` (cancel + show), so a phone in a backpack stops ringing after 2 minutes but the notification stays.
9. **iOS cannot loop a notification sound.** A notification sound plays once, maximum 30 s (Apple: "Sounds must be under 30 seconds… if longer, the default sound plays"). With Step 0's 4 s file a locked iPhone beeps for 4 s. See Additions for Step 0 (make the `.caf` 28 s).

## Contract notes

- **C-10 `IncomingSos` needs one more field: `final String? message;`** (the hiker's free text, `SosAlertModel.message`; shown on the page and in the notification today, `trail_live_service.dart:112-115`). Additive, no rename. Also added (additive): `IncomingSos.fromAlert(SosAlertModel, {double? distanceM})`, `toAlertModel()`, `respondKey`, `hasValidPosition`, `toPayload()` / `tryParsePayload()`.
- **`IncomingSos.id` is the alert's `SosAlertModel.dedupeKey`** (`csos:<clientSosId>` or `id:<serverId>`, `models/live/trail_live_models.dart:577-580`), not the server record id. The same alert heard over Bluetooth first (`id: 'ble-<cid>'`) and later from the server has the same dedupe key, so the bus can never show it twice; the existing persisted set already stores the dedupe key (`trail_live_service.dart:370`). The respond endpoint accepts the 16-hex `clientSosId` as `{id}` (`db/routes/trail_live.go:1477-1485`), so `respondKey` derives the server key from `id` without another field. The route query `id` is URL-encoded (`:` in the key).
- **`IncomingSosSource.sse` is not produced in this wave.** `_maybeNotifyNearbySos` cannot tell whether a non-BLE alert came from SSE or a heartbeat without changing its two call sites inside `connectStream` (`trail_live_service.dart:1025, 1067`), which are outside G4's ownership. `fromAlert` sets `ble` when `sos.viaBluetooth`, else `server`. The enum value stays for later.
- **`IncomingSosBus` additions (additive, needed by the code below):** `static IncomingSosBus instance` (replaceable in tests, same pattern as `NavTrace.instance` / `CrashLog.instance`; `incomingSosBusProvider` returns it) so `TrailLiveService` can feed the bus without changing its constructor or provider (outside G4's ownership); `extends ChangeNotifier`; `bool presentsInApp`; `IncomingSos? byId(String id)`; `void restore(IncomingSos)` (notification tap / cold start); `void resolve(String id)` (the alert was seen closed); `bool isResolved(String id)`; `Stream<IncomingSosActionRequest> actions` + `requestAction(...)` + `bool get hasNavigationResponder`.
- **Ownership edges G4 needs, each tiny and touched by no other stream:** (a) `navigation_screen.dart:343-345` — delete the two fields `_fallbackSosNotifier` / `_fallbackNotifiedSosKeys` that only `_onBleSosAlertReceived` used (otherwise `unused_field` warnings); (b) one `import` line in `navigation_screen.dart`; (c) `ios/Runner/AppDelegate.swift` — not in any Ownership row; G4 adds the iOS alarm channel there (a new Swift file would need a `project.pbxproj` edit, which only Step 0 may do). G1 edits `MountainMotionPlugin.swift`, not this file.
- **`didChangeAppLifecycleState` is owned by G5 (whole method) and G4 (the SSE disconnect line `:2819`).** G4 changes only that single statement; G5 must not touch it, G4 must not touch the rest. Integration checks both edits are present.
- **Keeping SSE alive in background also needs a change in G2's `services/navigation/nav_live_sync_controller.dart`**: `connectLiveSse` (`:333`) and `scheduleLiveSseReconnect` (`:369`, `:374`) refuse to (re)connect while `!_isUiVisible()`. Without changing them, the stream survives going to background but is never reopened after a drop. G4 leaves `TODO(wave-f-integration)`; exact code in Integration notes.

## Additions for Step 0

**arb keys** (`app_en.arb` + `app_ro.arb`):

| Key | EN | RO |
|---|---|---|
| `incoming_sos_someone` | Someone | Cineva |
| `incoming_sos_resolved` (`{name}`) | {name} doesn't need help anymore | {name} nu mai are nevoie de ajutor |
| `incoming_sos_coming_sent` | We told them you're coming | I-am spus că vii |
| `incoming_sos_coming_failed` | Couldn't send it. Try again when you have signal. | Nu am putut trimite. Încearcă iar când ai semnal. |
| `incoming_sos_channel_name` | SOS from other hikers | SOS de la alți drumeți |
| `incoming_sos_channel_description` | Rings when someone near you asks for help | Sună când cineva de lângă tine cere ajutor |
| `incoming_sos_fullscreen_reason` | So SOS alerts can cover the whole screen, even when the phone is locked | Ca alertele SOS să apară peste tot ecranul, chiar și cu telefonul blocat |
| `incoming_sos_fullscreen_allow` | Allow | Permite |

Existing keys reused (verified in `lib/i18n/app_ro.arb`): `not_now`, `sos_copy_coords` (:1122), `sos_copied` (:1123), `sos_reason_lost/injury/exhaustion/other` (:1126-1129, via `sosReasonLabel`, `components/navigation/sos_banner_and_dialog.dart:34-40`).

**Android:**
- `android/app/src/main/res/raw/keep.xml`: add `@raw/sos_alarm` to `tools:keep` (it becomes `"@drawable/ic_notification_icon,@drawable/ic_shortcut_*,@raw/sos_alarm"`). The notification channel references the sound only by name (`RawResourceAndroidNotificationSound('sos_alarm')`), the same situation the file's comment describes for `ic_notification_icon`.
- `USE_FULL_SCREEN_INTENT` (already in Step 0) is the only manifest addition the full-screen intent needs: the plugin builds it with `builder.setFullScreenIntent(pendingIntent, true)` on a `getLaunchIntentForPackage` intent (`FlutterLocalNotificationsPlugin.java:262-271, 405-407`), which reaches the existing `singleTask` `MainActivity` through `onNewIntent` (`AndroidManifest.xml:52`).
- `android:showWhenLocked="true"` / `android:turnScreenOn="true"` on `.MainActivity`: **recommend not adding them.** D4 sets both at runtime in `onCreate`/`onNewIntent` from the launching intent, so the manifest attributes are not needed; if Step 0 already added them they are harmless (D4's `onCreate` overrides them to `false` for every non-SOS launch).
- Play Console: `USE_FULL_SCREEN_INTENT` on Android 14+ needs the "Full-screen intent" declaration (purpose: alarm-like alerts). Without it Play revokes the default grant and our dialog (D3) sends the user to the system setting.

**iOS:**
- Make `ios/Runner/sos_alarm.caf` **28 s** (7 × the 4 s two-tone pattern; Apple's limit is 30 s). A notification sound cannot loop; this is the only way a locked iPhone rings longer than 4 s. The Android `.ogg` stays 4 s (it loops).
- `com.apple.developer.usernotifications.time-sensitive` (already in Step 0). No `UIBackgroundModes` change: the in-app alarm only plays while the page is in the foreground.

## Order of work

1. **D1 first** (bus + bridge + service feed + Dart `SosAlarm` channel): every other task codes against `IncomingSos` / `IncomingSosBus` / `SosAlarm`.
2. **D3 second**: D2 uses D3's `SosLocalNotificationHelper.goActionId` / `.seenActionId` / `.cancelForKey` and `NavAlertNotificationService.sosResponses`; D2 does not compile without them.
3. **D2 third** (screen, presenter, route, `main.dart` wiring).
4. **D4 (Kotlin + Swift) in parallel with D3/D2** any time after D1: D2's widget tests use a fake `SosAlarm`, so nothing Dart-side waits for the native channel. Check on a device only after D2 is in.

All four tasks need Step 0's arb keys (`flutter gen-l10n`) and Step 0's `sos_alarm.ogg` (D4's Kotlin references `R.raw.sos_alarm`; the build fails without the file).

## Codebase primer

**Where an incoming SOS comes from today**
- Heartbeat summary: `TrailLiveService.sendHeartbeat` (`services/trail_live_service.dart:413-501`) calls `_maybeNotifyNearbySos` for every `summary.nearbyActiveSos` (`:495-499`). Callers: navigation's radio scheduler (`services/navigation/nav_live_sync_controller.dart:301`) and the map tab's coarse presence ping every ≥ 2 min while a map position consumer is mounted and the app is in the foreground (`provider/foreground_position_stream_provider.dart:116-147`; position rounded to 0.01°, so the distance is ±1 km).
- SSE: `TrailLiveService.connectStream` (`:956-1079`) calls `_maybeNotifyNearbySos` for every event with an SOS (`:1024-1031`). Only navigation opens it (`nav_live_sync_controller.dart:331-354`), only while the UI is visible (`:333`), and navigation closes it on pause (`navigation_screen.dart:2819`).
- Bluetooth: `BleMeshEngine.onSosAlertReceived` (`services/ble/ble_mesh_engine.dart:281`, broadcast controller `:199-200`, fed at `:1084-1100` after the engine's own dedupe and own-alert filter) is listened to only by `navigation_screen.dart:623` → `_onBleSosAlertReceived` (`:2208-2306`), which builds a `SosAlertModel` (`:2227-2250`), updates `_nearbySosAlerts`, notifies through `service.notifyBleNearbySos` (or a local fallback helper when the service is null, `:2259-2284`), recomputes the rescue route and queues the packet for relay. The engine is app-wide: `bleMeshEngineProvider` (`services/sos/sos_controller.dart:33-38`).
- Dedupe: `_maybeNotifyNearbySos` (`trail_live_service.dart:362-411`) keeps `{dedupeKey, 'id:<id>'} → lastSeenMs` in `<ApplicationSupport>/wanderer_sos_notified.json` (`:205-265`), forgets keys when the alert is seen closed (`:371-382`), prunes after 7 days, and only the first sighting continues (`:384-390`). Tests: `app/test/services/sos/sos_notified_persistence_test.dart` (temp file + `nowForNotified` + `onSosNotificationCallback`).
- The OS notification: `SosLocalNotificationHelper` (`:69-145`), channel `sos_emergency_alerts`, no payload, no full-screen intent, hard-coded `isRo ? … : …` texts.
- Notification taps: the plugin is initialised once by `ensureLocalNotificationsInitialized` (`services/local_notifications_bootstrap.dart:42-107`) with `onDidReceiveNotificationResponse: NavAlertNotificationService.handleNotificationResponse` (`:89-93`), which only knows the two off-trail action ids (`services/nav_alert_notification_service.dart:48-55`). No background-response handler is registered, so every action must be a **foreground** action (Android `showsUserInterface: true`; iOS `DarwinNotificationActionOption.foreground`): a background action starts a second Flutter engine with no entry point (`ActionBroadcastReceiver.java:64-98`; iOS `FlutterLocalNotificationsPlugin.m:980-998`).
- The only received-SOS UI is `NearbySosResponderBanner` inside navigation (`components/navigation/sos_banner_and_dialog.dart:1299-1513`, red card `Color(0xFFDC2626)`, white `FilledButton` with red text `0xFFB91C1C`, white outlined secondary). The page in D2 uses the same palette and `sosReasonLabel`, `formatSosCoordPair` (`components/navigation/rescue_coordinates_and_signal_card.dart:18-25`).
- „Vin să ajut” inside navigation: `_handleRespondComing` (`navigation_screen.dart:2032-2120`): rescue route, BLE ack, pending responder action in the outbox, then `TrailLiveService.respondToSos(status: 'coming', lat, lon, …)` (`trail_live_service.dart:776-805`) → `POST /live/sos/{id}/respond` (`db/routes/trail_live.go:1460-…`; `lat`/`lon` required for `coming`, `{id}` may be the record id or the 16-hex `clientSosId`).
- External directions already exist: `openExternalDirections(context, lat, lon)` (`actions/open_external_directions.dart`): iOS app chooser, Android `geo:` chooser, browser fallback.
- Router: `navigatorKey` (`provider/router_provider.dart:79`), top-level `GoRoute`s are on the root navigator, navigation is `/trail/:id/navigate` (root). `main.dart` `_MainAppState` (`:404-…`) is the app-root `ConsumerState` with `WidgetsBindingObserver` (`didChangeAppLifecycleState` `:558-567`).
- Native: `MainActivity.kt` registers `BleProximityPlugin`, `MountainMotionPlugin` and one `MethodChannel` in `configureFlutterEngine`; `launchMode="singleTask"`, `minSdk = 26`, `compileSdk = 37`. iOS: `AppDelegate.swift` registers custom plugins in `didInitializeImplicitFlutterEngine` through `engineBridge.pluginRegistry.registrar(forPlugin:)`; deployment target 15.0. No audio or vibration code exists anywhere (no audio package in `pubspec.yaml`; no `MediaPlayer`/`Vibrator`/`AVAudio*`/`AudioServices` in native code), so the looping alarm is a new method channel (D4).

**Test patterns to copy**
- Fake plugin: `app/test/services/nav_alert_notification_ids_test.dart` (`class _FakeNotificationsPlugin extends Fake implements FlutterLocalNotificationsPlugin`, records `show`/`cancel`).
- Widget test with localizations and provider overrides: `app/test/routes/sos_outside_navigation_test.dart` (`_StubOnline extends OnlineStatus`, `localizationsDelegates: [AppLocalizations.delegate, GlobalMaterialLocalizations.delegate, …]`, `locale: const Locale('ro')`).

**What happens for each app state after this stream**

| App state | Sources that reach the phone | What the user gets |
|---|---|---|
| Foreground, Explore (map) tab | coarse presence heartbeat ≤ every 2 min; BLE only if the own SOS / SOS sheet holds the radio | bus → presenter pushes the red page over the map at once; alarm + vibration; no OS notification |
| Foreground, Comunitate / Saved / Eu tab (no map position consumer) | none (no heartbeat, radio off) | nothing until the map tab or navigation is opened (see Open questions) |
| Foreground in navigation | heartbeat (radio scheduler), SSE, BLE mesh | page pushed above navigation; navigation's banner stays underneath; „Vin”/„Du-mă la el” run navigation's own rescue flow |
| Background, navigation running (Android location foreground service / iOS background location) | SSE kept open (D1), heartbeats at background cadence, BLE scan | OS notification on `sos_alarm_v2`: Android locked → full-screen intent wakes the screen and opens the page over the lock screen; Android unlocked → heads-up, alarm sound repeating (insistent) for 2 min, then silent re-post; iOS → time-sensitive banner + 28 s alarm sound at ringer volume (muted by the silent switch, passes Focus when time-sensitive is allowed). Tap / „Du-mă la el” / „Am văzut” open the app and are routed. Coming back to the app without tapping also opens the page (presenter on `resumed`). |
| Background, no navigation | none (presence is suspended in background, `_uiSuspended`) | nothing |
| Killed | none (DF-5: no FCM/APNs) | nothing new. A notification posted before the kill still opens the page from a cold start (`getNotificationAppLaunchDetails`, payload carries the whole alert). |

---

## Task D1: app-wide incoming SOS bus

**Files:**
- Create `services/sos/incoming_sos_bus.dart` (contract C-10 + the BLE bridge + the native alarm channel's Dart side + small shared helpers).
- Modify `services/trail_live_service.dart`: `_maybeNotifyNearbySos` only (`:362-411`) and one `import` line.
- Modify `routes/navigation_screen.dart`: `_onBleSosAlertReceived` (`:2208-2306`), the subscription list (`:621-626`), the fields `:343-345` (delete), the SSE disconnect statement (`:2819`), one `import`.
- Modify `lib/main.dart`: `_MainAppState.initState` (one line to start the bridge; the presenter lines come in D2).
- Test: create `app/test/services/sos/incoming_sos_bus_test.dart`.

**Interfaces:**
- Produces (C-10, with the additions listed under Contract notes): `IncomingSosSource`, `IncomingSos`, `IncomingSosBus`, `incomingSosBusProvider`; plus `IncomingSosActionKind`, `IncomingSosActionRequest`, `IncomingSosBleBridge`, `incomingSosBleBridgeProvider`, `SosAlarm`, `MethodChannelSosAlarm`, `sosAlarmProvider`, `DevicePosition`, `lastKnownDevicePosition()`, `sosDistanceMeters(...)`, `formatSosDistance(...)`, `sosNotificationId(String key)`.
- Consumes: `SosAlertModel` (`models/live/trail_live_models.dart:516-…`), `BleSosAlertPacket` (`services/ble/ble_mesh_protocol.dart:561-…`), `BleHeardTracker` (`services/sos/ble_heard_tracker.dart`), `bleMeshEngineProvider` / `sosOutboxProvider` / `mySosProvider` (`services/sos/sos_controller.dart`), `trailLiveServiceProvider` (`services/trail_live_service.dart:1137`), `localeProvider` (`provider/local_settings_provider.dart`, `Locale?`).

**Current code** (`services/trail_live_service.dart:362-411`):

```dart
  Future<void> _maybeNotifyNearbySos(
    SosAlertModel? sos, {
    double? userLat,
    double? userLon,
    bool isRo = true,
  }) async {
    if (sos == null || sos.id.isEmpty || sos.isMine) return;
    await _ensureNotifiedLoaded();
    final keys = <String>[sos.dedupeKey, 'id:${sos.id}'];
    if (!sos.isActiveAt(
      DateTime.now(),
      serverClockOffset: _serverClockOffset,
    )) {
      // Seen closed or expired: forget it, a re-activation notifies again.
      var changed = false;
      for (final k in keys) {
        changed = _notifiedSosIds.remove(k) != null || changed;
      }
      if (changed) await _persistNotified();
      return;
    }
    final nowMs = _notifiedNow().millisecondsSinceEpoch;
    final already = keys.any(_notifiedSosIds.containsKey);
    for (final k in keys) {
      _notifiedSosIds[k] = nowMs;
    }
    _pruneNotified();
    await _persistNotified();
    if (already) return;

    double? distM;
    if (userLat != null &&
        userLon != null &&
        userLat.isFinite &&
        userLon.isFinite &&
        sos.lat.isFinite &&
        sos.lon.isFinite) {
      distM = ml.SphericalGreatCircle(ml.Geographic(lat: userLat, lon: userLon))
          .distanceTo(ml.Geographic(lat: sos.lat, lon: sos.lon));
    }

    if (onSosNotificationCallback != null) {
      await onSosNotificationCallback!(sos, distM);
    }
    await _notificationHelper.showNearbySosNotification(
      sos: sos,
      distanceMeters: distM,
      isRo: isRo,
    );
  }
```

`navigation_screen.dart:2259-2284` (the notification part of `_onBleSosAlertReceived` that moves out):

```dart
    final fix = _currentGeoFix();
    final service = _liveService;
    if (service != null) {
      unawaited(
        service.notifyBleNearbySos(
          incomingModel,
          userLat: fix?.lat,
          userLon: fix?.lon,
          isRo: _isRo,
        ),
      );
    } else if (_fallbackNotifiedSosKeys.add(incomingModel.dedupeKey)) {
      final distM = fix != null
          ? ml.SphericalGreatCircle(fix)
                .distanceTo(ml.Geographic(lat: pkt.lat, lon: pkt.lon))
          : null;
      unawaited(
        _fallbackSosNotifier.showNearbySosNotification(
          sos: incomingModel,
          distanceMeters: distM,
          isRo: _isRo,
        ),
      );
    }
```

`navigation_screen.dart:343-345`:

```dart
  final SosLocalNotificationHelper _fallbackSosNotifier =
      SosLocalNotificationHelper();
  final Set<String> _fallbackNotifiedSosKeys = <String>{};
```

`navigation_screen.dart:2810-2819` (end of `didChangeAppLifecycleState`):

```dart
      case AppLifecycleState.paused:
      case AppLifecycleState.detached:
      case AppLifecycleState.hidden:
        _uiVisible = false;
        ...
        _syncCoasterTimer();
        _liveSync.disconnectLiveSse();
```

**Constants**

| Name | Value | Why |
|---|---|---|
| bus dedupe key | `SosAlertModel.dedupeKey` | the same alert over BLE and from the server has the same key (`csos:<cid>`); it is also what `wanderer_sos_notified.json` stores |
| `BleHeardTracker.staleAfter` | 30 min (existing) | same rule as navigation's handler: an echo of an alert not heard with a newer stamp for 30 min is not brought back |
| method channel | `com.openwanderer.wanderer/sos_alarm` | same naming as `com.openwanderer.wanderer/user_ca` in `MainActivity.kt` |
| notification ids | `0x5050000 + (fnv1a32(key) & 0xFFFF)` | same range as today (`trail_live_service.dart:134`), but a hash that is identical across app runs (`String.hashCode` is not guaranteed to be), so a cold start can cancel the notification it was opened from |

**Behaviour, spelled out**
- `add` ignores: an empty id; a non-finite lat/lon, |lat| > 90, |lon| > 180, or exactly (0, 0); an id already known in this process. Otherwise it stores the alert, puts its id last in the open list (= `current`), emits it on `events`, and notifies listeners.
- `dismiss(id)` removes the id from the open list; `current` becomes the newest remaining open alert or `null`. Unknown ids do nothing.
- `resolve(id)` (the alert was seen closed/expired): forgets the alert (so a re-activation is a new event, matching the notified file's "seen closed → forget", `trail_live_service.dart:375`), removes it from the open list, remembers the id in `isResolved` so an open page can say so.
- `restore(sos)` (notification tap, cold start): stores/overwrites the alert, clears its resolved flag, moves it to the end of the open list; **does not emit** (`events` stays strictly "new alerts"); the presenter pushes the page itself.
- Persistence: the bus is in memory. Persistence across restarts comes from `wanderer_sos_notified.json`, because every production feed enters through `_maybeNotifyNearbySos`, which forwards an alert to the bus only when the file had not seen it (`already == false`). The only path that bypasses the file is the BLE bridge when `trailLiveServiceProvider` is `null` (unit tests / an unconfigured server: in the app the provider always has a service, `trail_live_service.dart:1137-1149`); there the in-memory dedupe applies.
- `presentsInApp` is set by the presenter (D2): `true` only while the app lifecycle is `resumed`. When `true`, `_maybeNotifyNearbySos` does **not** post an OS notification (the page + in-app alarm is the alert; plan D2 "no duplicate notification while it is shown").
- Own alerts: `_maybeNotifyNearbySos` already returns for `sos.isMine`; the bridge drops packets whose `clientSosId` equals `mySosProvider`'s active alert, and the engine drops its own advert (`ble_mesh_engine.dart:1088-1091`).
- Cancelled alerts: the bridge drops packets for which `SosOutboxAndRelayStore.isSosCancelled(cid)` is true (same check as `navigation_screen.dart:2215`).

### Steps

- [ ] **1. Failing test.** Create `app/test/services/sos/incoming_sos_bus_test.dart`:

```dart
import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wanderer/models/live/trail_live_models.dart';
import 'package:wanderer/services/ble/ble_mesh_protocol.dart';
import 'package:wanderer/services/sos/ble_heard_tracker.dart';
import 'package:wanderer/services/sos/incoming_sos_bus.dart';
import 'package:wanderer/services/trail_live_service.dart';

const _token =
    '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';
const _cid = '0123456789abcdef';

IncomingSos _sos(String id, {double lat = 45.48395, double lon = 25.59129}) =>
    IncomingSos(
      id: id,
      name: 'Ana',
      lat: lat,
      lon: lon,
      source: IncomingSosSource.server,
      reason: 'injury',
    );

/// Records instead of posting OS notifications.
class _RecordingHelper extends SosLocalNotificationHelper {
  final List<String> shown = <String>[];

  @override
  Future<void> showNearbySosNotification({
    required SosAlertModel sos,
    double? distanceMeters,
    bool isRo = true,
  }) async {
    shown.add(sos.dedupeKey);
  }
}

void main() {
  group('IncomingSosBus', () {
    test('emits a new alert once and makes it current', () async {
      final bus = IncomingSosBus();
      final seen = <String>[];
      final sub = bus.events.listen((e) => seen.add(e.id));
      bus.add(_sos('csos:$_cid'));
      bus.add(_sos('csos:$_cid'));
      await Future<void>.delayed(Duration.zero);
      expect(seen, ['csos:$_cid']);
      expect(bus.current?.id, 'csos:$_cid');
      await sub.cancel();
    });

    test('ignores alerts without a usable position or id', () async {
      final bus = IncomingSosBus();
      final seen = <String>[];
      final sub = bus.events.listen((e) => seen.add(e.id));
      bus.add(_sos('a', lat: double.nan));
      bus.add(_sos('b', lat: 91));
      bus.add(_sos('c', lon: 181));
      bus.add(_sos('d', lat: 0, lon: 0));
      bus.add(_sos(''));
      await Future<void>.delayed(Duration.zero);
      expect(seen, isEmpty);
      expect(bus.current, isNull);
      await sub.cancel();
    });

    test('dismiss falls back to the previous open alert', () {
      final bus = IncomingSosBus()
        ..add(_sos('id:first'))
        ..add(_sos('id:second'));
      expect(bus.current?.id, 'id:second');
      bus.dismiss('id:second');
      expect(bus.current?.id, 'id:first');
      bus.dismiss('id:first');
      expect(bus.current, isNull);
      // Still known: a second add is not a new alert.
      bus.add(_sos('id:first'));
      expect(bus.current, isNull);
    });

    test('resolve forgets the alert so a re-activation is new again', () async {
      final bus = IncomingSosBus();
      final seen = <String>[];
      final sub = bus.events.listen((e) => seen.add(e.id));
      var notified = 0;
      bus.addListener(() => notified++);
      bus.add(_sos('id:x'));
      bus.resolve('id:x');
      expect(bus.isResolved('id:x'), isTrue);
      expect(bus.current, isNull);
      expect(bus.byId('id:x'), isNull);
      bus.add(_sos('id:x'));
      await Future<void>.delayed(Duration.zero);
      expect(seen, ['id:x', 'id:x']);
      expect(bus.isResolved('id:x'), isFalse);
      expect(notified, 3);
      await sub.cancel();
    });

    test('restore re-opens a dismissed alert without an event', () async {
      final bus = IncomingSosBus()..add(_sos('id:r'));
      final seen = <String>[];
      final sub = bus.events.listen((e) => seen.add(e.id));
      bus.dismiss('id:r');
      bus.restore(_sos('id:r', lat: 45.5));
      await Future<void>.delayed(Duration.zero);
      expect(seen, isEmpty);
      expect(bus.current?.id, 'id:r');
      expect(bus.current?.lat, 45.5);
      await sub.cancel();
    });

    test('hasNavigationResponder follows listeners on actions', () async {
      final bus = IncomingSosBus();
      expect(bus.hasNavigationResponder, isFalse);
      final got = <IncomingSosActionRequest>[];
      final sub = bus.actions.listen(got.add);
      expect(bus.hasNavigationResponder, isTrue);
      bus.requestAction('id:a', IncomingSosActionKind.coming);
      await Future<void>.delayed(Duration.zero);
      expect(got.single.id, 'id:a');
      expect(got.single.kind, IncomingSosActionKind.coming);
      await sub.cancel();
      expect(bus.hasNavigationResponder, isFalse);
    });
  });

  group('IncomingSos', () {
    test('payload round trip keeps every field', () {
      const sos = IncomingSos(
        id: 'csos:$_cid',
        name: 'Ana',
        lat: 45.48395,
        lon: 25.59129,
        source: IncomingSosSource.ble,
        reason: 'lost',
        distanceM: 1250,
        trailId: 'trail1',
        message: 'glezna',
      );
      final back = IncomingSos.tryParsePayload(sos.toPayload())!;
      expect(back.id, sos.id);
      expect(back.name, 'Ana');
      expect(back.lat, 45.48395);
      expect(back.lon, 25.59129);
      expect(back.source, IncomingSosSource.ble);
      expect(back.reason, 'lost');
      expect(back.distanceM, 1250);
      expect(back.trailId, 'trail1');
      expect(back.message, 'glezna');
    });

    test('tryParsePayload rejects other payloads', () {
      expect(IncomingSos.tryParsePayload(null), isNull);
      expect(IncomingSos.tryParsePayload(''), isNull);
      expect(IncomingSos.tryParsePayload('{not json'), isNull);
      expect(IncomingSos.tryParsePayload('{"type":"finished"}'), isNull);
      expect(
        IncomingSos.tryParsePayload('{"type":"sos","id":"x","lat":"a","lon":1}'),
        isNull,
      );
      expect(
        IncomingSos.tryParsePayload('{"type":"sos","id":"x","lat":0,"lon":0}'),
        isNull,
      );
    });

    test('respondKey is the client id or the server id', () {
      expect(_sos('csos:$_cid').respondKey, _cid);
      expect(_sos('csos:0123456789ABCDEF').respondKey, _cid);
      expect(_sos('csos:short').respondKey, isNull);
      expect(_sos('id:abc123').respondKey, 'abc123');
      expect(_sos('id:ble-$_cid').respondKey, isNull);
      expect(_sos('id:local-1').respondKey, isNull);
      expect(_sos('weird').respondKey, isNull);
    });

    test('fromAlert uses the dedupe key and the alert fields', () {
      const alert = SosAlertModel(
        id: 'ble-$_cid',
        clientSosId: _cid,
        requesterName: ' Ana ',
        message: ' glezna ',
        reason: SosReason.injury,
        lat: 45.48395,
        lon: 25.59129,
        viaBluetooth: true,
      );
      final sos = IncomingSos.fromAlert(alert, distanceM: double.nan);
      expect(sos.id, 'csos:$_cid');
      expect(sos.name, 'Ana');
      expect(sos.message, 'glezna');
      expect(sos.reason, 'injury');
      expect(sos.source, IncomingSosSource.ble);
      expect(sos.distanceM, isNull);
      final back = sos.toAlertModel();
      expect(back.id, 'ble-$_cid');
      expect(back.clientSosId, _cid);
      expect(back.dedupeKey, sos.id);
    });

    test('toAlertModel keeps a server id', () {
      final model = _sos('id:srv9').toAlertModel();
      expect(model.id, 'srv9');
      expect(model.clientSosId, isNull);
      expect(model.dedupeKey, 'id:srv9');
    });
  });

  test('sosNotificationId is stable and stays in the SOS range', () {
    final a = sosNotificationId('csos:$_cid');
    expect(a, sosNotificationId('csos:$_cid'));
    expect(a, greaterThanOrEqualTo(0x5050000));
    expect(a, lessThanOrEqualTo(0x5050000 + 0xFFFF));
    expect(sosNotificationId('id:other'), isNot(a));
  });

  test('formatSosDistance uses m below 1 km and one decimal above', () {
    expect(formatSosDistance(640.4, 'ro'), '640 m');
    expect(formatSosDistance(1250, 'ro'), '1,3 km');
    expect(formatSosDistance(1250, 'en'), '1.3 km');
  });

  group('TrailLiveService feeds the bus', () {
    late Directory dir;
    late File file;
    late _RecordingHelper helper;

    setUp(() {
      dir = Directory.systemTemp.createTempSync('incoming_sos_bus');
      file = File('${dir.path}/notified.json');
      helper = _RecordingHelper();
      IncomingSosBus.instance = IncomingSosBus();
    });
    tearDown(() {
      IncomingSosBus.instance = IncomingSosBus();
      dir.deleteSync(recursive: true);
    });

    TrailLiveService session() => TrailLiveService(
      dio: Dio(BaseOptions(baseUrl: 'https://trasee.example/api/v1')),
      tokenLoader: () async => _token,
      notifiedStoreFile: () async => file,
      notificationHelper: helper,
    );

    SosAlertModel serverAlert({String status = 'active'}) => SosAlertModel(
      id: 'srv1',
      clientSosId: _cid,
      status: status,
      requesterName: 'Ana',
      lat: 45.48395,
      lon: 25.59129,
    );

    test('a nearby alert reaches the bus once, also across a restart', () async {
      final events = <IncomingSos>[];
      final sub = IncomingSosBus.instance.events.listen(events.add);
      await session().notifyBleNearbySos(
        serverAlert(),
        userLat: 45.47,
        userLon: 25.58,
      );
      await session().notifyBleNearbySos(serverAlert());
      await Future<void>.delayed(Duration.zero);
      expect(events, hasLength(1));
      expect(events.single.id, 'csos:$_cid');
      expect(events.single.name, 'Ana');
      expect(events.single.distanceM, closeTo(1814, 60));
      expect(helper.shown, ['csos:$_cid']);
      await sub.cancel();
    });

    test('the Bluetooth and the server copy of one alert are one event', () async {
      final events = <IncomingSos>[];
      final sub = IncomingSosBus.instance.events.listen(events.add);
      final s = session();
      await s.notifyBleNearbySos(
        const SosAlertModel(
          id: 'ble-$_cid',
          clientSosId: _cid,
          lat: 45.48395,
          lon: 25.59129,
          viaBluetooth: true,
        ),
      );
      await s.notifyBleNearbySos(serverAlert());
      await Future<void>.delayed(Duration.zero);
      expect(events, hasLength(1));
      expect(events.single.source, IncomingSosSource.ble);
      await sub.cancel();
    });

    test('while the page is presented in-app, no OS notification is posted', () async {
      IncomingSosBus.instance.presentsInApp = true;
      await session().notifyBleNearbySos(serverAlert());
      expect(IncomingSosBus.instance.current?.id, 'csos:$_cid');
      expect(helper.shown, isEmpty);
    });

    test('an alert seen closed is resolved on the bus', () async {
      final s = session();
      await s.notifyBleNearbySos(serverAlert());
      await s.notifyBleNearbySos(serverAlert(status: 'resolved'));
      expect(IncomingSosBus.instance.isResolved('csos:$_cid'), isTrue);
      expect(IncomingSosBus.instance.current, isNull);
    });

    test('own alerts never reach the bus', () async {
      await session().notifyBleNearbySos(
        serverAlert().copyWith(isMine: true),
      );
      expect(IncomingSosBus.instance.current, isNull);
      expect(helper.shown, isEmpty);
    });
  });

  group('IncomingSosBleBridge', () {
    late StreamController<BleSosAlertPacket> packets;
    late List<(SosAlertModel, double?, double?)> notified;
    late DateTime now;
    String? mine;
    late Set<String> cancelled;

    setUp(() {
      packets = StreamController<BleSosAlertPacket>.broadcast();
      notified = <(SosAlertModel, double?, double?)>[];
      now = DateTime.utc(2026, 11, 21, 12);
      mine = null;
      cancelled = <String>{};
    });
    tearDown(() => packets.close());

    IncomingSosBleBridge bridge() => IncomingSosBleBridge(
      packets: packets.stream,
      myClientSosId: () => mine,
      isCancelled: cancelled.contains,
      notify: (sos, {userLat, userLon}) async =>
          notified.add((sos, userLat, userLon)),
      lastKnownPosition: () async => (lat: 45.47, lon: 25.58),
      clock: () => now,
      heard: BleHeardTracker(now: () => now),
    );

    BleSosAlertPacket pkt({String cid = _cid, int stamp = 1795000000}) =>
        BleSosAlertPacket(
          clientSosId: cid,
          sosClaimHash: 'fedcba9876543210',
          reason: SosReason.injury,
          lat: 45.48395,
          lon: 25.59129,
          eleM: 1450,
          createdEpochSec: stamp,
          shortMsg: 'Ana: glezna',
          hopCount: 1,
        );

    test('forwards a packet with name, message and the last position', () async {
      final b = bridge();
      final model = await b.handle(pkt());
      expect(model, isNotNull);
      expect(notified, hasLength(1));
      final (sos, lat, lon) = notified.single;
      expect(sos.id, 'ble-$_cid');
      expect(sos.dedupeKey, 'csos:$_cid');
      expect(sos.requesterName, 'Ana');
      expect(sos.message, 'glezna');
      expect(sos.viaBluetooth, isTrue);
      expect(sos.bleHopCount, 1);
      expect(lat, 45.47);
      expect(lon, 25.58);
    });

    test('start listens to the packet stream', () async {
      final b = bridge()..start();
      packets.add(pkt());
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(notified, hasLength(1));
      await b.dispose();
    });

    test('drops my own alert and a cancelled one', () async {
      final b = bridge();
      mine = _cid;
      expect(await b.handle(pkt()), isNull);
      mine = null;
      cancelled.add(_cid);
      expect(await b.handle(pkt()), isNull);
      expect(notified, isEmpty);
    });

    test('drops a stale echo but not a newer packet', () async {
      final b = bridge();
      await b.handle(pkt());
      now = now.add(const Duration(minutes: 31));
      expect(await b.handle(pkt()), isNull);
      expect(await b.handle(pkt(stamp: 1795000100)), isNotNull);
      expect(notified, hasLength(2));
    });
  });
}
```

(The distance in the first service test: from (45.47, 25.58) to (45.48395, 25.59129) is ≈ 1.81 km; `closeTo(1814, 60)` tolerates the great-circle formula.)

- [ ] **2. Run:** `cd app && flutter test test/services/sos/incoming_sos_bus_test.dart` → fails to compile: `Target of URI doesn't exist: 'package:wanderer/services/sos/incoming_sos_bus.dart'`.

- [ ] **3. Implement.** Create `services/sos/incoming_sos_bus.dart`:

```dart
import 'dart:async';
import 'dart:convert';
import 'dart:ui' show Locale;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart' as geo;
import 'package:intl/intl.dart';
import 'package:maplibre/maplibre.dart' as ml;
import 'package:wanderer/models/live/trail_live_models.dart';
import 'package:wanderer/provider/local_settings_provider.dart';
import 'package:wanderer/services/ble/ble_mesh_protocol.dart';
import 'package:wanderer/services/sos/ble_heard_tracker.dart';
import 'package:wanderer/services/sos/sos_controller.dart';
import 'package:wanderer/services/trail_live_service.dart';

/// Where an incoming SOS was heard. `sse` is not produced yet (see the G4
/// plan, Contract notes): server alerts from SSE and heartbeats are `server`.
enum IncomingSosSource { server, sse, ble }

/// Someone else's SOS as the full-screen page needs it (contract C-10).
class IncomingSos {
  const IncomingSos({
    required this.id,
    required this.name,
    required this.lat,
    required this.lon,
    required this.source,
    this.reason,
    this.distanceM,
    this.trailId,
    this.message,
  });

  /// [SosAlertModel.dedupeKey]: `csos:<clientSosId>` or `id:<serverId>`.
  final String id;

  /// Requester name; empty when the hiker gave none.
  final String name;
  final double lat;
  final double lon;
  final IncomingSosSource source;

  /// [SosReason.apiValue] (`lost`, `injury`, `exhaustion`, `other`).
  final String? reason;

  /// Distance from this phone when the alert was first heard.
  final double? distanceM;
  final String? trailId;

  /// The hiker's own words, if any.
  final String? message;

  factory IncomingSos.fromAlert(SosAlertModel sos, {double? distanceM}) {
    final msg = sos.message.trim();
    final trail = sos.trailId?.trim();
    return IncomingSos(
      id: sos.dedupeKey,
      name: sos.requesterName.trim(),
      lat: sos.lat,
      lon: sos.lon,
      source: sos.viaBluetooth
          ? IncomingSosSource.ble
          : IncomingSosSource.server,
      reason: sos.reason.apiValue,
      distanceM: (distanceM != null && distanceM.isFinite && distanceM >= 0)
          ? distanceM
          : null,
      trailId: (trail != null && trail.isNotEmpty) ? trail : null,
      message: msg.isEmpty ? null : msg,
    );
  }

  bool get hasValidPosition =>
      lat.isFinite &&
      lon.isFinite &&
      lat.abs() <= 90 &&
      lon.abs() <= 180 &&
      !(lat == 0 && lon == 0);

  static final RegExp _cidPattern = RegExp(r'^[0-9a-fA-F]{16}$');

  /// The `{id}` for `POST /live/sos/{id}/respond`: the 16-hex client id
  /// (the server looks it up, `db/routes/trail_live.go`) or the server
  /// record id. Null for alerts the server cannot know (`ble-…`, `local-…`).
  String? get respondKey {
    if (id.startsWith('csos:')) {
      final cid = id.substring(5);
      return _cidPattern.hasMatch(cid) ? cid.toLowerCase() : null;
    }
    if (id.startsWith('id:')) {
      final sid = id.substring(3);
      if (sid.isEmpty || sid.startsWith('ble-') || sid.startsWith('local-')) {
        return null;
      }
      return sid;
    }
    return null;
  }

  /// A [SosAlertModel] with the same dedupe key, for navigation's rescue flow
  /// when navigation never saw this alert itself.
  SosAlertModel toAlertModel() {
    final cid = id.startsWith('csos:') ? id.substring(5) : null;
    final serverId = id.startsWith('id:') ? id.substring(3) : null;
    final String modelId;
    if (serverId != null && serverId.isNotEmpty) {
      modelId = serverId;
    } else if (cid != null && cid.isNotEmpty) {
      modelId = source == IncomingSosSource.ble ? 'ble-$cid' : cid;
    } else {
      modelId = 'local-$id';
    }
    return SosAlertModel(
      id: modelId,
      clientSosId: (cid != null && cid.isNotEmpty) ? cid : null,
      trailId: trailId,
      reason: SosReason.fromApi(reason),
      message: message ?? '',
      requesterName: name,
      lat: lat,
      lon: lon,
      viaBluetooth: source == IncomingSosSource.ble,
    );
  }

  /// Notification payload: the whole alert, so a cold start can show it.
  String toPayload() => jsonEncode(<String, Object?>{
    'type': 'sos',
    'id': id,
    'name': name,
    'lat': lat,
    'lon': lon,
    'source': source.name,
    if (reason != null) 'reason': reason,
    if (distanceM != null) 'distanceM': distanceM,
    if (trailId != null) 'trailId': trailId,
    if (message != null) 'message': message,
  });

  static IncomingSos? tryParsePayload(String? payload) {
    if (payload == null || payload.isEmpty) return null;
    try {
      final raw = jsonDecode(payload);
      if (raw is! Map || raw['type'] != 'sos') return null;
      final id = raw['id'];
      final lat = raw['lat'];
      final lon = raw['lon'];
      if (id is! String || id.isEmpty || lat is! num || lon is! num) {
        return null;
      }
      final dist = raw['distanceM'];
      final sourceName = raw['source'];
      final sos = IncomingSos(
        id: id,
        name: raw['name'] is String ? raw['name'] as String : '',
        lat: lat.toDouble(),
        lon: lon.toDouble(),
        source: IncomingSosSource.values.firstWhere(
          (s) => s.name == sourceName,
          orElse: () => IncomingSosSource.server,
        ),
        reason: raw['reason'] is String ? raw['reason'] as String : null,
        distanceM: (dist is num && dist.isFinite && dist >= 0)
            ? dist.toDouble()
            : null,
        trailId: raw['trailId'] is String ? raw['trailId'] as String : null,
        message: raw['message'] is String ? raw['message'] as String : null,
      );
      return sos.hasValidPosition ? sos : null;
    } catch (_) {
      return null;
    }
  }
}

enum IncomingSosActionKind { coming, navigate }

/// A button pressed on the SOS page that navigation carries out.
class IncomingSosActionRequest {
  const IncomingSosActionRequest(this.id, this.kind);
  final String id;
  final IncomingSosActionKind kind;
}

/// The one place every incoming SOS passes through (contract C-10).
class IncomingSosBus extends ChangeNotifier {
  IncomingSosBus();

  /// The app's bus. Replaced in tests; [incomingSosBusProvider] returns it.
  static IncomingSosBus instance = IncomingSosBus();

  final StreamController<IncomingSos> _events =
      StreamController<IncomingSos>.broadcast();
  final StreamController<IncomingSosActionRequest> _actions =
      StreamController<IncomingSosActionRequest>.broadcast();
  final Map<String, IncomingSos> _known = <String, IncomingSos>{};
  final List<String> _open = <String>[];
  final Set<String> _resolved = <String>{};

  /// True while the app is in the foreground and the presenter shows new
  /// alerts itself; then no OS notification is posted.
  bool presentsInApp = false;

  /// New alerts only, each id once.
  Stream<IncomingSos> get events => _events.stream;

  /// „Vin” / „Du-mă la el” for navigation to carry out.
  Stream<IncomingSosActionRequest> get actions => _actions.stream;

  /// True while a navigation screen listens to [actions].
  bool get hasNavigationResponder => _actions.hasListener;

  /// The newest alert not yet dismissed.
  IncomingSos? get current => _open.isEmpty ? null : _known[_open.last];

  IncomingSos? byId(String id) => _known[id];

  bool isResolved(String id) => _resolved.contains(id);

  void add(IncomingSos sos) {
    if (sos.id.isEmpty || !sos.hasValidPosition) return;
    if (_known.containsKey(sos.id)) return;
    _known[sos.id] = sos;
    _resolved.remove(sos.id);
    _open.add(sos.id);
    if (!_events.isClosed) _events.add(sos);
    notifyListeners();
  }

  void restore(IncomingSos sos) {
    if (sos.id.isEmpty || !sos.hasValidPosition) return;
    _known[sos.id] = sos;
    _resolved.remove(sos.id);
    _open
      ..remove(sos.id)
      ..add(sos.id);
    notifyListeners();
  }

  void dismiss(String id) {
    if (_open.remove(id)) notifyListeners();
  }

  void resolve(String id) {
    final had = _known.remove(id) != null;
    _open.remove(id);
    if (had) {
      _resolved.add(id);
      notifyListeners();
    }
  }

  void requestAction(String id, IncomingSosActionKind kind) {
    if (!_actions.isClosed) _actions.add(IncomingSosActionRequest(id, kind));
  }

  @override
  void dispose() {
    unawaited(_events.close());
    unawaited(_actions.close());
    super.dispose();
  }
}

final incomingSosBusProvider = Provider<IncomingSosBus>(
  (ref) => IncomingSosBus.instance,
);

typedef DevicePosition = ({double lat, double lon});

/// The platform's cached fix, or null. Never starts the GPS.
Future<DevicePosition?> lastKnownDevicePosition() async {
  try {
    final p = await geo.Geolocator.getLastKnownPosition();
    if (p == null || !p.latitude.isFinite || !p.longitude.isFinite) {
      return null;
    }
    return (lat: p.latitude, lon: p.longitude);
  } catch (_) {
    return null;
  }
}

/// Great-circle metres, or null when any value is unusable.
double? sosDistanceMeters(
  double? fromLat,
  double? fromLon,
  double toLat,
  double toLon,
) {
  if (fromLat == null ||
      fromLon == null ||
      !fromLat.isFinite ||
      !fromLon.isFinite ||
      !toLat.isFinite ||
      !toLon.isFinite) {
    return null;
  }
  final d = ml.SphericalGreatCircle(
    ml.Geographic(lat: fromLat, lon: fromLon),
  ).distanceTo(ml.Geographic(lat: toLat, lon: toLon));
  return d.isFinite ? d : null;
}

/// `640 m`, `1,3 km` (ro) / `1.3 km` (en).
String formatSosDistance(double meters, String localeName) {
  if (meters < 1000) return '${meters.round()} m';
  return '${NumberFormat('0.0', localeName).format(meters / 1000.0)} km';
}

/// Notification id for an alert key, the same in every app run.
int sosNotificationId(String key) {
  var h = 0x811c9dc5;
  for (final unit in utf8.encode(key)) {
    h ^= unit;
    h = (h * 0x01000193) & 0xFFFFFFFF;
  }
  return 0x5050000 + (h & 0xFFFF);
}

/// Bluetooth SOS packets, heard anywhere in the app, into the bus.
///
/// Same filters as navigation's handler: not my own alert, not one this phone
/// saw cancelled, not a stale echo. Everything else goes through
/// [notify] (`TrailLiveService.notifyBleNearbySos`), whose persisted dedupe
/// decides whether it is new.
class IncomingSosBleBridge {
  IncomingSosBleBridge({
    required Stream<BleSosAlertPacket> packets,
    required String? Function() myClientSosId,
    required bool Function(String clientSosId) isCancelled,
    required Future<void> Function(
      SosAlertModel sos, {
      double? userLat,
      double? userLon,
    })
    notify,
    required Future<DevicePosition?> Function() lastKnownPosition,
    DateTime Function()? clock,
    BleHeardTracker? heard,
  }) : _packets = packets,
       _myClientSosId = myClientSosId,
       _isCancelled = isCancelled,
       _notify = notify,
       _lastKnownPosition = lastKnownPosition,
       _clock = clock ?? DateTime.now,
       _heard = heard ?? BleHeardTracker(now: clock);

  final Stream<BleSosAlertPacket> _packets;
  final String? Function() _myClientSosId;
  final bool Function(String clientSosId) _isCancelled;
  final Future<void> Function(SosAlertModel sos, {double? userLat, double? userLon})
  _notify;
  final Future<DevicePosition?> Function() _lastKnownPosition;
  final DateTime Function() _clock;
  final BleHeardTracker _heard;
  StreamSubscription<BleSosAlertPacket>? _sub;

  void start() {
    _sub ??= _packets.listen((pkt) => unawaited(handle(pkt)));
  }

  Future<void> dispose() async {
    await _sub?.cancel();
    _sub = null;
  }

  /// Returns the model passed on, or null when the packet was dropped.
  @visibleForTesting
  Future<SosAlertModel?> handle(BleSosAlertPacket pkt) async {
    try {
      final mine = _myClientSosId();
      if (mine != null && mine == pkt.clientSosId) return null;
      if (_isCancelled(pkt.clientSosId)) return null;
      final fresh = _heard.noteHeard(pkt.clientSosId, pkt.createdEpochSec);
      if (!fresh && _heard.isStale(pkt.clientSosId)) return null;
      final split = pkt.splitRequesterAndMessage();
      final model = SosAlertModel(
        id: 'ble-${pkt.clientSosId}',
        clientSosId: pkt.clientSosId,
        status: 'active',
        reason: pkt.reason,
        message: split.message,
        requesterName: split.requesterName,
        lat: pkt.lat,
        lon: pkt.lon,
        ele: pkt.eleM.toDouble(),
        isMine: false,
        viaBluetooth: true,
        bleHopCount: pkt.hopCount,
        createdAt: DateTime.fromMillisecondsSinceEpoch(
          pkt.createdEpochSec * 1000,
          isUtc: true,
        ),
        lastSeenAt: fresh ? _clock().toUtc() : null,
      );
      final pos = await _lastKnownPosition();
      await _notify(model, userLat: pos?.lat, userLon: pos?.lon);
      return model;
    } catch (e) {
      debugPrint('IncomingSosBleBridge: packet dropped — $e');
      return null;
    }
  }
}

/// Started once from `main.dart`; lives as long as the app.
final incomingSosBleBridgeProvider = Provider<IncomingSosBleBridge>((ref) {
  final engine = ref.watch(bleMeshEngineProvider);
  final outbox = ref.watch(sosOutboxProvider);
  final bridge = IncomingSosBleBridge(
    packets: engine.onSosAlertReceived,
    myClientSosId: () => ref.read(mySosProvider).active?.clientSosId,
    isCancelled: outbox.isSosCancelled,
    lastKnownPosition: lastKnownDevicePosition,
    notify: (sos, {userLat, userLon}) async {
      final isRo =
          (ref.read(localeProvider) ?? const Locale('ro')).languageCode ==
          'ro';
      final service = ref.read(trailLiveServiceProvider);
      if (service != null) {
        await service.notifyBleNearbySos(
          sos,
          userLat: userLat,
          userLon: userLon,
          isRo: isRo,
        );
        return;
      }
      ref
          .read(incomingSosBusProvider)
          .add(
            IncomingSos.fromAlert(
              sos,
              distanceM: sosDistanceMeters(userLat, userLon, sos.lat, sos.lon),
            ),
          );
    },
  )..start();
  ref.onDispose(() => unawaited(bridge.dispose()));
  return bridge;
});

/// Native side of the SOS page (D4): looping alarm + vibration, lock screen,
/// full-screen-intent check. Every call is best-effort.
abstract class SosAlarm {
  Future<void> start();
  Future<void> stop();

  /// Android: show the app over the lock screen and turn the screen on.
  Future<void> setLockScreen(bool show);

  /// Android: ask the system to unlock (PIN prompt) before leaving the page.
  Future<void> requestDismissKeyguard();

  /// Android 14+: `NotificationManager.canUseFullScreenIntent()`; true
  /// elsewhere and on older Android.
  Future<bool> canUseFullScreenIntent();
}

class MethodChannelSosAlarm implements SosAlarm {
  const MethodChannelSosAlarm();

  static const MethodChannel channel = MethodChannel(
    'com.openwanderer.wanderer/sos_alarm',
  );

  Future<T?> _call<T>(String method, [Object? args]) async {
    try {
      return await channel.invokeMethod<T>(method, args);
    } on MissingPluginException {
      return null;
    } on PlatformException catch (e) {
      debugPrint('SosAlarm.$method failed — $e');
      return null;
    }
  }

  @override
  Future<void> start() => _call<bool>('start');

  @override
  Future<void> stop() => _call<void>('stop');

  @override
  Future<void> setLockScreen(bool show) =>
      _call<void>('setLockScreen', <String, Object?>{'show': show});

  @override
  Future<void> requestDismissKeyguard() =>
      _call<void>('requestDismissKeyguard');

  @override
  Future<bool> canUseFullScreenIntent() async {
    if (defaultTargetPlatform != TargetPlatform.android) return true;
    return await _call<bool>('canUseFullScreenIntent') ?? true;
  }
}

final sosAlarmProvider = Provider<SosAlarm>(
  (ref) => const MethodChannelSosAlarm(),
);
```

Then edit `services/trail_live_service.dart`:

1. Add import after `:13`: `import 'package:wanderer/services/sos/incoming_sos_bus.dart';`
2. Replace `_maybeNotifyNearbySos` (`:362-411`) with:

```dart
  Future<void> _maybeNotifyNearbySos(
    SosAlertModel? sos, {
    double? userLat,
    double? userLon,
    bool isRo = true,
  }) async {
    if (sos == null || sos.id.isEmpty || sos.isMine) return;
    await _ensureNotifiedLoaded();
    final keys = <String>[sos.dedupeKey, 'id:${sos.id}'];
    if (!sos.isActiveAt(
      DateTime.now(),
      serverClockOffset: _serverClockOffset,
    )) {
      // Seen closed or expired: forget it, a re-activation notifies again.
      var changed = false;
      for (final k in keys) {
        changed = _notifiedSosIds.remove(k) != null || changed;
      }
      if (changed) await _persistNotified();
      IncomingSosBus.instance.resolve(sos.dedupeKey);
      return;
    }
    final nowMs = _notifiedNow().millisecondsSinceEpoch;
    final already = keys.any(_notifiedSosIds.containsKey);
    for (final k in keys) {
      _notifiedSosIds[k] = nowMs;
    }
    _pruneNotified();
    await _persistNotified();
    if (already) return;

    final distM = sosDistanceMeters(userLat, userLon, sos.lat, sos.lon);

    // Every source (heartbeat, SSE, Bluetooth) ends here exactly once per
    // alert: the bus drives the full-screen page.
    final bus = IncomingSosBus.instance;
    bus.add(IncomingSos.fromAlert(sos, distanceM: distM));

    if (onSosNotificationCallback != null) {
      await onSosNotificationCallback!(sos, distM);
    }
    // In the foreground the page and its alarm are the alert; an OS
    // notification on top would ring twice.
    if (bus.presentsInApp) return;
    await _notificationHelper.showNearbySosNotification(
      sos: sos,
      distanceMeters: distM,
      isRo: isRo,
    );
  }
```

Do **not** change `notifyBleNearbySos`, `sendHeartbeat`, `connectStream` or the notified-file code. After this edit `ml` is still used elsewhere in the file (`sendHeartbeat` `:437`), keep the import.

Edit `routes/navigation_screen.dart`:

1. Add import next to the other `services/sos/` imports (`:111-115`): `import 'package:wanderer/services/sos/incoming_sos_bus.dart';`
2. Delete the fields at `:343-345` (quoted above).
3. In `_onBleSosAlertReceived`, replace the block quoted above (`:2259-2284`) with:

```dart
    // The app-level IncomingSosBleBridge notifies and feeds the SOS page;
    // here the packet only updates the banner, the rescue route and the
    // relay queue.
    final fix = _currentGeoFix();
```

   Keep everything else in the method (filters `:2210-2225`, model `:2227-2250`, `_nearbySosAlerts` merge `:2252-2258`, rescue route `:2286-2291`, relay upsert `:2293-2306`) unchanged.
4. In the subscription list (`:621-626`) add one subscription, so it becomes:

```dart
    _bleSubscriptions.addAll(<StreamSubscription<Object?>>[
      _bleMeshEngine.onGroupPosReceived.listen(_liveSync.onBleGroupPosReceived),
      _bleMeshEngine.onSosAlertReceived.listen(_onBleSosAlertReceived),
      _bleMeshEngine.onSosAckReceived.listen(_onBleSosAckReceived),
      _bleMeshEngine.onSosResolvedReceived.listen(_onBleSosResolvedReceived),
      // „Vin” / „Du-mă la el” pressed on the full-screen SOS page: run the
      // same rescue flow as the banner's „Vin să ajut”.
      ref.read(incomingSosBusProvider).actions.listen((request) {
        if (!mounted) return;
        var target = _nearbySosAlerts.value.firstWhereOrNull(
          (s) => s.dedupeKey == request.id,
        );
        if (target == null) {
          final incoming = ref.read(incomingSosBusProvider).byId(request.id);
          if (incoming == null) return;
          target = incoming.toAlertModel();
          _nearbySosAlerts.value = <SosAlertModel>[
            target,
            ..._nearbySosAlerts.value,
          ];
        }
        if (!target.amResponding) unawaited(_handleRespondComing(target));
      }),
    ]);
```

   `_bleSubscriptions` is cancelled in `dispose` (`:2860-2863`), so `hasNavigationResponder` turns false when navigation ends. `firstWhereOrNull` is already used in this file (`:1326`).
5. Replace the last statement of `didChangeAppLifecycleState` (`:2819`) `_liveSync.disconnectLiveSse();` with:

```dart
        // An SOS must reach a hiker whose phone is in the pocket: navigation
        // runs a location foreground service (Android) / background location
        // (iOS) for its whole life, so the live stream stays open in
        // background and is closed only when the app is torn down.
        if (state == AppLifecycleState.detached) {
          _liveSync.disconnectLiveSse();
        }
```

   Leave a `// TODO(wave-f-integration): G2 nav_live_sync_controller — reconnect SSE in background (G4 D1).` comment on the line above it (exact change in Integration notes).

Edit `lib/main.dart` `_MainAppState.initState`: after `ref.read(liveOutboxProvider);` (`main.dart:463`) add:

```dart
    // Bluetooth SOS packets reach the incoming-SOS bus from every screen, not
    // only from navigation (the radio itself still runs only while a feature
    // holds it).
    ref.read(incomingSosBleBridgeProvider);
```

and the import `import 'package:wanderer/services/sos/incoming_sos_bus.dart';`.

- [ ] **4. Run:** `cd app && flutter test test/services/sos/incoming_sos_bus_test.dart test/services/sos/sos_notified_persistence_test.dart test/services/sos/sos_clock_safety_test.dart` → all pass (the two existing files must stay green: the bus is in memory and `presentsInApp` defaults to `false`).

- [ ] **5. Analyze:** `cd app && flutter analyze lib/services/sos/incoming_sos_bus.dart lib/services/trail_live_service.dart lib/routes/navigation_screen.dart lib/main.dart test/services/sos/incoming_sos_bus_test.dart` → `No issues found!`

**Must NOT change:** the notified-file format, `notifyBleNearbySos`' signature (other callers and tests use it), navigation's relay upsert / rescue route, `BleMeshEngine` (G1/G2 do not own it either; nobody changes it in this wave).

**References:** `flutter_local_notifications-18.0.1/android/.../ActionBroadcastReceiver.java:44-98` (background actions start an engine), `db/routes/trail_live.go:1460-1500` (respond endpoint, client-id lookup), `services/ble/ble_mesh_engine.dart:105-117, 416-436, 1084-1100`, `services/sos/ble_heard_tracker.dart`.

---

## Task D2: full-screen screen

**Files:**
- Create `routes/incoming_sos_screen.dart` (the page, its providers, `IncomingSosResponder`, `IncomingSosPresenter`, `buildIncomingSosRoute`).
- Modify `provider/router_provider.dart`: one import + one top-level `GoRoute`.
- Modify `lib/main.dart`: `_MainAppState` (`initState`, `didChangeAppLifecycleState`, `dispose`, the resume paths `_maybeResume` / `_maybeResumeNavigation` / `_maybeResumeRecording` / `_resumeWhenRouterSettled` / `_pushNavigationResume` / `_pushRecordingResume` — one `releaseColdStart()` line each).
- Test: create `app/test/routes/incoming_sos_screen_test.dart`.

**Interfaces:**
- Consumes: C-10 (D1); `SosAlarm` / `sosAlarmProvider` (D1, native side D4); `SosLocalNotificationHelper.goActionId`, `.seenActionId`, `.cancelForKey(String key)` and `NavAlertNotificationService.sosResponses` (D3); `openExternalDirections` (`actions/open_external_directions.dart:16`); `formatSosCoordPair` (`components/navigation/rescue_coordinates_and_signal_card.dart:18`); `sosReasonLabel` (`components/navigation/sos_banner_and_dialog.dart:34`); `TrailLiveService.respondToSos` (`services/trail_live_service.dart:776`); `onlineStatusProvider` (`bool`).
- Produces:

```dart
class IncomingSosScreen extends ConsumerStatefulWidget {
  const IncomingSosScreen({super.key, required String sosId, bool autoNavigate = false});
  static const String routePath = '/sos/incoming';
  static const Duration alarmMaxDuration = Duration(minutes: 2);
  static String location(String id, {bool navigate = false});
}
Widget buildIncomingSosRoute(BuildContext context, GoRouterState state);

typedef SosDirectionsOpener = Future<void> Function(BuildContext context, double lat, double lon);
final incomingSosDirectionsProvider;      // Provider<SosDirectionsOpener>
final incomingSosLastPositionProvider;    // Provider<Future<DevicePosition?> Function()>
final sosNotificationCancellerProvider;   // Provider<Future<void> Function(String key)>
final incomingSosResponderProvider;       // Provider<IncomingSosResponder>

enum IncomingSosRespondResult { sent, failed }
class IncomingSosResponder { Future<IncomingSosRespondResult> respondComing(IncomingSos sos); }

class IncomingSosPresenter {
  void attach({AppLifecycleState? initialState});
  void onLifecycle(AppLifecycleState state);
  void handleResponse(NotificationResponse response);
  void present(IncomingSos sos, {bool navigate = false});
  void holdColdStart();
  void releaseColdStart();
  void dispose();
}
```

**Current code** — `provider/router_provider.dart:351-355`:

```dart
        GoRoute(path: '/', builder: (context, state) => const HomeScreen()),
        GoRoute(
          path: UpdateRequiredScreen.routePath,
          builder: (context, state) => const UpdateRequiredScreen(),
        ),
```

`lib/main.dart:558-567`:

```dart
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _syncDrainController.onAppResumed();
      // The wall clock may have been corrected while away: the SOS owner
      // checks it before anything is judged by a local age.
      unawaited(ref.read(mySosProvider.notifier).onAppResumed());
      unawaited(ref.read(liveOutboxProvider.notifier).onAppResumed());
    }
  }
```

**Constants**

| Name | Value | Why |
|---|---|---|
| `alarmMaxDuration` | 2 min | main plan D2; a phone left on a table must not ring for an hour; the page stays open |
| colours | `0xFFB91C1C` page, `0xFF7F1D1D` „Vin” button, white primary | same reds as `NearbySosResponderBanner` (`sos_banner_and_dialog.dart:1357, 1469`) |
| button height | 64 dp, text 20 sp bold, icon 28 | gloves / cold hands; Material minimum is 48 |
| cold-start hold timeout | 20 s | the presenter releases itself if a resume path forgets to; longer than the connectivity probe timeout the resume awaits |
| copied coordinates | `lat.toStringAsFixed(5), lon.toStringAsFixed(5)` | the format every map app and SMS accepts (≈1 m) |

**Behaviour, spelled out**
- The page reads its alert with `bus.byId(sosId)` once in `initState` and keeps that copy (a `resolve` removes it from the bus).
- Opening: `setLockScreen(true)`, cancel the OS notification for this key (its insistent sound would ring together with ours), start alarm + vibration unless the alert is already resolved, a 2-minute timer stops them. The distance shown is computed from the platform's last known fix when there is one (the heartbeat's distance comes from a position rounded to 0.01°), else `IncomingSos.distanceM`, else no distance line.
- „Am văzut” / system back: stop alarm, `bus.dismiss(id)`, close. `dispose` always stops the alarm and calls `setLockScreen(false)`.
- „Vin”: stop alarm. If navigation is running (`bus.hasNavigationResponder`), `bus.requestAction(id, coming)` and close; navigation runs its full rescue flow (D1 step 4). Otherwise call `POST /live/sos/{respondKey}/respond` with `status: coming` and the last known fix: success → snackbar `incoming_sos_coming_sent`, close; any failure (no server key, offline, no fix, HTTP error) → stay open, show `incoming_sos_coming_failed` under the buttons, buttons enabled again.
- „Du-mă la el”: stop alarm, `requestDismissKeyguard()` (a locked Android asks for the PIN). If navigation is running → `requestAction(id, navigate)` and close: navigation draws the rescue route with its terrain router, which works offline (`_recomputeRescueRoute`, DEM A*). Otherwise → `openExternalDirections(lat, lon)` (map app chooser; OsmAnd/Organic Maps work offline; with no app and no network the browser fallback cannot load, so the coordinates stay on the page above the buttons and can be copied) and close.
- Unknown id (alert not in the bus): the page shows "Cineva are nevoie de ajutor" and only „Am văzut”; no alarm.
- Resolved while open (`bus.isResolved(id)` turns true): alarm stops, a white box says `incoming_sos_resolved(name)`, „Vin” and „Du-mă la el” disappear, „Am văzut” stays.
- Presenter: `presentsInApp = (state == resumed)`; `initialState == null` counts as resumed (first frame not yet reported). New bus event while presenting in-app → push. `resumed` → push `bus.current` if any (an alert that arrived in background and was not tapped). Never two pages for the same id (`_showing`). While the router is on `/` (or the empty location) the push waits for the router to leave the splash. While a cold-start hold is active (a saved navigation/recording row exists at launch), every push is queued until `releaseColdStart()` (called by `main.dart` right after the resume route is pushed, or when the resume is declined/dropped) or 20 s, so navigation never opens on top of the SOS page.
- Notification response (tap, full-screen intent, action, cold start): payload must parse as `IncomingSos` (else ignored — the off-trail actions keep their own handling). `bus.restore(sos)`; action `sos_seen` → `bus.dismiss(id)` + cancel the notification, no page; action `sos_go` → page with `autoNavigate` (runs „Du-mă la el” after the first frame); body tap / full-screen → page.

### Steps

- [ ] **1. Failing test.** Create `app/test/routes/incoming_sos_screen_test.dart`:

```dart
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:wanderer/i18n/app_localizations.dart';
import 'package:wanderer/routes/incoming_sos_screen.dart';
import 'package:wanderer/services/sos/incoming_sos_bus.dart';

const _id = 'csos:0123456789abcdef';

const _ana = IncomingSos(
  id: _id,
  name: 'Ana',
  lat: 45.48395,
  lon: 25.59129,
  source: IncomingSosSource.server,
  reason: 'injury',
  distanceM: 1250,
  message: 'glezna',
);

class _FakeAlarm implements SosAlarm {
  final List<String> calls = <String>[];
  @override
  Future<void> start() async => calls.add('start');
  @override
  Future<void> stop() async => calls.add('stop');
  @override
  Future<void> setLockScreen(bool show) async => calls.add('lock:$show');
  @override
  Future<void> requestDismissKeyguard() async => calls.add('unlock');
  @override
  Future<bool> canUseFullScreenIntent() async => true;
}

class _Harness {
  _Harness({IncomingSosRespondResult respondResult = IncomingSosRespondResult.sent})
    : _respondResult = respondResult;

  final IncomingSosRespondResult _respondResult;
  final bus = IncomingSosBus();
  final alarm = _FakeAlarm();
  final cancelled = <String>[];
  final directions = <(double, double)>[];
  final responded = <String>[];
  final responses = StreamController<NotificationResponse>.broadcast();
  late final GoRouter router;
  late final IncomingSosPresenter presenter;

  Future<void> pump(WidgetTester tester, {String initial = '/map'}) async {
    router = GoRouter(
      initialLocation: initial,
      routes: [
        GoRoute(path: '/', builder: (_, _) => const Text('splash')),
        GoRoute(
          path: '/map',
          builder: (_, _) => const Scaffold(body: Text('map tab')),
        ),
        GoRoute(
          path: IncomingSosScreen.routePath,
          builder: buildIncomingSosRoute,
        ),
      ],
    );
    presenter = IncomingSosPresenter(
      bus: bus,
      router: () => router,
      notificationResponses: responses.stream,
      launchDetails: () async => null,
      cancelNotification: (key) async => cancelled.add(key),
    )..attach(initialState: AppLifecycleState.resumed);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          incomingSosBusProvider.overrideWithValue(bus),
          sosAlarmProvider.overrideWithValue(alarm),
          sosNotificationCancellerProvider.overrideWithValue(
            (key) async => cancelled.add(key),
          ),
          incomingSosLastPositionProvider.overrideWithValue(() async => null),
          incomingSosDirectionsProvider.overrideWithValue(
            (context, lat, lon) async => directions.add((lat, lon)),
          ),
          incomingSosResponderProvider.overrideWithValue(
            IncomingSosResponder(
              sender: () => ({required sosId, required lat, required lon}) async {
                responded.add(sosId);
                if (_respondResult == IncomingSosRespondResult.failed) {
                  throw StateError('offline');
                }
              },
              isOnline: () => true,
              position: () async => (lat: 45.47, lon: 25.58),
            ),
          ),
        ],
        child: MaterialApp.router(
          routerConfig: router,
          locale: const Locale('ro'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tearDown(WidgetTester tester) async {
    presenter.dispose();
    await responses.close();
    await tester.pumpWidget(const SizedBox());
  }
}

void main() {
  testWidgets('an SOS on the bus opens the page from the map tab', (tester) async {
    final h = _Harness();
    await h.pump(tester);
    expect(find.text('map tab'), findsOneWidget);

    h.bus.add(_ana);
    await tester.pumpAndSettle();

    expect(find.byType(IncomingSosScreen), findsOneWidget);
    expect(find.text('Ana are nevoie de ajutor'), findsOneWidget);
    expect(find.text('M-am accidentat'), findsOneWidget);
    expect(find.text('„glezna”'), findsOneWidget);
    expect(find.text('La 1,3 km de tine'), findsOneWidget);
    expect(find.text('45,4840 · 25,5913'), findsOneWidget);
    expect(h.alarm.calls, containsAllInOrder(<String>['lock:true', 'start']));
    expect(h.cancelled, [_id]);
    await h.tearDown(tester);
  });

  testWidgets('„Am văzut” stops the alarm and closes the page', (tester) async {
    final h = _Harness();
    await h.pump(tester);
    h.bus.add(_ana);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('incoming-sos-seen')));
    await tester.pumpAndSettle();

    expect(find.byType(IncomingSosScreen), findsNothing);
    expect(find.text('map tab'), findsOneWidget);
    expect(h.alarm.calls, containsAll(<String>['stop', 'lock:false']));
    expect(h.bus.current, isNull);
    await h.tearDown(tester);
  });

  testWidgets('the alarm stops by itself after 2 minutes, the page stays', (tester) async {
    final h = _Harness();
    await h.pump(tester);
    h.bus.add(_ana);
    await tester.pumpAndSettle();
    expect(h.alarm.calls.where((c) => c == 'stop'), isEmpty);

    await tester.pump(IncomingSosScreen.alarmMaxDuration);

    expect(h.alarm.calls.where((c) => c == 'stop'), hasLength(1));
    expect(find.byType(IncomingSosScreen), findsOneWidget);
    await h.tearDown(tester);
  });

  testWidgets('no page while the app is in the background, it opens on resume', (tester) async {
    final h = _Harness();
    await h.pump(tester);
    h.presenter.onLifecycle(AppLifecycleState.paused);
    expect(h.bus.presentsInApp, isFalse);

    h.bus.add(_ana);
    await tester.pumpAndSettle();
    expect(find.byType(IncomingSosScreen), findsNothing);

    h.presenter.onLifecycle(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.byType(IncomingSosScreen), findsOneWidget);
    await h.tearDown(tester);
  });

  testWidgets('„Vin” with navigation running hands the action to navigation', (tester) async {
    final h = _Harness();
    await h.pump(tester);
    final requests = <IncomingSosActionRequest>[];
    final sub = h.bus.actions.listen(requests.add);
    h.bus.add(_ana);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('incoming-sos-coming')));
    await tester.pumpAndSettle();

    expect(requests.single.kind, IncomingSosActionKind.coming);
    expect(requests.single.id, _id);
    expect(h.responded, isEmpty);
    expect(find.byType(IncomingSosScreen), findsNothing);
    await sub.cancel();
    await h.tearDown(tester);
  });

  testWidgets('„Vin” without navigation tells the server and closes', (tester) async {
    final h = _Harness();
    await h.pump(tester);
    h.bus.add(_ana);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('incoming-sos-coming')));
    await tester.pumpAndSettle();

    expect(h.responded, ['0123456789abcdef']);
    expect(find.byType(IncomingSosScreen), findsNothing);
    expect(find.text('I-am spus că vii'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await h.tearDown(tester);
  });

  testWidgets('„Vin” that cannot be sent keeps the page with a message', (tester) async {
    final h = _Harness(respondResult: IncomingSosRespondResult.failed);
    await h.pump(tester);
    h.bus.add(_ana);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('incoming-sos-coming')));
    await tester.pumpAndSettle();

    expect(find.byType(IncomingSosScreen), findsOneWidget);
    expect(
      find.text('Nu am putut trimite. Încearcă iar când ai semnal.'),
      findsOneWidget,
    );
    await h.tearDown(tester);
  });

  testWidgets('„Du-mă la el” without navigation opens directions, also offline', (tester) async {
    final h = _Harness();
    await h.pump(tester);
    h.bus.add(_ana);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('incoming-sos-navigate')));
    await tester.pumpAndSettle();

    expect(h.directions, [(45.48395, 25.59129)]);
    expect(h.alarm.calls, contains('unlock'));
    expect(find.byType(IncomingSosScreen), findsNothing);
    await h.tearDown(tester);
  });

  testWidgets('an alert resolved while open stops the alarm and says so', (tester) async {
    final h = _Harness();
    await h.pump(tester);
    h.bus.add(_ana);
    await tester.pumpAndSettle();

    h.bus.resolve(_id);
    await tester.pumpAndSettle();

    expect(find.text('Ana nu mai are nevoie de ajutor'), findsOneWidget);
    expect(find.byKey(const ValueKey('incoming-sos-coming')), findsNothing);
    expect(find.byKey(const ValueKey('incoming-sos-navigate')), findsNothing);
    expect(h.alarm.calls, contains('stop'));
    await h.tearDown(tester);
  });

  testWidgets('notification „Am văzut” dismisses without opening the page', (tester) async {
    final h = _Harness();
    await h.pump(tester);
    h.presenter.handleResponse(
      NotificationResponse(
        notificationResponseType: NotificationResponseType.selectedNotificationAction,
        actionId: 'sos_seen',
        payload: _ana.toPayload(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(IncomingSosScreen), findsNothing);
    expect(h.bus.current, isNull);
    expect(h.cancelled, [_id]);
    await h.tearDown(tester);
  });

  testWidgets('notification „Du-mă la el” opens the page and the directions', (tester) async {
    final h = _Harness();
    await h.pump(tester);
    h.responses.add(
      NotificationResponse(
        notificationResponseType: NotificationResponseType.selectedNotificationAction,
        actionId: 'sos_go',
        payload: _ana.toPayload(),
      ),
    );
    await tester.pumpAndSettle();

    expect(h.directions, [(45.48395, 25.59129)]);
    await h.tearDown(tester);
  });

  testWidgets('a tap on another notification is ignored', (tester) async {
    final h = _Harness();
    await h.pump(tester);
    h.presenter.handleResponse(
      const NotificationResponse(
        notificationResponseType: NotificationResponseType.selectedNotification,
        payload: '{"type":"finished"}',
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(IncomingSosScreen), findsNothing);
    await h.tearDown(tester);
  });

  testWidgets('the page waits for the splash and for a held cold start', (tester) async {
    final h = _Harness();
    await h.pump(tester, initial: '/');
    h.presenter.holdColdStart();
    h.bus.add(_ana);
    await tester.pumpAndSettle();
    expect(find.byType(IncomingSosScreen), findsNothing);

    h.router.go('/map');
    await tester.pumpAndSettle();
    expect(find.byType(IncomingSosScreen), findsNothing);

    h.presenter.releaseColdStart();
    await tester.pumpAndSettle();
    expect(find.byType(IncomingSosScreen), findsOneWidget);
    await h.tearDown(tester);
  });

  group('IncomingSosResponder', () {
    test('fails without a server key, offline or without a fix', () async {
      var sent = 0;
      Future<void> send({required String sosId, required double lat, required double lon}) async => sent++;
      final noKey = IncomingSosResponder(
        sender: () => send,
        isOnline: () => true,
        position: () async => (lat: 45.47, lon: 25.58),
      );
      expect(
        await noKey.respondComing(
          const IncomingSos(id: 'id:ble-x', name: '', lat: 45.4, lon: 25.5, source: IncomingSosSource.ble),
        ),
        IncomingSosRespondResult.failed,
      );
      final offline = IncomingSosResponder(
        sender: () => send,
        isOnline: () => false,
        position: () async => (lat: 45.47, lon: 25.58),
      );
      expect(await offline.respondComing(_ana), IncomingSosRespondResult.failed);
      final noFix = IncomingSosResponder(
        sender: () => send,
        isOnline: () => true,
        position: () async => null,
      );
      expect(await noFix.respondComing(_ana), IncomingSosRespondResult.failed);
      expect(sent, 0);
    });
  });
}
```

Notes for the implementer: `(_, _)` wildcard parameters need Dart ≥ 3.7 (the package uses `sdk: ^3.13.0`, fine). The RO strings asserted come from the main plan's Step 0 (`incoming_sos_title`, `incoming_sos_distance`) and this file's "Additions for Step 0" (`incoming_sos_resolved`, `incoming_sos_coming_sent`, `incoming_sos_coming_failed`); `M-am accidentat` is the existing `sos_reason_injury` (`app_ro.arb:1127`); `45,4840 · 25,5913` is `formatSosCoordPair` with the `ro` decimal comma.

- [ ] **2. Run:** `cd app && flutter test test/routes/incoming_sos_screen_test.dart` → fails to compile: `Target of URI doesn't exist: 'package:wanderer/routes/incoming_sos_screen.dart'`.

- [ ] **3. Implement.** Create `routes/incoming_sos_screen.dart`:

```dart
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:wanderer/actions/open_external_directions.dart';
import 'package:wanderer/components/navigation/rescue_coordinates_and_signal_card.dart'
    show formatSosCoordPair;
import 'package:wanderer/components/navigation/sos_banner_and_dialog.dart'
    show sosReasonLabel;
import 'package:wanderer/i18n/app_localizations.dart';
import 'package:wanderer/models/live/trail_live_models.dart';
import 'package:wanderer/provider/online_status_provider.dart';
import 'package:wanderer/services/nav_alert_notification_service.dart';
import 'package:wanderer/services/sos/incoming_sos_bus.dart';
import 'package:wanderer/services/trail_live_service.dart';

typedef SosDirectionsOpener =
    Future<void> Function(BuildContext context, double lat, double lon);

final incomingSosDirectionsProvider = Provider<SosDirectionsOpener>(
  (ref) =>
      (context, lat, lon) => openExternalDirections(context, lat, lon),
);

final incomingSosLastPositionProvider =
    Provider<Future<DevicePosition?> Function()>(
      (ref) => lastKnownDevicePosition,
    );

final sosNotificationCancellerProvider =
    Provider<Future<void> Function(String key)>(
      (ref) => SosLocalNotificationHelper().cancelForKey,
    );

enum IncomingSosRespondResult { sent, failed }

typedef SosRespondSender =
    Future<void> Function({
      required String sosId,
      required double lat,
      required double lon,
    });

/// „Vin” when no navigation runs: tells the server directly.
class IncomingSosResponder {
  const IncomingSosResponder({
    required this.sender,
    required this.isOnline,
    required this.position,
  });

  final SosRespondSender? Function() sender;
  final bool Function() isOnline;
  final Future<DevicePosition?> Function() position;

  Future<IncomingSosRespondResult> respondComing(IncomingSos sos) async {
    final key = sos.respondKey;
    final send = sender();
    if (key == null || send == null || !isOnline()) {
      return IncomingSosRespondResult.failed;
    }
    final pos = await position();
    if (pos == null) return IncomingSosRespondResult.failed;
    try {
      await send(sosId: key, lat: pos.lat, lon: pos.lon);
      return IncomingSosRespondResult.sent;
    } catch (e) {
      debugPrint('IncomingSosResponder: respond failed — $e');
      return IncomingSosRespondResult.failed;
    }
  }
}

final incomingSosResponderProvider = Provider<IncomingSosResponder>((ref) {
  final position = ref.watch(incomingSosLastPositionProvider);
  return IncomingSosResponder(
    sender: () {
      final service = ref.read(trailLiveServiceProvider);
      if (service == null || !service.isConfigured) return null;
      return ({required sosId, required lat, required lon}) async {
        await service.respondToSos(
          sosId: sosId,
          status: 'coming',
          lat: lat,
          lon: lon,
        );
      };
    },
    isOnline: () => ref.read(onlineStatusProvider),
    position: position,
  );
});

/// [GoRoute.builder] for [IncomingSosScreen.routePath].
Widget buildIncomingSosRoute(BuildContext context, GoRouterState state) =>
    IncomingSosScreen(
      sosId: state.uri.queryParameters['id'] ?? '',
      autoNavigate: state.uri.queryParameters['go'] == '1',
    );

/// Someone near you sent an SOS: a red page that rings until you act.
class IncomingSosScreen extends ConsumerStatefulWidget {
  const IncomingSosScreen({
    super.key,
    required this.sosId,
    this.autoNavigate = false,
  });

  static const String routePath = '/sos/incoming';
  static const Duration alarmMaxDuration = Duration(minutes: 2);

  static String location(String id, {bool navigate = false}) => Uri(
    path: routePath,
    queryParameters: <String, String>{'id': id, if (navigate) 'go': '1'},
  ).toString();

  final String sosId;
  final bool autoNavigate;

  @override
  ConsumerState<IncomingSosScreen> createState() => _IncomingSosScreenState();
}

class _IncomingSosScreenState extends ConsumerState<IncomingSosScreen> {
  static const Color _red = Color(0xFFB91C1C);
  static const Color _darkRed = Color(0xFF7F1D1D);

  late final IncomingSosBus _bus;
  late final SosAlarm _alarm;
  IncomingSos? _sos;
  Timer? _alarmTimer;
  bool _alarmOn = false;
  bool _resolved = false;
  bool _busy = false;
  bool _closed = false;
  String? _status;
  double? _liveDistanceM;

  @override
  void initState() {
    super.initState();
    _bus = ref.read(incomingSosBusProvider);
    _alarm = ref.read(sosAlarmProvider);
    _sos = _bus.byId(widget.sosId);
    _resolved = _bus.isResolved(widget.sosId);
    _bus.addListener(_onBusChanged);
    unawaited(_alarm.setLockScreen(true));
    unawaited(ref.read(sosNotificationCancellerProvider)(widget.sosId));
    if (_sos != null && !_resolved) _startAlarm();
    unawaited(_loadMyDistance());
    if (widget.autoNavigate && _sos != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_onNavigate());
      });
    }
  }

  void _startAlarm() {
    _alarmOn = true;
    unawaited(_alarm.start());
    _alarmTimer = Timer(IncomingSosScreen.alarmMaxDuration, _stopAlarm);
  }

  void _stopAlarm() {
    _alarmTimer?.cancel();
    _alarmTimer = null;
    if (!_alarmOn) return;
    _alarmOn = false;
    unawaited(_alarm.stop());
  }

  Future<void> _loadMyDistance() async {
    final sos = _sos;
    if (sos == null) return;
    final pos = await ref.read(incomingSosLastPositionProvider)();
    if (!mounted || pos == null) return;
    final d = sosDistanceMeters(pos.lat, pos.lon, sos.lat, sos.lon);
    if (d != null) setState(() => _liveDistanceM = d);
  }

  void _onBusChanged() {
    if (!mounted || _resolved) return;
    if (_bus.isResolved(widget.sosId)) {
      _stopAlarm();
      setState(() => _resolved = true);
    }
  }

  @override
  void dispose() {
    _bus.removeListener(_onBusChanged);
    _stopAlarm();
    unawaited(_alarm.setLockScreen(false));
    super.dispose();
  }

  void _close() {
    if (_closed) return;
    _closed = true;
    _stopAlarm();
    _bus.dismiss(widget.sosId);
    final nav = Navigator.of(context);
    if (nav.canPop()) nav.pop();
  }

  Future<void> _onComing() async {
    final sos = _sos;
    if (sos == null || _busy) return;
    _stopAlarm();
    if (_bus.hasNavigationResponder) {
      _bus.requestAction(sos.id, IncomingSosActionKind.coming);
      _close();
      return;
    }
    final l10n = AppLocalizations.of(context)!;
    final messenger = ScaffoldMessenger.maybeOf(context);
    setState(() {
      _busy = true;
      _status = null;
    });
    final result = await ref
        .read(incomingSosResponderProvider)
        .respondComing(sos);
    if (!mounted) return;
    if (result == IncomingSosRespondResult.sent) {
      messenger?.showSnackBar(
        SnackBar(content: Text(l10n.incoming_sos_coming_sent)),
      );
      _close();
      return;
    }
    setState(() {
      _busy = false;
      _status = l10n.incoming_sos_coming_failed;
    });
  }

  Future<void> _onNavigate() async {
    final sos = _sos;
    if (sos == null || _busy) return;
    _stopAlarm();
    unawaited(_alarm.requestDismissKeyguard());
    if (_bus.hasNavigationResponder) {
      _bus.requestAction(sos.id, IncomingSosActionKind.navigate);
      _close();
      return;
    }
    setState(() => _busy = true);
    await ref.read(incomingSosDirectionsProvider)(context, sos.lat, sos.lon);
    if (!mounted) return;
    _close();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final sos = _sos;
    final rawName = sos?.name.trim() ?? '';
    final name = rawName.isEmpty ? l10n.incoming_sos_someone : rawName;
    final distance = _liveDistanceM ?? sos?.distanceM;
    final reason = sos?.reason;
    final reasonText = reason == null
        ? null
        : sosReasonLabel(l10n, SosReason.fromApi(reason));
    final message = sos?.message;
    final white = theme.textTheme;

    return PopScope(
      canPop: true,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) return;
        _stopAlarm();
        _bus.dismiss(widget.sosId);
      },
      child: Scaffold(
        backgroundColor: _red,
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) => SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: (constraints.maxHeight - 36).clamp(
                    0.0,
                    double.infinity,
                  ),
                ),
                child: IntrinsicHeight(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Icon(Icons.sos, size: 80, color: Colors.white),
                      const SizedBox(height: 12),
                      Text(
                        l10n.incoming_sos_title(name),
                        key: const ValueKey('incoming-sos-title'),
                        textAlign: TextAlign.center,
                        style: white.headlineMedium?.copyWith(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      if (reasonText != null) ...[
                        const SizedBox(height: 8),
                        Text(
                          reasonText,
                          textAlign: TextAlign.center,
                          style: white.titleLarge?.copyWith(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                      if (message != null) ...[
                        const SizedBox(height: 8),
                        Text(
                          '„$message”',
                          textAlign: TextAlign.center,
                          style: white.titleMedium?.copyWith(
                            color: Colors.white,
                            fontStyle: FontStyle.italic,
                          ),
                        ),
                      ],
                      if (distance != null) ...[
                        const SizedBox(height: 12),
                        Text(
                          l10n.incoming_sos_distance(
                            formatSosDistance(distance, l10n.localeName),
                          ),
                          key: const ValueKey('incoming-sos-distance'),
                          textAlign: TextAlign.center,
                          style: white.titleMedium?.copyWith(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                      if (_resolved) ...[
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            l10n.incoming_sos_resolved(name),
                            key: const ValueKey('incoming-sos-resolved'),
                            textAlign: TextAlign.center,
                            style: white.titleMedium?.copyWith(
                              color: _red,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                      if (sos != null) ...[
                        const SizedBox(height: 16),
                        _CoordsRow(sos: sos, l10n: l10n),
                      ],
                      const Spacer(),
                      if (_status != null)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: Text(
                            _status!,
                            key: const ValueKey('incoming-sos-status'),
                            textAlign: TextAlign.center,
                            style: white.titleMedium?.copyWith(
                              color: Colors.white,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      if (sos != null && !_resolved) ...[
                        _BigButton(
                          buttonKey: const ValueKey('incoming-sos-navigate'),
                          label: l10n.incoming_sos_navigate,
                          icon: Icons.directions_walk,
                          background: Colors.white,
                          foreground: _red,
                          onPressed: _busy ? null : _onNavigate,
                        ),
                        const SizedBox(height: 12),
                        _BigButton(
                          buttonKey: const ValueKey('incoming-sos-coming'),
                          label: l10n.incoming_sos_coming,
                          icon: Icons.directions_run,
                          background: _darkRed,
                          foreground: Colors.white,
                          onPressed: _busy ? null : _onComing,
                        ),
                        const SizedBox(height: 12),
                      ],
                      _BigButton(
                        buttonKey: const ValueKey('incoming-sos-seen'),
                        label: l10n.incoming_sos_seen,
                        icon: Icons.check,
                        background: Colors.transparent,
                        foreground: Colors.white,
                        outlined: true,
                        onPressed: _close,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _BigButton extends StatelessWidget {
  const _BigButton({
    required this.buttonKey,
    required this.label,
    required this.icon,
    required this.background,
    required this.foreground,
    required this.onPressed,
    this.outlined = false,
  });

  final Key buttonKey;
  final String label;
  final IconData icon;
  final Color background;
  final Color foreground;
  final VoidCallback? onPressed;
  final bool outlined;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 64,
      child: FilledButton.icon(
        key: buttonKey,
        style: FilledButton.styleFrom(
          backgroundColor: background,
          foregroundColor: foreground,
          disabledBackgroundColor: background.withValues(alpha: 0.6),
          disabledForegroundColor: foreground.withValues(alpha: 0.7),
          side: outlined
              ? const BorderSide(color: Colors.white, width: 2)
              : null,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          textStyle: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
        ),
        onPressed: onPressed,
        icon: Icon(icon, size: 28),
        label: Text(label),
      ),
    );
  }
}

class _CoordsRow extends StatelessWidget {
  const _CoordsRow({required this.sos, required this.l10n});

  final IncomingSos sos;
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                formatSosCoordPair(sos.lat, sos.lon, localeName: l10n.localeName),
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
          IconButton(
            key: const ValueKey('incoming-sos-copy'),
            tooltip: l10n.sos_copy_coords,
            iconSize: 28,
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            onPressed: () async {
              await Clipboard.setData(
                ClipboardData(
                  text:
                      '${sos.lat.toStringAsFixed(5)}, ${sos.lon.toStringAsFixed(5)}',
                ),
              );
              if (!context.mounted) return;
              ScaffoldMessenger.maybeOf(context)
                ?..hideCurrentSnackBar()
                ..showSnackBar(
                  SnackBar(
                    content: Text(l10n.sos_copied),
                    duration: const Duration(seconds: 2),
                  ),
                );
            },
            icon: const Icon(Icons.copy_rounded, color: Colors.white),
          ),
        ],
      ),
    );
  }
}

/// Puts the SOS page on screen: from the bus while the app is in front, on
/// resume, and from notification taps / actions / a cold start.
class IncomingSosPresenter {
  IncomingSosPresenter({
    required IncomingSosBus bus,
    required GoRouter Function() router,
    Stream<NotificationResponse>? notificationResponses,
    Future<NotificationAppLaunchDetails?> Function()? launchDetails,
    Future<void> Function(String key)? cancelNotification,
    Duration coldStartHoldTimeout = const Duration(seconds: 20),
  }) : _bus = bus,
       _router = router,
       _responses =
           notificationResponses ?? NavAlertNotificationService.sosResponses,
       _launchDetails =
           launchDetails ??
           FlutterLocalNotificationsPlugin().getNotificationAppLaunchDetails,
       _cancel = cancelNotification ?? SosLocalNotificationHelper().cancelForKey,
       _holdTimeout = coldStartHoldTimeout;

  final IncomingSosBus _bus;
  final GoRouter Function() _router;
  final Stream<NotificationResponse> _responses;
  final Future<NotificationAppLaunchDetails?> Function() _launchDetails;
  final Future<void> Function(String key) _cancel;
  final Duration _holdTimeout;

  final Set<String> _showing = <String>{};
  final Map<String, bool> _pending = <String, bool>{};
  StreamSubscription<IncomingSos>? _eventSub;
  StreamSubscription<NotificationResponse>? _responseSub;
  VoidCallback? _splashWaiter;
  GoRouter? _waiterRouter;
  bool _held = false;
  Timer? _holdTimer;

  void attach({AppLifecycleState? initialState}) {
    _bus.presentsInApp =
        initialState == null || initialState == AppLifecycleState.resumed;
    _eventSub = _bus.events.listen((sos) {
      if (_bus.presentsInApp) present(sos);
    });
    _responseSub = _responses.listen(handleResponse);
    unawaited(_checkLaunch());
  }

  Future<void> _checkLaunch() async {
    try {
      final details = await _launchDetails();
      final response = details?.notificationResponse;
      if (details?.didNotificationLaunchApp == true && response != null) {
        handleResponse(response);
      }
    } catch (e) {
      debugPrint('IncomingSosPresenter: launch details failed — $e');
    }
  }

  void onLifecycle(AppLifecycleState state) {
    _bus.presentsInApp = state == AppLifecycleState.resumed;
    if (state == AppLifecycleState.resumed) {
      final current = _bus.current;
      if (current != null) present(current);
    }
  }

  void handleResponse(NotificationResponse response) {
    final sos = IncomingSos.tryParsePayload(response.payload);
    if (sos == null) return;
    _bus.restore(sos);
    if (response.actionId == SosLocalNotificationHelper.seenActionId) {
      _bus.dismiss(sos.id);
      unawaited(_cancel(sos.id));
      return;
    }
    present(
      sos,
      navigate: response.actionId == SosLocalNotificationHelper.goActionId,
    );
  }

  /// Holds every push until [releaseColdStart] (or the timeout): a saved
  /// hike is being reopened and must not land on top of the SOS page.
  void holdColdStart() {
    _held = true;
    _holdTimer?.cancel();
    _holdTimer = Timer(_holdTimeout, releaseColdStart);
  }

  void releaseColdStart() {
    _holdTimer?.cancel();
    _holdTimer = null;
    if (!_held) return;
    _held = false;
    _flushPending();
  }

  void present(IncomingSos sos, {bool navigate = false}) {
    if (_showing.contains(sos.id)) return;
    final router = _router();
    if (_held || _isOnSplash(router)) {
      _pending[sos.id] = (_pending[sos.id] ?? false) || navigate;
      if (!_held) _waitForSplash(router);
      return;
    }
    _showing.add(sos.id);
    unawaited(
      router
          .push<void>(IncomingSosScreen.location(sos.id, navigate: navigate))
          .whenComplete(() => _showing.remove(sos.id)),
    );
  }

  bool _isOnSplash(GoRouter router) {
    final path = router.routerDelegate.currentConfiguration.uri.path;
    return path.isEmpty || path == '/';
  }

  void _waitForSplash(GoRouter router) {
    if (_splashWaiter != null) return;
    void check() {
      if (_isOnSplash(router)) return;
      _detachSplashWaiter();
      WidgetsBinding.instance.addPostFrameCallback((_) => _flushPending());
    }

    _splashWaiter = check;
    _waiterRouter = router;
    router.routerDelegate.addListener(check);
  }

  void _detachSplashWaiter() {
    final waiter = _splashWaiter;
    if (waiter != null) _waiterRouter?.routerDelegate.removeListener(waiter);
    _splashWaiter = null;
    _waiterRouter = null;
  }

  void _flushPending() {
    final pending = Map<String, bool>.of(_pending);
    _pending.clear();
    for (final entry in pending.entries) {
      final sos = _bus.byId(entry.key);
      if (sos != null) present(sos, navigate: entry.value);
    }
  }

  void dispose() {
    _holdTimer?.cancel();
    _detachSplashWaiter();
    unawaited(_eventSub?.cancel());
    unawaited(_responseSub?.cancel());
    _bus.presentsInApp = false;
  }
}
```

  Note: `_flushPending` after `releaseColdStart` while still on the splash re-queues the alert and attaches the splash waiter (via `present`), so both conditions are honoured in either order.

  Edit `provider/router_provider.dart`: add `import 'package:wanderer/routes/incoming_sos_screen.dart';` with the other `routes/` imports, and after the `UpdateRequiredScreen` route (`:352-355`) add:

```dart
        // Someone near you sent an SOS (Wave F D2). Top level, on the root
        // navigator, so it covers navigation and every tab. No redirect rule
        // is needed: guests and pending consents already pass every path
        // except `/`.
        GoRoute(
          path: IncomingSosScreen.routePath,
          builder: buildIncomingSosRoute,
        ),
```

  Edit `lib/main.dart` (import `routes/incoming_sos_screen.dart`; `services/sos/incoming_sos_bus.dart` is imported in D1):
  1. Field in `_MainAppState`: `late final IncomingSosPresenter _sosPresenter;`
  2. In `initState`, right after the D1 line `ref.read(incomingSosBleBridgeProvider);`:

```dart
    _sosPresenter = IncomingSosPresenter(
      bus: ref.read(incomingSosBusProvider),
      router: () => ref.read(routerProvider),
    );
    // A saved hike is reopened after the splash: the SOS page waits for it,
    // so navigation never opens on top of the page.
    if (active_nav.read(store) != null) _sosPresenter.holdColdStart();
    _sosPresenter.attach(
      initialState: WidgetsBinding.instance.lifecycleState,
    );
```

     (`store` is the local already declared at `main.dart:469`; move these lines below it if the D1 line ended up above it.)
  3. `didChangeAppLifecycleState`: first statement of the method: `_sosPresenter.onLifecycle(state);`
  4. `dispose`: before `super.dispose();` add `_sosPresenter.dispose();`
  5. Add `_sosPresenter.releaseColdStart();` at each place where the resume ends: (a) in `_maybeResume` before each of the two `return;` that follow `active_nav.clear(store);` (`:667-672`, `:681-689`); (b) in `_resumeWhenRouterSettled.attempt`, before `if (authRoutes.contains(location)) return;` turn it into `if (authRoutes.contains(location)) { _sosPresenter.releaseColdStart(); return; }`; (c) in `_maybeResumeNavigation` and `_maybeResumeRecording`, before `if (ctx == null || !ctx.mounted) return;` make it `{ _sosPresenter.releaseColdStart(); return; }`, and as the last statement of each declined `else { … }` branch; (d) as the last statement of `_pushNavigationResume` and `_pushRecordingResume` (after the `push`).

- [ ] **4. Run:** `cd app && flutter test test/routes/incoming_sos_screen_test.dart` → all 14 tests pass.

- [ ] **5. Analyze:** `cd app && flutter analyze lib/routes/incoming_sos_screen.dart lib/provider/router_provider.dart lib/main.dart test/routes/incoming_sos_screen_test.dart` → `No issues found!` (`router_provider.g.dart` is unaffected: the route list is not generated code.)

**Must NOT change:** the redirect function, other routes, `openLocationFromOutside`, the resume dialogs' behaviour (only the release calls are added).

**References:** `go_router` `GoRouter.push` returns a `Future` completed on pop (`go_router/lib/src/router.dart:459`); `flutter_local_notifications_platform_interface-8.0.0/lib/src/types.dart:88-131` (`NotificationResponse`, `NotificationAppLaunchDetails`); `main.dart:756-800` (why pushes wait for the splash).

---

## Task D3: call-like notification

**Files:**
- Modify `services/trail_live_service.dart`: `SosLocalNotificationHelper` (`:69-145`, whole class) + new top-level `buildSosAlarmNotificationDetails`, imports.
- Modify `services/local_notifications_bootstrap.dart`: `_initialize` (iOS category, legacy channel delete) + new top-level constants and `buildSosIncomingCategory`.
- Modify `services/nav_alert_notification_service.dart`: `handleNotificationResponse` (`:48-55`) + a static `sosResponses` stream (response routing only).
- Modify `actions/request_start_permissions.dart`: one optional step in `runStartPermissions` + its default in `requestStartPermissions`.
- Test: create `app/test/services/trail_live_service_sos_notify_test.dart`.

**Interfaces:**
- Consumes: `IncomingSos`, `sosNotificationId`, `formatSosDistance`, `MethodChannelSosAlarm` (D1); `sosReasonLabel`; `lookupAppLocalizations` (`i18n/app_localizations.dart:5844`).
- Produces (used by D2):

```dart
// local_notifications_bootstrap.dart
const String sosNotificationGoActionId = 'sos_go';
const String sosNotificationSeenActionId = 'sos_seen';
const String sosNotificationCategoryId = 'sos_incoming';
DarwinNotificationCategory buildSosIncomingCategory(AppLocalizations l10n);

// trail_live_service.dart
NotificationDetails buildSosAlarmNotificationDetails(AppLocalizations l10n, {bool quiet = false});
class SosLocalNotificationHelper {
  SosLocalNotificationHelper({FlutterLocalNotificationsPlugin? plugin,
      Future<bool> Function()? ensureInitializedOverride, bool? isAndroidOverride,
      Duration quietAfter = const Duration(minutes: 2)});
  static const String alarmChannelId = 'sos_alarm_v2';
  static const String legacyChannelId = 'sos_emergency_alerts';
  static const String goActionId = sosNotificationGoActionId;
  static const String seenActionId = sosNotificationSeenActionId;
  Future<void> showNearbySosNotification({required SosAlertModel sos, double? distanceMeters, bool isRo = true}); // unchanged signature
  Future<void> cancelForKey(String key);
}

// nav_alert_notification_service.dart
static Stream<NotificationResponse> get sosResponses;

// request_start_permissions.dart — two new optional runStartPermissions params
Future<bool> Function()? fullScreenIntentAllowed,
Future<void> Function()? askFullScreenIntent,
```

**Current code:** the helper is quoted in the Codebase primer area above (`trail_live_service.dart:69-145`: channel `sos_emergency_alerts`, `Importance.max`, `Priority.high`, default sound, `0x5050000 + (sos.id.hashCode.abs() & 0xFFFF)` id, hard-coded RO/EN strings). `local_notifications_bootstrap.dart:69-106` (`_initialize`):

```dart
  _initCount++;
  const androidSettings = AndroidInitializationSettings('@mipmap/ic_launcher');
  const iosSettings = DarwinInitializationSettings(
    requestAlertPermission: true,
    requestBadgePermission: false,
    requestSoundPermission: localNotificationsRequestsSoundPermission,
  );
  const settings = InitializationSettings(
    android: androidSettings,
    iOS: iosSettings,
  );
  if (initializeOverride != null) {
    await initializeOverride(settings);
  } else {
    await plugin.initialize(
      settings,
      // Off-trail "Da, sunt bine" / "Am nevoie de ajutor" buttons.
      onDidReceiveNotificationResponse:
          NavAlertNotificationService.handleNotificationResponse,
    );
  }

  final isAndroid = isAndroidOverride ?? (!kIsWeb && Platform.isAndroid);
  if (isAndroid) {
    await plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.requestNotificationsPermission();
  }
```

`nav_alert_notification_service.dart:39-55`:

```dart
  static final StreamController<OffTrailNotificationAction> _actionController =
      StreamController<OffTrailNotificationAction>.broadcast();
  ...
  static void handleNotificationResponse(NotificationResponse response) {
    switch (response.actionId) {
      case offTrailOkActionId:
        _actionController.add(OffTrailNotificationAction.ok);
      case offTrailHelpActionId:
        _actionController.add(OffTrailNotificationAction.help);
    }
  }
```

**Verified plugin API (flutter_local_notifications 18.0.1, `~/.ext-sdk/pub-cache/hosted/pub.dev/flutter_local_notifications-18.0.1/`):** `AndroidNotificationDetails` fields `channelId` (`android/notification_details.dart:160`), `priority` (:180), `silent` (:245), `visibility` (:324), `category` (:331), `fullScreenIntent` (:343), `additionalFlags: Int32List?` (:357), `actions` (:364), `audioAttributesUsage` (:410); `RawResourceAndroidNotificationSound(String)` with `sound` getter (`android/notification_sound.dart:4,13`); `DarwinNotificationDetails.presentSound` (:54), `.sound` (:98), `.categoryIdentifier` (:134), `.interruptionLevel` (:141); `DarwinNotificationCategory.identifier/actions/options` (`darwin/notification_category.dart:19-25`); `DarwinNotificationAction.identifier/title/options` (`darwin/notification_action.dart:67-75`); `DarwinInitializationSettings.notificationCategories` (`darwin/initialization_settings.dart:18,138`); `AndroidFlutterLocalNotificationsPlugin.requestFullScreenIntentPermission()` and `deleteNotificationChannel(String)`; there is **no** "can use full-screen intent" query in the plugin (Correction 1), so D1's `SosAlarm.canUseFullScreenIntent()` (native, D4) is used. The channel's `AudioAttributes` usage is set when the plugin creates the channel (`FlutterLocalNotificationsPlugin.java:1192-1231`), so it is fixed at creation: the new channel id `sos_alarm_v2` is required (an existing channel's sound/usage can never change on Android 8+).

**Constants**

| Name | Value | Why |
|---|---|---|
| `alarmChannelId` | `sos_alarm_v2` | a new channel is the only way to get alarm audio usage + our sound; `_v2` because the old id exists on installed phones |
| `legacyChannelId` | `sos_emergency_alerts` | deleted once at init so the user does not see two SOS channels in settings |
| `FLAG_INSISTENT` | `4` (`Notification.FLAG_INSISTENT`) | the sound repeats until the notification is answered — the "call" behaviour |
| `quietAfter` | 2 min | same as the in-app alarm limit; after it the notification is re-posted without sound, full-screen and insistent flag (Correction 8) |
| vibration | `[0, 1000, 500, 1000, 500, 1000]` | long pulses, unlike the short chat-like default |
| iOS sound | `sos_alarm.caf` (28 s) | a notification sound cannot loop; 30 s is Apple's maximum |
| `interruptionLevel` | `timeSensitive` | breaks through Focus when the user allowed time-sensitive alerts; critical alerts need an Apple entitlement we do not have (Open question 4) |
| iOS/Android actions | `sos_go` „Du-mă la el”, `sos_seen` „Am văzut”, both **foreground** | a background action starts a second Flutter engine (`ActionBroadcastReceiver.java:44-98`, iOS `FlutterLocalNotificationsPlugin.m:980-998`) where our bus and router do not exist |
| FSI asked flag | file `wanderer_sos_fullscreen_asked.txt` in app support dir | ask at most once per install, same style as `wanderer_sos_notified.json` |

**Edge cases**
- Title/body text comes from `lookupAppLocalizations(Locale(isRo ? 'ro' : 'en'))`: the helper has no `BuildContext`; `isRo` is what every caller already passes. No `isRo ? … : …` string literals remain.
- The notification id is `sosNotificationId(sos.dedupeKey)`: the same alert from BLE and later from the server replaces one notification instead of adding a second (the old `hashCode` id differed per run and per source).
- `cancelForKey` cancels both the quiet-repost timer and the notification. Timers live in a `static` map so a helper created elsewhere (the page's canceller) stops the timer the service's helper started.
- The quiet repost happens only on Android (iOS cannot repeat a sound anyway) and only if the notification was not cancelled meanwhile.
- The notification is skipped while the page is presented in-app (D1 `presentsInApp`), so foreground never rings twice.
- iOS categories must be registered at `initialize` time, before the first notification: they go into `DarwinInitializationSettings(notificationCategories:)` in the shared bootstrap.
- Full-screen intent on Android 14+: if `canUseFullScreenIntent()` is false, the start sequence asks once with our own dialog, then `requestFullScreenIntentPermission()` opens the system screen. The dialog appears only on Android, only when not allowed, only once per install. Declining is fine: the notification still rings as a heads-up.

### Steps

- [ ] **1. Failing test.** Create `app/test/services/trail_live_service_sos_notify_test.dart`:

```dart
import 'dart:async';
import 'dart:ui' show Locale;

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:wanderer/actions/request_start_permissions.dart';
import 'package:wanderer/i18n/app_localizations.dart';
import 'package:wanderer/models/live/trail_live_models.dart';
import 'package:wanderer/services/local_notifications_bootstrap.dart';
import 'package:wanderer/services/nav_alert_notification_service.dart';
import 'package:wanderer/services/sos/incoming_sos_bus.dart';
import 'package:wanderer/services/trail_live_service.dart';

class _Call {
  _Call.show(this.id, this.title, this.body, this.details, this.payload)
    : cancel = false;
  _Call.cancel(this.id)
    : cancel = true,
      title = null,
      body = null,
      details = null,
      payload = null;

  final bool cancel;
  final int id;
  final String? title;
  final String? body;
  final NotificationDetails? details;
  final String? payload;
}

class _FakePlugin extends Fake implements FlutterLocalNotificationsPlugin {
  final List<_Call> calls = <_Call>[];

  @override
  Future<void> show(
    int id,
    String? title,
    String? body,
    NotificationDetails? notificationDetails, {
    String? payload,
  }) async {
    calls.add(_Call.show(id, title, body, notificationDetails, payload));
  }

  @override
  Future<void> cancel(int id, {String? tag}) async {
    calls.add(_Call.cancel(id));
  }
}

const _cid = '0123456789abcdef';

SosAlertModel _alert() => SosAlertModel(
  id: 'srv1',
  clientSosId: _cid,
  trailId: 'trail1',
  requesterName: 'Ana',
  reason: SosReason.injury,
  message: 'glezna',
  lat: 45.48395,
  lon: 25.59129,
  createdAt: DateTime.utc(2026, 11, 21, 10),
  status: 'active',
);

final _ro = lookupAppLocalizations(const Locale('ro'));

SosLocalNotificationHelper _helper(
  _FakePlugin plugin, {
  bool android = true,
  Duration quietAfter = const Duration(milliseconds: 20),
}) => SosLocalNotificationHelper(
  plugin: plugin,
  ensureInitializedOverride: () async => true,
  isAndroidOverride: android,
  quietAfter: quietAfter,
);

void main() {
  group('buildSosAlarmNotificationDetails', () {
    test('rings like a call', () {
      final d = buildSosAlarmNotificationDetails(_ro);
      final a = d.android!;
      expect(a.channelId, 'sos_alarm_v2');
      expect(a.importance, Importance.max);
      expect(a.priority, Priority.max);
      expect(a.category, AndroidNotificationCategory.alarm);
      expect(a.visibility, NotificationVisibility.public);
      expect(a.fullScreenIntent, isTrue);
      expect(a.audioAttributesUsage, AudioAttributesUsage.alarm);
      expect(a.additionalFlags, [4]);
      expect(a.silent, isFalse);
      expect((a.sound! as RawResourceAndroidNotificationSound).sound, 'sos_alarm');
      expect(a.actions!.map((x) => x.id), ['sos_go', 'sos_seen']);
      expect(a.actions!.map((x) => x.title), ['Du-mă la el', 'Am văzut']);
      expect(a.actions!.every((x) => x.showsUserInterface), isTrue);
      expect(a.channelName, 'SOS de la alți drumeți');
      final i = d.iOS!;
      expect(i.interruptionLevel, InterruptionLevel.timeSensitive);
      expect(i.sound, 'sos_alarm.caf');
      expect(i.presentSound, isTrue);
      expect(i.categoryIdentifier, 'sos_incoming');
    });

    test('the quiet version does not ring or open the screen', () {
      final d = buildSosAlarmNotificationDetails(_ro, quiet: true);
      expect(d.android!.fullScreenIntent, isFalse);
      expect(d.android!.additionalFlags, isNull);
      expect(d.android!.silent, isTrue);
      expect(d.iOS!.presentSound, isFalse);
    });
  });

  group('SosLocalNotificationHelper', () {
    test('posts a plain Romanian alert keyed by the alert', () async {
      final plugin = _FakePlugin();
      final sos = _alert();
      await _helper(plugin).showNearbySosNotification(
        sos: sos,
        distanceMeters: 1250,
      );
      final call = plugin.calls.first;
      expect(call.id, sosNotificationId(sos.dedupeKey));
      expect(call.title, 'Ana are nevoie de ajutor');
      expect(call.body, 'M-am accidentat · 1,3 km · „glezna”');
      final parsed = IncomingSos.tryParsePayload(call.payload)!;
      expect(parsed.id, sos.dedupeKey);
      expect(parsed.distanceM, 1250);
      await SosLocalNotificationHelper().cancelForKey(sos.dedupeKey);
    });

    test('a hiker without a name is "Cineva"', () async {
      final plugin = _FakePlugin();
      final sos = _alert().copyWith(requesterName: '');
      await _helper(plugin).showNearbySosNotification(sos: sos);
      expect(plugin.calls.first.title, 'Cineva are nevoie de ajutor');
      expect(plugin.calls.first.body, 'M-am accidentat · „glezna”');
      await SosLocalNotificationHelper().cancelForKey(sos.dedupeKey);
    });

    test('after quietAfter Android re-posts it without sound', () async {
      final plugin = _FakePlugin();
      final sos = _alert();
      await _helper(plugin).showNearbySosNotification(sos: sos);
      await Future<void>.delayed(const Duration(milliseconds: 60));
      final id = sosNotificationId(sos.dedupeKey);
      expect(plugin.calls.map((c) => c.cancel), [false, true, false]);
      expect(plugin.calls.every((c) => c.id == id), isTrue);
      expect(plugin.calls.last.details!.android!.silent, isTrue);
      expect(plugin.calls.last.details!.android!.fullScreenIntent, isFalse);
    });

    test('cancelForKey stops the re-post, from any helper', () async {
      final plugin = _FakePlugin();
      final sos = _alert();
      await _helper(plugin).showNearbySosNotification(sos: sos);
      await _helper(plugin).cancelForKey(sos.dedupeKey);
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(plugin.calls.map((c) => c.cancel), [false, true]);
    });

    test('iOS never re-posts', () async {
      final plugin = _FakePlugin();
      await _helper(plugin, android: false).showNearbySosNotification(sos: _alert());
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(plugin.calls, hasLength(1));
    });
  });

  group('bootstrap', () {
    setUp(resetLocalNotificationsInitForTest);
    tearDown(resetLocalNotificationsInitForTest);

    test('registers the iOS SOS category with foreground actions', () async {
      InitializationSettings? captured;
      await ensureLocalNotificationsInitialized(
        FlutterLocalNotificationsPlugin(),
        isSupportedPlatformOverride: true,
        isAndroidOverride: false,
        initializeOverride: (s) async {
          captured = s;
          return true;
        },
      );
      final category = captured!.iOS!.notificationCategories.single;
      expect(category.identifier, 'sos_incoming');
      expect(category.actions.map((a) => a.identifier), ['sos_go', 'sos_seen']);
      for (final action in category.actions) {
        expect(action.options, contains(DarwinNotificationActionOption.foreground));
      }
    });

    test('buildSosIncomingCategory uses the given language', () {
      final en = buildSosIncomingCategory(lookupAppLocalizations(const Locale('en')));
      expect(en.actions.map((a) => a.title), ['Go to them', 'Seen']);
    });
  });

  group('notification responses', () {
    test('an SOS payload goes to sosResponses, not to the off-trail stream', () async {
      final sos = <NotificationResponse>[];
      final offTrail = <OffTrailNotificationAction>[];
      final s1 = NavAlertNotificationService.sosResponses.listen(sos.add);
      final s2 = NavAlertNotificationService.offTrailActions.listen(offTrail.add);

      NavAlertNotificationService.handleNotificationResponse(
        NotificationResponse(
          notificationResponseType: NotificationResponseType.selectedNotificationAction,
          actionId: 'sos_go',
          payload: IncomingSos.fromAlert(_alert()).toPayload(),
        ),
      );
      NavAlertNotificationService.handleNotificationResponse(
        const NotificationResponse(
          notificationResponseType: NotificationResponseType.selectedNotificationAction,
          actionId: NavAlertNotificationService.offTrailOkActionId,
        ),
      );
      await Future<void>.delayed(Duration.zero);

      expect(sos.single.actionId, 'sos_go');
      expect(offTrail, [OffTrailNotificationAction.ok]);
      await s1.cancel();
      await s2.cancel();
    });
  });

  group('start permissions', () {
    Future<List<String>> run({required bool fsiAllowed, bool withFsi = true}) async {
      final calls = <String>[];
      await runStartPermissions(
        checkLocation: () async {
          calls.add('loc');
          return LocationPermission.whileInUse;
        },
        notificationsEnabled: () async {
          calls.add('notif?');
          return false;
        },
        requestNotifications: () async => calls.add('notif!'),
        fullScreenIntentAllowed: withFsi
            ? () async {
                calls.add('fsi?');
                return fsiAllowed;
              }
            : null,
        askFullScreenIntent: withFsi ? () async => calls.add('fsi!') : null,
        bluetoothPromptAllowed: () async => true,
        checkBluetooth: () async {
          calls.add('bt?');
          return false;
        },
        requestBluetooth: () async {
          calls.add('bt!');
          return true;
        },
        pollInterval: Duration.zero,
      );
      return calls;
    }

    test('asks for full-screen alerts after notifications, before Bluetooth', () async {
      expect(await run(fsiAllowed: false), ['loc', 'notif?', 'notif!', 'fsi?', 'fsi!', 'bt?', 'bt!']);
    });

    test('does not ask when already allowed or not on Android', () async {
      expect(await run(fsiAllowed: true), ['loc', 'notif?', 'notif!', 'fsi?', 'bt?', 'bt!']);
      expect(await run(fsiAllowed: false, withFsi: false), ['loc', 'notif?', 'notif!', 'bt?', 'bt!']);
    });
  });
}
```

  Verified against the real code: `SosAlertModel`'s constructor (`models/live/trail_live_models.dart:516-543`, only `id`, `lat`, `lon` required; `requesterName`/`message` are non-null `String`s defaulting to `''`), `copyWith` (`:631`), and `NavAlertNotificationService.offTrailOkActionId` (public static const, `:36`).

- [ ] **2. Run:** `cd app && flutter test test/services/trail_live_service_sos_notify_test.dart` → fails to compile: `buildSosAlarmNotificationDetails`, `buildSosIncomingCategory`, `sosResponses` and the new `SosLocalNotificationHelper` / `runStartPermissions` parameters are not defined.

- [ ] **3. Implement.**

  **(a) `services/local_notifications_bootstrap.dart`.** Add imports `import 'dart:ui' show Locale, PlatformDispatcher;` and `import 'package:wanderer/i18n/app_localizations.dart';`. Add after `localNotificationsRequestsSoundPermission`:

```dart
/// Buttons on the "someone needs help" notification (Wave F D3).
const String sosNotificationGoActionId = 'sos_go';
const String sosNotificationSeenActionId = 'sos_seen';

/// iOS category that carries the two SOS buttons.
const String sosNotificationCategoryId = 'sos_incoming';

/// Both buttons open the app: a background action would run in a second
/// Flutter engine, where the SOS page and the bus do not exist.
DarwinNotificationCategory buildSosIncomingCategory(AppLocalizations l10n) =>
    DarwinNotificationCategory(
      sosNotificationCategoryId,
      actions: <DarwinNotificationAction>[
        DarwinNotificationAction.plain(
          sosNotificationGoActionId,
          l10n.incoming_sos_navigate,
          options: <DarwinNotificationActionOption>{
            DarwinNotificationActionOption.foreground,
          },
        ),
        DarwinNotificationAction.plain(
          sosNotificationSeenActionId,
          l10n.incoming_sos_seen,
          options: <DarwinNotificationActionOption>{
            DarwinNotificationActionOption.foreground,
          },
        ),
      ],
    );

/// The phone's language for texts built before the app has a context.
AppLocalizations _deviceL10n() {
  final code = PlatformDispatcher.instance.locale.languageCode;
  return lookupAppLocalizations(Locale(code == 'en' ? 'en' : 'ro'));
}
```

  In `_initialize`, replace the `const iosSettings …` and `const settings …` declarations with:

```dart
  final iosSettings = DarwinInitializationSettings(
    requestAlertPermission: true,
    requestBadgePermission: false,
    requestSoundPermission: localNotificationsRequestsSoundPermission,
    notificationCategories: <DarwinNotificationCategory>[
      buildSosIncomingCategory(_deviceL10n()),
    ],
  );
  final settings = InitializationSettings(
    android: androidSettings,
    iOS: iosSettings,
  );
```

  and inside the existing `if (isAndroid) { … }` block, before `requestNotificationsPermission()`, add:

```dart
    // The old SOS channel (default sound, normal audio usage) is replaced by
    // `sos_alarm_v2`; a channel's sound can never change once created.
    try {
      await plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >()
          ?.deleteNotificationChannel('sos_emergency_alerts');
    } catch (e) {
      debugPrint('local notifications: legacy SOS channel delete failed — $e');
    }
```

  (add `debugPrint` to the `foundation.dart` `show` list). The `onDidReceiveNotificationResponse` line stays as is: SOS routing happens inside `handleNotificationResponse`.

  **(b) `services/nav_alert_notification_service.dart`.** Next to `_actionController` add:

```dart
  static final StreamController<NotificationResponse> _sosController =
      StreamController<NotificationResponse>.broadcast();

  /// Taps and buttons on the incoming-SOS notification; the SOS presenter
  /// (`routes/incoming_sos_screen.dart`) listens.
  static Stream<NotificationResponse> get sosResponses => _sosController.stream;
```

  Replace `handleNotificationResponse` with:

```dart
  static void handleNotificationResponse(NotificationResponse response) {
    final payload = response.payload;
    if (payload != null && payload.contains('"type":"sos"')) {
      _sosController.add(response);
      return;
    }
    switch (response.actionId) {
      case offTrailOkActionId:
        _actionController.add(OffTrailNotificationAction.ok);
      case offTrailHelpActionId:
        _actionController.add(OffTrailNotificationAction.help);
    }
  }
```

  (`jsonEncode` writes `"type":"sos"` with no spaces, `IncomingSos.toPayload`; the presenter parses it fully and ignores anything malformed.)

  **(c) `services/trail_live_service.dart`.** Add imports: `import 'dart:async';`, `import 'dart:typed_data';`, `import 'dart:ui' show Locale;`, `import 'package:wanderer/components/navigation/sos_banner_and_dialog.dart' show sosReasonLabel;`, `import 'package:wanderer/i18n/app_localizations.dart';` (`incoming_sos_bus.dart` is already imported by D1). Replace the whole class `SosLocalNotificationHelper` (`:69-145`) with:

```dart
/// Android `Notification.FLAG_INSISTENT`: the sound repeats until answered.
const int _androidFlagInsistent = 4;

/// The incoming-SOS notification: rings like a call (alarm audio, insistent,
/// full-screen on a locked Android phone, time-sensitive on iOS).
NotificationDetails buildSosAlarmNotificationDetails(
  AppLocalizations l10n, {
  bool quiet = false,
}) {
  final android = AndroidNotificationDetails(
    SosLocalNotificationHelper.alarmChannelId,
    l10n.incoming_sos_channel_name,
    channelDescription: l10n.incoming_sos_channel_description,
    importance: Importance.max,
    priority: Priority.max,
    category: AndroidNotificationCategory.alarm,
    visibility: NotificationVisibility.public,
    fullScreenIntent: !quiet,
    ongoing: !quiet,
    autoCancel: true,
    playSound: true,
    sound: const RawResourceAndroidNotificationSound('sos_alarm'),
    audioAttributesUsage: AudioAttributesUsage.alarm,
    enableVibration: true,
    vibrationPattern: Int64List.fromList(<int>[0, 1000, 500, 1000, 500, 1000]),
    silent: quiet,
    additionalFlags: quiet ? null : Int32List.fromList(<int>[_androidFlagInsistent]),
    actions: <AndroidNotificationAction>[
      AndroidNotificationAction(
        SosLocalNotificationHelper.goActionId,
        l10n.incoming_sos_navigate,
        showsUserInterface: true,
      ),
      AndroidNotificationAction(
        SosLocalNotificationHelper.seenActionId,
        l10n.incoming_sos_seen,
        showsUserInterface: true,
      ),
    ],
  );
  final ios = DarwinNotificationDetails(
    presentAlert: true,
    presentBanner: true,
    presentList: true,
    presentBadge: false,
    presentSound: !quiet,
    sound: 'sos_alarm.caf',
    interruptionLevel: InterruptionLevel.timeSensitive,
    categoryIdentifier: sosNotificationCategoryId,
  );
  return NotificationDetails(android: android, iOS: ios);
}

/// OS notification for a nearby SOS. The full-screen page (D2) is the alert
/// while the app is in front; this covers background and locked phones.
class SosLocalNotificationHelper {
  SosLocalNotificationHelper({
    @visibleForTesting FlutterLocalNotificationsPlugin? plugin,
    @visibleForTesting Future<bool> Function()? ensureInitializedOverride,
    @visibleForTesting bool? isAndroidOverride,
    @visibleForTesting this.quietAfter = const Duration(minutes: 2),
  }) : _plugin = plugin ?? FlutterLocalNotificationsPlugin(),
       _ensureInitializedOverride = ensureInitializedOverride,
       _isAndroid =
           isAndroidOverride ?? (!kIsWeb && defaultTargetPlatform == TargetPlatform.android);

  static const String alarmChannelId = 'sos_alarm_v2';
  static const String legacyChannelId = 'sos_emergency_alerts';
  static const String goActionId = sosNotificationGoActionId;
  static const String seenActionId = sosNotificationSeenActionId;

  /// After this the notification stops ringing but stays in the shade.
  final Duration quietAfter;

  /// Shared by every helper: the page's canceller must stop the timer the
  /// service's helper started.
  static final Map<int, Timer> _quietTimers = <int, Timer>{};

  final FlutterLocalNotificationsPlugin _plugin;
  final Future<bool> Function()? _ensureInitializedOverride;
  final bool _isAndroid;
  bool _initialized = false;

  Future<bool> _ensureInitialized() async {
    if (_initialized) return true;
    final override = _ensureInitializedOverride;
    _initialized = override != null
        ? await override()
        : await ensureLocalNotificationsInitialized(
            _plugin,
            requestSoundPermission: true,
          );
    return _initialized;
  }

  Future<void> showNearbySosNotification({
    required SosAlertModel sos,
    double? distanceMeters,
    bool isRo = true,
  }) async {
    try {
      if (!await _ensureInitialized()) return;
      final l10n = lookupAppLocalizations(Locale(isRo ? 'ro' : 'en'));
      final name = sos.requesterName.trim();
      final title = l10n.incoming_sos_title(
        name.isEmpty ? l10n.incoming_sos_someone : name,
      );
      final message = sos.message.trim();
      final body = <String>[
        sosReasonLabel(l10n, sos.reason),
        if (distanceMeters != null && distanceMeters.isFinite)
          formatSosDistance(distanceMeters, l10n.localeName),
        if (message.isNotEmpty) '„$message”',
      ].join(' · ');
      final payload = IncomingSos.fromAlert(
        sos,
        distanceM: distanceMeters,
      ).toPayload();
      final id = sosNotificationId(sos.dedupeKey);

      await _plugin.show(
        id,
        title,
        body,
        buildSosAlarmNotificationDetails(l10n),
        payload: payload,
      );
      if (!_isAndroid) return;
      _quietTimers.remove(id)?.cancel();
      _quietTimers[id] = Timer(quietAfter, () async {
        _quietTimers.remove(id);
        try {
          await _plugin.cancel(id);
          await _plugin.show(
            id,
            title,
            body,
            buildSosAlarmNotificationDetails(l10n, quiet: true),
            payload: payload,
          );
        } catch (e) {
          debugPrint('SosLocalNotificationHelper: quiet repost failed — $e');
        }
      });
    } catch (e) {
      debugPrint('SosLocalNotificationHelper: notification failed — $e');
    }
  }

  /// Removes the notification of alert [key] (an `IncomingSos.id`).
  Future<void> cancelForKey(String key) async {
    final id = sosNotificationId(key);
    _quietTimers.remove(id)?.cancel();
    try {
      if (!await _ensureInitialized()) return;
      await _plugin.cancel(id);
    } catch (e) {
      debugPrint('SosLocalNotificationHelper: cancel failed — $e');
    }
  }
}
```

  `requesterName`, `message` (non-null `String`) and `reason` (`SosReason`) are the real model fields (`trail_live_models.dart:550-552`). `legacyChannelId` documents the string deleted in the bootstrap (the bootstrap uses the literal to avoid importing this file).

  **(d) `actions/request_start_permissions.dart`.** Add imports `package:flutter/material.dart` (replaces the `foundation.dart` import: material re-exports `debugPrint`, `kIsWeb`, `visibleForTesting`), `package:path_provider/path_provider.dart`, `package:wanderer/i18n/app_localizations.dart`, `package:wanderer/services/sos/incoming_sos_bus.dart`. In `runStartPermissions` add two optional named parameters after `requestNotifications`:

```dart
  Future<bool> Function()? fullScreenIntentAllowed,
  Future<void> Function()? askFullScreenIntent,
```

  and right after the notifications `try { … } catch …` block:

```dart
  // Android 14+: SOS alerts may cover the lock screen only with this
  // permission (Wave F D3). Asked at most once per install.
  if (fullScreenIntentAllowed != null && askFullScreenIntent != null) {
    try {
      if (!await fullScreenIntentAllowed()) await askFullScreenIntent();
    } catch (e) {
      debugPrint('requestStartPermissions: full-screen intent failed: $e');
    }
  }
```

  Add the defaults. New private helpers:

```dart
Future<File?> _fullScreenAskedFile() async {
  try {
    final dir = await getApplicationSupportDirectory();
    return File('${dir.path}/wanderer_sos_fullscreen_asked.txt');
  } catch (_) {
    return null;
  }
}

Future<void> _askFullScreenIntent(
  WidgetRef ref,
  FlutterLocalNotificationsPlugin plugin,
) async {
  final flag = await _fullScreenAskedFile();
  if (flag == null || await flag.exists()) return;
  final context = ref.context;
  if (!context.mounted) return;
  final l10n = AppLocalizations.of(context)!;
  final allow = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      content: Text(l10n.incoming_sos_fullscreen_reason),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: Text(l10n.not_now),
        ),
        FilledButton(
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: Text(l10n.incoming_sos_fullscreen_allow),
        ),
      ],
    ),
  );
  await flag.writeAsString('1', flush: true);
  if (allow != true) return;
  await plugin
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >()
      ?.requestFullScreenIntentPermission();
}
```

  In `requestStartPermissions` add two `@visibleForTesting` overrides (`fullScreenIntentAllowedOverride`, `askFullScreenIntentOverride`) and pass to `runStartPermissions`:

```dart
      fullScreenIntentAllowed:
          fullScreenIntentAllowedOverride ??
          (!kIsWeb && Platform.isAndroid
              ? const MethodChannelSosAlarm().canUseFullScreenIntent
              : null),
      askFullScreenIntent:
          askFullScreenIntentOverride ??
          (!kIsWeb && Platform.isAndroid
              ? () => _askFullScreenIntent(ref, notificationsPlugin)
              : null),
```

  The existing `test/actions/request_start_permissions_test.dart` does not pass the new parameters, so its call order stays `['loc','notif?','notif!','bt?','bt!']`.

- [ ] **4. Run:** `cd app && flutter test test/services/trail_live_service_sos_notify_test.dart test/actions/request_start_permissions_test.dart test/services/local_notifications_bootstrap_test.dart test/services/nav_alert_notification_ids_test.dart test/services/sos/incoming_sos_bus_test.dart test/services/sos/sos_notified_persistence_test.dart` → all pass.

- [ ] **5. Analyze:** `cd app && flutter analyze lib/services/trail_live_service.dart lib/services/local_notifications_bootstrap.dart lib/services/nav_alert_notification_service.dart lib/actions/request_start_permissions.dart test/services/trail_live_service_sos_notify_test.dart` → `No issues found!`

**Must NOT change:** `TrailLiveService` methods other than D1's `_maybeNotifyNearbySos`; the off-trail notification ids/actions (43-46); the shared once-only init future; `ensureLocalNotificationsInitialized`'s signature.

**References:** Android `Notification.FLAG_INSISTENT` (= 4) and full-screen intent rules (developer.android.com, "Display time-sensitive notifications"; Android 14 `USE_FULL_SCREEN_INTENT` restriction); Apple `UNNotificationSound` (sound ≤ 30 s, no looping) and `UNNotificationInterruptionLevel.timeSensitive`; plugin sources cited above.

---

## Task D4: lock screen only during SOS + native alarm

**Files:**
- Modify `android/app/src/main/kotlin/com/openwanderer/wanderer/MainActivity.kt` (package `com.openwanderer.wanderer`).
- Modify `ios/Runner/AppDelegate.swift` (ownership edge, Contract notes (c)).
- No Dart test: the Dart side (`MethodChannelSosAlarm`) is in D1 and covered by its fake; native code is checked on device (Verification checklist).

**Interfaces:**
- Method channel `com.openwanderer.wanderer/sos_alarm` (D1): `start` → `bool`, `stop`, `setLockScreen {show: bool}`, `requestDismissKeyguard`, `canUseFullScreenIntent` → `bool`.
- Intent from the plugin (Correction / primer): action `SELECT_NOTIFICATION` (tap or full-screen) or `SELECT_FOREGROUND_NOTIFICATION` (foreground action button), extras `payload` (String), `actionId` (String?).

**Current code:** `MainActivity : FlutterActivity()` overrides `onCreate` (MapLibre `setConnected(true)` pin) and `configureFlutterEngine` (adds `BleProximityPlugin`, `MountainMotionPlugin`, and the `USER_CA_CHANNEL` handler); `singleTask` in the manifest (`AndroidManifest.xml:52`). `AppDelegate.swift` imports `Flutter`, `UIKit`, `UserNotifications` and registers plugins in `didInitializeImplicitFlutterEngine` (`:24-31`). Add; do not replace anything.

**Constants**

| Name | Value | Why |
|---|---|---|
| audio usage | `AudioAttributes.USAGE_ALARM`, `CONTENT_TYPE_SONIFICATION` | plays on the alarm stream: rings when media is muted and in Do Not Disturb modes that let alarms through |
| looping | `MediaPlayer.isLooping = true` | the `.ogg` is 4 s |
| vibration | waveform `[0, 800, 400, 800, 400]`, repeat index `0` | continuous until `stop` |
| iOS vibration | every 1.5 s, `kSystemSoundID_Vibrate` | iOS has no repeating vibration API for apps |
| iOS audio session | `.playback` | ignores the silent switch; plays at **media** volume, only while the app is in front |

**Edge cases**
- Lock-screen flags are set **only** for an SOS launch: `onCreate` / `onNewIntent` check the intent; the page also calls `setLockScreen(true/false)` on open/close, so the flags never stay on after the page closes (main plan D4 "only during SOS").
- `sos_seen` action intents never turn the screen on.
- `start` twice: the second call is a no-op while playing. `stop` without `start`: no-op.
- `requestDismissKeyguard` only on API 26+ (minSdk is 26, so always); it shows the PIN prompt over our page when the user taps „Du-mă la el” (directions need an unlocked phone).
- iOS: silent switch ignored, but **volume 0 means silence**; a locked iPhone rings only via the notification sound (28 s). State this to the owner (Open question 3); no critical alerts without Apple's entitlement.

### Steps

- [ ] **1. Kotlin.** In `MainActivity.kt` add imports:

```kotlin
import android.app.KeyguardManager
import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.media.AudioAttributes
import android.media.MediaPlayer
import android.os.Build
import android.os.Bundle
import android.os.VibrationAttributes
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.view.WindowManager
import io.flutter.plugin.common.MethodChannel
```

  (skip `Bundle` and `MethodChannel`, already imported). In the **existing** `onCreate` (`MainActivity.kt`, right after `super.onCreate(savedInstanceState)`, before the MapLibre lines) add:

```kotlin
        // Wave F D4: over the lock screen only when launched by an incoming SOS.
        applySosLockScreen(isSosNotificationIntent(intent))
```

  Add to the class:

```kotlin
    private var sosPlayer: MediaPlayer? = null
    private var sosVibrator: Vibrator? = null

    override fun onNewIntent(intent: Intent) {
        // Before super: the plugin forwards the tap to Dart in super, and the
        // page must already be allowed over the lock screen.
        if (isSosNotificationIntent(intent)) applySosLockScreen(true)
        super.onNewIntent(intent)
    }

    override fun onDestroy() {
        stopSosAlarm()
        super.onDestroy()
    }

    /** A tap, full-screen launch or "Du-mă la el" on the incoming-SOS notification. */
    private fun isSosNotificationIntent(intent: Intent?): Boolean {
        if (intent == null) return false
        val action = intent.action
        if (action != "SELECT_NOTIFICATION" && action != "SELECT_FOREGROUND_NOTIFICATION") {
            return false
        }
        val payload = intent.getStringExtra("payload") ?: return false
        if (!payload.contains("\"type\":\"sos\"")) return false
        return intent.getStringExtra("actionId") != "sos_seen"
    }

    private fun applySosLockScreen(show: Boolean) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            setShowWhenLocked(show)
            setTurnScreenOn(show)
        } else {
            @Suppress("DEPRECATION")
            val flags = WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON
            if (show) window.addFlags(flags) else window.clearFlags(flags)
        }
    }

    private fun startSosAlarm(): Boolean {
        if (sosPlayer != null) return true
        return try {
            val afd = resources.openRawResourceFd(R.raw.sos_alarm)
            val player = MediaPlayer()
            player.setAudioAttributes(
                AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_ALARM)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                    .build()
            )
            player.setDataSource(afd.fileDescriptor, afd.startOffset, afd.length)
            afd.close()
            player.isLooping = true
            player.prepare()
            player.start()
            sosPlayer = player
            startSosVibration()
            true
        } catch (e: Exception) {
            android.util.Log.w("SosAlarm", "start failed", e)
            stopSosAlarm()
            false
        }
    }

    private fun startSosVibration() {
        val vibrator = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            (getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as VibratorManager).defaultVibrator
        } else {
            @Suppress("DEPRECATION")
            getSystemService(Context.VIBRATOR_SERVICE) as Vibrator
        }
        if (!vibrator.hasVibrator()) return
        val effect = VibrationEffect.createWaveform(longArrayOf(0, 800, 400, 800, 400), 0)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            vibrator.vibrate(
                effect,
                VibrationAttributes.createForUsage(VibrationAttributes.USAGE_ALARM)
            )
        } else {
            @Suppress("DEPRECATION")
            vibrator.vibrate(
                effect,
                AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_ALARM).build()
            )
        }
        sosVibrator = vibrator
    }

    private fun stopSosAlarm() {
        sosPlayer?.let {
            try {
                it.stop()
            } catch (_: IllegalStateException) {
            }
            it.release()
        }
        sosPlayer = null
        sosVibrator?.cancel()
        sosVibrator = null
    }

    private fun canUseFullScreenIntent(): Boolean {
        if (Build.VERSION.SDK_INT < 34) return true
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        return manager.canUseFullScreenIntent()
    }
```

  Inside the existing `configureFlutterEngine(flutterEngine)` (after `super.configureFlutterEngine(flutterEngine)` and the existing channels) add:

```kotlin
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.openwanderer.wanderer/sos_alarm"
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "start" -> result.success(startSosAlarm())
                "stop" -> {
                    stopSosAlarm()
                    result.success(null)
                }
                "setLockScreen" -> {
                    applySosLockScreen(call.argument<Boolean>("show") == true)
                    result.success(null)
                }
                "requestDismissKeyguard" -> {
                    val keyguard = getSystemService(Context.KEYGUARD_SERVICE) as KeyguardManager
                    keyguard.requestDismissKeyguard(this, null)
                    result.success(null)
                }
                "canUseFullScreenIntent" -> result.success(canUseFullScreenIntent())
                else -> result.notImplemented()
            }
        }
```

  The file overrides only `onCreate` and `configureFlutterEngine` today (no `onNewIntent` / `onDestroy`), so the two overrides above are new. Add the channel block after the existing `USER_CA_CHANNEL` handler; keep `BleProximityPlugin` / `MountainMotionPlugin` registration as is. `VIBRATE` permission: check `AndroidManifest.xml`; flutter_local_notifications' manifest already merges `android.permission.VIBRATE` (plugin `AndroidManifest.xml`), so nothing to add.

- [ ] **2. Swift.** In `ios/Runner/AppDelegate.swift` add `import AVFoundation` and `import AudioToolbox` at the top. In `didInitializeImplicitFlutterEngine` add, next to the existing registrar-based registrations:

```swift
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "SosAlarmPlugin") {
      SosAlarmPlugin.register(with: registrar)
    }
```

  (same pattern as `BleProximityPlugin` at `AppDelegate.swift:26-27`). Append at the end of the file:

```swift
/// Wave F D4: looping SOS alarm while the incoming-SOS page is open.
/// Plays despite the silent switch (`.playback`), at media volume, only while
/// the app is in the foreground. A locked iPhone rings via the notification
/// sound instead (28 s, `sos_alarm.caf`).
final class SosAlarmPlugin: NSObject, FlutterPlugin {
  private var player: AVAudioPlayer?
  private var vibrationTimer: Timer?

  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "com.openwanderer.wanderer/sos_alarm",
      binaryMessenger: registrar.messenger()
    )
    let instance = SosAlarmPlugin()
    registrar.addMethodCallDelegate(instance, channel: channel)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "start":
      result(start())
    case "stop":
      stop()
      result(nil)
    case "setLockScreen", "requestDismissKeyguard":
      result(nil)
    case "canUseFullScreenIntent":
      result(true)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func start() -> Bool {
    if player != nil { return true }
    guard let url = Bundle.main.url(forResource: "sos_alarm", withExtension: "caf") else {
      return false
    }
    do {
      let session = AVAudioSession.sharedInstance()
      try session.setCategory(.playback, mode: .default, options: [])
      try session.setActive(true)
      let p = try AVAudioPlayer(contentsOf: url)
      p.numberOfLoops = -1
      p.prepareToPlay()
      p.play()
      player = p
    } catch {
      NSLog("SosAlarm start failed: \(error)")
      return false
    }
    AudioServicesPlayAlertSound(SystemSoundID(kSystemSoundID_Vibrate))
    vibrationTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { _ in
      AudioServicesPlayAlertSound(SystemSoundID(kSystemSoundID_Vibrate))
    }
    return true
  }

  private func stop() {
    vibrationTimer?.invalidate()
    vibrationTimer = nil
    player?.stop()
    player = nil
    try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
  }
}
```

  Note for G1 coexistence: if another in-app plugin (e.g. navigation audio) also configures `AVAudioSession`, `stop()` deactivating with `.notifyOthersOnDeactivation` lets it resume; the alarm never runs during turn-by-turn speech in practice because opening the page pauses nothing else. If the build reports a conflicting category owner, keep this code and mention it in the report.

- [ ] **3. Compile check, no device needed:** `cd app && flutter analyze lib/services/sos/incoming_sos_bus.dart` → `No issues found!` (Dart side). Kotlin/Swift compile during the owner's device run (Verification checklist); the implementer does not run builds (brief rule).

**Must NOT change:** the other channels in `MainActivity.kt` / `AppDelegate.swift`, the manifest, `launchMode`, any Gradle file.

**References:** Android `Activity.setShowWhenLocked` / `setTurnScreenOn` (API 27), `KeyguardManager.requestDismissKeyguard` (API 26), `NotificationManager.canUseFullScreenIntent` (API 34), `VibrationAttributes.USAGE_ALARM` (API 33), `VibratorManager` (API 31); Apple `AVAudioSession.Category.playback` (ignores the Ring/Silent switch), `AVAudioPlayer.numberOfLoops = -1`; plugin intent handling `FlutterLocalNotificationsPlugin.java` (`SELECT_NOTIFICATION`, extras `payload` / `actionId`).

---

## Integration notes

1. **G2 — `services/navigation/nav_live_sync_controller.dart`** (`TODO(wave-f-integration)` left by D1 step 4 in `navigation_screen.dart` at the lifecycle SSE line). Add a constructor parameter and field:

```dart
    bool Function()? keepSseInBackground,
  }) : ...,
       _keepSseInBackground = keepSseInBackground ?? (() => false);

  /// Wave F D1: SOS alerts must arrive while the phone is in a pocket during
  /// navigation, so the live stream may stay open in background.
  final bool Function() _keepSseInBackground;

  bool get _sseAllowed => _isUiVisible() || _keepSseInBackground();
```

   Replace `!_isUiVisible()` with `!_sseAllowed` at `:333` (`connectLiveSse`), `:369` and `:374` (`scheduleLiveSseReconnect`). Leave `:178` and `:256` (they are about UI updates, not the stream). In `navigation_screen.dart` `initState`, where `NavLiveSyncController(` is constructed (≈ `:578-610`), pass `keepSseInBackground: () => true,`. Remove the TODO.

2. **G5 — `navigation_screen.dart` `didChangeAppLifecycleState`**: after merging, the method must end with G4's replacement of `:2819` (D1 step 5: the `TODO(wave-f-integration): G2 nav_live_sync_controller …` comment, then `if (state == AppLifecycleState.detached) { _liveSync.disconnectLiveSse(); }`) and G5's own edits elsewhere in the method. Once item 1 is done, delete the TODO comment and keep the `if`.

3. **G5 — `lib/main.dart`**: G5 adds crash logging / crash-loop guard to `main()` and maybe `initState`. G4's additions (`ref.read(incomingSosBleBridgeProvider);`, `_sosPresenter` creation/attach, `onLifecycle`, `releaseColdStart` lines, `dispose`) are independent; keep both. `_sosPresenter.onLifecycle(state);` stays the first statement of `_MainAppState.didChangeAppLifecycleState`.

4. **G1 — `actions/request_start_permissions.dart`**: if G1 adds a motion/steps permission step to `runStartPermissions`, keep G4's full-screen step right after notifications and G1's step where G1 puts it; update the expected order in `trail_live_service_sos_notify_test.dart` ("asks for full-screen alerts…") only if G1's step lands between notifications and Bluetooth.

5. **G6 / later**: BLE listening outside navigation only works while some feature keeps the radio on (Correction 5). If a later wave adds a background BLE presence, `IncomingSosBleBridge` needs no change.

6. **Step 0 dependency**: before running D2/D3 tests, `flutter gen-l10n` must have produced all `incoming_sos_*` getters (main plan Step 0 + "Additions for Step 0" above), and `res/raw/sos_alarm.ogg` + `ios/Runner/sos_alarm.caf` must exist for the device run.

## Verification checklist

Automated (implementer):
- [ ] `cd app && flutter test test/services/sos/incoming_sos_bus_test.dart test/services/sos/sos_notified_persistence_test.dart test/services/sos/sos_clock_safety_test.dart test/services/trail_live_service_sos_notify_test.dart test/routes/incoming_sos_screen_test.dart test/actions/request_start_permissions_test.dart test/services/local_notifications_bootstrap_test.dart test/services/nav_alert_notification_ids_test.dart test/routes/sos_outside_navigation_test.dart` → all pass.
- [ ] `cd app && flutter analyze lib/services/sos/incoming_sos_bus.dart lib/services/trail_live_service.dart lib/services/local_notifications_bootstrap.dart lib/services/nav_alert_notification_service.dart lib/actions/request_start_permissions.dart lib/routes/incoming_sos_screen.dart lib/routes/navigation_screen.dart lib/provider/router_provider.dart lib/main.dart` → `No issues found!`
- [ ] `grep -rn "isRo ?" app/lib/services/trail_live_service.dart` shows no line inside `SosLocalNotificationHelper` (only `Locale(isRo ? 'ro' : 'en')`).

Device (owner, with two test phones and a **local or staging** server or Bluetooth only — never an SOS on production):
- [ ] Phone B on the map tab, phone A starts navigation and sends SOS over Bluetooth (both in navigation so the radio is on): B shows the red page within seconds, rings and vibrates; „Am văzut” stops it.
- [ ] B in navigation, screen locked, in pocket: the phone lights up with the red page over the lock screen (Android) / a time-sensitive banner ringing ~28 s (iOS). After closing the page, pressing power and waking shows the normal lock screen (flags off).
- [ ] B in background (another app open): heads-up notification with „Du-mă la el” / „Am văzut”; „Am văzut” clears it without opening the page; „Du-mă la el” opens the page and the map app chooser (or the rescue route inside navigation).
- [ ] App killed, SOS arrives via server (staging): notification rings; tapping it cold-starts the app straight to the page; with a saved hike the resume dialog/navigation comes first and the page opens right after.
- [ ] Ring for 2 minutes untouched: page stays, sound stops; notification (if any) goes silent.
- [ ] Android 14: first start asks for full-screen alerts once; never again after a choice.
- [ ] Same alert via Bluetooth and then server: only one page, one notification.
- [ ] A's SOS cancelled while B's page is open: B shows „Ana nu mai are nevoie de ajutor”, sound stops.

## Open questions for the owner

**Answered by the owner on 2026-11-22** (details in `02-amendments.md` §6): question 1 — no map this wave (default). Question 2 — **yes, listen always while the app is open** (not the default); the work is `02-amendments.md` AM-5. Questions 3–5 — defaults kept; 4 and 5 are owner actions outside the code.

1. **Small map with both positions on the SOS page** (main plan D2 mentions it). Recommended default: **no** this wave — the page must work offline and fast; coordinates + distance + „Du-mă la el” cover it. A map can come with Wave G.
2. **Hearing Bluetooth SOS outside navigation.** Today the Bluetooth radio only runs while a feature holds it (navigation, recording, own SOS). Recommended default: **not this wave**; the bus already listens app-wide, so a later "passive listen" feature plugs in without changes. Battery cost needs measuring first.
3. **iPhone in silent mode / volume 0.** The page plays despite the silent switch but at media volume; at volume 0 it is silent, and a locked iPhone rings only for the 28 s notification sound. Recommended default: **accept**, do not force the volume up (Apple disallows it for apps; Android could, but it surprises users).
4. **Critical alerts on iOS** (ring at full volume even in silent/Focus). Needs Apple's `com.apple.developer.usernotifications.critical-alerts` entitlement, granted on request for safety apps. Recommended default: **apply to Apple now**, enable in a later wave once approved (one line: `interruptionLevel: .critical` + entitlement).
5. **Google Play full-screen intent declaration.** Recommended default: **declare it** in Play Console ("alarm-like safety alert") before the release that ships D3; otherwise Android 14+ users get only heads-up notifications unless they allow it manually.
