import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hiiko/components/navigation/sos_banner_and_dialog.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/salvamont_provider.dart';
import 'package:hiiko/routes/sos_send_screen.dart';
import 'package:hiiko/services/sos/sos_controller.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/util/app_locale.dart';
import 'package:hiiko/util/emergency/phone_dialer.dart';
import 'package:hiiko/util/emergency/salvamont_resolver.dart';

/// Persistent message shown when an SOS reached nobody: it stays until the
/// person dismisses it and always offers a direct call to 112 and Salvamont.
class SosSendFailedCard extends StatelessWidget {
  const SosSendFailedCard({
    super.key,
    this.onDismiss,
    this.onResolve,
    this.onDial,
    this.lat,
    this.lon,
    this.ele,
    this.accuracyM,
    this.locationAgeSec,
    this.salvamont,
    this.isRo,
  });

  final VoidCallback? onDismiss;

  /// Cancel / resolve of the still-active SOS (same action as the banner's
  /// button). Null when no SOS is active.
  final VoidCallback? onResolve;

  /// Test seam; defaults to the platform dialer.
  final Future<bool> Function(String number)? onDial;

  final double? lat;
  final double? lon;
  final double? ele;
  final double? accuracyM;
  final int? locationAgeSec;
  final NearestSalvamontResolution? salvamont;
  final bool? isRo;

  Future<bool> _dial(String number) =>
      onDial != null ? onDial!(number) : dialPhone(number);

  @override
  Widget build(BuildContext context) {
    final l10n = sosL10nOf(context, isRo);
    final theme = Theme.of(context);
    final hasCoords = SosActiveCoordsBlock.hasValidCoordinates(lat, lon);
    return Card(
      key: const ValueKey('sos-send-failed-card'),
      elevation: 6,
      color: HiikoTokens.sos,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    l10n.sos_send_failed_title,
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                if (onDismiss != null)
                  IconButton(
                    key: const ValueKey('sos-send-failed-dismiss'),
                    tooltip: l10n.close,
                    constraints: const BoxConstraints(
                      minWidth: 48,
                      minHeight: 48,
                    ),
                    onPressed: onDismiss,
                    icon: const Icon(
                      Icons.close,
                      color: Colors.white,
                      size: 18,
                    ),
                  ),
              ],
            ),
            if (onResolve != null)
              Padding(
                padding: const EdgeInsets.only(right: 8, bottom: 6),
                child: FilledButton(
                  key: const ValueKey('sos-resolve-mine-btn'),
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: HiikoTokens.sos,
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: onResolve,
                  child: Text(
                    l10n.sos_banner_resolve,
                    style: const TextStyle(fontWeight: FontWeight.w800),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Text(
                l10n.sos_send_failed_body,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: Colors.white.withValues(alpha: 0.95),
                ),
              ),
            ),
            if (hasCoords) ...[
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: SosActiveCoordsBlock(
                  lat: lat!,
                  lon: lon!,
                  ele: ele,
                  accuracyM: accuracyM,
                  locationAgeSec: locationAgeSec,
                  salvamont: salvamont,
                  isRo: isRo,
                  dialer: _dial,
                ),
              ),
            ],
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: SosPhoneButtonsLayout(
                first: FilledButton.icon(
                  key: const ValueKey('sos-failed-call-112-btn'),
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: HiikoTokens.sos,
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: () => _dial(kEmergency112Phone),
                  icon: const Icon(Icons.phone, size: 16),
                  label: Text(l10n.sos_call_112, maxLines: 1),
                ),
                second: OutlinedButton.icon(
                  key: const ValueKey('sos-failed-call-salvamont-btn'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: BorderSide(
                      color: Colors.white.withValues(alpha: 0.7),
                    ),
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: () => _dial(kSalvamontNationalPhone),
                  icon: const Icon(Icons.phone, size: 16),
                  label: Text(
                    l10n.sos_active_salvamont_national(
                      kSalvamontNationalDisplay,
                    ),
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The phone's own SOS state on any screen outside navigation: the failure
/// message (when nothing was sent) and the active banner with its cancel
/// button. Shows nothing when there is no SOS.
class MySosOverlay extends ConsumerWidget {
  const MySosOverlay({super.key, this.dialer});

  /// Optional dialer seam for tests; defaults to [dialPhone].
  final Future<void> Function(String number)? dialer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sos = ref.watch(mySosProvider);
    if (sos.active == null && !sos.failed && !sos.submitting) {
      return const SizedBox.shrink();
    }
    final isOnline = ref.watch(onlineStatusProvider);
    final resolvedLocale = resolveAppLocale(
      ref.watch(localeProvider),
      currentDeviceLocale(),
    );
    final langCode = resolvedLocale.languageCode;
    final isRo = isRomanianLocale(resolvedLocale);
    final controller = ref.read(mySosProvider.notifier);
    final ds = ref.watch(salvamontDatasetProvider).value;
    final active = sos.active;
    final hasCoords = SosActiveCoordsBlock.hasValidCoordinates(
      active?.lat,
      active?.lon,
    );
    final res = (ds == null || !hasCoords)
        ? null
        : resolveNearestSalvamont(
            ds,
            active!.lat,
            active.lon,
            userEle: active.ele > 0 ? active.ele : null,
            localeCode: langCode,
          );
    // Sending, and the radio has not confirmed Bluetooth yet.
    final sending =
        sos.submitting && !(sos.active != null && sos.active!.viaBluetooth);
    final maxHeight = MediaQuery.sizeOf(context).height * 0.6;
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // The send is under way and nothing is confirmed yet: no Bluetooth or
            // "sent" claim, only the sending card (with a cancel that works).
            if (sending)
              _SosSubmittingCard(
                isRo: isRo,
                onCancel: controller.cancel,
                lat: active?.lat,
                lon: active?.lon,
                ele: active?.ele,
                locationAgeSec: active?.locationAgeSec,
                salvamont: res,
                dialer: dialer,
              ),
            if (sos.failed)
              SosSendFailedCard(
                onDismiss: controller.dismissFailure,
                onResolve: sos.active != null ? controller.cancel : null,
                onDial: dialer == null
                    ? null
                    : (n) async {
                        await dialer!(n);
                        return true;
                      },
                lat: active?.lat,
                lon: active?.lon,
                ele: active?.ele,
                locationAgeSec: active?.locationAgeSec,
                salvamont: res,
                isRo: isRo,
              ),
            // After a failed send the failed card stands alone: it already
            // carries the coordinates and both phone numbers.
            if (sos.active != null && !sending && !sos.failed)
              MyActiveSosBanner(
                sos: sos.active!,
                isOnline: isOnline,
                isRo: isRo,
                onTap: () => unawaited(
                  Navigator.of(context, rootNavigator: true).push<void>(
                    MaterialPageRoute<void>(
                      fullscreenDialog: true,
                      builder: (_) => SosSendScreen(
                        initialPhase: SosSendPhase.active,
                        isRo: isRo,
                        userLat: hasCoords ? active!.lat : null,
                        userLon: hasCoords ? active!.lon : null,
                        userEle: (active != null && active.ele > 0)
                            ? active.ele
                            : null,
                        locationAgeSec: hasCoords ? active?.locationAgeSec : null,
                        salvamontResolution: res,
                        onCancelActive: controller.cancel,
                        dialer: dialer == null
                            ? null
                            : (n) async {
                                await dialer!(n);
                                return true;
                              },
                      ),
                    ),
                  ),
                ),
                onResolve: controller.cancel,
                onResend: controller.resend,
                isResendPending: sos.resendPending,
                salvamont: res,
                dialer: dialer,
              ),
          ],
        ),
      ),
    );
  }
}

