import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre/maplibre.dart' as ml;
import 'package:hiiko/util/navigation/alternate_route_detector.dart';
import 'package:hiiko/util/navigation/eta_calculator.dart';

// Synthetic geometry only: a straight trail north from (45.0, 25.0), 61 points
// 0.0009° apart (~100 m), and a parallel "other path" 400 m to the east.
const double _eastOffsetDeg = 0.00508; // 400 m at 45°N
const double _stepLatDeg = 0.000719; // 80 m

List<NavTrackPoint> _line({
  required double startLat,
  required double lon,
  required int count,
  required double stepLatDeg,
}) {
  final out = <NavTrackPoint>[];
  var dist = 0.0;
  ml.Geographic? prev;
  for (var i = 0; i < count; i++) {
    final g = ml.Geographic(lat: startLat + i * stepLatDeg, lon: lon);
    if (prev != null) dist += ml.SphericalGreatCircle(prev).distanceTo(g);
    out.add(NavTrackPoint(lat: g.lat, lon: g.lon, ele: 1000.0, distanceM: dist, gradePct: 0.0));
    prev = g;
  }
  return out;
}

void main() {
  final trail = _line(startLat: 45.0, lon: 25.0, count: 61, stepLatDeg: 0.0009);
  final destination = trail.last.geographic;

  group('AlternateRouteDetector.observe', () {
    late DateTime now;
    late AlternateRouteDetector detector;

    setUp(() {
      now = DateTime.utc(2026, 11, 22, 10);
      detector = AlternateRouteDetector(clock: () => now);
    });

    List<bool> walk({
      required double startLat,
      required int checks,
      double stepLatDeg = _stepLatDeg,
      double crossTrackM = 400.0,
      bool offTrail = true,
    }) {
      final results = <bool>[];
      for (var i = 0; i < checks; i++) {
        final user = ml.Geographic(lat: startLat + i * stepLatDeg, lon: 25.0 + _eastOffsetDeg);
        results.add(detector.observe(
          user: user,
          offTrailConfirmed: offTrail,
          crossTrackM: crossTrackM,
          destination: destination,
        ));
        now = now.add(const Duration(seconds: 61));
      }
      return results;
    }

    test('walking a parallel path towards the end raises a check on the 3rd sample', () {
      expect(walk(startLat: 45.010, checks: 3), <bool>[false, false, true]);
      expect(detector.isAwaitingCandidate, isTrue);
    });

    test('walking away from the destination never raises a check', () {
      expect(walk(startLat: 45.030, checks: 6, stepLatDeg: -_stepLatDeg), everyElement(isFalse));
    });

    test('closer than 120 m to the trail never raises a check', () {
      expect(walk(startLat: 45.010, checks: 6, crossTrackM: 110.0), everyElement(isFalse));
    });

    test('not confirmed off-trail never raises a check and clears the samples', () {
      walk(startLat: 45.010, checks: 2);
      expect(walk(startLat: 45.0115, checks: 1, offTrail: false), <bool>[false]);
      expect(walk(startLat: 45.012, checks: 2), <bool>[false, false]);
      expect(walk(startLat: 45.0135, checks: 1), <bool>[true]);
    });

    test('declined → nothing for 15 min, then again after 3 new checks', () {
      expect(walk(startLat: 45.010, checks: 3).last, isTrue);
      detector.declined();
      // 14 checks * 61 s = 14 min 14 s: still snoozed.
      expect(walk(startLat: 45.0122, checks: 14), everyElement(isFalse));
      now = now.add(const Duration(minutes: 1));
      expect(walk(startLat: 45.0230, checks: 3), <bool>[false, false, true]);
    });

    test('accepted → nothing until the user is back on a trail and off again', () {
      expect(walk(startLat: 45.010, checks: 3).last, isTrue);
      detector.accepted();
      expect(walk(startLat: 45.0122, checks: 4), everyElement(isFalse));
      walk(startLat: 45.0151, checks: 1, offTrail: false);
      expect(walk(startLat: 45.0160, checks: 3), <bool>[false, false, true]);
    });

    test('NaN position is ignored', () {
      expect(
        detector.observe(
          user: const ml.Geographic(lat: double.nan, lon: 25.0),
          offTrailConfirmed: true,
          crossTrackM: 400.0,
          destination: destination,
        ),
        isFalse,
      );
    });
  });

  group('DF-3 rule', () {
    test('remaining 4800 m → limit 6000 m (25 %)', () {
      expect(AlternateRouteDetector.isWithinDf3(candidateM: 6000.0, remainingM: 4800.0), isTrue);
      expect(AlternateRouteDetector.isWithinDf3(candidateM: 6001.0, remainingM: 4800.0), isFalse);
    });

    test('remaining 2000 m → limit 3000 m (1000 m floor)', () {
      expect(AlternateRouteDetector.isWithinDf3(candidateM: 3000.0, remainingM: 2000.0), isTrue);
      expect(AlternateRouteDetector.isWithinDf3(candidateM: 3001.0, remainingM: 2000.0), isFalse);
    });

    test('a shorter candidate is always within the rule', () {
      expect(AlternateRouteDetector.isWithinDf3(candidateM: 1500.0, remainingM: 2000.0), isTrue);
    });
  });

  group('evaluateCandidate', () {
    test('builds the offer with extra metres and minutes', () {
      final detector = AlternateRouteDetector(clock: () => DateTime.utc(2026, 11, 22, 10));
      final candidate = _line(startLat: 45.0, lon: 25.1, count: 29, stepLatDeg: 0.0009); // ~2.8 km
      final candidateM = candidate.last.distanceM;
      final candBase = EtaCalculator.fromPoints(candidate).baseSecondsAt(candidateM);
      final offer = detector.evaluateCandidate(
        candidate: candidate,
        remainingPlannedM: 2000.0,
        remainingPlannedBaseSec: 1800.0,
        paceFactor: 1.2,
        destinationName: 'Azuga',
        isCycling: false,
      );
      expect(offer, isNotNull);
      expect(offer!.extraM, closeTo(candidateM - 2000.0, 0.01));
      expect(offer.extraMin, ((candBase - 1800.0) * 1.2 / 60.0).round());
      expect(offer.destinationName, 'Azuga');
      expect(offer.route.length, 29);
    });

    test('a candidate beyond DF-3 gives no offer', () {
      final detector = AlternateRouteDetector(clock: () => DateTime.utc(2026, 11, 22, 10));
      final candidate = _line(startLat: 45.0, lon: 25.1, count: 34, stepLatDeg: 0.0009); // ~3.3 km
      expect(
        detector.evaluateCandidate(
          candidate: candidate,
          remainingPlannedM: 2000.0,
          remainingPlannedBaseSec: 1800.0,
          paceFactor: 1.0,
          destinationName: 'Azuga',
          isCycling: false,
        ),
        isNull,
      );
    });
  });

  group('destinationNameFromTrailName', () {
    test('last part after a spaced hyphen or dash', () {
      expect(destinationNameFromTrailName('Predeal - Cabana Gârbova - Azuga'), 'Azuga');
      expect(destinationNameFromTrailName('Start – Cabana Test — Capăt'), 'Capăt');
      expect(destinationNameFromTrailName('Sat–Vârf'), 'Vârf');
    });

    test('no separator → whole name; hyphenated words are kept', () {
      expect(destinationNameFromTrailName('Vârful Omu'), 'Vârful Omu');
      expect(destinationNameFromTrailName('Valea Cerbului - Babele-Sfinx'), 'Babele-Sfinx');
    });

    test('empty or blank → empty (UI shows the fallback key)', () {
      expect(destinationNameFromTrailName(''), '');
      expect(destinationNameFromTrailName('   '), '');
      expect(destinationNameFromTrailName('A - '), 'A');
    });
  });
}
