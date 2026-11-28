import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hiiko/actions/guard_online.dart';
import 'package:hiiko/actions/launch_navigation.dart';
import 'package:hiiko/util/app_locale.dart';
import 'package:hiiko/components/async_loader.dart';
import 'package:hiiko/components/base/hiiko_page_header.dart';
import 'package:hiiko/components/base/hiiko_error.dart';
import 'package:hiiko/components/navigation/my_sos_overlay.dart';
import 'package:hiiko/components/navigation/sos_banner_and_dialog.dart';
import 'package:hiiko/components/saved/save_trail_sheet.dart';
import 'package:hiiko/components/trail/page/before_you_go_sheet.dart';
import 'package:hiiko/components/trail/page/trail_sticky_cta_bar.dart';
import 'package:hiiko/components/trail/trail_dropdown.dart';
import 'package:hiiko/components/trail/trail_panel.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/models/trail_sync_state.dart';
import 'package:hiiko/provider/group_session_provider.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/trail/local_trail_provider.dart';
import 'package:hiiko/provider/trail/trail_download_state_provider.dart';
import 'package:hiiko/provider/trail/trail_library_provider.dart';
import 'package:hiiko/provider/trail/trail_provider.dart';
import 'package:hiiko/provider/trail/trail_sync_provider.dart';
import 'package:hiiko/services/navigation/active_navigation_host.dart';
import 'package:hiiko/services/sos/sos_flow.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/format.dart';

class TrailDetailScreen extends ConsumerStatefulWidget {
  final String id;

  /// The local identity of a not-yet-uploaded trail. When set, [id] is empty
  /// (a local-sentinel id is blanked at the model boundary) and the screen
  /// reads its data from [localTrailProvider] instead of [trailProvider].
  final String? localId;
  final String? initialSection;

  const TrailDetailScreen({
    super.key,
    required this.id,
    this.localId,
    this.initialSection,
  });

  @override
  ConsumerState<TrailDetailScreen> createState() => _TrailDetailScreenState();
}

class _TrailDetailScreenState extends ConsumerState<TrailDetailScreen> {
  bool _isLaunching = false;
  bool _checkingBeforeYouGo = false;
  late final ScrollController _scrollController = ScrollController();
  late final ScrollController _skeletonScrollController = ScrollController();
  final GlobalKey _ascentsSectionKey = GlobalKey();
  final GlobalKey _reviewsSectionKey = GlobalKey();

  /// AppBar fade driven by scroll. Scoped to the AppBar alone via a
  /// [ValueListenableBuilder] so scrolling never rebuilds [TrailPanel].
  final ValueNotifier<double> _appBarOpacity = ValueNotifier<double>(0.0);

  /// Guards the retired-row redirect below so `addPostFrameCallback` inside
  /// `build()` schedules at most once.
  bool _redirectScheduled = false;

