/// Shared, verified wrapper around [ml.MapController.fitBounds] used by every
/// screen that fits the camera to a set of bounds right after a map's style
/// loads (`trail_map.dart`, `list_detail_map_screen.dart`,
/// `list_detail_screen.dart`, `route_planner_screen.dart`,
/// `settings_offline_regions_map_screen.dart`, `profile_trail_map_screen.dart`).
library;

import 'dart:async';

import 'package:flutter/widgets.dart' show EdgeInsets;
import 'package:maplibre/maplibre.dart' as ml;
import 'package:hiiko/util/map/safe_camera.dart';

/// Extra attempts made if the camera zoom hasn't changed after a
/// `fitBounds()` call.
const int _kMaxAttempts = 8;

/// Delay between retry attempts. Short enough to be imperceptible once the
/// fit has actually applied, long enough to give iOS a chance to finish
/// laying out the platform view before the next attempt.
const Duration _kRetryDelay = Duration(milliseconds: 100);

extension FitBoundsKeepingRotation on ml.MapController {
  /// [ml.MapController.fitBounds] that keeps the current bearing and pitch.
  ///
  /// maplibre_android 0.3.5 sends an omitted bearing/pitch as `-1.0`, which
  /// the SDK's `CameraBoundsUpdate` forwards to native as a literal value
  /// rather than "keep current" — every fit rotated the map by 1°, enough to
  /// show the compass. iOS ignores both arguments.
  Future<void> fitBoundsKeepingRotation({
    required ml.LngLatBounds bounds,
    EdgeInsets padding = EdgeInsets.zero,
    Duration nativeDuration = const Duration(seconds: 2),
  }) {
    final camera = getCamera();
    return safeFitBounds(
      bounds: bounds,
      bearing: camera.bearing,
      pitch: camera.pitch,
      padding: padding,
      nativeDuration: nativeDuration,
      tag: 'fit_bounds',
    );
  }
}

/// Calls [ml.MapController.fitBounds] and verifies the camera zoom actually
/// changed, retrying up to [_kMaxAttempts] times if it didn't.
///
/// Works around a known Flutter-iOS platform-view timing race (the same
/// class of bug as flutter/flutter#59502 for `google_maps_flutter`'s
/// `newLatLngBounds`): the very first camera command issued right after a
/// map's style loads can silently no-op or only shift the centre on iOS
/// (particularly when camera bounds are set), because `maplibre_ios`'s
/// `fitBounds()` (a thin wrapper around the deprecated native
/// `-[MLNMapView setVisibleCoordinateBounds:edgePadding:animated:]`) can be
/// invoked before the native view has been laid out to its final on-screen
/// frame — our maps load their style from inline JSON rather than a URL,
/// which lets `onStyleLoaded` fire essentially synchronously with
/// platform-view creation. With no valid viewport to fit against, the native
/// call leaves the zoom where it started (zoom 18 or the country view), so
/// success is tested by a zoom change rather than any camera movement.
///
/// Android's `fitBounds()` goes through a different, non-deprecated code
/// path (`CameraUpdateFactory.newLatLngBounds` + `animateCamera`) and its
/// platform view is already sized when the map is created, so the first
/// attempt there always succeeds and this resolves after one retry-delay
/// wait — no behaviour change from calling `fitBounds()` directly.
Future<void> fitBoundsReliably(
  ml.MapController controller, {
  required ml.LngLatBounds bounds,
  EdgeInsets padding = EdgeInsets.zero,
  Duration nativeDuration = const Duration(milliseconds: 1),
}) async {
  final startZoom = controller.getCamera().zoom;

  // Already framing the target (e.g. a style reload on a map that was fitted
  // before): one fit is enough, and a zoom that cannot change would otherwise
  // burn all the attempts as animated fits.
  if (_cameraAlreadyShows(controller, bounds)) {
    await controller.fitBoundsKeepingRotation(
      bounds: bounds,
      padding: padding,
      nativeDuration: nativeDuration,
    );
    return;
  }

  for (var attempt = 0; attempt < _kMaxAttempts; attempt++) {
    await controller.fitBoundsKeepingRotation(
      bounds: bounds,
      padding: padding,
      nativeDuration: nativeDuration,
    );
    await Future<void>.delayed(_kRetryDelay);

    // A fit that applied always changes the zoom of these maps (they start at
    // zoom 18 or at the country view). A centre-only move is what iOS does on
    // the first call when camera bounds are set, and is not a fit.
    if ((controller.getCamera().zoom - startZoom).abs() > 0.01) return;
  }
}

bool _cameraAlreadyShows(ml.MapController controller, ml.LngLatBounds target) {
  try {
    return _alreadyShows(controller.getVisibleRegion(), target);
  } catch (_) {
    // A view that cannot report its region yet (platform view not laid out).
    return false;
  }
}

/// True when [visible] contains [target] and is at most twice its size on
/// both axes.
bool _alreadyShows(ml.LngLatBounds visible, ml.LngLatBounds target) {
  final contains =
      visible.longitudeWest <= target.longitudeWest &&
      visible.longitudeEast >= target.longitudeEast &&
      visible.latitudeSouth <= target.latitudeSouth &&
      visible.latitudeNorth >= target.latitudeNorth;
  if (!contains) return false;
  final lonSpan = visible.longitudeEast - visible.longitudeWest;
  final latSpan = visible.latitudeNorth - visible.latitudeSouth;
  final tLon = target.longitudeEast - target.longitudeWest;
  final tLat = target.latitudeNorth - target.latitudeSouth;
  return lonSpan <= 2 * tLon && latSpan <= 2 * tLat;
}
