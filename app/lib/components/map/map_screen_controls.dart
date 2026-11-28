import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:go_router/go_router.dart';
import 'package:gpx/gpx.dart' show Wpt;
import 'package:maplibre/maplibre.dart' as ml;
import 'package:hiiko/components/map/center_on_location_button.dart';
import 'package:hiiko/components/map/rail_station_layer.dart' show Map3dHint;
import 'package:hiiko/components/map/selected_trail_map_card.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/global_search_models.dart';
import 'package:hiiko/provider/foreground_position_stream_provider.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/location_tracking_mode_provider.dart';
import 'package:hiiko/provider/nav_session_hibernation_provider.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/util/format.dart';
import 'package:hiiko/util/gpx/conversion.dart' show haversineMeters;
import 'package:hiiko/util/map/map_screen_tap_handler.dart';

/// Builds the selection cards and transient 3D hint overlays for [MapScreen]'s
/// root [Stack].
List<Widget> buildMapScreenControlOverlays({
  required BuildContext context,
  required double topInset,
  required double shellBottom,
  required TrailSearchResult? selectedTrail,
  required List<String> selectedTrailGroupIds,
  required int selectedTrailIndex,
  required ml.Geographic? selectedLocation,
  required VoidCallback onClearSelectedTrail,
  required void Function(int index) onSelectTrailAtGroupIndex,
  required VoidCallback onDismissSelectedLocation,
  required bool Function() isMounted,
}) {
  return [
    if (selectedTrail != null)
      Positioned(
        bottom: shellBottom + 12,
        left: 16,
        right: 16,
        child: Dismissible(
          key: ValueKey(selectedTrail.id),
          direction: DismissDirection.down,
          onDismissed: (_) => onClearSelectedTrail(),
          child: SelectedTrailMapCard(
            trail: selectedTrail,
            trailIndex: selectedTrailIndex,
            trailCount: selectedTrailGroupIds.isEmpty
                ? 1
                : selectedTrailGroupIds.length,
            onSelectTrailIndex: selectedTrailGroupIds.length > 1
                ? onSelectTrailAtGroupIndex
                : null,
            onOpenDetail: () {
              context.push('/trail/${selectedTrail.id}');
            },
            onDismiss: onClearSelectedTrail,
          ),
        ),
      ),
    if (selectedLocation != null)
      Positioned(
        bottom: shellBottom + 12,
        left: 16,
        right: 16,
        child: Dismissible(
          key: const ValueKey('selected_location_panel'),
          direction: DismissDirection.down,
          onDismissed: (_) => onDismissSelectedLocation(),
          child: MapSelectedLocationPanel(
            location: selectedLocation,
            onDismiss: onDismissSelectedLocation,
            isMounted: isMounted,
          ),
        ),
      ),
    Positioned(
      top: topInset + 118,
      left: 76,
      right: 16,
      child: const Align(
        alignment: Alignment.centerRight,
        child: Map3dHint(),
      ),
    ),
  ];
}

