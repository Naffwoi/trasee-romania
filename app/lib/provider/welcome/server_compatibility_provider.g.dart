// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'server_compatibility_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// Whether the fixed backend server ([kDefaultServerUrl]) is compatible with
/// the app.

@ProviderFor(serverCompatibility)
final serverCompatibilityProvider = ServerCompatibilityProvider._();

/// Whether the fixed backend server ([kDefaultServerUrl]) is compatible with
/// the app.

final class ServerCompatibilityProvider
    extends
        $FunctionalProvider<
          AsyncValue<ServerCompatibility>,
          ServerCompatibility,
          FutureOr<ServerCompatibility>
        >
    with
        $FutureModifier<ServerCompatibility>,
        $FutureProvider<ServerCompatibility> {
  /// Whether the fixed backend server ([kDefaultServerUrl]) is compatible with
  /// the app.
  ServerCompatibilityProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'serverCompatibilityProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$serverCompatibilityHash();

  @$internal
  @override
  $FutureProviderElement<ServerCompatibility> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<ServerCompatibility> create(Ref ref) {
    return serverCompatibility(ref);
  }
}

String _$serverCompatibilityHash() =>
    r'dfee5c20c5f5ce29da70fdf4f3b1aef9f7afae7a';

/// Whether the server is known to be incompatible — what the login screen
/// blocks on.
///
/// False while the check is still running or could not tell: blocking on
/// anything less than a definite answer would lock people out of a working
/// server over a moment offline.

@ProviderFor(selectedServerIncompatible)
final selectedServerIncompatibleProvider =
    SelectedServerIncompatibleProvider._();

/// Whether the server is known to be incompatible — what the login screen
/// blocks on.
///
/// False while the check is still running or could not tell: blocking on
/// anything less than a definite answer would lock people out of a working
/// server over a moment offline.

final class SelectedServerIncompatibleProvider
    extends $FunctionalProvider<bool, bool, bool>
    with $Provider<bool> {
  /// Whether the server is known to be incompatible — what the login screen
  /// blocks on.
  ///
  /// False while the check is still running or could not tell: blocking on
  /// anything less than a definite answer would lock people out of a working
  /// server over a moment offline.
  SelectedServerIncompatibleProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'selectedServerIncompatibleProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$selectedServerIncompatibleHash();

  @$internal
  @override
  $ProviderElement<bool> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  bool create(Ref ref) {
    return selectedServerIncompatible(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(bool value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<bool>(value),
    );
  }
}

String _$selectedServerIncompatibleHash() =>
    r'ab69b4ef70bb4257fef3a7e02f9caed86f8a49ec';
