import 'package:fake_async/fake_async.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre/maplibre.dart' as ml;
import 'package:hiiko/util/crash_log.dart';
import 'package:hiiko/util/map/safe_camera.dart';

/// Throws like the native side would (abort on iOS) whenever a non-finite
/// or out-of-range value reaches it.
class _NativeLikeController implements ml.MapController {
  _NativeLikeController({this.cam});

  ml.MapCamera? cam;
  final List<Map<String, Object?>> calls = <Map<String, Object?>>[];

  @override
  ml.MapCamera? get camera => cam;

  void _check(
    ml.Geographic? c,
    double? zoom,
    double? bearing,
    double? pitch,
    EdgeInsets padding,
  ) {
    bool bad(double? v) => v != null && !v.isFinite;
    if (c != null && (bad(c.lat) || bad(c.lon) || c.lat.abs() > 90)) {
      throw StateError('native abort: center');
    }
    if (bad(zoom) || bad(bearing) || bad(pitch)) {
      throw StateError('native abort: camera');
    }
    for (final s in [
      padding.left,
      padding.top,
      padding.right,
      padding.bottom,
    ]) {
      if (!s.isFinite) throw StateError('native abort: padding');
    }
  }

  @override
  Future<void> moveCamera({
    ml.Geographic? center,
    double? zoom,
    double? bearing,
    double? pitch,
    EdgeInsets padding = EdgeInsets.zero,
  }) async {
    _check(center, zoom, bearing, pitch, padding);
    calls.add({
      'op': 'move',
      'center': center,
      'zoom': zoom,
      'bearing': bearing,
      'pitch': pitch,
    });
  }

