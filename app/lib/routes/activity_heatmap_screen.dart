import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:maplibre/maplibre.dart' as ml;
import 'package:hiiko/components/base/hiiko_page_header.dart';
import 'package:hiiko/components/base/platform_view_pop_guard.dart';
import 'package:hiiko/components/me/carpathian_passport_sheet.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/map_style_json_provider.dart';
import 'package:hiiko/provider/region/tile_proxy_provider.dart';
import 'package:hiiko/services/journal/activity_heatmap_aggregator.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/format.dart';
import 'package:hiiko/util/journal/massifs.dart';
import 'package:hiiko/util/map/romania_bounds.dart';
import 'package:hiiko/util/region/proxy_style_rewriter.dart';

/// Personal, strictly device-local Romania hike heatmap & 32-massif Carpathian
/// Passport explorer (`I4-3`, `DI-14`).
class ActivityHeatmapScreen extends ConsumerStatefulWidget {
  const ActivityHeatmapScreen({
    super.key,
    this.initialData,
  });

  /// Optional pre-computed data seam for tests; defaults to
  /// [activityHeatmapProvider] when `null`.
  final ActivityHeatmapData? initialData;

  @override
  ConsumerState<ActivityHeatmapScreen> createState() =>
      _ActivityHeatmapScreenState();
}

