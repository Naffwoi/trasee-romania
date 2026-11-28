import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hiiko/components/navigation/rescue_coordinates_and_signal_card.dart'
    show formatSosCoordPair;
import 'package:hiiko/components/navigation/sos_banner_and_dialog.dart'
    show SosLocationAgeBadge, sosReasonLabel;
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/services/sos/incoming_sos_bus.dart';
import 'package:hiiko/services/sos/incoming_sos_presenter.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/util/emergency/phone_dialer.dart';

export 'package:hiiko/services/sos/incoming_sos_presenter.dart';

/// [GoRoute.builder] for [IncomingSosScreen.routePath].
Widget buildIncomingSosRoute(BuildContext context, GoRouterState state) =>
    IncomingSosScreen(
      sosId: state.uri.queryParameters['id'] ?? '',
      autoNavigate: state.uri.queryParameters['go'] == '1',
    );

/// Someone near you sent an SOS: a red page that rings until you act.
class IncomingSosScreen extends ConsumerStatefulWidget {
  const IncomingSosScreen({
    super.key,
    required this.sosId,
    this.autoNavigate = false,
  });

  static const String routePath = '/sos/incoming';
  static const Duration alarmMaxDuration = Duration(minutes: 2);

  static String location(String id, {bool navigate = false}) => Uri(
    path: routePath,
    queryParameters: <String, String>{'id': id, if (navigate) 'go': '1'},
  ).toString();

  final String sosId;
  final bool autoNavigate;

  @override
  ConsumerState<IncomingSosScreen> createState() => _IncomingSosScreenState();
}

class _IncomingSosScreenState extends ConsumerState<IncomingSosScreen> {
  static const Color _red = HiikoTokens.sos;
  static const Color _darkRed = HiikoTokens.dangerText;

  late final IncomingSosBus _bus;
  late final SosAlarm _alarm;
  IncomingSos? _sos;
  Timer? _alarmTimer;
  bool _alarmOn = false;
  bool _resolved = false;
  bool _busy = false;
  bool _closed = false;
  String? _status;
  double? _liveDistanceM;

