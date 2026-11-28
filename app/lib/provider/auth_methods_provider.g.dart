// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'auth_methods_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// Fetches the sign-in options of the fixed backend server.
///
/// Auto-disposed so re-triggering a login after a failed/cancelled attempt
/// refetches fresh single-use PKCE `state`/`codeVerifier` values.

@ProviderFor(authMethods)
final authMethodsProvider = AuthMethodsProvider._();

/// Fetches the sign-in options of the fixed backend server.
///
/// Auto-disposed so re-triggering a login after a failed/cancelled attempt
/// refetches fresh single-use PKCE `state`/`codeVerifier` values.

final class AuthMethodsProvider
    extends
        $FunctionalProvider<
          AsyncValue<AuthMethods>,
          AuthMethods,
          FutureOr<AuthMethods>
        >
    with $FutureModifier<AuthMethods>, $FutureProvider<AuthMethods> {
  /// Fetches the sign-in options of the fixed backend server.
  ///
  /// Auto-disposed so re-triggering a login after a failed/cancelled attempt
  /// refetches fresh single-use PKCE `state`/`codeVerifier` values.
  AuthMethodsProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'authMethodsProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$authMethodsHash();

  @$internal
  @override
  $FutureProviderElement<AuthMethods> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<AuthMethods> create(Ref ref) {
    return authMethods(ref);
  }
}

String _$authMethodsHash() => r'7e892e177f1c9bce5d68c6038a1016b05bdcdc79';
