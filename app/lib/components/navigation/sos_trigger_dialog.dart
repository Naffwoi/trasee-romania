import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:maplibre/maplibre.dart' show Geographic;
import 'package:hiiko/components/navigation/rescue_coordinates_and_signal_card.dart';
import 'package:hiiko/components/navigation/sos_active_coords_block.dart';
import 'package:hiiko/components/navigation/sos_signal_card.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/emergency/salvamont_models.dart';
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/provider/foreground_position_stream_provider.dart'
    show LocationMarkerPosition;
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/util/emergency/phone_dialer.dart';
import 'package:hiiko/util/emergency/salvamont_resolver.dart';
import 'package:hiiko/util/navigation/dem_tile_grid.dart';

class SosTriggerSubmission {
  const SosTriggerSubmission({
    required this.reason,
    required this.message,
    required this.requesterName,
  });

  final SosReason reason;
  final String message;
  final String requesterName;
}

class SosSignalTarget {
  const SosSignalTarget({required this.lat, required this.lon, this.eleM});

  final double lat;
  final double lon;
  final double? eleM;
}

Future<SosTriggerSubmission?> showSosTriggerDialog(
  BuildContext context, {
  String initialName = '',
  bool isOnline = true,
  bool? isRo,
  NearestSalvamontResolution? salvamontResolution,
  ValueChanged<SalvamontPoint>? onRouteToSalvamont,
  double? userLat,
  double? userLon,
  double? userEle,
  double? userAccuracy,
  bool isApproximateLocation = false,
  String? approximateText,
  ValueListenable<LocationMarkerPosition?>? livePositionListenable,
  DemTileGrid? demGrid,
  List<Geographic> trailPoints = const <Geographic>[],
  ValueListenable<int>? nearbyPeerCount,
  DateTime? offlineSince,
  ValueChanged<SosSignalTarget>? onGoToSignal,
}) {
  return Navigator.of(context, rootNavigator: true).push<SosTriggerSubmission>(
    MaterialPageRoute<SosTriggerSubmission>(
      fullscreenDialog: true,
      builder: (ctx) => SosTriggerDialog(
        initialName: initialName,
        isOnline: isOnline,
        isRo: isRo,
        salvamontResolution: salvamontResolution,
        onRouteToSalvamont: onRouteToSalvamont,
        userLat: userLat,
        userLon: userLon,
        userEle: userEle,
        userAccuracy: userAccuracy,
        isApproximateLocation: isApproximateLocation,
        approximateText: approximateText,
        livePositionListenable: livePositionListenable,
        demGrid: demGrid,
        trailPoints: trailPoints,
        nearbyPeerCount: nearbyPeerCount,
        offlineSince: offlineSince,
        onGoToSignal: onGoToSignal,
      ),
    ),
  );
}

class SosTriggerDialog extends StatefulWidget {
  const SosTriggerDialog({
    super.key,
    this.initialName = '',
    this.isOnline = true,
    this.isRo,
    this.salvamontResolution,
    this.onRouteToSalvamont,
    this.userLat,
    this.userLon,
    this.userEle,
    this.userAccuracy,
    this.isApproximateLocation = false,
    this.approximateText,
    this.livePositionListenable,
    this.demGrid,
    this.trailPoints = const <Geographic>[],
    this.nearbyPeerCount,
    this.offlineSince,
    this.onGoToSignal,
  });

  final String initialName;
  final bool isOnline;
  final bool? isRo;
  final NearestSalvamontResolution? salvamontResolution;
  final ValueChanged<SalvamontPoint>? onRouteToSalvamont;
  final double? userLat;
  final double? userLon;
  final double? userEle;
  final double? userAccuracy;
  final bool isApproximateLocation;
  final String? approximateText;
  final ValueListenable<LocationMarkerPosition?>? livePositionListenable;
  final DemTileGrid? demGrid;
  final List<Geographic> trailPoints;
  final ValueListenable<int>? nearbyPeerCount;
  final DateTime? offlineSince;
  final ValueChanged<SosSignalTarget>? onGoToSignal;

  @override
  State<SosTriggerDialog> createState() => _SosTriggerDialogState();
}

class _SosTriggerDialogState extends State<SosTriggerDialog> {
  static const Color _charcoal = HiikoTokens.forest;
  static const Color _alertOrange = Color(0xFFE8590C);
  static const Color _emergencyRed = Color(0xFFC8261B);