  @override
  Future<void> animateCamera({
    ml.Geographic? center,
    double? zoom,
    double? bearing,
    double? pitch,
    Duration nativeDuration = const Duration(seconds: 2),
    double webSpeed = 1.2,
    Duration? webMaxDuration,
    EdgeInsets padding = EdgeInsets.zero,
  }) async {
    _check(center, zoom, bearing, pitch, padding);
    calls.add({
      'op': 'animate',
      'center': center,
      'zoom': zoom,
      'bearing': bearing,
      'duration': nativeDuration,
    });
  }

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
    if (!bounds.latitudeNorth.isFinite ||
        bounds.latitudeNorth < bounds.latitudeSouth) {
      throw StateError('native: bad bounds');
    }
    calls.add({'op': 'fit', 'bearing': bearing, 'pitch': pitch});
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _RecordingCrashLog extends CrashLog {
  final List<({String kind, String message, Map<String, Object?> data})>
  lines = [];

  @override
  void record(
    String kind,
    String message, {
    Map<String, Object?> data = const {},
  }) {
    lines.add((kind: kind, message: message, data: data));
  }
}

const _cam = ml.MapCamera(
  center: ml.Geographic(lat: 45.48, lon: 25.59),
  zoom: 15,
  bearing: 30,
  pitch: 10,
);

void main() {
  late _RecordingCrashLog log;
  late DateTime now;

  setUp(() {
    log = _RecordingCrashLog();
    CrashLog.instance = log;
    now = DateTime.utc(2026, 11, 21, 11, 19);
    safeCameraClock = () => now;
    resetSafeCameraLog();
  });

  group('isValidLatLon', () {
    test('accepts Romania and the Mercator edge', () {
      expect(isValidLatLon(45.48395, 25.59129), isTrue);
      expect(isValidLatLon(85.05, 180), isTrue);
      expect(isValidLatLon(-85.05, -180), isTrue);
    });
    test('rejects NaN, infinity and out of range', () {
      expect(isValidLatLon(double.nan, 25), isFalse);
      expect(isValidLatLon(45, double.nan), isFalse);
      expect(isValidLatLon(double.infinity, 25), isFalse);
      expect(isValidLatLon(45, double.negativeInfinity), isFalse);
      expect(isValidLatLon(85.06, 25), isFalse);
      expect(isValidLatLon(45, 180.0001), isFalse);
    });
  });

  group('sanitizeCamera', () {
    test('valid camera passes through unchanged', () {
      final v = sanitizeCamera(
        center: const ml.Geographic(lat: 45.5, lon: 25.5),
        zoom: 15,
        bearing: 123,
        pitch: 20,
        current: _cam,
      )!;
      expect(v.center!.lat, 45.5);
      expect(v.center!.lon, 25.5);
      expect(v.zoom, 15);
      expect(v.bearing, 123);
      expect(v.pitch, 20);
      expect(v.replaced, isEmpty);
    });
    test('null for a bad centre or a non-finite zoom', () {
      expect(
        sanitizeCamera(center: const ml.Geographic(lat: double.nan, lon: 25)),
        isNull,
      );
      expect(
        sanitizeCamera(center: const ml.Geographic(lat: 91, lon: 25)),
        isNull,
      );
      expect(sanitizeCamera(zoom: double.nan), isNull);
      expect(sanitizeCamera(zoom: double.infinity), isNull);
    });
    test('non-finite bearing/pitch take the current camera values', () {
      final v = sanitizeCamera(
        bearing: double.nan,
        pitch: double.infinity,
        current: _cam,
      )!;
      expect(v.bearing, 30);
      expect(v.pitch, 10);
      expect(v.replaced, containsAll(<String>['bearing', 'pitch']));
    });
    test('non-finite bearing without a current camera is omitted', () {
      final v = sanitizeCamera(bearing: double.nan)!;
      expect(v.bearing, isNull);
    });
    test('zoom and pitch are clamped, bad padding becomes zero', () {
      final v = sanitizeCamera(
        zoom: 30,
        pitch: 75,
        padding: const EdgeInsets.fromLTRB(double.nan, 0, 0, 0),
      )!;
      expect(v.zoom, 24);
      expect(v.pitch, 60);
      expect(v.padding, EdgeInsets.zero);
      expect(v.replaced, contains('padding'));
    });
  });

  group('SafeCamera extension', () {
    test(
      'NaN centre never reaches the native-like controller and is logged once a minute',
      () async {
        final c = _NativeLikeController(cam: _cam);
        for (var i = 0; i < 30; i++) {
          await c.safeMoveCamera(
            center: const ml.Geographic(lat: double.nan, lon: 25.5),
            bearing: 0,
            tag: 'nav_follow',
          );
        }
        expect(c.calls, isEmpty);
        expect(log.lines.where((l) => l.kind == 'bad_camera'), hasLength(1));
        final line = log.lines.single;
        expect(line.data['tag'], 'nav_follow');
        expect((line.data['lat']! as double).isNaN, isTrue);

        now = now.add(const Duration(seconds: 61));
        await c.safeMoveCamera(
          center: const ml.Geographic(lat: double.nan, lon: 25.5),
          tag: 'nav_follow',
        );
        expect(log.lines, hasLength(2));
      },
    );

    test('different tags are rate-limited separately', () async {
      final c = _NativeLikeController(cam: _cam);
      await c.safeMoveCamera(zoom: double.nan, tag: 'a');
      await c.safeMoveCamera(zoom: double.nan, tag: 'b');
      expect(log.lines.map((l) => l.data['tag']), ['a', 'b']);
    });

    test('valid move and animate reach the controller unchanged', () async {
      final c = _NativeLikeController(cam: _cam);
      await c.safeMoveCamera(
        center: const ml.Geographic(lat: 45.48395, lon: 25.59129),
        bearing: 12,
        tag: 'nav_follow',
      );
      await c.safeAnimateCamera(
        center: const ml.Geographic(lat: 45.5, lon: 25.5),
        zoom: 14,
        nativeDuration: Duration.zero,
        tag: 'map_gps',
      );
      expect(c.calls.map((m) => m['op']), ['move', 'animate']);
      expect((c.calls.first['center']! as ml.Geographic).lat, 45.48395);
      expect(c.calls.first['bearing'], 12);
      expect(c.calls.last['duration'], const Duration(milliseconds: 1));
      expect(log.lines, isEmpty);
    });

    test(
      'NaN bearing is replaced by the current one, call still happens',
      () async {
        final c = _NativeLikeController(cam: _cam);
        await c.safeMoveCamera(
          center: const ml.Geographic(lat: 45.5, lon: 25.5),
          bearing: double.nan,
          tag: 'map_follow',
        );
        expect(c.calls.single['bearing'], 30);
        expect(log.lines.single.kind, 'bad_camera');
      },
    );

    test(
      'fitBounds: inverted, non-finite or point bounds are skipped',
      () async {
        final c = _NativeLikeController(cam: _cam);
        const inverted = ml.LngLatBounds(
          longitudeWest: 25.6,
          longitudeEast: 25.5,
          latitudeSouth: 45.4,
          latitudeNorth: 45.5,
        );
        const nan = ml.LngLatBounds(
          longitudeWest: 25.5,
          longitudeEast: 25.6,
          latitudeSouth: 45.4,
          latitudeNorth: double.nan,
        );
        const point = ml.LngLatBounds(
          longitudeWest: 25.5,
          longitudeEast: 25.5,
          latitudeSouth: 45.4,
          latitudeNorth: 45.4,
        );
        for (final b in [inverted, nan, point]) {
          await c.safeFitBounds(bounds: b, tag: 'fit');
          resetSafeCameraLog();
        }
        expect(c.calls, isEmpty);
        expect(log.lines, hasLength(3));
      },
    );

    test(
      'fitBounds: valid bounds keep the current bearing and pitch when none given',
      () async {
        final c = _NativeLikeController(cam: _cam);
        await c.safeFitBounds(
          bounds: const ml.LngLatBounds(
            longitudeWest: 25.5,
            longitudeEast: 25.6,
            latitudeSouth: 45.4,
            latitudeNorth: 45.5,
          ),
          bearing: double.nan,
          tag: 'fit',
        );
        expect(c.calls.single['bearing'], 30);
        expect(c.calls.single['pitch'], isNull);
      },
    );

    test('an exception from the platform call is caught and logged', () async {
      // A disposed map / Android JNI IllegalArgumentException.
      final throwing = _ThrowingController();
      await expectLater(
        throwing.safeMoveCamera(
          center: const ml.Geographic(lat: 45.5, lon: 25.5),
          tag: 'disposed',
        ),
        completes,
      );
      expect(log.lines.single.data['error'], contains('disposed'));
    });
  });

  group('init helpers', () {
    test('safeInitCenter returns the first valid candidate', () {
      const fallback = ml.Geographic(lat: 45.9, lon: 25.0);
      final c = safeInitCenter([
        null,
        const ml.Geographic(lat: double.nan, lon: 25),
        const ml.Geographic(lat: 45.4, lon: 25.5),
      ], fallback: fallback);
      expect(c.lat, 45.4);
      expect(
        safeInitCenter([
          const ml.Geographic(lat: 200, lon: 0),
        ], fallback: fallback).lat,
        45.9,
      );
    });
    test('safeInitZoom falls back for null and non-finite, clamps the rest', () {
      expect(safeInitZoom(null, fallback: 6.5), 6.5);
      expect(safeInitZoom(double.nan, fallback: 6.5), 6.5);
      expect(safeInitZoom(30, fallback: 6.5), 24);
      expect(safeInitZoom(14, fallback: 6.5), 14);
    });
  });

  group('ready gate (AM-1)', () {
    tearDown(() {
      cameraReadyProbe = defaultCameraReadyProbe;
      safeCameraClock = DateTime.now;
    });

    test('a call made before the map is ready runs once it is', () {
      fakeAsync((async) {
        // DateTime.now() does not advance under fakeAsync; the gate's settle
        // time must read the fake clock.
        safeCameraClock = async.getClock(DateTime(2026, 11, 22)).now;
        var ready = false;
        cameraReadyProbe = (_) => ready;
        final c = _NativeLikeController();
        c.safeMoveCamera(
          center: const ml.Geographic(lat: 45.5, lon: 25.5),
          tag: 'gate',
        );
        async.elapse(const Duration(milliseconds: 500));
        expect(c.calls, isEmpty);
        ready = true;
        async.elapse(const Duration(milliseconds: 500));
        expect(c.calls, hasLength(1));
      });
    });

    test('only the latest waiting call is applied', () {
      fakeAsync((async) {
        // DateTime.now() does not advance under fakeAsync; the gate's settle
        // time must read the fake clock.
        safeCameraClock = async.getClock(DateTime(2026, 11, 22)).now;
        var ready = false;
        cameraReadyProbe = (_) => ready;
        final c = _NativeLikeController();
        c.safeMoveCamera(
          center: const ml.Geographic(lat: 45.0, lon: 25.0),
          tag: 'gate',
        );
        c.safeMoveCamera(
          center: const ml.Geographic(lat: 46.0, lon: 26.0),
          tag: 'gate',
        );
        ready = true;
        async.elapse(const Duration(seconds: 1));
        expect(c.calls, hasLength(1));
        expect((c.calls.single['center']! as ml.Geographic).lat, 46.0);
      });
    });

    test('gives up after 3 s and never calls native', () {
      fakeAsync((async) {
        // DateTime.now() does not advance under fakeAsync; the gate's settle
        // time must read the fake clock.
        safeCameraClock = async.getClock(DateTime(2026, 11, 22)).now;
        cameraReadyProbe = (_) => false;
        final c = _NativeLikeController();
        c.safeMoveCamera(
          center: const ml.Geographic(lat: 45.5, lon: 25.5),
          tag: 'gate',
        );
        async.elapse(const Duration(seconds: 10));
        expect(c.calls, isEmpty);
      });
    });
  });
}

class _ThrowingController implements ml.MapController {
  @override
  ml.MapCamera? get camera => null;

  @override
  Future<void> moveCamera({
    ml.Geographic? center,
    double? zoom,
    double? bearing,
    double? pitch,
    EdgeInsets padding = EdgeInsets.zero,
  }) async {
    throw StateError('map disposed');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
