import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hiiko/components/navigation/sos_banner_and_dialog.dart'
    show SosActiveCoordsBlock, SosSignalTarget, sosL10nOf;
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/provider/foreground_position_stream_provider.dart'
    show LocationMarkerPosition;
import 'package:hiiko/routes/sos_send_active_phase.dart';
import 'package:hiiko/services/sos/sos_controller.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/util/emergency/phone_dialer.dart';
import 'package:hiiko/util/emergency/salvamont_resolver.dart';

export 'package:hiiko/routes/sos_send_active_phase.dart'
    show SosSendPhase, buildEmergencySmsUri, buildSosSmsBody;

/// Full-screen SOS flow (RD5-1 / D1 / D3).
class SosSendScreen extends ConsumerStatefulWidget {
  const SosSendScreen({
    super.key,
    this.initialPhase = SosSendPhase.countdown,
    this.countdownSeconds = 5,
    this.onSend,
    this.onCancelActive,
    this.dialer,
    this.smsLauncher,
    this.initialName = '',
    this.trailName,
    this.isRo,
    this.salvamontResolution,
    this.userLat,
    this.userLon,
    this.userEle,
    this.userAccuracy,
    this.locationAgeSec,
    this.isApproximateLocation = false,
    this.approximateText,
    this.livePositionListenable,
    this.nearbyPeerCount,
    this.offlineSince,
    this.onGoToSignal,
    this.responderLat,
    this.responderLon,
    this.responderEleM,
    this.responderPositionUpdatedAt,
    this.clock,
  });

  final SosSendPhase initialPhase;
  final int countdownSeconds;

  /// Invoked at most once when the countdown hits 0 or "Send now" is tapped.
  final Future<void> Function()? onSend;

  /// Invoked when cancelling an active SOS in Phase B; falls back to
  /// `mySosProvider.notifier.cancel()`.
  final Future<void> Function()? onCancelActive;

  /// Optional test seam for phone dialing; defaults to [dialPhone].
  final Future<bool> Function(String number)? dialer;

  /// Optional test seam for opening the OS SMS composer; defaults to
  /// `launchUrl(uri, mode: LaunchMode.externalApplication)`.
  final Future<bool> Function(Uri uri)? smsLauncher;

  final String initialName;
  final String? trailName;
  final bool? isRo;
  final NearestSalvamontResolution? salvamontResolution;
  final double? userLat;
  final double? userLon;
  final double? userEle;
  final double? userAccuracy;
  final int? locationAgeSec;
  final bool isApproximateLocation;
  final String? approximateText;
  final ValueListenable<LocationMarkerPosition?>? livePositionListenable;
  final ValueListenable<int>? nearbyPeerCount;
  final DateTime? offlineSince;
  final ValueChanged<SosSignalTarget>? onGoToSignal;

  /// Optional responder coordinates + timestamp for computing responder ETA
  /// via [estimateEtaToMeMinutes] when server/BLE ETA is not directly present.
  final double? responderLat;
  final double? responderLon;
  final double? responderEleM;
  final DateTime? responderPositionUpdatedAt;

  /// Optional clock seam for deterministic ETA testing.
  final DateTime Function()? clock;

  @override
  ConsumerState<SosSendScreen> createState() => _SosSendScreenState();
}

class _SosSendScreenState extends ConsumerState<SosSendScreen> {
  late SosSendPhase _phase;
  late int _remaining;
  Timer? _timer;
  bool _sendStarted = false;
  bool _cancelling = false;

