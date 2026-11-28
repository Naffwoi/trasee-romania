// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'trail_leaderboard_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(trailLeaderboard)
final trailLeaderboardProvider = TrailLeaderboardFamily._();

final class TrailLeaderboardProvider
    extends
        $FunctionalProvider<
          AsyncValue<TrailLeaderboard>,
          TrailLeaderboard,
          FutureOr<TrailLeaderboard>
        >
    with $FutureModifier<TrailLeaderboard>, $FutureProvider<TrailLeaderboard> {
  TrailLeaderboardProvider._({
    required TrailLeaderboardFamily super.from,
    required (String, LeaderboardPeriod) super.argument,
  }) : super(
         retry: null,
         name: r'trailLeaderboardProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$trailLeaderboardHash();

  @override
  String toString() {
    return r'trailLeaderboardProvider'
        ''
        '$argument';
  }

  @$internal
  @override
  $FutureProviderElement<TrailLeaderboard> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<TrailLeaderboard> create(Ref ref) {
    final argument = this.argument as (String, LeaderboardPeriod);
    return trailLeaderboard(ref, argument.$1, argument.$2);
  }

  @override
  bool operator ==(Object other) {
    return other is TrailLeaderboardProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$trailLeaderboardHash() => r'52771af2f9637f05f6484b9e6d5ec007f1e33f4c';

final class TrailLeaderboardFamily extends $Family
    with
        $FunctionalFamilyOverride<
          FutureOr<TrailLeaderboard>,
          (String, LeaderboardPeriod)
        > {
  TrailLeaderboardFamily._()
    : super(
        retry: null,
        name: r'trailLeaderboardProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  TrailLeaderboardProvider call(String trailId, LeaderboardPeriod period) =>
      TrailLeaderboardProvider._(argument: (trailId, period), from: this);

  @override
  String toString() => r'trailLeaderboardProvider';
}
