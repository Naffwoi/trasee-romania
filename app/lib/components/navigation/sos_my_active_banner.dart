import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:hiiko/components/navigation/sos_active_coords_block.dart';
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/theme/colors.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/util/emergency/phone_dialer.dart';
import 'package:hiiko/util/emergency/salvamont_resolver.dart';
import 'package:hiiko/util/format.dart' show formatDistance;

class _SosActiveInfo extends StatelessWidget {
  const _SosActiveInfo({
    required this.sos,
    required this.isRo,
    this.salvamont,
    this.dialer,
    this.accuracyM,
  });

  final SosAlertModel sos;
  final bool? isRo;
  final NearestSalvamontResolution? salvamont;
  final Future<void> Function(String number)? dialer;
  final double? accuracyM;

  @override
  Widget build(BuildContext context) {
    final hasCoords = SosActiveCoordsBlock.hasValidCoordinates(
      sos.lat,
      sos.lon,
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (hasCoords) ...[
          SosActiveCoordsBlock(
            lat: sos.lat,
            lon: sos.lon,
            ele: sos.ele,
            accuracyM: accuracyM,
            locationAgeSec: sos.locationAgeSec,
            salvamont: salvamont,
            isRo: isRo,
            dialer: dialer,
          ),
          const SizedBox(height: 8),
        ],
        SosEmergencyPhoneButtonsRow(isRo: isRo, dialer: dialer),
      ],
    );
  }
}

/// Live comforting status bar displayed to the requester while their own SOS
/// alert is active (*„X persoane vin spre tine”* / *„SOS fără semnal · trimis prin Bluetooth”*).
class MyActiveSosBanner extends StatelessWidget {
  const MyActiveSosBanner({
    super.key,
    required this.sos,
    required this.onResolve,
    this.onTap,
    this.isOnline = true,
    this.isSubmitting = false,
    this.isRo,
    this.onResend,
    this.isResendPending = false,
    this.salvamont,
    this.dialer,
    this.accuracyM,
  });

  /// GPS accuracy in metres, when known (goes into the copied text).
  final double? accuracyM;

  final SosAlertModel sos;
  final VoidCallback onResolve;

  /// Optional tap callback (e.g. to reopen the full-screen SOS status screen).
  final VoidCallback? onTap;
  final bool isOnline;
  final bool isSubmitting;
  final bool? isRo;

  /// "Resend SOS" was tapped and waits for the server (offline): the button
  /// shows a waiting state instead of inviting a second tap.
  final bool isResendPending;

  /// "Resend SOS" of an alert the server let expire (shown only then).
  final VoidCallback? onResend;

  /// Nearest Salvamont base resolution for the active alert's position.
  final NearestSalvamontResolution? salvamont;

  /// Optional dialer seam for tests; defaults to [dialPhone].
  final Future<void> Function(String number)? dialer;

