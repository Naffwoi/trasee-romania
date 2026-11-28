import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:hiiko/components/route_planner/settings_tab.dart'
    show fitnessPaceProvider;
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/services/route_weather_timeline_service.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/format.dart';
import 'package:hiiko/util/navigation/dem_tile_grid.dart';
import 'package:hiiko/util/navigation/smart_outdoor_prefs_store.dart'
    show FitnessPaceLevel;

enum _DepartureMode { now, tomorrowMorning, custom }

/// Compact time-shifted weather and ridge-sunset strip showing 4 route
/// checkpoints (`Start`, `Mid`, `High point`, `Finish`) with departure time
/// controls and calm offline fallback (`J2-4`).
class RouteWeatherStrip extends ConsumerStatefulWidget {
  const RouteWeatherStrip({
    super.key,
    required this.points,
    this.service,
    this.dio,
    this.initialTimeline,
    this.paceLevel,
    this.baseDuration,
    this.segmentDurationsSeconds,
    this.isCycling = false,
    this.demGrid,
    this.clock,
    this.initialDepartureTime,
  });

  final List<WeatherPoint> points;
  final RouteWeatherTimelineService? service;
  final Dio? dio;
  final RouteWeatherTimeline? initialTimeline;
  final FitnessPaceLevel? paceLevel;
  final Duration? baseDuration;
  final List<double>? segmentDurationsSeconds;
  final bool isCycling;
  final DemTileGrid? demGrid;
  final WeatherClock? clock;
  final DateTime? initialDepartureTime;

  @override
  ConsumerState<RouteWeatherStrip> createState() => _RouteWeatherStripState();
}

class _RouteWeatherStripState extends ConsumerState<RouteWeatherStrip> {
  RouteWeatherTimeline? _timeline;
  late DateTime _departureTime;
  late _DepartureMode _mode;
  FitnessPaceLevel _activePace = FitnessPaceLevel.moderate;
  RouteWeatherTimelineService? _cachedService;
  int _requestSeq = 0;
  bool _initialized = false;

  DateTime _now() => (widget.clock ?? DateTime.now)();

  DateTime _tomorrowAt0700(DateTime refNow) {
    final tomorrow = refNow.add(const Duration(days: 1));
    return refNow.isUtc
        ? DateTime.utc(tomorrow.year, tomorrow.month, tomorrow.day, 7, 0)
        : DateTime(tomorrow.year, tomorrow.month, tomorrow.day, 7, 0);
  }

  @override
  void initState() {
    super.initState();
    final now = _now();
    if (widget.initialDepartureTime != null) {
      _departureTime = widget.initialDepartureTime!;
      _mode = _inferMode(_departureTime, now);
    } else {
      _departureTime = RouteWeatherTimelineService.defaultDepartureTime(now);
      _mode = now.hour >= 18
          ? _DepartureMode.tomorrowMorning
          : _DepartureMode.now;
    }
    _timeline = widget.initialTimeline;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    _activePace = _resolvePaceLevel(listen: false);
    if (_timeline == null && widget.points.length >= 2) {
      unawaited(_load());
    }
  }

