import 'dart:async' show unawaited;
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/provider/compass_heading_stream_provider.dart';
import 'package:hiiko/provider/smart_outdoor_prefs_provider.dart'
    show smartOutdoorPrefsProvider;
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/format.dart';
import 'package:hiiko/util/map/heading_math.dart'
    show normalizeHeading, shortestAngleDelta;
import 'package:hiiko/util/navigation/eta_calculator.dart'
    show cardinalDirection;
import 'package:hiiko/util/navigation/peak_finder_engine.dart';
import 'package:hiiko/util/navigation/smart_outdoor_prefs_store.dart';

/// Compass accuracy (degrees) above which the peak list freezes and the
/// calibration hint shows: at 25° a label can sit on the neighbouring peak.
const double kPeakFinderBadAccuracyDeg = 25.0;

class PeakFinderSheet extends ConsumerStatefulWidget {
  const PeakFinderSheet({
    super.key,
    required this.panorama,
    required this.finder,
    required this.onSelectPeak,
    this.prefsStore,
    this.onSharePanorama,
  });

  /// Updated in place when the panorama is recomputed (terrain arrived, or
  /// the user moved > [kPeakFinderRecomputeMoveM]).
  final ValueListenable<HorizonPanorama> panorama;
  final OfflinePeakFinder finder;
  final ValueChanged<PeakEntryModel> onSelectPeak;

  /// Optional override store for compass calibration persistence (`I3-5`).
  final SmartOutdoorPrefsStore? prefsStore;

  /// Optional override share callback for testing offline PNG export (`I3-5`).
  final Future<void> Function(Uint8List pngBytes, String caption)?
  onSharePanorama;

  @override
  ConsumerState<PeakFinderSheet> createState() => _PeakFinderSheetState();
}