  /// The server let the alert lapse by itself: nobody was rescued. The advert
  /// keeps running; this card says so and offers the resend, the cancel stays.
  Widget _buildExpired(BuildContext context, ThemeData theme) {
    final l10n = sosL10nOf(context, isRo);
    return Card(
      key: const ValueKey('my-active-sos-banner'),
      elevation: 6,
      color: HiikoTokens.sos,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.warning_amber_rounded,
                      color: Colors.white,
                      size: 20,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        l10n.sos_expired_title,
                        key: const ValueKey('sos-expired-title'),
                        style: theme.textTheme.titleSmall?.copyWith(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                FilledButton.icon(
                  key: const ValueKey('sos-resend-btn'),
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: HiikoTokens.sos,
                    disabledBackgroundColor: Colors.white.withValues(
                      alpha: 0.8,
                    ),
                    disabledForegroundColor: HiikoTokens.sos,
                    minimumSize: const Size.fromHeight(52),
                  ),
                  onPressed: isResendPending ? null : onResend,
                  icon: isResendPending
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2.5),
                        )
                      : const Icon(Icons.sos, size: 22),
                  label: Text(
                    isResendPending ? l10n.sos_resend_pending : l10n.sos_resend,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontWeight: FontWeight.w900,
                      fontSize: 17,
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                TextButton(
                  key: const ValueKey('sos-resolve-mine-btn'),
                  style: TextButton.styleFrom(
                    foregroundColor: Colors.white,
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: onResolve,
                  child: Text(
                    l10n.sos_banner_resolve,
                    style: const TextStyle(fontWeight: FontWeight.w800),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(height: 8),
                _SosActiveInfo(
                  sos: sos,
                  isRo: isRo,
                  salvamont: salvamont,
                  dialer: dialer,
                  accuracyM: accuracyM,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = sosL10nOf(context, isRo);
    if (sos.status == 'expired') return _buildExpired(context, theme);
    final isLocalUnconfirmed =
        sos.id.startsWith('local-') && !sos.bleServerConfirmed;
    // The Bluetooth wording and the battery tip (keep Bluetooth on) only apply
    // while a Bluetooth broadcast is really running.
    final showOfflineBatteryTip =
        sos.viaBluetooth && (!isOnline || isLocalUnconfirmed);

    final String responderLine;
    if (isLocalUnconfirmed && !sos.viaBluetooth) {
      responderLine = l10n.sos_banner_pending_retry;
    } else if (isLocalUnconfirmed) {
      responderLine = l10n.sos_banner_offline_ble;
    } else {
      final count = sos.effectiveResponderCount;
      if (count <= 0) {
        responderLine = l10n.sos_banner_active_zero;
      } else {
        final base = l10n.sos_banner_active_responders(count);
        final distM = sos.nearestDistanceM ?? sos.bleNearestDistanceM;
        final etaSec = sos.nearestEtaSec;
        final bleEta = sos.bleNearestEtaMin;
        final distText = (distM != null && distM > 0)
            ? formatDistance(
                distM,
                fractionDigits: 1,
                locale: Localizations.maybeLocaleOf(context)?.languageCode,
              )
            : null;
        final etaMin = (etaSec != null && etaSec > 0)
            ? math.max(1, (etaSec / 60.0).round())
            : bleEta;
        if (distText != null && etaMin != null) {
          responderLine = l10n.sos_banner_nearest_suffix(
            base,
            distText,
            etaMin,
          );
        } else if (distText != null) {
          responderLine = '$base · $distText';
        } else if (etaMin != null) {
          responderLine = '$base · ~$etaMin min';
        } else {
          responderLine = base;
        }
      }
    }

    final bleAckCount = sos.bleAckCount;
    final bleEtaMin = sos.bleNearestEtaMin;
    final String? bleAckStatusLine;
    if (bleAckCount > 0) {
      final etaSuffix = bleEtaMin != null ? ' · ~$bleEtaMin min' : '';
      bleAckStatusLine = l10n.sos_banner_ble_acks(bleAckCount, etaSuffix);
    } else {
      bleAckStatusLine = null;
    }

    final String? bleServerRelayLine = sos.bleServerConfirmed
        ? l10n.sos_banner_relayed_online
        : null;

    return Card(
      key: const ValueKey('my-active-sos-banner'),
      elevation: 6,
      color: HiikoTokens.sos,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    if (!isLocalUnconfirmed) ...[
                      const Icon(
                        Icons.sos_rounded,
                        color: Colors.white,
                        size: 20,
                      ),
                      const SizedBox(width: 8),
                    ],
                    Expanded(
                      child: Text(
                        responderLine,
                        style: theme.textTheme.labelLarge?.copyWith(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    key: const ValueKey('sos-resolve-mine-btn'),
                    style: FilledButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: HiikoTokens.sos,
                      visualDensity: VisualDensity.compact,
                    ),
                    // Always enabled: cancelling while the send is still under
                    // way must work (it stops Bluetooth and the create).
                    onPressed: onResolve,
                    child: Text(
                      l10n.sos_banner_resolve,
                      style: const TextStyle(fontWeight: FontWeight.w800),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              if (isLocalUnconfirmed && bleAckStatusLine == null) ...[
                const SizedBox(height: 3),
                Text(
                  l10n.sos_banner_offline_info,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: Colors.white.withValues(alpha: 0.9),
                  ),
                ),
              ],
              if (bleAckStatusLine != null) ...[
                const SizedBox(height: 5),
                Text(
                  bleAckStatusLine,
                  key: const ValueKey('sos-ble-ack-status'),
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
              if (bleServerRelayLine != null) ...[
                const SizedBox(height: 4),
                Text(
                  bleServerRelayLine,
                  key: const ValueKey('sos-ble-server-confirmed'),
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
              if (showOfflineBatteryTip) ...[
                const SizedBox(height: 8),
                Container(
                  key: const ValueKey('sos-offline-battery-tip'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.primaryLight.withValues(alpha: 0.92),
                    borderRadius: BorderRadius.circular(11),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.24),
                    ),
                  ),
                  child: Text(
                    l10n.sos_banner_battery_tip,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: Colors.white.withValues(alpha: 0.96),
                      fontWeight: FontWeight.w600,
                      height: 1.25,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 8),
              _SosActiveInfo(
                sos: sos,
                isRo: isRo,
                salvamont: salvamont,
                dialer: dialer,
                accuracyM: accuracyM,
              ),
            ],
          ),
        ),
      ),
      ),
    );
  }
}