class _ActivityHeatmapScreenState extends ConsumerState<ActivityHeatmapScreen>
    with PlatformViewPopGuard<ActivityHeatmapScreen> {
  static const String _heatmapSourceId = 'personal-heatmap-source';
  static const String _heatmapLayerId = 'personal-heatmap-lines';
  static const String _massifsSourceId = 'carpathian-passport-massifs-source';
  static const String _massifsLayerId = 'carpathian-passport-massifs-circles';

  ml.MapController? _controller;
  ml.StyleController? _pendingStyle;
  ml.MapOptions? _mapOptions;
  String? _lastStyleJson;
  ActivityHeatmapData? _lastRenderedData;

  static String _colorToHex(Color c) {
    final r = (c.r * 255.0).round().clamp(0, 255).toRadixString(16).padLeft(2, '0');
    final g = (c.g * 255.0).round().clamp(0, 255).toRadixString(16).padLeft(2, '0');
    final b = (c.b * 255.0).round().clamp(0, 255).toRadixString(16).padLeft(2, '0');
    return '#$r$g$b';
  }

  String? _composeStyle(String? baseJson) {
    if (baseJson == null) return null;
    try {
      final decoded = jsonDecode(baseJson) as Map<String, dynamic>;
      final offlineStyle = rewriteStyleForProxy(
        decoded,
        proxyBaseUrl: ref.read(tileProxyBaseUrlProvider),
        dark:
            effectiveBrightness(ref.read(themeModeProvider)) == Brightness.dark,
      );
      return jsonEncode(offlineStyle);
    } catch (_) {
      return null;
    }
  }

  Future<void> _syncHeatmapLayers(
    ml.StyleController style,
    ActivityHeatmapData data,
    OutdoorTokens tokens,
  ) async {
    try {
      await style.removeLayer(_heatmapLayerId);
    } catch (_) {}
    try {
      await style.removeSource(_heatmapSourceId);
    } catch (_) {}
    try {
      await style.removeLayer(_massifsLayerId);
    } catch (_) {}
    try {
      await style.removeSource(_massifsSourceId);
    } catch (_) {}

    final lineColorHex = _colorToHex(tokens.actionPrimary);
    final doneColorHex = _colorToHex(tokens.statusSafe);
    final todoColorHex = _colorToHex(tokens.inkSecondary);

    await style.addSource(
      ml.GeoJsonSource(
        id: _heatmapSourceId,
        data: data.toGeoJsonString(),
      ),
    );
    await style.addLayer(
      ml.LineStyleLayer(
        id: _heatmapLayerId,
        sourceId: _heatmapSourceId,
        layout: const <String, Object>{
          'line-cap': 'round',
          'line-join': 'round',
        },
        paint: <String, Object>{
          'line-color': lineColorHex,
          'line-opacity': 0.45,
          'line-width': <Object>[
            'interpolate',
            <Object>['linear'],
            <Object>['get', 'density'],
            1,
            3.2,
            3,
            5.5,
          ],
        },
      ),
    );

    final massifFeatures = <Map<String, dynamic>>[];
    for (final entry in data.passport.entries) {
      final anchor = entry.massif.anchors.firstOrNull;
      if (anchor == null) continue;
      massifFeatures.add(<String, dynamic>{
        'type': 'Feature',
        'properties': <String, dynamic>{
          'id': entry.massif.id,
          'name': entry.massif.name,
          'done': entry.isCompleted ? 1 : 0,
        },
        'geometry': <String, dynamic>{
          'type': 'Point',
          'coordinates': <double>[anchor.lon, anchor.lat],
        },
      });
    }

    await style.addSource(
      ml.GeoJsonSource(
        id: _massifsSourceId,
        data: jsonEncode(<String, dynamic>{
          'type': 'FeatureCollection',
          'features': massifFeatures,
        }),
      ),
    );
    await style.addLayer(
      ml.CircleStyleLayer(
        id: _massifsLayerId,
        sourceId: _massifsSourceId,
        paint: <String, Object>{
          'circle-radius': <Object>[
            'case',
            <Object>['==', <Object>['get', 'done'], 1],
            7.5,
            5.0,
          ],
          'circle-color': <Object>[
            'case',
            <Object>['==', <Object>['get', 'done'], 1],
            doneColorHex,
            todoColorHex,
          ],
          'circle-stroke-color': '#ffffff',
          'circle-stroke-width': 1.5,
        },
      ),
    );
  }

  void _handleMapClick(
    BuildContext context,
    ml.Geographic point,
    ActivityHeatmapData data,
  ) {
    final massifs = <dynamic>[
      for (final e in data.passport.entries) e.massif,
    ];
    final tapped = massifFor(
      point.lat,
      point.lon,
      massifs: massifs.cast(),
      maxDistanceM: 28000.0,
    );
    if (tapped == null) return;
    CarpathianPassportSheet.show(
      context,
      passport: data.passport,
      initialMassifId: tapped.id,
    );
  }

  void _popScreen(BuildContext context) {
    final router = GoRouter.maybeOf(context);
    if (router != null && router.canPop()) {
      router.pop();
      return;
    }
    Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('ro'));
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);

    final AsyncValue<ActivityHeatmapData> dataAsync = widget.initialData != null
        ? AsyncData<ActivityHeatmapData>(widget.initialData!)
        : ref.watch(activityHeatmapProvider);

    String? styleJson;
    if (widget.initialData == null) {
      try {
        final baseJson = ref.watch(mapStyleJsonProvider).value;
        final composed = _composeStyle(baseJson);
        if (composed != null) _lastStyleJson = composed;
        styleJson = _lastStyleJson;
      } catch (_) {
        styleJson = null;
      }
    }

    return Scaffold(
      appBar: HiikoPageHeader(
        onBack: () => _popScreen(context),
        titleText: l10n.activityHeatmapTitle,
      ),
      body: dataAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (err, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(err.toString(), textAlign: TextAlign.center),
          ),
        ),
        data: (data) {
          if (!identical(_lastRenderedData, data) &&
              _controller?.style != null) {
            _lastRenderedData = data;
            _syncHeatmapLayers(_controller!.style!, data, tokens).ignore();
          }

          return Stack(
            children: [
              Positioned.fill(
                child: (platformViewPopping || styleJson == null)
                    ? ColoredBox(
                        key: const ValueKey('activity-heatmap-map-placeholder'),
                        color: theme.colorScheme.surfaceContainerLowest,
                      )
                    : _buildMapLibre(context, styleJson, data, tokens),
              ),
              Positioned(
                top: 12,
                left: 14,
                right: 14,
                child: _HeatmapFloatingSummaryCard(
                  data: data,
                  onOpenPassport: ({String? massifId}) =>
                      CarpathianPassportSheet.show(
                        context,
                        passport: data.passport,
                        initialMassifId: massifId,
                      ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildMapLibre(
    BuildContext context,
    String styleJson,
    ActivityHeatmapData data,
    OutdoorTokens tokens,
  ) {
    _mapOptions ??= ml.MapOptions(
      initStyle: styleJson,
      initCenter: const ml.Geographic(lat: 45.9, lon: 25.0),
      initZoom: 6.1,
      minZoom: kRomaniaMinZoom,
      maxBounds: romaniaCameraBounds(),
      gestures: const ml.MapGestures.all(),
      androidForegroundLoadColor: Theme.of(context).colorScheme.surface,
      androidTextureMode: false,
      androidMode: ml.AndroidPlatformViewMode.hc,
    );

    return ml.MapLibreMap(
      options: _mapOptions!,
      onMapCreated: (controller) {
        _controller = controller;
        final pending = _pendingStyle;
        if (pending != null) {
          _pendingStyle = null;
          _lastRenderedData = data;
          _syncHeatmapLayers(pending, data, tokens).ignore();
        }
      },
      onStyleLoaded: (style) {
        if (_controller == null) {
          _pendingStyle = style;
          return;
        }
        _lastRenderedData = data;
        _syncHeatmapLayers(style, data, tokens).ignore();
      },
      onEvent: (event) {
        if (event is ml.MapEventClick) {
          _handleMapClick(context, event.point, data);
        }
      },
    );
  }
}

class _HeatmapFloatingSummaryCard extends StatelessWidget {
  const _HeatmapFloatingSummaryCard({
    required this.data,
    required this.onOpenPassport,
  });

  final ActivityHeatmapData data;
  final void Function({String? massifId}) onOpenPassport;

  @override
  Widget build(BuildContext context) {
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('ro'));
    final tokens = OutdoorTokens.of(context);
    final done = data.passport.completedCount;
    final total = data.passport.totalMassifs > 0
        ? data.passport.totalMassifs
        : 32;

    return Material(
      key: const ValueKey('activity-heatmap-summary-card'),
      elevation: 3,
      color: tokens.surfaceElevated.withValues(alpha: 0.95),
      borderRadius: BorderRadius.circular(18),
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: tokens.hairlineBorder,
            width: tokens.borderWidth,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: _SummaryMetric(
                    value: formatDistance(data.totalKm * 1000),
                    label: 'DISTANȚĂ',
                    tokens: tokens,
                  ),
                ),
                Expanded(
                  child: _SummaryMetric(
                    value: '+${formatElevation(data.totalElevationGainM)}',
                    label: 'URCARE D+',
                    tokens: tokens,
                  ),
                ),
                Expanded(
                  child: InkWell(
                    key: const ValueKey('activity-heatmap-open-passport-btn'),
                    borderRadius: BorderRadius.circular(10),
                    onTap: () => onOpenPassport(),
                    child: _SummaryMetric(
                      value: '$done / $total',
                      label: 'MASIVE',
                      tokens: tokens,
                      highlight: true,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            SizedBox(
              height: 30,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: data.passport.entries.length + 1,
                separatorBuilder: (_, _) => const SizedBox(width: 6),
                itemBuilder: (ctx, i) {
                  if (i == 0) {
                    return ActionChip(
                      visualDensity: VisualDensity.compact,
                      avatar: Icon(
                        Icons.workspace_premium_rounded,
                        size: 15,
                        color: tokens.statusSafe,
                      ),
                      label: Text(
                        l10n.carpathianPassportTitle(done),
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      onPressed: () => onOpenPassport(),
                    );
                  }
                  final entry = data.passport.entries[i - 1];
                  return ActionChip(
                    key: ValueKey('heatmap-massif-chip-${entry.massif.id}'),
                    visualDensity: VisualDensity.compact,
                    backgroundColor: entry.isCompleted
                        ? tokens.statusSafe.withValues(alpha: 0.14)
                        : null,
                    label: Text(
                      entry.massif.name,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: entry.isCompleted
                            ? FontWeight.w700
                            : FontWeight.w500,
                      ),
                    ),
                    onPressed: () => onOpenPassport(massifId: entry.massif.id),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SummaryMetric extends StatelessWidget {
  const _SummaryMetric({
    required this.value,
    required this.label,
    required this.tokens,
    this.highlight = false,
  });

  final String value;
  final String label;
  final OutdoorTokens tokens;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            value,
            style: tabularMetricStyle(
              TextStyle(
                color: highlight ? tokens.statusSafe : tokens.inkPrimary,
                fontSize: 16,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          style: TextStyle(
            color: tokens.inkSecondary,
            fontSize: 9.5,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.5,
          ),
        ),
      ],
    );
  }
}