  SosReason _reason = SosReason.lost;
  bool _detailsExpanded = false;
  final TextEditingController _messageController = TextEditingController();

  @override
  void dispose() {
    _messageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final liveListenable = widget.livePositionListenable;
    if (liveListenable != null) {
      return ValueListenableBuilder<LocationMarkerPosition?>(
        valueListenable: liveListenable,
        builder: (context, livePos, _) => _buildBody(context, livePos),
      );
    }
    return _buildBody(context, null);
  }

  String _offlineBadgeText(AppLocalizations l10n) {
    final since = widget.offlineSince;
    if (since != null) {
      final mins = DateTime.now().difference(since).inMinutes;
      if (mins >= 1) {
        return l10n.sos_no_signal_for(mins);
      }
    }
    return l10n.sos_no_signal;
  }

  Widget _buildBody(BuildContext context, LocationMarkerPosition? livePos) {
    final theme = Theme.of(context);
    final l10n = sosL10nOf(context, widget.isRo);
    final locatingText = l10n.sos_locating;
    final approximateText =
        widget.approximateText ?? l10n.sos_location_approximate;

    final effectiveLat = livePos?.latitude ?? widget.userLat;
    final effectiveLon = livePos?.longitude ?? widget.userLon;
    final effectiveAccuracy = livePos?.accuracy ?? widget.userAccuracy;
    final isApproximate = livePos == null && widget.isApproximateLocation;
    final hasLocation = effectiveLat != null && effectiveLon != null;

    SosTriggerSubmission buildSubmission() => SosTriggerSubmission(
      reason: _reason,
      message: _messageController.text.trim(),
      requesterName: widget.initialName.trim(),
    );

    final topContent = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SosHereCard(
          lat: effectiveLat,
          lon: effectiveLon,
          elevationM: widget.userEle,
          accuracyM: effectiveAccuracy,
          reasonRo: sosReasonLabel(l10n, _reason),
          demGrid: widget.demGrid,
          isApproximate: isApproximate,
          locatingText: locatingText,
          approximateText: approximateText,
        ),
        if (!widget.isOnline && hasLocation) ...[
          const SizedBox(height: 10),
          SosSignalCard(
            lat: effectiveLat,
            lon: effectiveLon,
            demGrid: widget.demGrid,
            trailPoints: widget.trailPoints,
            onGoToSignal: widget.onGoToSignal == null
                ? null
                : (target) {
                    if (Navigator.of(context).canPop()) {
                      Navigator.of(context).pop();
                    }
                    widget.onGoToSignal!(target);
                  },
          ),
        ],
        const SizedBox(height: 12),
        Text(
          l10n.sos_reason_title,
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final r in SosReason.values) _buildReasonChip(theme, l10n, r),
          ],
        ),
        const SizedBox(height: 8),
        InkWell(
          key: const ValueKey('sos-add-details-toggle'),
          borderRadius: BorderRadius.circular(10),
          onTap: () => setState(() => _detailsExpanded = !_detailsExpanded),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              children: [
                Icon(
                  _detailsExpanded
                      ? Icons.remove_circle_outline_rounded
                      : Icons.add_circle_outline_rounded,
                  size: 18,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    l10n.sos_add_details,
                    style: theme.textTheme.labelLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: theme.colorScheme.onSurface,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (_detailsExpanded) ...[
          const SizedBox(height: 4),
          TextField(
            key: const ValueKey('sos-details-input'),
            controller: _messageController,
            maxLength: 200,
            maxLines: 2,
            minLines: 1,
            textInputAction: TextInputAction.done,
            style: theme.textTheme.bodyMedium,
            decoration: InputDecoration(
              isDense: true,
              counterText: '',
              hintText: l10n.sos_details_hint,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
        ],
        const SizedBox(height: 10),
        FilledButton(
          key: const ValueKey('sos-broadcast-submit-btn'),
          style: FilledButton.styleFrom(
            backgroundColor: _alertOrange,
            foregroundColor: Colors.white,
            minimumSize: const Size.fromHeight(52),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
          ),
          onPressed: () => Navigator.of(context).pop(buildSubmission()),
          child: Text(
            l10n.sos_alert_nearby,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          l10n.sos_alert_nearby_body,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
            height: 1.3,
          ),
        ),
        if (widget.nearbyPeerCount != null)
          ValueListenableBuilder<int>(
            valueListenable: widget.nearbyPeerCount!,
            builder: (context, count, _) {
              if (count <= 0) return const SizedBox.shrink();
              return Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Row(
                  key: const ValueKey('sos-nearby-peers-line'),
                  children: [
                    const Icon(
                      Icons.bluetooth_connected_rounded,
                      size: 16,
                      color: Color(0xFF10B981),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        l10n.sos_nearby_phones(count),
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: theme.colorScheme.onSurface,
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        if (widget.salvamontResolution != null &&
            widget.salvamontResolution!.isMountainZone &&
            widget.salvamontResolution!.nearestBases.isNotEmpty) ...[
          const SizedBox(height: 10),
          SosNearestSalvamontCard(
            resolution: widget.salvamontResolution!,
            isRo: widget.isRo,
            onRouteToSalvamont: widget.onRouteToSalvamont == null
                ? null
                : (pt) {
                    if (Navigator.of(context).canPop()) {
                      Navigator.of(context).pop();
                    }
                    widget.onRouteToSalvamont!(pt);
                  },
          ),
        ],
      ],
    );

    final bottomContent = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: FilledButton(
                key: const ValueKey('sos-call-112-btn'),
                style: FilledButton.styleFrom(
                  backgroundColor: _emergencyRed,
                  foregroundColor: Colors.white,
                  minimumSize: const Size.fromHeight(60),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 10,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                onPressed: () {
                  unawaited(dialPhone(kEmergency112Phone));
                  // 112 first (P14): with no position the call is the action;
                  // the broadcast button still sends the SOS (S0-2).
                  if (hasLocation) {
                    Navigator.of(context).pop(buildSubmission());
                  }
                },
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.phone_in_talk, size: 20),
                      const SizedBox(width: 6),
                      Text(
                        l10n.sos_call_112,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton(
                key: const ValueKey('sos-call-salvamont-btn'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: theme.colorScheme.onSurface,
                  side: BorderSide(
                    color: theme.colorScheme.outline.withValues(alpha: 0.9),
                    width: 1.2,
                  ),
                  minimumSize: const Size.fromHeight(60),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                onPressed: () => dialPhone(kSalvamontNationalPhone),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        l10n.sos_salvamont_label,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      const Text(
                        kSalvamontNationalDisplay,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          l10n.sos_footer,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall?.copyWith(
            fontSize: 11.5,
            color: theme.colorScheme.onSurfaceVariant,
            height: 1.3,
          ),
        ),
      ],
    );

    return Scaffold(
      backgroundColor: theme.colorScheme.surface,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 6, bottom: 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          Text(
                            l10n.sos_screen_title,
                            style: theme.textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          if (!widget.isOnline)
                            Container(
                              key: const ValueKey('sos-offline-badge'),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color:
                                    theme.colorScheme.surfaceContainerHighest,
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                _offlineBadgeText(l10n),
                                style: theme.textTheme.labelSmall?.copyWith(
                                  fontWeight: FontWeight.w700,
                                  color: theme.colorScheme.onSurface,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    IconButton(
                      key: const ValueKey('sos-close-btn'),
                      tooltip: l10n.close,
                      constraints: const BoxConstraints(
                        minWidth: 48,
                        minHeight: 48,
                      ),
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close, size: 22),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    return SingleChildScrollView(
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          minHeight: constraints.maxHeight,
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            topContent,
                            Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: bottomContent,
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildReasonChip(
    ThemeData theme,
    AppLocalizations l10n,
    SosReason reason,
  ) {
    final selected = _reason == reason;
    return ChoiceChip(
      key: ValueKey('sos-reason-${reason.apiValue}'),
      label: Text(sosReasonLabel(l10n, reason)),
      selected: selected,
      showCheckmark: true,
      checkmarkColor: Colors.white,
      selectedColor: _charcoal,
      backgroundColor: theme.colorScheme.surface,
      side: BorderSide(color: selected ? _charcoal : theme.colorScheme.outline),
      labelStyle: TextStyle(
        color: selected ? Colors.white : theme.colorScheme.onSurface,
        fontWeight: FontWeight.w600,
      ),
      onSelected: (_) => setState(() => _reason = reason),
    );
  }
}
