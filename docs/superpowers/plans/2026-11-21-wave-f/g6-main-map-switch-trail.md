# Wave F — G6 Main map during a hike, switch trail — detailed steps

Back to the main plan: [`../2026-11-21-wave-f-field-test-fixes.md`](../2026-11-21-wave-f-field-test-fixes.md) · shared names: [`00-contracts.md`](00-contracts.md).

> **Read [02-amendments.md](02-amendments.md) first.** It settles the conflicts between the stream files and overrides this file where they differ.

This stream (Phase 2, finding N1, owner decision DF-9) lets the hiker leave the navigation screen without ending the hike. It has four parts. First, `NavigationScreen` stops being a router page and lives in a new `ActiveNavigationHost` above the router (G6.1). Second, while the hike is minimised, the main map reuses the hike's filtered position, so the app runs only one location stream (G6.2). Third, a slim mini bar on every screen says „În tură · {trail} · {km} km” and brings the hike back with one tap (G6.3). Fourth, any trail page offers „Schimbă pe traseul ăsta”, which routes the hiker from where they are to the new trail and continues the same recording, the same stats and the same group on it (G6.4). The approach the main plan chose stays: the screen's *state* is kept alive and only its native map is dropped while minimised. Nothing moves out of the 3 700-line screen.

All Dart paths are under `app/`. Package name `wanderer`. Every `flutter` command runs from `app/`.

**Hard rules for the implementing agent:**
- Edit only the files listed in this stream's Ownership (main plan, plus the extension under Contract notes).
- Write the tests first.
- No new pub dependency, no ObjectBox change, no migration, no server change.
- No commit, push, `pod install`, `flutter pub`, or `app/ios/Podfile.lock` change.
- Romanian copy only through arb keys via `AppLocalizations`, never `isRo ? … : …`.
- Nobody sends an SOS to the production server; the tests never hit the network.

## Corrections to the main plan

1. **Routes.** `/record` is at `provider/router_provider.dart:551-593` and `/trail/:id/navigate` at `:662-684` (main plan: `:552-690`). Both use `mapPageBuilder` (`util/map/map_page.dart:6`). That builder makes an opaque `MaterialPage`, so an „empty transparent page” cannot come from it. G6 uses a `CustomTransitionPage(opaque: false)` with zero durations, and the page **pops itself** in its first post-frame callback. Otherwise Back from the trail page would land on an empty page.
2. **The finish flow uses `context.pushReplacement('/tour/done', …)`** (`routes/navigation_screen.dart:3076`), and both exits use `context.pop()` (`:3418` NavBanner `onLeaveNavigation`, `:3698` `_confirmExit`). Once the screen lives above the router there is no route to replace or pop. These become `host.end()` followed by `router.push('/tour/done', extra: …)`. The main plan does not mention this.
3. **`launchNavigation` never downloads the GPX** (`actions/launch_navigation.dart`). It uses `trail.expand?.gpx`, which the trail page has already loaded. The only download it starts is a silent background save to the library (`:230-243`). So the switch works the same way: it needs `trail.expand?.gpx`, the button is disabled until the GPX is there, and it starts the same background library download.
4. **C5's preferred-path A\* cannot be reached from the main isolate.** `preferredPaths` only affects the worker's terrain `compute`. The main-isolate entry points are `OffTrailRouter.computeValhallaAccessRoute` (`util/navigation/off_trail_router.dart:981`, online) and `OffTrailRouter.computeDirectRescueRoute` (`:1595`, DEM only, no paths). The offline switch uses `computeDirectRescueRoute(mode: OffTrailMode.shortestSafe)`, and a straight line with a warning when there is no DEM. Paths are not preferred offline. This is listed as an open question.
5. **The hibernation flag has 7 read sites, not only the map tab:**

   | File | Lines | What it does |
   |---|---|---|
   | `routes/map_screen.dart` | `:697-704` | drops the map controller |
   | `routes/map_screen.dart` | `:755` | shows a `ColoredBox` instead of the map |
   | `routes/map_screen.dart` | `:1554` | distance text |
   | `components/map/location_marker_layer.dart` | `:234` | sensor gate via `shouldAcquireForegroundMapSensors` |
   | `util/map/location_follow_controller.dart` | `:201` | sensor gate via `shouldAcquireForegroundMapSensors` |
   | `components/map/center_on_location_button.dart` | `:29` | sensor gate via `shouldAcquireForegroundMapSensors` |
   | `provider/foreground_position_stream_provider.dart` | `:123` | presence suppression |

   It also has 2 write sites (`navigation_screen.dart:429-436` and `:2826-2828`) and a ref-counting test (`test/provider/nav_session_hibernation_test.dart`). G6.2 replaces all of them.
6. **„Read the hike's position instead of a second stream” belongs inside `ForegroundPositionStream`, not in `map_screen.dart`.** Every map consumer (blue dot, follow mode, centre button, map search distance) already reads `liveLocationProvider` / `foregroundPositionStreamProvider`. When the hike's `displayPosition` is fed into that provider, all of them follow with no change at their call sites.
7. **„Re-push sources through the same path as resume (E5)” is not how the map comes back.** E5 (lifecycle resume) keeps the native map and only re-pushes the breadcrumb. G6 drops the `MapLibreMap` widget, so returning builds a new native map. That map fires `onStyleLoaded`, which runs `_onStyleLoaded` (`:3121-3145`) and re-adds every layer: outline, breadcrumb, off-trail, rescue and terrain intel. `NavMapSourcesController` must forget the old `StyleController` when the map is dropped (new `detachStyle()`). Without that, its `_loadedStyle` fallback (`nav_map_sources_controller.dart:264-325`, `:455-470`) calls into a destroyed native style.
8. **The main plan's G6 ownership misses files the change cannot avoid:**
   - `services/navigation/nav_map_sources_controller.dart` (`detachStyle`);
   - `services/navigation/nav_live_sync_controller.dart` (`retargetTrail`);
   - `test/provider/nav_session_hibernation_test.dart`;
   - many methods of `navigation_screen.dart` beyond `build` (the list is under Contract notes).

   The mini bar is mounted in the root builder (`main.dart`), not in `map_screen.dart` or `WandererLayout`. That way it shows on every screen, including the trail page where the switch happens.
9. **`nav_mini_bar` says „{km} km left” and does not fit a free recording** (no trail, no remaining distance). A recording uses a new key, `nav_mini_bar_recording` (walked km). See Additions for Step 0.
10. **Group after a switch.** The server needs no change, as the main plan says:
    - `PingGroup` (`db/routes/trail_live_groups.go:700-784`) takes no trail id and keeps the group's `meta.TrailID`;
    - `Heartbeat` (`db/routes/trail_live.go:485-557`) accepts any `trailId`.

    But the member pings carry `alongTrackM` (`nav_live_sync_controller.dart:267`), and the „X is behind” alert compares along-track distances (`util/live/group_alert_watcher.dart`, `_computeBehindMeters`). After a switch, your along-track distance is measured on a different line from your friends'. G6 sends `alongTrackM: null` and evaluates group alerts with `selfAlongM: null` after a switch. Both paths already handle null, and „behind” alerts simply stop for the switched member.
11. **Back button and iOS swipe are not in the main plan.** They are specified in G6.1 and in the table below.

## Contract notes

**No blocker.** The inventory below shows every way `_NavigationScreenState` depends on being a router page. Each one is solved inside G6's files:
- The host gives the screen its own `Navigator` (so `Overlay`, `ModalRoute`, `PopScope`, `useRootNavigator`, `Tooltip` and sheets work).
- The host provides an `InheritedGoRouter`, so `GoRouter.of` / `context.go` / `context.push` work.
- The host uses `Offstage` + `TickerMode` to hide the screen.

The smallest alternative was to keep the route in the go_router stack and only hide it. It was **rejected**: tab switches call `go`, which rebuilds the page list and disposes any route that is not part of the new location, so the hike would die on the first tab tap.

**C-11 additions** (names unchanged, only additions):

```dart
class ActiveNavSession { /* fields as in C-11 */ ActiveNavSession copyWith({String? trailId, String? trailName}); }

class ActiveNavigationHostController extends Notifier<NavHostState> {
  ActiveNavSession? get session;
  void start(ActiveNavSession session, WidgetBuilder screenBuilder); // second call while a session exists → show(), builder ignored
  void minimise({bool openMainMap = true});                          // C-11 had minimise(); the parameter has a default, so callers of minimise() still compile
  void show();
  void end();
  Future<bool> switchTrail({required String trailId, required String trailName, required List<NavTrackPoint> trailPoints});

  // additions
  WidgetBuilder? get screenBuilder;   // the builder of the live session (host widget reads it)
  int get generation;                 // bumps on every start → new subtree key, a fresh State
  ActiveNavigationSessionHandle? get handle;
  ValueListenable<ActiveNavigationSessionHandle?> get handleListenable;
  void attach(ActiveNavigationSessionHandle handle);  // called by NavigationScreen.initState
  void detach(ActiveNavigationSessionHandle handle);  // called by NavigationScreen.dispose
  ValueListenable<ActiveNavSession?> get sessionListenable; // mini bar: the trail name can change without a state change
  void renameSession(String trailName);                     // start passes '', the screen fills it when the trail loads
  void retargetSession({required String trailId, required String trailName}); // restore of a switched trail
}

/// Implemented by _NavigationScreenState.
abstract interface class ActiveNavigationSessionHandle {
  ValueListenable<DisplayPosition?> get displayPosition; // C-8, G3
  ValueListenable<double?> get miniBarDistanceM;          // remaining (navigation) or walked (recording) metres
  Future<bool> switchToTrail({required String trailId, required String trailName, required List<NavTrackPoint> trailPoints});
}

final navHostGoRouterProvider = Provider<GoRouter>((ref) => ref.watch(routerProvider)); // overridden in tests
final navSessionActiveProvider = Provider<bool>(…);   // G6.2, replaces navSessionHibernationProvider
final navScreenVisibleProvider = Provider<bool>(…);
```

**C-8 (G3) is consumed as written:**
- `NavTrackProgressController.displayPosition` feeds the main map and the mini bar.
- `replaceActiveRoute(route, reason: RouteReplaceReason.switchTrail, newTrailId:, newTrailName:)` swaps the route.

G6 needs two things from G3's Phase 1 output. If either is missing at Phase 2 start, stop and report; do not work around it:
- (a) The restore path (`RouteReplaceReason.restore`) must keep the `trailId`/`trailName` already in `active_route_override.json` and must not overwrite them. G6 reads that metadata itself on restore (G6.4 step 8).
- (b) Any layer G3 adds in `_onStyleLoaded` (the replaced-route line, the „Schimbă ruta” candidate) must be added from `_onStyleLoaded`, so it comes back when the map is rebuilt.

**E5 (G5) breadcrumb simplification** lives inside `NavMapSourcesController.initBreadcrumbLayers` / `pushBreadcrumbSources` (G5 correction 10, Integration I-6). A rebuilt map goes through `initBreadcrumbLayers`, so it gets the simplified push for free. G6 adds nothing here.

**C-1 (G1) `NavTrace.instance.event`** is used once, for `('route', {'action': 'switch_trail', 'trailId': id})`. If `lib/util/navigation/nav_trace.dart` does not exist, the line is left out (no stub).

**Ownership extension for Phase 2.** Phase 2 runs alone, so nobody conflicts.

`routes/navigation_screen.dart`, these members:
- `initState`: hibernation lines `:429-436`, plus the handle binding;
- `dispose`: `:2823-2904`, hibernation lines and handle detach;
- `didChangeAppLifecycleState`: only the one condition in Integration note 1 (G5 owns the rest);
- `_onOffTrailAlertWithSide` (the `_uiVisible` gate at `:910` and the check-in branch);
- `_onOffTrailNotificationAction` (`:1013-1023`);
- `_syncLockScreenSnapshot` (`:1108-1117`);
- `_syncCompassSamplingRate` (`:2712-2743`);
- `_notificationText` (`:2702-2710`);
- `_saveRecordedTrack` (only the `/tour/done` navigation and `originalTrail`);
- `_onStyleLoaded`;
- `_confirmExit`;
- `build`;
- the `widget.id` call sites listed in the primer;
- new members prefixed `_host` / `_switch` / `_active`.

Other files:
- `services/navigation/nav_map_sources_controller.dart`: new `detachStyle()` only;
- `services/navigation/nav_live_sync_controller.dart`: `trailId` made non-final, plus `retargetTrail` and `_selfAlongM`;
- `test/provider/nav_session_hibernation_test.dart`: rewritten.

New files:
- `services/navigation/active_navigation_host.dart`;
- `components/navigation/nav_mini_bar.dart`;
- `util/navigation/trail_switch_route.dart`;
- tests `test/services/navigation/active_navigation_host_test.dart`, `test/components/navigation/nav_mini_bar_test.dart`, `test/provider/foreground_position_nav_feed_test.dart`, `test/util/navigation/trail_switch_route_test.dart`, `test/routes/trail_switch_test.dart`, `test/routes/navigation_screen_host_wiring_test.dart`.

## Additions for Step 0

Arb keys the main plan's Step 0 table does not have. Add them to `lib/i18n/app_en.arb` and `lib/i18n/app_ro.arb` next to the existing `nav_mini_bar*` / `trail_switch_*` keys, then run `flutter gen-l10n` as Step 0 already does. `{km}` is a `String` placeholder, formatted by the caller with one decimal.

| Key | Placeholders | EN | RO |
|---|---|---|---|
| `nav_mini_bar_recording` | `{km}` String | Recording · {km} km | Înregistrezi · {km} km |
| `trail_switch_too_far` | `{km}` String | This trail is {km} km away. Start it when you're closer. | Traseul ăsta e la {km} km de tine. Pornește-l când ești mai aproape. |
| `trail_switch_no_position` | — | Waiting for your GPS position. Try again in a moment. | Încă așteptăm poziția GPS. Încearcă din nou imediat. |
| `trail_switch_straight_line` | — | No route found: we show the straight line to the trail. Watch your step. | N-am găsit drum: îți arătăm linia dreaptă până la traseu. Ai grijă pe unde calci. |
| `trail_switch_failed` | — | Couldn't switch the trail. | N-am putut schimba traseul. |
| `trail_switch_approach` | — | Walk to the trail | Mergi până la traseu |

Arb entry format (EN shown; RO has the same `@` block):

```json
"nav_mini_bar_recording": "Recording · {km} km",
"@nav_mini_bar_recording": { "placeholders": { "km": { "type": "String" } } },
"trail_switch_too_far": "This trail is {km} km away. Start it when you're closer.",
"@trail_switch_too_far": { "placeholders": { "km": { "type": "String" } } },
"trail_switch_no_position": "Waiting for your GPS position. Try again in a moment.",
"trail_switch_straight_line": "No route found: we show the straight line to the trail. Watch your step.",
"trail_switch_failed": "Couldn't switch the trail.",
"trail_switch_approach": "Walk to the trail"
```

The main plan's keys used here unchanged:
- `nav_minimize_map`
- `nav_mini_bar` (`{trail}`, `{km}`, both String)
- `nav_mini_bar_return`
- `trail_switch_to_this`
- `trail_switch_confirm_title`
- `trail_switch_confirm_body`
- `trail_switch_confirm_yes`
- `trail_switch_confirm_no`

## Order of work

1. **G6.1 steps 1–3:** the host test and `active_navigation_host.dart`. The test does not compile yet, because it uses `navScreenVisibleProvider`.
2. **G6.2 steps 1–4:** `navSessionActiveProvider` / `navScreenVisibleProvider` derived from the host state, and `NavSessionHibernation` removed. `navigation_screen.dart` does not compile from here until G6.1 step 9 removes its hibernation lines. That is expected: do not run the app in between, and run only the listed tests.
3. **G6.1 steps 4–11:** root builder, router handoff, screen edits. From here the hike is hosted and the map tab hibernates only while the hike is visible.
4. **G6.2 steps 5–9:** the position feed in `ForegroundPositionStream` and the host's attach/detach.
5. **G6.3** mini bar and minimise button.
6. **G6.4** switch trail.
7. Integration notes, then the Verification checklist.

Each task ends with `flutter analyze` on its files. Run the full suite only at Phase 2 integration.

## Codebase primer

### How the app is assembled today

`lib/main.dart:99-100` calls `runApp(ProviderScope(child: …))`. The app widget builds `MaterialApp.router(routerConfig: goRouter, builder: …)` (`:932-944`):

```dart
// lib/main.dart:939-942
      builder: (context, child) {
        _registerShortcuts(context);
        return ToastOverlay(child: SessionExpiredListener(child: child!));
      },
```

What the `builder` context has (Flutter 3.x sources):

| Has | Where it comes from |
|---|---|
| `Localizations` (so `AppLocalizations.of`) | `WidgetsApp` builds it above the builder (`widgets/app.dart:1841`) |
| `NotificationListener<NavigationNotification>` | `widgets/app.dart:1816`; the framework-handles-back flag goes through `SystemNavigator.setFrameworkHandlesBack` (`:1452`) |
| `ScaffoldMessenger` | `MaterialApp._materialBuilder` (`material/app.dart:1047`); `ToastOverlay` already relies on it |
| `Theme` | `AnimatedTheme` (`material/app.dart:1057`) |
| `MediaQuery` | from the `View` |
| `ProviderScope` | above `MaterialApp` |

What it does **not** have:
- **No `Navigator`, no `Overlay`.** Both are inside `child`, the `Router`'s output.
- **No `InheritedGoRouter`.** Also inside `child`.

So anything mounted in the builder that opens sheets, shows tooltips or calls `GoRouter.of(context)` needs its own `Navigator` and `InheritedGoRouter`. The host provides both.

go_router 17.2.1 facts used here:
- `InheritedGoRouter({required Widget child, required GoRouter goRouter})` is exported.
- `GoRouter` methods: `canPop()` (`router.dart:397`), `go` (`:415`), `push` (`:459`), `pop` (`:581`).
- `routerDelegate.currentConfiguration` (`.uri`, `.matches`) and `backButtonDispatcher` (`:354`, a `RootBackButtonDispatcher`).
- go_router never calls `takePriority` itself.
- `CustomTransitionPage` exists.

Back dispatch:
- Android back reaches `WidgetsBinding.handlePopRoute`, then the `RootBackButtonDispatcher`, then its children (the most recent `takePriority` first), and then the `Router`'s own callback, which pops the go_router stack.
- A `ChildBackButtonDispatcher` created with `router.backButtonDispatcher.createChildBackButtonDispatcher()` that returns `false` lets the event fall through to the Router.
- `takePriority()` asserts that the parent already has callbacks, so register it **after the first frame** (the Router registers in its first build).
- `AndroidManifest.xml` has no `android:enableOnBackInvokedCallback`, so back always reaches Flutter.

### Where the hike starts and resumes

**Fresh start.** `launchNavigation` (`actions/launch_navigation.dart:107`):
1. checks GPS;
2. takes `trail.expand?.gpx`;
3. builds the shape and costing;
4. calls `/valhalla/navigate`, falling back to the cache or `TrailManeuverSynthesizer.fromGpx`;
5. `launchWith(response)` pushes `/trail/${trail.id}/navigate` with extra `(NavigateResponse, ActiveNavigationEntity?, geo.Position?)`, then starts the silent library download (`:230-243`).

**Recording.** `/record` gets its extra from `trail_source_select_screen.dart` (`_openRecorder`) or from the resume in `main.dart`.

**Resume after process death** (`main.dart`): `_maybeResume` (`:647-701`) → `_maybeResumeNavigation` (`:704-748`) → `_resumeWhenRouterSettled` (`:768-794`, reads `router.routerDelegate.currentConfiguration.uri.path`) → `_pushNavigationResume` (`:811-833`, pushes `/trail/${row.trailId}/navigate` with extra `(response, row, null)`) or `_pushRecordingResume` (`:838-848`). `_handleShortcut` (`:584-593`) ignores home-screen shortcuts while an `active_nav` row exists.

Each path pushes a router location. **G6 keeps every one of these call sites unchanged**: the route itself hands the session over to the host (G6.1 step 6).

### `_NavigationScreenState` inventory (`routes/navigation_screen.dart`, 3 706 lines)

`class _NavigationScreenState extends ConsumerState<NavigationScreen> with WidgetsBindingObserver, TickerProviderStateMixin` (`:225`).

Columns:
- **Hosted, visible:** inside the host `Navigator`, onstage.
- **Hosted, minimised:** inside `Offstage(offstage: true)` + `TickerMode(enabled: false)`; the `MapLibreMap` is not built.

#### A. Controllers, subscriptions, timers, tickers

| What (lines) | Visible | Minimised | Change |
|---|---|---|---|
| `_positionSource` TraceletPositionSource + `_sub` (`:754-845`) | runs | runs; this is the hike's only GPS | none |
| `_cameraFollow` NavCameraFollowController, `vsync: this`; callbacks call `_controller?.moveCamera/animateCamera` (`:407-425`) | runs | tickers muted by `TickerMode`; callbacks hit `_controller == null` (null-safe) | `_onHostVisibilityChanged` sets `_controller = null` when hidden; nothing else |
| `_mapSources` NavMapSourcesController, `isUiVisible: () => _uiVisible` (`:398-406`) | runs | `_loadedStyle` fallback would call a dead native style | gate becomes `() => _mapShown`; new `detachStyle()` called on hide |
| `_trackProgress` NavTrackProgressController (`:445-475`); coaster via `syncCoasterTimer(uiVisible:)` | runs | must keep running (ETA, off-trail, mini bar km) | keeps `_uiVisible` (app lifecycle), **not** `_mapShown` |
| `_liveSync` NavLiveSyncController (`:577-611`); SSE gated by `_isUiVisible` | runs | must keep running (group, reports) | keeps `_uiVisible`; gets `retargetTrail` (G6.4) |
| `_radioScheduler` (`:574`) | runs | runs | none |
| `_powerEngine`, `_motionChannel`, `_motionSub`, `_powerWatchdogTimer` (`:527-548`, `:662-683`) | runs | runs | none |
| `_headingSub` via `_syncCompassSamplingRate` (`:2712-2743`, `uiVisible: _uiVisible`) | 50 ms compass | wasted sensor (the map tab opens its own compass) | `uiVisible: _mapShown`; re-synced on every host visibility change |
| `_sessionPersistence.startPeriodic` 10 s (`:704`) | runs | runs | none |
| `_lockScreenPresenter` (`:514`), `_offTrailActionSub` (`:523`) | runs | runs; notification taps must work while minimised | `_onOffTrailNotificationAction` calls `host.show()` first |
| BLE `_bleSubscriptions` (`:621-626`) | runs | runs | none |
| `_sosController` `listenManual` (`:1983-2007`) | runs | runs (own SOS keeps sending) | none; the mini bar turns red from `mySosProvider` |
| `ref.listenManual` for stats, trailLiveService, expedition, online | runs | runs | none |
| `_hibernationContainer` + microtask `enterNavigationSession` (`:429-436`), exit in dispose (`:2826-2828`) | — | — | **removed** (G6.2); the host state replaces the flag |
| `WidgetsBinding.instance.addObserver(this)` (`:427`), `didChangeAppLifecycleState` (`:2751-2821`, G5 owns it) | runs | runs: lifecycle still sets `_uiVisible` | none; G6 never writes `_uiVisible` |
| `TickerProviderStateMixin` tickers (camera animations, sheet) | run | muted by `TickerMode`; `AnimationController`s keep their value | none |

#### B. `BuildContext` / `ModalRoute` / `Navigator` / `GoRouter` / `PopScope` dependencies

| Use (lines) | Inside the host | Change |
|---|---|---|
| `AppLocalizations.of(context)` post-frame (`:715`), cached in `_cachedL10n` (`:295`) | works (`Localizations` is above the builder) | none |
| `ScaffoldMessenger.maybeOf(context)` (`:939`, `:1036`, `:2011`) | resolves the root messenger from `MaterialApp`; the screen's `Scaffold` registers with it; a snackbar shown while minimised is drawn in the offstage scaffold and in any onstage root scaffold | none (existing toasts go through `ToastOverlay`) |
| `ProviderScope.containerOf(context)` (`:429`) | works | removed with hibernation |
| `PopScope(canPop: false, onPopInvokedWithResult: … _confirmExit)` (`:3259-3262`) | needs a `ModalRoute`: the host `Navigator`'s single `PageRouteBuilder` provides it | none |
| `Theme.of(context)`, `MediaQuery` | work | none |
| `Tooltip`s in child widgets (nav controls) | need an `Overlay`: the host `Navigator` provides it | none |

