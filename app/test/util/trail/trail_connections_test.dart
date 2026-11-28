import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/util/trail/trail_connections.dart';

void main() {
  group('rankConnections', () {
    const selfEndLat = 45.4000;
    const selfEndLon = 25.5000;

    test(
      'keeps trails that start or end within 1 km, nearest first, setting reversed when candidate ends near self end',
      () {
        const selfCandidate = ConnectionCandidate(
          id: 'self',
          name: 'Self trail',
          startLat: 45.3800,
          startLon: 25.4800,
          endLat: selfEndLat,
          endLon: selfEndLon,
        );
        // Ends ~334 m north of selfEnd -> reversed == true, gapMeters ~334
        const nearReversed = ConnectionCandidate(
          id: 'near-rev',
          name: 'Poteca inversă',
          startLat: 45.4500,
          startLon: 25.5200,
          endLat: 45.4030,
          endLon: 25.5000,
        );
        // Starts ~778 m north of selfEnd -> reversed == false
        const mediumForward = ConnectionCandidate(
          id: 'med-fwd',
          name: 'Poteca înainte',
          startLat: 45.4070,
          startLon: 25.5000,
          endLat: 45.4600,
          endLon: 25.5300,
        );
        // Starts > 1 km away (~1.56 km) -> rejected
        const tooFar = ConnectionCandidate(
          id: 'too-far',
          name: 'Prea departe',
          startLat: 45.4140,
          startLon: 25.5000,
          endLat: 45.4800,
          endLon: 25.5500,
        );

        final ranked = rankConnections(
          selfId: 'self',
          endLat: selfEndLat,
          endLon: selfEndLon,
          candidates: const [
            selfCandidate,
            mediumForward,
            nearReversed,
            tooFar,
          ],
        );

        expect(ranked.map((c) => c.candidate.id).toList(), [
          'near-rev',
          'med-fwd',
        ]);
        expect(ranked.first.reversed, isTrue);
        expect(ranked.first.gapMeters, closeTo(334, 2));
        expect(ranked.first.reachesStation, isFalse);
        expect(ranked[1].reversed, isFalse);
      },
    );

    test('trail reaching a station at the far end comes first', () {
      const nearerPlain = ConnectionCandidate(
        id: 'plain-100m',
        name: 'Scurt fără gară',
        startLat: 45.4009,
        startLon: 25.5000,
        endLat: 45.4400,
        endLon: 25.5100,
      );
      const fartherToStation = ConnectionCandidate(
        id: 'to-station-600m',
        name: 'Coborâre spre gară',
        startLat: 45.4054,
        startLon: 25.5000,
        endLat: 45.4150,
        endLon: 25.5350,
        trainAccessible: true,
        railStationName: 'Bușteni',
        railStationLat: 45.4160,
        railStationLon: 25.5360,
      );

      final ranked = rankConnections(
        selfId: 'self',
        endLat: selfEndLat,
        endLon: selfEndLon,
        candidates: const [nearerPlain, fartherToStation],
      );

      expect(ranked.map((c) => c.candidate.id).toList(), [
        'to-station-600m',
        'plain-100m',
      ]);
      expect(ranked.first.reachesStation, isTrue);
      expect(ranked[1].reachesStation, isFalse);
    });

    test('station at joining end does not count as reachesStation', () {
      // Station sits right at selfEnd / candidate start, while far end is away.
      const stationAtJoin = ConnectionCandidate(
        id: 'join-station',
        name: 'Urcare din gară',
        startLat: 45.4010,
        startLon: 25.5000,
        endLat: 45.4120,
        endLon: 25.5000,
        trainAccessible: true,
        railStationName: 'Sinaia',
        railStationLat: 45.4002,
        railStationLon: 25.5000,
      );

      final ranked = rankConnections(
        selfId: 'self',
        endLat: selfEndLat,
        endLon: selfEndLon,
        candidates: const [stationAtJoin],
      );

      expect(ranked, hasLength(1));
      expect(ranked.single.reachesStation, isFalse);
    });

    test('returns at most kConnectionMaxResults (3) results', () {
      final candidates = [
        for (var i = 1; i <= 5; i++)
          ConnectionCandidate(
            id: 'cand-$i',
            name: 'Cand $i',
            startLat: selfEndLat + i * 0.001,
            startLon: selfEndLon,
            endLat: selfEndLat + 0.05,
            endLon: selfEndLon,
          ),
      ];

      final ranked = rankConnections(
        selfId: 'self',
        endLat: selfEndLat,
        endLon: selfEndLon,
        candidates: candidates,
      );

      expect(kConnectionMaxResults, 3);
      expect(ranked, hasLength(kConnectionMaxResults));
      expect(ranked.map((c) => c.candidate.id).toList(), [
        'cand-1',
        'cand-2',
        'cand-3',
      ]);
    });
  });
}
