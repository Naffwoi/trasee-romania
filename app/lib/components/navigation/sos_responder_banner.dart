import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:hiiko/components/navigation/sos_active_coords_block.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/util/app_locale.dart';
import 'package:hiiko/util/format.dart' show formatDistance;
import 'package:hiiko/util/map/heading_math.dart' show shortestAngleDelta;
import 'package:hiiko/util/navigation/off_trail_router.dart';

/// High-priority red rescue banner displayed to nearby hikers within 5 km (or
/// over offline BLE mesh) when another hiker triggers SOS, offering
/// **„Vin să ajut”** + live DEM A* guidance.
class NearbySosResponderBanner extends StatelessWidget {
  const NearbySosResponderBanner({
    super.key,
    required this.sos,
    this.directDistanceMeters,
    this.rescueRoute,
    this.userHeadingDeg,
    required this.onRespondComing,
    required this.onCancelRespond,
    this.isOnline = true,
    this.isSubmitting = false,
    this.isRo,
    this.serverClockOffset,
  });

  final SosAlertModel sos;

  /// Server time minus this phone's time, to measure the hiker's last sign of
  /// life on the server's clock (null: unknown, the phone's clock is used).
  final Duration? serverClockOffset;
  final double? directDistanceMeters;
  final OffTrailRerouteResult? rescueRoute;
  final double? userHeadingDeg;
  final VoidCallback onRespondComing;
  final VoidCallback onCancelRespond;
  final bool isOnline;
  final bool isSubmitting;
  final bool? isRo;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = sosL10nOf(context, isRo);
    final route = rescueRoute;
    final effectiveDistM = route?.distanceM ?? directDistanceMeters;
    final distLabel = (effectiveDistM != null && effectiveDistM.isFinite)
        ? formatDistance(effectiveDistM)
        : null;
    final etaMin = route != null
        ? math.max(1, (route.estimatedSeconds / 60.0).round())
        : null;
    final climbM = route?.ascentM.round();

    final reasonText = sosReasonLabel(l10n, sos.reason);
    final who = sos.requesterName.trim().isNotEmpty
        ? '${sos.requesterName.trim()} · $reasonText'
        : reasonText;

    final hopLabel = (sos.viaBluetooth && sos.bleHopCount > 0)
        ? l10n.sos_responder_hops(sos.bleHopCount)
        : null;

    return Card(
      key: const ValueKey('nearby-sos-responder-banner'),
      elevation: 7,
      color: HiikoTokens.sos,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                if (sos.amResponding && route != null)
                  Container(
                    width: 40,
                    height: 40,
                    margin: const EdgeInsets.only(right: 10),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.22),
                      shape: BoxShape.circle,
                    ),
                    child: Center(
                      child: Transform.rotate(
                        angle:
                            shortestAngleDelta(
                              userHeadingDeg ?? 0.0,
                              route.initialBearingDeg,
                            ) *
                            math.pi /
                            180.0,
                        child: const Icon(
                          Icons.navigation,
                          color: Colors.white,
                          size: 23,
                        ),
                      ),
                    ),
                  )
                else
                  const Padding(
                    padding: EdgeInsets.only(right: 8),
                    child: Icon(
                      Icons.sos_rounded,
                      color: Colors.white,
                      size: 22,
                    ),
                  ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        sos.viaBluetooth
                            ? l10n.sos_responder_ble_header
                            : l10n.sos_responder_online_header,
                        style: theme.textTheme.labelLarge?.copyWith(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        [
                          who,
                          ?distLabel,
                          if (climbM != null && climbM > 0) '+$climbM m',
                          if (etaMin != null) '~$etaMin min',
                          ?hopLabel,
                        ].join(' · '),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: Colors.white.withValues(alpha: 0.95),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      SosLastSignLine(
                        sos: sos,
                        serverClockOffset: serverClockOffset,
                        isRo: isRo,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (sos.message.trim().isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                '„${sos.message.trim()}”',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: Colors.white.withValues(alpha: 0.92),
                  fontStyle: FontStyle.italic,
                ),
              ),
            ],
            if (sos.amResponding && route != null) ...[
              const SizedBox(height: 4),
              Text(
                '${route.instruction} · ${route.slopeAdvice}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
            const SizedBox(height: 8),
            Row(
              children: [
                if (!sos.amResponding)
                  Expanded(
                    child: FilledButton.icon(
                      key: const ValueKey('sos-respond-btn'),
                      style: FilledButton.styleFrom(
                        backgroundColor: Colors.white,
                        foregroundColor: const Color(0xFFB91C1C),
                        visualDensity: VisualDensity.compact,
                      ),
                      onPressed: isSubmitting ? null : onRespondComing,
                      icon: const Icon(Icons.directions_run, size: 18),
                      label: Text(
                        l10n.sos_responder_coming,
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                  )
                else ...[
                  Expanded(
                    child: Text(
                      (!isOnline || sos.viaBluetooth)
                          ? l10n.sos_responder_ble_ack_sent
                          : l10n.sos_responder_dem_route(
                              sos.effectiveResponderCount,
                            ),
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: Colors.white.withValues(alpha: 0.92),
                      ),
                    ),
                  ),
                  OutlinedButton(
                    key: const ValueKey('sos-cancel-respond-btn'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: BorderSide(
                        color: Colors.white.withValues(alpha: 0.7),
                      ),
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: isSubmitting ? null : onCancelRespond,
                    child: Text(l10n.sos_responder_cancel),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// What a rescuer reads about the hiker's last sign of life: "Last sign 5 min
/// ago", or above one hour "No sign for 3 h".
String sosLastSignText(AppLocalizations? l10n, Duration age, {bool? isRo}) {
  final resolved =
      l10n ??
      lookupAppLocalizations(
        isRo != null
            ? Locale(isRo ? 'ro' : 'en')
            : resolveAppLocale(null, currentDeviceLocale()),
      );
  if (age > kSosStaleSignAfter) {
    final hours = math.max(1, age.inHours);
    return resolved.sos_no_sign_hours(hours);
  }
  final minutes = math.max(1, age.inMinutes);
  return resolved.sos_last_seen_minutes(minutes);
}

/// The "last sign of life" line of a nearby SOS (from the server's
/// `lastSeenAt`, falling back to `updatedAt` / `createdAt`), highlighted when
/// there was no sign for more than one hour. Refreshes itself every 30 s.
class SosLastSignLine extends StatefulWidget {
  const SosLastSignLine({
    super.key,
    required this.sos,
    this.serverClockOffset,
    this.isRo,
  });

  final SosAlertModel sos;
  final Duration? serverClockOffset;
  final bool? isRo;

  @override
  State<SosLastSignLine> createState() => _SosLastSignLineState();
}

class _SosLastSignLineState extends State<SosLastSignLine> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final age = widget.sos.lastSignAge(
      now,
      serverClockOffset: widget.serverClockOffset,
    );
    if (age == null) return const SizedBox.shrink();
    final l10n = sosL10nOf(context, widget.isRo);
    final text = sosLastSignText(l10n, age, isRo: widget.isRo);
    final stale = age > kSosStaleSignAfter;
    final style = Theme.of(context).textTheme.labelSmall?.copyWith(
      color: stale ? HiikoTokens.dangerText : Colors.white,
      fontWeight: stale ? FontWeight.w900 : FontWeight.w700,
    );
    if (!stale) {
      return Padding(
        padding: const EdgeInsets.only(top: 2),
        child: Text(text, key: const ValueKey('sos-last-sign'), style: style),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: 3),
      child: Container(
        key: const ValueKey('sos-last-sign-stale'),
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(text, style: style),
      ),
    );
  }
}
