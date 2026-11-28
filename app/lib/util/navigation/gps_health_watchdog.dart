import 'dart:async';

import 'package:flutter/foundation.dart'
    show ValueListenable, ValueNotifier, VoidCallback, immutable;
import 'package:hiiko/services/power/mountain_motion_channel.dart';
import 'package:hiiko/services/power/mountain_power_engine.dart';
import 'package:hiiko/util/navigation/fix_plausibility_gate.dart';
import 'package:hiiko/util/navigation/nav_fix.dart';

enum GpsHealthIssueKind {
  healthy,
  noLocation,
  oldLocation,
  accuracyExcursion,
  duplicateLocation,
  batterySaverBlocking,
}

@immutable
class GpsHealthSnapshot {
  const GpsHealthSnapshot({
    this.issue = GpsHealthIssueKind.healthy,
    this.warningCount = 0,
    this.autoRecoveryAttempts = 0,
    this.consecutiveDrops = 0,
    this.consecutiveDuplicates = 0,
    this.lastAccuracyM,
    this.lastFixAgeAt,
    this.isPowerSaveMode = false,
    this.isIgnoringBatteryOptimizations = true,
    this.exhaustedAutoRecovery = false,
    this.stalledSeconds,
  });

  final GpsHealthIssueKind issue;
  final int warningCount;
  final int autoRecoveryAttempts;
  final int consecutiveDrops;
  final int consecutiveDuplicates;
  final double? lastAccuracyM;
  final DateTime? lastFixAgeAt;
  final bool isPowerSaveMode;
  final bool isIgnoringBatteryOptimizations;
  final bool exhaustedAutoRecovery;
  final int? stalledSeconds;

  bool get isBatterySaverBlocking =>
      isPowerSaveMode && !isIgnoringBatteryOptimizations;

  static const GpsHealthSnapshot initial = GpsHealthSnapshot();

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GpsHealthSnapshot &&
          runtimeType == other.runtimeType &&
          issue == other.issue &&
          warningCount == other.warningCount &&
          autoRecoveryAttempts == other.autoRecoveryAttempts &&
          consecutiveDrops == other.consecutiveDrops &&
          consecutiveDuplicates == other.consecutiveDuplicates &&
          lastAccuracyM == other.lastAccuracyM &&
          lastFixAgeAt == other.lastFixAgeAt &&
          isPowerSaveMode == other.isPowerSaveMode &&
          isIgnoringBatteryOptimizations ==
              other.isIgnoringBatteryOptimizations &&
          exhaustedAutoRecovery == other.exhaustedAutoRecovery &&
          stalledSeconds == other.stalledSeconds;

  @override
  int get hashCode => Object.hash(
        issue,
        warningCount,
        autoRecoveryAttempts,
        consecutiveDrops,
        consecutiveDuplicates,
        lastAccuracyM,
        lastFixAgeAt,
        isPowerSaveMode,
        isIgnoringBatteryOptimizations,
        exhaustedAutoRecovery,
        stalledSeconds,
      );
}

/// Clean-room GPS health watchdog (`CI-5`, `DI-4`).
///
/// Detects silent GNSS stalls (`noLocation`), frozen fix timestamps
/// (`oldLocation`), repeated accuracy excursions (`accuracyExcursion`),
/// pedometer-confirmed frozen coordinates (`duplicateLocation`), and OS battery
/// saver throttling (`batterySaverBlocking`).
class GpsHealthWatchdog {
  GpsHealthWatchdog({
    DateTime Function()? clock,
    this.checkInterval = const Duration(seconds: 15),
    this.noLocationThreshold = const Duration(seconds: 30),
    this.oldLocationThreshold = const Duration(seconds: 90),
    this.poorAccuracyDropThreshold = 10,
    this.highAccuracyExcursionThreshold = 3,
    this.highAccuracyExcursionMeters = 150.0,
    this.duplicateFixThreshold = 30,
    this.duplicateMinStepsDelta = 15,
    this.duplicateRadiusMeters = 0.05,
    this.onRestartLocationRequested,
    this.onBatterySaverBlockingNotify,
    this.onSnapshotChanged,
  }) : _clock = clock ?? DateTime.now;

