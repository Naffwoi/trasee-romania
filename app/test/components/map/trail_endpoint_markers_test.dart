// ignore_for_file: depend_on_referenced_packages
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre/maplibre.dart' as ml;
import 'package:hiiko/components/map/trail_endpoint_markers.dart';

void main() {
  const a = ml.Geographic(lat: 45.585, lon: 24.6407);
  const mid = ml.Geographic(lat: 45.592, lon: 24.646);
  const b = ml.Geographic(lat: 45.6006, lon: 24.6521);

  testWidgets('returns start and finish markers for non-loop trail', (
    tester,
  ) async {
    final markers = trailEndpointMarkers([a, mid, b]);

    expect(markers, hasLength(2));
    expect(markers.first.point, a);
    expect(markers.last.point, b);
    expect(
      markers.first.size,
      const Size(kEndpointMarkerSize, kEndpointMarkerSize),
    );
    expect(
      markers.last.size,
      const Size(kEndpointMarkerSize, kEndpointMarkerSize),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Row(children: [markers.first.child, markers.last.child]),
        ),
      ),
    );

    expect(find.byKey(const ValueKey('explore-trail-start')), findsOneWidget);
    expect(find.byKey(const ValueKey('explore-trail-end')), findsOneWidget);
    expect(find.byIcon(Icons.play_arrow_rounded), findsOneWidget);
    expect(find.byIcon(Icons.flag_rounded), findsOneWidget);
  });

  test('returns only start marker when start and end are within 30m (loop)', () {
    final markers = trailEndpointMarkers([
      a,
      b,
      const ml.Geographic(lat: 45.58501, lon: 24.64071),
    ]);

    expect(markers, hasLength(1));
    expect(markers.single.point, a);
    expect((markers.single.child as Container).key, const ValueKey('explore-trail-start'));
  });

  test('returns empty list when fewer than 2 points', () {
    expect(trailEndpointMarkers(const [a]), isEmpty);
    expect(trailEndpointMarkers(const []), isEmpty);
  });
}