  /// Guards the one-shot initial section scroll (`reviews` | `comments` |
  /// `journal`) after the real trail data lands.
  bool _initialScrollDone = false;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    _skeletonScrollController.dispose();
    _appBarOpacity.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_scrollController.hasClients) {
      const maxScrollDistance = 128.0;
      final double currentOffset = _scrollController.offset;
      final double newOpacity = (currentOffset / maxScrollDistance).clamp(
        0.0,
        1.0,
      );
      _appBarOpacity.value = newOpacity;
    }
  }

  GlobalKey? _targetKeyForSection(String? section) {
    return switch (section?.trim().toLowerCase()) {
      'reviews' || 'comments' => _reviewsSectionKey,
      'journal' => _ascentsSectionKey,
      _ => null,
    };
  }

  void _maybeScheduleInitialSectionScroll(Trail? loadedTrail) {
    if (_initialScrollDone || loadedTrail == null) return;
    final targetKey = _targetKeyForSection(widget.initialSection);
    if (targetKey == null) {
      _initialScrollDone = true;
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _initialScrollDone) return;
      final targetContext = targetKey.currentContext;
      if (targetContext != null) {
        _initialScrollDone = true;
        Scrollable.ensureVisible(
          targetContext,
          duration: const Duration(milliseconds: 320),
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

  void _handleBack(BuildContext context) {
    if (context.canPop()) {
      context.pop();
    } else {
      Navigator.of(context).maybePop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final localId = widget.localId;
    if (localId != null) {
      final trail = ref.watch(localTrailProvider(localId));
      if (trail == null) {
        final retiredServerId = ref
            .read(trailSyncProvider.notifier)
            .serverIdForRetired(localId);
        if (retiredServerId != null && !_redirectScheduled) {
          _redirectScheduled = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) context.pushReplacement('/trail/$retiredServerId');
          });
        }
        return Scaffold(
          appBar: HiikoPageHeader(
            leading: HiikoHeaderIconButton(
              icon: Icons.arrow_back_rounded,
              tooltip: AppLocalizations.of(context)!.trail_action_back,
              onPressed: () => _handleBack(context),
            ),
          ),
          body: Center(
            child: Text(AppLocalizations.of(context)!.trail_not_on_this_device),
          ),
        );
      }
      _maybeScheduleInitialSectionScroll(trail);
      return _buildScreen(
        context,
        trail,
        panel: TrailPanel(
          trail: trail,
          scrollController: _scrollController,
          availableOffline: _availableOffline(trail),
          ascentsSectionKey: _ascentsSectionKey,
          reviewsSectionKey: _reviewsSectionKey,
          onGroupTap: () => openGlobalGroupSheet(
            context,
            ref,
            trailId: trail.id,
            trailName: trail.name,
          ),
        ),
      );
    }

    final trailAsync = ref.watch(trailProvider(widget.id));

    if (trailAsync.hasError && !trailAsync.hasValue) {
      return Scaffold(
        body: HiikoError(
          err: trailAsync.error!,
          stack: trailAsync.stackTrace,
        ),
      );
    }

    _maybeScheduleInitialSectionScroll(trailAsync.value);

    return _buildScreen(
      context,
      trailAsync.value,
      panel: AsyncLoader<Trail>(
        asyncValue: trailAsync,
        mockData: Trail.mock(),
        builder: (trail) {
          final isMock = trail.id == 'mock-trail-id';
          return TrailPanel(
            trail: trail,
            scrollController: isMock
                ? _skeletonScrollController
                : _scrollController,
            availableOffline: _availableOffline(trail),
            ascentsSectionKey: isMock ? null : _ascentsSectionKey,
            reviewsSectionKey: isMock ? null : _reviewsSectionKey,
            onGroupTap: isMock
                ? null
                : () => openGlobalGroupSheet(
                    context,
                    ref,
                    trailId: trail.id,
                    trailName: trail.name,
                  ),
          );
        },
      ),
    );
  }

  bool _availableOffline(Trail trail) => ref
      .watch(trailLibraryProvider)
      .any((t) => t.id.isNotEmpty && t.id == trail.id);

  Widget _buildScreen(
    BuildContext context,
    Trail? trail, {
    required Widget panel,
  }) {
    final theme = Theme.of(context);
    final isUnsynced = trail != null && isUnsyncedState(trail.syncState);
    final availableOffline = trail != null && _availableOffline(trail);
    final isOnline = ref.watch(onlineStatusProvider);
    final isDownloading =
        trail != null &&
        trail.id.isNotEmpty &&
        ref.watch(downloadingTrailIdsProvider).contains(trail.id);
    final l10n = AppLocalizations.of(context)!;
    final sosIsRo = isRomanianLocale(
      resolveAppLocale(ref.watch(localeProvider), currentDeviceLocale()),
    );
    final navHostState = ref.watch(activeNavigationHostProvider);
    final navAction = trail == null
        ? TrailPageNavAction.start
        : trailPageNavAction(
            hostState: navHostState,
            session: ref.read(activeNavigationHostProvider.notifier).session,
            trailId: trail.id,
          );

    String? headerSubtitle;
    if (trail != null) {
      final unit = ref.watch(unitProvider);
      final diff = switch (trail.difficulty) {
        TrailDifficulty.easy => l10n.easy,
        TrailDifficulty.moderate => l10n.moderate,
        TrailDifficulty.difficult => l10n.difficult,
        null => null,
      };
      final parts = <String>[
        ?diff,
        if (trail.distance > 0) formatDistance(trail.distance, unit: unit),
        if (trail.ratingCount > 0 && trail.ratingAvg > 0)
          '★ ${formatDecimal(trail.ratingAvg, maxDecimals: 1, fixedDecimals: true)} (${trail.ratingCount})',
      ];
      if (parts.isNotEmpty) {
        headerSubtitle = parts.join(' · ');
      }
    }

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: PreferredSize(
        preferredSize: Size.fromHeight(headerSubtitle != null ? 62.0 : 56.0),
        child: ValueListenableBuilder<double>(
          valueListenable: _appBarOpacity,
          builder: (context, opacity, _) {
            // While `trail == null` (still fetching), keep the header back
            // button live. Once `trail != null`, `TrailHero` owns the top
            // buttons at scroll 0 (`opacity == 0`), and `HiikoPageHeader` fades
            // in cleanly as the user scrolls past the hero.
            final visibleOpacity = trail == null ? 1.0 : opacity;
            return IgnorePointer(
              ignoring: trail != null && opacity < 0.2,
              child: Opacity(
                opacity: visibleOpacity,
                child: HiikoPageHeader(
                  titleText: trail?.name,
                  subtitle: headerSubtitle,
                  backTooltip: l10n.trail_action_back,
                  onBack: () => _handleBack(context),
                  backgroundColor: theme.scaffoldBackgroundColor,
                  showBorder: visibleOpacity > 0.2,
                  actions: [
                    if (trail != null) ...[
                      HiikoHeaderIconButton(
                        icon: Icons.bookmark_border_rounded,
                        tooltip: l10n.trail_action_save,
                        onPressed: () {
                          if (!guardOnline(ref, l10n)) return;
                          showSaveTrailSheet(
                            context,
                            ref,
                            trailId: trail.id,
                            trailName: trail.name,
                          );
                        },
                      ),
                      TrailDropdown(
                        trail: trail,
                        availableOffline: availableOffline,
                        onGroupTap: trail.id.isNotEmpty
                            ? () => openGlobalGroupSheet(
                                context,
                                ref,
                                trailId: trail.id,
                                trailName: trail.name,
                              )
                            : null,
                      ),
                    ],
                  ],
                ),
              ),
            );
          },
        ),
      ),
      bottomNavigationBar: trail == null
          ? null
          : ValueListenableBuilder<double>(
              valueListenable: _appBarOpacity,
              builder: (context, opacity, _) {
                final isScrolled = opacity >= 0.5;
                final tokens = OutdoorTokens.of(context);
                final isDark = theme.brightness == Brightness.dark;
                final savePillBg = tokens.isSunMode
                    ? tokens.surfaceElevated
                    : (isDark
                          ? HiikoTokens.darkSurfaceElevated
                          : HiikoTokens.mint);
                return TrailStickyCtaBar(
                  availableOffline: availableOffline,
                  isDownloading: isDownloading,
                  showDownload: !isUnsynced,
                  compactDownload: isScrolled,
                  showDownloadIcon: isScrolled,
                  includeSavedCheckBadge: true,
                  isLaunching: _isLaunching,
                  buttonHeight: 48,
                  borderRadius: 24,
                  downloadOuterKey: const ValueKey('trail-detail-download-btn'),
                  startOuterKey: const ValueKey('trail-detail-navigate-btn'),
                  downloadLabel: l10n.trail_sticky_offline_maps,
                  downloadTooltip: (!isOnline && !availableOffline)
                      ? l10n.offline_action_unavailable
                      : l10n.trail_action_offline,
                  startTooltip: switch (navAction) {
                    TrailPageNavAction.start => l10n.trail_action_start,
                    TrailPageNavAction.returnToHike => l10n.nav_mini_bar_return,
                    TrailPageNavAction.switchTrail => l10n.trail_switch_to_this,
                  },
                  startLabel: switch (navAction) {
                    TrailPageNavAction.start => l10n.trail_action_start,
                    TrailPageNavAction.returnToHike => l10n.nav_mini_bar_return,
                    TrailPageNavAction.switchTrail => l10n.trail_switch_to_this,
                  },
                  startIcon: null,
                  leadingAction: SizedBox(
                    width: 48,
                    height: 48,
                    child: _buildSosButton(sosIsRo, trail),
                  ),
                  middleAction: (isScrolled && !isUnsynced)
                      ? FilledButton.tonalIcon(
                          key: const ValueKey('trail-detail-sticky-save-btn'),
                          style: FilledButton.styleFrom(
                            backgroundColor: savePillBg,
                            foregroundColor: tokens.inkPrimary,
                            minimumSize: const Size(0, 48),
                            fixedSize: const Size.fromHeight(48),
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(24),
                              side: tokens.isSunMode
                                  ? BorderSide(
                                      color: tokens.hairlineBorder,
                                      width: tokens.borderWidth,
                                    )
                                  : BorderSide.none,
                            ),
                          ),
                          onPressed: () {
                            if (!guardOnline(ref, l10n)) return;
                            showSaveTrailSheet(
                              context,
                              ref,
                              trailId: trail.id,
                              trailName: trail.name,
                            );
                          },
                          icon: Icon(
                            Icons.bookmark_border_rounded,
                            size: 18,
                            color: tokens.inkPrimary,
                          ),
                          label: Text(
                            l10n.trail_action_save,
                            style: (theme.textTheme.labelLarge ??
                                    const TextStyle())
                                .copyWith(
                                  fontFamily: HiikoTokens.fontFamily,
                                  color: tokens.inkPrimary,
                                  fontWeight: FontWeight.w700,
                                ),
                          ),
                        )
                      : null,
                  onDownloadOffline: () {
                    if (!guardOnline(ref, l10n)) return;
                    ref
                        .read(downloadingTrailIdsProvider.notifier)
                        .download(trail);
                  },
                  onStartNavigation: () async {
                    if (_isLaunching || _checkingBeforeYouGo) return;
                    if (navAction == TrailPageNavAction.start &&
                        trail.id.isNotEmpty) {
                      _checkingBeforeYouGo = true;
                      try {
                        final seenStore = ref.read(
                          beforeYouGoSeenStoreProvider,
                        );
                        final alreadySeen = await seenStore.hasSeen(trail.id);
                        if (!context.mounted) return;
                        if (!alreadySeen) {
                          final proceed = await showBeforeYouGoSheet(
                            context: context,
                            ref: ref,
                            trail: trail,
                            availableOffline: availableOffline,
                            onDownloadOffline: !isUnsynced && !availableOffline
                                ? () {
                                    if (!guardOnline(ref, l10n)) return;
                                    ref
                                        .read(
                                          downloadingTrailIdsProvider.notifier,
                                        )
                                        .download(trail);
                                  }
                                : null,
                          );
                          if (!context.mounted || !proceed) return;
                          await seenStore.markSeen(trail.id);
                          if (!context.mounted) return;
                        }
                      } finally {
                        _checkingBeforeYouGo = false;
                      }
                    }
                    if (!mounted) return;
                    setState(() => _isLaunching = true);
                    try {
                      switch (navAction) {
                        case TrailPageNavAction.start:
                          await launchNavigation(
                            context: context,
                            ref: ref,
                            trail: trail,
                          );
                        case TrailPageNavAction.returnToHike:
                          ref.read(activeNavigationHostProvider.notifier).show();
                        case TrailPageNavAction.switchTrail:
                          await switchActiveNavigationToTrail(
                            context: context,
                            ref: ref,
                            trail: trail,
                          );
                      }
                    } finally {
                      if (mounted) {
                        setState(() => _isLaunching = false);
                      }
                    }
                  },
                  trailingActions: const <Widget>[],
                );
              },
            ),
      body: Stack(
        children: [
          Positioned.fill(child: panel),
          Positioned(
            top: MediaQuery.paddingOf(context).top + kToolbarHeight + 4,
            left: 16,
            right: 16,
            child: const MySosOverlay(),
          ),
        ],
      ),
    );
  }

  Widget _buildSosButton(bool sosIsRo, Trail? trail) {
    void onPressed() => startSosFromScreen(
      context,
      ref,
      trailId: trail != null && trail.id.isNotEmpty ? trail.id : null,
    );
    return Semantics(
      label: 'SOS',
      button: true,
      enabled: true,
      onTap: onPressed,
      excludeSemantics: true,
      child: SizedBox.expand(
        child: SosFloatingButton(isRo: sosIsRo, onPressed: onPressed),
      ),
    );
  }
}
