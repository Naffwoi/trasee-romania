import 'dart:async';

import 'package:flutter/material.dart';
import 'package:hiiko/util/route/root_route_observer.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/provider/trail/trail_live_summary_provider.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';

/// Privacy-preserving live hikers-on-trail badge:
/// displays localized `l10n.active_hikers_count(count)` when `count > 0`,
/// and `l10n.active_hikers_none` when `count == 0` and [showWhenZero] is true.
///
/// Reads the shared [trailLiveSummaryProvider], so it never owns a request of
/// its own. It does not poll unless [poll] is set (trail page, selected-trail
/// map card); list rows fetch once.
class ActiveHikersBadge extends ConsumerWidget {
  const ActiveHikersBadge({
    super.key,
    this.trailId,
    this.lat,
    this.lon,
    this.countOverride,
    this.compact = false,
    this.showWhenZero = false,
    this.topPadding = 0,
    this.poll = false,
  });

  final String? trailId;
  final double? lat;
  final double? lon;
  final int? countOverride;
  final bool compact;
  final bool showWhenZero;
  final double topPadding;

  /// Keep the count fresh (every 60 s) while this badge is visible and the
  /// app is in the foreground.
  final bool poll;

  AppLocalizations _resolveL10n(BuildContext context) {
    final existing = AppLocalizations.of(context);
    if (existing != null) return existing;
    final locale = Localizations.maybeLocaleOf(context) ?? const Locale('ro');
    final supported = AppLocalizations.supportedLocales.any(
      (l) => l.languageCode == locale.languageCode,
    );
    return lookupAppLocalizations(
      supported ? Locale(locale.languageCode) : const Locale('ro'),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final liveKey = countOverride == null && isLiveSummaryTrailId(trailId)
        ? TrailLiveKey(trailId!, lat: lat, lon: lon)
        : null;
    final fetched = liveKey == null
        ? null
        : ref.watch(trailLiveSummaryProvider(liveKey)).value?.activeHikers30m;

    final count = countOverride ?? fetched;
    Widget withPoll(Widget child) => (poll && liveKey != null)
        ? TrailLivePollScope(liveKey: liveKey, child: child)
        : child;
    if (count == null) return withPoll(const SizedBox.shrink());
    if (count <= 0 && !showWhenZero) return withPoll(const SizedBox.shrink());

    final l10n = _resolveL10n(context);
    final isActive = count > 0;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    final String text = isActive
        ? l10n.active_hikers_count(count)
        : l10n.active_hikers_none;

    final bgColor = isActive
        ? (isDark ? HiikoTokens.darkSurfaceElevated : HiikoTokens.mint)
        : (isDark ? HiikoTokens.darkSurface : HiikoTokens.sage);
    final borderColor = isActive
        ? (isDark
              ? HiikoTokens.darkPrimary.withValues(alpha: 0.45)
              : HiikoTokens.forest.withValues(alpha: 0.3))
        : (isDark ? HiikoTokens.darkBorder : HiikoTokens.border);
    final textColor = isActive
        ? (isDark ? HiikoTokens.darkPrimary : HiikoTokens.forest)
        : (isDark ? HiikoTokens.darkTextSecondary : HiikoTokens.textSecondary);
    final dotColor = isActive
        ? (isDark ? HiikoTokens.darkPrimary : HiikoTokens.forest)
        : (isDark
              ? HiikoTokens.darkTextSecondary.withValues(alpha: 0.45)
              : HiikoTokens.textMuted.withValues(alpha: 0.55));

    final badge = Container(
      key: const ValueKey('active-hikers-badge'),
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 10 : 12,
        vertical: compact ? 4 : 6,
      ),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: borderColor, width: 1),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              color: dotColor,
              shape: BoxShape.circle,
              boxShadow: isActive
                  ? [
                      BoxShadow(
                        color: dotColor.withValues(alpha: 0.4),
                        blurRadius: 4,
                      ),
                    ]
                  : null,
            ),
          ),
          const SizedBox(width: 7),
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: HiikoTokens.numbers.merge(
                (compact
                        ? theme.textTheme.labelSmall
                        : theme.textTheme.labelMedium)
                    ?.copyWith(color: textColor, fontWeight: FontWeight.w600),
              ),
            ),
          ),
        ],
      ),
    );

    final padded = topPadding > 0
        ? Padding(
            padding: EdgeInsets.only(top: topPadding),
            child: badge,
          )
        : badge;
    return withPoll(padded);
  }
}

/// Keeps one trail's live summary fresh while [child] is on screen.
///
/// Polling is paused while the app is in the background or another route is
/// pushed on top (the page underneath is not visible, so refreshing it only
/// costs requests), and resumes with an immediate refresh when it is stale.
/// Several scopes for the same trail share one request per minute.
class TrailLivePollScope extends ConsumerStatefulWidget {
  const TrailLivePollScope({
    super.key,
    required this.liveKey,
    required this.child,
  });

  final TrailLiveKey liveKey;
  final Widget child;

  @override
  ConsumerState<TrailLivePollScope> createState() => _TrailLivePollScopeState();
}

class _TrailLivePollScopeState extends ConsumerState<TrailLivePollScope>
    with WidgetsBindingObserver {
  Timer? _timer;
  bool _foreground = true;
  bool _routeVisible = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final state = WidgetsBinding.instance.lifecycleState;
    _foreground = state == null || state == AppLifecycleState.resumed;
    rootRouteChangeObserver.revision.addListener(_onRootRouteChange);
  }

  /// A route was pushed/popped on the root navigator: re-evaluate once the
  /// navigator has settled its history.
  void _onRootRouteChange() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _routeVisible = _computeVisible();
      _sync();
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  bool _computeVisible() =>
      (ModalRoute.of(context)?.isCurrent ?? true) &&
      !isCoveredByOuterRoute(context);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Depending on the route makes this rebuild when another route covers or
    // uncovers it.
    _routeVisible = _computeVisible();
    _sync();
  }

  @override
  void didUpdateWidget(covariant TrailLivePollScope oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.liveKey != widget.liveKey) {
      _stop();
      _sync();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _sync();
  }

  @override
  void dispose() {
    rootRouteChangeObserver.revision.removeListener(_onRootRouteChange);
    WidgetsBinding.instance.removeObserver(this);
    _stop();
    super.dispose();
  }

  void _stop() {
    _timer?.cancel();
    _timer = null;
  }

  void _sync() {
    final active = _foreground && _routeVisible;
    if (!active) {
      _stop();
      return;
    }
    if (_timer != null) return;
    // Back in view: catch up now if the value went stale while paused.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _timer != null) {
        refreshTrailLiveSummary(ref, widget.liveKey);
      }
    });
    _timer = Timer.periodic(kTrailLiveSummaryInterval, (_) {
      if (mounted) refreshTrailLiveSummary(ref, widget.liveKey);
    });
  }

  @override
  Widget build(BuildContext context) {
    // Holds the shared summary alive for as long as the scope is mounted.
    ref.watch(trailLiveSummaryProvider(widget.liveKey));
    return widget.child;
  }
}