class _PeakFinderSheetState extends ConsumerState<PeakFinderSheet>
    with SingleTickerProviderStateMixin {
  final GlobalKey _panoramaBoundaryKey = GlobalKey();

  /// Persistent drag offset hydrated from [SmartOutdoorPrefsStore] (`I3-5`).
  double _manualOffsetDeg = 0.0;
  bool _userAdjustedOffset = false;
  bool _showSavedBadge = false;
  bool _exportBusy = false;

  /// Last heading with good accuracy; the view holds it while accuracy is bad.
  double? _lastGoodHeading;

  late final AnimationController _savedBadgeController =
      AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 1800),
      )..addStatusListener((status) {
        if (status == AnimationStatus.completed && mounted) {
          setState(() => _showSavedBadge = false);
        }
      });

  @override
  void initState() {
    super.initState();
    final injected = widget.prefsStore;
    if (injected != null) {
      unawaited(_hydrateInjectedOffset(injected));
    } else {
      final initial = ref
          .read(smartOutdoorPrefsProvider)
          .peakFinderCompassOffsetDeg;
      if (initial != null && initial.isFinite) {
        _manualOffsetDeg = normalizeSignedOffsetDeg(initial);
      }
      ref.listenManual<double?>(
        smartOutdoorPrefsProvider.select((p) => p.peakFinderCompassOffsetDeg),
        (_, stored) {
          if (!mounted || _userAdjustedOffset) return;
          if (stored != null && stored.isFinite) {
            final normalized = normalizeSignedOffsetDeg(stored);
            if (_manualOffsetDeg != normalized) {
              setState(() => _manualOffsetDeg = normalized);
            }
          }
        },
      );
    }
  }

  @override
  void dispose() {
    _savedBadgeController.dispose();
    super.dispose();
  }

  Future<void> _hydrateInjectedOffset(SmartOutdoorPrefsStore store) async {
    try {
      final prefs = await store.load();
      if (!mounted || _userAdjustedOffset) return;
      final stored = prefs.peakFinderCompassOffsetDeg;
      if (stored != null && stored.isFinite) {
        setState(() {
          _manualOffsetDeg = normalizeSignedOffsetDeg(stored);
        });
      }
    } catch (_) {
      // Fall back to 0° if preferences cannot be read.
    }
  }

  Future<void> _persistOffset(double? offsetDeg) async {
    SmartOutdoorPrefs transform(SmartOutdoorPrefs cur) => offsetDeg == null
        ? cur.copyWith(clearPeakFinderCompassOffsetDeg: true)
        : cur.copyWith(
            peakFinderCompassOffsetDeg: double.parse(
              normalizeSignedOffsetDeg(offsetDeg).toStringAsFixed(2),
            ),
          );
    try {
      final injected = widget.prefsStore;
      if (injected != null) {
        await injected.update(transform);
      } else {
        await ref.read(smartOutdoorPrefsProvider.notifier).update(transform);
      }
    } catch (_) {}
  }

  void _handleDragEnd() {
    final normalized = normalizeSignedOffsetDeg(_manualOffsetDeg);
    final disableAnimations =
        MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    setState(() {
      _userAdjustedOffset = true;
      _manualOffsetDeg = normalized;
      _showSavedBadge = true;
    });
    if (!disableAnimations) {
      _savedBadgeController.forward(from: 0.0);
    }
    unawaited(_persistOffset(normalized));
  }

  void _handleResetOffset() {
    _savedBadgeController.stop();
    setState(() {
      _userAdjustedOffset = true;
      _manualOffsetDeg = 0.0;
      _showSavedBadge = false;
    });
    unawaited(_persistOffset(null));
  }

  Future<void> _handleExportPanorama({
    required HorizonPanorama panorama,
    required List<VisiblePeakResult> visible,
  }) async {
    if (_exportBusy) return;
    setState(() => _exportBusy = true);
    try {
      final boundary =
          _panoramaBoundaryKey.currentContext?.findRenderObject()
              as RenderRepaintBoundary?;
      if (boundary == null) return;
      final image = await boundary.toImage(pixelRatio: 2.0);
      ByteData? byteData;
      try {
        byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      } finally {
        image.dispose();
      }
      if (byteData == null) return;
      final pngBytes = byteData.buffer.asUint8List();
      final caption = formatPanoramaCaption(
        visible.isNotEmpty ? visible.first : panorama.standingOnPeak,
        panorama.observerEleM,
      );
      if (widget.onSharePanorama != null) {
        await widget.onSharePanorama!(pngBytes, caption);
        return;
      }
      final tempDir = await getTemporaryDirectory();
      final out = File(
        '${tempDir.path}/peak_panorama_${DateTime.now().millisecondsSinceEpoch}.png',
      );
      await out.writeAsBytes(pngBytes, flush: true);
      await SharePlus.instance.share(
        ShareParams(
          files: <XFile>[XFile(out.path, mimeType: 'image/png')],
          text: caption,
        ),
      );
    } catch (_) {
      // Degrade gracefully offline or in headless test environments.
    } finally {
      if (mounted) setState(() => _exportBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final compassStream = ref.watch(liveCompassProvider);
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    final l10n = AppLocalizations.of(context)!;

    return ValueListenableBuilder<HorizonPanorama>(
      valueListenable: widget.panorama,
      builder: (context, panorama, _) {
        return StreamBuilder<CompassHeadingReading?>(
          stream: compassStream,
          builder: (context, snap) {
            final reading = snap.data;
            final accuracy = reading?.accuracy;
            final badAccuracy =
                reading != null &&
                (accuracy == null || accuracy > kPeakFinderBadAccuracyDeg);
            if (reading != null && !badAccuracy) {
              _lastGoodHeading = reading.heading;
            }
            final heading = badAccuracy
                ? (_lastGoodHeading ?? reading.heading)
                : (reading?.heading ?? 0.0);
            final centerDeg = normalizeHeading(heading + _manualOffsetDeg);
            final visible = widget.finder.selectViewportPeaks(
              panorama,
              centerDeg,
            );
            final onPeak = panorama.standingOnPeak;
            final caption = formatPanoramaCaption(
              visible.isNotEmpty ? visible.first : onPeak,
              panorama.observerEleM,
            );

            return SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(12),
                child: Material(
                  key: const ValueKey('peak-finder-sheet'),
                  color: tokens.surfaceCard,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(20),
                    side: BorderSide(
                      color: tokens.hairlineBorder,
                      width: tokens.borderWidth,
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.landscape_outlined,
                                    size: 18,
                                    color: tokens.actionPrimary,
                                  ),
                                  const SizedBox(width: 8),
                                  Flexible(
                                    child: Text(
                                      l10n.peak_finder_title,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.titleSmall
                                          ?.copyWith(
                                            fontFamily: HiikoTokens.fontFamily,
                                            fontWeight: FontWeight.w800,
                                            color: tokens.inkPrimary,
                                          ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: tokens.actionPrimary,
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: Text(
                                      '${centerDeg.round() % 360}° ${cardinalDirection(centerDeg)}',
                                      style: HiikoTokens.numbers.copyWith(
                                        color: tokens.onActionPrimary,
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  key: const ValueKey(
                                    'peak-finder-export-btn',
                                  ),
                                  tooltip: l10n.peakFinderExportPanorama,
                                  visualDensity: VisualDensity.compact,
                                  onPressed: _exportBusy
                                      ? null
                                      : () => _handleExportPanorama(
                                          panorama: panorama,
                                          visible: visible,
                                        ),
                                  icon: Icon(
                                    Icons.ios_share_rounded,
                                    size: 18,
                                    color: tokens.inkPrimary,
                                  ),
                                ),
                                IconButton(
                                  key: const ValueKey('peak-finder-close-btn'),
                                  tooltip: l10n.close,
                                  visualDensity: VisualDensity.compact,
                                  onPressed: () =>
                                      Navigator.of(context).pop(),
                                  icon: Icon(
                                    Icons.close_rounded,
                                    size: 18,
                                    color: tokens.inkSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                        if (onPeak != null) ...[
                          const SizedBox(height: 4),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: Text(
                              l10n.peak_finder_on_peak(onPeak.name, onPeak.ele),
                              style: HiikoTokens.numbers.merge(
                                theme.textTheme.bodySmall?.copyWith(
                                  fontFamily: HiikoTokens.fontFamily,
                                  fontWeight: FontWeight.w600,
                                  color: tokens.inkSecondary,
                                ),
                              ),
                            ),
                          ),
                        ],
                        if (badAccuracy) ...[
                          const SizedBox(height: 6),
                          Row(
                            key: const ValueKey('peak-finder-calibrate-hint'),
                            children: [
                              Icon(
                                Icons.explore_off_outlined,
                                size: 16,
                                color: tokens.statusDanger,
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  l10n.compass_calibrate_hint,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    fontFamily: HiikoTokens.fontFamily,
                                    color: tokens.statusDanger,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                        if (_showSavedBadge ||
                            _manualOffsetDeg.abs() >= 0.05) ...[
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  _showSavedBadge
                                      ? l10n.peakFinderCalibrationSaved(
                                          formatDecimal(
                                            _manualOffsetDeg,
                                            maxDecimals: 1,
                                            fixedDecimals: true,
                                            locale: l10n.localeName,
                                          ),
                                        )
                                      : '${_manualOffsetDeg >= 0 ? '+' : ''}${formatDecimal(_manualOffsetDeg, maxDecimals: 1, fixedDecimals: true, locale: l10n.localeName)}°',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: HiikoTokens.numbers.merge(
                                    theme.textTheme.labelSmall?.copyWith(
                                      fontFamily: HiikoTokens.fontFamily,
                                      fontWeight: FontWeight.w700,
                                      color: tokens.actionPrimary,
                                    ),
                                  ),
                                ),
                              ),
                              TextButton(
                                key: const ValueKey(
                                  'peak-finder-reset-offset-btn',
                                ),
                                style: TextButton.styleFrom(
                                  foregroundColor: tokens.actionPrimary,
                                  visualDensity: VisualDensity.compact,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 2,
                                  ),
                                  minimumSize: const Size(48, 28),
                                ),
                                onPressed: _handleResetOffset,
                                child: Text(
                                  'Reset 0°',
                                  style: HiikoTokens.numbers.copyWith(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                        const SizedBox(height: 8),
                        GestureDetector(
                          key: const ValueKey('peak-finder-panorama-boundary'),
                          onHorizontalDragUpdate: (d) => setState(() {
                            _userAdjustedOffset = true;
                            _manualOffsetDeg = normalizeSignedOffsetDeg(
                              _manualOffsetDeg - d.delta.dx * 0.3,
                            );
                          }),
                          onHorizontalDragEnd: (_) => _handleDragEnd(),
                          child: RepaintBoundary(
                            key: _panoramaBoundaryKey,
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(12),
                              child: Container(
                                height: 155,
                                width: double.infinity,
                                color: HiikoTokens.darkBackground,
                                child: Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    CustomPaint(
                                      painter: _HorizonPainter(
                                        panorama: panorama,
                                        centerDeg: centerDeg,
                                        peaks: visible,
                                      ),
                                    ),
                                    Positioned(
                                      right: 8,
                                      bottom: 6,
                                      child: IgnorePointer(
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 6,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            color: Colors.black.withValues(
                                              alpha: 0.52,
                                            ),
                                            borderRadius: BorderRadius.circular(
                                              6,
                                            ),
                                          ),
                                          child: Text(
                                            caption,
                                            style: HiikoTokens.numbers.copyWith(
                                              color: HiikoTokens.darkTextSecondary,
                                              fontSize: 9.5,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxHeight: 165),
                          child: ListView.separated(
                            shrinkWrap: true,
                            itemCount: visible.length,
                            separatorBuilder: (_, _) => Divider(
                              height: 1,
                              color: tokens.hairlineBorder,
                            ),
                            itemBuilder: (ctx, i) {
                              final vp = visible[i];
                              final unverified =
                                  vp.visibility == PeakVisibility.unverified
                                  ? ' · ${l10n.peak_unverified}'
                                  : '';
                              return ListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                title: Text(
                                  vp.peak.name,
                                  style: TextStyle(
                                    fontFamily: HiikoTokens.fontFamily,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 13,
                                    color: tokens.inkPrimary,
                                  ),
                                ),
                                subtitle: Text(
                                  '${vp.peak.ele} m · ${formatDistance(vp.distanceM)} · ${vp.bearingDeg.round()}° ${vp.cardinal}$unverified',
                                  style: HiikoTokens.numbers.copyWith(
                                    fontSize: 11.5,
                                    color: tokens.inkSecondary,
                                  ),
                                ),
                                trailing: Text(
                                  l10n.peak_finder_show_on_map,
                                  style: TextStyle(
                                    fontFamily: HiikoTokens.fontFamily,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: tokens.actionPrimary,
                                  ),
                                ),
                                onTap: () {
                                  Navigator.of(context).pop();
                                  widget.onSelectPeak(vp.peak);
                                },
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }
}

class _HorizonPainter extends CustomPainter {
  _HorizonPainter({
    required this.panorama,
    required this.centerDeg,
    required this.peaks,
  });

  final HorizonPanorama panorama;
  final double centerDeg;
  final List<VisiblePeakResult> peaks;
  static const double _fov = kPeakFinderFovDeg;

  void _paintBand(Canvas canvas, Size size, Float32List arr, Color color) {
    final path = Path()..moveTo(0, size.height);
    for (var x = 0.0; x <= size.width; x += 2.0) {
      final az = normalizeHeading(
        centerDeg - _fov / 2.0 + (x / size.width) * _fov,
      );
      final bin = (az * 2.0).round().clamp(0, 719);
      final y = size.height - ((arr[bin] + 8.0) / 34.0) * (size.height - 24.0);
      path.lineTo(x, y);
    }
    path
      ..lineTo(size.width, size.height)
      ..close();
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  void paint(Canvas canvas, Size size) {
    _paintBand(
      canvas,
      size,
      panorama.farDeg,
      HiikoTokens.cabinet.withValues(alpha: 0.28),
    );
    _paintBand(
      canvas,
      size,
      panorama.midDeg,
      HiikoTokens.forest.withValues(alpha: 0.45),
    );
    _paintBand(
      canvas,
      size,
      panorama.nearDeg,
      HiikoTokens.darkSurfaceElevated.withValues(alpha: 0.85),
    );

    final horizonY = size.height - (8.0 / 34.0) * (size.height - 24.0);
    canvas.drawLine(
      Offset(0, horizonY),
      Offset(size.width, horizonY),
      Paint()
        ..color = HiikoTokens.darkTextSecondary.withValues(alpha: 0.24)
        ..strokeWidth = 1.0,
    );

    final stemPaint = Paint()
      ..color = HiikoTokens.darkPrimary.withValues(alpha: 0.78)
      ..strokeWidth = 1.2;
    for (final vp in peaks) {
      final rel = shortestAngleDelta(centerDeg, vp.bearingDeg);
      final px = ((rel + _fov / 2.0) / _fov) * size.width;
      final py =
          (size.height -
                  ((vp.elevationAngleDeg + 8.0) / 34.0) * (size.height - 24.0))
              .clamp(38.0, size.height - 12.0);
      final labelTop = vp.tier == 1 ? 6.0 : 20.0;
      canvas.drawLine(
        Offset(px, py),
        Offset(px, labelTop + 12.0),
        stemPaint,
      );

      final tp = TextPainter(
        text: TextSpan(
          text: '${vp.peak.name} ${vp.peak.ele}m',
          style: HiikoTokens.numbers.copyWith(
            color: HiikoTokens.darkInk,
            fontSize: 9.5,
            fontWeight: FontWeight.w700,
          ),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout(maxWidth: 110);
      final labelX = (px - tp.width / 2.0).clamp(
        4.0,
        (size.width - tp.width - 4.0).clamp(4.0, double.infinity),
      );
      tp.paint(canvas, Offset(labelX, labelTop));
    }
  }

  @override
  bool shouldRepaint(covariant _HorizonPainter old) =>
      (old.centerDeg - centerDeg).abs() > 0.25 ||
      !identical(old.panorama, panorama) ||
      old.peaks.length != peaks.length;
}
