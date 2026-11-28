import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/util/navigation/off_trail_alert_gate.dart';

void main() {
  final t0 = DateTime(2026, 11, 19, 10);
  DateTime at(int s) => t0.add(Duration(seconds: s));

  test('no alert before 30 s off trail', () {
    final g = OffTrailAlertGate();
    expect(g.update(isOffTrail: true, now: at(0)), OffTrailAlert.none);
    expect(g.update(isOffTrail: true, now: at(29)), OffTrailAlert.none);
  });

  test('alerts once after 30 s', () {
    final g = OffTrailAlertGate();
    g.update(isOffTrail: true, now: at(0));
    expect(g.update(isOffTrail: true, now: at(30)), OffTrailAlert.leftTrail);
    expect(g.update(isOffTrail: true, now: at(60)), OffTrailAlert.none);
    expect(g.isAlerting, isTrue);
  });

  test('a short excursion resets the timer', () {
    final g = OffTrailAlertGate();
    g.update(isOffTrail: true, now: at(0));
    expect(g.update(isOffTrail: false, now: at(20)), OffTrailAlert.none);
    expect(g.update(isOffTrail: true, now: at(25)), OffTrailAlert.none);
    expect(g.update(isOffTrail: true, now: at(50)), OffTrailAlert.none);
    expect(g.update(isOffTrail: true, now: at(55)), OffTrailAlert.leftTrail);
  });

  test('back on trail is reported only after an alert', () {
    final g = OffTrailAlertGate();
    g.update(isOffTrail: true, now: at(0));
    g.update(isOffTrail: true, now: at(30));
    expect(g.update(isOffTrail: false, now: at(40)), OffTrailAlert.backOnTrail);
    expect(g.isAlerting, isFalse);
  });

  test('snooze silences alerts for 15 min', () {
    final g = OffTrailAlertGate();
    g.snooze(at(0));
    g.update(isOffTrail: true, now: at(1));
    expect(g.update(isOffTrail: true, now: at(120)), OffTrailAlert.none);
    expect(g.update(isOffTrail: true, now: at(15 * 60 + 1)), OffTrailAlert.none);
    expect(
      g.update(isOffTrail: true, now: at(15 * 60 + 40)),
      OffTrailAlert.leftTrail,
    );
  });

  test('after snooze both timers restart: no back-to-back sheet + check-in', () {
    final g = OffTrailAlertGate();
    g.update(isOffTrail: true, now: at(0));
    g.update(isOffTrail: true, now: at(30)); // leftTrail
    g.snooze(at(60));
    final end = 60 + 15 * 60;
    expect(g.update(isOffTrail: true, now: at(end - 1)), OffTrailAlert.none);
    expect(g.update(isOffTrail: true, now: at(end + 1)), OffTrailAlert.none);
    expect(
      g.update(isOffTrail: true, now: at(end + 31)),
      OffTrailAlert.leftTrail,
    );
    expect(g.update(isOffTrail: true, now: at(end + 32)), OffTrailAlert.none);
    expect(g.update(isOffTrail: true, now: at(end + 31 + 600)),
        OffTrailAlert.checkIn);
  });

  test('emits checkIn once after 10 min continuously off trail', () {
    final g = OffTrailAlertGate();
    expect(
      g.update(isOffTrail: true, now: at(0), crossTrackM: 80),
      OffTrailAlert.none,
    );
    expect(
      g.update(isOffTrail: true, now: at(30), crossTrackM: 80),
      OffTrailAlert.leftTrail,
    );
    expect(
      g.update(isOffTrail: true, now: at(10 * 60 - 1), crossTrackM: 80),
      OffTrailAlert.none,
    );
    expect(
      g.update(isOffTrail: true, now: at(10 * 60), crossTrackM: 80),
      OffTrailAlert.checkIn,
    );
    // Does not repeat on subsequent fixes.
    expect(
      g.update(isOffTrail: true, now: at(11 * 60), crossTrackM: 80),
      OffTrailAlert.none,
    );
  });

  test('emits checkIn at 500 m off trail before 10 min', () {
    final g = OffTrailAlertGate();
    g.update(isOffTrail: true, now: at(0), crossTrackM: 90);
    expect(
      g.update(isOffTrail: true, now: at(30), crossTrackM: 120),
      OffTrailAlert.leftTrail,
    );
    expect(
      g.update(isOffTrail: true, now: at(90), crossTrackM: 499),
      OffTrailAlert.none,
    );
    expect(
      g.update(isOffTrail: true, now: at(120), crossTrackM: 500),
      OffTrailAlert.checkIn,
    );
  });

  test('urgent mode shrinks dwell to 15 s and check-in to 5 min / 250 m', () {
    final gTime = OffTrailAlertGate();
    expect(
      gTime.update(isOffTrail: true, now: at(0), crossTrackM: 60, urgent: true),
      OffTrailAlert.none,
    );
    expect(
      gTime.update(
        isOffTrail: true,
        now: at(14),
        crossTrackM: 60,
        urgent: true,
      ),
      OffTrailAlert.none,
    );
    expect(
      gTime.update(
        isOffTrail: true,
        now: at(15),
        crossTrackM: 60,
        urgent: true,
      ),
      OffTrailAlert.leftTrail,
    );
    expect(
      gTime.update(
        isOffTrail: true,
        now: at(5 * 60 - 1),
        crossTrackM: 60,
        urgent: true,
      ),
      OffTrailAlert.none,
    );
    expect(
      gTime.update(
        isOffTrail: true,
        now: at(5 * 60),
        crossTrackM: 60,
        urgent: true,
      ),
      OffTrailAlert.checkIn,
    );

    final gDist = OffTrailAlertGate();
    gDist.update(isOffTrail: true, now: at(0), crossTrackM: 60, urgent: true);
    expect(
      gDist.update(
        isOffTrail: true,
        now: at(15),
        crossTrackM: 100,
        urgent: true,
      ),
      OffTrailAlert.leftTrail,
    );
    expect(
      gDist.update(
        isOffTrail: true,
        now: at(30),
        crossTrackM: 250,
        urgent: true,
      ),
      OffTrailAlert.checkIn,
    );
  });

  test('snooze silences checkIn too during the 15 min snooze window', () {
    final g = OffTrailAlertGate();
    g.update(isOffTrail: true, now: at(0), crossTrackM: 80);
    expect(
      g.update(isOffTrail: true, now: at(30), crossTrackM: 80),
      OffTrailAlert.leftTrail,
    );
    g.snooze(at(60));
    expect(g.isAlerting, isFalse);

    // Neither 10 min nor 600 m triggers checkIn while snoozed.
    expect(
      g.update(isOffTrail: true, now: at(10 * 60), crossTrackM: 600),
      OffTrailAlert.none,
    );
    expect(
      g.update(isOffTrail: true, now: at(15 * 60), crossTrackM: 600),
      OffTrailAlert.none,
    );
  });

  test('returning back on trail resets checkIn state for next excursion', () {
    final g = OffTrailAlertGate();
    g.update(isOffTrail: true, now: at(0), crossTrackM: 80);
    expect(
      g.update(isOffTrail: true, now: at(30), crossTrackM: 80),
      OffTrailAlert.leftTrail,
    );
    expect(
      g.update(isOffTrail: true, now: at(10 * 60), crossTrackM: 80),
      OffTrailAlert.checkIn,
    );
    expect(
      g.update(isOffTrail: false, now: at(10 * 60 + 20)),
      OffTrailAlert.backOnTrail,
    );

    // Second excursion starts clean.
    expect(
      g.update(isOffTrail: true, now: at(11 * 60), crossTrackM: 80),
      OffTrailAlert.none,
    );
    expect(
      g.update(isOffTrail: true, now: at(11 * 60 + 30), crossTrackM: 80),
      OffTrailAlert.leftTrail,
    );
    expect(
      g.update(isOffTrail: true, now: at(21 * 60), crossTrackM: 80),
      OffTrailAlert.checkIn,
    );
  });
}
