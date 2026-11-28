import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/provider/account_provider.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/routes/connected_devices_screen.dart';
import 'package:hiiko/services/account_api.dart';
import 'package:hiiko/util/app_config.dart';

class _LoggedInAuth extends Auth {
  @override
  Future<UserEntity?> build() async => UserEntity(
    id: 'u1',
    collectionId: 'users',
    collectionName: 'users',
    actorId: 'a1',
    username: 'hiker',
    preferredUsername: 'hiker',
    email: 'hiker@example.com',
    iri: '$kDefaultServerUrl/u/hiker',
    serverUrl: kDefaultServerUrl,
    created: DateTime.utc(2026, 1, 1),
    updated: DateTime.utc(2026, 1, 1),
  );
}

class _FakeDevicesApi extends AccountApi {
  _FakeDevicesApi(this.devices);

  List<ConnectedDevice> devices;
  final revokedIds = <String>[];
  int revokeOthersCalls = 0;

  @override
  Future<List<ConnectedDevice>> listDevices() async => List.of(devices);

  @override
  Future<void> revokeDevice(String id) async {
    revokedIds.add(id);
    devices = devices.where((d) => d.id != id).toList();
  }

  @override
  Future<void> revokeOtherDevices() async {
    revokeOthersCalls++;
    devices = devices.where((d) => d.current).toList();
  }
}

Widget _wrap({required AccountApi api, Locale locale = const Locale('ro')}) {
  return ProviderScope(
    overrides: [
      authProvider.overrideWith(_LoggedInAuth.new),
      accountApiProvider.overrideWithValue(api),
    ],
    child: MaterialApp(
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      locale: locale,
      home: const ConnectedDevicesScreen(),
    ),
  );
}

void main() {
  group('ConnectedDevicesScreen', () {
    testWidgets(
      'lists devices, shows Acest dispozitiv badge, revokes individual device via icon-only button with semantics tooltip, and revokes others after confirm dialog',
      (tester) async {
        final now = DateTime.now().toUtc();
        final api = _FakeDevicesApi([
          ConnectedDevice(
            id: 'sess-current',
            name: 'iPhone 16 Pro',
            platform: 'ios',
            created: now.subtract(const Duration(days: 2)),
            lastUsedAt: now.subtract(const Duration(minutes: 5)),
            current: true,
          ),
          ConnectedDevice(
            id: 'sess-android',
            name: 'Pixel 9',
            platform: 'android',
            created: now.subtract(const Duration(days: 5)),
            lastUsedAt: now.subtract(const Duration(hours: 3)),
            current: false,
          ),
          ConnectedDevice(
            id: 'sess-ipad',
            name: 'iPad Air',
            platform: 'ios',
            created: now.subtract(const Duration(days: 10)),
            lastUsedAt: null,
            current: false,
          ),
        ]);

        await tester.pumpWidget(_wrap(api: api));
        await tester.pumpAndSettle();

        expect(find.text('Dispozitive conectate'), findsOneWidget);
        expect(find.text('iPhone 16 Pro'), findsOneWidget);
        expect(find.text('Pixel 9'), findsOneWidget);
        expect(find.text('iPad Air'), findsOneWidget);
        expect(find.text('Acest dispozitiv'), findsOneWidget);
        expect(
          find.textContaining('Folosit ultima dată'),
          findsNWidgets(3),
        );

        // Current device has no revoke button; the 2 other devices have icon-only revoke buttons with tooltip/semantics label 'Deconectează'.
        expect(find.byTooltip('Deconectează'), findsNWidgets(2));
        expect(
          find.byKey(const ValueKey('revoke-device-sess-current')),
          findsNothing,
        );

        // Revoke Pixel 9 directly via its icon-only button.
        await tester.tap(
          find.byKey(const ValueKey('revoke-device-sess-android')),
        );
        await tester.pumpAndSettle();

        expect(api.revokedIds, ['sess-android']);
        expect(find.text('Pixel 9'), findsNothing);
        expect(find.text('iPad Air'), findsOneWidget);

        // Tap "Deconectează celelalte dispozitive" -> cancel first.
        await tester.tap(find.text('Deconectează celelalte dispozitive'));
        await tester.pumpAndSettle();
        expect(
          find.text('Deconectezi contul de pe toate celelalte dispozitive?'),
          findsOneWidget,
        );

        await tester.tap(find.text('Anulează'));
        await tester.pumpAndSettle();
        expect(api.revokeOthersCalls, 0);
        expect(find.text('iPad Air'), findsOneWidget);

        // Tap "Deconectează celelalte dispozitive" -> confirm.
        await tester.tap(find.text('Deconectează celelalte dispozitive'));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey('confirm-revoke-others-btn')),
        );
        await tester.pumpAndSettle();

        expect(api.revokeOthersCalls, 1);
        expect(find.text('iPad Air'), findsNothing);
        expect(find.text('iPhone 16 Pro'), findsOneWidget);
        // No other devices remain, so the "revoke others" button is hidden.
        expect(find.text('Deconectează celelalte dispozitive'), findsNothing);
      },
    );

    testWidgets('shows empty message when no devices are returned', (
      tester,
    ) async {
      final api = _FakeDevicesApi(const []);
      await tester.pumpWidget(_wrap(api: api));
      await tester.pumpAndSettle();

      expect(find.text('Niciun dispozitiv conectat.'), findsOneWidget);
    });
  });
}