#### C. Dialog / sheet pushes and router calls

| Call (lines) | `useRootNavigator` | Inside the host | Change |
|---|---|---|---|
| `showOffTrailSheet` (`:960`) | true | host `Navigator` (it is the root navigator in its subtree) | must only open while visible; already gated by `_uiVisible`, gate becomes `_mapShown` |
| check-in dialog `_openOffTrailCheckInDialog` (`:985-992`) | true | would open inside the **offstage** navigator while minimised (invisible modal) | call `host.show()` first |
| `showLiveGroupSheet` (`:1688`) | true | host navigator | none (only opened from visible UI) |
| waze report sheet (`:1738`) | true | host navigator | none |
| `showSosTriggerDialog` (`:1907`) | true | host navigator; reached from the notification „Ajutor” action while minimised (`:1021`) | `_onOffTrailNotificationAction` calls `host.show()` first |
| peak sheet (`:2654`) | true | host navigator | none |
| map layers sheet (`:3551`) | true | host navigator | none |
| exit sheet `showNavExitSheet` (`:3678`) | true | host navigator | none |
| `context.pushReplacement('/tour/done', extra:)` (`:3076`) | — | no route to replace | `host.end()` then `ref.read(navHostGoRouterProvider).push('/tour/done', extra:)` |
| `context.pop()` (`:3418`, `onLeaveNavigation`) | — | would pop the host's only route (assert) | `_endHostedSession()` |
| `context.pop()` (`:3698`, `_confirmExit` exit) | — | same | `_endHostedSession()` |
| any `context.push/go` from sheets (group / report sheets) | — | works through the host's `InheritedGoRouter`; the router pushes a page **under** the visible host, so the host auto-minimises (G6.1) and the page shows | none |

#### D. Top-route and non-null map-controller assumptions

| Assumption (lines) | Minimised | Change |
|---|---|---|
| `_mapOptions ??=`, `initCenter: widget.initialCenter ?? shape.first` (`:3278-3293`) | a re-created map would open at the trail start | `_mapOptions = null` on hide; re-created with `initCenter: _currentGeoFix()` when known |
| `onMapCreated` / `onStyleLoaded` / `_pendingStyle` (`:3294-3311`) | the old controller must not survive | `_controller = null`, `_pendingStyle = null` on hide |
| `_onStyleLoaded` (`:3121-3145`) | — | runs again for the new map; this is the „return” path |
| breadcrumb listener in build `if (!_uiVisible) return;` (`:3188`) | would push into no map | gate on `_mapShown`; the full breadcrumb is pushed by `initBreadcrumbLayers` on return |
| `_activePointers` (`:389`) | a finger down at hide time leaves it > 0 | reset to 0 on hide |
| `_sheetController` (DraggableScrollableController) | detached while offstage? No: offstage still lays out, the sheet stays attached | none |
| right controls layout (`:3590-3640`): compass needs `navControlsColumnHeight(4)`, recenter 3, `buttonCount = 2 + …` | — | the map button adds one core button: compass 5, recenter 4, base 3 |

#### E. `widget.id` uses that must follow the active trail after a switch (G6.4)

| Use | Lines | After a switch |
|---|---|---|
| group create | `:1551`, `:1569` | **unchanged** (`widget.id`): the group keeps its original trail |
| share URL | `:1683-1684` | `_activeTrailId` |
| SOS `trailId` | `:1952` | `_activeTrailId` |
| BLE SOS | `:2231`, `:2299` | `_activeTrailId` |
| `_saveRecordedTrack` `originalTrail` | `:2972` | `_activeTrailId` |
| `_notificationText` | `:2702-2710` | `_activeTrailId` |
| `trailProvider(widget.id)` in `_mapSources.currentTrail` | `:406` | `_activeTrailId` |
| `trailProvider(widget.id)` in build | `:3196` | `_activeTrailId` |
| `trailProvider(widget.id)` in lock screen | `:1112` | `_activeTrailId` |
| maneuvers `widget.response.maneuvers` | `:3251`, `:1113` | `_activeResponse.maneuvers` |

### Other files touched

- `provider/nav_session_hibernation_provider.dart` (quoted in G6.2).
- `provider/foreground_position_stream_provider.dart`:
  - `ForegroundPositionStream` is a Notifier of `Stream<LocationMarkerPosition?>` (`:80`);
  - `acquire/release` (`:208-216`), `_scheduleStart` (`:201`);
  - lifecycle `_uiSuspended` (`:218-239`), `currentFix` (`:257-285`);
  - `_cancelPosition` (`:287-293`, clears `_latest`), `_startPositionStream` (`:295`);
  - service status handler in `build` (`:363-390`).
- `routes/trail_detail_screen.dart:338-381`: the round 76 px `IconButton.filled` „Pornește” (key `trail-detail-navigate-btn`).
- `routes/trail_detail_map_screen.dart:224-261`: the full-width `ElevatedButton.icon` „Navighează”, hidden for unsynced trails.
- `util/navigation/eta_calculator.dart`: `NavTrackPoint({lat, lon, ele, distanceM, gradePct})`, `extractNavTrackPoints(Gpx)`.
- `util/navigation/off_trail_router.dart`: `OffTrailRouter.computeValhallaAccessRoute` (`:981`, routes to `trailPoints.first`, null when `dio == null` or on error), `OffTrailRouter.computeDirectRescueRoute` (`:1595`), `OffTrailPoint` (`:12`), `ElevationSampler` (`:64`).
- `util/navigation/trail_maneuver_synthesizer.dart`: `TrailManeuverSynthesizer.fromNavPoints(points, {waypoints, localeCode, hasElevation})` (`:79`).
- `models/navigate_response.dart`: `NavigateManeuver{instruction, length (km), beginShapeIndex, bearing, type}`, `NavigateResponse{maneuvers, shape [[lat, lon]]}`.
- `util/navigation/dem_tile_grid.dart`: `prefetchCorridor(List<Geographic>, {bufferMeters})` (`:321`), `sampleElevation(lat, lon)` (`:378`); the screen owns `_demGrid` (`:268-276`).
- `provider/toast_provider.dart`: `ToastMessage({type, icon, text})`, `toastProvider.notifier.add`.

### Back button and iOS swipe-back (the behaviour G6 implements)

| Situation | Android back | iOS swipe from the left edge |
|---|---|---|
| Hike visible, no sheet open | the host's `ChildBackButtonDispatcher` sees that the host `Navigator` cannot pop and calls `minimise()`: the hike hides into the mini bar and the Explore map opens, exactly like the map button (owner decision 2026-11-22). „Termini tura?” is reached only from the Stop button. Returns `true`, so the router underneath never pops | nothing: the screen is the first route of the host `Navigator`, so there is nothing to swipe back to (today it is a `MapPage` with swipe disabled by `PopScope`; same result) |
| Hike visible, a sheet or dialog open (off-trail, SOS, exit sheet, layers…) | `maybePop()` closes the sheet; the hike stays | the sheet's own drag-to-dismiss, as today |
| Hike minimised, router can pop (any pushed page, e.g. trail page over Explore) | the dispatcher returns `false`, so the Router pops that page (normal app behaviour) | normal swipe-back of that page |
| Hike minimised, router at a tab root (`/map`, `/community`, `/saved`, `/profile`) | the dispatcher calls `show()` (back to the hike) and returns `true`. The app is never sent to the background while a hike runs; leaving goes through „Termini tura?” | nothing (tab roots have no swipe-back) |
| No hike | the dispatcher is not registered; behaviour exactly as today | as today |

## Task G6.1: The hike lives above the router (`ActiveNavigationHost`)

**Files:**
- Create: `lib/services/navigation/active_navigation_host.dart`
- Modify: `lib/main.dart` (root builder only, `:939-942`)
- Modify: `lib/provider/router_provider.dart` (`/record` `:551-593`, `/trail/:id/navigate` `:662-684`)
- Modify: `lib/routes/navigation_screen.dart` (members listed under Contract notes)
- Modify: `lib/services/navigation/nav_map_sources_controller.dart` (add `detachStyle()`)
- Test: `test/services/navigation/active_navigation_host_test.dart` (new)
- Test: `test/routes/navigation_screen_host_wiring_test.dart` (new)

**Interfaces:**
- Produces C-11, with the additions listed under Contract notes:
  - `NavHostState`, `ActiveNavSession`, `ActiveNavigationSessionHandle`;
  - `ActiveNavigationHostController`, `activeNavigationHostProvider`, `navHostGoRouterProvider`;
  - the `ActiveNavigationHost` widget, the `NavigationRouteHandoff` widget, `navigationHandoffPage(GoRouterState, Widget)`;
  - `ValueListenable<ActiveNavSession?> sessionListenable` and `renameSession(String)` on the controller (the mini bar needs the trail name, which can arrive after `start`).
- Consumes: `navScreenVisibleProvider` / `navSessionActiveProvider` (G6.2 steps 1–4, done first), and C-8 `displayPosition` (G3).

**Current code:**

```dart
// lib/main.dart:939-942
      builder: (context, child) {
        _registerShortcuts(context);
        return ToastOverlay(child: SessionExpiredListener(child: child!));
      },
```

```dart
// lib/provider/router_provider.dart:662-684 (inside GoRoute '/trail/:id')
            GoRoute(
              path: 'navigate',
              pageBuilder: mapPageBuilder((context, state) {
                final trailId = state.pathParameters['id']!;
                final extra = state.extra;
                if (extra
                    is! (
                      NavigateResponse,
                      ActiveNavigationEntity?,
                      geo.Position?,
                    )) {
                  // extra is lost across process restart / deep-link — fall back.
                  return TrailDetailScreen(id: trailId);
                }
                final (response, resumeSession, seedPosition) = extra;
                return NavigationScreen(
                  id: trailId,
                  response: response,
                  resumeSession: resumeSession,
                  initialPosition: seedPosition,
                );
              }),
            ),
```

```dart
// lib/provider/router_provider.dart:551-593
        GoRoute(
          path: '/record',
          pageBuilder: mapPageBuilder((context, state) {
            // extra: either an ActiveNavigationEntity resume seed when
            // ... (comment unchanged) ...
            final extra = state.extra;
            final resume = extra is ActiveNavigationEntity ? extra : null;
            final center = extra is Map
                ? Geographic(
                    lat: extra['lat'] as double,
                    lon: extra['lon'] as double,
                  )
                // ... (comment unchanged) ...
                : (resume?.breadcrumbPolyline != null
                      ? PolylineUtil.decode(
                          resume!.breadcrumbPolyline!,
                        ).lastOrNull
                      : null);
            final seedPosition = extra is Map
                ? extra['position'] as geo.Position?
                : null;
            final recordingCosting = extra is Map
                ? extra['costing'] as String?
                : null;
            return NavigationScreen(
              id: '',
              response: const NavigateResponse(maneuvers: [], shape: []),
              isRecording: true,
              resumeSession: resume,
              initialCenter: center,
              initialPosition: seedPosition,
              recordingCosting: recordingCosting,
            );
          }),
        ),
```

```dart
// lib/routes/navigation_screen.dart:225-226
class _NavigationScreenState extends ConsumerState<NavigationScreen>
    with WidgetsBindingObserver, TickerProviderStateMixin {
```

```dart
// lib/routes/navigation_screen.dart:429-436 (initState)
    _hibernationContainer = ProviderScope.containerOf(context, listen: false);
    Future.microtask(() {
      if (mounted) {
        ref
            .read(navSessionHibernationProvider.notifier)
            .enterNavigationSession();
      }
    });
```

```dart
// lib/routes/navigation_screen.dart:2823-2828 (dispose)
  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _hibernationContainer
        ?.read(navSessionHibernationProvider.notifier)
        .exitNavigationSession();
```

```dart
// lib/routes/navigation_screen.dart:3076-3089 (_saveRecordedTrack)
      if (context.mounted) {
        context.pushReplacement(
          '/tour/done',
          extra: TourDoneArgs(
            localId: localId,
            originalTrailId: (originalTrail?.id ?? '').isNotEmpty
                ? originalTrail!.id
                : null,
            trailName: draftTrail.name,
            stats: navStats,
            startedAt: startedAt,
            endedAt: endedAt,
            gpxData: draft.expand?.gpxData,
          ),
        );
      }
```

```dart
// lib/routes/navigation_screen.dart:3416-3419 (NavBanner)
                                    onLeaveNavigation: () {
                                      _sessionPersistence.clear();
                                      if (context.mounted) context.pop();
                                    },
```

```dart
// lib/routes/navigation_screen.dart:3693-3699 (_confirmExit)
        case NavExitChoice.exit:
          // Deliberate exit — best-effort clear so no stale resume prompt
          // appears on next launch.
          _sessionPersistence.clear();
          if (context.mounted) {
            context.pop();
          }
```

```dart
// lib/routes/navigation_screen.dart:3184-3186 (build, breadcrumb listener)
      if (prev?.breadcrumbLength == next.breadcrumbLength) return;
      if (!_uiVisible) return;
      _mapSources.pushBreadcrumbSources(next.breadcrumb);
```

```dart
// lib/routes/navigation_screen.dart:3270-3311 (build, first Stack child; abridged at the end)
                children: [
                  Listener(
                    onPointerDown: (_) => _activePointers++,
                    onPointerUp: (_) =>
                        _activePointers = (_activePointers - 1).clamp(0, 10),
                    onPointerCancel: (_) =>
                        _activePointers = (_activePointers - 1).clamp(0, 10),
                    child: ml.MapLibreMap(
                      options: _mapOptions ??= ml.MapOptions(
                        initStyle: styleJson,
                        initCenter:
                            widget.initialCenter ??
                            (widget.response.shapeAsGeographic.isNotEmpty
                                ? widget.response.shapeAsGeographic.first
                                : const ml.Geographic(lat: 0, lon: 0)),
                        initZoom: 15,
                        // ...
                      ),
                      onMapCreated: (controller) {
                        _controller = controller;
                        // ...
```

### Steps

- [ ] **Step 1: Write the failing host test.**

Create `test/services/navigation/active_navigation_host_test.dart`:

```dart
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:wanderer/i18n/app_localizations.dart';
import 'package:wanderer/provider/nav_session_hibernation_provider.dart';
import 'package:wanderer/services/navigation/active_navigation_host.dart';

class _Counters {
  int created = 0;
  int disposed = 0;
  int mapsCreated = 0;
  int mapsDisposed = 0;
  int exitRequests = 0;
}

/// Stands in for NavigationScreen: same PopScope, a "map" that exists only
/// while the hike is visible, and a sheet opened on the root navigator.
class _FakeNavScreen extends ConsumerStatefulWidget {
  const _FakeNavScreen({required this.counters, this.label = 'NAV'});
  final _Counters counters;
  final String label;

  @override
  ConsumerState<_FakeNavScreen> createState() => _FakeNavScreenState();
}

class _FakeNavScreenState extends ConsumerState<_FakeNavScreen> {
  @override
  void initState() {
    super.initState();
    widget.counters.created++;
  }

  @override
  void dispose() {
    widget.counters.disposed++;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final visible = ref.watch(navScreenVisibleProvider);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) widget.counters.exitRequests++;
      },
      child: Scaffold(
        body: Column(
          children: [
            Text(widget.label),
            if (visible) _FakeMap(counters: widget.counters),
            if (GoRouter.maybeOf(context) != null) const Text('HAS ROUTER'),
            ElevatedButton(
              onPressed: () => showModalBottomSheet<void>(
                context: context,
                useRootNavigator: true,
                builder: (_) => const SizedBox(height: 80, child: Text('SHEET')),
              ),
              child: const Text('OPEN SHEET'),
            ),
          ],
        ),
      ),
    );
  }
}

class _FakeMap extends StatefulWidget {
  const _FakeMap({required this.counters});
  final _Counters counters;

  @override
  State<_FakeMap> createState() => _FakeMapState();
}

class _FakeMapState extends State<_FakeMap> {
  @override
  void initState() {
    super.initState();
    widget.counters.mapsCreated++;
  }

  @override
  void dispose() {
    widget.counters.mapsDisposed++;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const Text('FAKE MAP');
}

const _session = ActiveNavSession(
  trailId: 't1',
  trailName: 'Trail One',
  isRecordingOnly: false,
);

Future<(GoRouter, ProviderContainer)> _pumpApp(
  WidgetTester tester,
  _Counters handoffCounters,
) async {
  final router = GoRouter(
    initialLocation: '/map',
    routes: [
      GoRoute(
        path: '/map',
        builder: (_, _) => const Scaffold(body: Text('MAP')),
      ),
      GoRoute(
        path: '/other',
        builder: (_, _) => const Scaffold(body: Text('OTHER')),
      ),
      GoRoute(
        path: '/nav',
        pageBuilder: (context, state) => navigationHandoffPage(
          state,
          NavigationRouteHandoff(
            session: _session,
            screenBuilder: (_) => _FakeNavScreen(counters: handoffCounters),
          ),
        ),
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [navHostGoRouterProvider.overrideWithValue(router)],
      child: MaterialApp.router(
        routerConfig: router,
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => ActiveNavigationHost(child: child!),
      ),
    ),
  );
  await tester.pump();
  final container = ProviderScope.containerOf(
    tester.element(find.byType(ActiveNavigationHost)),
  );
  return (router, container);
}

/// Three frames: state change, post-frame registrations, their rebuilds.
Future<void> _frames(WidgetTester tester) async {
  await tester.pump();
  await tester.pump();
  await tester.pump();
}

void main() {
  testWidgets('start shows the hike over the router and hides the map tab', (
    tester,
  ) async {
    final c = _Counters();
    final (_, container) = await _pumpApp(tester, _Counters());
    container
        .read(activeNavigationHostProvider.notifier)
        .start(_session, (_) => _FakeNavScreen(counters: c));
    await _frames(tester);

    expect(container.read(activeNavigationHostProvider), NavHostState.visible);
    expect(container.read(navSessionActiveProvider), isTrue);
    expect(container.read(navScreenVisibleProvider), isTrue);
    expect(find.text('NAV'), findsOneWidget);
    expect(find.text('FAKE MAP'), findsOneWidget);
    expect(find.text('HAS ROUTER'), findsOneWidget);
    expect(find.text('MAP'), findsNothing); // router slot is offstage
    expect(find.text('MAP', skipOffstage: false), findsOneWidget);
  });

  testWidgets('minimise keeps the same State, drops the map, shows the tab', (
    tester,
  ) async {
    final c = _Counters();
    final (_, container) = await _pumpApp(tester, _Counters());
    final host = container.read(activeNavigationHostProvider.notifier);
    host.start(_session, (_) => _FakeNavScreen(counters: c));
    await _frames(tester);
    final stateBefore = tester.state(find.byType(_FakeNavScreen));

    host.minimise(openMainMap: false);
    await _frames(tester);

    expect(container.read(activeNavigationHostProvider), NavHostState.minimised);
    expect(container.read(navSessionActiveProvider), isTrue);
    expect(container.read(navScreenVisibleProvider), isFalse);
    expect(find.text('MAP'), findsOneWidget);
    expect(find.text('NAV'), findsNothing);
    expect(
      tester.state(find.byType(_FakeNavScreen, skipOffstage: false)),
      same(stateBefore),
    );
    expect(c.created, 1);
    expect(c.disposed, 0);
    expect(c.mapsCreated, 1);
    expect(c.mapsDisposed, 1);

    host.show();
    await _frames(tester);

    expect(find.text('NAV'), findsOneWidget);
    expect(find.text('FAKE MAP'), findsOneWidget);
    expect(tester.state(find.byType(_FakeNavScreen)), same(stateBefore));
    expect(c.created, 1);
    expect(c.mapsCreated, 2);
  });

  testWidgets('minimise() with the default opens the main map', (tester) async {
    final c = _Counters();
    final (router, container) = await _pumpApp(tester, _Counters());
    router.go('/other');
    await _frames(tester);
    final host = container.read(activeNavigationHostProvider.notifier);
    host.start(_session, (_) => _FakeNavScreen(counters: c));
    await _frames(tester);

    host.minimise();
    await _frames(tester);

    expect(find.text('MAP'), findsOneWidget);
    expect(find.text('OTHER'), findsNothing);
  });

  testWidgets('end disposes the screen and clears both flags', (tester) async {
    final c = _Counters();
    final (_, container) = await _pumpApp(tester, _Counters());
    final host = container.read(activeNavigationHostProvider.notifier);
    host.start(_session, (_) => _FakeNavScreen(counters: c));
    await _frames(tester);

    host.end();
    await _frames(tester);

    expect(container.read(activeNavigationHostProvider), NavHostState.none);
    expect(container.read(navSessionActiveProvider), isFalse);
    expect(container.read(navScreenVisibleProvider), isFalse);
    expect(host.session, isNull);
    expect(c.disposed, 1);
    expect(find.text('NAV', skipOffstage: false), findsNothing);
    expect(find.text('MAP'), findsOneWidget);
  });

  testWidgets('a second start while a hike exists only shows the first one', (
    tester,
  ) async {
    final first = _Counters();
    final second = _Counters();
    final (_, container) = await _pumpApp(tester, _Counters());
    final host = container.read(activeNavigationHostProvider.notifier);
    host.start(_session, (_) => _FakeNavScreen(counters: first));
    await _frames(tester);
    host.minimise(openMainMap: false);
    await _frames(tester);

    host.start(
      _session,
      (_) => _FakeNavScreen(counters: second, label: 'SECOND'),
    );
    await _frames(tester);

    expect(container.read(activeNavigationHostProvider), NavHostState.visible);
    expect(find.text('NAV'), findsOneWidget);
    expect(find.text('SECOND', skipOffstage: false), findsNothing);
    expect(second.created, 0);
  });

  testWidgets('a start after end builds a fresh State', (tester) async {
    final first = _Counters();
    final second = _Counters();
    final (_, container) = await _pumpApp(tester, _Counters());
    final host = container.read(activeNavigationHostProvider.notifier);
    host.start(_session, (_) => _FakeNavScreen(counters: first));
    await _frames(tester);
    host.end();
    await _frames(tester);

    host.start(_session, (_) => _FakeNavScreen(counters: second));
    await _frames(tester);

    expect(first.disposed, 1);
    expect(second.created, 1);
    expect(host.generation, 2);
  });

  testWidgets('back while visible hides the hike and opens the main map', (
    tester,
  ) async {
    final c = _Counters();
    final (router, container) = await _pumpApp(tester, _Counters());
    router.go('/other');
    await _frames(tester);
    final host = container.read(activeNavigationHostProvider.notifier);
    host.start(_session, (_) => _FakeNavScreen(counters: c));
    await _frames(tester);

    final handled = await tester.binding.handlePopRoute();
    await _frames(tester);

    expect(handled, isTrue);
    expect(c.exitRequests, 0); // „Termini tura?” is on the Stop button only
    expect(c.disposed, 0); // the hike keeps running
    expect(
      container.read(activeNavigationHostProvider),
      NavHostState.minimised,
    );
    expect(find.text('MAP'), findsOneWidget);
  });

  testWidgets('back while visible closes an open sheet first', (tester) async {
    final c = _Counters();
    final (_, container) = await _pumpApp(tester, _Counters());
    container
        .read(activeNavigationHostProvider.notifier)
        .start(_session, (_) => _FakeNavScreen(counters: c));
    await _frames(tester);

    await tester.tap(find.text('OPEN SHEET'));
    await tester.pumpAndSettle();
    expect(find.text('SHEET'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(find.text('SHEET'), findsNothing);
    expect(c.exitRequests, 0);
  });

  testWidgets('back while minimised pops the router, then returns to the hike', (
    tester,
  ) async {
    final c = _Counters();
    final (router, container) = await _pumpApp(tester, _Counters());
    final host = container.read(activeNavigationHostProvider.notifier);
    host.start(_session, (_) => _FakeNavScreen(counters: c));
    await _frames(tester);
    host.minimise(openMainMap: false);
    await _frames(tester);
    router.push('/other');
    await _frames(tester);

    await tester.binding.handlePopRoute();
    await _frames(tester);
    expect(find.text('MAP'), findsOneWidget);
    expect(container.read(activeNavigationHostProvider), NavHostState.minimised);

    await tester.binding.handlePopRoute();
    await _frames(tester);
    expect(container.read(activeNavigationHostProvider), NavHostState.visible);
    expect(find.text('NAV'), findsOneWidget);
  });

  testWidgets('a router push while the hike is visible minimises it', (
    tester,
  ) async {
    final c = _Counters();
    final (router, container) = await _pumpApp(tester, _Counters());
    container
        .read(activeNavigationHostProvider.notifier)
        .start(_session, (_) => _FakeNavScreen(counters: c));
    await _frames(tester);

    router.push('/other');
    await _frames(tester);

    expect(container.read(activeNavigationHostProvider), NavHostState.minimised);
    expect(find.text('OTHER'), findsOneWidget);
    expect(c.disposed, 0);
  });

  testWidgets('the navigate route hands the session to the host and pops', (
    tester,
  ) async {
    final handoff = _Counters();
    final (router, container) = await _pumpApp(tester, handoff);

    router.push('/nav');
    await _frames(tester);

    expect(container.read(activeNavigationHostProvider), NavHostState.visible);
    expect(handoff.created, 1);
    expect(router.canPop(), isFalse); // the handoff page removed itself
    expect(
      container.read(activeNavigationHostProvider.notifier).session?.trailId,
      't1',
    );

    container
        .read(activeNavigationHostProvider.notifier)
        .minimise(openMainMap: false);
    await _frames(tester);
    expect(find.text('MAP'), findsOneWidget);
  });
}
```

