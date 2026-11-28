import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/models/comment.dart';
import 'package:hiiko/models/global_search_models.dart';
import 'package:hiiko/models/live/trail_environment_models.dart';
import 'package:hiiko/models/summit_log.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/models/trail_leaderboard.dart';

void main() {
  group('Comment D2 JSON round-trip', () {
    test('parses and serializes rating and conditions', () {
      final json = <String, dynamic>{
        'id': 'comment00000001',
        'text': 'Superb views on the ridge!',
        'author': 'actor0000000001',
        'trail': 'trail0000000001',
        'created': '2026-11-18T10:00:00.000Z',
        'updated': '2026-11-18T10:00:00.000Z',
        'rating': 5,
        'conditions': ['marcaj_bun', 'noroi', 'liniste'],
        'gps_verified': true,
        'coverage_ratio': 0.87,
      };

      final comment = Comment.fromJson(json);
      expect(comment.rating, 5);
      expect(comment.conditions, ['marcaj_bun', 'noroi', 'liniste']);
      expect(comment.gpsVerified, isTrue);
      expect(comment.coverageRatio, 0.87);

      final encoded = comment.toJson();
      expect(encoded['rating'], 5);
      expect(encoded['conditions'], ['marcaj_bun', 'noroi', 'liniste']);
      expect(encoded['gps_verified'], isTrue);
      expect(encoded['coverage_ratio'], 0.87);
      expect(Comment.fromJson(encoded), comment);
    });

    test('handles legacy payload without rating or conditions', () {
      final legacy = <String, dynamic>{
        'id': 'comment00000002',
        'text': 'Old comment',
        'author': 'actor0000000001',
        'trail': 'trail0000000001',
        'created': '2025-05-01T08:30:00.000Z',
        'updated': '2025-05-01T08:30:00.000Z',
      };

      final comment = Comment.fromJson(legacy);
      expect(comment.rating, isNull);
      expect(comment.conditions, isEmpty);
      expect(comment.gpsVerified, isFalse);
      expect(comment.coverageRatio, isNull);
    });
  });

  group('SummitLog D2 JSON round-trip', () {
    test('parses and serializes ascent_seconds and ascent_verified', () {
      final json = <String, dynamic>{
        'id': 'log000000000001',
        'date': '2026-11-18T09:00:00.000Z',
        'collectionId': 'summit_logs',
        'collectionName': 'summit_logs',
        'text': 'Fast climb to Omu',
        'author': 'actor0000000001',
        'trail': 'trail0000000001',
        'ascent_seconds': 5420,
        'ascent_verified': true,
        'gps_verified': true,
        'coverage_ratio': 0.91,
        'created': '2026-11-18T12:00:00.000Z',
        'updated': '2026-11-18T12:00:00.000Z',
      };

      final log = SummitLog.fromJson(json);
      expect(log.ascentSeconds, 5420);
      expect(log.ascentVerified, isTrue);
      expect(log.gpsVerified, isTrue);
      expect(log.coverageRatio, 0.91);

      final encoded = log.toJson();
      expect(encoded['ascent_seconds'], 5420);
      expect(encoded['ascent_verified'], isTrue);
      expect(encoded['gps_verified'], isTrue);
      expect(encoded['coverage_ratio'], 0.91);
      expect(SummitLog.fromJson(encoded), log);
    });

    test('handles legacy payload without ascent fields', () {
      final legacy = <String, dynamic>{
        'id': 'log000000000002',
        'date': '2025-07-04T09:00:00.000Z',
        'collectionId': 'summit_logs',
        'collectionName': 'summit_logs',
        'created': '2025-07-04T15:00:00.000Z',
        'updated': '2025-07-04T15:00:00.000Z',
      };

      final log = SummitLog.fromJson(legacy);
      expect(log.ascentSeconds, isNull);
      expect(log.ascentVerified, isFalse);
      expect(log.gpsVerified, isFalse);
      expect(log.coverageRatio, isNull);
    });
  });

  group('Trail D2 JSON round-trip', () {
    test('parses and serializes rating_avg, rating_count, ascent_count', () {
      final json = <String, dynamic>{
        'id': 'trail0000000001',
        'name': 'Jepii Mici',
        'created': '2026-01-01T00:00:00.000Z',
        'updated': '2026-01-01T00:00:00.000Z',
        'rating_avg': 4.6,
        'rating_count': 18,
        'ascent_count': 42,
      };

      final trail = Trail.fromJson(json);
      expect(trail.ratingAvg, 4.6);
      expect(trail.ratingCount, 18);
      expect(trail.ascentCount, 42);

      final encoded = trail.toJson();
      expect(encoded['rating_avg'], 4.6);
      expect(encoded['rating_count'], 18);
      expect(encoded['ascent_count'], 42);
      expect(Trail.fromJson(encoded), trail);
    });

    test('defaults rating and ascent stats to zero when omitted', () {
      final legacy = <String, dynamic>{
        'id': 'trail0000000002',
        'name': 'Legacy Trail',
        'created': '2025-01-01T00:00:00.000Z',
        'updated': '2025-01-01T00:00:00.000Z',
      };

      final trail = Trail.fromJson(legacy);
      expect(trail.ratingAvg, 0.0);
      expect(trail.ratingCount, 0);
      expect(trail.ascentCount, 0);
      expect(defaultTrailSearchAttributes, contains('rating_avg'));
      expect(defaultTrailSearchAttributes, contains('rating_count'));
    });
  });

  group('TrailSearchResult D2 JSON round-trip', () {
    Map<String, dynamic> baseHit() => {
      'id': 'trail0000000001',
      'author': 'actor0000000001',
      'author_name': 'Ion',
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
      'like_count': 5,
      'gpx': '',
      '_geo': {'lat': 45.4, 'lng': 25.5},
    };

    test('parses and serializes rating_avg and rating_count', () {
      final json = {
        ...baseHit(),
        'rating_avg': 4.8,
        'rating_count': 27,
      };

      final result = TrailSearchResult.fromJson(json);
      expect(result.ratingAvg, 4.8);
      expect(result.ratingCount, 27);

      final encoded = jsonDecode(jsonEncode(result.toJson()))
          as Map<String, dynamic>;
      expect(encoded['rating_avg'], 4.8);
      expect(encoded['rating_count'], 27);
      expect(TrailSearchResult.fromJson(encoded), result);
    });

    test('defaults rating_avg and rating_count on legacy hit', () {
      final result = TrailSearchResult.fromJson(baseHit());
      expect(result.ratingAvg, 0.0);
      expect(result.ratingCount, 0);
    });
  });

  group('MountainWeatherSummary D2 JSON parsing', () {
    Map<String, dynamic> baseWeather() => {
      'elevationM': 2200,
      'temperatureC': 4.5,
      'apparentTempC': 1.0,
      'windGustsKmh': 35,
      'ridgeWindPeakKmh': 52,
      'ridgeWindSeverity': 'moderate',
      'freezingLevelM': 2450,
      'freezingOnTrail': false,
      'snowDepthCm': 12.5,
      'thunderstormRisk': false,
      'attribution': 'Open-Meteo',
    };

    test('parses atArrival, daily, rain3dMm, and sunset', () {
      final json = {
        ...baseWeather(),
        'atArrival': {
          'time': '2026-11-20T12:00',
          'temperatureC': 2.3,
          'ridgeWindKmh': 44.5,
          'precipProbability': 30,
          'weatherCode': 3,
        },
        'daily': [
          {
            'date': '2026-11-20',
            'weatherCode': 3,
            'tMaxC': 6.0,
            'tMinC': -1.5,
            'precipMm': 1.2,
          },
          {
            'date': '2026-11-21',
            'weatherCode': 61,
            'tMaxC': 4.0,
            'tMinC': -3.0,
            'precipMm': 8.4,
          },
        ],
        'rain3dMm': 14.7,
        'sunset': '2026-11-20T16:44:00+02:00',
      };

      final weather = MountainWeatherSummary.fromJson(json);
      expect(weather.atArrival, isNotNull);
      expect(weather.atArrival!.time, '2026-11-20T12:00');
      expect(weather.atArrival!.temperatureC, 2.3);
      expect(weather.atArrival!.ridgeWindKmh, 44.5);
      expect(weather.atArrival!.precipProbability, 30);
      expect(weather.atArrival!.weatherCode, 3);
      expect(weather.daily, hasLength(2));
      expect(weather.daily.first.date, '2026-11-20');
      expect(weather.daily.first.tMaxC, 6.0);
      expect(weather.daily.first.tMinC, -1.5);
      expect(weather.daily.first.precipMm, 1.2);
      expect(weather.daily.last.weatherCode, 61);
      expect(weather.rain3dMm, 14.7);
      expect(weather.sunset, '2026-11-20T16:44:00+02:00');
    });

    test('handles legacy payload without D2 fields', () {
      final weather = MountainWeatherSummary.fromJson(baseWeather());
      expect(weather.elevationM, 2200.0);
      expect(weather.atArrival, isNull);
      expect(weather.daily, isEmpty);
      expect(weather.rain3dMm, isNull);
      expect(weather.sunset, isNull);
    });
  });

  group('TrailLeaderboard contract JSON fixture', () {
    test('parses complete leaderboard payload', () {
      final fixture = <String, dynamic>{
        'trail': 'trail1234567890',
        'period': 'month',
        'total_ascents': 42,
        'summit': {'lat': 45.4435, 'lon': 25.4562, 'ele': 2505.0},
        'rows': [
          {
            'rank': 1,
            'actor': {
              'id': 'actor0000000001',
              'username': 'Ion Popescu',
              'preferred_username': 'ion.popescu',
              'domain': 'trasee.skillfy.ro',
              'icon': 'avatar.jpg',
            },
            'summit_log': 'log000000000001',
            'date': '2026-11-18T10:30:00Z',
            'ascent_seconds': 5420,
          },
          {
            'rank': 2,
            'actor': {
              'id': 'actor0000000002',
              'username': 'Maria',
              'preferred_username': 'maria',
              'domain': null,
              'icon': null,
            },
            'summit_log': 'log000000000002',
            'date': '2026-11-17T08:15:00Z',
            'ascent_seconds': 5890,
          },
        ],
        'me': {
          'rank': 3,
          'total': 42,
          'best_seconds': 6100,
          'last_seconds': 6100,
          'previous_seconds': 6400,
        },
      };

      final lb = TrailLeaderboard.fromJson(fixture);
      expect(lb.trailId, 'trail1234567890');
      expect(lb.period, LeaderboardPeriod.month);
      expect(lb.totalAscents, 42);
      expect(lb.summit, isNotNull);
      expect(lb.summit!.lat, 45.4435);
      expect(lb.summit!.lon, 25.4562);
      expect(lb.summit!.ele, 2505.0);
      expect(lb.rows, hasLength(2));
      expect(lb.rows.first.rank, 1);
      expect(lb.rows.first.actor.id, 'actor0000000001');
      expect(lb.rows.first.actor.username, 'Ion Popescu');
      expect(lb.rows.first.actor.preferredUsername, 'ion.popescu');
      expect(lb.rows.first.actor.domain, 'trasee.skillfy.ro');
      expect(lb.rows.first.actor.icon, 'avatar.jpg');
      expect(lb.rows.first.summitLogId, 'log000000000001');
      expect(lb.rows.first.date, '2026-11-18T10:30:00Z');
      expect(lb.rows.first.ascentSeconds, 5420);
      expect(lb.me, isNotNull);
      expect(lb.me!.rank, 3);
      expect(lb.me!.total, 42);
      expect(lb.me!.bestSeconds, 6100);
      expect(lb.me!.lastSeconds, 6100);
      expect(lb.me!.previousSeconds, 6400);
    });

    test('parses anonymous payload and all/friends/unknown periods', () {
      final all = TrailLeaderboard.fromJson({
        'trail': 't1',
        'period': 'all',
        'total_ascents': 0,
        'summit': null,
        'rows': <dynamic>[],
        'me': null,
      });
      expect(all.period, LeaderboardPeriod.all);
      expect(all.summit, isNull);
      expect(all.me, isNull);
      expect(all.rows, isEmpty);

      final friends = TrailLeaderboard.fromJson({
        'trail': 't1',
        'period': 'friends',
        'total_ascents': 1,
        'rows': <dynamic>[],
      });
      expect(friends.period, LeaderboardPeriod.friends);

      final unknown = TrailLeaderboard.fromJson({
        'trail': 't1',
        'period': 'year',
      });
      expect(unknown.period, LeaderboardPeriod.month);
    });
  });
}
