import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hiiko/components/navigation/nav_mini_bar.dart';
import 'package:hiiko/provider/foreground_position_stream_provider.dart';
import 'package:hiiko/provider/router_provider.dart';
import 'package:hiiko/services/navigation/nav_track_progress_controller.dart'
    show DisplayPosition;
import 'package:hiiko/util/navigation/eta_calculator.dart'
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
    ref
        .read(foregroundPositionStreamProvider.notifier)
        .attachNavigationFeed(handle.displayPosition);
  }

  void detach(ActiveNavigationSessionHandle handle) {
    if (!identical(_handle.value, handle)) return;
    _handle.value = null;
    ref.read(foregroundPositionStreamProvider.notifier).detachNavigationFeed();
  }

  /// The screen calls this when the trail name loads (start passes '').
  void renameSession(String trailName) {
    final s = _session.value;
    if (s == null || trailName.isEmpty || s.trailName == trailName) return;
    _session.value = s.copyWith(trailName: trailName);
  }

  /// The screen restored a switched trail after a restart (G6.4).
  void retargetSession({required String trailId, required String trailName}) {
    final s = _session.value;
    if (s == null || s.isRecordingOnly || trailId.isEmpty) return;
    _session.value = s.copyWith(
      trailId: trailId,
      trailName: trailName.isEmpty ? s.trailName : trailName,
    );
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

    return Stack(
      fit: StackFit.expand,
      children: [
        KeyedSubtree(
          key: const ValueKey('nav-host-router-slot'),
          child: MediaQuery(
            data: routerMediaQuery,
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
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: minimised ? const NavMiniBar() : const SizedBox.shrink(),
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
