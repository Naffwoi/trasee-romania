import 'package:flutter/material.dart';
import 'package:maplibre/maplibre.dart' as ml;
import 'package:hiiko/components/live/report_category_icon.dart';
import 'package:hiiko/models/live/trail_live_models.dart';

/// Diameter of non-interactive live report markers on the Explore map.
const double kSelectedTrailReportMarkerSize = 40.0;

/// Accessible hit-box diameter when live report markers accept tap callbacks.
const double kSelectedTrailReportTapSize = 48.0;

/// Builds [ml.Marker] overlays for a selected trail's currently visible live
/// reports using [ReportCategoryIcon] and the hiiko non-SOS-red palette.
List<ml.Marker> selectedTrailReportMarkers(
  List<TrailReportModel> reports, {
  DateTime? now,
  bool isDark = false,
  ValueChanged<TrailReportModel>? onReportTap,
}) {
  final ts = now ?? DateTime.now();
  final visible = reports
      .where(
        (r) =>
            r.isVisibleAt(ts) &&
            r.lat.isFinite &&
            r.lon.isFinite &&
            !(r.lat == 0.0 && r.lon == 0.0),
      )
      .toList(growable: false);
  if (visible.isEmpty) return const <ml.Marker>[];

  final dim = onReportTap != null
      ? kSelectedTrailReportTapSize
      : kSelectedTrailReportMarkerSize;

  return <ml.Marker>[
    for (final report in visible)
      _buildReportMarker(
        report,
        isDark: isDark,
        dim: dim,
        onReportTap: onReportTap,
      ),
  ];
}

ml.Marker _buildReportMarker(
  TrailReportModel report, {
  required bool isDark,
  required double dim,
  ValueChanged<TrailReportModel>? onReportTap,
}) {
  final palette = reportCategoryPalette(report.category, isDark: isDark);
  final borderColor = reportCategoryAccentColor(
    report.category,
    isDark: isDark,
  );
  final badge = Opacity(
    opacity: report.isDryOrClosed ? 0.65 : 1.0,
    child: Container(
      width: 38,
      height: 38,
      decoration: BoxDecoration(
        color: palette.bg,
        shape: BoxShape.circle,
        border: Border.all(color: borderColor, width: 2.5),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.25),
            blurRadius: 4,
            offset: const Offset(0, 1),
          ),
        ],
      ),
      alignment: Alignment.center,
      child: ReportCategoryIcon(
        category: report.category,
        size: 19,
        withWell: false,
        isDark: isDark,
      ),
    ),
  );

  final Widget child = onReportTap != null
      ? GestureDetector(
          key: ValueKey('selected-trail-report-marker-${report.id}'),
          behavior: HitTestBehavior.opaque,
          onTap: () => onReportTap(report),
          child: SizedBox(
            width: dim,
            height: dim,
            child: Center(child: badge),
          ),
        )
      : SizedBox(
          key: ValueKey('selected-trail-report-marker-${report.id}'),
          width: dim,
          height: dim,
          child: Center(child: badge),
        );

  return ml.Marker(
    point: ml.Geographic(lat: report.lat, lon: report.lon),
    size: Size(dim, dim),
    child: child,
  );
}
