import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/models/actor.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/util/trail/trail_share_link.dart';

class _CapturingAdapter implements HttpClientAdapter {
  _CapturingAdapter(this.handler);

  final ResponseBody Function(RequestOptions options) handler;
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

Actor _actor({
  String id = 'actor0000000001',
  String preferredUsername = 'ion.popescu',
  String username = 'Ion Popescu',
  String? domain,
  bool isLocal = true,
}) => Actor(
  id: id,
  collectionId: 'actors',
  collectionName: 'actors',
  created: DateTime.utc(2026, 1, 1),
  updated: DateTime.utc(2026, 1, 1),
  username: username,
  preferredUsername: preferredUsername,
  domain: domain,
  isLocal: isLocal,
  iri: '',
  inbox: '',
  publicKey: '',
  lastFetched: '',
  user: 'user1',
);

Trail _trail({
  String id = 'trail0000000001',
  String author = 'actor0000000001',
  bool public = true,
  Actor? expandedAuthor,
}) => Trail(
  id: id,
  name: 'Vf. Omu',
  author: author,
  public: public,
  created: DateTime.utc(2026, 1, 1),
  updated: DateTime.utc(2026, 1, 1),
  expand: expandedAuthor == null ? null : TrailExpand(author: expandedAuthor),
);

void main() {
  group('trailShareUrl', () {
    test('builds public URL from expand.author (local and federated) with no HTTP calls', () async {
      final adapter = _CapturingAdapter((_) => ResponseBody.fromString('{}', 500));
      final dio = Dio(BaseOptions(baseUrl: 'https://trasee.skillfy.ro/api/v1'))
        ..httpClientAdapter = adapter;

      final localUrl = await trailShareUrl(
        _trail(expandedAuthor: _actor(preferredUsername: 'ion', isLocal: true)),
        api: dio,
        myActorId: null,
      );
      expect(
        localUrl,
        'https://trasee.skillfy.ro/trail/view/@ion/trail0000000001',
      );

      final fedUrl = await trailShareUrl(
        _trail(
          expandedAuthor: _actor(
            preferredUsername: 'maria',
            domain: 'munti.example',
            isLocal: false,
          ),
        ),
        api: dio,
        myActorId: null,
      );
      expect(
        fedUrl,
        'https://trasee.skillfy.ro/trail/view/@maria@munti.example/trail0000000001',
      );

      final fallbackUrl = await trailShareUrl(
        _trail(author: 'actor0000000099'),
        api: dio,
        myActorId: null,
      );
      expect(
        fallbackUrl,
        'https://trasee.skillfy.ro/trail/view/@actor0000000099/trail0000000001',
      );
      expect(adapter.requests, isEmpty);
    });

    test('returns null for someone else\'s private trail or guest on private trail', () async {
      final adapter = _CapturingAdapter((_) => ResponseBody.fromString('{}', 500));
      final dio = Dio(BaseOptions(baseUrl: 'https://trasee.skillfy.ro/api/v1'))
        ..httpClientAdapter = adapter;

      final privateTrail = _trail(
        public: false,
        author: 'owner_actor_001',
        expandedAuthor: _actor(id: 'owner_actor_001', preferredUsername: 'ana'),
      );

      expect(
        await trailShareUrl(privateTrail, api: dio, myActorId: 'other_actor_002'),
        isNull,
      );
      expect(
        await trailShareUrl(privateTrail, api: dio, myActorId: null),
        isNull,
      );
      expect(adapter.requests, isEmpty);
    });

    test('reuses existing view share token for owner\'s private trail', () async {
      final adapter = _CapturingAdapter((options) {
        if (options.method == 'GET' && options.path == '/trail-link-share') {
          return ResponseBody.fromString(
            jsonEncode({
              'items': [
                {
                  'id': 'share1',
                  'trail': 'trail0000000001',
                  'permission': 'view',
                  'token': 'tok_existing_123',
                },
              ],
            }),
            200,
            headers: {
              Headers.contentTypeHeader: [Headers.jsonContentType],
            },
          );
        }
        return ResponseBody.fromString('{}', 500);
      });
      final dio = Dio(BaseOptions(baseUrl: 'https://trasee.skillfy.ro/api/v1'))
        ..httpClientAdapter = adapter;

      final url = await trailShareUrl(
        _trail(
          public: false,
          author: 'actor0000000001',
          expandedAuthor: _actor(preferredUsername: 'ion', isLocal: true),
        ),
        api: dio,
        myActorId: 'actor0000000001',
      );

      expect(
        url,
        'https://trasee.skillfy.ro/trail/view/@ion/trail0000000001?share=tok_existing_123',
      );
      expect(adapter.requests, hasLength(1));
      expect(adapter.requests.first.method, 'GET');
    });

    test('creates new view share token when owner\'s private trail has none', () async {
      final adapter = _CapturingAdapter((options) {
        if (options.method == 'GET' && options.path == '/trail-link-share') {
          return ResponseBody.fromString(
            jsonEncode({'items': <dynamic>[]}),
            200,
            headers: {
              Headers.contentTypeHeader: [Headers.jsonContentType],
            },
          );
        }
        if (options.method == 'PUT' && options.path == '/trail-link-share') {
          return ResponseBody.fromString(
            jsonEncode({
              'id': 'share2',
              'trail': 'trail0000000001',
              'permission': 'view',
              'token': 'tok_created_456',
            }),
            200,
            headers: {
              Headers.contentTypeHeader: [Headers.jsonContentType],
            },
          );
        }
        return ResponseBody.fromString('{}', 500);
      });
      final dio = Dio(BaseOptions(baseUrl: 'https://trasee.skillfy.ro/api/v1'))
        ..httpClientAdapter = adapter;

      final url = await trailShareUrl(
        _trail(
          public: false,
          author: 'actor0000000001',
          expandedAuthor: _actor(preferredUsername: 'ion', isLocal: true),
        ),
        api: dio,
        myActorId: 'actor0000000001',
      );

      expect(
        url,
        'https://trasee.skillfy.ro/trail/view/@ion/trail0000000001?share=tok_created_456',
      );
      expect(adapter.requests, hasLength(2));
      expect(adapter.requests[0].method, 'GET');
      expect(adapter.requests[1].method, 'PUT');
      expect(adapter.requests[1].data, {
        'trail': 'trail0000000001',
        'permission': 'view',
      });
    });
  });
}
