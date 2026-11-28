import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hiiko/actions/request_start_permissions.dart';
import 'package:hiiko/components/map/incoming_sos_map_popup.dart';
import 'package:hiiko/components/trail/edit_conflict_sheet.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/map_style_json_provider.dart';
import 'package:hiiko/provider/router_provider.dart';
import 'package:hiiko/services/guest_upload_service.dart';
import 'package:hiiko/services/outbox/live_outbox.dart';
import 'package:hiiko/services/outbox/live_outbox_store.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import '/i18n/app_localizations.dart';

/// Height of the floating bottom navigation capsule (without outer margins or
/// home-indicator inset).
const double kNavCapsuleHeight = 52.0;

class _HiikoNavClearanceScope extends InheritedWidget {
  const _HiikoNavClearanceScope({
    required this.clearance,
    required super.child,
  });

  final double clearance;

  @override
  bool updateShouldNotify(_HiikoNavClearanceScope oldWidget) =>
      clearance != oldWidget.clearance;
}

/// Bottom clearance reserved so scrollable lists, bottom sheets, and floating
/// buttons sit cleanly above the floating navigation capsule.
double navClearance(BuildContext context) {
  final scoped = context
      .dependOnInheritedWidgetOfExactType<_HiikoNavClearanceScope>();
  if (scoped != null) return scoped.clearance;
  return MediaQuery.paddingOf(context).bottom + 10.0 + kNavCapsuleHeight + 12.0;
}

/// Auth/consent routes over which the post-login guest-upload dialog must be
/// deferred until the user returns to the main shell.
bool isAuthOverlayRoutePath(String path) {
  return path == '/login' ||
      path.startsWith('/login/') ||
      path == '/register' ||
      path.startsWith('/register/') ||
      path == '/account/consent' ||
      path.startsWith('/account/consent/');
}

class HiikoLayout extends ConsumerStatefulWidget {
  final Widget child;

  const HiikoLayout({super.key, required this.child});

  @override
  ConsumerState<HiikoLayout> createState() => _HiikoLayoutState();
}

