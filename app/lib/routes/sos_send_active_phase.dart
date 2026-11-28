import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:hiiko/components/navigation/rescue_coordinates_and_signal_card.dart'
    show formatSosCoordPair;
import 'package:hiiko/components/navigation/sos_banner_and_dialog.dart'
    show
        SosActiveCoordsBlock,
        SosNearestSalvamontCard,
        SosPhoneButtonsLayout;
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/provider/account_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/salvamont_provider.dart';
import 'package:hiiko/services/sos/sos_controller.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/util/emergency/phone_dialer.dart';
import 'package:hiiko/util/emergency/salvamont_resolver.dart';
import 'package:hiiko/util/live/eta_to_me.dart';

/// Builds a manual `sms:<cleanedPhone>?body=<body>` URI for an emergency
/// contact (D3: zero silent/server SMS — the user confirms in the OS Messages
/// app). Returns `null` when [phone] is null, blank, or contains no digits.
Uri? buildEmergencySmsUri({required String? phone, required String body}) {
  if (phone == null) return null;
  final trimmed = phone.trim();
  if (trimmed.isEmpty) return null;
  final hasLeadingPlus = trimmed.startsWith('+');
  final digits = trimmed.replaceAll(RegExp(r'[^0-9]'), '');
  if (digits.isEmpty) return null;
  final cleaned = hasLeadingPlus ? '+$digits' : digits;
  final trimmedBody = body.trim();
  if (trimmedBody.isEmpty) {
    return Uri.parse('sms:$cleaned');
  }
  return Uri.parse('sms:$cleaned?body=${Uri.encodeComponent(trimmedBody)}');
}

/// Builds the localized pre-filled emergency SMS body, never interpolating
/// null or `(0, 0)` coordinates.
String buildSosSmsBody(
  AppLocalizations l10n, {
  double? lat,
  double? lon,
  String? trailName,
  NearestSalvamontResolution? salvamontResolution,
}) {
  if (!SosActiveCoordsBlock.hasValidCoordinates(lat, lon)) {
    return l10n.sos_step_sms_body_no_coords;
  }
  final coords = formatSosCoordPair(lat!, lon!, localeName: l10n.localeName);
  final trail = (trailName?.trim().isNotEmpty ?? false)
      ? trailName!.trim()
      : (salvamontResolution?.nearestBases.firstOrNull?.point.massif ??
            l10n.sos_active_here);
  return l10n.sos_step_sms_body_coords(coords, trail);
}

/// Phase of [SosSendScreen]:
/// - [countdown]: 5-second accidental-trigger window with instant Cancel and
///   Send Now.
/// - [active]: Post-send live status screen with honest dispatch rows, manual
///   SMS button, responder progress ("Ajutorul vine"), coordinates, and direct
///   112 / Salvamont calls.
enum SosSendPhase { countdown, active }

Future<bool> _defaultSmsLauncher(Uri uri) =>
    launchUrl(uri, mode: LaunchMode.externalApplication);

/// Direct 112 and Salvamont call buttons shared by both phases of SOS send.
class SosDirectCallButtons extends StatelessWidget {
  const SosDirectCallButtons({
    super.key,
    required this.l10n,
    required this.onDial,
  });

  final AppLocalizations l10n;
  final Future<bool> Function(String number) onDial;