/// Dark stadium pill button ("● Înregistrează") positioned bottom-left above the
/// peeking trails sheet on [MapScreen].
class MapRecordPillButton extends StatelessWidget {
  const MapRecordPillButton({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Tooltip(
      message: l10n.map_tooltip_record,
      excludeFromSemantics: true,
      child: Semantics(
        button: true,
        label: l10n.map_action_record,
        excludeSemantics: true,
        child: Material(
          key: const ValueKey('map-screen-record-btn'),
          color: isDark ? HiikoTokens.darkSurfaceElevated : HiikoTokens.ink,
          elevation: 6,
          shadowColor: Colors.black.withValues(alpha: isDark ? 0.45 : 0.28),
          shape: isDark
              ? StadiumBorder(
                  side: BorderSide(
                    color: HiikoTokens.darkTextSecondary.withValues(alpha: 0.35),
                    width: 1,
                  ),
                )
              : const StadiumBorder(),
          child: InkWell(
            customBorder: const StadiumBorder(),
            onTap: () => context.push('/record'),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 10,
                      height: 10,
                      decoration: const BoxDecoration(
                        color: HiikoTokens.record,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 9),
                    Text(
                      l10n.map_action_record,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        height: 1.15,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Bottom-left Record pill + bottom-right locate/SOS control stack that hug the
/// peeking trails sheet and disappear when the expanded list covers the map.
class MapBottomControlsBar extends StatelessWidget {
  const MapBottomControlsBar({
    super.key,
    required this.mapCovered,
    required this.sheetSize,
    required this.sheetMediumSize,
    required this.screenHeight,
    required this.shellBottom,
    required this.hasSelection,
    required this.trackingMode,
    required this.onCenterOnLocation,
    required this.sosButton,
  });

  final ValueNotifier<bool> mapCovered;
  final ValueNotifier<double> sheetSize;
  final double sheetMediumSize;
  final double screenHeight;
  final double shellBottom;
  final bool hasSelection;
  final ValueNotifier<LocationTrackingMode> trackingMode;
  final ValueChanged<ml.Geographic> onCenterOnLocation;
  final Widget sosButton;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return ValueListenableBuilder<bool>(
      valueListenable: mapCovered,
      builder: (context, covered, _) => ValueListenableBuilder<double>(
        valueListenable: sheetSize,
        builder: (context, size, _) {
          if (covered || size > sheetMediumSize + 0.08) {
            return const SizedBox.shrink();
          }
          final controlsBottom = hasSelection
              ? math.max(
                  (sheetMediumSize * screenHeight) + 14,
                  shellBottom + 220,
                )
              : (math.min(size, sheetMediumSize) * screenHeight) + 14;
          return Stack(
            children: [
              if (!hasSelection)
                Positioned(
                  left: 16,
                  bottom: controlsBottom,
                  child: const MapRecordPillButton(),
                ),
              Positioned(
                right: 16,
                bottom: controlsBottom,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    SizedBox(
                      width: 48,
                      height: 48,
                      child: Tooltip(
                        message: l10n.map_tooltip_my_location,
                        excludeFromSemantics: true,
                        child: Semantics(
                          label: l10n.my_location_a11y,
                          child: CenterOnLocationButton(
                            trackingMode: trackingMode,
                            onPressed: onCenterOnLocation,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    SizedBox(width: 56, height: 56, child: sosButton),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Bottom card shown when the user taps an empty point on the map.
class MapSelectedLocationPanel extends ConsumerWidget {
  const MapSelectedLocationPanel({
    super.key,
    required this.location,
    required this.onDismiss,
    required this.isMounted,
  });

  final ml.Geographic location;
  final VoidCallback onDismiss;
  final bool Function() isMounted;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final unit = ref.watch(unitProvider);

    return Container(
      margin: const EdgeInsets.symmetric(vertical: 5),
      padding: const EdgeInsets.fromLTRB(16, 4, 4, 16),
      decoration: BoxDecoration(
        color: theme.cardColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.grey.withValues(alpha: 0.2), width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  l10n.selected_location,
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                  ),
                ),
              ),
              IconButton(
                icon: const FaIcon(FontAwesomeIcons.xmark, size: 18),
                tooltip: l10n.close,
                onPressed: onDismiss,
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (shouldAcquireForegroundMapSensors(context, ref))
                  StreamBuilder<LocationMarkerPosition?>(
                    stream: ref.watch(liveLocationProvider),
                    builder: (context, snapshot) {
                      final position = snapshot.data;
                      if (position == null) return const SizedBox.shrink();
                      final meters = haversineMeters(
                        Wpt(lat: position.latitude, lon: position.longitude),
                        Wpt(lat: location.lat, lon: location.lon),
                      );
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Text(
                          l10n.distance_from_your_location(
                            formatDistance(meters, unit: unit),
                          ),
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSurface.withValues(
                              alpha: 0.7,
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    OutlinedButton.icon(
                      key: const ValueKey('drop-pin-plan-route-btn'),
                      onPressed: () => planRouteFromLocation(
                        context: context,
                        location: location,
                        isMounted: isMounted,
                      ),
                      icon: const FaIcon(FontAwesomeIcons.route, size: 14),
                      label: Text(l10n.plan_route_from_here),
                    ),
                    FilledButton.tonalIcon(
                      key: const ValueKey('drop-pin-trails-nearby-btn'),
                      onPressed: () => openDropPinNearbyTrails(
                        context: context,
                        ref: ref,
                        location: location,
                        onPlanRoute: () => planRouteFromLocation(
                          context: context,
                          location: location,
                          isMounted: isMounted,
                        ),
                      ),
                      icon: const FaIcon(
                        FontAwesomeIcons.personHiking,
                        size: 14,
                      ),
                      label: Text(l10n.mapDropPinTrailsNearbyAction),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
