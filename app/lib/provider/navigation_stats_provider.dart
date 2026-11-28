import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart' show Provider;
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:geolocator/geolocator.dart' as geo;
import 'package:maplibre/maplibre.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:hiiko/models/navigate_response.dart';
import 'package:hiiko/services/power/mountain_motion_channel.dart';
import 'package:hiiko/services/tracelet_position_source.dart'
    show hasUsableAltitude;
import 'package:hiiko/util/navigation/baro_altitude_filter.dart';
import 'package:hiiko/util/navigation/nav_fix.dart' show FilteredFix;
import 'package:hiiko/util/navigation/weighted_gps_altitude_filter.dart';

part 'navigation_stats_provider.freezed.dart';
part 'navigation_stats_provider.g.dart';

// ---------------------------------------------------------------------------
// State
// ---------------------------------------------------------------------------

/// Immutable snapshot of live navigation statistics for a single navigation
/// session.
///
/// Session-only in-memory state (mirrors [NavigationState]): discarded
/// when the family entry is disposed on screen exit. All values are derived
/// from the GPS [Position] stream fed via [NavigationStatsNotifier.onPosition].
///
/// Implemented as a [freezed] class so `copyWith`/equality are generated.
@freezed
abstract class NavigationStats with _$NavigationStats {
  const factory NavigationStats({
    /// Wall-clock elapsed time since the first GPS fix, excluding paused time.
    @Default(Duration.zero) Duration elapsed,

    /// Cumulative Haversine distance travelled, in metres.
    @Default(0) double distanceMeters,

    /// Cumulative positive altitude delta (ascent), in metres.
    @Default(0) double elevationGainMeters,

    /// Cumulative negative altitude delta (descent), stored as a positive
    /// metre value.
    @Default(0) double elevationLossMeters,

    /// Instantaneous GPS speed in km/h (guarded against NaN/negative).
    @Default(0) double currentSpeedKmh,

    /// Average speed in km/h (distance / elapsed).
    @Default(0) double averageSpeedKmh,

    /// Whether stat accumulation is currently frozen by the user via the
    /// manual pause button.
    @Default(false) bool isPaused,

    /// Whether stat accumulation is currently frozen because tracelet's
    /// native speed-motion engine reports the user as stationary. Distinct
    /// from [isPaused] (manual) — the two compose (frozen = either true) via
    /// [NavigationStatsNotifier._applyFrozen].
    @Default(false) bool isStationary,
  }) = _NavigationStats;
}

/// Resume-seed snapshot used to rehydrate [NavigationStats] from a persisted
/// [ActiveNavigationEntity] row after a manual app termination.
///
/// Session-scoped, value-equal via the existing freezed part — no `fromJson`
/// needed since it's constructed directly from the persisted entity's fields,
/// never (de)serialized itself.
@freezed
abstract class NavigationStatsSeed with _$NavigationStatsSeed {
  const factory NavigationStatsSeed({
    required double distanceMeters,
    required double elevationGainMeters,
    required double elevationLossMeters,
    required Duration elapsed,
    required Duration pausedAccum,
    required bool isPaused,
  }) = _NavigationStatsSeed;
}

/// One barometer sample (contract C-3 `baro`): metres relative to when the
/// barometer started.
class BaroSample {
  const BaroSample({required this.relM, required this.at});

  final double relM;
  final DateTime at;
}

/// Adapts the motion channel's `baro` events; starts the barometer on listen
/// and stops it on cancel. Empty on platforms without the plugin (tests).
Stream<BaroSample> baroSamplesFromChannel(MountainMotionChannel channel) {
  if (!channel.isSupported) return const Stream<BaroSample>.empty();
  StreamSubscription<MountainMotionEvent>? sub;
  late final StreamController<BaroSample> controller;
  controller = StreamController<BaroSample>(
    onListen: () {
      sub = channel.events
          .where((e) => e.kind == MountainMotionEventKind.baro)
          .listen((e) {
            final rel = e.baroRelM;
            if (rel == null || !rel.isFinite) return;
            controller.add(BaroSample(relM: rel, at: e.at ?? DateTime.now()));
          });
      unawaited(channel.startBarometer());
    },
    onCancel: () async {
      await sub?.cancel();
      sub = null;
      await channel.stopBarometer();
      await channel.detach();
    },
  );
  return controller.stream;
}