  @override
  Widget build(BuildContext context) {
    return SosPhoneButtonsLayout(
      first: FilledButton.icon(
        key: const ValueKey('sos-call-112-btn'),
        style: FilledButton.styleFrom(
          backgroundColor: Colors.white,
          foregroundColor: HiikoTokens.sos,
          minimumSize: const Size(0, 48),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
        onPressed: () => unawaited(onDial(kEmergency112Phone)),
        icon: const Icon(Icons.phone_in_talk_rounded, size: 18),
        label: Text(
          l10n.sos_call_112,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
      second: OutlinedButton.icon(
        key: const ValueKey('sos-call-salvamont-btn'),
        style: OutlinedButton.styleFrom(
          foregroundColor: Colors.white,
          side: BorderSide(
            color: Colors.white.withValues(alpha: 0.85),
            width: 1.5,
          ),
          minimumSize: const Size(0, 48),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
        onPressed: () => unawaited(onDial(kSalvamontNationalPhone)),
        icon: const Icon(Icons.phone_rounded, size: 18),
        label: Text(
          l10n.sos_active_salvamont_national(kSalvamontNationalDisplay),
          maxLines: 1,
          softWrap: false,
          overflow: TextOverflow.ellipsis,
          style: HiikoTokens.numbers.copyWith(
            color: Colors.white,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    );
  }
}

/// Post-send live status phase of `SosSendScreen`.
class SosSendActivePhase extends ConsumerWidget {
  const SosSendActivePhase({
    super.key,
    required this.l10n,
    required this.mySos,
    required this.effectiveLat,
    required this.effectiveLon,
    required this.effectiveEle,
    required this.effectiveAccuracy,
    this.locationAgeSec,
    required this.isApproximate,
    required this.cancelling,
    required this.onCancelActive,
    required this.onDial,
    this.trailName,
    this.approximateText,
    this.salvamontResolution,
    this.nearbyPeerCount,
    this.smsLauncher,
    this.responderLat,
    this.responderLon,
    this.responderEleM,
    this.responderPositionUpdatedAt,
    this.clock,
  });

  final AppLocalizations l10n;
  final MySosState mySos;
  final double? effectiveLat;
  final double? effectiveLon;
  final double? effectiveEle;
  final double? effectiveAccuracy;
  final int? locationAgeSec;
  final bool isApproximate;
  final bool cancelling;
  final VoidCallback onCancelActive;
  final Future<bool> Function(String number) onDial;
  final String? trailName;
  final String? approximateText;
  final NearestSalvamontResolution? salvamontResolution;
  final ValueListenable<int>? nearbyPeerCount;
  final Future<bool> Function(Uri uri)? smsLauncher;
  final double? responderLat;
  final double? responderLon;
  final double? responderEleM;
  final DateTime? responderPositionUpdatedAt;
  final DateTime Function()? clock;

  Future<void> _dialVoid(String number) async {
    await onDial(number);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final isOnline = ref.watch(onlineStatusProvider);
    final contact = ref.watch(emergencyContactProvider).value;
    final salvamontDs = ref.watch(salvamontDatasetProvider).value;
    final active = mySos.active;

    final hasCoords = SosActiveCoordsBlock.hasValidCoordinates(
      effectiveLat,
      effectiveLon,
    );
    final salvamontRes =
        salvamontResolution ??
        ((hasCoords && salvamontDs != null)
            ? resolveNearestSalvamont(
                salvamontDs,
                effectiveLat!,
                effectiveLon!,
                userEle: (effectiveEle != null && effectiveEle! > 0)
                    ? effectiveEle
                    : null,
                localeCode: l10n.localeName,
              )
            : null);

    final isServerSent =
        active != null &&
        (!active.id.startsWith('local-') || active.bleServerConfirmed);
    final responderCount = active?.effectiveResponderCount ?? 0;

    int? responderEtaMin;
    if (active?.nearestEtaSec != null && active!.nearestEtaSec! > 0) {
      responderEtaMin = math.max(1, (active.nearestEtaSec! / 60.0).round());
    } else if (active?.bleNearestEtaMin != null &&
        active!.bleNearestEtaMin! > 0) {
      responderEtaMin = active.bleNearestEtaMin!;
    } else if (hasCoords && responderLat != null && responderLon != null) {
      responderEtaMin = estimateEtaToMeMinutes(
        fromLat: responderLat!,
        fromLon: responderLon!,
        fromEleM: responderEleM,
        toLat: effectiveLat!,
        toLon: effectiveLon!,
        toEleM: effectiveEle,
        positionUpdatedAt: responderPositionUpdatedAt,
        now: clock?.call(),
      );
    }

    final contactPhone = contact?.phone.trim() ?? '';
    final contactName = contact?.name.trim() ?? '';
    final hasContactPhone = contactPhone.isNotEmpty;

    Future<void> onSendSms() async {
      final body = buildSosSmsBody(
        l10n,
        lat: effectiveLat,
        lon: effectiveLon,
        trailName: trailName,
        salvamontResolution: salvamontRes,
      );
      final uri = buildEmergencySmsUri(phone: contactPhone, body: body);
      if (uri == null) return;
      final launcher = smsLauncher ?? _defaultSmsLauncher;
      try {
        await launcher(uri);
      } catch (_) {
        // Ignore on devices without SMS app capability.
      }
    }

    Widget buildBleRow(int peerCount) {
      final bleLabel = peerCount > 0
          ? l10n.sos_step_ble_active(peerCount)
          : l10n.sos_step_ble_active_zero;
      return Column(
        key: const ValueKey('sos-step-ble-row'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                peerCount > 0
                    ? Icons.bluetooth_connected_rounded
                    : Icons.bluetooth_searching_rounded,
                color: Colors.white,
                size: 20,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  bleLabel,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Padding(
            padding: const EdgeInsets.only(left: 30),
            child: Text(
              l10n.sos_step_ble_salvamont_note,
              key: const ValueKey('sos-step-ble-salvamont-note'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: Colors.white.withValues(alpha: 0.9),
                height: 1.3,
              ),
            ),
          ),
        ],
      );
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.sos_rounded, color: Colors.white, size: 28),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  l10n.sos_steps_header,
                  style: theme.textTheme.titleLarge?.copyWith(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              IconButton(
                key: const ValueKey('sos-close-btn'),
                tooltip: l10n.close,
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                onPressed: () {
                  if (Navigator.of(context).canPop()) {
                    Navigator.of(context).pop();
                  }
                },
                icon: const Icon(
                  Icons.close_rounded,
                  color: Colors.white,
                  size: 24,
                ),
              ),
            ],
          ),
          if (isApproximate) ...[
            const SizedBox(height: 8),
            Container(
              key: const ValueKey('sos-approximate-location-note'),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.2),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.gps_not_fixed_rounded,
                    color: Colors.white,
                    size: 16,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      approximateText ?? l10n.sos_location_approximate,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 12),
          // Honest status card (D1): Server + Bluetooth + Manual SMS (D3).
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.2),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Colors.white.withValues(alpha: 0.2)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  key: const ValueKey('sos-step-server-row'),
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      isServerSent
                          ? Icons.check_circle_outline_rounded
                          : (isOnline
                                ? Icons.sync_rounded
                                : Icons.wifi_off_rounded),
                      color: Colors.white,
                      size: 20,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        isServerSent
                            ? l10n.sos_step_server_sent
                            : l10n.sos_step_server_waiting,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (nearbyPeerCount != null)
                  ValueListenableBuilder<int>(
                    valueListenable: nearbyPeerCount!,
                    builder: (context, count, _) => buildBleRow(count),
                  )
                else
                  buildBleRow(0),
                if (hasContactPhone) ...[
                  const SizedBox(height: 14),
                  FilledButton.icon(
                    key: const ValueKey('sos-send-sms-btn'),
                    style: FilledButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: HiikoTokens.sos,
                      minimumSize: const Size.fromHeight(48),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    onPressed: () => unawaited(onSendSms()),
                    icon: const Icon(Icons.sms_outlined, size: 18),
                    label: Text(
                      contactName.isNotEmpty
                          ? l10n.sos_step_sms_cta(contactName)
                          : l10n.sos_step_sms_cta_generic,
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (responderCount > 0 || responderEtaMin != null) ...[
            const SizedBox(height: 12),
            Container(
              key: const ValueKey('sos-help-coming-card'),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.directions_run_rounded,
                    color: HiikoTokens.forest,
                    size: 24,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          l10n.sos_help_coming_title,
                          style: theme.textTheme.titleSmall?.copyWith(
                            color: HiikoTokens.forest,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            if (responderCount > 0)
                              Text(
                                l10n.sos_banner_active_responders(
                                  responderCount,
                                ),
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: HiikoTokens.ink,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            if (responderEtaMin != null)
                              Text(
                                l10n.sos_responder_eta_approx(responderEtaMin),
                                style: HiikoTokens.numbers.copyWith(
                                  color: HiikoTokens.forest,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (hasCoords) ...[
            const SizedBox(height: 12),
            SosActiveCoordsBlock(
              lat: effectiveLat!,
              lon: effectiveLon!,
              ele: effectiveEle,
              accuracyM: effectiveAccuracy,
              locationAgeSec: locationAgeSec,
              salvamont: salvamontRes,
              l10n: l10n,
              dialer: _dialVoid,
            ),
          ] else ...[
            const SizedBox(height: 12),
            Container(
              key: const ValueKey('sos-no-location'),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.location_off_outlined,
                    size: 18,
                    color: Colors.white,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      l10n.sos_no_location,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (salvamontRes != null &&
              salvamontRes.isMountainZone &&
              salvamontRes.nearestBases.isNotEmpty) ...[
            const SizedBox(height: 12),
            SosNearestSalvamontCard(
              resolution: salvamontRes,
              l10n: l10n,
            ),
          ],
          const SizedBox(height: 14),
          SosDirectCallButtons(l10n: l10n, onDial: onDial),
          const SizedBox(height: 12),
          OutlinedButton(
            key: const ValueKey('sos-resolve-mine-btn'),
            style: OutlinedButton.styleFrom(
              foregroundColor: Colors.white,
              side: BorderSide(
                color: Colors.white.withValues(alpha: 0.8),
                width: 1.5,
              ),
              minimumSize: const Size.fromHeight(48),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            onPressed: cancelling ? null : onCancelActive,
            child: Text(
              l10n.sos_banner_resolve,
              textAlign: TextAlign.center,
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
    );
  }
}
