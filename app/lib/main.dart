import 'dart:async';
import 'dart:io';

import 'package:cookie_jar/cookie_jar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:form_builder_validators/form_builder_validators.dart';
import 'package:go_router/go_router.dart';
import 'package:maplibre/maplibre.dart' as ml;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:quick_actions/quick_actions.dart';
import 'package:receive_sharing_intent/receive_sharing_intent.dart';
import 'package:hiiko/components/toast_overlay.dart';
import 'package:hiiko/entities/active_navigation_entity.dart';
import 'package:hiiko/entities/trail_entity.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/cookie_jar_provider.dart';
import 'package:hiiko/models/navigate_response.dart';
import 'package:hiiko/provider/objectbox_store_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/region/tile_proxy_provider.dart';
import 'package:hiiko/provider/smart_outdoor_prefs_provider.dart';
import 'package:hiiko/provider/toast_provider.dart';
import 'package:hiiko/provider/trail/trail_sync_provider.dart';
import 'package:hiiko/provider/welcome/welcome_seen_provider.dart';
import 'package:hiiko/routes/incoming_sos_screen.dart';
import 'package:hiiko/services/tile_proxy_server.dart';
import 'package:hiiko/services/user_ca_trust.dart';
import 'package:hiiko/util/account_routes.dart';
import 'package:hiiko/util/app_config.dart';
import 'package:hiiko/util/image_cache.dart';
import 'package:hiiko/util/server_url.dart';
import 'package:hiiko/provider/account_scope_invalidation.dart';
import 'package:hiiko/store/active_navigation_store.dart' as active_nav;
import 'package:hiiko/store/breadcrumb_slab_store.dart';
import 'package:hiiko/store/local_photo_store.dart';
import 'package:hiiko/store/local_trail_store.dart';
import 'package:hiiko/actions/launch_navigation.dart';
import 'package:hiiko/services/app_shortcuts.dart';
import 'package:hiiko/services/local_notifications_bootstrap.dart';
import 'package:hiiko/services/offline_auto_update_coordinator.dart';
import 'package:hiiko/services/outbox/live_outbox.dart';
import 'package:hiiko/services/session_gap_backfill.dart';
import 'package:hiiko/services/ble/ble_mesh_engine.dart';
import 'package:hiiko/services/navigation/active_navigation_host.dart';
import 'package:hiiko/services/navigation/nav_session_persistence.dart'
    show ActiveRouteOverrideStore, NavSessionValidator;
import 'package:hiiko/services/sos/incoming_sos_bus.dart';
import 'package:hiiko/services/sos/sos_controller.dart';
import 'package:hiiko/services/sos/sos_passive_listen.dart';
import 'package:hiiko/services/tracelet_position_source.dart';
import 'package:hiiko/util/crash_log.dart';
import 'package:hiiko/util/crash_loop_guard.dart';
import 'package:hiiko/util/navigation/smart_outdoor_prefs_store.dart';

import 'i18n/app_localizations.dart';
import 'objectbox.g.dart';
import 'provider/router_provider.dart';
import 'provider/local_settings_provider.dart';
import 'theme/theme.dart';
import 'provider/group_session_provider.dart';
import 'provider/pending_launch_location_provider.dart';
import 'provider/pending_trail_import_provider.dart';
import 'util/inbound_uri_guard.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Wave F E1/E0b: before anything that can crash (store, proxy, restore).
  await installCrashLogging();
  await CrashLoopGuard.instance.onLaunch();

  // On Android, dart:io trusts only system CAs, so self-hosted instances
  // behind a user-installed private root CA fail TLS (#1255). This must run
  // before the tile proxy or any HTTP client connects. Certificates are read
  // once per launch, so a CA installed while the app runs needs a restart.
  // Best-effort: never throws.
  await trustUserCaCertificates();

  final appDocDir = await getApplicationDocumentsDirectory();

  final dbPath = p.join(appDocDir.path, "objectbox");
  final store = await openStore(directory: dbPath);
  final proxyServer = await TileProxyServer.start(store);

  final cookiePath = p.join(appDocDir.path, ".cookies");
  final cookieDir = Directory(cookiePath);
  if (!await cookieDir.exists()) {
    await cookieDir.create(recursive: true);
  }

  final jar = PersistCookieJar(
    storage: FileStorage(cookiePath),
    ignoreExpires: false,
  );
  HiikoImageCacheManager.cookieJar = jar;

  // Existing installs that were signed in to a different server than the fixed
  // kDefaultServerUrl are reset to signed-out guest state so no request is
  // ever issued to another host. Release any unsynced captures to guest BEFORE
  // removing the stale UserEntity so recorded hikes are never stranded.
  await resetStaleServerUsers(store, jar);

  // Fire-and-forget: the setting persists in MapLibre's own database, and a
  // map surfacing before it lands only misses caching for the first tiles.
  unawaited(_raiseAmbientTileCacheSize());

  final appSupportDir = await getApplicationSupportDirectory();
  final breadcrumbSlabStore = BreadcrumbSlabStore.forDirectory(appSupportDir);
  final welcomeSeenStore = WelcomeSeenStore.forDirectory(appSupportDir);
  final smartOutdoorPrefsStore = SmartOutdoorPrefsStore(
    directory: () async => appSupportDir,
  );
  final initialSmartOutdoorPrefs = await smartOutdoorPrefsStore.load();

  runApp(
    ProviderScope(
      retry: _providerRetry,
      overrides: [
        objectBoxProvider.overrideWithValue(store),
        tileProxyBaseUrlProvider.overrideWithValue(proxyServer.baseUrl),
        tileProxyServerProvider.overrideWithValue(proxyServer),
        cookieJarProvider.overrideWithValue(jar),
        breadcrumbSlabStoreProvider.overrideWithValue(breadcrumbSlabStore),
        welcomeSeenStoreProvider.overrideWithValue(welcomeSeenStore),
        smartOutdoorPrefsStoreProvider.overrideWithValue(
          smartOutdoorPrefsStore,
        ),
        initialSmartOutdoorPrefsProvider.overrideWithValue(
          initialSmartOutdoorPrefs,
        ),
      ],
      child: MainApp(),
    ),
  );
}

