import 'package:dio/dio.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/util/app_config.dart';
import 'package:hiiko/util/pb_filter.dart';

String _authorHandle(Trail trail) {
  final author = trail.expand?.author;
  if (author != null) {
    final user = author.preferredUsername.trim().isNotEmpty
        ? author.preferredUsername.trim()
        : author.username.trim();
    if (user.isNotEmpty) {
      final domain = author.domain?.trim() ?? '';
      if (domain.isNotEmpty && !author.isLocal) {
        return '@$user@$domain';
      }
      return '@$user';
    }
  }
  return '@${trail.author}';
}

Future<String?> trailShareUrl(
  Trail trail, {
  required Dio api,
  required String? myActorId,
}) async {
  if (trail.id.isEmpty) return null;

  final handle = _authorHandle(trail);
  final baseUrl = '$kDefaultServerUrl/trail/view/$handle/${trail.id}';

  if (trail.public) {
    return baseUrl;
  }

  if (myActorId == null || myActorId.isEmpty || trail.author != myActorId) {
    return null;
  }

  String? token;
  final safeTrailId = escapePbFilterValue(trail.id);
  try {
    final existingRes = await api.get(
      '/trail-link-share',
      queryParameters: {'filter': "trail='$safeTrailId'"},
    );
    final data = existingRes.data;
    if (data is Map) {
      final items = data['items'];
      if (items is List) {
        for (final raw in items) {
          if (raw is! Map) continue;
          final perm = raw['permission']?.toString();
          final tok = raw['token']?.toString().trim();
          if (perm == 'view' && tok != null && tok.isNotEmpty) {
            token = tok;
            break;
          }
        }
      }
    }
  } catch (_) {
    // Fall through to creation attempt.
  }

  if (token == null) {
    final createRes = await api.put(
      '/trail-link-share',
      data: {'trail': trail.id, 'permission': 'view'},
    );
    final created = createRes.data;
    if (created is Map) {
      final tok = created['token']?.toString().trim();
      if (tok != null && tok.isNotEmpty) {
        token = tok;
      }
    }
  }

  if (token == null || token.isEmpty) return null;
  return '$baseUrl?share=${Uri.encodeQueryComponent(token)}';
}