  @override
  void didUpdateWidget(covariant RouteWeatherStrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.service != oldWidget.service ||
        widget.dio != oldWidget.dio ||
        widget.demGrid != oldWidget.demGrid) {
      _cachedService = null;
    }
    if (widget.initialTimeline != null &&
        widget.initialTimeline != oldWidget.initialTimeline) {
      setState(() => _timeline = widget.initialTimeline);
      return;
    }
    final departureChanged =
        widget.initialDepartureTime != oldWidget.initialDepartureTime &&
        widget.initialDepartureTime != null;
    if (departureChanged) {
      final now = _now();
      _departureTime = widget.initialDepartureTime!;
      _mode = _inferMode(_departureTime, now);
    }
    final nextPace = _resolvePaceLevel(listen: false);
    if (departureChanged ||
        !listEquals(oldWidget.points, widget.points) ||
        oldWidget.baseDuration != widget.baseDuration ||
        oldWidget.isCycling != oldWidget.isCycling ||
        oldWidget.demGrid != widget.demGrid ||
        nextPace != _activePace) {
      _activePace = nextPace;
      if (widget.points.length >= 2) {
        unawaited(_load());
      } else {
        setState(() => _timeline = null);
      }
    }
  }

  _DepartureMode _inferMode(DateTime dep, DateTime now) {
    final tom07 = _tomorrowAt0700(now);
    if (dep.year == tom07.year &&
        dep.month == tom07.month &&
        dep.day == tom07.day &&
        dep.hour == 7 &&
        dep.minute == 0) {
      return _DepartureMode.tomorrowMorning;
    }
    if (dep.difference(now).abs() <= const Duration(minutes: 2)) {
      return _DepartureMode.now;
    }
    return _DepartureMode.custom;
  }

  bool get _hasProviderScope =>
      context.findAncestorWidgetOfExactType<UncontrolledProviderScope>() !=
      null;

  FitnessPaceLevel _resolvePaceLevel({required bool listen}) {
    if (widget.paceLevel != null) return widget.paceLevel!;
    if (!_hasProviderScope) return FitnessPaceLevel.moderate;
    return listen ? ref.watch(fitnessPaceProvider) : ref.read(fitnessPaceProvider);
  }

  Dio? _tryResolveDio() {
    if (widget.dio != null) return widget.dio;
    if (!_hasProviderScope) return null;
    try {
      return ref.read(apiProvider);
    } catch (_) {
      return null;
    }
  }

  Future<void> _load() async {
    if (widget.points.length < 2) return;
    final seq = ++_requestSeq;
    final pace = _activePace;

    final injectedService = widget.service;
    if (injectedService != null) {
      final res = await injectedService.buildTimeline(
        points: widget.points,
        departureTime: _departureTime,
        paceLevel: pace,
        baseDuration: widget.baseDuration,
        segmentDurationsSeconds: widget.segmentDurationsSeconds,
        isCycling: widget.isCycling,
        demGrid: widget.demGrid,
      );
      if (mounted && seq == _requestSeq) {
        setState(() => _timeline = res);
      }
      return;
    }

    final dio = _tryResolveDio();
    if (dio == null) {
      final offline = RouteWeatherTimelineService(
        clock: widget.clock,
        demGrid: widget.demGrid,
      ).buildOfflineTimeline(
        points: widget.points,
        departureTime: _departureTime,
        paceLevel: pace,
        baseDuration: widget.baseDuration,
        segmentDurationsSeconds: widget.segmentDurationsSeconds,
        isCycling: widget.isCycling,
        demGrid: widget.demGrid,
      );
      if (mounted && seq == _requestSeq) {
        setState(() => _timeline = offline);
      }
      return;
    }

    final service = _cachedService ??= RouteWeatherTimelineService(
      dio: dio,
      clock: widget.clock,
      demGrid: widget.demGrid,
    );
    final res = await service.buildTimeline(
      points: widget.points,
      departureTime: _departureTime,
      paceLevel: pace,
      baseDuration: widget.baseDuration,
      segmentDurationsSeconds: widget.segmentDurationsSeconds,
      isCycling: widget.isCycling,
      demGrid: widget.demGrid,
    );
    if (mounted && seq == _requestSeq) {
      setState(() => _timeline = res);
    }
  }

  Future<void> _selectNow() async {
    final now = _now();
    setState(() {
      _mode = _DepartureMode.now;
      _departureTime = now;
    });
    await _load();
  }

  Future<void> _selectTomorrowMorning() async {
    final target = _tomorrowAt0700(_now());
    setState(() {
      _mode = _DepartureMode.tomorrowMorning;
      _departureTime = target;
    });
    await _load();
  }

  Future<void> _pickDepartureTime() async {
    final initial = TimeOfDay.fromDateTime(_departureTime);
    final picked = await showTimePicker(context: context, initialTime: initial);
    if (picked == null || !mounted) return;
    final base = _departureTime;
    final updated = base.isUtc
        ? DateTime.utc(base.year, base.month, base.day, picked.hour, picked.minute)
        : DateTime(base.year, base.month, base.day, picked.hour, picked.minute);
    setState(() {
      _mode = _DepartureMode.custom;
      _departureTime = updated;
    });
    await _load();
  }

  static String _hhMm(DateTime dt) => formatClock(dt);

  static IconData _weatherIcon(int code) {
    if (code == 0) return Icons.wb_sunny_outlined;
    if (code <= 3) return Icons.wb_cloudy_outlined;
    if (code == 45 || code == 48) return Icons.dehaze_rounded;
    if ((code >= 51 && code <= 67) || (code >= 80 && code <= 82)) {
      return Icons.water_drop_outlined;
    }
    if ((code >= 71 && code <= 77) || code == 85 || code == 86) {
      return Icons.ac_unit_rounded;
    }
    if (code >= 95) return Icons.bolt_rounded;
    return Icons.wb_cloudy_outlined;
  }

  static String _checkpointLabel(AppLocalizations l10n, String key) {
    switch (key) {
      case 'start':
        return l10n.routeWeatherCheckpointStart;
      case 'mid':
        return l10n.routeWeatherCheckpointMid;
      case 'peak':
        return l10n.routeWeatherCheckpointPeak;
      case 'finish':
        return l10n.routeWeatherCheckpointFinish;
      default:
        return key;
    }
  }

  static AppLocalizations _resolveL10n(BuildContext context) {
    final rawLocale = Localizations.maybeLocaleOf(context) ?? const Locale('ro');
    final supported = AppLocalizations.supportedLocales.any(
      (l) => l.languageCode == rawLocale.languageCode,
    );
    final effectiveLocale = supported
        ? Locale(rawLocale.languageCode)
        : const Locale('ro');
    return AppLocalizations.of(context) ??
        lookupAppLocalizations(effectiveLocale);
  }

  @override
  Widget build(BuildContext context) {
    if (_hasProviderScope && widget.paceLevel == null) {
      ref.listen<FitnessPaceLevel>(fitnessPaceProvider, (_, next) {
        if (mounted && next != _activePace) {
          _activePace = next;
          unawaited(_load());
        }
      });
    }

    final timeline = _timeline;
    if (widget.points.length < 2 && timeline == null) {
      return const SizedBox.shrink();
    }
    if (timeline == null) {
      return const SizedBox.shrink();
    }

    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    final l10n = _resolveL10n(context);
    final isRo =
        (Localizations.maybeLocaleOf(context)?.languageCode ?? 'ro') == 'ro';

    final nowChipLabel = isRo ? 'Acum' : 'Now';
    final tomorrowChipLabel = isRo ? 'Mâine 07:00' : 'Tomorrow 07:00';
    final pickTimeLabel = _mode == _DepartureMode.custom
        ? _hhMm(_departureTime)
        : (isRo ? 'Alege ora' : 'Pick time');

    return Container(
      key: const ValueKey('route-weather-strip'),
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: tokens.hairlineBorder.withValues(alpha: 0.45),
          width: tokens.borderWidth,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.schedule_outlined,
                size: 16,
                color: tokens.inkSecondary,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  l10n.routeWeatherTitle,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: tokens.inkPrimary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              ChoiceChip(
                key: const ValueKey('route-weather-chip-now'),
                label: Text(nowChipLabel),
                selected: _mode == _DepartureMode.now,
                visualDensity: VisualDensity.compact,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                onSelected: (_) => unawaited(_selectNow()),
              ),
              ChoiceChip(
                key: const ValueKey('route-weather-chip-tomorrow'),
                label: Text(tomorrowChipLabel),
                selected: _mode == _DepartureMode.tomorrowMorning,
                visualDensity: VisualDensity.compact,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                onSelected: (_) => unawaited(_selectTomorrowMorning()),
              ),
              ActionChip(
                key: const ValueKey('route-weather-chip-pick-time'),
                avatar: const Icon(Icons.access_time_rounded, size: 14),
                label: Text(pickTimeLabel),
                visualDensity: VisualDensity.compact,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                onPressed: () => unawaited(_pickDepartureTime()),
              ),
            ],
          ),
          if (timeline.isOfflineFallback) ...[
            const SizedBox(height: 10),
            Container(
              key: const ValueKey('route-weather-offline-banner'),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: tokens.surfaceElevated,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: tokens.hairlineBorder,
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.cloud_off_rounded,
                    size: 15,
                    color: tokens.inkSecondary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      l10n.routeWeatherOfflineFallback,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: tokens.inkPrimary,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (timeline.checkpoints.isNotEmpty) ...[
            const SizedBox(height: 10),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = 0; i < timeline.checkpoints.length; i++) ...[
                      if (i > 0) const SizedBox(width: 8),
                      _CheckpointCard(
                        checkpoint: timeline.checkpoints[i],
                        label: _checkpointLabel(
                          l10n,
                          timeline.checkpoints[i].labelKey,
                        ),
                        l10n: l10n,
                        isRo: isRo,
                        hhMm: _hhMm,
                        weatherIcon: _weatherIcon,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _CheckpointCard extends StatelessWidget {
  const _CheckpointCard({
    required this.checkpoint,
    required this.label,
    required this.l10n,
    required this.isRo,
    required this.hhMm,
    required this.weatherIcon,
  });

  final RouteWeatherCheckpoint checkpoint;
  final String label;
  final AppLocalizations l10n;
  final bool isRo;
  final String Function(DateTime) hhMm;
  final IconData Function(int) weatherIcon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final dangerSunset = checkpoint.isAfterRidgeSunset;

    final cardBg = dangerSunset
        ? (isDark ? const Color(0xFF451A1A) : const Color(0xFFFDECEA))
        : (tokens.isSunMode
              ? tokens.surfaceElevated
              : theme.colorScheme.surface);
    final cardBorder = dangerSunset
        ? tokens.statusDanger.withValues(alpha: 0.7)
        : tokens.hairlineBorder.withValues(alpha: 0.45);
    final hasOnlineWeather = checkpoint.temperatureC != null;

    return Container(
      key: ValueKey('route-weather-card-${checkpoint.labelKey}'),
      width: 132,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: cardBorder,
          width: dangerSunset ? 1.5 : tokens.borderWidth,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelMedium?.copyWith(
              fontWeight: FontWeight.w700,
              color: dangerSunset ? tokens.statusDanger : tokens.inkPrimary,
            ),
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              Text(
                hhMm(checkpoint.estimatedTime),
                style: tabularMetricStyle(
                  theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: dangerSunset
                            ? tokens.statusDanger
                            : tokens.inkPrimary,
                      ) ??
                      const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  formatElevation(checkpoint.elevationM),
                  textAlign: TextAlign.end,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: tabularMetricStyle(
                    theme.textTheme.labelSmall?.copyWith(
                          color: tokens.inkSecondary,
                        ) ??
                        const TextStyle(),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          if (hasOnlineWeather) ...[
            Row(
              children: [
                Icon(
                  weatherIcon(checkpoint.weatherCode ?? 0),
                  size: 16,
                  color: tokens.inkPrimary,
                ),
                const SizedBox(width: 4),
                Text(
                  '${checkpoint.temperatureC!.round()}°C',
                  style: tabularMetricStyle(
                    theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: tokens.inkPrimary,
                        ) ??
                        const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                FaIcon(
                  FontAwesomeIcons.wind,
                  size: 10,
                  color: tokens.inkSecondary,
                ),
                const SizedBox(width: 3),
                Expanded(
                  child: Text(
                    '${(checkpoint.windKmh ?? 0).round()} km/h',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: tabularMetricStyle(
                      theme.textTheme.labelSmall?.copyWith(
                            fontSize: 10.5,
                            color: tokens.inkSecondary,
                          ) ??
                          const TextStyle(fontSize: 10.5),
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                Icon(
                  Icons.water_drop_outlined,
                  size: 11,
                  color: tokens.inkSecondary,
                ),
                const SizedBox(width: 2),
                Text(
                  '${checkpoint.precipProbabilityPct ?? 0}%',
                  style: tabularMetricStyle(
                    theme.textTheme.labelSmall?.copyWith(
                          fontSize: 10.5,
                          color: tokens.inkSecondary,
                        ) ??
                        const TextStyle(fontSize: 10.5),
                  ),
                ),
              ],
            ),
          ],
          if (dangerSunset) ...[
            if (hasOnlineWeather) const SizedBox(height: 6),
            Container(
              key: ValueKey('route-weather-sunset-danger-${checkpoint.labelKey}'),
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
              decoration: BoxDecoration(
                color: tokens.statusDanger.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.wb_twilight_rounded,
                    size: 12,
                    color: tokens.statusDanger,
                  ),
                  const SizedBox(width: 4),
                  Flexible(
                    child: Text(
                      checkpoint.ridgeSunset != null
                          ? l10n.trail_weather_sunset(
                              hhMm(checkpoint.ridgeSunset!),
                            )
                          : (isRo ? 'După apus' : 'After sunset'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: tokens.statusDanger,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ] else if (!hasOnlineWeather && checkpoint.ridgeSunset != null) ...[
            Row(
              children: [
                Icon(
                  Icons.wb_twilight_rounded,
                  size: 13,
                  color: tokens.inkSecondary,
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    l10n.trail_weather_sunset(hhMm(checkpoint.ridgeSunset!)),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(
                      fontSize: 10.5,
                      color: tokens.inkSecondary,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