/// Injectable barometer source (tests override it).
final baroSampleStreamFactoryProvider =
    Provider<Stream<BaroSample> Function()>((ref) {
      return () => baroSamplesFromChannel(MountainMotionChannel());
    });

// ---------------------------------------------------------------------------
// Notifier
// ---------------------------------------------------------------------------

/// Riverpod notifier that computes live navigation statistics for a single
/// [NavigateResponse] session.
///
/// Family-keyed on [response] so each navigation session is isolated and
/// testable via a plain [ProviderContainer], exactly like
/// `navigationProvider`.
///
/// This notifier never opens its own GPS stream. It is fed purely via
/// [onPosition], called from the single broadcast stream owned by
/// `_NavigationScreenState`.
@riverpod
class NavigationStatsNotifier extends _$NavigationStatsNotifier {
  /// Altitude noise-floor (metres). Only altitude deltas at or above this
  /// magnitude are accumulated as gain/loss, so per-fix GPS jitter does not
  /// inflate elevation totals. Tunable in one place.
  /// Elevation deltas below this are drift, not climb. Public because the
  /// gap backfill in `session_gap_backfill.dart` must accumulate by exactly
  /// the same rule as the live path — two thresholds would make a resumed
  /// session's elevation depend on where the app happened to be killed.
  static const kAltitudeNoiseFloorMeters = 2.0;

  /// 1-second clock driving [NavigationStats.elapsed]. Independent of GPS
  /// cadence so the clock keeps ticking while the user stands still.
  Timer? _ticker;

  /// Wall-clock instant of the first GPS fix (start of the stopwatch).
  DateTime? _start;

  /// Total time spent frozen (manually paused and/or stationary), subtracted
  /// from wall-clock elapsed.
  Duration _pausedAccum = Duration.zero;

  /// Instant the current frozen interval began; null when not frozen.
  /// Generalizes the old `_pauseStart` to cover both manual pause and
  /// stationary freezing via [_applyFrozen], so overlapping intervals are
  /// counted once, not twice.
  DateTime? _frozenSince;

  /// Backs [NavigationStats.isPaused] — true while manually paused via the
  /// pause button.
  bool _manualPaused = false;

  /// Backs [NavigationStats.isStationary] — true while the power engine
  /// reports the user as stationary.
  bool _stationary = false;

  /// Last accumulated altitude reference (metres); null until first fix.
  double? _lastAltitude;

  /// Last position used for distance accumulation; null until first fix or
  /// after a resume re-anchor.
  Geographic? _lastPoint;

  /// Barometric altitude gain/loss hysteresis (metres). Larger than the GPS
  /// floor's 2 m would suggest? No: the barometer is smooth, so 3 m is a
  /// real 3 m — it filters door slams, wind gusts and the 5-sample lag.
  static const kBaroHysteresisMeters = 3.0;

  /// Relative barometer + DEM-learned offset (A8).
  final BaroAltitudeFilter _baro = BaroAltitudeFilter();

  /// Accuracy- and recency-weighted GPS altitude EWMA fallback (CI-3), active
  /// on [onFilteredFix] whenever the barometer is absent or stale (>10 s).
  final WeightedGpsAltitudeFilter _gpsAltFilter = WeightedGpsAltitudeFilter();

  /// Reference for barometric gain/loss; null = re-anchor on next sample.
  double? _lastBaroAltitude;

  /// [BaroAltitudeFilter.generation] the reference belongs to.
  int _baroGeneration = 0;

  /// Newest fix / baro / anchor time — judges barometer freshness.
  DateTime? _lastEventAt;