/// Releases unsynced local captures of any cached [UserEntity] whose server URL
/// differs from [kDefaultServerUrl] to guest (`owner = null`) before deleting
/// the stale user rows and clearing cookies.
@visibleForTesting
Future<void> resetStaleServerUsers(
  Store store,
  CookieJar jar, {
  Future<int> Function(Store store, String ownerAccountId)? releaseToGuest,
}) async {
  final userBox = store.box<UserEntity>();
  final staleUsers = userBox
      .getAll()
      .where(
        (u) =>
            (normalizeServerUrl(u.serverUrl) ?? u.serverUrl) !=
            kDefaultServerUrl,
      )
      .toList();
  if (staleUsers.isEmpty) return;

  final release =
      releaseToGuest ??
      (s, ownerAccountId) async =>
          releaseUnsyncedTrailsToGuest(s, ownerAccountId);
  for (final user in staleUsers) {
    await release(store, user.id);
  }
  userBox.removeMany(staleUsers.map((u) => u.obxId).toList());
  await jar.deleteAll();
}

/// Whether [uri] is a gated auth screen (`/login?gate=1` or `/register?gate=1`)
/// that pops back to its caller instead of running the post-auth redirect.
bool _isGatedAuthUri(Uri uri) {
  final path = uri.path;
  return uri.queryParameters['gate'] == '1' &&
      (path == AccountRoutes.login || path == AccountRoutes.register);
}

/// Whether [uri] is a cold-start or non-gated auth route whose router redirect
/// will pick up a pending external import/shortcut automatically.
@visibleForTesting
bool isRedirectHandledOutsideUri(Uri uri) {
  if (_isGatedAuthUri(uri)) return false;
  final path = uri.path;
  return path == '' ||
      path == '/' ||
      path == AccountRoutes.login ||
      path == AccountRoutes.register ||
      path == AccountRoutes.welcome;
}

Uri _effectiveTopUri(GoRouter router) {
  final config = router.routerDelegate.currentConfiguration;
  final topMatch = config.matches.lastOrNull;
  return topMatch is ImperativeRouteMatch ? topMatch.matches.uri : config.uri;
}

/// Opens [location] on [router] for an inbound external intent (file share or
/// app shortcut). Returns `true` when the router redirect will handle it, or
/// `false` when handled directly here.
///
/// When a gated auth route (`/login?gate=1` or `/register?gate=1`) is on top,
/// waits for that gate route to pop before pushing [location] so the pending
/// import/shortcut is never suppressed and never interrupts an active sign-in.
@visibleForTesting
bool openLocationFromOutside(
  GoRouter router,
  String location, {
  void Function(VoidCallback detach)? onAttachGateWaiter,
}) {
  final effectiveUri = _effectiveTopUri(router);
  if (isRedirectHandledOutsideUri(effectiveUri)) return true;

  if (_isGatedAuthUri(effectiveUri)) {
    void onRouteChange() {
      final latestUri = _effectiveTopUri(router);
      if (_isGatedAuthUri(latestUri)) return;
      router.routerDelegate.removeListener(onRouteChange);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final afterPopUri = _effectiveTopUri(router);
        if (afterPopUri.path != location) {
          router.push(location);
        }
      });
    }

    router.routerDelegate.addListener(onRouteChange);
    onAttachGateWaiter?.call(
      () => router.routerDelegate.removeListener(onRouteChange),
    );
    return false;
  }

  if (effectiveUri.path != location) {
    router.push(location);
  }
  return false;
}

/// Consumes the one-time [sessionExpiredProvider] flag at the app root and
/// displays `session_expired_message` via [ToastOverlay]'s root `SnackBar`.
class SessionExpiredListener extends ConsumerStatefulWidget {
  const SessionExpiredListener({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<SessionExpiredListener> createState() =>
      _SessionExpiredListenerState();
}

class _SessionExpiredListenerState
    extends ConsumerState<SessionExpiredListener> {
  ProviderSubscription<bool>? _sub;
  bool _scheduled = false;

  @override
  void initState() {
    super.initState();
    _sub = ref.listenManual<bool>(sessionExpiredProvider, (_, expired) {
      if (expired) _scheduleToast();
    }, fireImmediately: true);
  }

  void _scheduleToast() {
    if (_scheduled) return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (!mounted) return;
      if (!ref.read(sessionExpiredProvider)) return;
      final l10n = AppLocalizations.of(context);
      // No localizations above this widget yet: keep the flag for the next
      // frame instead of showing a hard-coded string.
      if (l10n == null) {
        _scheduleToast();
        return;
      }
      ref.read(sessionExpiredProvider.notifier).consume();
      final message = l10n.session_expired_message;
      ref
          .read(toastProvider.notifier)
          .add(
            ToastMessage(
              type: ToastType.warning,
              icon: FontAwesomeIcons.circleExclamation,
              text: message,
            ),
          );
    });
  }

