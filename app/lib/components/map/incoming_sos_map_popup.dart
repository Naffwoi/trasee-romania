import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hiiko/components/navigation/sos_banner_and_dialog.dart'
    show sosL10nOf, sosReasonLabel;
import 'package:hiiko/models/live/trail_live_models.dart' show SosReason;
import 'package:hiiko/routes/incoming_sos_screen.dart';
import 'package:hiiko/services/sos/incoming_sos_bus.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/util/live/eta_to_me.dart';

String _cardinalFromBearing(double bearingDeg, {required bool isRo}) {
  final normalized = ((bearingDeg % 360.0) + 360.0) % 360.0;
  final index = ((normalized + 22.5) ~/ 45) % 8;
  const roDirs = ['N', 'NE', 'E', 'SE', 'S', 'SV', 'V', 'NV'];
  const enDirs = ['N', 'NE', 'E', 'SE', 'S', 'SW', 'W', 'NW'];
  return isRo ? roDirs[index] : enDirs[index];
}

/// Non-modal floating top card alerting nearby hikers of an incoming SOS
/// (RD5-2). Mounted in `HiikoLayout` so it stays visible across tab
/// switches (`Hartă`, `Comunitate`, `Eu`) and can ONLY be dismissed via
/// "Nu pot ajuta acum". Uses solid [HiikoTokens.sos] with no blur layer so
/// Android MapLibre hybrid composition stays crisp.
class IncomingSosMapPopup extends ConsumerStatefulWidget {
  const IncomingSosMapPopup({super.key, this.onOpenSos});

  /// Optional test seam invoked when the user taps "Vezi pe hartă" or
  /// "Pot ajuta". Defaults to pushing [IncomingSosScreen.location].
  final ValueChanged<IncomingSos>? onOpenSos;

  @override
  ConsumerState<IncomingSosMapPopup> createState() =>
      _IncomingSosMapPopupState();
}

class _IncomingSosMapPopupState extends ConsumerState<IncomingSosMapPopup> {
  String? _loadedPosForId;
  DevicePosition? _userPos;

  void _ensureUserPositionLoaded(String sosId) {
    if (_loadedPosForId == sosId) return;
    _loadedPosForId = sosId;
    unawaited(_loadUserPosition(sosId));
  }

  Future<void> _loadUserPosition(String sosId) async {
    try {
      final pos = await ref.read(incomingSosLastPositionProvider)();
      if (!mounted || _loadedPosForId != sosId) return;
      setState(() => _userPos = pos);
    } catch (_) {
      // Best-effort distance/direction enrichment only.
    }
  }

  void _openSos(BuildContext context, IncomingSos sos) {
    if (widget.onOpenSos != null) {
      widget.onOpenSos!(sos);
      return;
    }
    final router = GoRouter.maybeOf(context);
    if (router != null) {
      unawaited(router.push<void>(IncomingSosScreen.location(sos.id)));
      return;
    }
    unawaited(
      Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (_) => IncomingSosScreen(sosId: sos.id),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bus = ref.watch(incomingSosBusProvider);
    return ListenableBuilder(
      listenable: bus,
      builder: (context, _) {
        final sos = bus.current;
        if (sos == null) return const SizedBox.shrink();
        _ensureUserPositionLoaded(sos.id);

        final l10n = sosL10nOf(context, null);
        final theme = Theme.of(context);
        final isRo = l10n.localeName.toLowerCase().startsWith('ro');
        final rawName = sos.name.trim();
        final name = rawName.isEmpty ? l10n.incoming_sos_someone : rawName;
        final reasonText = sos.reason == null
            ? null
            : sosReasonLabel(l10n, SosReason.fromApi(sos.reason));

        final pos = _userPos;
        final liveDistM = (pos != null && sos.hasValidPosition)
            ? sosDistanceMeters(pos.lat, pos.lon, sos.lat, sos.lon)
            : null;
        final distanceM = liveDistM ?? sos.distanceM;
        final bearingDeg = (pos != null && sos.hasValidPosition)
            ? bearingBetweenDegrees(pos.lat, pos.lon, sos.lat, sos.lon)
            : null;
        final cardinal = bearingDeg != null
            ? _cardinalFromBearing(bearingDeg, isRo: isRo)
            : null;

        final detailParts = <String>[
          name,
          ?reasonText,
          if (distanceM != null)
            formatSosDistance(distanceM, l10n.localeName),
          ?cardinal,
        ];

        return Material(
          key: const ValueKey('incoming-sos-map-popup'),
          color: HiikoTokens.sos,
          elevation: 8,
          shadowColor: Colors.black.withValues(alpha: 0.35),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: Colors.white.withValues(alpha: 0.24)),
          ),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Padding(
                      padding: EdgeInsets.only(top: 1),
                      child: Icon(
                        Icons.sos_rounded,
                        color: Colors.white,
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            l10n.sos_incoming_popup_title,
                            style: theme.textTheme.titleSmall?.copyWith(
                              color: Colors.white,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            detailParts.join(' · '),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: Colors.white.withValues(alpha: 0.95),
                              fontWeight: FontWeight.w700,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final helpBtn = FilledButton(
                      key: const ValueKey('incoming-sos-popup-help-btn'),
                      style: FilledButton.styleFrom(
                        backgroundColor: Colors.white,
                        foregroundColor: HiikoTokens.sos,
                        minimumSize: const Size(0, 48),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: () => _openSos(context, sos),
                      child: Text(
                        l10n.sos_incoming_popup_can_help,
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    );
                    final mapBtn = OutlinedButton(
                      key: const ValueKey('incoming-sos-popup-map-btn'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        side: BorderSide(
                          color: Colors.white.withValues(alpha: 0.8),
                        ),
                        minimumSize: const Size(0, 48),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: () => _openSos(context, sos),
                      child: Text(
                        l10n.sos_incoming_popup_view_map,
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    );
                    final dismissBtn = TextButton(
                      key: const ValueKey('incoming-sos-popup-dismiss-btn'),
                      style: TextButton.styleFrom(
                        foregroundColor: Colors.white,
                        minimumSize: const Size.fromHeight(48),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: () => bus.dismiss(sos.id),
                      child: Text(
                        l10n.sos_incoming_popup_cannot_help,
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    );

                    final stackActions = constraints.maxWidth < 310;
                    return Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (stackActions) ...[
                          helpBtn,
                          const SizedBox(height: 8),
                          mapBtn,
                        ] else
                          Row(
                            children: [
                              Expanded(child: helpBtn),
                              const SizedBox(width: 8),
                              Expanded(child: mapBtn),
                            ],
                          ),
                        const SizedBox(height: 4),
                        dismissBtn,
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
