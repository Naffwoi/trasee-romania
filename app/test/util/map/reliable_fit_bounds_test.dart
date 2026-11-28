import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre/maplibre.dart' as ml;
import 'package:hiiko/util/map/reliable_fit_bounds.dart';

class PartialFitController implements ml.MapController {
  PartialFitController({
    required this.centreOnlyFits,
    required this.fittedZoom,
    double initialZoom = 18,
    this.visible = const ml.LngLatBounds(
      longitudeWest: 25.0,
      latitudeSouth: 45.5,
      longitudeEast: 25.001,
      latitudeNorth: 45.501,
    ),
  }) : _camera = ml.MapCamera(
         center: const ml.Geographic(lat: 45.5, lon: 25.0),
         zoom: initialZoom,
         bearing: 0,
         pitch: 0,
       );

  final int centreOnlyFits;
  final double fittedZoom;
  int fitCalls = 0;
  ml.MapCamera _camera;

  /// What [getVisibleRegion] reports (the start zoom 18 view by default).
  final ml.LngLatBounds visible;

  @override
  ml.LngLatBounds getVisibleRegion() => visible;

  @override
  ml.MapCamera getCamera() => _camera;

  @override
  Future<void> fitBounds({
    required ml.LngLatBounds bounds,
    double? bearing,
    double? pitch,
    Duration nativeDuration = const Duration(seconds: 2),
    double webSpeed = 1.2,
    Duration? webMaxDuration,
    Offset offset = Offset.zero,
    double webMaxZoom = double.maxFinite,
    bool webLinear = false,
    EdgeInsets padding = EdgeInsets.zero,
  }) async {
    fitCalls++;
    if (fitCalls <= centreOnlyFits) {
      _camera = ml.MapCamera(
        center: ml.Geographic(
          lat: _camera.center.lat + 0.01,
          lon: _camera.center.lon + 0.01,
        ),
        zoom: _camera.zoom,
        bearing: bearing ?? _camera.bearing,
        pitch: pitch ?? _camera.pitch,
      );
      return;
    }
    _camera = ml.MapCamera(
      center: ml.Geographic(
        lat: (bounds.latitudeSouth + bounds.latitudeNorth) / 2,
        lon: (bounds.longitudeWest + bounds.longitudeEast) / 2,
      ),
      zoom: fittedZoom,
      bearing: bearing ?? _camera.bearing,
      pitch: pitch ?? _camera.pitch,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  const bounds = ml.LngLatBounds(
    longitudeWest: 24.5,
    latitudeSouth: 45.4,
    longitudeEast: 24.8,
    latitudeNorth: 45.7,
  );

  group('fitBoundsReliably', () {
    test(
      'a first call that only moves the centre is not taken for success',
      () async {
        final c = PartialFitController(centreOnlyFits: 1, fittedZoom: 11);
        await fitBoundsReliably(c, bounds: bounds);
        expect(c.fitCalls, 2);
        expect(c.getCamera().zoom, 11);
      },
    );

    test('one attempt is enough when the first fit applies', () async {
      final c = PartialFitController(centreOnlyFits: 0, fittedZoom: 11);
      await fitBoundsReliably(c, bounds: bounds);
      expect(c.fitCalls, 1);
    });

    test('one fit only when the camera already shows the bounds', () async {
      // Every fit leaves the zoom where it is; the view already frames the
      // target, so there is nothing to retry.
      final c = PartialFitController(
        centreOnlyFits: 99,
        fittedZoom: 11,
        initialZoom: 11,
        visible: const ml.LngLatBounds(
          longitudeWest: 24.4,
          latitudeSouth: 45.3,
          longitudeEast: 24.9,
          latitudeNorth: 45.8,
        ),
      );
      await fitBoundsReliably(c, bounds: bounds);
      expect(c.fitCalls, 1);
    });

    test('a view much larger than the bounds still retries', () async {
      final c = PartialFitController(
        centreOnlyFits: 99,
        fittedZoom: 11,
        initialZoom: 6,
        visible: const ml.LngLatBounds(
          longitudeWest: 19,
          latitudeSouth: 43,
          longitudeEast: 30,
          latitudeNorth: 48,
        ),
      );
      await fitBoundsReliably(c, bounds: bounds);
      expect(c.fitCalls, 8);
    });

    test('gives up after the attempt limit without throwing', () async {
      final c = PartialFitController(centreOnlyFits: 99, fittedZoom: 11);
      await fitBoundsReliably(c, bounds: bounds);
      expect(c.fitCalls, 8);
    });
  });
}