- [ ] **Step 2: Run it and watch it fail.**

Run: `cd app && flutter test test/services/navigation/active_navigation_host_test.dart`
Expected: FAIL to compile with `Target of URI doesn't exist: 'package:wanderer/services/navigation/active_navigation_host.dart'`.

- [ ] **Step 3: Write the host.**

Create `lib/services/navigation/active_navigation_host.dart`:

```dart
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:wanderer/provider/router_provider.dart';
import 'package:wanderer/services/navigation/nav_track_progress_controller.dart'
    show DisplayPosition;
import 'package:wanderer/util/navigation/eta_calculator.dart'
    show NavTrackPoint;

/// none = no hike; visible = the hike covers the app; minimised = the hike
/// keeps running offstage (no native map) while the router is shown.
enum NavHostState { none, visible, minimised }

class ActiveNavSession {
  const ActiveNavSession({
    required this.trailId,
    required this.trailName,
    required this.isRecordingOnly,
  });

  final String? trailId; // null for a free recording
  final String trailName; // '' until the trail model loads
  final bool isRecordingOnly;

  ActiveNavSession copyWith({String? trailId, String? trailName}) =>
      ActiveNavSession(
        trailId: trailId ?? this.trailId,
        trailName: trailName ?? this.trailName,
        isRecordingOnly: isRecordingOnly,
      );
}

/// What the host needs from the live NavigationScreen. Implemented by
/// `_NavigationScreenState`; bound with [ActiveNavigationHostController.attach].
abstract interface class ActiveNavigationSessionHandle {
  /// C-8 (G3): where the hike draws the dot. Null before the first fix.
  ValueListenable<DisplayPosition?> get displayPosition;

  /// Remaining metres while navigating, walked metres while recording.
  ValueListenable<double?> get miniBarDistanceM;

  /// G6.4. Returns true when the new route is active.
  Future<bool> switchToTrail({
    required String trailId,
    required String trailName,
    required List<NavTrackPoint> trailPoints,
  });
}

/// The router the host uses for `go('/map')`, `push('/tour/done')` and the
/// back-button dispatcher. Overridden in widget tests with a small GoRouter.
final navHostGoRouterProvider = Provider<GoRouter>(
  (ref) => ref.watch(routerProvider),
);

final activeNavigationHostProvider =
    NotifierProvider<ActiveNavigationHostController, NavHostState>(
      ActiveNavigationHostController.new,
    );

class ActiveNavigationHostController extends Notifier<NavHostState> {
  WidgetBuilder? _screenBuilder;
  int _generation = 0;
  final ValueNotifier<ActiveNavSession?> _session =
      ValueNotifier<ActiveNavSession?>(null);
  final ValueNotifier<ActiveNavigationSessionHandle?> _handle =
      ValueNotifier<ActiveNavigationSessionHandle?>(null);

  @override
  NavHostState build() {
    ref.onDispose(() {
      _session.dispose();
      _handle.dispose();
    });
    return NavHostState.none;
  }

  ActiveNavSession? get session => _session.value;
  ValueListenable<ActiveNavSession?> get sessionListenable => _session;
  WidgetBuilder? get screenBuilder => _screenBuilder;
  int get generation => _generation;
  ActiveNavigationSessionHandle? get handle => _handle.value;
  ValueListenable<ActiveNavigationSessionHandle?> get handleListenable =>
      _handle;

  /// Starts a hike. While one already exists (visible or minimised) this
  /// only brings it back: there is never more than one live NavigationScreen.
  void start(ActiveNavSession session, WidgetBuilder screenBuilder) {
    if (state != NavHostState.none) {
      show();
      return;
    }
    _session.value = session;
    _screenBuilder = screenBuilder;
    _generation++;
    state = NavHostState.visible;
  }

  /// Hides the hike; it keeps running. [openMainMap] = the map button
  /// (go to the Explore map); false = something else (a pushed route, a
  /// test) decides what the router shows.
  void minimise({bool openMainMap = true}) {
    if (state != NavHostState.visible) return;
    state = NavHostState.minimised;
    if (openMainMap) ref.read(navHostGoRouterProvider).go('/map');
  }

  void show() {
    if (state == NavHostState.minimised) state = NavHostState.visible;
  }

  /// Ends the hike: the screen is disposed on the next frame.
  void end() {
    if (state == NavHostState.none) return;
    final h = _handle.value;
    if (h != null) detach(h);
    _screenBuilder = null;
    _session.value = null;
    state = NavHostState.none;
  }

  void attach(ActiveNavigationSessionHandle handle) {
    if (state == NavHostState.none) return;
    _handle.value = handle;
  }

  void detach(ActiveNavigationSessionHandle handle) {
    if (!identical(_handle.value, handle)) return;
    _handle.value = null;
  }

  /// The screen calls this when the trail name loads (start passes '').
  void renameSession(String trailName) {
    final s = _session.value;
    if (s == null || trailName.isEmpty || s.trailName == trailName) return;
    _session.value = s.copyWith(trailName: trailName);
  }

  /// G6.4: delegates to the live screen; on success the session follows the
  /// new trail and the hike is shown.
  Future<bool> switchTrail({
    required String trailId,
    required String trailName,
    required List<NavTrackPoint> trailPoints,
  }) async {
    final h = _handle.value;
    final s = _session.value;
    if (h == null || s == null || s.isRecordingOnly) return false;
    final ok = await h.switchToTrail(
      trailId: trailId,
      trailName: trailName,
      trailPoints: trailPoints,
    );
    if (ok && _session.value != null) {
      _session.value = s.copyWith(trailId: trailId, trailName: trailName);
      show();
    }
    return ok;
  }
}

/// Mounted once in `MaterialApp.router(builder:)`, around the Router output.
/// The tree shape never changes (router slot, host slot, mini-bar slot), so
/// neither the router subtree nor the hike's State is ever re-created by a
/// visibility change.
class ActiveNavigationHost extends ConsumerStatefulWidget {
  const ActiveNavigationHost({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<ActiveNavigationHost> createState() =>
      _ActiveNavigationHostState();
}

class _ActiveNavigationHostState extends ConsumerState<ActiveNavigationHost> {
  GlobalKey<NavigatorState> _navKey = GlobalKey<NavigatorState>();
  int _navKeyGeneration = -1;
  GoRouter? _router;
  ChildBackButtonDispatcher? _back;

  /// Router location recorded one frame after the hike became visible. Any
  /// different location while still visible means someone pushed or went
  /// somewhere (an SOS alert, a share link, a sheet's link): the hike then
  /// minimises so that page is seen.
  String? _baseline;

  @override
  void initState() {
    super.initState();
    ref.listenManual<NavHostState>(
      activeNavigationHostProvider,
      (_, next) => _onHostState(next),
    );
  }

  @override
  void dispose() {
    _router?.routerDelegate.removeListener(_onRouteChanged);
    _removeBack();
    super.dispose();
  }

  void _bindRouter(GoRouter router) {
    if (identical(_router, router)) return;
    _router?.routerDelegate.removeListener(_onRouteChanged);
    _removeBack();
    _router = router;
    router.routerDelegate.addListener(_onRouteChanged);
    _onHostState(ref.read(activeNavigationHostProvider));
  }

  String _signature() {
    final cfg = _router!.routerDelegate.currentConfiguration;
    return '${cfg.uri}|${cfg.matches.length}';
  }

  void _onHostState(NavHostState next) {
    switch (next) {
      case NavHostState.none:
        _baseline = null;
        _removeBack();
      case NavHostState.minimised:
        _baseline = null;
        _ensureBack();
      case NavHostState.visible:
        _baseline = null;
        _ensureBack();
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || _router == null) return;
          if (ref.read(activeNavigationHostProvider) == NavHostState.visible) {
            _baseline = _signature();
          }
        });
    }
  }

  void _onRouteChanged() {
    final base = _baseline;
    if (base == null || _router == null) return;
    if (ref.read(activeNavigationHostProvider) != NavHostState.visible) return;
    if (_signature() == base) return;
    ref
        .read(activeNavigationHostProvider.notifier)
        .minimise(openMainMap: false);
  }

  /// Registered after a frame: `takePriority` needs the Router's own
  /// callback to be registered on the root dispatcher already.
  void _ensureBack() {
    if (_back != null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final router = _router;
      if (!mounted || _back != null || router == null) return;
      if (ref.read(activeNavigationHostProvider) == NavHostState.none) return;
      final dispatcher = router.backButtonDispatcher
          .createChildBackButtonDispatcher();
      dispatcher.addCallback(_onBack);
      dispatcher.takePriority();
      _back = dispatcher;
    });
  }

  void _removeBack() {
    final dispatcher = _back;
    if (dispatcher == null) return;
    dispatcher.removeCallback(_onBack);
    _back = null;
  }

  Future<bool> _onBack() async {
    final hostState = ref.read(activeNavigationHostProvider);
    if (hostState == NavHostState.visible) {
      // An open sheet or dialog is closed first. With nothing to close, Back
      // hides the hike like the map button does (owner decision 2026-11-22);
      // „Termini tura?” stays on the Stop button. Never falls through to the
      // router.
      final nav = _navKey.currentState;
      if (nav != null && nav.canPop()) {
        await nav.maybePop();
      } else {
        ref.read(activeNavigationHostProvider.notifier).minimise();
      }
      return true;
    }
    if (hostState == NavHostState.minimised &&
        !(_router?.canPop() ?? true)) {
      ref.read(activeNavigationHostProvider.notifier).show();
      return true;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final router = ref.watch(navHostGoRouterProvider);
    _bindRouter(router);
    final hostState = ref.watch(activeNavigationHostProvider);
    final controller = ref.read(activeNavigationHostProvider.notifier);
    final visible = hostState == NavHostState.visible;
    final builder = controller.screenBuilder;
    final generation = controller.generation;
    if (generation != _navKeyGeneration) {
      // A fresh key per hike: reusing one GlobalKey across generations
      // would re-parent the old Navigator (and the old screen) into the new
      // subtree.
      _navKey = GlobalKey<NavigatorState>(debugLabel: 'nav-host-$generation');
      _navKeyGeneration = generation;
    }
    final mediaQuery = MediaQuery.of(context);

    return Stack(
      fit: StackFit.expand,
      children: [
        KeyedSubtree(
          key: const ValueKey('nav-host-router-slot'),
          child: MediaQuery(
            data: mediaQuery, // G6.3 adds the mini-bar inset here
            child: TickerMode(
              enabled: !visible,
              child: ExcludeSemantics(
                excluding: visible,
                child: Offstage(offstage: visible, child: widget.child),
              ),
            ),
          ),
        ),
        KeyedSubtree(
          key: ValueKey('nav-host-$generation'),
          child: builder == null
              ? const SizedBox.shrink()
              : Offstage(
                  offstage: !visible,
                  child: TickerMode(
                    enabled: visible,
                    child: InheritedGoRouter(
                      goRouter: router,
                      child: HeroControllerScope.none(
                        child: Navigator(
                          key: _navKey,
                          onGenerateInitialRoutes: (_, _) => [
                            PageRouteBuilder<void>(
                              settings: const RouteSettings(name: 'nav-host'),
                              transitionDuration: Duration.zero,
                              reverseTransitionDuration: Duration.zero,
                              pageBuilder: (context, _, _) => builder(context),
                            ),
                          ],
                          onGenerateRoute: (_) => null,
                        ),
                      ),
                    ),
                  ),
                ),
        ),
        const Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: SizedBox.shrink(), // G6.3: NavMiniBar
        ),
      ],
    );
  }
}

/// The page `/trail/:id/navigate` and `/record` now return: transparent,
/// no animation, and gone after one frame.
Page<void> navigationHandoffPage(GoRouterState state, Widget child) =>
    CustomTransitionPage<void>(
      key: state.pageKey,
      opaque: false,
      barrierDismissible: false,
      transitionDuration: Duration.zero,
      reverseTransitionDuration: Duration.zero,
      transitionsBuilder: (_, _, _, child) => child,
      child: child,
    );

/// Hands a session over to the host, then removes its own page so Back from
/// the page underneath (trail page, recorder setup) still works.
class NavigationRouteHandoff extends ConsumerStatefulWidget {
  const NavigationRouteHandoff({
    super.key,
    required this.session,
    required this.screenBuilder,
  });

  final ActiveNavSession session;
  final WidgetBuilder screenBuilder;

  @override
  ConsumerState<NavigationRouteHandoff> createState() =>
      _NavigationRouteHandoffState();
}

class _NavigationRouteHandoffState
    extends ConsumerState<NavigationRouteHandoff> {
  bool _done = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _handOff());
  }

  void _handOff() {
    if (_done || !mounted) return;
    _done = true;
    final router = GoRouter.of(context);
    if (router.canPop()) {
      router.pop();
    } else {
      router.go('/map');
    }
    ref
        .read(activeNavigationHostProvider.notifier)
        .start(widget.session, widget.screenBuilder);
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
```

Notes for this file:
- The `(_, _)` wildcard parameters are fine: the app's SDK constraint is `^3.13.0`, and the repo already uses them (`provider/trail/trail_download_state_provider.dart:255`).
- `routerProvider` is the generated provider in `provider/router_provider.dart`. The import cycle (router → host → router) is legal Dart.

- [ ] **Step 4: Mount the host in the root builder.**

`lib/main.dart:939-942`, before:

```dart
      builder: (context, child) {
        _registerShortcuts(context);
        return ToastOverlay(child: SessionExpiredListener(child: child!));
      },
```

after:

```dart
      builder: (context, child) {
        _registerShortcuts(context);
        return ToastOverlay(
          child: SessionExpiredListener(
            child: ActiveNavigationHost(child: child!),
          ),
        );
      },
```

Add `import 'package:wanderer/services/navigation/active_navigation_host.dart';` to the imports of `main.dart`. Toasts stay above the hike, because `ToastOverlay` stays outermost.

- [ ] **Step 5: Run the host test.**

Run: `cd app && flutter test test/services/navigation/active_navigation_host_test.dart`
Expected: PASS (11 tests).

- [ ] **Step 6: Hand the routes over to the host.**

`lib/provider/router_provider.dart:662-684`, after:

```dart
            GoRoute(
              path: 'navigate',
              pageBuilder: (context, state) {
                final trailId = state.pathParameters['id']!;
                final extra = state.extra;
                if (extra
                    is! (
                      NavigateResponse,
                      ActiveNavigationEntity?,
                      geo.Position?,
                    )) {
                  // extra is lost across process restart / deep-link — fall back.
                  return mapPageBuilder(
                    (context, state) => TrailDetailScreen(id: trailId),
                  )(context, state);
                }
                final (response, resumeSession, seedPosition) = extra;
                // G6: the hike lives in ActiveNavigationHost, above the
                // router. This page only hands the session over and pops.
                return navigationHandoffPage(
                  state,
                  NavigationRouteHandoff(
                    session: ActiveNavSession(
                      trailId: trailId,
                      trailName: '',
                      isRecordingOnly: false,
                    ),
                    screenBuilder: (_) => NavigationScreen(
                      id: trailId,
                      response: response,
                      resumeSession: resumeSession,
                      initialPosition: seedPosition,
                    ),
                  ),
                );
              },
            ),
```

`lib/provider/router_provider.dart:551-593`: change `pageBuilder: mapPageBuilder((context, state) {` to `pageBuilder: (context, state) {`, and the closing `}),` of that builder to `},`. Keep every line that computes `extra`, `resume`, `center`, `seedPosition` and `recordingCosting` as it is. Replace only the final `return NavigationScreen(…);` with:

```dart
            return navigationHandoffPage(
              state,
              NavigationRouteHandoff(
                session: const ActiveNavSession(
                  trailId: null,
                  trailName: '',
                  isRecordingOnly: true,
                ),
                screenBuilder: (_) => NavigationScreen(
                  id: '',
                  response: const NavigateResponse(maneuvers: [], shape: []),
                  isRecording: true,
                  resumeSession: resume,
                  initialCenter: center,
                  initialPosition: seedPosition,
                  recordingCosting: recordingCosting,
                ),
              ),
            );
```

Add `import 'package:wanderer/services/navigation/active_navigation_host.dart';`. Do not change any `main.dart` resume call site: `_pushNavigationResume` and `_pushRecordingResume` still push these locations, and the handoff starts a **visible** hike (a restored hike always opens visible).

- [ ] **Step 7: Write the failing source-wiring test for the screen.**

`NavigationScreen` is too heavy to pump (`test/routes/navigation_screen_safety_wiring_test.dart:5`), so this test reads the source, the same way that test does. Create `test/routes/navigation_screen_host_wiring_test.dart`:

```dart
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

final _screen = File('lib/routes/navigation_screen.dart').readAsStringSync();
final _router = File('lib/provider/router_provider.dart').readAsStringSync();
final _mapSources = File(
  'lib/services/navigation/nav_map_sources_controller.dart',
).readAsStringSync();

/// Body of the first method whose declaration contains [signature]
/// (from the signature to the matching closing brace).
String _method(String source, String signature) {
  final start = source.indexOf(signature);
  expect(start, isNot(-1), reason: 'missing: $signature');
  final open = source.indexOf('{', start);
  var depth = 0;
  for (var i = open; i < source.length; i++) {
    if (source[i] == '{') depth++;
    if (source[i] == '}') {
      depth--;
      if (depth == 0) return source.substring(start, i + 1);
    }
  }
  fail('unbalanced braces after $signature');
}

void main() {
  test('the screen never pops or replaces a router route', () {
    expect(_screen.contains('context.pop('), isFalse);
    expect(_screen.contains('pushReplacement('), isFalse);
    expect(_screen.contains("push('/tour/done'"), isTrue);
  });

  test('the screen is a session handle and binds to the host', () {
    expect(_screen.contains('implements ActiveNavigationSessionHandle'), isTrue);
    expect(_screen.contains('.attach(this)'), isTrue);
    expect(_screen.contains('.detach(this)'), isTrue);
    expect(_screen.contains('navSessionHibernation'), isFalse);
    expect(_screen.contains('_hibernationContainer'), isFalse);
  });

  test('hiding drops the native map and its style', () {
    final body = _method(_screen, 'void _onHostVisibilityChanged(');
    expect(body.contains('_mapSources.detachStyle()'), isTrue);
    expect(body.contains('_controller = null'), isTrue);
    expect(body.contains('_pendingStyle = null'), isTrue);
    expect(body.contains('_mapOptions = null'), isTrue);
    expect(body.contains('_activePointers = 0'), isTrue);
    expect(body.contains('_syncCompassSamplingRate()'), isTrue);
    expect(_screen.contains("ValueKey('nav-map-slot')"), isTrue);
    expect(_screen.contains('_hostVisible'), isTrue);
  });

  test('map work is gated on the map being shown, the hike is not', () {
    expect(_screen.contains('isUiVisible: () => _mapShown'), isTrue);
    expect(_screen.contains('if (!_mapShown) return;'), isTrue);
    final compass = _method(_screen, 'void _syncCompassSamplingRate(');
    expect(compass.contains('uiVisible: _mapShown'), isTrue);
    final alert = _method(_screen, 'void _onOffTrailAlertWithSide(');
    expect(alert.contains('if (_mapShown)'), isTrue);
    expect(alert.contains('_hostController?.show()'), isTrue);
    final action = _method(_screen, 'void _onOffTrailNotificationAction(');
    expect(action.contains('_hostController?.show()'), isTrue);
  });

  test('both exits end the hosted session', () {
    final exit = _method(_screen, 'void _confirmExit(');
    expect(exit.contains('_endHostedSession()'), isTrue);
    final end = _method(_screen, 'void _endHostedSession(');
    expect(end.contains('.end()'), isTrue);
  });

  test('the routes hand over instead of building the screen as a page', () {
    expect(_router.contains('NavigationRouteHandoff('), isTrue);
    expect('navigationHandoffPage('.allMatches(_router).length, 2);
  });

  test('the map sources controller can forget a destroyed style', () {
    final body = _method(_mapSources, 'void detachStyle(');
    expect(body.contains('_loadedStyle = null'), isTrue);
  });
}
```

Run: `cd app && flutter test test/routes/navigation_screen_host_wiring_test.dart`
Expected: FAIL. The `context.pop(`, `implements ActiveNavigationSessionHandle`, `_onHostVisibilityChanged` and `detachStyle` checks fail. The router check already passes after step 6.

- [ ] **Step 8: Add `detachStyle()` to `NavMapSourcesController`.**

In `lib/services/navigation/nav_map_sources_controller.dart`, add this method directly after `beginStyleLoad` (`:327`):

```dart
  /// The native map was destroyed (G6: hike minimised). Forget its style so
  /// no push falls back to a dead StyleController; the next map's
  /// [beginStyleLoad] + init* calls re-add everything.
  void detachStyle() {
    _loadedStyle = null;
    _trailLayerAdded = false;
  }
```

Both fields exist (`nav_map_sources_controller.dart:47-48`). Leave every other line of this file unchanged.

- [ ] **Step 9: Edit `navigation_screen.dart`, the hosting part.**

9a. Imports: add

```dart
import 'package:flutter/foundation.dart' show ValueListenable, ValueNotifier;
import 'package:wanderer/services/navigation/active_navigation_host.dart';
import 'package:wanderer/util/navigation/eta_calculator.dart' show NavTrackPoint;
```

Then:
- merge the new `show` names into the existing `flutter/foundation.dart` import (`:8`) instead of adding a second one;
- skip `eta_calculator.dart` if it is already imported without a `show` clause;
- remove `import 'package:wanderer/provider/nav_session_hibernation_provider.dart';` **only if** `flutter analyze` reports it unused after G6.2 step 3. That file still exports `navScreenVisibleProvider`, which this screen uses.

9b. Class declaration (`:225-226`), before → after:

```dart
class _NavigationScreenState extends ConsumerState<NavigationScreen>
    with WidgetsBindingObserver, TickerProviderStateMixin {
```

```dart
class _NavigationScreenState extends ConsumerState<NavigationScreen>
    with WidgetsBindingObserver, TickerProviderStateMixin
    implements ActiveNavigationSessionHandle {
```

9c. Fields. Remove `ProviderContainer? _hibernationContainer;` (`:366`), and add directly below `int _activePointers = 0;` (`:389`):

```dart
  // ── G6: hosted above the router ─────────────────────────────────────────
  /// Cached in initState: `ref` must not be used in dispose.
  ActiveNavigationHostController? _hostController;

  /// False while the hike is minimised: no MapLibreMap is built.
  bool _hostVisible = true;

  /// The native map exists and is on screen. Gates map pushes, the compass
  /// and opening sheets; the hike itself (GPS, ETA, group, SSE) keeps using
  /// [_uiVisible] only.
  bool get _mapShown => _uiVisible && _hostVisible;

  /// Set once the first native map was created; a re-created map then opens
  /// at the current position instead of the trail start.
  bool _mapCreatedOnce = false;

  final ValueNotifier<double?> _miniBarDistanceM = ValueNotifier<double?>(
    null,
  );
```

