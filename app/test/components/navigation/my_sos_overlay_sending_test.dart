import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/navigation/my_sos_overlay.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/services/sos/sos_controller.dart';

class _StubOnline extends OnlineStatus {
  @override
  bool build() => true;
}

class _StubSos extends MySosController {
  _StubSos(this.initial);
  final MySosState initial;
  int cancels = 0;

  @override
  MySosState build() => initial;

  @override
  Future<void> cancel() async {
    cancels++;
  }
}

SosAlertModel _alert({required bool ble}) => SosAlertModel(
  id: 'local-0123456789abcdef',
  clientSosId: '0123456789abcdef',
  lat: 45.5,
  lon: 25.2,
  isMine: true,
  viaBluetooth: ble,
);

Future<_StubSos> _pump(WidgetTester tester, MySosState initial) async {
  final stub = _StubSos(initial);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        onlineStatusProvider.overrideWith(_StubOnline.new),
        localeProvider.overrideWithValue(const Locale('ro')),
        mySosProvider.overrideWith(() => stub),
      ],
      child: const MaterialApp(
        localizationsDelegates: [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        locale: Locale('ro'),
        home: Scaffold(body: MySosOverlay()),
      ),
    ),
  );
  await tester.pump();
  return stub;
}

void main() {
  testWidgets('sending with no alert yet: the card has an enabled cancel', (
    tester,
  ) async {
    final stub = await _pump(tester, const MySosState(submitting: true));
    expect(find.text('Se trimite SOS…'), findsOneWidget);
    final btn = find.byKey(const ValueKey('sos-cancel-sending-btn'));
    expect(btn, findsOneWidget);
    await tester.tap(btn);
    expect(stub.cancels, 1);
  });

  testWidgets('sending, Bluetooth not confirmed: no Bluetooth claim, cancel '
      'enabled', (tester) async {
    final stub = await _pump(
      tester,
      MySosState(active: _alert(ble: false), submitting: true),
    );
    expect(find.byKey(const ValueKey('my-active-sos-banner')), findsNothing);
    expect(find.text('Se trimite SOS…'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('sos-cancel-sending-btn')));
    expect(stub.cancels, 1);
  });

  testWidgets('sending, Bluetooth confirmed: banner with enabled cancel', (
    tester,
  ) async {
    final stub = await _pump(
      tester,
      MySosState(active: _alert(ble: true), submitting: true),
    );
    expect(find.byKey(const ValueKey('my-active-sos-banner')), findsOneWidget);
    expect(find.textContaining('Bluetooth'), findsWidgets);
    final btn = tester.widget<FilledButton>(
      find.byKey(const ValueKey('sos-resolve-mine-btn')),
    );
    expect(btn.onPressed, isNotNull);
    await tester.tap(find.byKey(const ValueKey('sos-resolve-mine-btn')));
    expect(stub.cancels, 1);
  });
}
