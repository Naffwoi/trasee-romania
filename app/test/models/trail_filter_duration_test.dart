import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/models/global_search_models.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/provider/trail/trail_filter_provider.dart';
import 'package:hiiko/util/trail/offline_filter_bounds.dart';

TrailFilter _makeFilter({double? durationMax}) => TrailFilter(
  q: '',
  category: const [],
  subcategory: const [],
  tags: const [],
  difficulty: const [0, 1, 2],
  near: const TrailNear(radius: 2000),
  distanceMin: 0,
  distanceMax: 100000,
  distanceLimit: 100000,
  elevationGainMin: 0,
  elevationGainMax: 10000,
  elevationGainLimit: 10000,
  elevationLossMin: 0,
  elevationLossMax: 10000,
  elevationLossLimit: 10000,
  durationMax: durationMax,
  sort: TrailFilterSort.created,
  sortOrder: SortOrder.desc,
);

void main() {
  group('TrailFilter durationMax & TrailSearchResult D1-E fields', () {
    test('durationMax emits duration > 0 and duration <= 14400 in toFilterText', () {
      final text = _makeFilter(durationMax: 14400).toFilterText();

      expect(text, contains('duration > 0'));
      expect(text, contains('duration <= 14400'));
    });

    test('default filter omits both duration clauses', () {
      final defaultText = buildDefaultTrailFilter(
        kOfflineTrailFilterValues,
      ).toFilterText();

      expect(defaultText, isNot(contains('duration > 0')));
      expect(defaultText, isNot(contains('duration <=')));

      final cleared = _makeFilter(
        durationMax: 14400,
      ).copyWith(durationMax: null).toFilterText();
      expect(cleared, isNot(contains('duration > 0')));
      expect(cleared, isNot(contains('duration <=')));
    });

    test('TrailSearchResult parses rail station coords and _geoDistance', () {
      final parsed = TrailSearchResult.fromJson({
        'id': 't1',
        'author': 'a1',
        'author_name': 'Tester',
        'author_avatar': '',
        'name': 'Jepii Mici',
        'description': '',
        'location': 'Bucegi',
        'distance': 12400.0,
        'elevation_gain': 1420.0,
        'elevation_loss': 1420.0,
        'duration': 21600.0,
        'difficulty': 2,
        'completed': false,
        'date': 0,
        'created': 0,
        'public': true,
        'thumbnail': '',
        'like_count': 0,
        'gpx': '',
        '_geo': {'lat': 45.4, 'lng': 25.5},
        'train_accessible': true,
        'rail_station_name': 'Bușteni',
        'rail_station_distance_m': 900.0,
        'rail_station_lat': 45.4119,
        'rail_station_lon': 25.5378,
        '_geoDistance': 3240.0,
      });

      expect(parsed.railStationLat, 45.4119);
      expect(parsed.railStationLon, 25.5378);
      expect(parsed.geoDistanceM, 3240.0);

      final mock = TrailSearchResult.mock();
      expect(mock.railStationLat, isNull);
      expect(mock.railStationLon, isNull);
      expect(mock.geoDistanceM, isNull);

      expect(defaultTrailSearchAttributes, contains('rail_station_lat'));
      expect(defaultTrailSearchAttributes, contains('rail_station_lon'));
    });
  });
}
