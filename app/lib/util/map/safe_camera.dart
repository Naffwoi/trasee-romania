/// Validated wrappers around MapLibre camera calls (Wave F E0, contract C-7).
///
/// MapLibre iOS aborts the process (uncaught C++ `std::domain_error`) when a
/// NaN latitude, NaN pitch or NaN zoom reaches `-[MLNMapView setCamera:…]`
/// while camera bounds are set, and Android throws for an invalid `LatLng`.
/// Every camera call in the app goes through these helpers; a skipped call
/// writes one `bad_camera` line per [tag] per minute to the crash log so the
/// producer of the bad value shows up in the next field log.
///
/// The calls also wait until the map is laid out with a loaded style
/// (02-amendments AM-1): MapLibre iOS aborts when the camera is set while the
/// native view is still 0×0, even with valid coordinates.
library;

import 'dart:async';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/widgets.dart' show EdgeInsets, RenderBox, State;
import 'package:maplibre/maplibre.dart' as ml;
import 'package:hiiko/util/crash_log.dart';

const double kSafeCameraMaxLat = 85.05;
const double kSafeCameraMaxLon = 180.0;
const double kSafeCameraMinZoom = 0.0;
const double kSafeCameraMaxZoom = 24.0;
const double kSafeCameraMaxPitch = 60.0;
const Duration kSafeCameraMinNativeDuration = Duration(milliseconds: 1);
const Duration kSafeCameraLogInterval = Duration(minutes: 1);

/// Finite, |lat| <= 85.05, |lon| <= 180.
bool isValidLatLon(double lat, double lon) =>
    lat.isFinite &&
    lon.isFinite &&
    lat.abs() <= kSafeCameraMaxLat &&
    lon.abs() <= kSafeCameraMaxLon;

/// Finite corners inside the Mercator range, north >= south, east >= west,
/// and not a single point.
bool isValidCameraBounds(ml.LngLatBounds b) {
  if (!isValidLatLon(b.latitudeNorth, b.longitudeEast) ||
      !isValidLatLon(b.latitudeSouth, b.longitudeWest)) {
    return false;
  }
  if (b.latitudeNorth < b.latitudeSouth || b.longitudeEast < b.longitudeWest) {
    return false;
  }
  return b.latitudeNorth > b.latitudeSouth || b.longitudeEast > b.longitudeWest;
}

/// Values that may be handed to native, plus which ones were replaced.
class SafeCameraValues {
  const SafeCameraValues({
    this.center,
    this.zoom,
    this.bearing,
    this.pitch,
    this.padding = EdgeInsets.zero,
    this.replaced = const <String>[],
  });

  final ml.Geographic? center;
  final double? zoom;
  final double? bearing;
  final double? pitch;
  final EdgeInsets padding;

  /// Names of the inputs that were not usable and got replaced/omitted.
  final List<String> replaced;
}

/// Returns null when the call must be skipped: invalid [center] or
/// non-finite [zoom]. A non-finite [bearing]/[pitch] takes [current]'s value
/// (or is omitted); a bad [padding] becomes zero.
SafeCameraValues? sanitizeCamera({
  ml.Geographic? center,
  double? zoom,
  double? bearing,
  double? pitch,
  EdgeInsets padding = EdgeInsets.zero,
  ml.MapCamera? current,
}) {
  if (center != null && !isValidLatLon(center.lat, center.lon)) return null;
  if (zoom != null && !zoom.isFinite) return null;
  final replaced = <String>[];

  double? safeBearing = bearing;
  if (safeBearing != null && !safeBearing.isFinite) {
    replaced.add('bearing');
    final cb = current?.bearing;
    safeBearing = (cb != null && cb.isFinite) ? cb : null;
  }
  double? safePitch = pitch;
  if (safePitch != null && !safePitch.isFinite) {
    replaced.add('pitch');
    final cp = current?.pitch;
    safePitch = (cp != null && cp.isFinite) ? cp : null;
  }
  if (safePitch != null) {
    safePitch = safePitch.clamp(0.0, kSafeCameraMaxPitch).toDouble();
  }

  var safePadding = padding;
  final sides = <double>[
    padding.left,
    padding.top,
    padding.right,
    padding.bottom,
  ];
  if (sides.any((s) => !s.isFinite || s < 0)) {
    replaced.add('padding');
    safePadding = EdgeInsets.zero;
  }

  return SafeCameraValues(
    center: center,
    zoom: zoom?.clamp(kSafeCameraMinZoom, kSafeCameraMaxZoom).toDouble(),
    bearing: safeBearing,
    pitch: safePitch,
    padding: safePadding,
    replaced: replaced,
  );
}

