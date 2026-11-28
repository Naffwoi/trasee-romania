import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/util/pb_filter.dart';

/// Count of public trails authored by the currently signed-in user.
///
/// Guests resolve immediately to `0` without making any HTTP request.
final mePublicHikeCountProvider = FutureProvider<int>((ref) async {
  final user = await ref.watch(authProvider.future);
  if (user == null || user.actorId.isEmpty) {
    return 0;
  }

  try {
    final api = ref.read(apiProvider);
    final author = escapePbFilterValue(user.actorId);
    final response = await api.get(
      '/trail',
      queryParameters: {
        'filter': "author='$author'&&public=true",
        'perPage': 1,
        'fields': 'id',
      },
    );
    final data = response.data;
    if (data is Map) {
      return (data['totalItems'] as num?)?.toInt() ?? 0;
    }
    return 0;
  } catch (_) {
    return 0;
  }
});
