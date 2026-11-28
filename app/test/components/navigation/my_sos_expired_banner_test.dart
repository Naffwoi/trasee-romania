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
  int resends = 0;

  @override
  MySosState build() => initial;

  @override
  Future<void> cancel() async => cancels++;

  @override
  Future<void> resend() async => resends++;
}

Future<_StubSos> _pump(WidgetTester tester, Locale locale) async {
  final stub = _StubSos(
    MySosState(
      active: SosAlertModel(
        id: 'srv-1',
        clientSosId: '0123456789abcdef',
        status: 'expired',
        lat: 45.5,
        lon: 25.2,
        isMine: true,
        viaBluetooth: true,
      ),
    ),
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        onlineStatusProvider.overrideWith(_StubOnline.new),
        localeProvider.overrideWithValue(locale),
        mySosProvider.overrideWith(() => stub),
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
        home: const Scaffold(body: MySosOverlay()),
      ),
    ),
  );
  await tester.pump();
  return stub;
}

void main() {
  testWidgets('expired: Romanian title, big resend action, cancel stays', (
    tester,
  ) async {
    final stub = await _pump(tester, const Locale('ro'));
    expect(find.text('SOS expirat pe server'), findsOneWidget);
    expect(find.text('Retrimite SOS'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('sos-resend-btn')));
    expect(stub.resends, 1);
    await tester.tap(find.byKey(const ValueKey('sos-resolve-mine-btn')));
    expect(stub.cancels, 1);
  });

  testWidgets('expired: English strings', (tester) async {
    await _pump(tester, const Locale('en'));
    expect(find.text('SOS expired on the server'), findsOneWidget);
    expect(find.text('Resend SOS'), findsOneWidget);
  });
}
