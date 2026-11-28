import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/models/community_post.dart';
import 'package:hiiko/models/global_search_models.dart';

void main() {
  const baseUrl = 'https://trasee.skillfy.ro';

  group('resolveCommunityFileUrl', () {
    test('returns null for null or blank input', () {
      expect(
        resolveCommunityFileUrl(
          null,
          collectionId: 'trails',
          recordId: 't1',
          baseUrl: baseUrl,
        ),
        isNull,
      );
      expect(
        resolveCommunityFileUrl(
          '   ',
          collectionId: 'trails',
          recordId: 't1',
          baseUrl: baseUrl,
        ),
        isNull,
      );
    });

    test('keeps absolute http/https URLs untouched', () {
      expect(
        resolveCommunityFileUrl(
          'https://cdn.example.ro/img.jpg',
          collectionId: 'trails',
          recordId: 't1',
          baseUrl: baseUrl,
        ),
        'https://cdn.example.ro/img.jpg',
      );
    });

    test('resolves leading-slash paths against baseUrl', () {
      expect(
        resolveCommunityFileUrl(
          '/api/v1/files/trails/t1/pic.jpg',
          collectionId: 'trails',
          recordId: 't1',
          baseUrl: '$baseUrl/',
        ),
        'https://trasee.skillfy.ro/api/v1/files/trails/t1/pic.jpg',
      );
    });

    test('resolves relative PocketBase filenames against collection and record', () {
      expect(
        resolveCommunityFileUrl(
          'photo_123.jpg',
          collectionId: 'trails',
          recordId: 't1',
          baseUrl: baseUrl,
        ),
        'https://trasee.skillfy.ro/api/v1/files/trails/t1/photo_123.jpg',
      );
    });
  });

  group('CommunityPost.fromFeedRow', () {
    test('returns null when expand.item is missing or type is unknown', () {
      expect(
        CommunityPost.fromFeedRow({'id': 'f1', 'type': 'trail'}),
        isNull,
      );
      expect(
        CommunityPost.fromFeedRow({
          'id': 'f2',
          'type': 'trail',
          'expand': <String, dynamic>{},
        }),
        isNull,
      );
      expect(
        CommunityPost.fromFeedRow({
          'id': 'f3',
          'type': 'unknown_type',
          'expand': {
            'item': {'id': 'x1'},
          },
        }),
        isNull,
      );
    });

    test('parses trail feed row with resolved photos, thumbnail, stats, and likes', () {
      final post = CommunityPost.fromFeedRow(
        {
          'id': 'feed-1',
          'type': 'trail',
          'created': '2026-08-12T10:30:00.000Z',
          'expand': {
            'author': {
              'id': 'actor-ana',
              'collectionId': 'actors',
              'username': 'Ana Munteanu',
              'preferred_username': 'ana',
              'icon': 'avatar.png',
            },
            'item': {
              'id': 'trail-omu',
              'collectionId': 'trails',
              'name': 'Cabana Omu din Bușteni',
              'location': 'Bucegi',
              'completed': true,
              'photos': ['p1.jpg', 'https://cdn.example.ro/p2.jpg'],
              'thumbnail': 1,
              'polyline': '_p~iF~ps|U_ulLnnqC',
              'distance': 14200,
              'elevation_gain': 1150,
              'duration': 18000,
              'description': '<p>Vedere <b>superbă</b> spre creastă.</p>',
              'like_count': 7,
              'likes': ['actor-me', 'actor-2'],
            },
          },
        },
        myActorId: 'actor-me',
        baseUrl: baseUrl,
      );

      expect(post, isNotNull);
      expect(post!.kind, CommunityPostKind.trail);
      expect(post.id, 'trail-omu');
      expect(post.trailId, 'trail-omu');
      expect(post.authorId, 'actor-ana');
      expect(post.authorName, 'Ana Munteanu');
      expect(post.authorHandle, 'ana');
      expect(
        post.authorAvatar,
        'https://trasee.skillfy.ro/api/v1/files/actors/actor-ana/avatar.png',
      );
      expect(post.title, 'Cabana Omu din Bușteni');
      expect(post.location, 'Bucegi');
      expect(post.completed, isTrue);
      expect(post.photos, [
        'https://trasee.skillfy.ro/api/v1/files/trails/trail-omu/p1.jpg',
        'https://cdn.example.ro/p2.jpg',
      ]);
      expect(post.thumbnail, 'https://cdn.example.ro/p2.jpg');
      expect(post.polyline, '_p~iF~ps|U_ulLnnqC');
      expect(post.distanceM, 14200);
      expect(post.gainM, 1150);
      expect(post.durationS, 18000);
      expect(post.text, 'Vedere superbă spre creastă.');
      expect(post.likeCount, 7);
      expect(post.likedByMe, isTrue);
    });

    test('parses summit_log feed row expanding trail for polyline, id, and title fallback', () {
      final post = CommunityPost.fromFeedRow(
        {
          'id': 'feed-sl-1',
          'type': 'summit_log',
          'created': '2026-08-14T12:00:00.000Z',
          'expand': {
            'item': {
              'id': 'sl-1',
              'collectionId': 'summit_logs',
              'text': '<p>Zăpadă pe șa, dar traseu curat.</p>',
              'photos': ['summit.jpg'],
              'distance': 9800,
              'elevation_gain': 820,
              'ascent_seconds': 11400,
              'expand': {
                'author': {
                  'id': 'actor-ion',
                  'username': 'Ion',
                  'preferred_username': 'ion',
                  'icon': 'https://cdn.example.ro/ion.jpg',
                },
                'trail': {
                  'id': 'trail-moldoveanu',
                  'name': 'Vârful Moldoveanu',
                  'location': 'Făgăraș',
                  'polyline': '_p~iF~ps|U_ulLnnqC',
                },
              },
            },
          },
        },
        myActorId: 'actor-me',
        baseUrl: baseUrl,
      );

      expect(post, isNotNull);
      expect(post!.kind, CommunityPostKind.summitLog);
      expect(post.id, 'sl-1');
      expect(post.trailId, 'trail-moldoveanu');
      expect(post.title, 'Vârful Moldoveanu');
      expect(post.location, 'Făgăraș');
      expect(post.completed, isTrue);
      expect(post.polyline, '_p~iF~ps|U_ulLnnqC');
      expect(post.photos, [
        'https://trasee.skillfy.ro/api/v1/files/summit_logs/sl-1/summit.jpg',
      ]);
      expect(post.distanceM, 9800);
      expect(post.gainM, 820);
      expect(post.durationS, 11400);
      expect(post.text, 'Zăpadă pe șa, dar traseu curat.');
      expect(post.likeCount, 0);
      expect(post.likedByMe, isFalse);
    });

    test('parses list feed row with list id and null trailId', () {
      final post = CommunityPost.fromFeedRow(
        {
          'id': 'feed-list-1',
          'type': 'list',
          'created': '2026-08-15T09:00:00.000Z',
          'expand': {
            'item': {
              'id': 'list-99',
              'collectionId': 'lists',
              'name': 'Ture de toamnă',
              'description': '<p>Cele mai frumoase păduri.</p>',
              'avatar': 'cover.jpg',
              'expand': {
                'author': {
                  'id': 'actor-mara',
                  'username': 'Mara',
                  'preferred_username': 'mara',
                },
              },
            },
          },
        },
        baseUrl: baseUrl,
      );

      expect(post, isNotNull);
      expect(post!.kind, CommunityPostKind.list);
      expect(post.id, 'list-99');
      expect(post.trailId, isNull);
      expect(post.authorName, 'Mara');
      expect(post.authorHandle, 'mara');
      expect(post.title, 'Ture de toamnă');
      expect(
        post.thumbnail,
        'https://trasee.skillfy.ro/api/v1/files/lists/list-99/cover.jpg',
      );
      expect(post.text, 'Cele mai frumoase păduri.');
    });
  });

  group('CommunityPost.fromSearchHit', () {
    test('maps TrailSearchResult with resolved URLs, likes, and polyline', () {
      const hit = TrailSearchResult(
        id: 't-search-1',
        author: 'actor-radu',
        authorName: 'radu',
        authorAvatar: '/api/v1/files/actors/actor-radu/a.jpg',
        name: 'Piatra Mare prin 7 Scări',
        description: '<p>Canion spectaculos</p>',
        location: 'Brașov',
        distance: 11200,
        elevationGain: 950,
        elevationLoss: 950,
        duration: 14400,
        difficulty: 1,
        completed: true,
        date: 1755000000,
        created: 1755000000,
        public: true,
        thumbnail: 'thumb.jpg',
        polyline: '_p~iF~ps|U_ulLnnqC',
        likes: ['actor-me'],
        likeCount: 12,
        gpx: 'track.gpx',
        geo: GeoLocation(lat: 45.56, lng: 25.64),
      );

      final post = CommunityPost.fromSearchHit(
        hit,
        myActorId: 'actor-me',
        baseUrl: baseUrl,
      );

      expect(post.id, 't-search-1');
      expect(post.kind, CommunityPostKind.trail);
      expect(post.trailId, 't-search-1');
      expect(post.authorId, 'actor-radu');
      expect(post.authorName, 'radu');
      expect(post.authorHandle, 'radu');
      expect(
        post.authorAvatar,
        'https://trasee.skillfy.ro/api/v1/files/actors/actor-radu/a.jpg',
      );
      expect(
        post.thumbnail,
        'https://trasee.skillfy.ro/api/v1/files/trails/t-search-1/thumb.jpg',
      );
      expect(post.photos, isEmpty);
      expect(post.polyline, '_p~iF~ps|U_ulLnnqC');
      expect(post.distanceM, 11200);
      expect(post.gainM, 950);
      expect(post.durationS, 14400);
      expect(post.text, 'Canion spectaculos');
      expect(post.likeCount, 12);
      expect(post.likedByMe, isTrue);
      expect(post.completed, isTrue);
    });
  });
}
