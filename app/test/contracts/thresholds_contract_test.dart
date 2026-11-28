import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/services/trail_start_photo_service.dart'
    show kTrailStartPhotoGateMeters;
import 'package:hiiko/util/geo/geo_math.dart' show kEarthRadiusM;
import 'package:hiiko/util/map/mapillary_tiles.dart' show kMapillaryMinZoom;
import 'package:hiiko/util/navigation/path_change_state.dart'
    show PathChangeStateMachine;

File _resolveThresholdsFile() {
  final fromApp = File('../contracts/thresholds.json');
  if (fromApp.existsSync()) return fromApp;
  final fromRoot = File('contracts/thresholds.json');
  if (fromRoot.existsSync()) return fromRoot;
  throw StateError(
    'contracts/thresholds.json not found from ${Directory.current.path}',
  );
}

void main() {
  group('contracts/thresholds.json Dart parity (C3)', () {
    late Map<String, dynamic> thresholds;

    setUpAll(() {
      final raw = _resolveThresholdsFile().readAsStringSync();
      final decoded = jsonDecode(raw);
      expect(decoded, isA<Map<String, dynamic>>());
      thresholds = decoded as Map<String, dynamic>;
    });

    test('earth_radius_m matches kEarthRadiusM', () {
      expect(
        kEarthRadiusM,
        (thresholds['earth_radius_m'] as num).toDouble(),
      );
    });

    test('mapillary_min_zoom matches kMapillaryMinZoom', () {
      expect(
        kMapillaryMinZoom,
        (thresholds['mapillary_min_zoom'] as num).toInt(),
      );
    });

    test(
      'off_trail_prompt_min_meters matches PathChangeStateMachine.minCrossTrackToActiveM',
      () {
        expect(
          PathChangeStateMachine.minCrossTrackToActiveM,
          (thresholds['off_trail_prompt_min_meters'] as num).toDouble(),
        );
      },
    );

    test('start_photo_gate_meters matches kTrailStartPhotoGateMeters', () {
      expect(
        kTrailStartPhotoGateMeters,
        (thresholds['start_photo_gate_meters'] as num).toDouble(),
      );
    });
  });
}
