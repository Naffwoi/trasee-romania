/// Decides when "you left the trail" and the follow-up safety check-in
/// ("E totul bine?") should interrupt the hiker (DD-3.10).
///
/// The matcher already flags off-trail fixes; this adds a dwell time so a
/// few metres of GPS drift never buzz the phone, a snooze for deliberate
/// detours (spring, hut, photo), and a 10 min / 500 m escalation check-in
/// (shortened to 15 s dwell and 5 min / 250 m after sunset or battery < 20%).
enum OffTrailAlert { none, leftTrail, checkIn, backOnTrail }

class OffTrailAlertGate {
  OffTrailAlertGate({
    this.dwell = const Duration(seconds: 30),
    this.urgentDwell = const Duration(seconds: 15),
    this.snoozeLength = const Duration(minutes: 15),
    this.checkInDuration = const Duration(minutes: 10),
    this.urgentCheckInDuration = const Duration(minutes: 5),
    this.checkInDistanceM = 500.0,
    this.urgentCheckInDistanceM = 250.0,
  });

  final Duration dwell;
  final Duration urgentDwell;
  final Duration snoozeLength;
  final Duration checkInDuration;
  final Duration urgentCheckInDuration;
  final double checkInDistanceM;
  final double urgentCheckInDistanceM;

  DateTime? _offSince;
  DateTime? _checkInSince;
  DateTime? _snoozedUntil;
  bool _alerting = false;
  bool _checkedIn = false;
  bool _snoozeRestart = false;

  bool get isAlerting => _alerting;

  void snooze(DateTime now) {
    _snoozedUntil = now.add(snoozeLength);
    _alerting = false;
    _checkedIn = false;
    _checkInSince = null;
    _offSince = null;
    _snoozeRestart = true;
  }

  OffTrailAlert update({
    required bool isOffTrail,
    required DateTime now,
    double crossTrackM = 0.0,
    bool urgent = false,
  }) {
    if (!isOffTrail) {
      _offSince = null;
      _checkInSince = null;
      _checkedIn = false;
      if (_alerting) {
        _alerting = false;
        return OffTrailAlert.backOnTrail;
      }
      return OffTrailAlert.none;
    }

    final snoozed = _snoozedUntil;
    if (snoozed != null && now.isBefore(snoozed)) {
      return OffTrailAlert.none;
    }
    if (_snoozeRestart) {
      // Snooze just ended: restart dwell and check-in timers from now.
      _snoozeRestart = false;
      _offSince = now;
      _checkInSince = now;
    }
    _offSince ??= now;

    _checkInSince ??= _offSince;
    final effectiveDwell = urgent ? urgentDwell : dwell;

    if (!_alerting) {
      if (now.difference(_offSince!) >= effectiveDwell) {
        _alerting = true;
        return OffTrailAlert.leftTrail;
      }
      return OffTrailAlert.none;
    }

    if (!_checkedIn) {
      final effectiveCheckInDur = urgent
          ? urgentCheckInDuration
          : checkInDuration;
      final effectiveCheckInDist = urgent
          ? urgentCheckInDistanceM
          : checkInDistanceM;
      final elapsedExceeded =
          now.difference(_checkInSince!) >= effectiveCheckInDur;
      final distanceExceeded =
          crossTrackM.isFinite && crossTrackM >= effectiveCheckInDist;
      if (elapsedExceeded || distanceExceeded) {
        _checkedIn = true;
        return OffTrailAlert.checkIn;
      }
    }

    return OffTrailAlert.none;
  }
}
