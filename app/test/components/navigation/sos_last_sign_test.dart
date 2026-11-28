import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/navigation/my_sos_overlay.dart';
import 'package:hiiko/components/navigation/sos_banner_and_dialog.dart';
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
  int resends = 0;
  @override
  MySosState build() => initial;
  @override
  Future<void> resend() async => resends++;
}

Widget _app(Widget child, {Locale locale = const Locale('ro')}) => MaterialApp(
  localizationsDelegates: const [
    AppLocalizations.delegate,
    GlobalMaterialLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
    GlobalCupertinoLocalizations.delegate,
  ],
  supportedLocales: AppLocalizations.supportedLocales,
  locale: locale,
  home: Scaffold(body: SingleChildScrollView(child: child)),
);

NearbySosResponderBanner _banner(SosAlertModel sos, {Duration? offset}) =>
    NearbySosResponderBanner(
      sos: sos,
      serverClockOffset: offset,
      onRespondComing: () {},
      onCancelRespond: () {},
    );

void main() {
  testWidgets('shows the minutes since the last sign, not highlighted', (
    tester,
  ) async {
    final sos = SosAlertModel(
      id: 'a',
      lat: 1,
      lon: 1,
      lastSeenAt: DateTime.now().toUtc().subtract(const Duration(minutes: 5)),
    );
    await tester.pumpWidget(_app(_banner(sos)));
    expect(find.text('Ultimul semn acum 5 min'), findsOneWidget);
    expect(find.byKey(const ValueKey('sos-last-sign-stale')), findsNothing);
  });

  testWidgets('more than 1 h: hours, highlighted', (tester) async {
    final sos = SosAlertModel(
      id: 'a',
      lat: 1,
      lon: 1,
      lastSeenAt: DateTime.now().toUtc().subtract(const Duration(hours: 3)),
    );
    await tester.pumpWidget(_app(_banner(sos)));
    expect(find.text('Fără semn de 3 h'), findsOneWidget);
    expect(find.byKey(const ValueKey('sos-last-sign-stale')), findsOneWidget);
  });

  testWidgets('uses the server clock offset, falls back to createdAt', (
    tester,
  ) async {
    // Phone clock 2 h behind the server: the real age is 5 min, not -115.
    final sos = SosAlertModel(
      id: 'a',
      lat: 1,
      lon: 1,
      createdAt: DateTime.now()
          .toUtc()
          .add(const Duration(hours: 2))
          .subtract(const Duration(minutes: 5)),
    );
    await tester.pumpWidget(
      _app(
        _banner(sos, offset: const Duration(hours: 2)),
        locale: const Locale('en'),
      ),
    );
    expect(find.text('Last sign 5 min ago'), findsOneWidget);
  });

  testWidgets('no time at all: no line', (tester) async {
    await tester.pumpWidget(
      _app(_banner(SosAlertModel(id: 'a', lat: 1, lon: 1))),
    );
    expect(find.textContaining('semn'), findsNothing);
  });

  testWidgets('Resend button shows a pending state while the resend waits', (
    tester,
  ) async {
    final stub = _StubSos(
      MySosState(
        resendPending: true,
        active: SosAlertModel(
          id: 'srv-1',
          clientSosId: '0123456789abcdef',
          status: 'expired',
          lat: 45.5,
          lon: 25.2,
          isMine: true,
        ),
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          onlineStatusProvider.overrideWith(_StubOnline.new),
          localeProvider.overrideWithValue(const Locale('ro')),
          mySosProvider.overrideWith(() => stub),
        ],
        child: _app(const MySosOverlay()),
      ),
    );
    await tester.pump();
    expect(
      find.text('Se retrimite SOS... se așteaptă conexiunea'),
      findsOneWidget,
    );
    expect(find.text('Retrimite SOS'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('sos-resend-btn')));
    expect(stub.resends, 0, reason: 'already queued');
  });
}