  static const int maxAutoRecoveryAttempts = 3;
  static const List<Duration> recoveryCooldowns = <Duration>[
    Duration(seconds: 10),
    Duration(seconds: 30),
    Duration(seconds: 60),
  ];

  final DateTime Function() _clock;
  final Duration checkInterval;
  final Duration noLocationThreshold;
  final Duration oldLocationThreshold;
  final int poorAccuracyDropThreshold;
  final int highAccuracyExcursionThreshold;
  final double highAccuracyExcursionMeters;
  final int duplicateFixThreshold;
  final int duplicateMinStepsDelta;
  final double duplicateRadiusMeters;

  final VoidCallback? onRestartLocationRequested;
  final VoidCallback? onBatterySaverBlockingNotify;
  final void Function(GpsHealthSnapshot snapshot)? onSnapshotChanged;

  final ValueNotifier<GpsHealthSnapshot> _snapshotNotifier =
      ValueNotifier<GpsHealthSnapshot>(GpsHealthSnapshot.initial);

  ValueNotifier<GpsHealthSnapshot> get snapshotNotifier => _snapshotNotifier;
  ValueListenable<GpsHealthSnapshot> get snapshotListenable => _snapshotNotifier;
  GpsHealthSnapshot get snapshot => _snapshotNotifier.value;

  Timer? _timer;
  bool _disposed = false;

  MountainPowerState _powerState = MountainPowerState.movingActive;
  MountainGpsTier _gpsTier = MountainGpsTier.foreground3m;
  BatteryHealthStatus _batteryStatus = BatteryHealthStatus.healthy;

  DateTime? _sessionAnchorAt;
  DateTime? _lastFixReceivedAt;
  NavFix? _lastRawFix;
  double? _lastAccuracyM;

  int _consecutiveDrops = 0;
  int _consecutivePoorAccuracyDrops = 0;
  int _consecutiveHighAccCount = 0;

  double? _duplicateAnchorLat;
  double? _duplicateAnchorLon;
  int _consecutiveDuplicates = 0;
  int? _latestStepsTotal;
  int? _duplicateRunStartStepsTotal;
  int _explicitStepsDeltaDuringDuplicate = 0;

  int _warningCount = 0;
  int _autoRecoveryAttempts = 0;
  DateTime? _lastRecoveryAttemptAt;
  bool _exhaustedAutoRecovery = false;
  bool _notifiedBatterySaverThisSession = false;
  GpsHealthIssueKind _lastObservedIssue = GpsHealthIssueKind.healthy;

  bool get _isStationarySleep =>
      _powerState == MountainPowerState.stationaryCabanaSleep ||
      _gpsTier == MountainGpsTier.stationarySleep;

  void start() {
    if (_disposed) return;
    _sessionAnchorAt ??= _clock();
    _timer ??= Timer.periodic(checkInterval, (_) => evaluateTick());
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
  }

  void reset() {
    _powerState = MountainPowerState.movingActive;
    _gpsTier = MountainGpsTier.foreground3m;
    _batteryStatus = BatteryHealthStatus.healthy;
    _sessionAnchorAt = null;
    _lastFixReceivedAt = null;
    _lastRawFix = null;
    _lastAccuracyM = null;
    _consecutiveDrops = 0;
    _consecutivePoorAccuracyDrops = 0;
    _consecutiveHighAccCount = 0;
    _duplicateAnchorLat = null;
    _duplicateAnchorLon = null;
    _consecutiveDuplicates = 0;
    _latestStepsTotal = null;
    _duplicateRunStartStepsTotal = null;
    _explicitStepsDeltaDuringDuplicate = 0;
    _warningCount = 0;
    _autoRecoveryAttempts = 0;
    _lastRecoveryAttemptAt = null;
    _exhaustedAutoRecovery = false;
    _notifiedBatterySaverThisSession = false;
    _lastObservedIssue = GpsHealthIssueKind.healthy;
    _publishSnapshot(GpsHealthSnapshot.initial);
  }

