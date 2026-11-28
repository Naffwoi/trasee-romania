import 'dart:io';

import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:gpx/gpx.dart';
import 'package:maplibre/maplibre.dart' show Geographic, SphericalGreatCircle;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/models/waypoint.dart';
import 'package:hiiko/util/emergency/rescue_coordinates.dart'
    show stripRomanianDiacritics;
import 'package:hiiko/util/gpx/conversion.dart' show haversineMeters;
import 'package:hiiko/util/gpx/gpx.dart' show buildGpxFromPoints;
import 'package:hiiko/util/navigation/trail_maneuver_synthesizer.dart';

/// Clean-room universal GPX 1.1 exporter (`DI-16`, `I4-4`) compatible with
/// Garmin Connect, COROS, Suunto, and Apple Watch third-party GPX importers via
/// OS share sheet (zero proprietary OAuth keys required).
class WatchGpxExporter {
  const WatchGpxExporter._();

  static const int defaultMaxWatchPoints = 10000;

  /// Strips ASCII/Unicode control characters and normalizes whitespace so watch
  /// firmware parsers never choke on `<name>`.
  static String sanitizeTrackName(String raw) {
    final cleaned = raw
        .replaceAll(RegExp(r'[\x00-\x1F\x7F]+'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return cleaned.isEmpty ? 'Traseu hiiko' : cleaned;
  }

  static String _slugifyFileName(String name) {
    final ascii = stripRomanianDiacritics(name, asciiOnly: false)
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    if (ascii.isEmpty) return 'hiiko_traseu';
    return ascii.length > 48 ? ascii.substring(0, 48) : ascii;
  }

  /// Maps a [Waypoint] to a standard Garmin / COROS `<sym>` Course Point name:
  /// `Drinking Water`, `Lodge`, `Summit`, `Danger`, or `Flag, Blue`.
  static String resolveGarminCourseSymbol(Waypoint wp) {
    final icon = wp.icon;
    if (icon == FontAwesomeIcons.droplet ||
        icon == FontAwesomeIcons.faucet ||
        icon == FontAwesomeIcons.faucetDrip ||
        icon == FontAwesomeIcons.bottleWater ||
        icon == FontAwesomeIcons.glassWater) {
      return 'Drinking Water';
    }
    if (icon == FontAwesomeIcons.house ||
        icon == FontAwesomeIcons.bed ||
        icon == FontAwesomeIcons.campground ||
        icon == FontAwesomeIcons.tents ||
        icon == FontAwesomeIcons.hotel) {
      return 'Lodge';
    }
    if (icon == FontAwesomeIcons.mountain ||
        icon == FontAwesomeIcons.mountainSun ||
        icon == FontAwesomeIcons.flag) {
      return 'Summit';
    }
    if (icon == FontAwesomeIcons.triangleExclamation ||
        icon == FontAwesomeIcons.circleExclamation ||
        icon == FontAwesomeIcons.skullCrossbones ||
        icon == FontAwesomeIcons.skull ||
        icon == FontAwesomeIcons.bolt ||
        icon == FontAwesomeIcons.exclamation) {
      return 'Danger';
    }

    final text = '${wp.name ?? ''} ${wp.description ?? ''}'.toLowerCase();
    if (text.contains('izvor') ||
        text.contains('apă') ||
        text.contains('apa ') ||
        text.contains('spring') ||
        text.contains('water')) {
      return 'Drinking Water';
    }
    if (text.contains('caban') ||
        text.contains('refugiu') ||
        text.contains('adăpost') ||
        text.contains('shelter') ||
        text.contains('lodge') ||
        text.contains('hut')) {
      return 'Lodge';
    }
    if (text.contains('vârf') ||
        text.contains('varf') ||
        text.contains('vf.') ||
        text.contains('summit') ||
        text.contains('peak')) {
      return 'Summit';
    }
    if (text.contains('pericol') ||
        text.contains('danger') ||
        text.contains('hazard') ||
        text.contains('warning') ||
        text.contains('avalanș') ||
        text.contains('avalans') ||
        text.contains('expus') ||
        text.contains('exposed') ||
        text.contains('prăpastie') ||
        text.contains('prapastie') ||
        text.contains('cliff') ||
        text.contains('alunecare') ||
        text.contains('landslide') ||
        text.contains('atenție') ||
        text.contains('atentie') ||
        text.contains('bear') ||
        RegExp(r'\burs\b').hasMatch(text)) {
      return 'Danger';
    }
    return 'Flag, Blue';
  }

  /// Thins [points] down to at most [maxPoints] while preserving the exact
  /// first and last trackpoints, elevations, and timestamps.
  static List<Wpt> simplifyPointsToLimit(List<Wpt> points, int maxPoints) {
    if (maxPoints < 2 || points.length <= maxPoints) {
      return List<Wpt>.of(points);
    }
    final result = <Wpt>[points.first];
    final interiorCount = maxPoints - 2;
    if (interiorCount > 0) {
      final step = (points.length - 1) / (maxPoints - 1);
      for (var i = 1; i <= interiorCount; i++) {
        final idx = (i * step).round().clamp(1, points.length - 2);
        result.add(points[idx]);
      }
    }
    result.add(points.last);
    return result;
  }

  static String? _coursePointSymbolForManeuver(
    int type,
    String instruction,
  ) {
    switch (type) {
      case TrailManeuverSynthesizer.typeSlightLeft:
      case TrailManeuverSynthesizer.typeLeft:
      case TrailManeuverSynthesizer.typeSharpLeft:
        return 'Left';
      case TrailManeuverSynthesizer.typeSlightRight:
      case TrailManeuverSynthesizer.typeRight:
      case TrailManeuverSynthesizer.typeSharpRight:
        return 'Right';
      case TrailManeuverSynthesizer.typeContinue:
        final lower = instruction.toLowerCase();
        if (lower.contains('summit') ||
            lower.contains('vârf') ||
            lower.contains('varf')) {
          return 'Summit';
        }
        return null;
      default:
        return null;
    }
  }

  static ({double cumDistM, double? ele}) _nearestTrackSample(
    List<Wpt> trackPts,
    List<double> cumDistM,
    double lat,
    double lon,
  ) {
    if (trackPts.isEmpty) return (cumDistM: 0.0, ele: null);
    final target = Geographic(lat: lat, lon: lon);
    var bestIdx = 0;
    var bestDist = double.infinity;
    for (var i = 0; i < trackPts.length; i++) {
      final pt = trackPts[i];
      final d = SphericalGreatCircle(
        Geographic(lat: pt.lat!, lon: pt.lon!),
      ).distanceTo(target);
      if (d < bestDist) {
        bestDist = d;
        bestIdx = i;
      }
    }
    return (cumDistM: cumDistM[bestIdx], ele: trackPts[bestIdx].ele);
  }

  /// Synthesizes `<rtept>` Course Points from [TrailManeuverSynthesizer.fromGpx]
  /// (`Left`, `Right`, `Summit`) and [waypoints] (`Drinking Water`, `Lodge`,
  /// `Summit`, `Danger`, `Flag, Blue`) ordered monotonically along [allPts].
  static List<Wpt> buildRouteCoursePoints({
    required List<Wpt> allPts,
    List<Waypoint> waypoints = const <Waypoint>[],
    String localeCode = 'en',
  }) {
    if (allPts.length < 2 && waypoints.isEmpty) return const <Wpt>[];

    final cumDistM = List<double>.filled(allPts.length, 0.0);
    for (var i = 1; i < allPts.length; i++) {
      final step = haversineMeters(allPts[i - 1], allPts[i]);
      cumDistM[i] = cumDistM[i - 1] + (step.isFinite ? step : 0.0);
    }

    final entries = <({double distM, Wpt wpt})>[];
    final summitWaypoints = <Geographic>[];

    for (final wp in waypoints) {
      if (!wp.lat.isFinite || !wp.lon.isFinite) continue;
      final sym = resolveGarminCourseSymbol(wp);
      if (sym == 'Summit') {
        summitWaypoints.add(Geographic(lat: wp.lat, lon: wp.lon));
      }
      final nearest = _nearestTrackSample(allPts, cumDistM, wp.lat, wp.lon);
      final wpName = (wp.name ?? '').trim();
      final wpDesc = (wp.description ?? '').trim();
      entries.add((
        distM: nearest.cumDistM,
        wpt: Wpt(
          lat: wp.lat,
          lon: wp.lon,
          ele: nearest.ele,
          name: sanitizeTrackName(wpName.isEmpty ? sym : wpName),
          desc: wpDesc.isEmpty ? null : sanitizeTrackName(wpDesc),
          sym: sym,
          type: sym,
        ),
      ));
    }

    if (allPts.length >= 2) {
      final flattenedGpx = buildGpxFromPoints(allPts);
      final nav = TrailManeuverSynthesizer.fromGpx(
        flattenedGpx,
        localeCode: localeCode,
      );
      for (final maneuver in nav.maneuvers) {
        final sym = _coursePointSymbolForManeuver(
          maneuver.type,
          maneuver.instruction,
        );
        if (sym == null) continue;
        if (maneuver.beginShapeIndex < 0 ||
            maneuver.beginShapeIndex >= nav.shape.length) {
          continue;
        }
        final coord = nav.shape[maneuver.beginShapeIndex];
        if (coord.length < 2) continue;
        final lat = coord[0];
        final lon = coord[1];

        // Avoid duplicating a named Summit waypoint that already marks this peak.
        if (sym == 'Summit' &&
            summitWaypoints.any(
              (s) =>
                  SphericalGreatCircle(
                    s,
                  ).distanceTo(Geographic(lat: lat, lon: lon)) <=
                  50.0,
            )) {
          continue;
        }

        final nearest = _nearestTrackSample(allPts, cumDistM, lat, lon);
        entries.add((
          distM: nearest.cumDistM,
          wpt: Wpt(
            lat: lat,
            lon: lon,
            ele: nearest.ele,
            name: sanitizeTrackName(maneuver.instruction),
            sym: sym,
            type: sym,
          ),
        ));
      }
    }

    entries.sort((a, b) => a.distM.compareTo(b.distM));
    return [for (final e in entries) e.wpt];
  }

  /// Generates a GPX 1.1 XML string with `<wpt>` Course Points, optional
  /// `<rte>`/`<rtept>` turn & POI course points (`includeRouteCoursePoints`),
  /// and strictly ONE continuous `<trkseg>` inside `<trk>` ready for
  /// Garmin / COROS / Suunto watches.
  static String buildWatchGpxXml({
    required Trail trail,
    Gpx? gpxOverride,
    int maxTrackPoints = defaultMaxWatchPoints,
    bool includeRouteCoursePoints = false,
    String localeCode = 'en',
  }) {
    final source = gpxOverride ?? trail.expand?.gpx ?? Gpx();
    final cleanName = sanitizeTrackName(trail.name);
    final waypoints = trail.expand?.waypointsViaTrail ?? const <Waypoint>[];

    final allPts = <Wpt>[
      for (final trk in source.trks)
        for (final seg in trk.trksegs)
          for (final pt in seg.trkpts)
            if (pt.lat != null && pt.lon != null)
              Wpt(
                lat: pt.lat,
                lon: pt.lon,
                ele: pt.ele,
                time: pt.time,
              ),
    ];
    if (allPts.isEmpty) {
      for (final rte in source.rtes) {
        for (final pt in rte.rtepts) {
          if (pt.lat != null && pt.lon != null) {
            allPts.add(
              Wpt(
                lat: pt.lat,
                lon: pt.lon,
                ele: pt.ele,
                time: pt.time,
              ),
            );
          }
        }
      }
    }

    final simplified = simplifyPointsToLimit(allPts, maxTrackPoints);
    final coursePoints = includeRouteCoursePoints
        ? buildRouteCoursePoints(
            allPts: allPts,
            waypoints: waypoints,
            localeCode: localeCode,
          )
        : const <Wpt>[];

    final out = Gpx()
      ..version = '1.1'
      ..creator = 'hiiko'
      ..metadata = (Metadata()
        ..name = cleanName
        ..time = trail.updated.toUtc())
      ..wpts = [
        for (final wp in waypoints)
          Wpt(
            lat: wp.lat,
            lon: wp.lon,
            name: sanitizeTrackName(
              (wp.name ?? '').trim().isEmpty ? 'Waypoint' : wp.name!,
            ),
            desc: (wp.description ?? '').trim().isEmpty
                ? null
                : sanitizeTrackName(wp.description!),
            sym: resolveGarminCourseSymbol(wp),
          ),
      ]
      ..rtes = coursePoints.isEmpty
          ? const <Rte>[]
          : [Rte(name: cleanName, rtepts: coursePoints)]
      ..trks = [
        Trk(
          name: cleanName,
          trksegs: [Trkseg(trkpts: simplified)],
        ),
      ];

    return GpxWriter().asString(out, pretty: true);
  }

  /// Writes `${slug}_watch.gpx` into temporary storage and invokes the OS share
  /// sheet (`SharePlus` by default, injectable via [shareFile] in tests).
  static Future<File> exportAndShare({
    required Trail trail,
    Gpx? gpxOverride,
    int maxTrackPoints = defaultMaxWatchPoints,
    bool includeRouteCoursePoints = false,
    String localeCode = 'en',
    Future<Directory> Function()? tempDirectory,
    Future<void> Function(String filePath, {String? subject})? shareFile,
  }) async {
    final xml = buildWatchGpxXml(
      trail: trail,
      gpxOverride: gpxOverride,
      maxTrackPoints: maxTrackPoints,
      includeRouteCoursePoints: includeRouteCoursePoints,
      localeCode: localeCode,
    );
    final cleanName = sanitizeTrackName(trail.name);
    final slug = _slugifyFileName(cleanName);
    final dir = await (tempDirectory ?? getTemporaryDirectory)();
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }

    final file = File(p.join(dir.path, '${slug}_watch.gpx'));
    await file.writeAsString(xml, flush: true);

    if (shareFile != null) {
      await shareFile(file.path, subject: cleanName);
    } else {
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path, mimeType: 'application/gpx+xml')],
          subject: cleanName,
        ),
      );
    }
    return file;
  }
}