  @override
  NavigationStats build(
    NavigateResponse response, {
    NavigationStatsSeed? resume,
  }) {
    // Cancel the timer when the family entry is disposed.
    ref.onDispose(() => _ticker?.cancel());
    final baroSub = ref
        .read(baroSampleStreamFactoryProvider)()
        .listen(onBaroSample, onError: (Object _) {});
    ref.onDispose(baroSub.cancel);

    if (resume == null) {
      return const NavigationStats();
    }

    _pausedAccum = resume.pausedAccum;
    // _tick's `DateTime.now().difference(_start!) - _pausedAccum` must yield
    // `resume.elapsed` at the first tick and advance by wall time thereafter.
    // Subtracting only `elapsed` while separately restoring `_pausedAccum`
    // would double-count paused time — this formula avoids that.
    _start = DateTime.now().subtract(resume.elapsed + resume.pausedAccum);
    // A session resumed in the paused state starts with no ticker — the
    // frozen↔unfrozen transitions own the timer's lifecycle (see
    // [_applyFrozen]); a 1 Hz wakeup whose tick is a guaranteed no-op is
    // pure battery waste over an hours-long pause.
    if (!resume.isPaused) {
      _ticker ??= Timer.periodic(const Duration(seconds: 1), (_) => _tick());
    }
    // Stationary state is NOT persisted/resumed here — it is re-derived
    // within seconds of session resume via tracelet's engine re-emitting a
    // SpeedMotionEvent once tracking restarts. Any stationary interval that
    // was already in progress before termination is already folded into
    // `resume.pausedAccum`.
    _manualPaused = resume.isPaused;
    if (resume.isPaused) {
      _frozenSince = DateTime.now();
    }

    return NavigationStats(
      distanceMeters: resume.distanceMeters,
      elevationGainMeters: resume.elevationGainMeters,
      elevationLossMeters: resume.elevationLossMeters,
      isPaused: resume.isPaused,
      elapsed: resume.elapsed,
    );
  }

  /// The total time spent paused so far — not part of [NavigationStats] state
  /// but needed by the screen to persist the accumulator.
  Duration get pausedAccum => _pausedAccum;

  /// Absolute barometric altitude (m), or null without a fresh barometer or
  /// before the first terrain anchor. Used for the breadcrumb `ele`, SOS and
  /// the peak finder's observer height (A8/A10).
  double? get baroAltitudeM {
    final at = _lastEventAt;
    return at == null ? null : _baro.altitudeM(at);
  }

  /// Terrain-model elevation under a fix (A8 anchor). Never pass GPS altitude.
  void onTerrainElevation(
    double demEleM, {
    required double accuracyM,
    required DateTime at,
  }) {
    _noteEvent(at);
    _baro.addAnchor(demEleM, accuracyM: accuracyM, at: at);
  }

  /// One barometer sample: updates the filter and, when not frozen and the
  /// session has started, accumulates gain/loss with [kBaroHysteresisMeters].
  void onBaroSample(BaroSample sample) {
    _baro.addBaro(sample.relM, sample.at);
    _noteEvent(sample.at);
    if (state.isPaused || state.isStationary || _start == null) return;
    final alt = _baro.continuousAltitudeM;
    if (alt == null) return;
    if (_lastBaroAltitude == null || _baroGeneration != _baro.generation) {
      _baroGeneration = _baro.generation;
      _lastBaroAltitude = alt;
      return;
    }
    final delta = alt - _lastBaroAltitude!;
    if (delta.abs() < kBaroHysteresisMeters) return;
    state = delta > 0
        ? state.copyWith(elevationGainMeters: state.elevationGainMeters + delta)
        : state.copyWith(
            elevationLossMeters: state.elevationLossMeters - delta,
          );
    _lastBaroAltitude = alt;
  }

  void _noteEvent(DateTime at) {
    final last = _lastEventAt;
    if (last == null || at.isAfter(last)) _lastEventAt = at;
  }

  /// A distance step counts only when the fix is at least this far from the
  /// last counted point (and at least accuracy / 2). 5 m, not 3 m: the
  /// filtered output still has ≈ 2 m of 1 Hz jitter, and 3 m over-counted a
  /// replay of the 2026-11-21 hike by 9–12 % (5 m: 4 %).
  static const double minDistanceStepM = 5.0;

