import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/services/sos/ble_heard_tracker.dart';

void main() {
  late DateTime now;
  late BleHeardTracker t;
  setUp(() {
    now = DateTime.utc(2026, 11, 1, 12);
    t = BleHeardTracker(now: () => now);
  });

  test('only a strictly newer stamp is a fresh sign', () {
    expect(t.noteHeard('a', 100), isTrue);
    expect(t.noteHeard('a', 100), isFalse); // multi-hop echo
    expect(t.noteHeard('a', 90), isFalse); // older echo
    expect(t.noteHeard('a', 105), isTrue);
    expect(t.noteHeard('b', 50), isTrue); // other id is independent
  });

  test('echoes do not postpone staleness, a newer stamp does', () {
    t.noteHeard('a', 100);
    now = now.add(const Duration(minutes: 29));
    expect(t.isStale('a'), isFalse);
    t.noteHeard('a', 100); // echo
    now = now.add(const Duration(minutes: 2));
    expect(t.isStale('a'), isTrue);
    t.noteHeard('a', 101);
    expect(t.isStale('a'), isFalse);
  });

  test('phantom: stale, online and not listed by the server', () {
    t.noteHeard('a', 100);
    now = now.add(const Duration(minutes: 31));
    bool phantom({required bool online, required bool listed}) =>
        t.isPhantom('a', online: online, listedByServer: listed);
    expect(phantom(online: true, listed: false), isTrue);
    expect(phantom(online: true, listed: true), isFalse);
    expect(phantom(online: false, listed: false), isFalse);
    expect(t.isPhantom('never', online: true, listedByServer: false), isFalse);
    expect(t.isPhantom(null, online: true, listedByServer: false), isFalse);
  });
}
