import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:maplibre/maplibre.dart' as ml;
import 'package:hiiko/provider/compass_heading_stream_provider.dart';
import 'package:hiiko/provider/foreground_position_stream_provider.dart';
import 'package:hiiko/provider/nav_session_hibernation_provider.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/util/map/heading_math.dart';

const Color kUserLocationColor = HiikoTokens.forest;

/// The on-map "you are here" indicator: a hiiko forest dot with a white
/// border and a rotating radial-gradient flashlight cone behind it.
class LocationPuck extends StatelessWidget {
  const LocationPuck({
    super.key,
    this.size = 88,
    this.dotSize = 18,
    this.heading,
    this.headingListenable,
    this.headingAccuracy,
    this.showHeading = true,
  });

  /// Overall bounding box (matches the enclosing [ml.Marker]'s size) — also
  /// the cone's canvas when [showHeading] is on.
  final double size;

  /// Diameter of the static dot.
  final double dotSize;

  final double? heading;
  final ValueListenable<double?>? headingListenable;
  final double? headingAccuracy;

  /// Whether to draw the heading flashlight cone at all.
  final bool showHeading;

  Widget _buildCone(double? resolvedHeading, double halfAngleDeg) {
    final hasValidHeading =
        showHeading &&
        resolvedHeading != null &&
        resolvedHeading.isFinite &&
        resolvedHeading >= 0 &&
        size > dotSize;
    if (!hasValidHeading) {
      return const SizedBox.shrink();
    }
    return RepaintBoundary(
      child: Transform.rotate(
        key: const ValueKey('gmaps-heading-cone'),
        angle: resolvedHeading * math.pi / 180.0,
        child: CustomPaint(
          size: Size(size, size),
          painter: _FlashlightConePainter(halfAngleDeg: halfAngleDeg),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final halfAngleDeg = coneHalfAngleFromAccuracy(headingAccuracy);
    final listenable = headingListenable;

    return IgnorePointer(
      child: SizedBox(
        width: size,
        height: size,
        child: Stack(
          alignment: Alignment.center,
          children: [
            if (listenable != null)
              ValueListenableBuilder<double?>(
                valueListenable: listenable,
                builder: (context, liveHeading, _) =>
                    _buildCone(liveHeading, halfAngleDeg),
              )
            else
              _buildCone(heading, halfAngleDeg),
            RepaintBoundary(
              child: Container(
                width: dotSize,
                height: dotSize,
                decoration: BoxDecoration(
                  color: kUserLocationColor,
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 3),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: .35),
                      blurRadius: 4,
                      offset: const Offset(0, 1),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FlashlightConePainter extends CustomPainter {
  const _FlashlightConePainter({required this.halfAngleDeg});

  final double halfAngleDeg;

  static double? _cachedRadius;
  static Shader? _cachedShader;

  static Shader _shaderForRadius(double radius) {
    if (_cachedShader != null && _cachedRadius == radius) {
      return _cachedShader!;
    }
    final rect = Rect.fromCircle(center: Offset(radius, radius), radius: radius);
    _cachedRadius = radius;
    _cachedShader = RadialGradient(
      colors: [
        kUserLocationColor.withValues(alpha: 0.72),
        kUserLocationColor.withValues(alpha: 0.34),
        kUserLocationColor.withValues(alpha: 0.0),
      ],
      stops: const [0.18, 0.62, 1.0],
    ).createShader(rect);
    return _cachedShader!;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final radius = size.width / 2;
    if (radius <= 0) return;
    final center = Offset(radius, size.height / 2);
    final sweepRadians = (halfAngleDeg * 2) * math.pi / 180.0;
    // -pi/2 is straight up (North = 0 deg)
    final startAngle = -math.pi / 2 - sweepRadians / 2;

    final rect = Rect.fromCircle(center: center, radius: radius);
    final paint = Paint()..shader = _shaderForRadius(radius);

    final path = Path()
      ..moveTo(center.dx, center.dy)
      ..arcTo(rect, startAngle, sweepRadians, false)
      ..close();

    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _FlashlightConePainter oldDelegate) =>
      oldDelegate.halfAngleDeg != halfAngleDeg;
}

class _AccuracyHaloPainter extends CustomPainter {
  const _AccuracyHaloPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final radius = size.width / 2;
    if (radius < 4) return;
    final center = Offset(radius, size.height / 2);
    final fillPaint = Paint()
      ..style = PaintingStyle.fill
      ..color = kUserLocationColor.withValues(alpha: 0.18);
    final strokePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0
      ..color = kUserLocationColor.withValues(alpha: 0.30);

    canvas.drawCircle(center, radius, fillPaint);
    canvas.drawCircle(center, radius, strokePaint);
  }

  @override
  bool shouldRepaint(covariant _AccuracyHaloPainter oldDelegate) => false;
}

/// Live location + compass layer for interactive maps.
/// Combines [liveLocationProvider] (GPS fix + accuracy) and [liveCompassProvider]
/// (device orientation azimuth while stationary or moving) and compensates for
/// the current [ml.MapCamera.bearing].
class LocationMarkerLayer extends ConsumerStatefulWidget {
  const LocationMarkerLayer({
    super.key,
    this.dotSize = 18,
    this.coneSize = 88,
  });

  final double dotSize;
  final double coneSize;

  @override
  ConsumerState<LocationMarkerLayer> createState() =>
      _LocationMarkerLayerState();
}

class _LocationMarkerLayerState extends ConsumerState<LocationMarkerLayer> {
  double? _cachedZoom;
  double? _cachedLat;
  double _cachedMetersPerPx = 0.0;

  double _resolveMetersPerPixel(
    ml.MapController? controller,
    ml.MapCamera? camera,
    double lat,
  ) {
    if (controller == null || camera == null) return 0.0;
    if (_cachedZoom != null &&
        _cachedLat != null &&
        (camera.zoom - _cachedZoom!).abs() < 0.02 &&
        (lat - _cachedLat!).abs() < 0.005) {
      return _cachedMetersPerPx;
    }
    try {
      final mpp = controller.getMetersPerPixelAtLatitude(lat);
      if (mpp.isFinite && mpp > 0) {
        _cachedZoom = camera.zoom;
        _cachedLat = lat;
        _cachedMetersPerPx = mpp;
        return mpp;
      }
    } catch (_) {
      // Ignore if controller is mocked or native projection is not ready yet.
    }
    return 0.0;
  }

  @override
  Widget build(BuildContext context) {
    if (!shouldAcquireForegroundMapSensors(context, ref)) {
      return const SizedBox.shrink();
    }
    final controller = ml.MapController.maybeOf(context);
    final camera = ml.MapCamera.maybeOf(context);
    final cameraBearing = camera?.bearing ?? 0.0;

    final positionStream = ref.watch(liveLocationProvider);
    final compassStream = ref.watch(liveCompassProvider);

    return StreamBuilder<LocationMarkerPosition?>(
      stream: positionStream,
      builder: (context, posSnapshot) {
        final position = posSnapshot.data;
        if (position == null) return const SizedBox.shrink();

        final point = ml.Geographic(
          lat: position.latitude,
          lon: position.longitude,
        );

        double haloDiameterPx = 0;
        if (controller != null &&
            camera != null &&
            position.accuracy.isFinite &&
            position.accuracy >= 5.0) {
          final clampedMeters = position.accuracy.clamp(5.0, 2000.0);
          final mpp = _resolveMetersPerPixel(
            controller,
            camera,
            position.latitude,
          );
          if (mpp > 0) {
            haloDiameterPx = ((clampedMeters / mpp) * 2.0).clamp(0.0, 640.0);
          }
        }

        return StreamBuilder<CompassHeadingReading?>(
          stream: compassStream,
          builder: (context, compassSnapshot) {
            final compass = compassSnapshot.data;
            final double? rawWorldHeading =
                compass?.heading ??
                ((position.heading != null &&
                        position.heading!.isFinite &&
                        position.heading! >= 0)
                    ? position.heading
                    : null);
            final double? screenHeading = rawWorldHeading == null
                ? null
                : normalizeHeading(rawWorldHeading - cameraBearing);
            final double? accuracy = compass != null
                ? compass.accuracy
                : position.headingAccuracy;

            return ml.WidgetLayer(
              markers: [
                if (haloDiameterPx >= widget.dotSize + 6)
                  ml.Marker(
                    point: point,
                    size: Size(haloDiameterPx, haloDiameterPx),
                    child: const IgnorePointer(
                      child: SizedBox.expand(
                        child: CustomPaint(painter: _AccuracyHaloPainter()),
                      ),
                    ),
                  ),
                ml.Marker(
                  point: point,
                  size: Size(widget.coneSize, widget.coneSize),
                  child: LocationPuck(
                    size: widget.coneSize,
                    dotSize: widget.dotSize,
                    heading: screenHeading,
                    headingAccuracy: accuracy,
                    showHeading: true,
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}
