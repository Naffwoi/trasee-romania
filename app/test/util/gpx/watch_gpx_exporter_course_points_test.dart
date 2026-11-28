import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:gpx/gpx.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/models/waypoint.dart';
import 'package:hiiko/services/navigation/nav_lock_screen_presenter.dart';
import 'package:hiiko/util/gpx/watch_gpx_exporter.dart';
import 'package:xml/xml.dart';

void main() {
  group('WatchGpxExporter — course points (<rte>/<rtept>) & <sym> Danger (J4-3)', () {
    test(
      'generates GPX 1.1 with single continuous <trkseg>, <wpt> symbols including Danger, and <rte>/<rtept> Left/Right/Summit when includeRouteCoursePoints is true',
      () {
        final now = DateTime.utc(2026, 11, 24, 8, 0);

        // Multi-segment track (~400m north -> sharp right ~300m east -> sharp left ~300m north + peak ele)
        // Roughly 0.001 deg lat ~= 111 m, 0.001 deg lon at 45.4N ~= 78 m.
        final seg1 = Trkseg(
          trkpts: [
            Wpt(lat: 45.4000, lon: 25.4500, ele: 1200.0, time: now),
            Wpt(
              lat: 45.4015,
              lon: 25.4500,
              ele: 1280.0,
              time: now.add(const Duration(minutes: 3)),
            ),
            Wpt(
              lat: 45.4030,
              lon: 25.4500,
              ele: 1360.0,
              time: now.add(const Duration(minutes: 6)),
            ),
            // Right turn (~90 deg East)
            Wpt(
              lat: 45.4030,
              lon: 25.4520,
              ele: 1450.0,
              time: now.add(const Duration(minutes: 9)),
            ),
          ],
        );
        final seg2 = Trkseg(
          trkpts: [
            Wpt(
              lat: 45.4030,
              lon: 25.4535,
              ele: 1580.0, // Summit high point (+380m relief), >45m away from turns
              time: now.add(const Duration(minutes: 11)),
            ),
            Wpt(
              lat: 45.4030,
              lon: 25.4550,
              ele: 1510.0,
              time: now.add(const Duration(minutes: 13)),
            ),
            // Left turn (~90 deg North)
            Wpt(
              lat: 45.4050,
              lon: 25.4550,
              ele: 1490.0,
              time: now.add(const Duration(minutes: 15)),
            ),
            Wpt(
              lat: 45.4070,
              lon: 25.4550,
              ele: 1420.0,
              time: now.add(const Duration(minutes: 18)),
            ),
          ],
        );

        final sourceGpx = Gpx()
          ..trks = [
            Trk(trksegs: [seg1, seg2]),
          ];

        final waypoints = <Waypoint>[
          Waypoint(
            id: 'wp-water',
            name: 'Izvorul Rece',
            description: 'Apă potabilă',
            lat: 45.4015,
            lon: 25.4500,
            icon: FontAwesomeIcons.droplet,
            created: now,
            updated: now,
          ),
          Waypoint(
            id: 'wp-lodge',
            name: 'Refugiul Coștila',
            description: 'Adăpost montan',
            lat: 45.4030,
            lon: 25.4520,
            icon: FontAwesomeIcons.house,
            created: now,
            updated: now,
          ),
          Waypoint(
            id: 'wp-danger',
            name: 'Creastă expusă',
            description: 'Pericol alunecare iarna',
            lat: 45.4050,
            lon: 25.4540,
            icon: FontAwesomeIcons.triangleExclamation,
            created: now,
            updated: now,
          ),
        ];

        final trail = Trail(
          id: 't-bucegi',
          name: 'Brâna Mare',
          expand: TrailExpand(gpx: sourceGpx, waypointsViaTrail: waypoints),
          created: now,
          updated: now,
        );

        final xmlString = WatchGpxExporter.buildWatchGpxXml(
          trail: trail,
          includeRouteCoursePoints: true,
        );

        final doc = XmlDocument.parse(xmlString);
        expect(doc.rootElement.name.local, 'gpx');
        expect(doc.rootElement.getAttribute('version'), '1.1');

        final parsed = GpxReader().fromString(xmlString);

        // Garmin rule: strictly ONE continuous <trkseg> inside <trk>
        expect(parsed.trks, hasLength(1));
        expect(parsed.trks.single.trksegs, hasLength(1));
        expect(parsed.trks.single.trksegs.single.trkpts, hasLength(8));

        // Standard <sym> tags on <wpt> including Danger
        final wptSyms = parsed.wpts.map((w) => w.sym).toList();
        expect(
          wptSyms,
          containsAll(['Drinking Water', 'Lodge', 'Danger']),
        );

        // <rte> block with synthesized <rtept> course points (Left, Right, Summit + waypoints)
        expect(parsed.rtes, hasLength(1));
        final rteSyms = parsed.rtes.single.rtepts.map((p) => p.sym).toList();
        expect(rteSyms, containsAll(['Right', 'Left', 'Summit']));
        expect(
          rteSyms,
          containsAll(['Drinking Water', 'Lodge', 'Danger']),
        );
      },
    );

    test(
      'keeps legacy default includeRouteCoursePoints=false free of <rte> elements',
      () {
        final now = DateTime.utc(2026, 11, 24);
        final gpx = Gpx()
          ..trks = [
            Trk(
              trksegs: [
                Trkseg(
                  trkpts: [
                    Wpt(lat: 45.40, lon: 25.45, ele: 1000),
                    Wpt(lat: 45.41, lon: 25.46, ele: 1200),
                  ],
                ),
              ],
            ),
          ];
        final trail = Trail(
          id: 't-simple',
          name: 'Simple Trail',
          expand: TrailExpand(gpx: gpx),
          created: now,
          updated: now,
        );

        final xmlString = WatchGpxExporter.buildWatchGpxXml(trail: trail);
        final parsed = GpxReader().fromString(xmlString);
        expect(parsed.rtes, isEmpty);
        expect(parsed.trks.single.trksegs, hasLength(1));
      },
    );
  });

  group('NavLockScreenPresenter Wear OS & Apple Watch cue mirror (J4-3)', () {
    test(
      'buildWearableCue formats concise 2-field cue and toNotificationDetails populates Wear OS & Apple Watch metadata',
      () {
        expect(NavLockScreenPresenter.ongoingProgressNotificationId, 48);

        final presenter = NavLockScreenPresenter(locale: const Locale('ro'));
        const snap = NavLockSnapshot(
          instruction: 'Virează dreapta',
          distanceLabel: '120 m',
          completedDistanceM: 4200,
          totalTrailDistanceM: 10000,
          remainingAscentM: 180,
          etaLabel: '15:20',
        );

        final cue = presenter.buildWearableCue(snap);
        expect(cue.summaryLine, '↱ 120m · +180m · ETA 15:20');
        expect(cue.compactMirrorText, '↱ 120m · +180m · ETA 15:20');

        final payload = presenter.buildProgressPayload(snap);
        expect(payload.wearableCue, isNotNull);
        expect(
          payload.wearableCue!.summaryLine,
          '↱ 120m · +180m · ETA 15:20',
        );

        final details = payload.toNotificationDetails();
        expect(details.android, isNotNull);
        expect(
          details.android!.category,
          AndroidNotificationCategory.navigation,
        );
        expect(details.android!.visibility, NotificationVisibility.public);
        expect(details.android!.styleInformation, isA<InboxStyleInformation>());
        expect(details.android!.actions, isNotEmpty);
        expect(details.iOS?.subtitle, isNotEmpty);
      },
    );
  });
}
