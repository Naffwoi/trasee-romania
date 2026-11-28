import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/util/emergency/phone_dialer.dart';

void main() {
  group('phone_dialer', () {
    test('exposes Romanian national Salvamont and 112 constants', () {
      expect(kSalvamontNationalPhone, '+40725826668');
      expect(kEmergency112Phone, '112');
    });

    test('dialPhone formats tel: URI and trims whitespace', () async {
      Uri? launched;
      final ok = await dialPhone(
        '  +40725826668  ',
        launcher: (uri) async {
          launched = uri;
          return true;
        },
      );
      expect(ok, isTrue);
      expect(launched, Uri(scheme: 'tel', path: '+40725826668'));
    });

    test(
      'dialPhone returns false for empty input without calling launcher',
      () async {
        var called = false;
        final ok = await dialPhone(
          '   ',
          launcher: (_) async {
            called = true;
            return true;
          },
        );
        expect(ok, isFalse);
        expect(called, isFalse);
      },
    );

    test('dialPhone swallows platform launcher exceptions', () async {
      final ok = await dialPhone(
        '112',
        launcher: (_) async => throw StateError('no dialer'),
      );
      expect(ok, isFalse);
    });
  });
}