class _HiikoLayoutState extends ConsumerState<HiikoLayout>
    with WidgetsBindingObserver {
  GoRouter? _attachedRouter;
  bool _pendingGuestUploadPrompt = false;
  bool _conflictSheetScheduled = false;
  bool _conflictSheetOpen = false;
  final Set<String> _dismissedConflictIds = <String>{};

  bool get _isAppInForeground {
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    return lifecycle == null || lifecycle == AppLifecycleState.resumed;
  }

  String _currentTopRoutePath(GoRouter router) {
    final config = router.routerDelegate.currentConfiguration;
    if (config.isNotEmpty) {
      final lastMatch = config.last;
      final matchList = lastMatch is ImperativeRouteMatch
          ? lastMatch.matches
          : config;
      return matchList.uri.path;
    }
    return router.state.uri.path;
  }

  void _attachRouterListener(GoRouter router) {
    if (identical(_attachedRouter, router)) return;
    _attachedRouter?.routerDelegate.removeListener(_onRouterChanged);
    _attachedRouter = router;
    router.routerDelegate.addListener(_onRouterChanged);
  }

  void _onRouterChanged() {
    if (!mounted) return;
    final router = _attachedRouter;
    if (router == null) return;
    final topPath = _currentTopRoutePath(router);
    if (isAuthOverlayRoutePath(topPath)) return;

    if (_pendingGuestUploadPrompt) {
      if (ref.read(authProvider).value == null) {
        _pendingGuestUploadPrompt = false;
      } else {
        _pendingGuestUploadPrompt = false;
        _scheduleGuestUploadPrompt();
      }
    }

    final pendingConflict = ref.read(liveOutboxProvider).firstConflict;
    if (pendingConflict != null &&
        !_dismissedConflictIds.contains(pendingConflict.id)) {
      _scheduleConflictSheet();
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _attachRouterListener(ref.read(routerProvider));
    // Handle the case where HiikoLayout mounts already signed in (e.g.
    // after navigating from /login into the shell), once on mount rather than
    // on every build.
    if (ref.read(authProvider).value != null) {
      _scheduleGuestUploadPrompt();
    }
    if (ref.read(liveOutboxProvider).firstConflict != null) {
      _scheduleConflictSheet();
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(requestStartPermissions(ref));
    });
  }

  @override
  void didChangePlatformBrightness() {
    if (!mounted) return;
    ref
        .read(platformBrightnessProvider.notifier)
        .setBrightness(
          WidgetsBinding.instance.platformDispatcher.platformBrightness,
        );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      _dismissedConflictIds.clear();
      if (ref.read(liveOutboxProvider).firstConflict != null) {
        _scheduleConflictSheet();
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _attachedRouter?.routerDelegate.removeListener(_onRouterChanged);
    _attachedRouter = null;
    super.dispose();
  }

  void _scheduleConflictSheet() {
    if (_conflictSheetScheduled || _conflictSheetOpen) return;
    if (!_isAppInForeground) return;
    final GoRouter router = _attachedRouter ?? ref.read(routerProvider);
    if (isAuthOverlayRoutePath(_currentTopRoutePath(router))) return;

    _conflictSheetScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _conflictSheetScheduled = false;
      if (!mounted || _conflictSheetOpen || !_isAppInForeground) return;
      final GoRouter currentRouter =
          _attachedRouter ?? ref.read(routerProvider);
      if (isAuthOverlayRoutePath(_currentTopRoutePath(currentRouter))) return;
      final conflict = ref.read(liveOutboxProvider).firstConflict;
      if (conflict == null || _dismissedConflictIds.contains(conflict.id)) {
        return;
      }
      unawaited(_presentConflictSheet(conflict));
    });
  }

  Future<void> _presentConflictSheet(LiveOutboxItem conflict) async {
    _conflictSheetOpen = true;
    var resolved = false;
    try {
      await showEditConflictSheet(
        context,
        item: conflict,
        onKeepMine: () async {
          resolved = true;
          await ref
              .read(liveOutboxProvider.notifier)
              .resolveConflictKeepMine(conflict.id);
        },
        onTakeServer: () async {
          resolved = true;
          await ref
              .read(liveOutboxProvider.notifier)
              .resolveConflictTakeServer(conflict.id);
        },
      );
    } finally {
      _conflictSheetOpen = false;
      if (!resolved) {
        _dismissedConflictIds.add(conflict.id);
      }
    }
    if (mounted) {
      final next = ref.read(liveOutboxProvider).firstConflict;
      if (next != null && !_dismissedConflictIds.contains(next.id)) {
        _scheduleConflictSheet();
      }
    }
  }

  void _scheduleGuestUploadPrompt() {
    final GoRouter router = _attachedRouter ?? ref.read(routerProvider);
    if (isAuthOverlayRoutePath(_currentTopRoutePath(router))) {
      _pendingGuestUploadPrompt = true;
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final GoRouter currentRouter = _attachedRouter ?? ref.read(routerProvider);
      if (isAuthOverlayRoutePath(_currentTopRoutePath(currentRouter))) {
        _pendingGuestUploadPrompt = true;
        return;
      }
      unawaited(promptAndUploadGuestTrails(context, ref));
    });
  }

  @override
  Widget build(BuildContext context) {
    final router = ref.watch(routerProvider);
    _attachRouterListener(router);

    ref.listen<AsyncValue<UserEntity?>>(authProvider, (previous, next) {
      final nextUser = next.value;
      if (nextUser == null) {
        _pendingGuestUploadPrompt = false;
        resetGuestUploadPromptState();
        return;
      }
      if (previous?.value?.id != nextUser.id && mounted) {
        _scheduleGuestUploadPrompt();
      }
    });

    ref.listen<LiveOutboxState>(liveOutboxProvider, (previous, next) {
      final conflict = next.firstConflict;
      if (conflict != null &&
          !_dismissedConflictIds.contains(conflict.id) &&
          mounted) {
        _scheduleConflictSheet();
      }
    });

    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);

    final currentPath = _currentTopRoutePath(router);
    final int selectedIndex = _calculateSelectedIndex(currentPath);
    final bool showCapsule = selectedIndex >= 0;

    void onTap(int index) {
      switch (index) {
        case 0:
          router.go('/map');
          break;
        case 1:
          router.go('/community');
          break;
        case 2:
          router.go('/profile');
          break;
      }
    }

    // A tab other than the map is a root screen with nothing beneath it, so
    // system back would close the app. Send it to the map instead; back on
    // the map itself still exits. Only consulted while the shell is the top
    // route — screens pushed over it pop as usual.
    final isRootTab =
        showCapsule && currentPath != '/map' && !Navigator.of(context).canPop();

    return PopScope(
      canPop: !isRootTab,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) router.go('/map');
      },
      child: Scaffold(
        extendBody: true,
        bottomNavigationBar: showCapsule
            ? _FloatingNavCapsule(
                bottomInset: bottomInset,
                isDark: isDark,
                disableAnimations: disableAnimations,
                selectedIndex: selectedIndex,
                mapLabel: l10n.tab_map,
                communityLabel: l10n.tab_community,
                meLabel: l10n.tab_me,
                onTap: onTap,
              )
            : null,
        body: _HiikoNavClearanceScope(
          clearance: showCapsule
              ? bottomInset + 10.0 + kNavCapsuleHeight + 12.0
              : bottomInset,
          child: Stack(
            children: [
              widget.child,
              const Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: SafeArea(
                  bottom: false,
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(12, 8, 12, 0),
                    child: IncomingSosMapPopup(),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  int _calculateSelectedIndex(String path) {
    if (path == '/map') return 0;
    if (path == '/community') return 1;
    if (path == '/profile') return 2;
    return -1;
  }
}

class _FloatingNavCapsule extends StatelessWidget {
  const _FloatingNavCapsule({
    required this.bottomInset,
    required this.isDark,
    required this.disableAnimations,
    required this.selectedIndex,
    required this.mapLabel,
    required this.communityLabel,
    required this.meLabel,
    required this.onTap,
  });

  final double bottomInset;
  final bool isDark;
  final bool disableAnimations;
  final int selectedIndex;
  final String mapLabel;
  final String communityLabel;
  final String meLabel;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    const capsuleRadius = BorderRadius.all(Radius.circular(32));
    // Solid HiikoTokens.ink keeps list rows from bleeding through the capsule
    // and avoids BackdropFilter over MapLibre surfaces.
    const capsuleColor = HiikoTokens.ink;
    final borderColor = Colors.white.withValues(alpha: isDark ? 0.16 : 0.10);

    final Widget capsuleSurface = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {},
      child: Container(
        key: const ValueKey('nav-capsule'),
        height: kNavCapsuleHeight,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        decoration: BoxDecoration(
          color: capsuleColor,
          borderRadius: capsuleRadius,
          border: Border.all(color: borderColor, width: 1),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                fit: FlexFit.loose,
                child: _NavItem(
                  key: const ValueKey('nav-tab-map'),
                  label: mapLabel,
                  selected: selectedIndex == 0,
                  disableAnimations: disableAnimations,
                  onTap: () => onTap(0),
                ),
              ),
              Flexible(
                fit: FlexFit.loose,
                child: _NavItem(
                  key: const ValueKey('nav-tab-community'),
                  label: communityLabel,
                  selected: selectedIndex == 1,
                  disableAnimations: disableAnimations,
                  onTap: () => onTap(1),
                ),
              ),
              Flexible(
                fit: FlexFit.loose,
                child: _NavItem(
                  key: const ValueKey('nav-tab-me'),
                  label: meLabel,
                  selected: selectedIndex == 2,
                  disableAnimations: disableAnimations,
                  onTap: () => onTap(2),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    final Widget clippedCapsule = ClipRRect(
      borderRadius: capsuleRadius,
      child: capsuleSurface,
    );

    return Align(
      alignment: Alignment.bottomCenter,
      heightFactor: 1.0,
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 0, 16, bottomInset + 10),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: capsuleRadius,
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.24),
                blurRadius: 16,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: clippedCapsule,
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  final String label;
  final bool selected;
  final bool disableAnimations;
  final VoidCallback onTap;

  const _NavItem({
    super.key,
    required this.label,
    required this.selected,
    required this.disableAnimations,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final textColor = selected
        ? HiikoTokens.ink
        : Colors.white.withValues(alpha: 0.72);
    final animDuration = disableAnimations
        ? Duration.zero
        : const Duration(milliseconds: 180);

    return Semantics(
      selected: selected,
      button: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(26),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          child: Center(
            widthFactor: 1.0,
            child: AnimatedContainer(
              duration: animDuration,
              curve: Curves.easeOutCubic,
              padding: const EdgeInsets.symmetric(
                horizontal: 15,
                vertical: 9.5,
              ),
              decoration: BoxDecoration(
                color: selected ? Colors.white : Colors.transparent,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                label,
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.labelLarge?.copyWith(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  height: 1.2,
                  color: textColor,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