  void onPowerStateChanged(MountainPowerState state, MountainGpsTier tier) {
    final wasSleeping = _isStationarySleep;
    _powerState = state;
    _gpsTier = tier;
    if (!_isStationarySleep) {
      final now = _clock();
      _sessionAnchorAt ??= now;
      if (wasSleeping) {
        // Returning from intentional stationary sleep resets the silent timer
        // so the GPS receiver gets a fair window to deliver its first wake fix.
        _lastFixReceivedAt = now;
      }
    }
  }

  void onStepsTotal(int totalSteps) {
    if (totalSteps < 0) return;
    _latestStepsTotal = totalSteps;
    _duplicateRunStartStepsTotal ??= totalSteps;
  }

  void onRawFix(NavFix fix) {
    final now = _clock();
    _sessionAnchorAt ??= now;
    _lastFixReceivedAt = now;
    _lastRawFix = fix;
    if (fix.accuracyM.isFinite) {
      _lastAccuracyM = fix.accuracyM;
      if (fix.accuracyM > highAccuracyExcursionMeters) {
        _consecutiveHighAccCount++;
      } else {
        _consecutiveHighAccCount = 0;
      }
    }

    if (fix.lat.isFinite && fix.lon.isFinite) {
      if (_duplicateAnchorLat == null || _duplicateAnchorLon == null) {
        _duplicateAnchorLat = fix.lat;
        _duplicateAnchorLon = fix.lon;
        _consecutiveDuplicates = 1;
        _duplicateRunStartStepsTotal = _latestStepsTotal;
        _explicitStepsDeltaDuringDuplicate = 0;
      } else {
        final d = navDistanceM(
          _duplicateAnchorLat!,
          _duplicateAnchorLon!,
          fix.lat,
          fix.lon,
        );
        if (d < duplicateRadiusMeters) {
          _consecutiveDuplicates++;
        } else {
          _duplicateAnchorLat = fix.lat;
          _duplicateAnchorLon = fix.lon;
          _consecutiveDuplicates = 1;
          _duplicateRunStartStepsTotal = _latestStepsTotal;
          _explicitStepsDeltaDuringDuplicate = 0;
        }
      }
    }
  }

  void onAcceptedFix(NavFix fix) {
    _consecutiveDrops = 0;
    _consecutivePoorAccuracyDrops = 0;
    if (fix.accuracyM.isFinite && fix.accuracyM <= highAccuracyExcursionMeters) {
      _consecutiveHighAccCount = 0;
    }
  }

  void onRejectedFix(
    FixRejectReason reason,
    double? accuracyM,
    int recentStepsDelta,
  ) {
    _consecutiveDrops++;
    if (reason == FixRejectReason.poorAccuracy) {
      _consecutivePoorAccuracyDrops++;
    }
    if (accuracyM != null && accuracyM.isFinite) {
      _lastAccuracyM = accuracyM;
    }
    if (recentStepsDelta > 0 && _latestStepsTotal == null) {
      _explicitStepsDeltaDuringDuplicate += recentStepsDelta;
    }
  }

  void onBatteryStatus(BatteryHealthStatus status) {
    _batteryStatus = status;
    if (status.isBatterySaverBlocking && !_notifiedBatterySaverThisSession) {
      _notifiedBatterySaverThisSession = true;
      onBatterySaverBlockingNotify?.call();
    }
  }

  int get _stepsDuringDuplicateRun {
    final start = _duplicateRunStartStepsTotal;
    final latest = _latestStepsTotal;
    final fromTotal = (start != null && latest != null && latest >= start)
        ? latest - start
        : 0;
    return fromTotal > _explicitStepsDeltaDuringDuplicate
        ? fromTotal
        : _explicitStepsDeltaDuringDuplicate;
  }