  @override
  void dispose() {
    _sub?.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Global provider retry policy, replacing Riverpod's default of 10 attempts
/// over ~45 s. Every keepAlive provider inherited that default, so a single
/// offline window — routine on a trail — fired a burst of up to 10 radio
/// wakeups per failing provider. At most 2 retries (400 ms, then 800 ms),
/// matching the tuning `trailFilterRetry` already established; individual
/// providers can still override via `@Riverpod(retry: ...)`.
Duration? _providerRetry(int retryCount, Object error) {
  if (retryCount >= 2) return null;
  return Duration(milliseconds: 400 * (1 << retryCount));
}

/// Raises MapLibre's ambient tile cache above its 50 MB default.
///
/// Measured panning pulls roughly 80 MB of tiles per 90 seconds, so at the
/// default the cache evicts faster than it fills and panning back over ground
/// covered a minute ago refetches all of it. Every byte the app pulls is
/// camera-driven tile traffic (an idle map measured exactly zero), so this is
/// the main lever on data use.
///
/// Nearly all of that volume is the hillshade raster-DEM source (~384 KB per
/// 512 px tile, vs tens of KB per vector tile), so the cache is sized for DEM:
/// 512 MB holds ~1300 DEM tiles — enough that browsing back over a
/// region-sized area at z8–12 serves from cache instead of refetching.
///
/// Best-effort: unsupported platforms and native failures are logged and
/// ignored, since a wrong cache size must never stop the app from starting.
Future<void> _raiseAmbientTileCacheSize() async {
  if (!ml.OfflineManager.isSupported) return;
  try {
    final manager = await ml.OfflineManager.createInstance();
    try {
      await manager.setMaximumAmbientCacheSize(bytes: 512 * 1024 * 1024);
    } finally {
      // Releases this JNI handle only — the native manager is a singleton
      // and the cache setting persists in its database.
      manager.dispose();
    }
  } catch (e) {
    debugPrint('main: ambient tile cache size not applied — $e');
  }
}

/// Coordinates the app-root upload-drain and session-validation retry hooks:
/// - `sessionValidatedProvider` false→true edge: kicks `drainIfOnline()` once
///   a cached session finishes background validation (or re-validates after an
///   offline startup).
/// - `onlineStatusProvider` false→true edge: kicks `drainIfOnline()` when
///   already validated (otherwise `Auth` retries validation first, and the
///   resulting `sessionValidatedProvider` false→true edge kicks the drain).
/// - `AppLifecycleState.resumed`: retries pending validation if unvalidated,
///   else kicks `drainIfOnline()`.
/// - Cold-start auth settlement: only kicks when `sessionValidatedProvider` is
///   already true (otherwise waits for the false→true edge above).
@visibleForTesting
class AppSyncDrainController {
  AppSyncDrainController._({
    required bool Function() readSessionValidated,
    required UserEntity? Function() readAuthUser,
    required Future<void> Function() triggerDrain,
    required Future<void> Function() retryPendingValidation,
    required Future<void> Function() triggerOfflineAutoUpdate,
    required ProviderSubscription<bool> Function(
      void Function(bool? prev, bool next) listener,
    )
    listenSessionValidated,
    required ProviderSubscription<bool> Function(
      void Function(bool? prev, bool next) listener,
    )
    listenOnlineStatus,
  }) : _readSessionValidated = readSessionValidated,
       _readAuthUser = readAuthUser,
       _triggerDrain = triggerDrain,
       _retryPendingValidation = retryPendingValidation,
       _triggerOfflineAutoUpdate = triggerOfflineAutoUpdate {
    _sessionValidatedSub = listenSessionValidated((bool? prev, bool next) {
      if (prev == false && next == true && _readAuthUser() != null) {
        _coldStartDrainKicked = true;
        unawaited(_triggerDrain());
      }
    });
    _onlineStatusSub = listenOnlineStatus((bool? prev, bool next) {
      if (prev == false && next == true) {
        unawaited(_triggerOfflineAutoUpdate());
        if (_readSessionValidated()) {
          unawaited(_triggerDrain());
        }
      }
    });
  }

  static Future<void> _runOfflineAutoUpdateSafe(
    Future<OfflineAutoUpdateResult> Function() runner,
  ) async {
    try {
      await runner();
    } catch (_) {}
  }

  factory AppSyncDrainController.forWidgetRef(WidgetRef ref) =>
      AppSyncDrainController._(
        readSessionValidated: () => ref.read(sessionValidatedProvider),
        readAuthUser: () => ref.read(authProvider).value,
        triggerDrain: () =>
            ref.read(trailSyncProvider.notifier).drainIfOnline(),
        retryPendingValidation: () =>
            ref.read(authProvider.notifier).retryPendingValidation(),
        triggerOfflineAutoUpdate: () => _runOfflineAutoUpdateSafe(
          () => ref.read(offlineAutoUpdateCoordinatorProvider).runIfEligible(),
        ),
        listenSessionValidated: (listener) =>
            ref.listenManual<bool>(sessionValidatedProvider, listener),
        listenOnlineStatus: (listener) =>
            ref.listenManual<bool>(onlineStatusProvider, listener),
      );

  factory AppSyncDrainController.forContainer(ProviderContainer container) =>
      AppSyncDrainController._(
        readSessionValidated: () => container.read(sessionValidatedProvider),
        readAuthUser: () => container.read(authProvider).value,
        triggerDrain: () =>
            container.read(trailSyncProvider.notifier).drainIfOnline(),
        retryPendingValidation: () =>
            container.read(authProvider.notifier).retryPendingValidation(),
        triggerOfflineAutoUpdate: () => _runOfflineAutoUpdateSafe(
          () => container
              .read(offlineAutoUpdateCoordinatorProvider)
              .runIfEligible(),
        ),
        listenSessionValidated: (listener) =>
            container.listen<bool>(sessionValidatedProvider, listener),
        listenOnlineStatus: (listener) =>
            container.listen<bool>(onlineStatusProvider, listener),
      );

  final bool Function() _readSessionValidated;
  final UserEntity? Function() _readAuthUser;
  final Future<void> Function() _triggerDrain;
  final Future<void> Function() _retryPendingValidation;
  final Future<void> Function() _triggerOfflineAutoUpdate;

  late final ProviderSubscription<bool> _sessionValidatedSub;
  late final ProviderSubscription<bool> _onlineStatusSub;
  bool _coldStartDrainKicked = false;

  void onAuthSettled(UserEntity? user) {
    if (user == null) return;
    if (!_readSessionValidated()) return;
    if (!_coldStartDrainKicked) {
      _coldStartDrainKicked = true;
      unawaited(_triggerDrain());
    }
  }

  void onAppResumed() {
    unawaited(_triggerOfflineAutoUpdate());
    if (!_readSessionValidated()) {
      unawaited(_retryPendingValidation());
      return;
    }
    unawaited(_triggerDrain());
  }

  void dispose() {
    _sessionValidatedSub.close();
    _onlineStatusSub.close();
  }
}

class MainApp extends ConsumerStatefulWidget {
  const MainApp({super.key});

  @override
  ConsumerState<MainApp> createState() => _MainAppState();
}

class _MainAppState extends ConsumerState<MainApp> with WidgetsBindingObserver {
  bool _resumeHandled = false;
  ProviderSubscription? _authSub;

  // Account-switch cache invalidation: tracks the last-seen auth
  // user id so a change is detected exactly once per switch, without acting
  // on the listener's first (baseline) emission.
  String? _lastAuthUserId;
  bool _authSeen = false;

  // Coordinates the deferred-upload drain triggers (sessionValidatedProvider
  // false->true edge, onlineStatusProvider false->true edge, cold-start when
  // already validated, and AppLifecycleState.resumed). Closed in [dispose].
  late final AppSyncDrainController _syncDrainController;

  StreamSubscription<List<SharedMediaFile>>? _shareSub;

  /// Puts the incoming-SOS page on screen (Wave F D2).
  late final IncomingSosPresenter _sosPresenter;

  /// Keeps the Bluetooth radio in its passive scan while the app is in the
  /// foreground, so a nearby SOS is heard without a hike (amendments AM-5).
  late final SosPassiveListen _sosPassiveListen;

  final _quickActions = const QuickActions();
  Locale? _shortcutsLocale;

  VoidCallback? _resumeRouteWaiter;
  GoRouter? _resumeRouteWaiterRouter;
  VoidCallback? _outsideGateWaiterDetach;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    // Seed the app-wide online status as early as possible; unawaited since
    // startup must not block on a network probe.
    unawaited(ref.read(onlineStatusProvider.notifier).refresh());

    // The startup orphan sweep: a photo directory left behind by a crash
    // between "server accepted the create" and "local files deleted" is
    // reclaimed here. `unsyncedLocalIds` includes rows still `uploading`
    // after a crash, so a resume-in-progress upload's photos are never swept
    // out from under it. Unawaited so app start never blocks on filesystem
    // work; independent of the drain kicks below.
    final store = ref.read(objectBoxProvider);
    unawaited(
      Future(
        () => sweepOrphanedUnsyncedPhotos(keepLocalIds: unsyncedLocalIds(store)),
      ),
    );

    // Attach session-validation, connectivity-regained, cold-start, and
    // foreground-resume upload-drain triggers. Closed in [dispose].
    _syncDrainController = AppSyncDrainController.forWidgetRef(ref);

    // Initialize the generic live/offline outbox on startup so queued reports,
    // votes, and trail edits flush once online and maintain periodic retries.
    ref.read(liveOutboxProvider);

    // Bluetooth SOS packets reach the incoming-SOS bus from every screen, not
    // only from navigation (the radio itself still runs only while a feature
    // holds it).
    ref.read(incomingSosBleBridgeProvider);
    _sosPresenter = IncomingSosPresenter(
      bus: ref.read(incomingSosBusProvider),
      router: () => ref.read(routerProvider),
    );
    // A saved hike is reopened after the splash: the SOS page waits for it,
    // so navigation never opens on top of the page.
    if (active_nav.read(store) != null) _sosPresenter.holdColdStart();
    _sosPresenter.attach(initialState: WidgetsBinding.instance.lifecycleState);
    final bleEngine = ref.read(bleMeshEngineProvider);
    _sosPassiveListen = SosPassiveListen(
      hasPermission: bleEngine.checkPermissions,
      retain: () => bleEngine.retainFeature(BleRadioFeature.appSosListen),
      release: () => bleEngine.releaseFeature(BleRadioFeature.appSosListen),
    );
    // First frame counts as resumed, as in the SOS presenter.
    unawaited(
      _sosPassiveListen.onLifecycle(
        WidgetsBinding.instance.lifecycleState ?? AppLifecycleState.resumed,
      ),
    );

    // One-shot resume check that waits for auth to settle so the GoRouter
    // redirect (which bounces unauthenticated users to /welcome) does not
    // race the resume-dialog push. Also replays a buffered share once a
    // signed-in user is available.
    _authSub = ref.listenManual<AsyncValue<UserEntity?>>(authProvider, (
      AsyncValue<UserEntity?>? prev,
      AsyncValue<UserEntity?> next,
    ) {
      if (next.isLoading) return;

      // Drop every keepAlive cache holding account-scoped state on any auth
      // user-id change. `_authSeen` gates this: `fireImmediately:
      // true` makes the first emission a baseline, not a change, so it must
      // not trigger an invalidation.
      final userId = next.value?.id;
      if (_authSeen && userId != _lastAuthUserId) {
        invalidateAccountScopedProviders(ref);
      }
      _authSeen = true;
      _lastAuthUserId = userId;

      _syncDrainController.onAuthSettled(next.value);

      if (_resumeHandled) return;
      _resumeHandled = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _maybeResume());
    }, fireImmediately: true);

    // Inbound share intents: while running (stream) and cold-start (initial).
    _shareSub = ReceiveSharingIntent.instance.getMediaStream().listen((files) {
      if (files.isEmpty) return;
      _handleShare(files);
    }, onError: (_) {});

    ReceiveSharingIntent.instance.getInitialMedia().then((files) {
      if (files.isEmpty) return;
      _handleShare(files);
      // Tell the plugin we consumed it so it isn't redelivered on the next
      // getInitialMedia() call.
      ReceiveSharingIntent.instance.reset();
    });

    // App shortcuts: while running, and the one that launched the app.
    unawaited(_quickActions.initialize(_handleShortcut).catchError((_) {}));

    InboundGroupLinkHandler.onGroupCode = (code) {
      if (!mounted) return;
      ref.read(pendingGroupJoinCodeProvider.notifier).setCode(code);
    };
    final defaultUri = Uri.tryParse(
      WidgetsBinding.instance.platformDispatcher.defaultRouteName,
    );
    if (defaultUri != null) {
      final code = extractGroupCodeFromUri(defaultUri);
      if (code != null) {
        ref.read(pendingGroupJoinCodeProvider.notifier).setCode(code);
      }
    }
  }