class _SosSubmittingCard extends StatelessWidget {
  const _SosSubmittingCard({
    required this.isRo,
    required this.onCancel,
    this.lat,
    this.lon,
    this.ele,
    this.locationAgeSec,
    this.salvamont,
    this.dialer,
  });

  final bool isRo;
  final VoidCallback onCancel;
  final double? lat;
  final double? lon;
  final double? ele;
  final int? locationAgeSec;
  final NearestSalvamontResolution? salvamont;
  final Future<void> Function(String number)? dialer;

  @override
  Widget build(BuildContext context) {
    final l10n = sosL10nOf(context, isRo);
    final hasCoords = SosActiveCoordsBlock.hasValidCoordinates(lat, lon);
    return Material(
      color: HiikoTokens.sos,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    l10n.sos_sending,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                TextButton(
                  key: const ValueKey('sos-cancel-sending-btn'),
                  style: TextButton.styleFrom(
                    foregroundColor: Colors.white,
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: onCancel,
                  child: Text(l10n.cancel),
                ),
              ],
            ),
            if (hasCoords) ...[
              const SizedBox(height: 8),
              SosActiveCoordsBlock(
                lat: lat!,
                lon: lon!,
                ele: ele,
                locationAgeSec: locationAgeSec,
                salvamont: salvamont,
                isRo: isRo,
                dialer: dialer,
              ),
            ],
            const SizedBox(height: 8),
            SosEmergencyPhoneButtonsRow(isRo: isRo, dialer: dialer),
          ],
        ),
      ),
    );
  }
}