  @override
  void initState() {
    super.initState();
    _phase = widget.initialPhase;
    _remaining = math.max(0, widget.countdownSeconds);
    if (_phase == SosSendPhase.countdown) {
      if (_remaining == 0) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) unawaited(_triggerSend());
        });
      } else {
        _timer = Timer.periodic(const Duration(seconds: 1), _onTick);
      }
    } else {
      _sendStarted = true;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _timer = null;
    super.dispose();
  }

  void _onTick(Timer timer) {
    if (!mounted || _sendStarted) {
      timer.cancel();
      return;
    }
    if (_remaining <= 1) {
      timer.cancel();
      _timer = null;
      setState(() => _remaining = 0);
      unawaited(_triggerSend());
      return;
    }
    setState(() => _remaining -= 1);
  }

  void _cancelCountdown() {
    _timer?.cancel();
    _timer = null;
    if (mounted && Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    }
  }

  Future<void> _triggerSend() async {
    if (_sendStarted) return;
    _sendStarted = true;
    _timer?.cancel();
    _timer = null;
    if (mounted) {
      setState(() {
        _remaining = 0;
        _phase = SosSendPhase.active;
      });
    }
    final onSend = widget.onSend;
    if (onSend != null) {
      await onSend();
    }
  }

  Future<void> _handleCancelActive() async {
    if (_cancelling) return;
    setState(() => _cancelling = true);
    try {
      if (widget.onCancelActive != null) {
        await widget.onCancelActive!();
      } else {
        await ref.read(mySosProvider.notifier).cancel();
      }
      if (mounted && Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
      }
    } finally {
      if (mounted) {
        setState(() => _cancelling = false);
      }
    }
  }

  Future<bool> _dial(String number) =>
      widget.dialer != null ? widget.dialer!(number) : dialPhone(number);

  @override
  Widget build(BuildContext context) {
    final liveListenable = widget.livePositionListenable;
    if (liveListenable != null) {
      return ValueListenableBuilder<LocationMarkerPosition?>(
        valueListenable: liveListenable,
        builder: (context, livePos, _) => _buildScaffold(context, livePos),
      );
    }
    return _buildScaffold(context, null);
  }

  Widget _buildScaffold(BuildContext context, LocationMarkerPosition? livePos) {
    final l10n = sosL10nOf(context, widget.isRo);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final mySos = ref.watch(mySosProvider);
    final active = mySos.active;

    final hasLivePos = SosActiveCoordsBlock.hasValidCoordinates(
      livePos?.latitude,
      livePos?.longitude,
    );
    final effectiveLat = hasLivePos
        ? livePos!.latitude
        : (SosActiveCoordsBlock.hasValidCoordinates(active?.lat, active?.lon)
              ? active!.lat
              : widget.userLat);
    final effectiveLon = hasLivePos
        ? livePos!.longitude
        : (SosActiveCoordsBlock.hasValidCoordinates(active?.lat, active?.lon)
              ? active!.lon
              : widget.userLon);
    final effectiveEle =
        (active != null && active.ele > 0) ? active.ele : widget.userEle;
    final effectiveAccuracy = hasLivePos
        ? livePos!.accuracy
        : widget.userAccuracy;
    final effectiveLocationAgeSec = hasLivePos
        ? 0
        : (active?.locationAgeSec ?? widget.locationAgeSec);
    final isApproximate = !hasLivePos && widget.isApproximateLocation;

    return Scaffold(
      backgroundColor: HiikoTokens.sos,
      body: SafeArea(
        child: _phase == SosSendPhase.countdown
            ? _buildCountdownPhase(
                context,
                l10n: l10n,
                disableAnimations: disableAnimations,
                isApproximate: isApproximate,
              )
            : SosSendActivePhase(
                l10n: l10n,
                mySos: mySos,
                effectiveLat: effectiveLat,
                effectiveLon: effectiveLon,
                effectiveEle: effectiveEle,
                effectiveAccuracy: effectiveAccuracy,
                locationAgeSec: effectiveLocationAgeSec,
                isApproximate: isApproximate,
                cancelling: _cancelling,
                onCancelActive: () => unawaited(_handleCancelActive()),
                onDial: _dial,
                trailName: widget.trailName,
                approximateText: widget.approximateText,
                salvamontResolution: widget.salvamontResolution,
                nearbyPeerCount: widget.nearbyPeerCount,
                smsLauncher: widget.smsLauncher,
                responderLat: widget.responderLat,
                responderLon: widget.responderLon,
                responderEleM: widget.responderEleM,
                responderPositionUpdatedAt: widget.responderPositionUpdatedAt,
                clock: widget.clock,
              ),
      ),
    );
  }

  Widget _buildCountdownPhase(
    BuildContext context, {
    required AppLocalizations l10n,
    required bool disableAnimations,
    required bool isApproximate,
  }) {
    final theme = Theme.of(context);
    final total = math.max(1, widget.countdownSeconds);
    final progress = (_remaining / total).clamp(0.0, 1.0);
    final approximateLabel =
        widget.approximateText ?? l10n.sos_location_approximate;

    Widget buildRing(double value) {
      return SizedBox(
        width: 128,
        height: 128,
        child: Stack(
          alignment: Alignment.center,
          children: [
            SizedBox(
              width: 128,
              height: 128,
              child: CircularProgressIndicator(
                value: value,
                strokeWidth: 8,
                backgroundColor: Colors.white.withValues(alpha: 0.24),
                valueColor: const AlwaysStoppedAnimation<Color>(Colors.white),
              ),
            ),
            Text(
              '$_remaining',
              style: HiikoTokens.numbers.copyWith(
                color: Colors.white,
                fontSize: 48,
                fontWeight: FontWeight.w900,
              ),
            ),
          ],
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: (constraints.maxHeight - 24).clamp(0.0, double.infinity),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.sos_rounded,
                        color: Colors.white,
                        size: 28,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          l10n.sos_countdown_title,
                          style: theme.textTheme.titleLarge?.copyWith(
                            color: Colors.white,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      IconButton(
                        key: const ValueKey('sos-close-btn'),
                        tooltip: l10n.close,
                        constraints: const BoxConstraints(
                          minWidth: 48,
                          minHeight: 48,
                        ),
                        onPressed: _cancelCountdown,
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
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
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
                              approximateLabel,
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
                  const SizedBox(height: 20),
                  Center(
                    child: disableAnimations
                        ? buildRing(progress)
                        : TweenAnimationBuilder<double>(
                            tween: Tween<double>(end: progress),
                            duration: const Duration(milliseconds: 220),
                            curve: Curves.easeOutCubic,
                            builder: (context, value, _) => buildRing(value),
                          ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    l10n.sos_countdown_seconds(_remaining),
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  FilledButton(
                    key: const ValueKey('sos-countdown-cancel-btn'),
                    style: FilledButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: HiikoTokens.sos,
                      minimumSize: const Size.fromHeight(56),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 14,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    onPressed: _cancelCountdown,
                    child: Text(
                      l10n.sos_countdown_cancel,
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton(
                    key: const ValueKey('sos-countdown-send-now-btn'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: const BorderSide(color: Colors.white, width: 1.5),
                      minimumSize: const Size.fromHeight(48),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    onPressed: () => unawaited(_triggerSend()),
                    child: Text(
                      l10n.sos_countdown_send_now,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  SosDirectCallButtons(l10n: l10n, onDial: _dial),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
