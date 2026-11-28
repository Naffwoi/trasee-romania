import 'package:hiiko/util/map/romania_bounds.dart';

const double kZoomTapStep = 2;
const double kMapMaxZoom = 18;
const Duration kZoomTapDuration = Duration(milliseconds: 250);

double nextZoom(double current, {required bool zoomIn}) {
  final target = zoomIn ? current + kZoomTapStep : current - kZoomTapStep;
  return target.clamp(kRomaniaMinZoom, kMapMaxZoom).toDouble();
}
