import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:gpx/gpx.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/models/waypoint.dart';
import 'package:hiiko/util/gpx/watch_gpx_exporter.dart';
import 'package:xml/xml.dart';

void main() {
  group('WatchGpxExporter — DI-16 Garmin / COROS / Suunto GPX 1.1', () {
    test('builds valid GPX 1.1 XML with sanitized name, Garmin <sym> course points, and <= maxTrackPoints simplification', () {
      final now = DateTime.utc(2026, 11, 24, 8, 0);
      final densePts = <Wpt>[
        for (var i = 0; i < 12500; i++)
          Wpt(
            lat: 45.40 + i * 0.00001,
            lon: 25.45 + (i % 5) * 0.00001,
            ele: 1000.0 + i * 0.08,
            time: now.add(Duration(seconds: i)),
          ),
      ];
      final sourceGpx = Gpx()
        ..trks = [
          Trk(trksegs: [Trkseg(trkpts: densePts)]),
        ];

      final waypoints = <Waypoint>[
        Waypoint(
          id: 'w-water',
          name: 'Izvorul Rece',
          description: 'Apă potabilă permanentă',
          lat: 45.41,
          lon: 25.45,
          icon: FontAwesomeIcons.droplet,
          created: now,
          updated: now,
        ),
        Waypoint(
          id: 'w-lodge',
          name: 'Cabana Mălăiești',
          description: 'Refugiu și cazare',
          lat: 45.44,
          lon: 25.46,
          icon: FontAwesomeIcons.house,
          created: now,
          updated: now,
        ),
        Waypoint(
          id: 'w-summit',
          name: 'Vârful Omu 2505m',
          description: 'Punct maxim',
          lat: 45.4458,
          lon: 25.4563,
          icon: FontAwesomeIcons.mountain,
          created: now,
          updated: now,
        ),
        Waypoint(
          id: 'w-junction',
          name: 'Șaua Cerbului',
          description: 'Intersecție marcaje',
          lat: 45.442,
          lon: 25.458,
          icon: FontAwesomeIcons.signsPost,
          created: now,
          updated: now,
        ),
      ];

      final trail = Trail(
        id: 't-omu',
        name: 'Bușteni\x00\x07 – Vârful Omu\n',
        expand: TrailExpand(gpx: sourceGpx, waypointsViaTrail: waypoints),
        created: now,
        updated: now,
      );

      final xmlString = WatchGpxExporter.buildWatchGpxXml(
        trail: trail,
        maxTrackPoints: 10000,
      );

      // Must parse cleanly as strict XML and GPX 1.1
      final doc = XmlDocument.parse(xmlString);
      expect(doc.rootElement.name.local, 'gpx');
      expect(doc.rootElement.getAttribute('version'), '1.1');

      final parsedGpx = GpxReader().fromString(xmlString);
      expect(parsedGpx.trks, hasLength(1));
      final exportedPts = parsedGpx.trks.single.trksegs.single.trkpts;
      expect(exportedPts.length, lessThanOrEqualTo(10000));
      expect(exportedPts.first.lat, closeTo(densePts.first.lat!, 1e-6));
      expect(exportedPts.last.lat, closeTo(densePts.last.lat!, 1e-6));

      // Control characters stripped from track name
      final trkName = parsedGpx.trks.single.name ?? '';
      expect(trkName, contains('Bușteni'));
      expect(trkName.contains('\x00'), isFalse);
      expect(trkName.contains('\x07'), isFalse);
      expect(trkName.contains('\n'), isFalse);

      // Standard Garmin/COROS <sym> Course Point symbols on <wpt>
      final syms = parsedGpx.wpts.map((w) => w.sym).toList();
      expect(syms, containsAll(['Drinking Water', 'Lodge', 'Summit', 'Flag, Blue']));
    });

    test('exportWatchGpxFile writes clean slugged .gpx file and invokes injectable share callback offline', () async {
      final tempDir = await Directory.systemTemp.createTemp('watch_gpx_test_');
      addTearDown(() async {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });

      final now = DateTime.utc(2026, 11, 24);
      final gpx = Gpx()
        ..trks = [
          Trk(
            trksegs: [
              Trkseg(
                trkpts: [
                  Wpt(lat: 45.41, lon: 25.53, ele: 900),
                  Wpt(lat: 45.44, lon: 25.46, ele: 2505),
                ],
              ),
            ],
          ),
        ];
      final trail = Trail(
        id: 't-1',
        name: 'Jepii Mici / Caraiman!',
        expand: TrailExpand(gpx: gpx),
        created: now,
        updated: now,
      );

      String? sharedPath;
      String? sharedSubject;

      final file = await WatchGpxExporter.exportAndShare(
        trail: trail,
        tempDirectory: () async => tempDir,
        shareFile: (path, {subject}) async {
          sharedPath = path;
          sharedSubject = subject;
        },
      );

      expect(await file.exists(), isTrue);
      expect(file.path, endsWith('_watch.gpx'));
      expect(sharedPath, file.path);
      expect(sharedSubject, contains('Jepii Mici'));
    });

    test('falls back to <rte>/<rtept> when source GPX has no <trks>', () {
      final now = DateTime.utc(2026, 11, 25, 10, 0);
      final routeOnlyGpx = Gpx()
        ..rtes = [
          Rte(
            name: 'Route Only',
            rtepts: [
              Wpt(lat: 45.410, lon: 25.530, ele: 950, time: now),
              Wpt(lat: 45.425, lon: 25.500, ele: 1500),
              Wpt(lat: 45.440, lon: 25.460, ele: 2200),
            ],
          ),
        ];

      final trail = Trail(
        id: 't-rte-only',
        name: 'Route Fallback Trail',
        expand: TrailExpand(gpx: routeOnlyGpx),
        created: now,
        updated: now,
      );

      final xmlString = WatchGpxExporter.buildWatchGpxXml(trail: trail);
      final parsed = GpxReader().fromString(xmlString);

      expect(parsed.trks, hasLength(1));
      final exportedPts = parsed.trks.single.trksegs.single.trkpts;
      expect(exportedPts, hasLength(3));
      expect(exportedPts.first.lat, closeTo(45.410, 1e-6));
      expect(exportedPts.last.lat, closeTo(45.440, 1e-6));
      expect(exportedPts.last.ele, closeTo(2200, 1e-6));
    });
  });
}
