import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/live/trail_environment_models.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/format.dart';

class TrailEnvironmentSection extends ConsumerStatefulWidget {
  final String trailId;
  final DateTime? arriveAt;
  final double? topEle;
  final double? topLat;
  final double? topLon;
  final TrailEnvironmentPayload? initialData;
  final DateTime Function()? clock;
  final VoidCallback? onTapHourly;
  final bool showOuterCard;

  const TrailEnvironmentSection({
    super.key,
    required this.trailId,
    this.arriveAt,
    this.topEle,
    this.topLat,
    this.topLon,
    this.initialData,
    this.clock,
    this.onTapHourly,
    this.showOuterCard = true,
  });

  @override
  ConsumerState<TrailEnvironmentSection> createState() =>
      _TrailEnvironmentSectionState();
}

class _TrailEnvironmentSectionState
    extends ConsumerState<TrailEnvironmentSection> {
  TrailEnvironmentPayload? _data;

  int _requestSeq = 0;
  int _selectedDayIndex = 0;

  /// Rounds down to 10 minutes (UTC) so a rebuild in a new minute neither
  /// changes the request key nor refetches.
  static DateTime? _bucket(DateTime? t) {
    if (t == null) return null;
    final u = t.toUtc();
    return DateTime.utc(u.year, u.month, u.day, u.hour, (u.minute ~/ 10) * 10);
  }

  static bool _sameArrival(DateTime? a, DateTime? b) =>
      _bucket(a) == _bucket(b);

  @override
  void initState() {
    super.initState();
    _data = widget.initialData;
    if (_data == null) {
      _load();
    }
  }

  @override
  void didUpdateWidget(covariant TrailEnvironmentSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialData != null && widget.initialData != oldWidget.initialData) {
      setState(() {
        _data = widget.initialData;
        _selectedDayIndex = 0;
      });
      return;
    }
    if (oldWidget.trailId != widget.trailId ||
        !_sameArrival(oldWidget.arriveAt, widget.arriveAt) ||
        oldWidget.topEle != widget.topEle ||
        oldWidget.topLat != widget.topLat ||
        oldWidget.topLon != widget.topLon) {
      _load();
    }
  }

  Future<void> _load() async {
    if (widget.trailId.isEmpty) return;
    final seq = ++_requestSeq;
    try {
      final qp = <String, dynamic>{};
      if (widget.arriveAt != null) {
        qp['arriveAt'] = _bucket(widget.arriveAt)!.toIso8601String();
      }
      if (widget.topEle != null && widget.topEle!.isFinite) {
        qp['topEle'] = widget.topEle!.toStringAsFixed(1);
      }
      if (widget.topLat != null &&
          widget.topLon != null &&
          widget.topLat!.isFinite &&
          widget.topLon!.isFinite) {
        qp['topLat'] = widget.topLat!.toStringAsFixed(6);
        qp['topLon'] = widget.topLon!.toStringAsFixed(6);
      }

      final res = await ref
          .read(apiProvider)
          .get<Map<String, dynamic>>(
            '/live/trail/${widget.trailId}/environment',
            queryParameters: qp.isEmpty ? null : qp,
          );
      if (mounted && seq == _requestSeq && res.data != null) {
        setState(() {
          _data = TrailEnvironmentPayload.fromJson(res.data!);
          _selectedDayIndex = 0;
        });
      }
    } catch (_) {}
  }

  static String _extractHhMm(String raw) {
    final match = RegExp(r'T(\d{2}:\d{2})').firstMatch(raw);
    if (match != null) return match.group(1)!;
    final plain = RegExp(r'^(\d{2}:\d{2})').firstMatch(raw.trim());
    if (plain != null) return plain.group(1)!;
    final parsed = DateTime.tryParse(raw);
    if (parsed != null) {
      final local = parsed.toLocal();
      return '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
    }
    return raw;
  }

  static String _formatShortDay(
    String rawDate,
    String locale,
    int index,
    AppLocalizations l10n,
  ) {
    if (index == 0) return l10n.trail_weather_today;
    final dt = DateTime.tryParse(rawDate);
    if (dt == null) return rawDate;
    final raw = DateFormat.E(locale).format(dt).replaceAll('.', '').trim();
    if (raw.isEmpty) return rawDate;
    return raw[0].toUpperCase() + raw.substring(1);
  }

  static bool _isSnowWeatherCode(int code) =>
      (code >= 71 && code <= 77) || code == 85 || code == 86;

  static IconData _weatherIcon(int code) {
    if (code == 0) return Icons.wb_sunny_outlined;
    if (code <= 3) return Icons.cloud_outlined;
    if (code == 45 || code == 48) return Icons.dehaze_rounded;
    if ((code >= 51 && code <= 67) || (code >= 80 && code <= 82)) {
      return Icons.grain_rounded;
    }
    if ((code >= 71 && code <= 77) || code == 85 || code == 86) {
      return Icons.ac_unit_outlined;
    }
    if (code >= 95) return Icons.thunderstorm_outlined;
    return Icons.cloud_outlined;
  }

  static String _formatRatio(double ratio, {String? locale}) {
    return formatDecimal(ratio, maxDecimals: 1, locale: locale);
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    if (data == null ||
        (data.weather == null &&
            data.gorgeFlood?.warning != true &&
            data.hazards.isEmpty)) {
      return const SizedBox.shrink();
    }
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final rawLocale = Localizations.maybeLocaleOf(context) ?? const Locale('ro');
    final supported = AppLocalizations.supportedLocales.any(
      (l) => l.languageCode == rawLocale.languageCode,
    );
    final effectiveLocale = supported
        ? Locale(rawLocale.languageCode)
        : const Locale('ro');
    final l10n =
        AppLocalizations.of(context) ?? lookupAppLocalizations(effectiveLocale);
    final localeStr = effectiveLocale.toString();
    final w = data.weather;

    final maxShownWind = w == null
        ? 0.0
        : <double>[
            w.ridgeWindPeakKmh,
            if (w.atArrival != null) ...[
              w.atArrival!.ridgeWindKmh,
              w.atArrival!.ridgeGustKmh,
            ] else ...[
              w.ridgeWindNowKmh,
              w.ridgeGustNowKmh,
            ],
          ].reduce((a, b) => a > b ? a : b);
    final ridgeDanger =
        w?.ridgeWindSeverity == 'danger' || maxShownWind >= 85.0;
    final ridgeWarning =
        !ridgeDanger &&
        w != null &&
        (w.ridgeWindSeverity != 'none' || maxShownWind >= 60.0);
    final ridgeColor = ridgeDanger
        ? tokens.statusDanger
        : ridgeWarning
        ? tokens.statusWarning
        : tokens.inkPrimary;

    String? ridgePrimaryLine;
    String? ridgeLaterLine;
    if (w != null) {
      final hasNewRidgeFields =
          (w.atArrival != null && w.atArrival!.ridgeGustKmh > 0) ||
          w.ridgeWindNowKmh > 0 ||
          w.ridgeGustNowKmh > 0 ||
          w.ridgeWindPeakTime.trim().isNotEmpty;
      if (hasNewRidgeFields) {
        if (w.atArrival != null) {
          ridgePrimaryLine = l10n.trail_weather_ridge_now(
            _extractHhMm(w.atArrival!.time),
            w.atArrival!.ridgeWindKmh.round(),
            w.atArrival!.ridgeGustKmh.round(),
          );
        } else {
          final now = (widget.clock ?? DateTime.now)();
          final localNow = now.isUtc ? now.toLocal() : now;
          final hourLabel = '${localNow.hour.toString().padLeft(2, '0')}:00';
          ridgePrimaryLine = l10n.trail_weather_ridge_now(
            hourLabel,
            w.ridgeWindNowKmh.round(),
            w.ridgeGustNowKmh.round(),
          );
        }
        if (w.ridgeWindPeakTime.trim().isNotEmpty) {
          ridgeLaterLine = l10n.trail_weather_ridge_later(
            _extractHhMm(w.ridgeWindPeakTime),
            w.ridgeWindPeakKmh.round(),
          );
        }
      } else {
        ridgePrimaryLine = l10n.trail_weather_ridge_wind(
          w.ridgeWindPeakKmh.round(),
        );
      }
    }

    final hasBadges =
        (w != null && w.thunderstormRisk) ||
        data.gorgeFlood?.warning == true ||
        data.hazards.isNotEmpty;

    final days = w?.daily.take(7).toList(growable: false) ?? const [];
    final safeSelected = days.isEmpty
        ? 0
        : _selectedDayIndex.clamp(0, days.length - 1);

    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.showOuterCard)
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  l10n.trail_weather_title,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontFamily: HiikoTokens.fontFamily,
                    fontWeight: FontWeight.w700,
                    color: tokens.inkPrimary,
                  ),
                ),
              ),
              if (widget.onTapHourly != null)
                InkWell(
                  key: const ValueKey('trail-weather-hourly-link'),
                  onTap: widget.onTapHourly,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Text(
                      l10n.trail_weather_hourly_link,
                      style: theme.textTheme.labelLarge?.copyWith(
                        fontFamily: HiikoTokens.fontFamily,
                        color: tokens.actionPrimary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                )
              else if (w != null)
                Flexible(
                  child: Text(
                    '${w.elevationM.round()} m · ${w.temperatureC.round()}° (${l10n.trail_weather_feels_like(w.apparentTempC.round())})',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: tokens.inkSecondary,
                    ),
                  ),
                ),
            ],
          ),
        if (days.isNotEmpty) ...[
          if (widget.showOuterCard) const SizedBox(height: 12),
          Row(
            children: [
              for (var i = 0; i < days.length; i++) ...[
                if (i > 0) const SizedBox(width: 4),
                if (days.length >= 5)
                  Expanded(
                    child: _DailyStripCell(
                      key: ValueKey('trail-weather-day-$i'),
                      dayLabel: _formatShortDay(
                        days[i].date,
                        localeStr,
                        i,
                        l10n,
                      ),
                      icon: _weatherIcon(days[i].weatherCode),
                      tMax: days[i].tMaxC.round(),
                      tMin: days[i].hasMinTemp ? days[i].tMinC.round() : null,
                      selected: i == safeSelected,
                      tokens: tokens,
                      isDark: isDark,
                      onTap: () => setState(() => _selectedDayIndex = i),
                    ),
                  )
                else
                  _DailyStripCell(
                    key: ValueKey('trail-weather-day-$i'),
                    width: 48,
                    dayLabel: _formatShortDay(
                      days[i].date,
                      localeStr,
                      i,
                      l10n,
                    ),
                    icon: _weatherIcon(days[i].weatherCode),
                    tMax: days[i].tMaxC.round(),
                    tMin: days[i].hasMinTemp ? days[i].tMinC.round() : null,
                    selected: i == safeSelected,
                    tokens: tokens,
                    isDark: isDark,
                    onTap: () => setState(() => _selectedDayIndex = i),
                  ),
              ],
            ],
          ),
        ],
        if (w != null) ...[
          const SizedBox(height: 10),
          if (w.atArrival != null) ...[
            Text(
              l10n.trail_weather_at_top(
                _extractHhMm(w.atArrival!.time),
                w.atArrival!.temperatureC.round(),
                w.atArrival!.precipProbability,
              ),
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
                color: tokens.inkPrimary,
              ),
            ),
            const SizedBox(height: 4),
          ],
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Icon(
                  Icons.air_rounded,
                  size: 14,
                  color: ridgeColor,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      ridgePrimaryLine!,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: ridgeColor,
                        fontWeight: (ridgeDanger || ridgeWarning)
                            ? FontWeight.w700
                            : FontWeight.w500,
                      ),
                    ),
                    if (ridgeLaterLine != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        ridgeLaterLine,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: ridgeColor,
                          fontWeight: (ridgeDanger || ridgeWarning)
                              ? FontWeight.w700
                              : FontWeight.w500,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          if (w.sunset != null && w.sunset!.trim().isNotEmpty) ...[
            const SizedBox(height: 4),
            Row(
              children: [
                Icon(
                  Icons.wb_twilight_rounded,
                  size: 14,
                  color: tokens.inkSecondary,
                ),
                const SizedBox(width: 6),
                Text(
                  l10n.trail_weather_sunset(_extractHhMm(w.sunset!)),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: tokens.inkSecondary,
                  ),
                ),
              ],
            ),
          ],
          if (w.rain3dMm != null && w.rain3dMm! >= 5.0) ...[
            const SizedBox(height: 4),
            Builder(
              builder: (context) {
                final isSnow =
                    w.temperatureC <= 0.0 ||
                    (w.atArrival != null &&
                        (w.atArrival!.temperatureC <= 0.0 ||
                            _isSnowWeatherCode(w.atArrival!.weatherCode))) ||
                    (days.isNotEmpty &&
                        (days.first.tMaxC <= 0.0 ||
                            _isSnowWeatherCode(days.first.weatherCode)));
                final color =
                    isSnow ? tokens.actionPrimary : tokens.statusWarning;
                return Row(
                  children: [
                    Icon(
                      isSnow
                          ? Icons.ac_unit_outlined
                          : Icons.water_drop_outlined,
                      size: 14,
                      color: color,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        isSnow
                            ? l10n.trail_weather_snow_3d(w.rain3dMm!.round())
                            : l10n.trail_weather_mud(w.rain3dMm!.round()),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: color,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ],
        ],
        if (hasBadges) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              if (w != null && w.thunderstormRisk)
                _AlertBadge(
                  icon: Icons.thunderstorm_outlined,
                  text: l10n.trail_weather_storm,
                  danger: false,
                  tokens: tokens,
                ),
              if (data.gorgeFlood?.warning == true)
                _AlertBadge(
                  icon: Icons.water_outlined,
                  text: l10n.trail_weather_gorge(
                    _formatRatio(
                      data.gorgeFlood!.ratioToMedian,
                      locale: l10n.localeName,
                    ),
                  ),
                  danger: data.gorgeFlood!.severity == 'danger',
                  tokens: tokens,
                ),
              for (final hz in data.hazards)
                _AlertBadge(
                  icon: hz.hazardType == 'wildfire'
                      ? Icons.local_fire_department_outlined
                      : Icons.park_outlined,
                  text: hz.title,
                  danger: hz.severity == 'danger',
                  tokens: tokens,
                ),
            ],
          ),
        ],
      ],
    );

    if (!widget.showOuterCard) {
      return content;
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: tokens.surfaceCard,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: tokens.hairlineBorder,
          width: tokens.borderWidth,
        ),
      ),
      child: content,
    );
  }
}