9d. `_mapSources` construction (`:398-406`): change only `isUiVisible: () => _uiVisible,` to `isUiVisible: () => _mapShown,`.

9e. `initState`, replace `:429-436` (the `_hibernationContainer` line and its microtask) with:

```dart
    _hostController = ref.read(activeNavigationHostProvider.notifier);
    _hostVisible =
        ref.read(activeNavigationHostProvider) != NavHostState.minimised;
    ref.listenManual<bool>(
      navScreenVisibleProvider,
      (_, visible) => _onHostVisibilityChanged(visible),
    );
    Future.microtask(() {
      if (mounted) _hostController?.attach(this);
    });
```

9f. `dispose`, replace `:2826-2828` with:

```dart
    _hostController?.detach(this);
    _miniBarDistanceM.dispose();
```

9g. New members, placed directly after `_currentGeoFix()` (`:1174`):

```dart
  // ── G6: ActiveNavigationSessionHandle ──────────────────────────────────
  @override
  ValueListenable<DisplayPosition?> get displayPosition =>
      _trackProgress.displayPosition;

  @override
  ValueListenable<double?> get miniBarDistanceM => _miniBarDistanceM;

  @override
  Future<bool> switchToTrail({
    required String trailId,
    required String trailName,
    required List<NavTrackPoint> trailPoints,
  }) async => false; // G6.4 replaces this body

  void _onHostVisibilityChanged(bool visible) {
    if (!mounted || visible == _hostVisible) return;
    if (!visible) {
      // The MapLibreMap leaves the tree in the rebuild below; forget it now
      // so camera follow and source pushes stop touching it.
      _mapSources.detachStyle();
      _controller = null;
      _pendingStyle = null;
      _mapOptions = null;
      _activePointers = 0;
    }
    setState(() => _hostVisible = visible);
    _syncCompassSamplingRate();
    if (visible &&
        _uiVisible &&
        _pendingOpenOffTrailSheetOnResume &&
        _trackProgress.isOffTrailAlerting) {
      _pendingOpenOffTrailSheetOnResume = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _mapShown && _trackProgress.isOffTrailAlerting) {
          unawaited(_openOffTrailSheet());
        }
      });
    }
  }

  ml.Geographic _mapInitCenter() {
    if (_mapCreatedOnce) {
      final fix = _currentGeoFix();
      if (fix != null) return fix;
    }
    return widget.initialCenter ??
        (widget.response.shapeAsGeographic.isNotEmpty
            ? widget.response.shapeAsGeographic.first
            : const ml.Geographic(lat: 0, lon: 0));
  }

  /// Both exits („Termini tura?” → Ieși, and the banner's leave action).
  void _endHostedSession() {
    final host = _hostController;
    if (host != null && host.session != null) {
      host.end();
      return;
    }
    // Not hosted (never expected after G6.1): leave like a normal page.
    final navigator = Navigator.maybeOf(context);
    if (navigator != null && navigator.canPop()) navigator.pop();
  }
```

`DisplayPosition` comes from `nav_track_progress_controller.dart`, which the screen already imports. If that import has a `show` clause, add `DisplayPosition` to it.

9h. `_onOffTrailAlertWithSide`, the left-trail branch at `:910-914`, before:

```dart
        if (_uiVisible) {
          unawaited(_openOffTrailSheet());
        } else {
          _pendingOpenOffTrailSheetOnResume = true;
        }
```

after:

```dart
        if (_mapShown) {
          unawaited(_openOffTrailSheet());
        } else {
          // Minimised or backgrounded: the notification + mini bar carry the
          // alert; the sheet opens when the hike is shown again.
          _pendingOpenOffTrailSheetOnResume = true;
        }
```

Same method, check-in branch (`:930-932`), before:

```dart
        if (mounted) {
          unawaited(_openOffTrailCheckInDialog(crossTrackMeters, side));
        }
```

after:

```dart
        if (mounted) {
          // A check-in needs an answer: bring the hike back so the dialog is
          // on screen, not inside the offstage navigator.
          _hostController?.show();
          unawaited(_openOffTrailCheckInDialog(crossTrackMeters, side));
        }
```

9i. `_onOffTrailNotificationAction` (`:1013-1023`), before:

```dart
      case OffTrailNotificationAction.help:
        unawaited(_navAlertNotificationService.clearOffTrail());
        unawaited(_onSosButtonPressed(context));
```

after:

```dart
      case OffTrailNotificationAction.help:
        unawaited(_navAlertNotificationService.clearOffTrail());
        _hostController?.show();
        unawaited(_onSosButtonPressed(context));
```

9j. `_syncCompassSamplingRate` (`:2713-2714`): change `uiVisible: _uiVisible,` to `uiVisible: _mapShown,`.

9k. `_saveRecordedTrack` (`:3076-3089`), after:

```dart
      if (context.mounted) {
        final args = TourDoneArgs(
          localId: localId,
          originalTrailId: (originalTrail?.id ?? '').isNotEmpty
              ? originalTrail!.id
              : null,
          trailName: draftTrail.name,
          stats: navStats,
          startedAt: startedAt,
          endedAt: endedAt,
          gpxData: draft.expand?.gpxData,
        );
        final router = ref.read(navHostGoRouterProvider);
        _endHostedSession();
        unawaited(router.push('/tour/done', extra: args));
      }
```

The `finally { if (mounted) setState(() => _savingTrack = false); }` that follows stays: the screen is still mounted until the next frame.

9l. NavBanner `onLeaveNavigation` (`:3416-3419`), after:

```dart
                                    onLeaveNavigation: () {
                                      _sessionPersistence.clear();
                                      _endHostedSession();
                                    },
```

9m. `_confirmExit`, the `NavExitChoice.exit` case (`:3693-3699`), after:

```dart
        case NavExitChoice.exit:
          // Deliberate exit — best-effort clear so no stale resume prompt
          // appears on next launch.
          _sessionPersistence.clear();
          _endHostedSession();
```

9n. `build`, breadcrumb listener (`:3185`): `if (!_uiVisible) return;` → `if (!_mapShown) return;`.

9o. `build`, first `Stack` child (`:3270`). Wrap the existing `Listener(…)` in a map slot that is always present, with the map built only while visible. Change `initCenter` and `onMapCreated` as shown, and leave every other argument unchanged:

```dart
                children: [
                  SizedBox.expand(
                    key: const ValueKey('nav-map-slot'),
                    child: !_hostVisible
                        ? null
                        : Listener(
                            onPointerDown: (_) => _activePointers++,
                            onPointerUp: (_) => _activePointers =
                                (_activePointers - 1).clamp(0, 10),
                            onPointerCancel: (_) => _activePointers =
                                (_activePointers - 1).clamp(0, 10),
                            child: ml.MapLibreMap(
                              options: _mapOptions ??= ml.MapOptions(
                                initStyle: styleJson,
                                initCenter: _mapInitCenter(),
                                initZoom: 15,
                                minZoom: kRomaniaMinZoom,
                                maxBounds: romaniaCameraBounds(),
                                androidForegroundLoadColor: Theme.of(
                                  context,
                                ).colorScheme.surface,
                                androidTextureMode: false,
                                androidMode: ml.AndroidPlatformViewMode.hc,
                              ),
                              onMapCreated: (controller) {
                                _controller = controller;
                                _mapCreatedOnce = true;
                                if (ref.read(map3dProvider)) {
                                  unawaited(apply3dCamera(controller, true));
                                }
                                final pending = _pendingStyle;
                                if (pending != null) {
                                  _pendingStyle = null;
                                  _onStyleLoaded(pending);
                                }
                              },
                              // onStyleLoaded, onEvent, children: unchanged
```

Close the extra `SizedBox.expand(` with `),` after the `Listener`'s closing `),`.

9p. Trail name for the mini bar. In `build`, directly after `final trailAsync = ref.watch(trailProvider(widget.id));` (`:3196`, G6.4 changes the id), add:

```dart
    final loadedTrailName = trailAsync.value?.name;
    if (loadedTrailName != null && loadedTrailName.isNotEmpty) {
      final host = _hostController;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        host?.renameSession(loadedTrailName);
      });
    }
```

`renameSession` returns at once when the name is unchanged, so the post-frame call costs nothing on later frames.

- [ ] **Step 10: Run the wiring and host tests.**

Run: `cd app && flutter test test/routes/navigation_screen_host_wiring_test.dart test/services/navigation/active_navigation_host_test.dart test/routes/navigation_screen_safety_wiring_test.dart`
Expected: PASS. The `_onOffTrailAlertWithSide` and `_onOffTrailNotificationAction` checks pass because of 9h/9i. If the safety-wiring test fails, it pins a `_uiVisible` line that 9h changed: update its expectation from `_uiVisible` to `_mapShown` in the single line it checks, and change nothing else in that test.

- [ ] **Step 11: Analyze.**

Run: `cd app && flutter analyze lib/services/navigation/active_navigation_host.dart lib/main.dart lib/provider/router_provider.dart lib/routes/navigation_screen.dart lib/services/navigation/nav_map_sources_controller.dart test/services/navigation/active_navigation_host_test.dart test/routes/navigation_screen_host_wiring_test.dart`
Expected: `No issues found!`

**Constants and reasons:**
- Zero transition durations on the handoff page and the host route: the hike must appear in the same frame it was asked for, and the empty handoff page must never be seen.
- Auto-minimise signature `uri|matches.length`: the URI alone misses a push of the same location (for example a second `/sos/incoming`).

**Edge cases:**
- A process-death restore pushes `/trail/x/navigate` while `/map` is the only page: the handoff pops it (`canPop` is true for a pushed page), and the hike opens visible.
- A deep link that lands directly on `/trail/x/navigate` with no `extra` still shows `TrailDetailScreen`, as today.
- A home-screen shortcut while a hike exists is still blocked by `_handleShortcut` (`main.dart:584-593`). The `active_nav` row exists for the whole hike, minimised included.
- `start` while a hike exists (a second launch, a resume push) only shows the existing hike. The second `NavigationScreen` is never built, so two GPS pipelines can never run.
- A sheet open at the moment of auto-minimise stays open in the offstage navigator. It is visible again on return, because nothing is popped.

**What must NOT change:**
- Everything the screen does while the app is backgrounded (`didChangeAppLifecycleState`, G5).
- The `PopScope` itself.
- The persistence calls.
- Every controller's constructor arguments other than `isUiVisible`.
- `main.dart` resume functions.
- `/tour/done` and its `TourDoneArgs`.

**References:**
- go_router 17.2.1: `lib/src/router.dart` (`backButtonDispatcher` `:354`, `canPop` `:397`, `go` `:415`, `push` `:459`, `pop` `:581`), `lib/src/misc/inherited_router.dart`, `lib/src/pages/custom_transition_page.dart`.
- Flutter: `widgets/router.dart` (`ChildBackButtonDispatcher`, `takePriority`, `deferTo`), `widgets/navigator.dart` (`maybePop`, `onGenerateInitialRoutes`), `widgets/heroes.dart` (`HeroControllerScope.none`), `material/app.dart:1047-1057`, `widgets/app.dart:1816-1841`.

## Task G6.2: One GPS for the whole app; hibernation flag split

**Files:**
- Modify: `lib/provider/nav_session_hibernation_provider.dart` (whole file)
- Modify: `lib/routes/map_screen.dart` (`:697` only)
- Modify: `lib/provider/foreground_position_stream_provider.dart`
- Modify: `lib/services/navigation/active_navigation_host.dart` (`attach` / `detach`)
- Test: `test/provider/nav_session_hibernation_test.dart` (second test replaced, one widget test added)
- Test: `test/provider/foreground_position_nav_feed_test.dart` (new)

**Interfaces:**
- Produces:
  - `navSessionActiveProvider`, `navScreenVisibleProvider`;
  - `shouldAcquireForegroundMapSensors` (same signature, new meaning: off only while the hike is **visible**);
  - `ForegroundPositionStream.attachNavigationFeed(ValueListenable<DisplayPosition?>)` and `detachNavigationFeed()`.
- Removes: `NavSessionHibernation`, `navSessionHibernationProvider`.
- Consumes: `activeNavigationHostProvider` (G6.1), `DisplayPosition` (C-8).

**Current code:**

```dart
// lib/provider/nav_session_hibernation_provider.dart:1-44 (whole file)
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Reference-counted flag indicating at least one full-screen [NavigationScreen]
/// (turn-by-turn or GPS recording) is currently mounted.
/// ...
final navSessionHibernationProvider =
    NotifierProvider<NavSessionHibernation, bool>(NavSessionHibernation.new);

class NavSessionHibernation extends Notifier<bool> {
  int _activeSessions = 0;

  @override
  bool build() => false;

  void enterNavigationSession() { … }
  void exitNavigationSession() { … }
}

bool shouldAcquireForegroundMapSensors(BuildContext context, WidgetRef ref) {
  final tickersEnabled = TickerMode.valuesOf(context).enabled;
  final hibernating = ref.watch(navSessionHibernationProvider);
  return tickersEnabled && !hibernating;
}
```

```dart
// lib/routes/map_screen.dart:697-704
    final isNavHibernating = ref.watch(navSessionHibernationProvider);
    if (isNavHibernating && _controller != null) {
      _controller = null;
      _style = null;
      _initialSearchDone = false;
      _lastSearchedBounds = null;
      _lastSearchedZoom = null;
    }
```

```dart
// lib/provider/foreground_position_stream_provider.dart:117-125
  void _maybeSendForegroundPresence(
    LocationMarkerPosition pos, {
    bool force = false,
  }) {
    if (_uiSuspended ||
        _consumers <= 0 ||
        ref.read(navSessionHibernationProvider)) {
      return;
    }
```

```dart
// lib/provider/foreground_position_stream_provider.dart:257-262, 287-296
  Future<LocationMarkerPosition?> currentFix({
    Duration timeout = const Duration(seconds: 10),
  }) async {
    try {
      final lastKnown = await Geolocator.getLastKnownPosition();
  ...
  void _cancelPosition() {
    _positionSub?.cancel();
    _positionSub = null;
    _presenceTimer?.cancel();
    _presenceTimer = null;
    _latest = null;
  }

  Future<void> _startPositionStream() async {
    _cancelPosition();

    var permission = await Geolocator.checkPermission();
```

### Steps

- [ ] **Step 1: Write the failing provider tests.**

In `test/provider/nav_session_hibernation_test.dart`:
- keep the imports, both spies and the first `testWidgets` exactly as they are;
- add `import 'package:wanderer/services/navigation/active_navigation_host.dart';`;
- replace the second test (`'NavSessionHibernation reference-counts overlapping sessions safely'`) with these two:

```dart
  test('navSessionActive / navScreenVisible follow the host state', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final host = container.read(activeNavigationHostProvider.notifier);
    const session = ActiveNavSession(
      trailId: 't1',
      trailName: 'T',
      isRecordingOnly: false,
    );

    expect(container.read(navSessionActiveProvider), isFalse);
    expect(container.read(navScreenVisibleProvider), isFalse);

    host.start(session, (_) => const SizedBox());
    expect(container.read(navSessionActiveProvider), isTrue);
    expect(container.read(navScreenVisibleProvider), isTrue);

    host.minimise(openMainMap: false);
    expect(container.read(navSessionActiveProvider), isTrue);
    expect(container.read(navScreenVisibleProvider), isFalse);

    host.show();
    expect(container.read(navScreenVisibleProvider), isTrue);

    host.end();
    expect(container.read(navSessionActiveProvider), isFalse);
    expect(container.read(navScreenVisibleProvider), isFalse);
  });

  testWidgets(
    'map sensors are released while the hike is visible and come back when it is minimised',
    (tester) async {
      final gpsSpy = _SpyForegroundPositionStream();
      final compassSpy = _SpyCompassStream();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            foregroundPositionStreamProvider.overrideWith(() => gpsSpy),
            compassHeadingStreamProvider.overrideWith(() => compassSpy),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const Scaffold(body: LocationMarkerLayer()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(gpsSpy.acquireCalls, 1);

      final container = ProviderScope.containerOf(
        tester.element(find.byType(LocationMarkerLayer)),
      );
      final host = container.read(activeNavigationHostProvider.notifier);
      host.start(
        const ActiveNavSession(
          trailId: 't1',
          trailName: 'T',
          isRecordingOnly: false,
        ),
        (_) => const SizedBox(),
      );
      await tester.pumpAndSettle();
      expect(gpsSpy.releaseCalls, 1);
      expect(compassSpy.releaseCalls, 1);

      host.minimise(openMainMap: false);
      await tester.pumpAndSettle();
      expect(gpsSpy.acquireCalls, 2);
      expect(compassSpy.acquireCalls, 2);
    },
  );
```

Neither test needs `navHostGoRouterProvider`: `start`, `show`, `end` and `minimise(openMainMap: false)` never read the router.

Run: `cd app && flutter test test/provider/nav_session_hibernation_test.dart`
Expected: FAIL to compile (`Undefined name 'navSessionActiveProvider'`).

- [ ] **Step 2: Replace the hibernation provider.**

`lib/provider/nav_session_hibernation_provider.dart`, the whole file after:

```dart
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:wanderer/services/navigation/active_navigation_host.dart';

/// A hike exists (visible or minimised). Replaces the old reference-counted
/// `navSessionHibernationProvider`: the host owns at most one session.
final navSessionActiveProvider = Provider<bool>(
  (ref) => ref.watch(activeNavigationHostProvider) != NavHostState.none,
);

/// The hike covers the app. Only then do the map tabs give up their native
/// map, compass and GPS (one GL surface, one sensor set). While the hike is
/// minimised the map tab keeps its map and reads the hike's position through
/// [ForegroundPositionStream.attachNavigationFeed].
final navScreenVisibleProvider = Provider<bool>(
  (ref) => ref.watch(activeNavigationHostProvider) == NavHostState.visible,
);

/// Returns `true` only when the enclosing route is visibly active
/// (`TickerMode`) AND the hike does not cover the app.
bool shouldAcquireForegroundMapSensors(BuildContext context, WidgetRef ref) {
  final tickersEnabled = TickerMode.valuesOf(context).enabled;
  final navVisible = ref.watch(navScreenVisibleProvider);
  return tickersEnabled && !navVisible;
}
```

- [ ] **Step 3: Move the read sites.**

`lib/routes/map_screen.dart:697`: `final isNavHibernating = ref.watch(navSessionHibernationProvider);` → `final isNavHibernating = ref.watch(navScreenVisibleProvider);`. The other two uses of `isNavHibernating` (`:755`, `:1554`) stay as they are and now follow visibility.

`lib/provider/foreground_position_stream_provider.dart:123`: `ref.read(navSessionHibernationProvider)) {` → `ref.read(navSessionActiveProvider)) {`. Presence stays suppressed for the whole hike, because the hike sends its own heartbeat.

`location_marker_layer.dart:234`, `location_follow_controller.dart:201` and `center_on_location_button.dart:29` call `shouldAcquireForegroundMapSensors` and need no edit.

Then run `grep -rn "navSessionHibernation\|enterNavigationSession\|exitNavigationSession" lib test`. The only hits left must be in `routes/navigation_screen.dart`, and G6.1 steps 9c/9e/9f remove them. Expected after G6.1: no output.

- [ ] **Step 4: Run.**

Run: `cd app && flutter test test/provider/nav_session_hibernation_test.dart`
Expected: PASS (3 tests). (Until G6.1 step 9 is done, `navigation_screen.dart` does not compile; that does not affect this test, which does not import it.)

- [ ] **Step 5: Write the failing feed test.**

Create `test/provider/foreground_position_nav_feed_test.dart`:

```dart
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:wanderer/provider/foreground_position_stream_provider.dart';
import 'package:wanderer/services/navigation/nav_track_progress_controller.dart'
    show DisplayPosition;

class _FakeGeolocatorPlatform extends GeolocatorPlatform {
  int positionStreamCalls = 0;
  final StreamController<Position> positionController =
      StreamController<Position>.broadcast();
  final StreamController<ServiceStatus> statusController =
      StreamController<ServiceStatus>.broadcast();

  @override
  Future<LocationPermission> checkPermission() async =>
      LocationPermission.whileInUse;

  @override
  Future<LocationPermission> requestPermission() async =>
      LocationPermission.whileInUse;

  @override
  Future<bool> isLocationServiceEnabled() async => true;

  @override
  Future<Position?> getLastKnownPosition({
    bool forceLocationManager = false,
  }) async => null;

  @override
  Stream<Position> getPositionStream({LocationSettings? locationSettings}) {
    positionStreamCalls++;
    return positionController.stream;
  }

  @override
  Stream<ServiceStatus> getServiceStatusStream() => statusController.stream;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _FakeGeolocatorPlatform fake;
  late ProviderContainer container;
  late ForegroundPositionStream notifier;
  late ValueNotifier<DisplayPosition?> feed;
  late List<LocationMarkerPosition?> events;
  late StreamSubscription<LocationMarkerPosition?> sub;

  setUp(() {
    fake = _FakeGeolocatorPlatform();
    GeolocatorPlatform.instance = fake;
    container = ProviderContainer();
    notifier = container.read(foregroundPositionStreamProvider.notifier);
    feed = ValueNotifier<DisplayPosition?>(null);
    events = <LocationMarkerPosition?>[];
    sub = container.read(foregroundPositionStreamProvider).listen(
      events.add,
      onError: (Object _) {},
    );
  });

  tearDown(() async {
    await sub.cancel();
    container.dispose();
    feed.dispose();
    await fake.positionController.close();
    await fake.statusController.close();
  });

  test('with a hike feed, consumers get the hike position and no second '
      'Geolocator stream opens', () async {
    notifier.attachNavigationFeed(feed);
    notifier.acquire();
    await pumpEventQueue();

    feed.value = const DisplayPosition(
      lat: 45.5,
      lon: 25.5,
      accuracyM: 6,
      snapped: true,
    );
    await pumpEventQueue();

    expect(fake.positionStreamCalls, 0);
    final last = events.whereType<LocationMarkerPosition>().last;
    expect(last.latitude, 45.5);
    expect(last.longitude, 25.5);
    expect(last.accuracy, 6);
  });

  test('invalid feed values are ignored, a bad accuracy becomes 15 m', () async {
    notifier.attachNavigationFeed(feed);
    notifier.acquire();
    await pumpEventQueue();

    feed.value = const DisplayPosition(
      lat: double.nan,
      lon: 25.5,
      accuracyM: 5,
      snapped: false,
    );
    feed.value = const DisplayPosition(
      lat: 95,
      lon: 25.5,
      accuracyM: 5,
      snapped: false,
    );
    await pumpEventQueue();
    expect(events.whereType<LocationMarkerPosition>(), isEmpty);

    feed.value = const DisplayPosition(
      lat: 45.1,
      lon: 25.1,
      accuracyM: double.infinity,
      snapped: false,
    );
    await pumpEventQueue();
    expect(events.whereType<LocationMarkerPosition>().last.accuracy, 15);
  });

  test('detaching the feed restarts the own stream for live consumers', () async {
    notifier.attachNavigationFeed(feed);
    notifier.acquire();
    await pumpEventQueue();
    expect(fake.positionStreamCalls, 0);

    notifier.detachNavigationFeed();
    await pumpEventQueue();

    expect(fake.positionStreamCalls, 1);
    expect(events.last, isNull); // layer shows "locating" until a real fix
  });

  test('currentFix answers from the feed without asking the OS', () async {
    feed.value = const DisplayPosition(
      lat: 45.7,
      lon: 25.7,
      accuracyM: 4,
      snapped: true,
    );
    notifier.attachNavigationFeed(feed);

    final fix = await notifier.currentFix(timeout: const Duration(seconds: 1));

    expect(fix?.latitude, 45.7);
    expect(fake.positionStreamCalls, 0);
  });
}
```

Run: `cd app && flutter test test/provider/foreground_position_nav_feed_test.dart`
Expected: FAIL to compile (`The method 'attachNavigationFeed' isn't defined`).

- [ ] **Step 6: Implement the feed in `ForegroundPositionStream`.**

