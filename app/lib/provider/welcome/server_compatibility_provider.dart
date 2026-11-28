import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/util/app_config.dart';
import 'package:hiiko/util/server_compatibility.dart';

part 'server_compatibility_provider.g.dart';

/// Whether the fixed backend server ([kDefaultServerUrl]) is compatible with
/// the app.
@riverpod
Future<ServerCompatibility> serverCompatibility(Ref ref) {
  return checkServerCompatibility(ref.read(apiProvider), kDefaultServerUrl);
}

/// Whether the server is known to be incompatible — what the login screen
/// blocks on.
///
/// False while the check is still running or could not tell: blocking on
/// anything less than a definite answer would lock people out of a working
/// server over a moment offline.
@riverpod
bool selectedServerIncompatible(Ref ref) {
  return ref.watch(
    serverCompatibilityProvider.select((s) => s.value?.isIncompatible ?? false),
  );
}