class _DailyStripCell extends StatelessWidget {
  const _DailyStripCell({
    super.key,
    this.width,
    required this.dayLabel,
    required this.icon,
    required this.tMax,
    required this.tMin,
    required this.selected,
    required this.tokens,
    required this.isDark,
    required this.onTap,
  });

  final double? width;
  final String dayLabel;
  final IconData icon;
  final int tMax;
  final int? tMin;
  final bool selected;
  final OutdoorTokens tokens;
  final bool isDark;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final pillBg = selected
        ? (tokens.isSunMode
              ? tokens.surfaceElevated
              : (isDark ? HiikoTokens.darkSurfaceElevated : HiikoTokens.mint))
        : Colors.transparent;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        width: width,
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
        decoration: BoxDecoration(
          color: pillBg,
          borderRadius: BorderRadius.circular(14),
          border: (selected && tokens.isSunMode)
              ? Border.all(
                  color: tokens.hairlineBorder,
                  width: tokens.borderWidth,
                )
              : null,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              dayLabel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: HiikoTokens.fontFamily,
                fontSize: 12,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: selected ? tokens.actionPrimary : tokens.inkSecondary,
              ),
            ),
            const SizedBox(height: 6),
            Icon(
              icon,
              size: 20,
              color: tokens.inkPrimary,
            ),
            const SizedBox(height: 6),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                '$tMax°',
                maxLines: 1,
                softWrap: false,
                style: HiikoTokens.numbers.copyWith(
                  fontWeight: FontWeight.w700,
                  fontSize: 15,
                  color: tokens.inkPrimary,
                ),
              ),
            ),
            if (tMin != null) ...[
              const SizedBox(height: 2),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  '$tMin°',
                  maxLines: 1,
                  softWrap: false,
                  style: HiikoTokens.numbers.copyWith(
                    fontWeight: FontWeight.w500,
                    fontSize: 13,
                    color: tokens.inkSecondary,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _AlertBadge extends StatelessWidget {
  final IconData icon;
  final String text;
  final bool danger;
  final OutdoorTokens tokens;

  const _AlertBadge({
    required this.icon,
    required this.text,
    required this.danger,
    required this.tokens,
  });

  @override
  Widget build(BuildContext context) {
    final fg = danger ? tokens.statusDanger : tokens.statusWarning;
    final bg = fg.withValues(alpha: 0.12);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: fg),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              text,
              style: TextStyle(
                fontFamily: HiikoTokens.fontFamily,
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: fg,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
