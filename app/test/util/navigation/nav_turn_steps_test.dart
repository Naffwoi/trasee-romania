import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre/maplibre.dart' as ml;
import 'package:hiiko/models/navigate_response.dart';
import 'package:hiiko/util/navigation/eta_calculator.dart';
import 'package:hiiko/util/navigation/nav_turn_steps.dart';
import 'package:hiiko/util/navigation/trail_maneuver_synthesizer.dart';

/// Builds a polyline with ~10 m vertex spacing following a sequence of
/// `(bearingDeg, lengthM)` legs so the synthesizer detects crisp turns.
List<NavTrackPoint> _buildMultiTurnRoute(
  List<({double dLatPerStep, double dLonPerStep, int steps})> legs,
) {
  final out = <NavTrackPoint>[];
  var lat = 45.0;
  var lon = 25.0;
  var distM = 0.0;

  out.add(
    NavTrackPoint(lat: lat, lon: lon, ele: 1000.0, distanceM: 0.0, gradePct: 0.0),
  );

  for (final leg in legs) {
    for (var i = 0; i < leg.steps; i++) {
      final prev = out.last;
      lat += leg.dLatPerStep;
      lon += leg.dLonPerStep;
      final hop = ml.SphericalGreatCircle(
        prev.geographic,
      ).distanceTo(ml.Geographic(lat: lat, lon: lon));
      distM += hop;
      out.add(
        NavTrackPoint(
          lat: lat,
          lon: lon,
          ele: 1000.0,
          distanceM: distM,
          gradePct: 0.0,
        ),
      );
    }
  }
  return out;
}

void main() {
  group('buildNavInstructionSteps', () {
    test(
      'preserves consecutive same-direction turns without coalescing or dropping',
      () {
        const input = <NavigateManeuver>[
          NavigateManeuver(
            instruction: 'Pornește pe traseu spre N',
            length: 0.2,
            beginShapeIndex: 0,
            type: TrailManeuverSynthesizer.typeStart,
          ),
          NavigateManeuver(
            instruction: 'Virează dreapta',
            length: 0.15,
            beginShapeIndex: 10,
            type: TrailManeuverSynthesizer.typeRight,
          ),
          NavigateManeuver(
            instruction: 'Virează dreapta',
            length: 0.18,
            beginShapeIndex: 25,
            type: TrailManeuverSynthesizer.typeRight,
          ),
          NavigateManeuver(
            instruction: 'Virează stânga',
            length: 0.14,
            beginShapeIndex: 40,
            type: TrailManeuverSynthesizer.typeLeft,
          ),
          NavigateManeuver(
            instruction: 'Virează stânga',
            length: 0.22,
            beginShapeIndex: 55,
            type: TrailManeuverSynthesizer.typeLeft,
          ),
          NavigateManeuver(
            instruction: 'Ai ajuns la destinație',
            length: 0.0,
            beginShapeIndex: 70,
            type: TrailManeuverSynthesizer.typeDestination,
          ),
        ];

        final result = buildNavInstructionSteps(input);

        expect(result, hasLength(6));
        expect(
          result.map((m) => m.type).toList(),
          <int>[
            TrailManeuverSynthesizer.typeStart,
            TrailManeuverSynthesizer.typeRight,
            TrailManeuverSynthesizer.typeRight,
            TrailManeuverSynthesizer.typeLeft,
            TrailManeuverSynthesizer.typeLeft,
            TrailManeuverSynthesizer.typeDestination,
          ],
        );
        expect(result[1].beginShapeIndex, 10);
        expect(result[2].beginShapeIndex, 25);
        expect(result[3].beginShapeIndex, 40);
        expect(result[4].beginShapeIndex, 55);
      },
    );

    test('trims out empty and whitespace-only instructions cleanly', () {
      const input = <NavigateManeuver>[
        NavigateManeuver(
          instruction: '   ',
          length: 0.1,
          beginShapeIndex: 0,
          type: TrailManeuverSynthesizer.typeStart,
        ),
        NavigateManeuver(
          instruction: '  Virează dreapta  ',
          length: 0.2,
          beginShapeIndex: 5,
          type: TrailManeuverSynthesizer.typeRight,
        ),
        NavigateManeuver(
          instruction: '',
          length: 0.1,
          beginShapeIndex: 10,
          type: TrailManeuverSynthesizer.typeContinue,
        ),
        NavigateManeuver(
          instruction: '\t\n',
          length: 0.1,
          beginShapeIndex: 12,
          type: TrailManeuverSynthesizer.typeRight,
        ),
        NavigateManeuver(
          instruction: 'Virează dreapta',
          length: 0.3,
          beginShapeIndex: 15,
          type: TrailManeuverSynthesizer.typeRight,
        ),
      ];

      final result = buildNavInstructionSteps(input);

      expect(result, hasLength(2));
      expect(result[0].instruction, 'Virează dreapta');
      expect(result[0].beginShapeIndex, 5);
      expect(result[1].instruction, 'Virează dreapta');
      expect(result[1].beginShapeIndex, 15);
    });
  });

  group('synthesizeRouteInstructionSteps', () {
    test('returns empty list for fewer than 2 track points', () {
      expect(synthesizeRouteInstructionSteps(const <NavTrackPoint>[]), isEmpty);
      expect(
        synthesizeRouteInstructionSteps(const <NavTrackPoint>[
          NavTrackPoint(
            lat: 45.0,
            lon: 25.0,
            ele: 1000.0,
            distanceM: 0.0,
            gradePct: 0.0,
          ),
        ]),
        isEmpty,
      );
    });

    test(
      'preserves consecutive same-direction turns synthesized from route geometry',
      () {
        // ~10 m steps at 45°N: dLat ≈ 0.00009, dLon ≈ 0.000127
        // Legs: North (140m) -> Right East (140m) -> Right South (140m)
        //       -> Left East (140m) -> Left North (140m)
        const stepLat = 0.00009;
        const stepLon = 0.000127;
        final route = _buildMultiTurnRoute(const [
          (dLatPerStep: stepLat, dLonPerStep: 0.0, steps: 14),
          (dLatPerStep: 0.0, dLonPerStep: stepLon, steps: 14),
          (dLatPerStep: -stepLat, dLonPerStep: 0.0, steps: 14),
          (dLatPerStep: 0.0, dLonPerStep: stepLon, steps: 14),
          (dLatPerStep: stepLat, dLonPerStep: 0.0, steps: 14),
        ]);

        final roSteps = synthesizeRouteInstructionSteps(route, localeCode: 'ro');
        final turnTypes = roSteps
            .where(
              (m) =>
                  m.type == TrailManeuverSynthesizer.typeRight ||
                  m.type == TrailManeuverSynthesizer.typeLeft,
            )
            .map((m) => m.type)
            .toList();

        expect(
          turnTypes,
          <int>[
            TrailManeuverSynthesizer.typeRight,
            TrailManeuverSynthesizer.typeRight,
            TrailManeuverSynthesizer.typeLeft,
            TrailManeuverSynthesizer.typeLeft,
          ],
        );
        expect(
          roSteps.every((m) => m.instruction.trim().isNotEmpty),
          isTrue,
        );

        final enSteps = synthesizeRouteInstructionSteps(route, localeCode: 'en');
        expect(
          enSteps.any((m) => m.instruction.contains('Turn right')),
          isTrue,
        );
        expect(
          enSteps.any((m) => m.instruction.contains('Turn left')),
          isTrue,
        );
      },
    );
  });
}