  GpsHealthSnapshot evaluateTick() {
    final now = _clock();
    if (_batteryStatus.isBatterySaverBlocking &&
        !_notifiedBatterySaverThisSession) {
      _notifiedBatterySaverThisSession = true;
      onBatterySaverBlockingNotify?.call();
    }

    var issue = GpsHealthIssueKind.healthy;
    int? stalledSeconds;

    final isDuplicateFrozen =
        _consecutiveDuplicates >= duplicateFixThreshold &&
        _stepsDuringDuplicateRun >= duplicateMinStepsDelta;

    final fixTime = _lastRawFix?.time;
    final fixAge = fixTime != null ? now.difference(fixTime) : null;
    final isOldLocation =
        !_isStationarySleep &&
        fixAge != null &&
        fixAge > oldLocationThreshold;

    final referenceWall = _lastFixReceivedAt ?? _sessionAnchorAt;
    final silentDuration =
        referenceWall != null ? now.difference(referenceWall) : null;
    final isNoLocation =
        !_isStationarySleep &&
        silentDuration != null &&
        silentDuration > noLocationThreshold;

    final isAccuracyExcursion =
        _consecutivePoorAccuracyDrops >= poorAccuracyDropThreshold ||
        _consecutiveHighAccCount >= highAccuracyExcursionThreshold;

    if (isDuplicateFrozen) {
      issue = GpsHealthIssueKind.duplicateLocation;
      stalledSeconds = silentDuration?.inSeconds;
    } else if (isNoLocation) {
      issue = GpsHealthIssueKind.noLocation;
      stalledSeconds = silentDuration.inSeconds;
    } else if (isOldLocation) {
      issue = GpsHealthIssueKind.oldLocation;
      stalledSeconds = fixAge.inSeconds;
    } else if (isAccuracyExcursion) {
      issue = GpsHealthIssueKind.accuracyExcursion;
    } else if (_batteryStatus.isBatterySaverBlocking) {
      issue = GpsHealthIssueKind.batterySaverBlocking;
    }

    if (issue != GpsHealthIssueKind.healthy && issue != _lastObservedIssue) {
      _warningCount++;
    }
    _lastObservedIssue = issue;

    final needsRestart =
        issue == GpsHealthIssueKind.noLocation ||
        issue == GpsHealthIssueKind.oldLocation ||
        issue == GpsHealthIssueKind.duplicateLocation;

    final shouldRestart = needsRestart && _maybeRequestAutoRecovery(now);

    final next = GpsHealthSnapshot(
      issue: issue,
      warningCount: _warningCount,
      autoRecoveryAttempts: _autoRecoveryAttempts,
      consecutiveDrops: _consecutiveDrops,
      consecutiveDuplicates: _consecutiveDuplicates,
      lastAccuracyM: _lastAccuracyM,
      lastFixAgeAt: fixTime ?? _lastFixReceivedAt,
      isPowerSaveMode: _batteryStatus.isPowerSaveMode,
      isIgnoringBatteryOptimizations:
          _batteryStatus.isIgnoringBatteryOptimizations,
      exhaustedAutoRecovery: _exhaustedAutoRecovery,
      stalledSeconds: stalledSeconds,
    );
    _publishSnapshot(next);
    if (shouldRestart) {
      onRestartLocationRequested?.call();
    }
    return next;
  }

  bool _maybeRequestAutoRecovery(DateTime now) {
    if (_autoRecoveryAttempts == 0) {
      _autoRecoveryAttempts = 1;
      _lastRecoveryAttemptAt = now;
      return true;
    }

    final last = _lastRecoveryAttemptAt;
    final cooldownIdx = (_autoRecoveryAttempts - 1).clamp(
      0,
      recoveryCooldowns.length - 1,
    );
    final cooldown = recoveryCooldowns[cooldownIdx];
    if (last != null && now.difference(last) < cooldown) {
      return false;
    }

    if (_autoRecoveryAttempts >= maxAutoRecoveryAttempts) {
      _exhaustedAutoRecovery = true;
      return false;
    }

    _autoRecoveryAttempts++;
    _lastRecoveryAttemptAt = now;
    return true;
  }

  void _publishSnapshot(GpsHealthSnapshot next) {
    if (_disposed || _snapshotNotifier.value == next) return;
    _snapshotNotifier.value = next;
    onSnapshotChanged?.call(next);
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    stop();
    _snapshotNotifier.dispose();
  }
}
