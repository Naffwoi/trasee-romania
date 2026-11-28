import 'dart:math' show pi;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderProxyBox;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/navigate_response.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/format.dart';
import 'package:hiiko/util/map/heading_math.dart' show shortestAngleDelta;
import 'package:hiiko/util/navigation/off_trail_router.dart';

/// Maps a Valhalla maneuver type (0–38) to the closest line/directional icon.
IconData iconForManeuverType(int type) => switch (type) {
  1 || 2 || 3 => Icons.navigation_outlined,
  4 || 5 || 6 => Icons.flag_outlined,
  7 || 8 => Icons.straight,
  9 => Icons.turn_slight_right,
  10 => Icons.turn_right,
  11 => Icons.turn_sharp_right,
  12 => Icons.u_turn_right,
  13 => Icons.u_turn_left,
  14 => Icons.turn_sharp_left,
  15 => Icons.turn_left,
  16 => Icons.turn_slight_left,
  17 || 22 => Icons.straight,
  18 || 20 || 23 => Icons.turn_slight_right,
  19 || 21 || 24 => Icons.turn_slight_left,
  26 || 27 => Icons.roundabout_right,
  28 || 29 => Icons.directions_boat_outlined,
  37 => Icons.turn_slight_right,
  38 => Icons.turn_slight_left,
  _ => Icons.navigation_outlined,
};

/// Dark `HiikoTokens.ink` top maneuver / off-trail / arrival banner (D2).
class NavBanner extends ConsumerWidget {
  const NavBanner({
    super.key,
    required this.maneuvers,
    required this.currentIndex,
    required this.isArrived,
    required this.unit,
    required this.isRo,
    required this.farPreviewDistanceListenable,
    required this.offTrailListenable,
    required this.headingListenable,
    required this.fallbackHeading,
    required this.hasSavableTrack,
    required this.savingTrack,
    required this.onSaveRecordedTrack,
    required this.onLeaveNavigation,
    this.destinationLabel,
    this.compact = false,
  });

  final List<NavigateManeuver> maneuvers;
  final int currentIndex;
  final bool isArrived;
  final String unit;
  final bool isRo;
  final ValueListenable<double?> farPreviewDistanceListenable;
  final ValueListenable<OffTrailRerouteResult?> offTrailListenable;
  final ValueListenable<double?> headingListenable;
  final double? fallbackHeading;
  final bool hasSavableTrack;
  final bool savingTrack;
  final VoidCallback onSaveRecordedTrack;
  final VoidCallback onLeaveNavigation;
  final String? destinationLabel;
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = OutdoorTokens.of(context);
    final localizations = AppLocalizations.of(context)!;
    final isOnline = ref.watch(onlineStatusProvider);

    return ListenableBuilder(
      listenable: Listenable.merge([
        farPreviewDistanceListenable,
        offTrailListenable,
      ]),
      builder: (context, _) {
        final farDist = farPreviewDistanceListenable.value;
        final reroute = offTrailListenable.value;
        final bannerBg = tokens.isSunMode ? Colors.black : HiikoTokens.ink;
        return Material(
          key: const ValueKey('nav-banner'),
          elevation: tokens.isSunMode ? 2 : 4,
          shadowColor: Colors.black.withValues(alpha: 0.24),
          color: bannerBg,
          borderRadius: BorderRadius.circular(20),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: (reroute != null && farDist == null)
                ? _OffTrailBannerContent(
                    reroute: reroute,
                    unit: unit,
                    headingListenable: headingListenable,
                    fallbackHeading: fallbackHeading,
                  )
                : (isArrived
                      ? _CompletionBannerContent(
                          localizations: localizations,
                          hasSavableTrack: hasSavableTrack,
                          savingTrack: savingTrack,
                          onSaveRecordedTrack: onSaveRecordedTrack,
                          onLeaveNavigation: onLeaveNavigation,
                        )
                      : _ActiveBannerContent(
                          localizations: localizations,
                          maneuvers: maneuvers,
                          currentIndex: currentIndex,
                          unit: unit,
                          isOnline: isOnline,
                          destinationLabel: destinationLabel,
                          compact: compact,
                        )),
          ),
        );
      },
    );
  }
}

class _OffTrailBannerContent extends StatelessWidget {
  const _OffTrailBannerContent({
    required this.reroute,
    required this.unit,
    required this.headingListenable,
    required this.fallbackHeading,
  });

