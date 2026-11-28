// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'trail_search_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(TrailSearchNotifier)
final trailSearchProvider = TrailSearchNotifierProvider._();

final class TrailSearchNotifierProvider
    extends $AsyncNotifierProvider<TrailSearchNotifier, TrailSearchState> {
  TrailSearchNotifierProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'trailSearchProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$trailSearchNotifierHash();

  @$internal
  @override
  TrailSearchNotifier create() => TrailSearchNotifier();
}

String _$trailSearchNotifierHash() =>
    r'abdc223ca0da6e1d016d552f2efc4e2d12fdf5b5';

abstract class _$TrailSearchNotifier extends $AsyncNotifier<TrailSearchState> {
  FutureOr<TrailSearchState> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref =
        this.ref as $Ref<AsyncValue<TrailSearchState>, TrailSearchState>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AsyncValue<TrailSearchState>, TrailSearchState>,
              AsyncValue<TrailSearchState>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