  /// Feeds a raw GPS [Position] (legacy path; navigation uses
  /// [onFilteredFix]). Same rules as [onFilteredFix].
  void onPosition(geo.Position pos) => _accumulate(
    lat: pos.latitude,
    lon: pos.longitude,
    accuracyM: pos.accuracy,
    speedMps: pos.speed,
    altitudeM: hasUsableAltitude(pos) ? pos.altitude : null,
    at: pos.timestamp,
    reanchor: false,
  );

  /// Feeds the filtered position (Wave F A2). [reanchor] = the plausibility
  /// gate re-anchored on this fix: move the reference, add no distance.
  ///
  /// While frozen (manually paused and/or stationary), accumulation is
  /// frozen and current speed is forced to 0. The first fix only sets the
  /// distance/altitude references. Invalid speeds (NaN/negative) are 0.
  void onFilteredFix(FilteredFix fix, {bool reanchor = false}) => _accumulate(
    lat: fix.lat,
    lon: fix.lon,
    accuracyM: fix.accuracyM,
    speedMps: fix.speedMps,
    altitudeM: fix.altitudeM,
    verticalAccuracyM: fix.verticalAccuracyM,
    useGpsEwma: true,
    at: fix.time,
    reanchor: reanchor,
  );

  void _accumulate({
    required double lat,
    required double lon,
    required double accuracyM,
    required double speedMps,
    required double? altitudeM,
    double? verticalAccuracyM,
    bool useGpsEwma = false,
    required DateTime at,
    required bool reanchor,
  }) {
    _noteEvent(at);
    // While frozen, do not accumulate distance/elevation; force speed to 0.
    if (state.isPaused || state.isStationary) {
      if (state.currentSpeedKmh != 0) {
        state = state.copyWith(currentSpeedKmh: 0);
      }
      return;
    }
    if (!lat.isFinite || !lon.isFinite) return;

    // Start the stopwatch + ticker on the first fix.
    _start ??= DateTime.now();
    _ticker ??= Timer.periodic(const Duration(seconds: 1), (_) => _tick());

    final here = Geographic(lat: lat, lon: lon);

    // Distance (Haversine) with a minimum step; the first fix and a
    // re-anchor only move the reference.
    var dist = state.distanceMeters;
    final last = _lastPoint;
    if (last == null || reanchor) {
      _lastPoint = here;
    } else {
      final step = SphericalGreatCircle(last).distanceTo(here);
      final acc = accuracyM.isFinite && accuracyM > 0 ? accuracyM : 0.0;
      if (step >= math.max(minDistanceStepM, acc / 2)) {
        dist += step;
        _lastPoint = here;
      }
    }

    // Elevation gain/loss with a noise-floor threshold (A8 owns this block).
    // A fix with no real altitude reading (altitudeM == null) never anchors
    // the reference or is diffed against it — see [hasUsableAltitude].
    var gain = state.elevationGainMeters;
    var loss = state.elevationLossMeters;
    if (_baro.hasBaro(at)) {
      // The barometer owns gain/loss while it is fresh (A8, onBaroSample).
      // Drop the GPS reference and reset the EWMA filter so GPS re-anchors
      // cleanly if the barometer later drops out (>10 s).
      _lastAltitude = null;
      _gpsAltFilter.reset();
    } else if (altitudeM != null && altitudeM.isFinite) {
      double? effectiveAlt = altitudeM;
      if (useGpsEwma) {
        final smoothed = _gpsAltFilter.push(
          altitudeM: altitudeM,
          verticalAccuracyM: verticalAccuracyM,
          horizontalAccuracyM: accuracyM,
          cumulativeDistanceM: dist,
          time: at,
        );
        effectiveAlt = smoothed != null
            ? _gpsAltFilter.committedAltitudeM
            : null;
      }
      if (effectiveAlt != null && effectiveAlt.isFinite) {
        if (_lastAltitude != null) {
          final delta = effectiveAlt - _lastAltitude!;
          if (delta.abs() >= kAltitudeNoiseFloorMeters) {
            if (delta > 0) {
              gain += delta;
            } else {
              loss += -delta;
            }
            _lastAltitude = effectiveAlt;
          }
        } else {
          _lastAltitude = effectiveAlt;
        }
      }
    }

    // Current speed: m/s → km/h, guarding NaN/negative.
    final speedKmh = (speedMps.isNaN || speedMps < 0) ? 0.0 : speedMps * 3.6;

    state = state.copyWith(
      distanceMeters: dist,
      elevationGainMeters: gain,
      elevationLossMeters: loss,
      currentSpeedKmh: speedKmh,
    );
  }