6a. Imports: add `import 'package:flutter/foundation.dart' show ValueListenable;` (merge with an existing foundation import if there is one) and `import 'package:wanderer/services/navigation/nav_track_progress_controller.dart' show DisplayPosition;`.

6b. Field, directly after `LocationMarkerPosition? _latest;` (`:91`):

```dart
  /// While a hike runs (G6), the hike's filtered position replaces this
  /// provider's own Geolocator stream: one GPS for the whole app.
  ValueListenable<DisplayPosition?>? _navFeed;

  /// Accuracy used when the hike reports a non-finite or non-positive one:
  /// the hike's own gate rejects fixes worse than ~30 m, so 15 m is a fair
  /// middle for the marker's accuracy circle.
  static const double _navFeedFallbackAccuracyM = 15.0;
```

6c. New methods, directly after `release()` (`:216`):

```dart
  /// G6: feed the hike's position to every map consumer and close this
  /// provider's own receiver.
  void attachNavigationFeed(ValueListenable<DisplayPosition?> feed) {
    if (identical(_navFeed, feed)) return;
    _navFeed?.removeListener(_onNavFeed);
    _positionSub?.cancel();
    _positionSub = null;
    _navFeed = feed;
    feed.addListener(_onNavFeed);
    _onNavFeed();
  }

  /// G6: the hike ended; go back to an own receiver if anyone still listens.
  void detachNavigationFeed() {
    final feed = _navFeed;
    if (feed == null) return;
    feed.removeListener(_onNavFeed);
    _navFeed = null;
    _latest = null;
    if (!_controller.isClosed) _controller.add(null);
    if (_consumers > 0 && !_uiSuspended) _scheduleStart();
  }

  void _onNavFeed() {
    final p = _navFeed?.value;
    if (p == null) return;
    if (!p.lat.isFinite ||
        !p.lon.isFinite ||
        p.lat.abs() > 90 ||
        p.lon.abs() > 180) {
      return;
    }
    final accuracy = p.accuracyM.isFinite && p.accuracyM > 0
        ? p.accuracyM
        : _navFeedFallbackAccuracyM;
    _latest = LocationMarkerPosition(
      latitude: p.lat,
      longitude: p.lon,
      accuracy: accuracy,
    );
    if (_uiSuspended || _controller.isClosed) return;
    _controller.add(_latest);
  }
```

6d. `currentFix`: insert these lines as its first statements, before `try {`:

```dart
    if (_navFeed != null) {
      _onNavFeed();
      final fromHike = _latest;
      if (fromHike != null) return fromHike;
    }
```

6e. `_cancelPosition` (`:287-293`): change `_latest = null;` to `if (_navFeed == null) _latest = null;`. With a feed, `_latest` is the hike's value and must survive a pause or a release.

6f. `_startPositionStream` (`:295-296`), before:

```dart
  Future<void> _startPositionStream() async {
    _cancelPosition();
```

after:

```dart
  Future<void> _startPositionStream() async {
    _cancelPosition();
    if (_navFeed != null) {
      // The hike owns the GPS; just replay its latest position.
      _onNavFeed();
      return;
    }
```

The service-status handler in `build` (`:367-374`) needs no edit. On „enabled” it calls `_scheduleStart()`, which now re-pushes the feed. On „disabled” it calls `_cancelPosition()` and adds the error, which is correct with or without a feed.

6g. `ref.onDispose` in `build` (`:396-400`): add `_navFeed?.removeListener(_onNavFeed); _navFeed = null;` as the first line inside the callback.

- [ ] **Step 7: Attach and detach from the host.**

`lib/services/navigation/active_navigation_host.dart`. Add the import `import 'package:wanderer/provider/foreground_position_stream_provider.dart';` and replace `attach` / `detach`:

```dart
  void attach(ActiveNavigationSessionHandle handle) {
    if (state == NavHostState.none) return;
    _handle.value = handle;
    ref
        .read(foregroundPositionStreamProvider.notifier)
        .attachNavigationFeed(handle.displayPosition);
  }

  void detach(ActiveNavigationSessionHandle handle) {
    if (!identical(_handle.value, handle)) return;
    _handle.value = null;
    ref.read(foregroundPositionStreamProvider.notifier).detachNavigationFeed();
  }
```

- [ ] **Step 8: Run.**

Run: `cd app && flutter test test/provider/foreground_position_nav_feed_test.dart test/provider/foreground_position_presence_test.dart test/provider/nav_session_hibernation_test.dart test/services/navigation/active_navigation_host_test.dart`
Expected: PASS. The presence test is unchanged and must stay green: it never attaches a feed.

- [ ] **Step 9: Analyze.**

Run: `cd app && flutter analyze lib/provider/nav_session_hibernation_provider.dart lib/provider/foreground_position_stream_provider.dart lib/routes/map_screen.dart lib/services/navigation/active_navigation_host.dart test/provider/nav_session_hibernation_test.dart test/provider/foreground_position_nav_feed_test.dart`
Expected: `No issues found!`

**Constants and reasons:**
- `_navFeedFallbackAccuracyM = 15`: explained in 6b.
- The feed does not carry heading. The map's compass and heading come from `compassHeadingStreamProvider`, which is unchanged.

**Edge cases:**
- The app is backgrounded while minimised: `_uiSuspended` makes `_onNavFeed` store the value without emitting it. On resume, `_scheduleStart` re-pushes it.
- The hike ends while the map tab listens: `detachNavigationFeed` emits `null` („locating”) and starts the own receiver, so the dot comes back with the first real fix.
- `currentFix` (used by `launchNavigation` and others) answers from the hike first, without a second OS request.

**What must NOT change:**
- `acquire` / `release` counting.
- The presence heartbeat rules (except the provider name).
- `replaying`.
- The permission and service-dialog flow when there is no feed.

**References:**
- `provider/foreground_position_stream_provider.dart`, `test/provider/foreground_position_presence_test.dart` (fake platform pattern).
- `geolocator_platform_interface` `GeolocatorPlatform.getLastKnownPosition`.

## Task G6.3: Mini bar + minimise button

**Files:**
- Create: `lib/components/navigation/nav_mini_bar.dart`
- Modify: `lib/services/navigation/active_navigation_host.dart` (mini-bar slot + router inset)
- Modify: `lib/routes/navigation_screen.dart` (`build`: right controls `:3590-3640`, and the mini-bar distance feed in `initState`)
- Test: `test/components/navigation/nav_mini_bar_test.dart` (new)

**Interfaces:**
- Produces:
  - `kNavMiniBarHeight` (44), `kNavMiniBarSosColor`;
  - `navMiniBarSosActiveProvider` (test seam over `mySosProvider`);
  - `miniBarLabel(AppLocalizations, ActiveNavSession?, double?)`;
  - the widgets `NavMiniBar` and `NavMinimiseMapButton`.
- Consumes:
  - C-11 `sessionListenable`, `handleListenable`, `show()`, `minimise()`;
  - `mySosProvider` (`services/sos/sos_controller.dart:122`, `MySosState.active`);
  - arb keys `nav_mini_bar`, `nav_mini_bar_recording`, `nav_mini_bar_return`, `nav_minimize_map`.

**Current code:**

```dart
// lib/routes/navigation_screen.dart:3590-3640 (build, right controls)
                  ListenableBuilder(
                    listenable: _rightControlsListenable,
                    builder: (context, _) {
                      // ... sheetTop, bannerBottom, minTop, idealBottom, available, isRotated ...
                      final showCompass =
                          isRotated && available >= navControlsColumnHeight(4);
                      final showRecenter =
                          available >= navControlsColumnHeight(3);
                      final buttonCount =
                          2 + (showRecenter ? 1 : 0) + (showCompass ? 1 : 0);
                      final desiredTop =
                          idealBottom - navControlsColumnHeight(buttonCount);
                      final clampedTop = desiredTop < minTop
                          ? minTop
                          : desiredTop;

                      return Positioned(
                        right: 8,
                        top: clampedTop,
                        child: NavRightControlsColumn(
                          showCompass: showCompass,
                          showRecenter: showRecenter,
                          followEnabled: _cameraFollow.followEnabled,
                          compassBearingListenable:
                              _cameraFollow.compassBearingNotifier,
                          myActiveSosListenable: _myActiveSos,
                          onCompassPressed: () {
                            _cameraFollow.toggleHeadingUp();
                            _syncCompassSamplingRate();
                          },
                          onRecenterPressed: _cameraFollow.onRecenter,
                          onSosPressed: () => _onSosButtonPressed(context),
                        ),
                      );
                    },
                  ),
```

Button style the minimise button copies (`lib/components/navigation/nav_right_controls.dart:47-60`): a surface at 0.94 alpha, an outline border at 0.55 alpha, a fixed 44 × 44 size, zero padding.

### Steps

- [ ] **Step 1: Write the failing widget test.**

Create `test/components/navigation/nav_mini_bar_test.dart`:

```dart
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:wanderer/components/navigation/nav_mini_bar.dart';
import 'package:wanderer/i18n/app_localizations.dart';
import 'package:wanderer/provider/foreground_position_stream_provider.dart';
import 'package:wanderer/services/navigation/active_navigation_host.dart';
import 'package:wanderer/services/navigation/nav_track_progress_controller.dart'
    show DisplayPosition;
import 'package:wanderer/util/navigation/eta_calculator.dart'
    show NavTrackPoint;

class _FakeHandle implements ActiveNavigationSessionHandle {
  final ValueNotifier<DisplayPosition?> pos = ValueNotifier(null);
  final ValueNotifier<double?> dist = ValueNotifier(null);

  @override
  ValueListenable<DisplayPosition?> get displayPosition => pos;

  @override
  ValueListenable<double?> get miniBarDistanceM => dist;

  @override
  Future<bool> switchToTrail({
    required String trailId,
    required String trailName,
    required List<NavTrackPoint> trailPoints,
  }) async => false;
}

class _SpyGps extends ForegroundPositionStream {
  int attached = 0;
  int detached = 0;
  final _ctrl = StreamController<LocationMarkerPosition?>.broadcast();

  @override
  Stream<LocationMarkerPosition?> build() {
    replaying = _ctrl.stream;
    ref.onDispose(_ctrl.close);
    return _ctrl.stream;
  }

  @override
  void attachNavigationFeed(ValueListenable<DisplayPosition?> feed) =>
      attached++;

  @override
  void detachNavigationFeed() => detached++;
}

Future<(GoRouter, ProviderContainer, _SpyGps)> _pump(
  WidgetTester tester, {
  bool sos = false,
}) async {
  final spy = _SpyGps();
  final router = GoRouter(
    initialLocation: '/other',
    routes: [
      GoRoute(
        path: '/map',
        builder: (_, _) => Scaffold(
          body: Builder(
            builder: (c) => Text('MAP pad=${MediaQuery.paddingOf(c).top}'),
          ),
        ),
      ),
      GoRoute(
        path: '/other',
        builder: (_, _) => const Scaffold(body: Text('OTHER')),
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        navHostGoRouterProvider.overrideWithValue(router),
        foregroundPositionStreamProvider.overrideWith(() => spy),
        navMiniBarSosActiveProvider.overrideWithValue(sos),
      ],
      child: MaterialApp.router(
        routerConfig: router,
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => ActiveNavigationHost(child: child!),
      ),
    ),
  );
  await tester.pump();
  final container = ProviderScope.containerOf(
    tester.element(find.byType(ActiveNavigationHost)),
  );
  return (router, container, spy);
}

Future<void> _frames(WidgetTester tester) async {
  await tester.pump();
  await tester.pump();
  await tester.pump();
}

const _trail = ActiveNavSession(
  trailId: 't1',
  trailName: 'Trail One',
  isRecordingOnly: false,
);

const _recording = ActiveNavSession(
  trailId: null,
  trailName: '',
  isRecordingOnly: true,
);

Widget _screen(BuildContext _) =>
    const Scaffold(body: Center(child: NavMinimiseMapButton()));

void main() {
  testWidgets('minimised: one line with trail, km left and the return label', (
    tester,
  ) async {
    final (_, container, spy) = await _pump(tester);
    final host = container.read(activeNavigationHostProvider.notifier);
    final handle = _FakeHandle()..dist.value = 3400;
    host.start(_trail, _screen);
    host.attach(handle);
    await _frames(tester);
    expect(find.byType(NavMiniBar), findsNothing); // visible: no bar

    host.minimise();
    await _frames(tester);

    expect(find.text('On a hike · Trail One · 3.4 km left'), findsOneWidget);
    expect(find.text('Back to the hike'), findsOneWidget);
    expect(spy.attached, 1);
    // The router content is pushed below the bar.
    expect(find.text('MAP pad=${kNavMiniBarHeight.toString()}'), findsOneWidget);

    handle.dist.value = 2100;
    await tester.pump();
    expect(find.text('On a hike · Trail One · 2.1 km left'), findsOneWidget);
  });

  testWidgets('a free recording shows the walked distance', (tester) async {
    final (_, container, _) = await _pump(tester);
    final host = container.read(activeNavigationHostProvider.notifier);
    host.start(_recording, _screen);
    host.attach(_FakeHandle()..dist.value = 1260);
    host.minimise(openMainMap: false);
    await _frames(tester);

    expect(find.text('Recording · 1.3 km'), findsOneWidget);
  });

  testWidgets('no name and no distance yet: only the return label', (
    tester,
  ) async {
    final (_, container, _) = await _pump(tester);
    final host = container.read(activeNavigationHostProvider.notifier);
    host.start(
      const ActiveNavSession(
        trailId: 't1',
        trailName: '',
        isRecordingOnly: false,
      ),
      _screen,
    );
    host.minimise(openMainMap: false);
    await _frames(tester);

    expect(find.text('Back to the hike'), findsOneWidget);
    expect(find.textContaining('On a hike'), findsNothing);
  });

  testWidgets('an own active SOS turns the bar red with the SOS icon', (
    tester,
  ) async {
    final (_, container, _) = await _pump(tester, sos: true);
    final host = container.read(activeNavigationHostProvider.notifier);
    host.start(_trail, _screen);
    host.minimise(openMainMap: false);
    await _frames(tester);

    final material = tester.widget<Material>(
      find.byKey(const ValueKey('nav-mini-bar')),
    );
    expect(material.color, kNavMiniBarSosColor);
    expect(find.byIcon(Icons.sos), findsOneWidget);
  });

  testWidgets('tapping the bar brings the hike back', (tester) async {
    final (_, container, _) = await _pump(tester);
    final host = container.read(activeNavigationHostProvider.notifier);
    host.start(_trail, _screen);
    host.minimise(openMainMap: false);
    await _frames(tester);

    await tester.tap(find.byKey(const ValueKey('nav-mini-bar')));
    await _frames(tester);

    expect(container.read(activeNavigationHostProvider), NavHostState.visible);
    expect(find.byType(NavMiniBar), findsNothing);
  });

  testWidgets('the map button minimises and opens the main map', (
    tester,
  ) async {
    final (_, container, _) = await _pump(tester);
    final host = container.read(activeNavigationHostProvider.notifier);
    host.start(_trail, _screen);
    await _frames(tester);

    await tester.tap(find.byKey(const ValueKey('nav-minimise-btn')));
    await _frames(tester);

    expect(container.read(activeNavigationHostProvider), NavHostState.minimised);
    expect(find.textContaining('MAP pad='), findsOneWidget);
    expect(find.byType(NavMiniBar), findsOneWidget);
  });

  testWidgets('end detaches the position feed and removes the bar', (
    tester,
  ) async {
    final (_, container, spy) = await _pump(tester);
    final host = container.read(activeNavigationHostProvider.notifier);
    host.start(_trail, _screen);
    host.attach(_FakeHandle());
    host.minimise(openMainMap: false);
    await _frames(tester);

    host.end();
    await _frames(tester);

    expect(spy.detached, 1);
    expect(find.byType(NavMiniBar), findsNothing);
    expect(find.text('OTHER'), findsOneWidget);
  });
}
```

Run: `cd app && flutter test test/components/navigation/nav_mini_bar_test.dart`
Expected: FAIL to compile (`Target of URI doesn't exist: 'package:wanderer/components/navigation/nav_mini_bar.dart'`).

- [ ] **Step 2: Write the mini bar and the button.**

Create `lib/components/navigation/nav_mini_bar.dart`:

```dart
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:wanderer/i18n/app_localizations.dart';
import 'package:wanderer/services/navigation/active_navigation_host.dart';
import 'package:wanderer/services/sos/sos_controller.dart' show mySosProvider;
import 'package:wanderer/util/navigation/nav_right_controls_layout.dart';

/// One line of text at 14 sp plus vertical padding: the same height as the
/// navigation controls, so the bar reads as part of the same system and
/// costs the content below only 44 px.
const double kNavMiniBarHeight = 44;

/// The SOS red already used by NavRightControlsColumn.
const Color kNavMiniBarSosColor = Color(0xFFC8261B);

/// True while the phone's own SOS is active. Separate provider so widget
/// tests can override it without building the SOS controller.
final navMiniBarSosActiveProvider = Provider<bool>(
  (ref) => ref.watch(mySosProvider).active != null,
);

/// The bar text. [meters] is remaining (navigation) or walked (recording).
String miniBarLabel(
  AppLocalizations l10n,
  ActiveNavSession? session,
  double? meters,
) {
  final km = meters == null || !meters.isFinite || meters < 0
      ? null
      : NumberFormat('0.0', l10n.localeName).format(meters / 1000);
  if (session == null || km == null) return l10n.nav_mini_bar_return;
  if (session.isRecordingOnly) return l10n.nav_mini_bar_recording(km);
  if (session.trailName.isEmpty) return l10n.nav_mini_bar_return;
  return l10n.nav_mini_bar(session.trailName, km);
}

/// Shown above everything while the hike is minimised. Mounted by
/// ActiveNavigationHost in the root builder, which has no Overlay: no
/// Tooltip here.
class NavMiniBar extends ConsumerWidget {
  const NavMiniBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final host = ref.read(activeNavigationHostProvider.notifier);
    final sos = ref.watch(navMiniBarSosActiveProvider);
    final background = sos ? kNavMiniBarSosColor : theme.colorScheme.primary;
    final foreground = sos ? Colors.white : theme.colorScheme.onPrimary;
    final topInset = MediaQuery.paddingOf(context).top;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Material(
        key: const ValueKey('nav-mini-bar'),
        color: background,
        elevation: 2,
        child: InkWell(
          onTap: host.show,
          child: Padding(
            padding: EdgeInsets.only(top: topInset),
            child: SizedBox(
              height: kNavMiniBarHeight,
              child: ValueListenableBuilder<ActiveNavSession?>(
                valueListenable: host.sessionListenable,
                builder: (context, session, _) =>
                    ValueListenableBuilder<ActiveNavigationSessionHandle?>(
                      valueListenable: host.handleListenable,
                      builder: (context, handle, _) => _withDistance(
                        handle,
                        (meters) => _row(
                          l10n,
                          theme,
                          foreground,
                          sos,
                          miniBarLabel(l10n, session, meters),
                        ),
                      ),
                    ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _withDistance(
    ActiveNavigationSessionHandle? handle,
    Widget Function(double? meters) build,
  ) {
    final listenable = handle?.miniBarDistanceM;
    if (listenable == null) return build(null);
    return ValueListenableBuilder<double?>(
      valueListenable: listenable,
      builder: (_, meters, _) => build(meters),
    );
  }

  Widget _row(
    AppLocalizations l10n,
    ThemeData theme,
    Color foreground,
    bool sos,
    String label,
  ) {
    final returnLabel = l10n.nav_mini_bar_return;
    final style = theme.textTheme.titleSmall?.copyWith(color: foreground);
    return Semantics(
      container: true,
      button: true,
      label: label == returnLabel ? returnLabel : '$label. $returnLabel',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(
          children: [
            Icon(sos ? Icons.sos : Icons.hiking, color: foreground, size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: style,
              ),
            ),
            if (label != returnLabel) ...[
              const SizedBox(width: 8),
              Text(
                returnLabel,
                maxLines: 1,
                style: style?.copyWith(fontWeight: FontWeight.w700),
              ),
            ],
            Icon(Icons.chevron_right, color: foreground, size: 20),
          ],
        ),
      ),
    );
  }
}

/// Round icon-only button on the navigation screen, above the right
/// controls column: hides the hike and opens the main map.
class NavMinimiseMapButton extends ConsumerWidget {
  const NavMinimiseMapButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final surfaceBg = theme.colorScheme.surface.withValues(alpha: 0.94);
    return IconButton(
      key: const ValueKey('nav-minimise-btn'),
      tooltip: l10n.nav_minimize_map,
      style: IconButton.styleFrom(
        backgroundColor: surfaceBg,
        side: BorderSide(
          color: theme.colorScheme.outline.withValues(alpha: 0.55),
        ),
        minimumSize: const Size(kNavControlButtonSize, kNavControlButtonSize),
        fixedSize: const Size(kNavControlButtonSize, kNavControlButtonSize),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        padding: EdgeInsets.zero,
      ),
      icon: Icon(Icons.map_outlined, color: theme.colorScheme.onSurface),
      onPressed: () =>
          ref.read(activeNavigationHostProvider.notifier).minimise(),
    );
  }
}
```

Check the generated signature in `lib/i18n/app_localizations.dart` after Step 0. If `nav_mini_bar` was generated as `nav_mini_bar(String km, String trail)` (placeholder order follows the arb `placeholders` map), swap the two arguments in `miniBarLabel` to match. The EN test text stays the same either way.

- [ ] **Step 3: Mount it in the host and push the router content down.**

`lib/services/navigation/active_navigation_host.dart`. Add `import 'package:wanderer/components/navigation/nav_mini_bar.dart';` (an import cycle with this file; legal). In `build`, replace `final mediaQuery = MediaQuery.of(context);` with:

```dart
    final minimised = hostState == NavHostState.minimised;
    final mediaQuery = MediaQuery.of(context);
    // While the bar shows, everything under it treats the bar as part of the
    // status bar: SafeArea, AppBar and search bars move down by its height.
    final routerMediaQuery = minimised
        ? mediaQuery.copyWith(
            padding: mediaQuery.padding.copyWith(
              top: mediaQuery.padding.top + kNavMiniBarHeight,
            ),
            viewPadding: mediaQuery.viewPadding.copyWith(
              top: mediaQuery.viewPadding.top + kNavMiniBarHeight,
            ),
          )
        : mediaQuery;
```

Then change `data: mediaQuery, // G6.3 adds the mini-bar inset here` to `data: routerMediaQuery,`, and the last Stack child to:

```dart
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: minimised ? const NavMiniBar() : const SizedBox.shrink(),
        ),
```

- [ ] **Step 4: Run.**

Run: `cd app && flutter test test/components/navigation/nav_mini_bar_test.dart test/services/navigation/active_navigation_host_test.dart`
Expected: PASS (7 + 11 tests).

- [ ] **Step 5: Put the map button on the navigation screen.**

`lib/routes/navigation_screen.dart`, right controls (`:3611-3640`). The map button is a core button (never hidden), so every height threshold grows by one button. Before:

```dart
                      final showCompass =
                          isRotated && available >= navControlsColumnHeight(4);
                      final showRecenter =
                          available >= navControlsColumnHeight(3);
                      final buttonCount =
                          2 + (showRecenter ? 1 : 0) + (showCompass ? 1 : 0);
```

after:

```dart
                      // G6: +1 core button (map / minimise) above the column.
                      final showCompass =
                          isRotated && available >= navControlsColumnHeight(5);
                      final showRecenter =
                          available >= navControlsColumnHeight(4);
                      final buttonCount =
                          3 + (showRecenter ? 1 : 0) + (showCompass ? 1 : 0);
```

and the `Positioned` child, before `child: NavRightControlsColumn(`, after:

```dart
                      return Positioned(
                        right: 8,
                        top: clampedTop,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            const NavMinimiseMapButton(),
                            const SizedBox(height: kNavControlButtonGap),
                            NavRightControlsColumn(
                              // all arguments unchanged
                            ),
                          ],
                        ),
                      );
```

Keep every `NavRightControlsColumn` argument exactly as it is today; only its position in the tree changes. Add `import 'package:wanderer/components/navigation/nav_mini_bar.dart';`. `kNavControlButtonGap` comes from `nav_right_controls_layout.dart`, which the screen already imports for `navControlsColumnHeight`.

