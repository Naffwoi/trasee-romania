import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hiiko/util/format.dart';

String nearestSortClause(double lat, double lon) => '_geoPoint($lat,$lon):asc';

String formatFromYou(num meters, {String locale = 'ro'}) {
  final safeMeters = meters < 0 ? 0.0 : meters.toDouble();
  return formatDistance(safeMeters, locale: locale);
}

class ExploreNearMeController extends Notifier<bool> {
  @override
  bool build() => true;

  void set(bool value) => state = value;

  void toggle() => state = !state;
}

final exploreNearMeProvider = NotifierProvider<ExploreNearMeController, bool>(
  ExploreNearMeController.new,
);