  final OffTrailRerouteResult reroute;
  final String unit;
  final ValueListenable<double?> headingListenable;
  final double? fallbackHeading;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final distText = formatDistance(
      reroute.distanceM,
      unit: unit,
      locale: l10n.localeName,
    );
    final climbPart = reroute.ascentM >= 3.0
        ? ' · +${formatElevation(reroute.ascentM, unit: unit)}'
        : '';
    final headline = l10n.localeName.toLowerCase().startsWith('ro')
        ? '$distText până la potecă$climbPart'
        : '$distText to trail$climbPart';

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        ValueListenableBuilder<double?>(
          valueListenable: headingListenable,
          builder: (context, liveHeading, _) {
            final heading = liveHeading ?? fallbackHeading ?? 0.0;
            final relDeg = shortestAngleDelta(
              heading,
              reroute.initialBearingDeg,
            );
            return Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: HiikoTokens.darkWarning.withValues(alpha: 0.2),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Center(
                child: Transform.rotate(
                  angle: relDeg * pi / 180.0,
                  child: const Icon(
                    Icons.navigation_rounded,
                    color: HiikoTokens.darkWarning,
                    size: 22,
                  ),
                ),
              ),
            );
          },
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                headline,
                style: tabularMetricStyle(
                  (theme.textTheme.titleMedium ?? const TextStyle()).copyWith(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 2),
              Text(
                reroute.instruction,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: Colors.white.withValues(alpha: 0.72),
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ActiveBannerContent extends StatelessWidget {
  const _ActiveBannerContent({
    required this.localizations,
    required this.maneuvers,
    required this.currentIndex,
    required this.unit,
    required this.isOnline,
    this.destinationLabel,
    this.compact = false,
  });

  final AppLocalizations localizations;
  final List<NavigateManeuver> maneuvers;
  final int currentIndex;
  final String unit;
  final bool isOnline;
  final String? destinationLabel;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    if (maneuvers.isEmpty) {
      return const SizedBox.shrink();
    }
    final theme = Theme.of(context);
    final safeIndex = currentIndex.clamp(0, maneuvers.length - 1);
    final maneuver = maneuvers[safeIndex];
    final distLabel = localizations.in_distance(
      formatDistance(
        maneuver.length * 1000,
        unit: unit,
        locale: localizations.localeName,
      ),
    );
    final trimmedDest = destinationLabel?.trim() ?? '';
    final subtitleText = trimmedDest.isNotEmpty
        ? '$trimmedDest · $distLabel'
        : distLabel;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: HiikoTokens.forest,
            borderRadius: BorderRadius.circular(12),
          ),
          alignment: Alignment.center,
          child: Icon(
            iconForManeuverType(maneuver.type),
            color: Colors.white,
            size: 24,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                maneuver.instruction,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                  height: 1.2,
                ),
                maxLines: compact ? 1 : 2,
                overflow: TextOverflow.ellipsis,
              ),
              if (!compact) ...[
                const SizedBox(height: 3),
                Text(
                  subtitleText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: tabularMetricStyle(
                    (theme.textTheme.bodySmall ?? const TextStyle()).copyWith(
                      color: Colors.white.withValues(alpha: 0.72),
                      fontSize: 13,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        if (!isOnline) ...[
          const SizedBox(width: 8),
          Icon(
            Icons.cloud_off_rounded,
            color: Colors.white.withValues(alpha: 0.72),
            size: 18,
          ),
        ],
      ],
    );
  }
}

class _CompletionBannerContent extends StatelessWidget {
  const _CompletionBannerContent({
    required this.localizations,
    required this.hasSavableTrack,
    required this.savingTrack,
    required this.onSaveRecordedTrack,
    required this.onLeaveNavigation,
  });

  final AppLocalizations localizations;
  final bool hasSavableTrack;
  final bool savingTrack;
  final VoidCallback onSaveRecordedTrack;
  final VoidCallback onLeaveNavigation;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: HiikoTokens.forest,
                borderRadius: BorderRadius.circular(12),
              ),
              alignment: Alignment.center,
              child: const Icon(
                Icons.flag_rounded,
                color: Colors.white,
                size: 22,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    localizations.you_have_arrived,
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    localizations.reached_end_of_trail,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: Colors.white.withValues(alpha: 0.72),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        FilledButton.icon(
          key: const ValueKey('nav-finish-btn'),
          style: FilledButton.styleFrom(
            backgroundColor: HiikoTokens.forest,
            foregroundColor: Colors.white,
            minimumSize: const Size.fromHeight(48),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(24),
            ),
          ),
          onPressed: savingTrack
              ? null
              : (hasSavableTrack ? onSaveRecordedTrack : onLeaveNavigation),
          icon: savingTrack
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : const Icon(Icons.flag_rounded),
          label: Text(
            localizations.nav_finish_tour,
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
        ),
      ],
    );
  }
}

/// Reports layout height changes of its child (used to position right-hand map
/// controls strictly below the dynamic top banner).
class VerticalExtentObserver extends SingleChildRenderObjectWidget {
  const VerticalExtentObserver({
    super.key,
    required this.onHeightChanged,
    required super.child,
  });

  final ValueChanged<double> onHeightChanged;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderVerticalExtentObserver(onHeightChanged);

  @override
  void updateRenderObject(
    BuildContext context,
    RenderObject renderObject,
  ) {
    (renderObject as _RenderVerticalExtentObserver).onHeightChanged =
        onHeightChanged;
  }
}

class _RenderVerticalExtentObserver extends RenderProxyBox {
  _RenderVerticalExtentObserver(this.onHeightChanged);

  ValueChanged<double> onHeightChanged;
  double? _lastHeight;

  @override
  void performLayout() {
    super.performLayout();
    final height = size.height;
    if (_lastHeight != height) {
      _lastHeight = height;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        onHeightChanged(height);
      });
    }
  }
}