/// First valid candidate, else [fallback]. For `MapOptions.initCenter`.
ml.Geographic safeInitCenter(
  List<ml.Geographic?> candidates, {
  required ml.Geographic fallback,
}) {
  for (final c in candidates) {
    if (c != null && isValidLatLon(c.lat, c.lon)) return c;
  }
  return fallback;
}

/// [zoom] clamped to 0–24, or [fallback] when null / non-finite.
double safeInitZoom(double? zoom, {required double fallback}) {
  if (zoom == null || !zoom.isFinite) return fallback;
  return zoom.clamp(kSafeCameraMinZoom, kSafeCameraMaxZoom).toDouble();
}

@visibleForTesting
DateTime Function() safeCameraClock = DateTime.now;

final Map<String, DateTime> _lastLoggedAt = <String, DateTime>{};

@visibleForTesting
void resetSafeCameraLog() => _lastLoggedAt.clear();

void _report(String tag, String what, Map<String, Object?> values) {
  final now = safeCameraClock();
  final last = _lastLoggedAt[tag];
  if (last != null && now.difference(last) < kSafeCameraLogInterval) return;
  _lastLoggedAt[tag] = now;
  CrashLog.instance.record(
    'bad_camera',
    what,
    data: <String, Object?>{'tag': tag, ...values},
  );
}

/// How long the map must have been laid out with a loaded style before the
/// first camera call. The native view gets its frame a few frames after
/// Flutter's layout.
const Duration kSafeCameraSettle = Duration(milliseconds: 120);
const Duration kSafeCameraRetryEvery = Duration(milliseconds: 120);
const int kSafeCameraMaxRetries = 25; // 3 s

/// True when [c] can take a camera call. Replaceable in tests.
///
/// MapLibre iOS aborts the process when the camera is set while the native
/// view is still 0×0 (it derives a NaN zoom from the frame), even with valid
/// coordinates.
bool Function(ml.MapController c) cameraReadyProbe = defaultCameraReadyProbe;

final Expando<DateTime> _readySince = Expando<DateTime>('safeCameraReadySince');
final Expando<Timer> _pendingRetry = Expando<Timer>('safeCameraRetry');

bool defaultCameraReadyProbe(ml.MapController c) {
  // Test fakes are plain objects; only the real controller is a widget State.
  if (c is! State) return true;
  final state = c as State;
  if (!state.mounted) return false;
  final box = state.context.findRenderObject();
  if (box is! RenderBox || !box.hasSize) return false;
  final size = box.size;
  // `>` is false for NaN too.
  if (!(size.width > 0 && size.height > 0)) return false;
  return c.style != null;
}

bool _isCameraReady(ml.MapController c) {
  if (!cameraReadyProbe(c)) {
    _readySince[c] = null;
    return false;
  }
  final now = safeCameraClock();
  final since = _readySince[c] ??= now;
  if (identical(cameraReadyProbe, defaultCameraReadyProbe) && c is! State) {
    return true;
  }
  return now.difference(since) >= kSafeCameraSettle;
}

/// Runs [call] now when the map is ready. Otherwise keeps only the latest
/// call per controller and retries it for up to 3 s, so a recenter or a fit
/// requested during start-up is not lost and a 30 Hz follow camera does not
/// queue up.
Future<void> _runWhenReady(
  ml.MapController c,
  String tag,
  Future<void> Function() call,
) async {
  _pendingRetry[c]?.cancel();
  _pendingRetry[c] = null;
  if (_isCameraReady(c)) return call();
  _report(tag, 'not_ready', const <String, Object?>{});
  var attempts = 0;
  _pendingRetry[c] = Timer.periodic(kSafeCameraRetryEvery, (timer) {
    attempts++;
    final gone = c is State && !(c as State).mounted;
    if (gone || attempts > kSafeCameraMaxRetries) {
      timer.cancel();
      _pendingRetry[c] = null;
      return;
    }
    if (_isCameraReady(c)) {
      timer.cancel();
      _pendingRetry[c] = null;
      unawaited(call());
    }
  });
}

ml.MapCamera? _currentCamera(ml.MapController c) {
  try {
    return c.camera;
  } catch (_) {
    return null;
  }
}

Duration _safeDuration(Duration d) =>
    d < kSafeCameraMinNativeDuration ? kSafeCameraMinNativeDuration : d;