  /// 1-second tick: updates [NavigationStats.elapsed] and the derived average
  /// speed. No-op while frozen (paused or stationary) or before the first
  /// fix — freezing on stationary this way is what turns [elapsed] into
  /// time-in-motion automatically, with no separate "motion clock".
  void _tick() {
    if (state.isPaused || state.isStationary || _start == null) return;
    final elapsed = DateTime.now().difference(_start!) - _pausedAccum;
    final avg = elapsed.inSeconds > 0
        ? state.distanceMeters / elapsed.inSeconds * 3.6
        : 0.0;
    state = state.copyWith(elapsed: elapsed, averageSpeedKmh: avg);
  }

  /// Toggles the manual paused state (the pause button).
  ///
  /// Routes through [_applyFrozen] so overlapping manual pause and
  /// stationary intervals never double-count paused time.
  void togglePause() {
    _manualPaused = !_manualPaused;
    state = state.copyWith(isPaused: _manualPaused);
    _applyFrozen(_manualPaused || _stationary);
  }

  /// Called externally (from the screen) whenever
  /// `MountainPowerEngine.isStatsFrozen` flips (`onStatsFrozenChanged`).
  ///
  /// Idempotent against duplicate stream events: a no-op if [stationary]
  /// matches the current state.
  void setStationary(bool stationary) {
    if (stationary == _stationary) return;
    _stationary = stationary;
    state = state.copyWith(isStationary: _stationary);
    _applyFrozen(_manualPaused || _stationary);
  }

  /// Single derived "frozen" transition handler shared by [togglePause] and
  /// [setStationary]. `frozen = _manualPaused || _stationary`, so an overlap
  /// between the two (e.g. manually paused while also stationary) is counted
  /// once, not twice: the accumulator only starts/stops on real frozen ↔
  /// unfrozen transitions, not on every individual toggle.
  ///
  /// On false→true: records [_frozenSince] and forces current speed to 0.
  /// On true→false: adds the elapsed frozen interval to [_pausedAccum] —
  /// but only once the stopwatch has actually started (`_start != null`).
  /// Tracelet's motion engine can flip stationary↔moving before the first
  /// GPS fix ever arrives (e.g. waiting for a lock while physically still),
  /// which set `_frozenSince` and later accumulated real wall-clock seconds
  /// into `_pausedAccum` for a session that hadn't started yet — inflating
  /// `_pausedAccum` beyond the elapsed time `_tick` computes once `_start`
  /// is finally set, making `elapsed` go negative. Time frozen before the
  /// session starts isn't part of any elapsed interval, so it's discarded
  /// rather than accumulated. Also clears [_frozenSince] and re-anchors the
  /// distance/altitude references so the frozen interval contributes zero
  /// distance/elevation — identical to the previous manual-pause-only
  /// resume behavior.
  void _applyFrozen(bool nowFrozen) {
    final wasFrozen = _frozenSince != null;
    if (nowFrozen == wasFrozen) return;

    if (nowFrozen) {
      _frozenSince = DateTime.now();
      state = state.copyWith(currentSpeedKmh: 0);
      // Frozen ticks are guaranteed no-ops (see [_tick]) — stop the 1 Hz
      // timer entirely instead of waking up to do nothing for the whole
      // paused/stationary interval.
      _ticker?.cancel();
      _ticker = null;
    } else {
      if (_start != null) {
        _pausedAccum += DateTime.now().difference(_frozenSince!);
      }
      _frozenSince = null;
      // Re-anchor so the frozen interval contributes no distance/elevation.
      _lastPoint = null;
      _lastAltitude = null;
      _lastBaroAltitude = null;
      _gpsAltFilter.reset();
      // Restart the clock only for a session that has actually started —
      // before the first fix, [onPosition] owns ticker creation.
      if (_start != null) {
        _ticker ??= Timer.periodic(const Duration(seconds: 1), (_) => _tick());
      }
    }
  }
}
