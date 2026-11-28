import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:maplibre/maplibre.dart' as ml;
import 'package:hiiko/components/map/location_marker_layer.dart'
    show kUserLocationColor;
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/provider/compass_heading_stream_provider.dart';
import 'package:hiiko/provider/foreground_position_stream_provider.dart';
import 'package:hiiko/provider/location_tracking_mode_provider.dart';
import 'package:hiiko/provider/nav_session_hibernation_provider.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';

/// Round floating "center on my location" button supporting Google Maps
/// 3-state cycling (`freeTracking -> followNorthUp -> followHeadingUp -> followNorthUp`).
/// Disabled until there is a fix; legacy callers can omit [trackingMode] and
/// handle centering via [onPressed].
class CenterOnLocationButton extends ConsumerWidget {
  final ValueChanged<ml.Geographic> onPressed;
  final ValueNotifier<LocationTrackingMode>? trackingMode;

  const CenterOnLocationButton({
    super.key,
    required this.onPressed,
    this.trackingMode,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!shouldAcquireForegroundMapSensors(context, ref)) {
      return const SizedBox.shrink();
    }
    final posStream = ref.watch(liveLocationProvider);
    final compassStream = ref.watch(liveCompassProvider);

    return StreamBuilder<LocationMarkerPosition?>(
      stream: posStream,
      builder: (context, posSnapshot) {
        final position = posSnapshot.data;
        return StreamBuilder<CompassHeadingReading?>(
          stream: compassStream,
          builder: (context, compassSnapshot) {
            final hasHeading =
                compassSnapshot.data != null ||
                (position?.heading != null &&
                    position!.heading!.isFinite &&
                    position.heading! >= 0);

            Widget buildButton(LocationTrackingMode mode) {
              final isActive =
                  mode == LocationTrackingMode.followNorthUp ||
                  mode == LocationTrackingMode.followHeadingUp;
              const iconData = FontAwesomeIcons.locationArrow;
              final theme = Theme.of(context);
              final isDark = theme.brightness == Brightness.dark;

              return Material(
                color: isDark ? HiikoTokens.darkSurfaceElevated : Colors.white,
                elevation: 4,
                shadowColor: isDark ? Colors.black54 : Colors.black26,
                shape: isDark
                    ? CircleBorder(
                        side: BorderSide(
                          color: HiikoTokens.darkTextSecondary.withValues(
                            alpha: 0.35,
                          ),
                          width: 1,
                        ),
                      )
                    : const CircleBorder(),
                child: IconButton(
                  icon: FaIcon(
                    iconData,
                    size: 18,
                    color: isActive
                        ? kUserLocationColor
                        : (isDark ? HiikoTokens.darkInk : HiikoTokens.ink),
                  ),
                  tooltip: AppLocalizations.of(context)!.center_on_my_location,
                  onPressed: position == null
                      ? null
                      : () {
                          final notifier = trackingMode;
                          if (notifier != null) {
                            notifier.value = nextLocationTrackingMode(
                              notifier.value,
                              hasHeading: hasHeading,
                            );
                          }
                          onPressed(
                            ml.Geographic(
                              lat: position.latitude,
                              lon: position.longitude,
                            ),
                          );
                        },
                ),
              );
            }

            final notifier = trackingMode;
            if (notifier == null) {
              return buildButton(LocationTrackingMode.freeTracking);
            }
            return ValueListenableBuilder<LocationTrackingMode>(
              valueListenable: notifier,
              builder: (context, mode, _) => buildButton(mode),
            );
          },
        );
      },
    );
  }
}