Map<String, Object?> _values(
  ml.Geographic? center,
  double? zoom,
  double? bearing,
  double? pitch,
) => <String, Object?>{
  'lat': center?.lat,
  'lon': center?.lon,
  'zoom': zoom,
  'bearing': bearing,
  'pitch': pitch,
};

extension SafeCamera on ml.MapController {
  /// [ml.MapController.moveCamera] that never forwards an unusable value.
  Future<void> safeMoveCamera({
    ml.Geographic? center,
    double? zoom,
    double? bearing,
    double? pitch,
    EdgeInsets padding = EdgeInsets.zero,
    required String tag,
  }) async {
    final v = sanitizeCamera(
      center: center,
      zoom: zoom,
      bearing: bearing,
      pitch: pitch,
      padding: padding,
      current: _currentCamera(this),
    );
    if (v == null) {
      _report(tag, 'moveCamera skipped', _values(center, zoom, bearing, pitch));
      return;
    }
    if (v.replaced.isNotEmpty) {
      _report(
        tag,
        'moveCamera replaced ${v.replaced.join(',')}',
        _values(center, zoom, bearing, pitch),
      );
    }
    await _runWhenReady(this, tag, () async {
      try {
        await moveCamera(
          center: v.center,
          zoom: v.zoom,
          bearing: v.bearing,
          pitch: v.pitch,
          padding: v.padding,
        );
      } catch (e) {
        _report(tag, 'moveCamera threw', <String, Object?>{
          ..._values(center, zoom, bearing, pitch),
          'error': '$e',
        });
      }
    });
  }

  /// [ml.MapController.animateCamera] that never forwards an unusable value.
  Future<void> safeAnimateCamera({
    ml.Geographic? center,
    double? zoom,
    double? bearing,
    double? pitch,
    Duration nativeDuration = const Duration(seconds: 2),
    EdgeInsets padding = EdgeInsets.zero,
    required String tag,
  }) async {
    final v = sanitizeCamera(
      center: center,
      zoom: zoom,
      bearing: bearing,
      pitch: pitch,
      padding: padding,
      current: _currentCamera(this),
    );
    if (v == null) {
      _report(
        tag,
        'animateCamera skipped',
        _values(center, zoom, bearing, pitch),
      );
      return;
    }
    if (v.replaced.isNotEmpty) {
      _report(
        tag,
        'animateCamera replaced ${v.replaced.join(',')}',
        _values(center, zoom, bearing, pitch),
      );
    }
    await _runWhenReady(this, tag, () async {
      try {
        await animateCamera(
          center: v.center,
          zoom: v.zoom,
          bearing: v.bearing,
          pitch: v.pitch,
          nativeDuration: _safeDuration(nativeDuration),
          padding: v.padding,
        );
      } catch (e) {
        _report(tag, 'animateCamera threw', <String, Object?>{
          ..._values(center, zoom, bearing, pitch),
          'error': '$e',
        });
      }
    });
  }

  /// [ml.MapController.fitBounds] that skips unusable bounds. A non-finite
  /// [bearing]/[pitch] takes the current camera's value.
  Future<void> safeFitBounds({
    required ml.LngLatBounds bounds,
    EdgeInsets padding = EdgeInsets.zero,
    double? bearing,
    double? pitch,
    Duration nativeDuration = const Duration(seconds: 2),
    required String tag,
  }) async {
    final boundsValues = <String, Object?>{
      'north': bounds.latitudeNorth,
      'south': bounds.latitudeSouth,
      'east': bounds.longitudeEast,
      'west': bounds.longitudeWest,
    };
    if (!isValidCameraBounds(bounds)) {
      _report(tag, 'fitBounds skipped', boundsValues);
      return;
    }
    final v = sanitizeCamera(
      bearing: bearing,
      pitch: pitch,
      padding: padding,
      current: _currentCamera(this),
    )!;
    if (v.replaced.isNotEmpty) {
      _report(tag, 'fitBounds replaced ${v.replaced.join(',')}', boundsValues);
    }
    await _runWhenReady(this, tag, () async {
      try {
        await fitBounds(
          bounds: bounds,
          bearing: v.bearing,
          pitch: v.pitch,
          padding: v.padding,
          nativeDuration: _safeDuration(nativeDuration),
        );
      } catch (e) {
        _report(tag, 'fitBounds threw', <String, Object?>{
          ...boundsValues,
          'error': '$e',
        });
      }
    });
  }
}