- [ ] **Step 6: Feed the bar's distance from the screen.**

`initState`, directly after the `Future.microtask(() { if (mounted) _hostController?.attach(this); });` added in G6.1 step 9e:

```dart
    void syncMiniBarDistance() {
      if (widget.isRecording) {
        _miniBarDistanceM.value = ref.read(_statsProviderInstance).distanceMeters;
      } else {
        _miniBarDistanceM.value =
            _trackProgress.etaListenable.value?.remainingDistanceM;
      }
    }

    _trackProgress.etaListenable.addListener(syncMiniBarDistance);
    ref.listenManual(_statsProviderInstance, (_, _) => syncMiniBarDistance());
    syncMiniBarDistance();
```

Requirements:
- This code must come **after** `_trackProgress` and `_statsProviderInstance` are initialised (`:445-475`). If the microtask line sits above them, put this block after `_trackProgress = …`.
- The listener stays for the screen's lifetime. `_trackProgress` is disposed in `dispose`, which drops it.
- If `EtaSnapshot.remainingDistanceM` has another name in `util/navigation/eta_calculator.dart`, use the remaining-metres field it has.

- [ ] **Step 7: Extend the wiring test.**

Append to `test/routes/navigation_screen_host_wiring_test.dart` (inside `main`):

```dart
  test('the map button sits above the controls and counts as a core button', () {
    expect(_screen.contains('const NavMinimiseMapButton()'), isTrue);
    expect(_screen.contains('navControlsColumnHeight(5)'), isTrue);
    expect(_screen.contains('3 + (showRecenter ? 1 : 0)'), isTrue);
    expect(_screen.contains('_miniBarDistanceM.value ='), isTrue);
  });
```

Run: `cd app && flutter test test/routes/navigation_screen_host_wiring_test.dart`
Expected: PASS.

- [ ] **Step 8: Analyze.**

Run: `cd app && flutter analyze lib/components/navigation/nav_mini_bar.dart lib/services/navigation/active_navigation_host.dart lib/routes/navigation_screen.dart test/components/navigation/nav_mini_bar_test.dart test/routes/navigation_screen_host_wiring_test.dart`
Expected: `No issues found!`

**Constants and reasons:**
- `kNavMiniBarHeight = 44`: see the code comment.
- Red `0xFFC8261B`: the SOS button's red, so „SOS active” looks the same everywhere.
- `NumberFormat('0.0', localeName)`: one decimal, with a comma in Romanian („3,4 km”) and a dot in English.
- `SystemUiOverlayStyle.light`: the status-bar icons sit on the coloured bar and must be white.

**Edge cases:**
- A long trail name is truncated with an ellipsis; the return label and the chevron always stay visible.
- The bar never shows while the hike is visible or when there is none.
- The SOS state comes from `mySosProvider`, so the bar turns red even when the SOS was started from the map tab's own SOS button.
- Landscape and iPad: the bar is full-width at the top; the side insets are inside `Padding(top:)` only. The horizontal 12 px is enough because `MediaQuery.padding.left/right` is 0 on phones in portrait. In landscape the notch side gets the system inset from the `SafeArea` of the content below, not of the bar. Accepted for now and listed in the Verification checklist for the simulator check.

**What must NOT change:**
- `NavRightControlsColumn` itself (the SOS button, the 3D button, compass, recenter).
- The SOS button stays reachable: it is still in the column, now one button lower.

**References:**
- `components/navigation/nav_right_controls.dart:43-100` (button style)
- `util/navigation/nav_right_controls_layout.dart` (`kNavControlButtonSize`, `kNavControlButtonGap`, `navControlsColumnHeight`)
- `services/sos/sos_controller.dart:81-122`

## Task G6.4: Switch to another trail

**Files:**
- Create: `lib/util/navigation/trail_switch_route.dart`
- Modify: `lib/actions/launch_navigation.dart` (add `TrailPageNavAction`, `trailPageNavAction`, `switchActiveNavigationToTrail`)
- Modify: `lib/routes/trail_detail_screen.dart` (Navigate button only, `:338-381`)
- Modify: `lib/routes/trail_detail_map_screen.dart` (Navigate button only, `:224-261`)
- Modify: `lib/routes/navigation_screen.dart` (`switchToTrail` body, `_adoptSwitchedTrail`, `_restoreSwitchedTrail`, the `widget.id` sites from primer table E, `_syncLockScreenSnapshot`, `build` maneuvers / index)
- Modify: `lib/services/navigation/nav_live_sync_controller.dart` (`trailId` non-final, `retargetTrail`, `_selfAlongM`)
- Modify: `lib/services/navigation/active_navigation_host.dart` (add `retargetSession`)
- Test: `test/util/navigation/trail_switch_route_test.dart` (new)
- Test: `test/routes/trail_switch_test.dart` (new; main plan name)
- Test: `test/routes/navigation_screen_host_wiring_test.dart` (extended)

**Interfaces:**
- Produces:
  - `planTrailSwitch`, `TrailSwitchPlan`, `TrailSwitchApproach`, `TrailSwitchFailure`;
  - `projectOntoTrack`, `TrackProjection`, `composeSwitchedRoute`, `buildNavTrackPoints`, `straightApproach`;
  - `buildSwitchedGuidance`, `switchedManeuverIndex`;
  - `parseSwitchedTrailOverride`, `readSwitchedTrailOverride`;
  - `trailPageNavAction`, `switchActiveNavigationToTrail`, `ActiveNavigationHostController.retargetSession`, `NavLiveSyncController.retargetTrail`.
- Consumes:
  - C-8 `replaceActiveRoute` (G3);
  - C-11;
  - `OffTrailRouter.computeValhallaAccessRoute` / `computeDirectRescueRoute`;
  - `TrailManeuverSynthesizer.fromNavPoints`;
  - `extractNavTrackPoints` (`util/navigation/eta_calculator.dart:104`);
  - `DemTileGrid.prefetchCorridor` / `sampleElevation`.

**Current code:**

```dart
// lib/routes/trail_detail_screen.dart:338-381
                    IconButton.filled(
                      key: const ValueKey('trail-detail-navigate-btn'),
                      tooltip: l10n.trail_action_start,
                      style: IconButton.styleFrom( /* primary, 76×76, circle */ ),
                      onPressed: _isLaunching
                          ? null
                          : () async {
                              setState(() => _isLaunching = true);
                              try {
                                await launchNavigation(
                                  context: context,
                                  ref: ref,
                                  trail: trail,
                                );
                              } finally {
                                if (mounted) {
                                  setState(() => _isLaunching = false);
                                }
                              }
                            },
                      icon: _isLaunching
                          ? SizedBox( /* 26×26 CircularProgressIndicator */ )
                          : Icon(
                              Icons.navigation,
                              size: 32,
                              color: theme.colorScheme.onPrimary,
                            ),
                    ),
```

```dart
// lib/routes/trail_detail_map_screen.dart:236-259
                  child: ElevatedButton.icon(
                    onPressed: _isLaunching
                        ? null
                        : () async {
                            setState(() => _isLaunching = true);
                            await launchNavigation(
                              context: context,
                              ref: ref,
                              trail: trail,
                            );
                            if (mounted) setState(() => _isLaunching = false);
                          },
                    icon: _isLaunching
                        ? const SizedBox( /* 18×18 white CircularProgressIndicator */ )
                        : const FaIcon(FontAwesomeIcons.locationArrow),
                    label: Text(AppLocalizations.of(context)!.navigate),
                  ),
```

```dart
// lib/services/navigation/nav_live_sync_controller.dart:89, 99, 225, 267
  final String trailId;
  ...
  final double? Function() _alongTrackM;
  ...
      selfAlongM: _alongTrackM(),
  ...
              alongTrackM: _alongTrackM(),
```

```dart
// lib/routes/navigation_screen.dart:2702-2710
  String _notificationText(AppLocalizations localizations) {
    if (widget.isRecording) {
      return localizations.location_tracking_notification_text;
    }
    final name = ref.read(trailProvider(widget.id)).value?.name;
    return name == null || name.isEmpty
        ? localizations.location_tracking_notification_text
        : localizations.location_tracking_notification_text_navigating(name);
  }
```

```dart
// lib/routes/navigation_screen.dart:3189-3196, 3251-3255 (build)
    final currentIndex = ref.watch(
      _navProviderInstance.select((s) => s.currentManeuverIndex),
    );
    final trailAsync = ref.watch(trailProvider(widget.id));
    ...
    final maneuvers = applyTrailMarkingToManeuvers(
      widget.response.maneuvers,
      localizations,
      trailAsync.value,
    );
```

The flow, end to end:
1. On a trail page during a hike, the main button reads „Schimbă pe traseul ăsta”.
2. A confirm dialog appears (`trail_switch_confirm_*`).
3. The app takes `extractNavTrackPoints(trail.expand.gpx)` and calls `host.switchTrail`, which calls `_NavigationScreenState.switchToTrail`.
4. `planTrailSwitch` runs: the nearest point of the new trail, then an approach chosen in this order: ≤ 50 m none, Valhalla online, terrain (DEM), straight line.
5. G3's `_trackProgress.replaceActiveRoute(route, reason: switchTrail, newTrailId, newTrailName)` swaps the route.
6. `_adoptSwitchedTrail` makes the active trail id, the guidance, the live sync, the notification and the lock screen follow the new trail.
7. The host's session follows, and `show()` brings the hike back. The map is rebuilt, so `_onStyleLoaded` draws the new trail.

What stays:
- the breadcrumb, stats and recording (G3 guarantees them in `replaceActiveRoute`);
- the group code and server group (untouched; the server keeps the original `trail_id`);
- the SOS state;
- `widget.id` for group create (`:1551`, `:1569`).

### Steps

- [ ] **Step 1: Write the failing geometry tests.**

Create `test/util/navigation/trail_switch_route_test.dart`:

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:wanderer/util/navigation/eta_calculator.dart'
    show NavTrackPoint;
import 'package:wanderer/util/navigation/trail_switch_route.dart';

/// A straight east-going trail at lat 45.0 from lon 25.000 to 25.010
/// (~786 m), 11 points, climbing 10 m per point.
List<NavTrackPoint> _eastTrail() => buildNavTrackPoints([
  for (var i = 0; i <= 10; i++)
    (lat: 45.0, lon: 25.0 + i * 0.001, ele: 1000.0 + i * 10),
]);

void main() {
  group('projectOntoTrack', () {
    test('finds the segment and the perpendicular foot', () {
      final track = _eastTrail();
      // ~22 m north of the point between vertex 3 and 4.
      final p = projectOntoTrack(45.0002, 25.0035, track)!;
      expect(p.segmentIndex, 3);
      expect(p.t, closeTo(0.5, 0.01));
      expect(p.lat, closeTo(45.0, 1e-9));
      expect(p.lon, closeTo(25.0035, 1e-6));
      expect(p.distanceM, closeTo(22.2, 0.5));
      expect(p.ele, closeTo(1035, 0.5));
    });

    test('clamps to the ends', () {
      final track = _eastTrail();
      final before = projectOntoTrack(45.0, 24.99, track)!;
      expect(before.segmentIndex, 0);
      expect(before.t, 0);
      final after = projectOntoTrack(45.0, 25.02, track)!;
      expect(after.segmentIndex, 9);
      expect(after.t, 1);
    });

    test('rejects non-finite input', () {
      expect(projectOntoTrack(double.nan, 25, _eastTrail()), isNull);
      expect(projectOntoTrack(45, 25, const []), isNull);
    });
  });

  group('buildNavTrackPoints', () {
    test('cumulative distance, clamped grade, duplicates and NaN dropped', () {
      final pts = buildNavTrackPoints([
        (lat: 45.0, lon: 25.0, ele: 1000.0),
        (lat: 45.0, lon: 25.0, ele: 1000.0), // duplicate
        (lat: double.nan, lon: 25.0, ele: 1000.0), // invalid
        (lat: 45.0, lon: 25.001, ele: double.nan), // ele falls back
        (lat: 45.0, lon: 25.002, ele: 2000.0), // absurd climb
      ]);
      expect(pts.length, 3);
      expect(pts.first.distanceM, 0);
      expect(pts[1].distanceM, closeTo(78.6, 0.5));
      expect(pts[1].ele, 1000);
      expect(pts[2].distanceM, closeTo(157.2, 1.0));
      expect(pts[2].gradePct, 100);
      for (var i = 1; i < pts.length; i++) {
        expect(pts[i].distanceM, greaterThan(pts[i - 1].distanceM));
      }
    });
  });

  group('composeSwitchedRoute', () {
    test('approach, join, then the rest of the trail to its end', () {
      final track = _eastTrail();
      final join = projectOntoTrack(45.002, 25.0035, track)!; // ~222 m north
      final approach = straightApproach(
        (lat: 45.002, lon: 25.0035, ele: 1100.0),
        join,
      );
      final route = composeSwitchedRoute(
        approach: approach,
        join: join,
        track: track,
      );
      expect(route.first.lat, closeTo(45.002, 1e-9));
      expect(route.last.lon, closeTo(25.010, 1e-9));
      // trail part = join + vertices 4..10
      // approach end (≈ join, the join itself is merged into it) + 7 vertices
      final onTrail = route.where((p) => (p.lat - 45.0).abs() < 1e-7).length;
      expect(onTrail, 8);
      for (var i = 1; i < route.length; i++) {
        expect(route[i].distanceM, greaterThan(route[i - 1].distanceM));
      }
    });

    test('straight approach steps are at most 25 m', () {
      final track = _eastTrail();
      final join = projectOntoTrack(45.002, 25.0035, track)!;
      final pts = buildNavTrackPoints(
        straightApproach((lat: 45.002, lon: 25.0035, ele: 1100.0), join),
      );
      for (var i = 1; i < pts.length; i++) {
        expect(
          pts[i].distanceM - pts[i - 1].distanceM,
          lessThanOrEqualTo(kTrailSwitchStraightStepM + 0.01),
        );
      }
    });
  });

  group('guidance', () {
    test('approach maneuver first, then the trail maneuvers', () {
      final route = _eastTrail();
      final g = buildSwitchedGuidance(
        route: route,
        approachM: 200,
        approachInstruction: 'Walk to the trail',
        localeCode: 'en',
      );
      expect(g.maneuvers.first.instruction, 'Walk to the trail');
      expect(g.maneuvers.first.length, closeTo(0.2, 1e-9));
      expect(g.startM.first, 0);
      expect(g.startM.length, g.maneuvers.length);
      for (var i = 1; i < g.startM.length; i++) {
        expect(g.startM[i], greaterThanOrEqualTo(g.startM[i - 1]));
      }
    });

    test('no approach maneuver when the join is direct', () {
      final g = buildSwitchedGuidance(
        route: _eastTrail(),
        approachM: 0,
        approachInstruction: 'Walk to the trail',
        localeCode: 'en',
      );
      expect(
        g.maneuvers.where((m) => m.instruction == 'Walk to the trail'),
        isEmpty,
      );
    });

    test('maneuver index advances 30 m early and never goes back', () {
      const starts = [0.0, 200.0, 500.0];
      expect(switchedManeuverIndex(starts, 0, 0), 0);
      expect(switchedManeuverIndex(starts, 169, 0), 0);
      expect(switchedManeuverIndex(starts, 171, 0), 1);
      expect(switchedManeuverIndex(starts, 100, 1), 1); // GPS jitter back
      expect(switchedManeuverIndex(starts, 9999, 1), 2);
      expect(switchedManeuverIndex(const [], 50, 0), 0);
    });
  });

  group('parseSwitchedTrailOverride', () {
    test('reads a switchTrail file', () {
      final o = parseSwitchedTrailOverride(
        '{"reason":"switchTrail","trailId":"abc","trailName":"Nou",'
        '"points":[[45.0,25.0,1000],[45.0,25.001,1010],[45.0,25.002,1020]]}',
      )!;
      expect(o.trailId, 'abc');
      expect(o.trailName, 'Nou');
      expect(o.points.length, 3);
      expect(o.points.last.distanceM, closeTo(157.2, 1.0));
    });

    test('ignores other reasons and broken files', () {
      expect(
        parseSwitchedTrailOverride(
          '{"reason":"alternatePath","points":[[45,25,1],[45,25.001,1]]}',
        ),
        isNull,
      );
      expect(parseSwitchedTrailOverride('{"reason":"switchTrail"'), isNull);
      expect(
        parseSwitchedTrailOverride(
          '{"reason":"switchTrail","trailId":"","points":[]}',
        ),
        isNull,
      );
      expect(
        parseSwitchedTrailOverride(
          '{"reason":"switchTrail","trailId":"a","points":[["x",25,1]]}',
        ),
        isNull,
      );
    });
  });
}
```

Run: `cd app && flutter test test/util/navigation/trail_switch_route_test.dart`
Expected: FAIL to compile (`Target of URI doesn't exist: 'package:wanderer/util/navigation/trail_switch_route.dart'`).

- [ ] **Step 2: Write the failing planner and trail-page tests.**

Create `test/routes/trail_switch_test.dart`:

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:wanderer/actions/launch_navigation.dart'
    show TrailPageNavAction, trailPageNavAction;
import 'package:wanderer/services/navigation/active_navigation_host.dart';
import 'package:wanderer/util/navigation/eta_calculator.dart'
    show NavTrackPoint;
import 'package:wanderer/util/navigation/trail_switch_route.dart';

List<NavTrackPoint> _trail() => buildNavTrackPoints([
  for (var i = 0; i <= 10; i++)
    (lat: 45.0, lon: 25.0 + i * 0.001, ele: 1000.0 + i * 10),
]);

class _Calls {
  int valhalla = 0;
  int terrain = 0;
}

/// A fake router that returns a 3-point line ending exactly at the target.
List<SwitchPoint> _line(double lat, double lon, SwitchPoint end) => [
  (lat: lat, lon: lon, ele: 1100.0),
  (lat: (lat + end.lat) / 2, lon: (lon + end.lon) / 2, ele: 1050.0),
  end,
];

Future<TrailSwitchPlan> _plan({
  required double? lat,
  required double? lon,
  required bool online,
  required _Calls calls,
  bool valhallaWorks = true,
  bool terrainWorks = true,
  List<NavTrackPoint>? trail,
}) => planTrailSwitch(
  userLat: lat,
  userLon: lon,
  trailPoints: trail ?? _trail(),
  online: online,
  valhallaApproach: (tail) async {
    calls.valhalla++;
    if (!valhallaWorks) return null;
    final t = tail.first;
    return _line(lat!, lon!, (lat: t.lat, lon: t.lon, ele: t.ele));
  },
  terrainApproach: (join) async {
    calls.terrain++;
    if (!terrainWorks) return null;
    return _line(lat!, lon!, (lat: join.lat, lon: join.lon, ele: join.ele));
  },
);

void main() {
  group('planTrailSwitch', () {
    test('no position', () async {
      final calls = _Calls();
      final plan = await _plan(lat: null, lon: 25, online: true, calls: calls);
      expect(plan.failure, TrailSwitchFailure.noPosition);
      expect(calls.valhalla + calls.terrain, 0);
    });

    test('a trail with fewer than 2 valid points', () async {
      final plan = await _plan(
        lat: 45.001,
        lon: 25.003,
        online: true,
        calls: _Calls(),
        trail: _trail().take(1).toList(),
      );
      expect(plan.failure, TrailSwitchFailure.badTrail);
    });

    test('more than 3 km away is refused with the distance', () async {
      final calls = _Calls();
      final plan = await _plan(lat: 45.06, lon: 25.005, online: true, calls: calls);
      expect(plan.failure, TrailSwitchFailure.tooFar);
      expect(plan.distanceToTrailM, greaterThan(kTrailSwitchMaxApproachM));
      expect(calls.valhalla + calls.terrain, 0);
    });

    test('within 50 m joins directly, no router call', () async {
      final calls = _Calls();
      final plan = await _plan(lat: 45.0002, lon: 25.0035, online: true, calls: calls);
      expect(plan.failure, isNull);
      expect(plan.approach, TrailSwitchApproach.none);
      expect(plan.approachM, 0);
      expect(calls.valhalla + calls.terrain, 0);
      expect(plan.route.last.lon, closeTo(25.010, 1e-9));
    });

    test('online uses Valhalla and not the terrain router', () async {
      final calls = _Calls();
      final plan = await _plan(lat: 45.002, lon: 25.0035, online: true, calls: calls);
      expect(plan.approach, TrailSwitchApproach.valhalla);
      expect(calls.valhalla, 1);
      expect(calls.terrain, 0);
      expect(plan.approachM, greaterThan(200));
      expect(plan.route.first.lat, closeTo(45.002, 1e-9));
    });

    test('offline switch uses the terrain router', () async {
      final calls = _Calls();
      final plan = await _plan(lat: 45.002, lon: 25.0035, online: false, calls: calls);
      expect(plan.approach, TrailSwitchApproach.terrain);
      expect(calls.valhalla, 0);
      expect(calls.terrain, 1);
    });

    test('Valhalla failing online falls back to terrain', () async {
      final calls = _Calls();
      final plan = await _plan(
        lat: 45.002,
        lon: 25.0035,
        online: true,
        calls: calls,
        valhallaWorks: false,
      );
      expect(plan.approach, TrailSwitchApproach.terrain);
      expect(calls.valhalla, 1);
      expect(calls.terrain, 1);
    });

    test('nothing works: a straight line, still a valid route', () async {
      final plan = await _plan(
        lat: 45.002,
        lon: 25.0035,
        online: false,
        calls: _Calls(),
        terrainWorks: false,
      );
      expect(plan.failure, isNull);
      expect(plan.approach, TrailSwitchApproach.straight);
      expect(plan.route.length, greaterThan(9));
    });

    test('a router that throws counts as a failure, not a crash', () async {
      final plan = await planTrailSwitch(
        userLat: 45.002,
        userLon: 25.0035,
        trailPoints: _trail(),
        online: true,
        valhallaApproach: (_) async => throw StateError('boom'),
        terrainApproach: (_) async => throw StateError('boom'),
      );
      expect(plan.approach, TrailSwitchApproach.straight);
    });

    test('an approach that ends far from the trail is rejected', () async {
      final calls = _Calls();
      final plan = await planTrailSwitch(
        userLat: 45.002,
        userLon: 25.0035,
        trailPoints: _trail(),
        online: true,
        valhallaApproach: (_) async {
          calls.valhalla++;
          return _line(45.002, 25.0035, (lat: 45.01, lon: 25.0, ele: 0.0));
        },
        terrainApproach: (_) async => null,
      );
      expect(calls.valhalla, 1);
      expect(plan.approach, TrailSwitchApproach.straight);
    });
  });

  group('trailPageNavAction', () {
    const nav = ActiveNavSession(
      trailId: 'a',
      trailName: 'A',
      isRecordingOnly: false,
    );
    const rec = ActiveNavSession(
      trailId: null,
      trailName: '',
      isRecordingOnly: true,
    );

    test('no hike: start', () {
      expect(
        trailPageNavAction(
          hostState: NavHostState.none,
          session: null,
          trailId: 'a',
        ),
        TrailPageNavAction.start,
      );
    });

    test('same trail or a recording: back to the hike', () {
      expect(
        trailPageNavAction(
          hostState: NavHostState.minimised,
          session: nav,
          trailId: 'a',
        ),
        TrailPageNavAction.returnToHike,
      );
      expect(
        trailPageNavAction(
          hostState: NavHostState.minimised,
          session: rec,
          trailId: 'b',
        ),
        TrailPageNavAction.returnToHike,
      );
    });

    test('another trail while navigating: switch', () {
      expect(
        trailPageNavAction(
          hostState: NavHostState.minimised,
          session: nav,
          trailId: 'b',
        ),
        TrailPageNavAction.switchTrail,
      );
    });

    test('an unsynced trail (empty id) never offers a switch', () {
      expect(
        trailPageNavAction(
          hostState: NavHostState.minimised,
          session: nav,
          trailId: '',
        ),
        TrailPageNavAction.returnToHike,
      );
    });
  });
}
```

Run: `cd app && flutter test test/routes/trail_switch_test.dart`
Expected: FAIL to compile (missing `trail_switch_route.dart` and `trailPageNavAction`).

- [ ] **Step 3: Write `trail_switch_route.dart`.**

Create `lib/util/navigation/trail_switch_route.dart`:

```dart
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:path_provider/path_provider.dart';
import 'package:wanderer/models/navigate_response.dart';
import 'package:wanderer/util/navigation/eta_calculator.dart'
    show NavTrackPoint;
