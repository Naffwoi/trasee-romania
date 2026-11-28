import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/services/ble/sos_crypto_and_outbox.dart';

void main() {
  test('legacy relay entry without receivedAtEpochSec never takes its age from '
      'the originator clock', () {
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    // Originator phone clock 7 h behind: packetEpochSec looks 7 h old.
    final entry = RelayedSosEntry.tryFromJson({
      'clientSosId': '0123456789abcdef',
      'sosClaimHash': 'fedcba9876543210',
      'status': 'active',
      'reason': 'lost',
      'lat': 45.4,
      'lon': 25.4,
      'packetEpochSec': now - 7 * 3600,
      'hopCount': 1,
    });
    expect(entry, isNotNull);
    final json = entry!.toRelayApiJson(nowEpochSec: now);
    expect(json['packetAgeSec'], lessThan(60));
    expect(entry.isExpiredAt(now), isFalse);
  });
}
