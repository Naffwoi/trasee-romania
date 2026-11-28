/// Immutable snapshot returned by [DriveAwayReminderDetector.evaluate] (`DK-4`, `CK-4`).
class DriveAwaySnapshot {
  const DriveAwaySnapshot({
    required this.shouldPromptStopRecording,
    required this.sustainedDuration,
    required this.lastSpeedMps,
  });

  /// `true` on the single evaluation where the drive-away reminder fires.
  final bool shouldPromptStopRecording;

  /// Elapsed duration of the active sustained driving streak.
  final Duration sustainedDuration;

  /// Most recent valid (non-spike) speed sample in meters per second.
  final double lastSpeedMps;
}

/// Detects sustained vehicle travel (`>= 10.0 m/s` / `36 km/h` for `>= 45 s`)
/// when the user forgets to stop recording after finishing a hike or ski tour,
/// firing at most once per session (`DK-4`, `CK-4`).
class DriveAwayReminderDetector {
  DriveAwayReminderDetector({
    this.minDriveSpeedMps = 10.0,
    this.sustainedDuration = const Duration(seconds: 45),
    this.maxSpeedSpikeMps = 55.0,
    this.resetSpeedMps = 6.0,
    this.resetPauseDuration = const Duration(seconds: 10),
  });

  final double minDriveSpeedMps;
  final Duration sustainedDuration;
  final double maxSpeedSpikeMps;
  final double resetSpeedMps;
  final Duration resetPauseDuration;

  DateTime? _driveStartedAt;
  DateTime? _slowStartedAt;
  double _lastSpeedMps = 0.0;
  bool _hasTriggered = false;

  bool get hasTriggered => _hasTriggered;
  double get lastSpeedMps => _lastSpeedMps;

  /// Evaluates a speed sample at [timestamp] and returns the updated state.
  DriveAwaySnapshot evaluate({
    required double speedMps,
    required DateTime timestamp,
  }) {
    if (!speedMps.isFinite || speedMps < 0 || speedMps > maxSpeedSpikeMps) {
      return DriveAwaySnapshot(
        shouldPromptStopRecording: false,
        sustainedDuration: _currentElapsed(timestamp),
        lastSpeedMps: _lastSpeedMps,
      );
    }

    _lastSpeedMps = speedMps;

    if (_hasTriggered) {
      return DriveAwaySnapshot(
        shouldPromptStopRecording: false,
        sustainedDuration: Duration.zero,
        lastSpeedMps: _lastSpeedMps,
      );
    }

    if (speedMps >= minDriveSpeedMps) {
      _slowStartedAt = null;
      _driveStartedAt ??= timestamp;
      if (timestamp.isBefore(_driveStartedAt!)) {
        _driveStartedAt = timestamp;
      }
      final elapsed = timestamp.difference(_driveStartedAt!);
      if (elapsed >= sustainedDuration) {
        _hasTriggered = true;
        return DriveAwaySnapshot(
          shouldPromptStopRecording: true,
          sustainedDuration: elapsed,
          lastSpeedMps: _lastSpeedMps,
        );
      }
      return DriveAwaySnapshot(
        shouldPromptStopRecording: false,
        sustainedDuration: elapsed,
        lastSpeedMps: _lastSpeedMps,
      );
    }

    if (speedMps < resetSpeedMps) {
      if (_driveStartedAt == null) {
        return DriveAwaySnapshot(
          shouldPromptStopRecording: false,
          sustainedDuration: Duration.zero,
          lastSpeedMps: _lastSpeedMps,
        );
      }
      _slowStartedAt ??= timestamp;
      if (timestamp.isBefore(_slowStartedAt!)) {
        _slowStartedAt = timestamp;
      }
      if (timestamp.difference(_slowStartedAt!) > resetPauseDuration) {
        _driveStartedAt = null;
        _slowStartedAt = null;
        return DriveAwaySnapshot(
          shouldPromptStopRecording: false,
          sustainedDuration: Duration.zero,
          lastSpeedMps: _lastSpeedMps,
        );
      }
      return DriveAwaySnapshot(
        shouldPromptStopRecording: false,
        sustainedDuration: _currentElapsed(timestamp),
        lastSpeedMps: _lastSpeedMps,
      );
    }

    // Intermediate speed [resetSpeedMps, minDriveSpeedMps): clear slow timer
    // without starting a new streak or firing the prompt.
    _slowStartedAt = null;
    if (_driveStartedAt != null && timestamp.isBefore(_driveStartedAt!)) {
      _driveStartedAt = timestamp;
    }
    return DriveAwaySnapshot(
      shouldPromptStopRecording: false,
      sustainedDuration: _currentElapsed(timestamp),
      lastSpeedMps: _lastSpeedMps,
    );
  }

  /// Dismisses or suppresses the reminder for the remainder of the session.
  void dismiss() {
    _hasTriggered = true;
    _driveStartedAt = null;
    _slowStartedAt = null;
  }

  /// Resets all streak and one-shot reminder state.
  void reset() {
    _hasTriggered = false;
    _driveStartedAt = null;
    _slowStartedAt = null;
    _lastSpeedMps = 0.0;
  }

  Duration _currentElapsed(DateTime timestamp) {
    if (_hasTriggered || _driveStartedAt == null) {
      return Duration.zero;
    }
    if (timestamp.isBefore(_driveStartedAt!)) {
      return Duration.zero;
    }
    return timestamp.difference(_driveStartedAt!);
  }
}