import 'package:wanderer/util/navigation/trail_maneuver_synthesizer.dart';

/// DF-9 / main plan: closer than this, the hiker is already on the new
/// trail; the route starts at the nearest trail point (the matcher snaps).
const double kTrailSwitchDirectJoinM = 50.0;

/// Beyond this the switch is refused (owner decision 2026-11-22: 3 km, about
/// an hour on foot). `computeValhallaAccessRoute` switches to car costing at
/// 8 km, far above this.
const double kTrailSwitchMaxApproachM = 3000.0;

/// Spacing of the straight-line fallback, so the matcher, the ETA and the
/// off-trail gate see a normal route density.
const double kTrailSwitchStraightStepM = 25.0;

/// Consecutive points closer than this are merged (router joins duplicate
/// the end point; zero-length segments break grade and bearing).
const double kTrailSwitchDedupeM = 1.0;

/// A router answer whose last point is farther than this from the join is
/// a route to somewhere else (Valhalla snapped to a far road): rejected.
const double kTrailSwitchApproachEndToleranceM = 200.0;

/// Maneuver lead, the same 30 m navigation_provider uses to advance.
const double kTrailSwitchManeuverLeadM = 30.0;

/// DEM corridor prefetch before the terrain router: long enough for a few
/// tiles on a mountain connection, short enough to keep the dialog snappy.
const Duration kTrailSwitchDemPrefetchTimeout = Duration(seconds: 5);

/// Written by G3 (contract file table). G6 only reads it, never writes or
/// deletes it.
const String kActiveRouteOverrideFileName = 'active_route_override.json';

typedef SwitchPoint = ({double lat, double lon, double ele});

double trailSwitchHaversineM(
  double lat1,
  double lon1,
  double lat2,
  double lon2,
) {
  const r = 6371008.8;
  final p1 = lat1 * math.pi / 180;
  final p2 = lat2 * math.pi / 180;
  final dp = p2 - p1;
  final dl = (lon2 - lon1) * math.pi / 180;
  final a =
      math.sin(dp / 2) * math.sin(dp / 2) +
      math.cos(p1) * math.cos(p2) * math.sin(dl / 2) * math.sin(dl / 2);
  return 2 * r * math.asin(math.min(1.0, math.sqrt(a)));
}

bool _validLatLon(double lat, double lon) =>
    lat.isFinite && lon.isFinite && lat.abs() <= 90 && lon.abs() <= 180;

class TrackProjection {
  const TrackProjection({
    required this.segmentIndex,
    required this.t,
    required this.lat,
    required this.lon,
    required this.ele,
    required this.distanceM,
  });

  /// The foot lies on segment [segmentIndex] → [segmentIndex] + 1.
  final int segmentIndex;
  final double t; // 0..1 along that segment
  final double lat;
  final double lon;
  final double ele;
  final double distanceM; // from the user to the foot

  SwitchPoint get point => (lat: lat, lon: lon, ele: ele);
}

/// Nearest point of [track] to (lat, lon), on segments, not only vertices.
/// Uses a local flat projection around the user (fine below 5 km).
TrackProjection? projectOntoTrack(
  double lat,
  double lon,
  List<NavTrackPoint> track,
) {
  if (!_validLatLon(lat, lon) || track.isEmpty) return null;
  if (track.length == 1) {
    final p = track.first;
    if (!_validLatLon(p.lat, p.lon)) return null;
    return TrackProjection(
      segmentIndex: 0,
      t: 0,
      lat: p.lat,
      lon: p.lon,
      ele: p.ele,
      distanceM: trailSwitchHaversineM(lat, lon, p.lat, p.lon),
    );
  }
  const mPerDegLat = 111320.0;
  final mPerDegLon = mPerDegLat * math.cos(lat * math.pi / 180);
  TrackProjection? best;
  for (var i = 0; i < track.length - 1; i++) {
    final a = track[i];
    final b = track[i + 1];
    if (!_validLatLon(a.lat, a.lon) || !_validLatLon(b.lat, b.lon)) continue;
    final ax = (a.lon - lon) * mPerDegLon;
    final ay = (a.lat - lat) * mPerDegLat;
    final dx = (b.lon - a.lon) * mPerDegLon;
    final dy = (b.lat - a.lat) * mPerDegLat;
    final len2 = dx * dx + dy * dy;
    final rawT = len2 <= 0 ? 0.0 : -(ax * dx + ay * dy) / len2;
    final t = rawT < 0 ? 0.0 : (rawT > 1 ? 1.0 : rawT);
    final pLat = a.lat + (b.lat - a.lat) * t;
    final pLon = a.lon + (b.lon - a.lon) * t;
    final aEle = a.ele.isFinite ? a.ele : 0.0;
    final bEle = b.ele.isFinite ? b.ele : aEle;
    final pEle = aEle + (bEle - aEle) * t;
    final d = trailSwitchHaversineM(lat, lon, pLat, pLon);
    if (best == null || d < best.distanceM) {
      best = TrackProjection(
        segmentIndex: i,
        t: t,
        lat: pLat,
        lon: pLon,
        ele: pEle,
        distanceM: d,
      );
    }
  }
  return best;
}

/// Raw points → NavTrackPoints with cumulative haversine distance and grade
/// (only over > 0.5 m, clamped ±100 %, like extractNavTrackPoints). Drops
/// invalid coordinates and points within [kTrailSwitchDedupeM] of the last.
List<NavTrackPoint> buildNavTrackPoints(List<SwitchPoint> raw) {
  final out = <NavTrackPoint>[];
  SwitchPoint? prev;
  var dist = 0.0;
  for (final p in raw) {
    if (!_validLatLon(p.lat, p.lon)) continue;
    final ele = p.ele.isFinite ? p.ele : (prev?.ele ?? 0.0);
    if (prev == null) {
      out.add(
        NavTrackPoint(lat: p.lat, lon: p.lon, ele: ele, distanceM: 0, gradePct: 0),
      );
      prev = (lat: p.lat, lon: p.lon, ele: ele);
      continue;
    }
    final d = trailSwitchHaversineM(prev.lat, prev.lon, p.lat, p.lon);
    if (!d.isFinite || d < kTrailSwitchDedupeM) continue;
    dist += d;
    final grade = d > 0.5
        ? ((ele - prev.ele) / d * 100).clamp(-100.0, 100.0).toDouble()
        : 0.0;
    out.add(
      NavTrackPoint(
        lat: p.lat,
        lon: p.lon,
        ele: ele,
        distanceM: dist,
        gradePct: grade,
      ),
    );
    prev = (lat: p.lat, lon: p.lon, ele: ele);
  }
  return out;
}

/// The trail from the join point to its end (Valhalla's target list).
List<NavTrackPoint> trailTailFrom(
  TrackProjection join,
  List<NavTrackPoint> track,
) => buildNavTrackPoints([
  join.point,
  for (final p in track.skip(join.segmentIndex + 1))
    (lat: p.lat, lon: p.lon, ele: p.ele),
]);

/// approach (user → join), then the new trail from the join to its end.
List<NavTrackPoint> composeSwitchedRoute({
  required List<SwitchPoint> approach,
  required TrackProjection join,
  required List<NavTrackPoint> track,
}) => buildNavTrackPoints([
  ...approach,
  join.point,
  for (final p in track.skip(join.segmentIndex + 1))
    (lat: p.lat, lon: p.lon, ele: p.ele),
]);

/// Straight line from [from] to the join, every [kTrailSwitchStraightStepM].
List<SwitchPoint> straightApproach(SwitchPoint from, TrackProjection join) {
  final d = trailSwitchHaversineM(from.lat, from.lon, join.lat, join.lon);
  final steps = math.max(1, (d / kTrailSwitchStraightStepM).ceil());
  final fromEle = from.ele.isFinite ? from.ele : join.ele;
  return [
    for (var i = 0; i <= steps; i++)
      (
        lat: from.lat + (join.lat - from.lat) * i / steps,
        lon: from.lon + (join.lon - from.lon) * i / steps,
        ele: fromEle + (join.ele - fromEle) * i / steps,
      ),
  ];
}

enum TrailSwitchApproach { none, valhalla, terrain, straight }

enum TrailSwitchFailure { noPosition, tooFar, badTrail }

class TrailSwitchPlan {
  const TrailSwitchPlan._({
    this.route = const [],
    this.approach = TrailSwitchApproach.none,
    this.approachM = 0,
    this.failure,
    this.distanceToTrailM,
  });

  const TrailSwitchPlan.failed(TrailSwitchFailure failure, {double? distanceToTrailM})
    : this._(failure: failure, distanceToTrailM: distanceToTrailM);

  final List<NavTrackPoint> route;
  final TrailSwitchApproach approach;

  /// Metres from the start of [route] to the join point (0 = direct).
  final double approachM;
  final TrailSwitchFailure? failure;
  final double? distanceToTrailM;
}

Future<List<SwitchPoint>?> _safe(
  Future<List<SwitchPoint>?> Function() run,
) async {
  try {
    return await run();
  } catch (_) {
    return null;
  }
}

bool _usableApproach(List<SwitchPoint>? pts, TrackProjection join) {
  if (pts == null || pts.length < 2) return false;
  for (final p in pts) {
    if (!_validLatLon(p.lat, p.lon)) return false;
  }
  final end = pts.last;
  return trailSwitchHaversineM(end.lat, end.lon, join.lat, join.lon) <=
      kTrailSwitchApproachEndToleranceM;
}

/// Chooses the new active route. Order: direct join (≤ 50 m), Valhalla
/// (online), terrain router (DEM), straight line. Never throws.
Future<TrailSwitchPlan> planTrailSwitch({
  required double? userLat,
  required double? userLon,
  double? userEle,
  required List<NavTrackPoint> trailPoints,
  required bool online,
  required Future<List<SwitchPoint>?> Function(List<NavTrackPoint> tail)
  valhallaApproach,
  required Future<List<SwitchPoint>?> Function(TrackProjection join)
  terrainApproach,
}) async {
  if (userLat == null || userLon == null || !_validLatLon(userLat, userLon)) {
    return const TrailSwitchPlan.failed(TrailSwitchFailure.noPosition);
  }
  final track = trailPoints.where((p) => _validLatLon(p.lat, p.lon)).toList();
  if (track.length < 2) {
    return const TrailSwitchPlan.failed(TrailSwitchFailure.badTrail);
  }
  final join = projectOntoTrack(userLat, userLon, track);
  if (join == null) {
    return const TrailSwitchPlan.failed(TrailSwitchFailure.badTrail);
  }
  if (join.distanceM > kTrailSwitchMaxApproachM) {
    return TrailSwitchPlan.failed(
      TrailSwitchFailure.tooFar,
      distanceToTrailM: join.distanceM,
    );
  }

  final SwitchPoint user = (
    lat: userLat,
    lon: userLon,
    ele: userEle != null && userEle.isFinite ? userEle : join.ele,
  );
  var kind = TrailSwitchApproach.none;
  var approach = const <SwitchPoint>[];
  if (join.distanceM > kTrailSwitchDirectJoinM) {
    List<SwitchPoint>? found;
    if (online) {
      found = await _safe(() => valhallaApproach(trailTailFrom(join, track)));
      if (_usableApproach(found, join)) kind = TrailSwitchApproach.valhalla;
    }
    if (kind == TrailSwitchApproach.none) {
      found = await _safe(() => terrainApproach(join));
      if (_usableApproach(found, join)) kind = TrailSwitchApproach.terrain;
    }
    if (kind == TrailSwitchApproach.none) {
      found = straightApproach(user, join);
      kind = TrailSwitchApproach.straight;
    }
    approach = [user, ...found!];
  }

  final route = composeSwitchedRoute(
    approach: approach,
    join: join,
    track: track,
  );
  if (route.length < 2) {
    return const TrailSwitchPlan.failed(TrailSwitchFailure.badTrail);
  }
  final approachM = approach.isEmpty
      ? 0.0
      : buildNavTrackPoints([...approach, join.point]).last.distanceM;
  return TrailSwitchPlan._(
    route: route,
    approach: kind,
    approachM: approachM,
    distanceToTrailM: join.distanceM,
  );
}

class SwitchedGuidance {
  const SwitchedGuidance({required this.maneuvers, required this.startM});

  final List<NavigateManeuver> maneuvers;

  /// Along-route metres where each maneuver starts (same length as above).
  final List<double> startM;
}

/// Maneuvers for the switched route: one „walk to the trail” maneuver for
/// the approach, then the synthesized trail maneuvers (G6 reads only
/// instruction / length / type from them; their beginShapeIndex refers to
/// the synthesizer's own shape and is never used).
SwitchedGuidance buildSwitchedGuidance({
  required List<NavTrackPoint> route,
  required double approachM,
  required String approachInstruction,
  required String localeCode,
}) {
  if (route.length < 2) {
    return const SwitchedGuidance(maneuvers: [], startM: []);
  }
  var idx = 0;
  while (idx < route.length - 1 && route[idx].distanceM < approachM - 0.01) {
    idx++;
  }
  final base = route[idx].distanceM;
  final tail = [
    for (final p in route.skip(idx))
      NavTrackPoint(
        lat: p.lat,
        lon: p.lon,
        ele: p.ele,
        distanceM: p.distanceM - base,
        gradePct: p.gradePct,
      ),
  ];
  final synth = tail.length >= 2
      ? TrailManeuverSynthesizer.fromNavPoints(
          tail,
          localeCode: localeCode,
        ).maneuvers
      : const <NavigateManeuver>[];
  final maneuvers = <NavigateManeuver>[];
  final starts = <double>[];
  if (approachM > 0) {
    maneuvers.add(
      NavigateManeuver(
        instruction: approachInstruction,
        length: approachM / 1000,
        beginShapeIndex: 0,
      ),
    );
    starts.add(0);
  }
  var along = base;
  for (final m in synth) {
    maneuvers.add(m);
    starts.add(along);
    if (m.length.isFinite && m.length > 0) along += m.length * 1000;
  }
  return SwitchedGuidance(maneuvers: maneuvers, startM: starts);
}

/// Index of the maneuver to show at [alongM] metres along the switched
/// route: advances [kTrailSwitchManeuverLeadM] early, never goes back.
int switchedManeuverIndex(List<double> startM, double alongM, int current) {
  if (startM.isEmpty) return 0;
  var idx = 0;
  for (var i = 0; i < startM.length; i++) {
    if (startM[i] <= alongM + kTrailSwitchManeuverLeadM) {
      idx = i;
    } else {
      break;
    }
  }
  return math.max(idx, current).clamp(0, startM.length - 1);
}

class SwitchedTrailOverride {
  const SwitchedTrailOverride({
    required this.trailId,
    required this.trailName,
    required this.points,
  });

  final String trailId;
  final String trailName;
  final List<NavTrackPoint> points;
}

/// Reads G3's override file content; non-null only for a switched trail.
SwitchedTrailOverride? parseSwitchedTrailOverride(String source) {
  try {
    final json = jsonDecode(source);
    if (json is! Map) return null;
    if (json['reason'] != 'switchTrail') return null;
    final id = json['trailId'];
    final name = json['trailName'];
    final pts = json['points'];
    if (id is! String || id.isEmpty || pts is! List) return null;
    final raw = <SwitchPoint>[];
    for (final p in pts) {
      if (p is! List || p.length < 2) return null;
      final lat = p[0];
      final lon = p[1];
      final ele = p.length > 2 ? p[2] : null;
      if (lat is! num || lon is! num) return null;
      raw.add((
        lat: lat.toDouble(),
        lon: lon.toDouble(),
        ele: ele is num ? ele.toDouble() : double.nan,
      ));
    }
    final points = buildNavTrackPoints(raw);
    if (points.length < 2) return null;
    return SwitchedTrailOverride(
      trailId: id,
      trailName: name is String ? name : '',
      points: points,
    );
  } catch (_) {
    return null;
  }
}

Future<SwitchedTrailOverride?> readSwitchedTrailOverride({
  Future<Directory> Function()? documentsDir,
}) async {
  try {
    final dir = await (documentsDir ?? getApplicationDocumentsDirectory)();
    final file = File('${dir.path}/$kActiveRouteOverrideFileName');
    if (!await file.exists()) return null;
    return parseSwitchedTrailOverride(await file.readAsString());
  } catch (_) {
    return null;
  }
}
```

Check `RouteReplaceReason.switchTrail.name` against how G3 writes `reason`. If G3 writes another string (for example `'switch_trail'`), change only the `'switchTrail'` literal in `parseSwitchedTrailOverride` and in the test to match.

Run: `cd app && flutter test test/util/navigation/trail_switch_route_test.dart`
Expected: PASS (11 tests).

- [ ] **Step 4: Add the trail-page action and the switch action to `launch_navigation.dart`.**

Append to `lib/actions/launch_navigation.dart`, after `launchNavigation`. Add the imports `package:wanderer/services/navigation/active_navigation_host.dart` and `package:wanderer/util/navigation/eta_calculator.dart` (`show extractNavTrackPoints`).

```dart
/// What the main button of a trail page does while the app runs.
enum TrailPageNavAction { start, returnToHike, switchTrail }

TrailPageNavAction trailPageNavAction({
  required NavHostState hostState,
  required ActiveNavSession? session,
  required String trailId,
}) {
  if (hostState == NavHostState.none || session == null) {
    return TrailPageNavAction.start;
  }
  // A free recording has no trail to switch from; an unsynced trail has no
  // id the navigation stack can key on: both just go back to the hike.
  if (session.isRecordingOnly || trailId.isEmpty || session.trailId == trailId) {
    return TrailPageNavAction.returnToHike;
  }
  return TrailPageNavAction.switchTrail;
}

/// G6.4 „Schimbă pe traseul ăsta”: confirm, then continue the running hike
/// on [trail]. Failures are explained by the navigation screen's toasts.
Future<void> switchActiveNavigationToTrail({
  required BuildContext context,
  required WidgetRef ref,
  required Trail trail,
}) async {
  final l10n = AppLocalizations.of(context)!;

  void showError(String text) => ref
      .read(toastProvider.notifier)
      .add(
        ToastMessage(
          type: ToastType.error,
          icon: FontAwesomeIcons.triangleExclamation,
          text: text,
        ),
      );

  final gpx = trail.expand?.gpx;
  if (gpx == null || trail.id.isEmpty) {
    showError(l10n.trail_switch_failed);
    return;
  }

  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(l10n.trail_switch_confirm_title),
      content: Text(l10n.trail_switch_confirm_body),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: Text(l10n.trail_switch_confirm_no),
        ),
        FilledButton(
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: Text(l10n.trail_switch_confirm_yes),
        ),
      ],
    ),
  );
  if (confirmed != true || !context.mounted) return;

  final points = extractNavTrackPoints(gpx);
  if (points.length < 2) {
    showError(l10n.trail_switch_failed);
    return;
  }

  final ok = await ref
      .read(activeNavigationHostProvider.notifier)
      .switchTrail(trailId: trail.id, trailName: trail.name, trailPoints: points);
  if (!ok) return;

  // Same as launchWith: keep the new trail available offline.
  final alreadyDownloaded = ref
      .read(trailLibraryProvider)
      .any((t) => t.id == trail.id);
  if (!alreadyDownloaded) {
    unawaited(
      ref
          .read(downloadingTrailIdsProvider.notifier)
          .download(trail, silent: true),
    );
  }
}
```

The main plan says „confirm sheet”. This uses an `AlertDialog`, because it has exactly two answers and the keys have a title and a body. Nothing else about the copy changes.

- [ ] **Step 5: Switch the two trail-page buttons.**

`lib/routes/trail_detail_screen.dart`. Add the imports `package:wanderer/services/navigation/active_navigation_host.dart` (and `launch_navigation.dart` is already imported). In `build`, directly before the `Row`/`children` that contain the `IconButton.filled` (the same scope where `trail` is non-null), add:

```dart
    final navHostState = ref.watch(activeNavigationHostProvider);
    final navAction = trailPageNavAction(
      hostState: navHostState,
      session: ref.read(activeNavigationHostProvider.notifier).session,
      trailId: trail.id,
    );