  // The foreground trigger.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _sosPresenter.onLifecycle(state);
    unawaited(_sosPassiveListen.onLifecycle(state));
    if (state == AppLifecycleState.resumed) {
      if (!ref.read(onlineStatusProvider)) {
        unawaited(ref.read(onlineStatusProvider.notifier).refresh());
      }
      _syncDrainController.onAppResumed();
      // The wall clock may have been corrected while away: the SOS owner
      // checks it before anything is judged by a local age.
      unawaited(ref.read(mySosProvider.notifier).onAppResumed());
      unawaited(ref.read(liveOutboxProvider.notifier).onAppResumed());
    }
  }

  @override
  void dispose() {
    InboundGroupLinkHandler.onGroupCode = null;
    WidgetsBinding.instance.removeObserver(this);
    _authSub?.close();
    _syncDrainController.dispose();
    _shareSub?.cancel();
    _detachResumeRouteWaiter();
    _outsideGateWaiterDetach?.call();
    _outsideGateWaiterDetach = null;
    _sosPresenter.dispose();
    unawaited(_sosPassiveListen.dispose());
    super.dispose();
  }

  /// Hands an inbound file to `TrailSourceSelectScreen` through
  /// [pendingTrailImportProvider], so it is imported from the same screen and
  /// with the same loading state as + → Import file.
  void _handleShare(List<SharedMediaFile> files) {
    // Single-trail import: take the first shared file, ignore any extras.
    ref.read(pendingTrailImportProvider.notifier).set(files.first.path);
    // Already on the import screen: it picks the file up itself.
    _openFromOutside('/trail/create');
  }

  /// Opens the screen an app shortcut points at — from the long-press menu on
  /// the launcher icon, or a shortcut pinned to the home screen.
  ///
  /// A running recording or navigation session wins over every shortcut: its
  /// screen cannot be left while it runs, so the app coming to the front
  /// already shows it, and on a cold start [_maybeResume] reopens it. Opening
  /// the source selector on top would let a second session start.
  void _handleShortcut(String type) {
    final location = shortcutLocation(type);
    if (location == null) return;
    if (active_nav.read(ref.read(objectBoxProvider)) != null) return;

    final pending = ref.read(pendingLaunchLocationProvider.notifier)
      ..set(location);
    // Opened directly: nothing is left for the redirect to pick up.
    if (!_openFromOutside(location)) pending.take();
  }

  /// Shows [location] for something handed to the app from outside it, and
  /// returns whether that is left to the router redirect.
  ///
  /// On a cold start the router is still on the `/` splash, and its redirect
  /// lands on the pending target instead of `/map` once auth settles. On an
  /// auth route the same redirect takes over after login. Anywhere else the
  /// screen is pushed on top, so whatever was open stays underneath — unless
  /// it is already showing.
  bool _openFromOutside(String location) {
    // Release the splash's trail-reveal hold when a session is known: this is
    // usually a cold start, and making the target wait out a ~700ms animation
    // is exactly the splash flash it exists to avoid. Signed out, the hold
    // stays, so the reveal is not cut short only to land on /welcome.
    final canBypassSplash =
        ref.read(welcomeSeenProvider) ||
        ref.read(authProvider).value != null ||
        ref.read(objectBoxProvider).box<UserEntity>().getAll().isNotEmpty;
    if (canBypassSplash) ref.read(splashRevealProvider.notifier).complete();

    final router = ref.read(routerProvider);
    _outsideGateWaiterDetach?.call();
    _outsideGateWaiterDetach = null;
    return openLocationFromOutside(
      router,
      location,
      onAttachGateWaiter: (detach) => _outsideGateWaiterDetach = detach,
    );
  }

  /// Registers the app shortcuts, titled in the current language. Called from
  /// the app builder, so a language change re-titles them — pinned ones too,
  /// as they share the type ids — and skipped while the locale is unchanged.
  void _registerShortcuts(BuildContext context) {
    final locale = Localizations.localeOf(context);
    if (locale == _shortcutsLocale) return;
    _shortcutsLocale = locale;
    final l10n = AppLocalizations.of(context);
    if (l10n == null) return;
    unawaited(
      _quickActions.setShortcutItems(shortcutItems(l10n)).catchError((_) {}),
    );
  }

  /// Checks for a persisted active-navigation row and reopens the session it
  /// describes.
  ///
  /// A session whose native tracking is still running goes straight back to
  /// its screen: the foreground notification is up, the user can see it is
  /// live, and asking whether to resume something visibly in progress reads as
  /// a bug. Only a row whose tracking has already stopped — a stale session
  /// from an earlier launch — is worth a dialog, where resuming really is a
  /// question. Declining (or an unresolvable/non-nav row) clears it silently.
  void _maybeResume() {
    final store = ref.read(objectBoxProvider);
    final row = active_nav.read(store);
    if (row == null) {
      // No session to resume, but `stopOnTerminate: false` means a native
      // tracking service can outlive the process that started it (e.g. a
      // prior launch's declined resume) — reconcile so it never tracks
      // ownerless. No-op when nothing is running.
      unawaited(TraceletPositionSource.stopOrphanedTracking());
      return;
    }

    if (row.sessionType == ActiveSessionType.rec) {
      _resumeWhenRouterSettled(() => _maybeResumeRecording(store, row));
      return;
    }

    // Only nav-type rows are resumable below — an unresolvable/non-nav row
    // is dropped silently (and any surviving native tracking session with
    // it, see above).
    if (row.sessionType != ActiveSessionType.nav || row.trailId == null) {
      active_nav.clear(store);
      ref.read(breadcrumbSlabStoreProvider)?.clear();
      unawaited(TraceletPositionSource.stopOrphanedTracking());
      _sosPresenter.releaseColdStart();
      return;
    }

    // The session's own copy first: it exists for any navigated trail, while
    // the trail cache exists only for one this account downloaded. The cache
    // is the fallback for rows written before sessions carried their route.
    final response = readSessionNav(row) ?? readCachedNav(store, row.trailId!);
    if (response == null ||
        response.maneuvers.isEmpty ||
        response.shape.isEmpty ||
        !NavSessionValidator.isUsableRoute(response)) {
      // No route to navigate by, from either source — the row predates
      // navResponseJson and the trail was never downloaded, or both copies are
      // corrupt. Silently drop, no dialog.
      active_nav.clear(store);
      ref.read(breadcrumbSlabStoreProvider)?.clear();
      unawaited(TraceletPositionSource.stopOrphanedTracking());
      _sosPresenter.releaseColdStart();
      return;
    }

    final query = store
        .box<TrailEntity>()
        .query(TrailEntity_.id.equals(row.trailId!))
        .build();
    final trailEntity = query.findFirst();
    query.close();
    final trailName = trailEntity?.name ?? row.trailId!;

    _resumeWhenRouterSettled(
      () => _maybeResumeNavigation(store, row, response, trailName),
    );
  }

  /// Reopens a `.nav` session, or asks first when its tracking has stopped.
  Future<void> _maybeResumeNavigation(
    Store store,
    ActiveNavigationEntity row,
    NavigateResponse response,
    String trailName,
  ) async {
    // C7 / E0b: the two previous launches died within 30 s — ask instead of
    // reopening the hike silently.
    if (CrashLoopGuard.instance.isSafeStart) {
      final keep = await _askContinueAfterCrashes();
      if (keep == null) {
        // No navigator yet: leave the row, ask on the next launch.
        _sosPresenter.releaseColdStart();
        return;
      }
      if (!keep) {
        await _clearSavedSessionAfterCrashes(store);
        return;
      }
      await _pushNavigationResume(row, response);
      return;
    }

    if (await TraceletPositionSource.isTracking()) {
      await _pushNavigationResume(row, response);
      return;
    }

    // Read after the await — the navigator context can change while the
    // tracking state is being fetched.
    final ctx = navigatorKey.currentContext;
    if (ctx == null || !ctx.mounted) {
      _sosPresenter.releaseColdStart();
      return;
    }

    showDialog<bool>(
      context: ctx,
      builder: (dialogCtx) => AlertDialog(
        content: Text(
          AppLocalizations.of(dialogCtx)!.resume_navigation_prompt(trailName),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(false),
            child: Text(AppLocalizations.of(dialogCtx)!.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(true),
            child: Text(AppLocalizations.of(dialogCtx)!.resume),
          ),
        ],
      ),
    ).then((accepted) async {
      if (accepted == true) {
        await _pushNavigationResume(row, response);
      } else {
        // Declined: drop the row AND the native tracking session that
        // survived termination for it (stopOnTerminate: false).
        active_nav.clear(store);
        ref.read(breadcrumbSlabStoreProvider)?.clear();
        ActiveRouteOverrideStore.clearDocumentsInBackground();
        unawaited(TraceletPositionSource.stopOrphanedTracking());
        _sosPresenter.releaseColdStart();
      }
    });
  }

  /// Runs [action] once the router has left the `/` splash for a real route.
  ///
  /// Anything pushed while the splash is still up does not survive: the
  /// redirect leaves `/` as soon as auth settles and the reveal hold releases,
  /// and that rebuild discards imperative routes — the same failure
  /// [_runImportWhenRouterSettled] exists to avoid, and it takes the resume
  /// dialog with it just as readily as the pushed screen.
  ///
  /// Offline this was reliable rather than rare: the connectivity probe in the
  /// resume path only resolves once its request has timed out, which lands the
  /// push inside the reveal's 3.5s failsafe window, so the recording screen
  /// appeared for an instant and was then replaced by `/map`.
  ///
  /// The hold is released outright — as the share-import path does, and for
  /// the same reason: the reveal is decoration on a wait, and here there is a
  /// real destination to get to. An auth route means the optimistic cached
  /// session turned out invalid, so the resume is dropped rather than opened
  /// behind a login screen; the row survives for the next launch.
  void _resumeWhenRouterSettled(Future<void> Function() action) {
    _detachResumeRouteWaiter();

    ref.read(splashRevealProvider.notifier).complete();

    const authRoutes = {
      AccountRoutes.login,
      AccountRoutes.register,
      AccountRoutes.welcome,
    };
    final router = ref.read(routerProvider);

    void attempt() {
      final location = router.routerDelegate.currentConfiguration.uri.path;
      if (location == '/') return; // Still on the splash — keep waiting.

      _detachResumeRouteWaiter();
      if (authRoutes.contains(location)) {
        _sosPresenter.releaseColdStart();
        return;
      }

      unawaited(action());
    }

    _resumeRouteWaiter = attempt;
    _resumeRouteWaiterRouter = router;
    router.routerDelegate.addListener(attempt);
    attempt();
  }

  void _detachResumeRouteWaiter() {
    final waiter = _resumeRouteWaiter;
    if (waiter == null) return;
    _resumeRouteWaiterRouter?.routerDelegate.removeListener(waiter);
    _resumeRouteWaiter = null;
    _resumeRouteWaiterRouter = null;
  }

  /// Reopens a navigation session, re-probing connectivity first.
  ///
  /// The probe no longer selects a style path — there is one, and it resolves
  /// from a persisted `/map/style-sources` copy when the network is down, so a
  /// resumed session cannot hang waiting on that fetch. Resuming is still a
  /// good moment to settle `onlineStatusProvider`, which the sync drain keys
  /// off.
  Future<void> _pushNavigationResume(
    ActiveNavigationEntity row,
    NavigateResponse response,
  ) async {
    // Probe first: offline it only resolves once its request times out, and
    // every fix tracelet records between the backfill below and the screen
    // subscribing to `onLocation` is in neither — so the backfill goes last.
    await ref.read(onlineStatusProvider.notifier).refresh();
    // Splice in whatever tracelet recorded while the app was dead before the
    // screen seeds itself from this row — its resume seeds are family provider
    // keys, resolved once in initState, so they cannot be amended afterwards.
    await backfillSessionGap(
      row,
      ensureTraceletReady: _readyTraceletForBackfill,
      slabStore: ref.read(breadcrumbSlabStoreProvider),
    );
    navigatorKey.currentContext?.push(
      '/trail/${row.trailId}/navigate',
      // No fresh fix to seed on resume — same as a brand-new session pending
      // its first tracelet fix.
      extra: (response, row, null),
    );
    _sosPresenter.releaseColdStart();
  }

  /// Reopens a recording session. Re-probes connectivity for the same reason
  /// as [_pushNavigationResume] — to settle the app-wide online status, not
  /// to select a map style path.
  Future<void> _pushRecordingResume(ActiveNavigationEntity row) async {
    // See [_pushNavigationResume] — the probe goes first, and the backfill must
    // land before the screen reads the row.
    await ref.read(onlineStatusProvider.notifier).refresh();
    await backfillSessionGap(
      row,
      ensureTraceletReady: _readyTraceletForBackfill,
      slabStore: ref.read(breadcrumbSlabStoreProvider),
    );
    navigatorKey.currentContext?.push('/record', extra: row);
    _sosPresenter.releaseColdStart();
  }

  /// Readies tracelet's native SDK so [backfillSessionGap] can read its store.
  ///
  /// Until `ready()` has run in the process the SDK reports an empty store, and
  /// on a relaunch that has not happened yet: the recording screen is what
  /// normally readies it, and it does not exist until after the backfill. The
  /// screen readies it again with the same profile, as every later session in a
  /// process already does, so nothing about its own startup changes.
  ///
  /// Generic notification wording: a navigation session's trail-specific text is
  /// applied by the screen once the trail resolves, exactly as when the trail
  /// is still loading at `start()`.
  Future<void> _readyTraceletForBackfill() async {
    final ctx = navigatorKey.currentContext;
    final l10n = ctx == null ? null : AppLocalizations.of(ctx);
    if (l10n == null) return;
    await TraceletPositionSource.ensureReady(
      notificationTitle: l10n.location_tracking_notification_title,
      notificationText: l10n.location_tracking_notification_text,
    );
  }

  /// Resumes an in-progress `ActiveSessionType.rec` row — mirrors
  /// [_maybeResume]'s `.nav` dialog structure but with no trail name (a
  /// recording session has no trail) and skips `readCachedNav` entirely
  /// (there is no trail to look up). Accepting re-pushes `/record` seeded
  /// with the row; `NavigationScreen.initState` already rehydrates
  /// breadcrumb + stats generically from `resumeSession`.
  Future<void> _maybeResumeRecording(
    Store store,
    ActiveNavigationEntity row,
  ) async {
    // C7 / E0b: same crash-loop question as for a navigation session.
    if (CrashLoopGuard.instance.isSafeStart) {
      final keep = await _askContinueAfterCrashes();
      if (keep == null) {
        _sosPresenter.releaseColdStart();
        return;
      }
      if (!keep) {
        await _clearSavedSessionAfterCrashes(store);
        return;
      }
      await _pushRecordingResume(row);
      return;
    }

    if (await TraceletPositionSource.isTracking()) {
      await _pushRecordingResume(row);
      return;
    }

    // Read after the await — see [_maybeResume].
    final ctx = navigatorKey.currentContext;
    if (ctx == null || !ctx.mounted) {
      _sosPresenter.releaseColdStart();
      return;
    }

    showDialog<bool>(
      context: ctx,
      builder: (dialogCtx) => AlertDialog(
        content: Text(AppLocalizations.of(dialogCtx)!.resume_recording_prompt),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(false),
            child: Text(AppLocalizations.of(dialogCtx)!.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(true),
            child: Text(AppLocalizations.of(dialogCtx)!.resume),
          ),
        ],
      ),
    ).then((accepted) async {
      if (accepted == true) {
        await _pushRecordingResume(row);
      } else {
        // Declined: drop the row AND the native tracking session that
        // survived termination for it (stopOnTerminate: false).
        active_nav.clear(store);
        ref.read(breadcrumbSlabStoreProvider)?.clear();
        unawaited(TraceletPositionSource.stopOrphanedTracking());
        _sosPresenter.releaseColdStart();
      }
    });
  }

  /// „Continui tura?” — shown instead of a silent resume when the two
  /// previous launches died within 30 s (CrashLoopGuard, C-7). Null when
  /// there is no navigator to ask on.
  Future<bool?> _askContinueAfterCrashes() async {
    final ctx = navigatorKey.currentContext;
    if (ctx == null || !ctx.mounted) return null;
    return showDialog<bool>(
      context: ctx,
      barrierDismissible: false,
      builder: (dialogCtx) {
        final l10n = AppLocalizations.of(dialogCtx)!;
        return AlertDialog(
          title: Text(l10n.nav_continue_session_title),
          content: Text(l10n.nav_continue_session_body),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogCtx).pop(false),
              child: Text(l10n.nav_continue_session_no),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogCtx).pop(true),
              child: Text(l10n.nav_continue_session_yes),
            ),
          ],
        );
      },
    );
  }

  /// „Nu”: drop the saved session completely (no reinstall needed).
  Future<void> _clearSavedSessionAfterCrashes(Store store) async {
    active_nav.clear(store);
    ref.read(breadcrumbSlabStoreProvider)?.clear();
    ActiveRouteOverrideStore.clearDocumentsInBackground();
    unawaited(TraceletPositionSource.stopOrphanedTracking());
    await CrashLoopGuard.instance.markSessionCleared();
    _sosPresenter.releaseColdStart();
  }

  @override
  Widget build(BuildContext context) {
    final goRouter = ref.watch(routerProvider);
    final chosenLocale = ref.watch(localeProvider);
    final configuredThemeMode = ref.watch(themeModeProvider);
    final sunMode = ref.watch(sunModeProvider);
    setLocalNotificationsAppLocale(chosenLocale);

    return MaterialApp.router(
      localizationsDelegates: const [
        AppLocalizations.delegate,
        FormBuilderLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.createTheme(Brightness.light, sunMode: sunMode),
      darkTheme: sunMode
          ? AppTheme.sunTheme
          : AppTheme.createTheme(Brightness.dark),
      themeMode: sunMode ? ThemeMode.light : configuredThemeMode,
      locale: chosenLocale,

      routerConfig: goRouter,

      builder: (context, child) {
        _registerShortcuts(context);
        return ToastOverlay(
          child: SessionExpiredListener(
            child: ActiveNavigationHost(child: child!),
          ),
        );
      },
    );
  }
}