  @override
  void initState() {
    super.initState();
    _bus = ref.read(incomingSosBusProvider);
    _alarm = ref.read(sosAlarmProvider);
    _sos = _bus.byId(widget.sosId);
    _resolved = _bus.isResolved(widget.sosId);
    if (!_resolved && !_bus.isOpen(widget.sosId)) {
      _closed = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final route = ModalRoute.of(context);
        final nav = Navigator.of(context);
        if ((route == null || route.isCurrent) && nav.canPop()) nav.pop();
      });
      return;
    }
    _bus.addListener(_onBusChanged);
    unawaited(_alarm.setLockScreen(true));
    unawaited(ref.read(sosNotificationCancellerProvider)(widget.sosId));
    if (_sos != null && !_resolved) _startAlarm();
    unawaited(_loadMyDistance());
    if (widget.autoNavigate && _sos != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_onNavigate());
      });
    }
  }

  void _startAlarm() {
    _alarmOn = true;
    unawaited(_alarm.start());
    _alarmTimer = Timer(IncomingSosScreen.alarmMaxDuration, _stopAlarm);
  }

  void _stopAlarm() {
    _alarmTimer?.cancel();
    _alarmTimer = null;
    if (!_alarmOn) return;
    _alarmOn = false;
    unawaited(_alarm.stop());
  }

  Future<void> _loadMyDistance() async {
    final sos = _sos;
    if (sos == null || !sos.hasValidPosition) return;
    final pos = await ref.read(incomingSosLastPositionProvider)();
    if (!mounted || pos == null) return;
    final d = sosDistanceMeters(pos.lat, pos.lon, sos.lat, sos.lon);
    if (d != null) setState(() => _liveDistanceM = d);
  }

  void _onBusChanged() {
    if (!mounted || _closed) return;
    if (!_resolved && _bus.isResolved(widget.sosId)) {
      _stopAlarm();
      setState(() => _resolved = true);
      return;
    }
    if (!_bus.isResolved(widget.sosId) && !_bus.isOpen(widget.sosId)) {
      _close();
    }
  }

  @override
  void dispose() {
    _bus.removeListener(_onBusChanged);
    _stopAlarm();
    unawaited(_alarm.setLockScreen(false));
    super.dispose();
  }

  void _close() {
    if (_closed) return;
    _closed = true;
    _stopAlarm();
    _bus.dismiss(widget.sosId);
    final route = ModalRoute.of(context);
    final nav = Navigator.of(context);
    if ((route == null || route.isCurrent) && nav.canPop()) nav.pop();
  }

  Future<void> _onComing() async {
    final sos = _sos;
    if (sos == null || _busy) return;
    _stopAlarm();
    if (_bus.hasNavigationResponder) {
      _bus.requestAction(sos.id, IncomingSosActionKind.coming);
      _close();
      return;
    }
    final l10n = AppLocalizations.of(context)!;
    final messenger = ScaffoldMessenger.maybeOf(context);
    setState(() {
      _busy = true;
      _status = null;
    });
    final result = await ref
        .read(incomingSosResponderProvider)
        .respondComing(sos);
    if (!mounted) return;
    if (result == IncomingSosRespondResult.sent ||
        result == IncomingSosRespondResult.sentViaBle) {
      final toastText = result == IncomingSosRespondResult.sent
          ? l10n.incoming_sos_coming_sent
          : l10n.incoming_sos_coming_ble_sent;
      messenger?.showSnackBar(
        SnackBar(content: Text(toastText)),
      );
      _close();
      return;
    }
    setState(() {
      _busy = false;
      _status = l10n.incoming_sos_coming_failed;
    });
  }

  Future<void> _onNavigate() async {
    final sos = _sos;
    if (sos == null || _busy || !sos.hasValidPosition) return;
    _stopAlarm();
    unawaited(_alarm.requestDismissKeyguard());
    if (_bus.hasNavigationResponder) {
      _bus.requestAction(sos.id, IncomingSosActionKind.navigate);
      _close();
      return;
    }
    setState(() => _busy = true);
    await ref.read(incomingSosDirectionsProvider)(context, sos.lat, sos.lon);
    if (!mounted) return;
    _close();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final sos = _sos;
    final rawName = sos?.name.trim() ?? '';
    final name = rawName.isEmpty ? l10n.incoming_sos_someone : rawName;
    final distance = _liveDistanceM ?? sos?.distanceM;
    final reason = sos?.reason;
    final reasonText = reason == null
        ? null
        : sosReasonLabel(l10n, SosReason.fromApi(reason));
    final message = sos?.message;
    final white = theme.textTheme;

    return PopScope(
      canPop: true,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) return;
        _closed = true;
        _stopAlarm();
        _bus.dismiss(widget.sosId);
      },
      child: Scaffold(
        backgroundColor: _red,
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) => SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: (constraints.maxHeight - 36).clamp(
                    0.0,
                    double.infinity,
                  ),
                ),
                child: IntrinsicHeight(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Icon(Icons.sos, size: 80, color: Colors.white),
                      const SizedBox(height: 12),
                      Text(
                        l10n.incoming_sos_title(name),
                        key: const ValueKey('incoming-sos-title'),
                        textAlign: TextAlign.center,
                        style: white.headlineMedium?.copyWith(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      if (reasonText != null) ...[
                        const SizedBox(height: 8),
                        Text(
                          reasonText,
                          textAlign: TextAlign.center,
                          style: white.titleLarge?.copyWith(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                      if (message != null) ...[
                        const SizedBox(height: 8),
                        Text(
                          '„$message”',
                          textAlign: TextAlign.center,
                          style: white.titleMedium?.copyWith(
                            color: Colors.white,
                            fontStyle: FontStyle.italic,
                          ),
                        ),
                      ],
                      if (distance != null && (sos?.hasValidPosition ?? false)) ...[
                        const SizedBox(height: 12),
                        Text(
                          l10n.incoming_sos_distance(
                            formatSosDistance(distance, l10n.localeName),
                          ),
                          key: const ValueKey('incoming-sos-distance'),
                          textAlign: TextAlign.center,
                          style: white.titleMedium?.copyWith(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                      if (_resolved) ...[
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            l10n.incoming_sos_resolved(name),
                            key: const ValueKey('incoming-sos-resolved'),
                            textAlign: TextAlign.center,
                            style: white.titleMedium?.copyWith(
                              color: _red,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                      if (sos != null) ...[
                        const SizedBox(height: 16),
                        if (sos.hasValidPosition)
                          _CoordsRow(sos: sos, l10n: l10n)
                        else
                          Container(
                            key: const ValueKey('incoming-sos-no-location'),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 12,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                const Icon(
                                  Icons.location_off_outlined,
                                  color: Colors.white,
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  l10n.sos_no_location,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 20,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                      const Spacer(),
                      if (_status != null)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: Text(
                            _status!,
                            key: const ValueKey('incoming-sos-status'),
                            textAlign: TextAlign.center,
                            style: white.titleMedium?.copyWith(
                              color: Colors.white,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      if (sos != null && !_resolved) ...[
                        if (sos.hasValidPosition) ...[
                          _BigButton(
                            buttonKey: const ValueKey('incoming-sos-navigate'),
                            label: l10n.incoming_sos_navigate,
                            icon: Icons.directions_walk,
                            background: Colors.white,
                            foreground: _red,
                            onPressed: _busy ? null : _onNavigate,
                          ),
                          const SizedBox(height: 12),
                        ],
                        _BigButton(
                          buttonKey: const ValueKey('incoming-sos-coming'),
                          label: l10n.incoming_sos_coming,
                          icon: Icons.directions_run,
                          background: _darkRed,
                          foreground: Colors.white,
                          onPressed: _busy ? null : _onComing,
                        ),
                        const SizedBox(height: 12),
                        _BigButton(
                          buttonKey: const ValueKey('incoming-sos-call-112'),
                          label: l10n.sos_call_112,
                          icon: Icons.phone_in_talk,
                          background: _darkRed,
                          foreground: Colors.white,
                          outlined: true,
                          onPressed: () => unawaited(
                            ref.read(incomingSosDialerProvider)(
                              kEmergency112Phone,
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],
                      _BigButton(
                        buttonKey: const ValueKey('incoming-sos-seen'),
                        label: l10n.incoming_sos_seen,
                        icon: Icons.check,
                        background: Colors.transparent,
                        foreground: Colors.white,
                        outlined: true,
                        onPressed: _close,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _BigButton extends StatelessWidget {
  const _BigButton({
    required this.buttonKey,
    required this.label,
    required this.icon,
    required this.background,
    required this.foreground,
    required this.onPressed,
    this.outlined = false,
  });

  final Key buttonKey;
  final String label;
  final IconData icon;
  final Color background;
  final Color foreground;
  final VoidCallback? onPressed;
  final bool outlined;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 64,
      child: FilledButton.icon(
        key: buttonKey,
        style: FilledButton.styleFrom(
          backgroundColor: background,
          foregroundColor: foreground,
          disabledBackgroundColor: background.withValues(alpha: 0.6),
          disabledForegroundColor: foreground.withValues(alpha: 0.7),
          side: outlined
              ? const BorderSide(color: Colors.white, width: 2)
              : null,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          textStyle: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
        ),
        onPressed: onPressed,
        icon: Icon(icon, size: 28),
        label: Text(label),
      ),
    );
  }
}

class _CoordsRow extends StatelessWidget {
  const _CoordsRow({required this.sos, required this.l10n});

  final IncomingSos sos;
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    formatSosCoordPair(
                      sos.lat,
                      sos.lon,
                      localeName: l10n.localeName,
                    ),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ),
              IconButton(
                key: const ValueKey('incoming-sos-copy'),
                tooltip: l10n.sos_copy_coords,
                iconSize: 28,
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                onPressed: () async {
                  await Clipboard.setData(
                    ClipboardData(
                      text:
                          '${sos.lat.toStringAsFixed(5)}, ${sos.lon.toStringAsFixed(5)}',
                    ),
                  );
                  if (!context.mounted) return;
                  ScaffoldMessenger.maybeOf(context)
                    ?..hideCurrentSnackBar()
                    ..showSnackBar(
                      SnackBar(
                        content: Text(l10n.sos_copied),
                        duration: const Duration(seconds: 2),
                      ),
                    );
                },
                icon: const Icon(Icons.copy_rounded, color: Colors.white),
              ),
            ],
          ),
          if (sos.locationAgeSec != null) ...[
            const SizedBox(height: 4),
            SosLocationAgeBadge(ageSec: sos.locationAgeSec!, l10n: l10n),
          ],
        ],
      ),
    );
  }
}