```

If `trail` is only non-null inside a nested builder there, put these lines at the start of that builder instead.

Then replace three things in the `IconButton.filled` (`:338-381`), keeping the key, the style and the spinner:
- `tooltip: l10n.trail_action_start,` →

  ```dart
                      tooltip: switch (navAction) {
                        TrailPageNavAction.start => l10n.trail_action_start,
                        TrailPageNavAction.returnToHike =>
                          l10n.nav_mini_bar_return,
                        TrailPageNavAction.switchTrail =>
                          l10n.trail_switch_to_this,
                      },
  ```

- The body of the `onPressed` closure: change only the `try { … }` part to:

  ```dart
                              try {
                                switch (navAction) {
                                  case TrailPageNavAction.start:
                                    await launchNavigation(
                                      context: context,
                                      ref: ref,
                                      trail: trail,
                                    );
                                  case TrailPageNavAction.returnToHike:
                                    ref
                                        .read(
                                          activeNavigationHostProvider.notifier,
                                        )
                                        .show();
                                  case TrailPageNavAction.switchTrail:
                                    await switchActiveNavigationToTrail(
                                      context: context,
                                      ref: ref,
                                      trail: trail,
                                    );
                                }
                              } finally {
  ```

- The non-spinner icon `Icon(Icons.navigation, size: 32, color: theme.colorScheme.onPrimary)` →

  ```dart
                          : Icon(
                              switch (navAction) {
                                TrailPageNavAction.start => Icons.navigation,
                                TrailPageNavAction.returnToHike => Icons.hiking,
                                TrailPageNavAction.switchTrail =>
                                  Icons.swap_horiz,
                              },
                              size: 32,
                              color: theme.colorScheme.onPrimary,
                            ),
  ```

`lib/routes/trail_detail_map_screen.dart` (`:236-259`). Add the same three `navAction` lines at the top of `build` (`:90`, after `trail` is resolved) and the import. Then change the `onPressed` body to:

```dart
                        : () async {
                            setState(() => _isLaunching = true);
                            switch (navAction) {
                              case TrailPageNavAction.start:
                                await launchNavigation(
                                  context: context,
                                  ref: ref,
                                  trail: trail,
                                );
                              case TrailPageNavAction.returnToHike:
                                ref
                                    .read(activeNavigationHostProvider.notifier)
                                    .show();
                              case TrailPageNavAction.switchTrail:
                                await switchActiveNavigationToTrail(
                                  context: context,
                                  ref: ref,
                                  trail: trail,
                                );
                            }
                            if (mounted) setState(() => _isLaunching = false);
                          },
```

the non-spinner icon to:

```dart
                        : switch (navAction) {
                            TrailPageNavAction.start => const FaIcon(
                              FontAwesomeIcons.locationArrow,
                            ),
                            TrailPageNavAction.returnToHike => const Icon(
                              Icons.hiking,
                            ),
                            TrailPageNavAction.switchTrail => const Icon(
                              Icons.swap_horiz,
                            ),
                          },
```

and the label to:

```dart
                    label: Text(switch (navAction) {
                      TrailPageNavAction.start =>
                        AppLocalizations.of(context)!.navigate,
                      TrailPageNavAction.returnToHike =>
                        AppLocalizations.of(context)!.nav_mini_bar_return,
                      TrailPageNavAction.switchTrail =>
                        AppLocalizations.of(context)!.trail_switch_to_this,
                    }),
```

The `if (!isUnsyncedState(trail.syncState))` guard around this button stays. The button looks the same in every state: same place, same style, as the main plan asks.

- [ ] **Step 6: `NavLiveSyncController.retargetTrail` and `_selfAlongM`.**

`lib/services/navigation/nav_live_sync_controller.dart`:
- `:89` `final String trailId;` → `String trailId;` (the constructor's `required this.trailId` is unchanged);
- add the field `bool _alongTrackSuppressed = false;` next to `_lastHeartbeatStateHash` (`:148`);
- add these methods directly after `fetchInitialTrailLiveSummary` (`:158`):

```dart
  /// G6.4: the hike continues on another trail. Reports and hikers of the
  /// old trail are dropped and the new trail's summary is fetched; the
  /// group is untouched (the server keeps the group's own trail).
  void retargetTrail(String newTrailId) {
    if (isRecording || newTrailId.isEmpty || newTrailId == trailId) return;
    trailId = newTrailId;
    // Along-track metres are now measured on another line than the group's:
    // never compare them (pings and „X is behind” alerts get null).
    _alongTrackSuppressed = true;
    _lastHeartbeatStateHash = null;
    _lastLiveSseEventId = null;
    _sseFailureCount = 0;
    liveReports.value = const <TrailReportModel>[];
    nearbyPromptReport.value = null;
    _pinnedPromptReportId = null;
    activeHikers30m.value = null;
    fetchInitialTrailLiveSummary();
  }

  double? _selfAlongM() => _alongTrackSuppressed ? null : _alongTrackM();
```

- replace `_alongTrackM()` with `_selfAlongM()` at exactly `:225` (`selfAlongM:`) and `:267` (`alongTrackM:`). Make no other change in this file.

- [ ] **Step 7: `ActiveNavigationHostController.retargetSession`.**

Add to `lib/services/navigation/active_navigation_host.dart`, after `renameSession`:

```dart
  /// The screen restored a switched trail after a restart (G6.4).
  void retargetSession({required String trailId, required String trailName}) {
    final s = _session.value;
    if (s == null || s.isRecordingOnly || trailId.isEmpty) return;
    _session.value = s.copyWith(
      trailId: trailId,
      trailName: trailName.isEmpty ? s.trailName : trailName,
    );
  }
```

- [ ] **Step 8: The screen side of the switch.**

`lib/routes/navigation_screen.dart`. Add the import `package:wanderer/util/navigation/trail_switch_route.dart` and, if missing, `package:intl/intl.dart` (`show NumberFormat`).

8a. Fields, next to the G6 fields from G6.1 step 9c:

```dart
  /// G6.4: set once the hike continues on another trail.
  String? _switchedTrailId;
  NavigateResponse? _switchedResponse; // maneuvers only; shape is never read
  List<double> _switchedManeuverStartM = const [];
  int _switchedIndex = 0;
  bool _switching = false;

  String get _activeTrailId => _switchedTrailId ?? widget.id;
  NavigateResponse get _activeResponse => _switchedResponse ?? widget.response;
  int _activeManeuverIndex(int providerIndex) =>
      _switchedResponse == null ? providerIndex : _switchedIndex;
```

8b. Replace `widget.id` with `_activeTrailId` at exactly these sites (primer table E): `:406` (`currentTrail`), `:1112` (lock screen), `:1683-1684` (share URL), `:1952` (SOS), `:2231` and `:2299` (BLE SOS), `:2706` (`_notificationText`), `:2972` (`originalTrail`), `:3196` (`build`). **Do not** change `:738` (the one-time post-frame fetch of the original trail), `:1551` / `:1569` (group create keeps the original trail), or any `NavigationScreen(` / `navigationProvider` key.

8c. `_syncLockScreenSnapshot` (`:1108-1120`): replace `widget.response.maneuvers` with `_activeResponse.maneuvers`. Replace every read of `navState.currentManeuverIndex` in that method with `_activeManeuverIndex(navState.currentManeuverIndex)`.

8d. `build`, before:

```dart
    final currentIndex = ref.watch(
      _navProviderInstance.select((s) => s.currentManeuverIndex),
    );
```

after:

```dart
    final currentIndex = _activeManeuverIndex(
      ref.watch(_navProviderInstance.select((s) => s.currentManeuverIndex)),
    );
```

Then change `widget.response.maneuvers,` inside `applyTrailMarkingToManeuvers(` (`:3251`) to `_activeResponse.maneuvers,`.

8e. `initState`, directly after the mini-bar block from G6.3 step 6:

```dart
    _trackProgress.liveTrackMeters.addListener(_syncSwitchedManeuverIndex);
    if (widget.resumeSession != null && !widget.isRecording) {
      unawaited(_restoreSwitchedTrail());
    }
```

and in `dispose`, as its first line after `removeObserver`: `_trackProgress.liveTrackMeters.removeListener(_syncSwitchedManeuverIndex);`.

8f. Replace the G6.1 placeholder `switchToTrail` with the real one, and add the helpers next to it:

```dart
  @override
  Future<bool> switchToTrail({
    required String trailId,
    required String trailName,
    required List<NavTrackPoint> trailPoints,
  }) async {
    if (widget.isRecording || _switching || !mounted) return false;
    _switching = true;
    final l10n =
        _cachedL10n ?? (mounted ? AppLocalizations.of(context) : null);
    try {
      final user = _currentGeoFix();
      final localeCode = l10n?.localeName ?? _localeCode;
      final plan = await planTrailSwitch(
        userLat: user?.lat,
        userLon: user?.lon,
        userEle: user == null
            ? null
            : _demGrid.sampleElevation(user.lat, user.lon),
        trailPoints: trailPoints,
        online: ref.read(onlineStatusProvider),
        valhallaApproach: (tail) async {
          final res = await OffTrailRouter.computeValhallaAccessRoute(
            dio: ref.read(apiProvider),
            userPos: user!,
            trailPoints: tail,
            sampler: _demGrid.sampleElevation,
            localeCode: localeCode,
            isCycling: _trackProgress.isCycling,
          );
          return res?.points
              .map((p) => (lat: p.lat, lon: p.lon, ele: p.ele))
              .toList();
        },
        terrainApproach: (join) => _terrainSwitchApproach(
          user!,
          join,
          trailPoints,
          localeCode,
        ),
      );
      if (!mounted) return false;
      final failure = plan.failure;
      if (failure != null) {
        _showSwitchFailure(failure, plan.distanceToTrailM, l10n);
        return false;
      }
      await _trackProgress.replaceActiveRoute(
        plan.route,
        reason: RouteReplaceReason.switchTrail,
        newTrailId: trailId,
        newTrailName: trailName,
      );
      if (!mounted) return false;
      _adoptSwitchedTrail(
        trailId: trailId,
        trailName: trailName,
        route: plan.route,
        approachM: plan.approachM,
        l10n: l10n,
      );
      if (plan.approach == TrailSwitchApproach.straight && l10n != null) {
        _switchToast(ToastType.warning, l10n.trail_switch_straight_line);
      }
      return true;
    } catch (e) {
      debugPrint('NavigationScreen: switchToTrail failed — $e');
      if (l10n != null) _switchToast(ToastType.error, l10n.trail_switch_failed);
      return false;
    } finally {
      _switching = false;
    }
  }

  /// Offline (or Valhalla failed): the DEM-based router, only where the DEM
  /// covers both ends, so the line follows the slope instead of guessing.
  Future<List<SwitchPoint>?> _terrainSwitchApproach(
    ml.Geographic user,
    TrackProjection join,
    List<NavTrackPoint> referencePoints,
    String localeCode,
  ) async {
    try {
      await _demGrid
          .prefetchCorridor([
            user,
            ml.Geographic(lat: join.lat, lon: join.lon),
          ])
          .timeout(kTrailSwitchDemPrefetchTimeout);
    } catch (_) {
      // Use whatever tiles are already cached.
    }
    final userEle = _demGrid.sampleElevation(user.lat, user.lon);
    final joinEle = _demGrid.sampleElevation(join.lat, join.lon);
    if (userEle == null || joinEle == null) return null;
    final res = OffTrailRouter.computeDirectRescueRoute(
      userPos: user,
      userEleM: userEle,
      targetPos: ml.Geographic(lat: join.lat, lon: join.lon),
      targetEleM: joinEle,
      referencePoints: referencePoints,
      sampler: _demGrid.sampleElevation,
      mode: OffTrailMode.shortestSafe,
      localeCode: localeCode,
      isCycling: _trackProgress.isCycling,
    );
    return res?.points.map((p) => (lat: p.lat, lon: p.lon, ele: p.ele)).toList();
  }

  /// Everything that follows the trail id after a switch (or its restore).
  void _adoptSwitchedTrail({
    required String trailId,
    required String trailName,
    required List<NavTrackPoint> route,
    required double approachM,
    required AppLocalizations? l10n,
  }) {
    final guidance = buildSwitchedGuidance(
      route: route,
      approachM: approachM,
      approachInstruction: l10n?.trail_switch_approach ?? '',
      localeCode: l10n?.localeName ?? _localeCode,
    );
    setState(() {
      _switchedTrailId = trailId;
      _switchedResponse = NavigateResponse(
        maneuvers: guidance.maneuvers,
        shape: const [],
      );
      _switchedManeuverStartM = guidance.startM;
      _switchedIndex = 0;
    });
    _pendingOpenOffTrailSheetOnResume = false;
    _rescueRouteNotifier.value = null;
    _liveSync.retargetTrail(trailId);
    final pos = _currentGeoFix();
    if (_uiVisible && pos != null) {
      _liveSync.disconnectLiveSse();
      _liveSync.connectLiveSse(pos);
    }
    if (l10n != null && trailName.isNotEmpty) {
      unawaited(
        _positionSource.setNotificationText(
          l10n.location_tracking_notification_text_navigating(trailName),
        ),
      );
    }
    _syncLockScreenSnapshot();
    _syncSwitchedManeuverIndex();
    NavTrace.instance.event('route', {
      'action': 'switch_trail',
      'trailId': trailId,
    });
  }

  void _syncSwitchedManeuverIndex() {
    if (_switchedResponse == null || !mounted) return;
    final along = _trackProgress.liveTrackMeters.value;
    if (along == null || !along.isFinite) return;
    final next = switchedManeuverIndex(
      _switchedManeuverStartM,
      along,
      _switchedIndex,
    );
    if (next == _switchedIndex) return;
    setState(() => _switchedIndex = next);
    _syncLockScreenSnapshot();
  }

  /// After a restart: G3 already re-applied the saved route (reason
  /// restore); this re-applies the trail id and the guidance.
  Future<void> _restoreSwitchedTrail() async {
    final saved = await readSwitchedTrailOverride();
    if (!mounted || saved == null) return;
    final l10n =
        _cachedL10n ?? (mounted ? AppLocalizations.of(context) : null);
    _adoptSwitchedTrail(
      trailId: saved.trailId,
      trailName: saved.trailName,
      route: saved.points,
      approachM: 0,
      l10n: l10n,
    );
    _hostController?.retargetSession(
      trailId: saved.trailId,
      trailName: saved.trailName,
    );
  }

  void _showSwitchFailure(
    TrailSwitchFailure failure,
    double? distanceM,
    AppLocalizations? l10n,
  ) {
    if (l10n == null) return;
    switch (failure) {
      case TrailSwitchFailure.noPosition:
        _switchToast(ToastType.warning, l10n.trail_switch_no_position);
      case TrailSwitchFailure.tooFar:
        final km = NumberFormat(
          '0.0',
          l10n.localeName,
        ).format((distanceM ?? 0) / 1000);
        _switchToast(ToastType.warning, l10n.trail_switch_too_far(km));
      case TrailSwitchFailure.badTrail:
        _switchToast(ToastType.error, l10n.trail_switch_failed);
    }
  }

  void _switchToast(ToastType type, String text) {
    ref
        .read(toastProvider.notifier)
        .add(
          ToastMessage(
            type: type,
            icon: type == ToastType.error
                ? FontAwesomeIcons.circleExclamation
                : FontAwesomeIcons.triangleExclamation,
            text: text,
          ),
        );
  }
```

Notes:
- `NavTrace` is G1's (C-1). If `lib/util/navigation/nav_trace.dart` does not exist, delete the four `NavTrace.instance.event(…)` lines; do not add a stub.
- `_localeCode` exists (`:716`).
- `onlineStatusProvider`, `apiProvider`, `OffTrailRouter`, `ToastMessage` and `FontAwesomeIcons` are already imported (`:46`, `:58`, `:63`, `:100`, `:13`).
- `computeValhallaAccessRoute` takes a `CancelToken?`; none is needed here, because the call is bounded by Dio's own timeouts and the screen checks `mounted` afterwards.

- [ ] **Step 9: Extend the wiring test.**

Append to `test/routes/navigation_screen_host_wiring_test.dart`, inside `main`:

```dart
  test('switchToTrail swaps the route through G3 and keeps the group', () {
    final body = _method(_screen, 'Future<bool> switchToTrail(');
    expect(body.contains('planTrailSwitch('), isTrue);
    expect(body.contains('replaceActiveRoute('), isTrue);
    expect(body.contains('RouteReplaceReason.switchTrail'), isTrue);
    expect(body.contains('newTrailId: trailId'), isTrue);
    final adopt = _method(_screen, 'void _adoptSwitchedTrail(');
    expect(adopt.contains('_liveSync.retargetTrail(trailId)'), isTrue);
    for (final forbidden in [
      '_groupSession.value = null',
      'clearBleGroupPeers',
      'clearGroup',
      'leaveGroup',
      'breadcrumb.clear',
    ]) {
      expect(body.contains(forbidden), isFalse, reason: forbidden);
      expect(adopt.contains(forbidden), isFalse, reason: forbidden);
    }
  });

  test('the active trail id follows the switch, group create does not', () {
    expect(_screen.contains('trailProvider(_activeTrailId)'), isTrue);
    expect(_screen.contains('_activeResponse.maneuvers'), isTrue);
    final groupCreateCalls = RegExp(
      r'trailId:\s*widget\.id',
    ).allMatches(_screen).length;
    expect(groupCreateCalls, greaterThanOrEqualTo(1));
  });

  test('a restored hike re-applies a switched trail', () {
    expect(_screen.contains('readSwitchedTrailOverride()'), isTrue);
    expect(_screen.contains('retargetSession('), isTrue);
  });
```

`groupCreateCalls` pins that `:1551` / `:1569` still pass `widget.id`. If those calls name the argument differently (for example `trailId: widget.id` is spelled `widget.id,` positionally), change the regex to the spelling used there.

Also append, at the top of `main` in the same file, a check on the live-sync controller:

```dart
  test('live sync can follow a new trail and stops sharing along-track', () {
    final sync = File(
      'lib/services/navigation/nav_live_sync_controller.dart',
    ).readAsStringSync();
    expect(sync.contains('void retargetTrail(String newTrailId)'), isTrue);
    expect(sync.contains('selfAlongM: _selfAlongM()'), isTrue);
    expect(sync.contains('alongTrackM: _selfAlongM()'), isTrue);
    expect(sync.contains('final String trailId;'), isFalse);
  });
```

- [ ] **Step 10: Run.**

Run: `cd app && flutter test test/util/navigation/trail_switch_route_test.dart test/routes/trail_switch_test.dart test/routes/navigation_screen_host_wiring_test.dart test/services/navigation/active_navigation_host_test.dart test/components/navigation/nav_mini_bar_test.dart`
Expected: PASS.

- [ ] **Step 11: Analyze.**

Run: `cd app && flutter analyze lib/util/navigation/trail_switch_route.dart lib/actions/launch_navigation.dart lib/routes/trail_detail_screen.dart lib/routes/trail_detail_map_screen.dart lib/routes/navigation_screen.dart lib/services/navigation/nav_live_sync_controller.dart lib/services/navigation/active_navigation_host.dart test/util/navigation/trail_switch_route_test.dart test/routes/trail_switch_test.dart test/routes/navigation_screen_host_wiring_test.dart`
Expected: `No issues found!`

**Constants and reasons:** all are in `trail_switch_route.dart`, each with its reason in the code comment:
- 50 m direct join (main plan / DF-9);
- 5 000 m maximum;
- 25 m straight-line step;
- 1 m dedupe;
- 200 m approach-end tolerance;
- 30 m maneuver lead;
- 5 s DEM prefetch.

**Edge cases:**
- **No GPS fix yet:** `trail_switch_no_position`, nothing changes.
- **More than 3 km away:** `trail_switch_too_far(km)`.
- **Trail without a usable GPX:** the trail page shows `trail_switch_failed` before the dialog.
- **Valhalla times out or the device is offline:** terrain router, then the straight line, with the `trail_switch_straight_line` warning. A switch is never refused for lack of a route, because the hiker asked for it and the straight line is honest about itself.
- **Switching twice:** works the same. `_activeTrailId` follows the latest switch; `retargetTrail` ignores the same id.
- **Switching to the trail the hike started on:** allowed when the session trail is already another one. `trailPageNavAction` compares with the session's current trail.
- **During an own SOS:** allowed. The SOS keeps its id and now reports `_activeTrailId` on resend.
- **A recording:** never switches. Trail pages show „Înapoi la tură”.
- **Restart after a switch:** the ObjectBox row still holds the original trail id (no ObjectBox change). G3 restores the saved route; G6 re-reads the override file and re-applies the id, the name, the guidance and the live sync. Until then, ETA and the route are already right (G3), and only the notification and the reports follow a moment later.

**What must NOT change:**
- The group (code, server group, BLE peers).
- Breadcrumb, stats and recording.
- `navigationProvider` and its family key.
- `TrailManeuverSynthesizer`.
- `OffTrailRouter`.
- The trail-page buttons' look and place.
- No server change: `PingGroup` keeps the group's `meta.TrailID`, and `Heartbeat` accepts the new `trailId`.

**References:**
- Backend: `db/routes/trail_live_groups.go:700-784` (`PingGroup`), `db/routes/trail_live.go:485-557` (`Heartbeat`).
- `util/navigation/off_trail_router.dart:981-995`, `:1595-1610`.
- `util/navigation/trail_maneuver_synthesizer.dart:79-84`.
- `util/navigation/eta_calculator.dart:11-25`, `:104`.
- `util/live/group_alert_watcher.dart` (`_computeBehindMeters` returns null when either along is null).

## Integration notes

Phase 2 runs alone, after Phase 1 is integrated and verified. Do these after G6.4, in order.

1. **G5's lifecycle resume must not open a sheet into the offstage navigator.** `didChangeAppLifecycleState` (`navigation_screen.dart:2782-2789`, owned by G5 in Phase 1, by G6 in Phase 2 for this one condition) opens the pending off-trail sheet on resume. While minimised, that sheet would be pushed into the invisible host navigator. Before:

   ```dart
          if (_pendingOpenOffTrailSheetOnResume &&
              _trackProgress.isOffTrailAlerting) {
   ```

   after:

   ```dart
          if (_pendingOpenOffTrailSheetOnResume &&
              _hostVisible &&
              _trackProgress.isOffTrailAlerting) {
   ```

   The flag stays set while minimised, so `_onHostVisibilityChanged` (G6.1 step 9g) opens the sheet when the hike is shown. Any map push in that resume block (`_mapSources.pushOffTrailSource`, E5's breadcrumb push) is already a no-op while minimised, because `detachStyle()` cleared `_loadedStyle` and there is no map controller.

2. **G3 checks (Contract notes, (a) and (b)).** Do all of these, and fix any mismatch in G6's files only:
   - Open G3's `NavSessionPersistence` restore and confirm that a `restore` re-apply does not rewrite `reason` / `trailId` / `trailName` in `active_route_override.json`.
   - Confirm that the replaced-route layer is added from `_onStyleLoaded`.
   - Confirm that the written `reason` string is `switchTrail`. If it is not, adjust the literal in `parseSwitchedTrailOverride` and in its test.
   - If (a) is not true, stop and report to the coordinator: the fix is one line in G3's file, and G6 does not edit it.

3. **G1 trace.**
   - If `NavTrace` exists, the `switch_trail` event is in.
   - G1's camera-follow change (`onFix(moveMarker:)`) does not interact with hosting: `_cameraFollow` keeps running while minimised and only its camera callbacks become no-ops.

4. **G4 SOS routes.**
   - An incoming SOS pushes its route (`/sos/incoming` or the name G4 used) on the router. With the hike visible, the host auto-minimises and the alert page shows. The mini bar stays on top, red if the phone's own SOS is active.
   - Returning to the hike is one tap on the bar, or Back from a tab root.
   - Nothing to change in G4's files.

5. **„Continui tura?” dialog (G3 correction 8, in `main.dart`).** It runs before `_pushNavigationResume`, so before any hike exists in the host. It uses the router's navigator context, as today. Nothing to change.

6. **Analyzer and tests, whole app:**
   - `cd app && flutter analyze` → `No issues found!`
   - `cd app && flutter test` → all green, including Phase 1's suites and the A9 replay.

## Verification checklist

Run on the iPhone 17 simulator and an Android emulator. Use a local backend or the laptop backend (memory: field-test data sources). **Never trigger an SOS against the production server.** For the SOS-red check, use the app's SOS flow against the local backend only, or override `navMiniBarSosActiveProvider` in a debug build.

- [ ] Start navigation on a trail from its page. The hike opens with no flash of an empty page, and Back from it hides the hike into the mini bar and opens the Explore map (owner decision 2026-11-22). The Stop button still shows „Termini tura?”.
- [ ] Tap the new map button (above the right controls; it does not overlap the 3D, recenter, compass or SOS buttons, both with the sheet collapsed and expanded):
  - the Explore map opens with its own native map;
  - the blue dot follows the hike's position;
  - the mini bar shows „În tură · {trail} · {km} km”;
  - the search bar sits below the mini bar, not under it.
- [ ] Switch through all tabs (Explore, Comunitate, Salvate, Eu, Creează). The mini bar is on every one, and each tap on it brings the hike back with the same breadcrumb, stats and timer. The map is drawn again with every layer: trail outline, breadcrumb, off-trail line, terrain intel.
- [ ] While minimised, walk off the trail (simulated GPX). The notification arrives. A check-in brings the hike forward with its dialog. „Ajutor” from the notification opens the SOS dialog on the visible hike.
- [ ] Android back:
  - on a pushed page while minimised: pops the page;
  - at a tab root while minimised: shows the hike;
  - on the visible hike: hides it (mini bar + Explore map); Back again at the tab root brings it back;
  - with a sheet open: closes the sheet.
- [ ] iOS swipe from the left edge: no effect on the visible hike; normal on pushed pages while minimised.
- [ ] Only one location stream:
  - in G1's nav trace, the fix rate is unchanged while minimised;
  - `adb shell dumpsys location` on Android shows one active request from the app while minimised and while visible.
- [ ] Open another trail's page while minimised. The button reads „Schimbă pe traseul ăsta” (round button on the trail page, full-width on the trail map page). „Rămân pe al meu” changes nothing. „Schimbă”:
  - brings the hike back on the new trail;
  - the old breadcrumb stays drawn and the stats keep counting;
  - the approach line runs from you to the nearest point of the new trail;
  - the banner says „Mergi până la traseu”;
  - the notification names the new trail.
- [ ] The same with the network off (airplane mode, cached DEM): the switch still works (terrain or straight line). With no DEM, the „N-am găsit drum…” warning appears.
- [ ] More than 3 km away: „Traseul ăsta e la X km de tine…”, nothing changes.
- [ ] On the page of the trail being walked, and on any page during a free recording: „Înapoi la tură”.
- [ ] Group: a second phone in the same group still sees you, with the same group code. No „X a rămas în urmă” alert compares you after the switch.
- [ ] Kill the app after a switch and reopen it. The hike opens visible, on the new trail (route, name in the notification, guidance).
- [ ] Finish the hike with „Salvează”. „Tura terminată” opens, Back from it lands on the map, the mini bar is gone, and the map tab has its own GPS again.
- [ ] Landscape on the iPhone simulator: the mini bar text does not run under the notch. If it does, note it for the owner (open question 7); do not fix it in this wave.

## Open questions for the owner

**Answered by the owner on 2026-11-22** (details in `02-amendments.md` §6):

1. **Back on the visible hike:** Back hides the hike (the alternative, not the default). „Termini tura?” stays on the Stop button only. Applied above in `_onBack`, the behaviour table and the test.
2. **Back at a tab root while the hike is minimised:** brings the hike back (default).
3. **After the app was killed, the hike reopens visible:** default kept (not asked; no objection).
4. **Switch limit: 3 km** (not 5 km). Applied in `kTrailSwitchMaxApproachM`.
5. **Offline switch does not prefer marked paths:** default kept for this wave.
6. **Elevation chart after a switch:** the new trail's full profile (default).
7. **Mini bar on every screen:** yes (default).
8. **The map button opens the Explore map:** yes (default). Back uses the same target.
