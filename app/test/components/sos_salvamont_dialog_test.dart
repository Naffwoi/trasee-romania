import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/navigation/my_sos_overlay.dart';
import 'package:hiiko/components/navigation/sos_banner_and_dialog.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/models/emergency/salvamont_models.dart';
import 'package:hiiko/util/emergency/phone_dialer.dart'
    show kSalvamontNationalDisplay;
import 'package:hiiko/util/emergency/salvamont_resolver.dart';

void main() {
  late SalvamontDataset dataset;

  setUpAll(() {
    final raw = File('assets/data/salvamont_ro.json').readAsStringSync();
    dataset = SalvamontDataset.fromJson(
      jsonDecode(raw) as Map<String, dynamic>,
    );
  });

  testWidgets(
    'SosTriggerDialog renders nearest Salvamont base and multi-county ridge phones at Vf. Omu',
    (tester) async {
      final omuRes = resolveNearestSalvamont(
        dataset,
        45.4458,
        25.4563,
        userEle: 2505,
        localeCode: 'ro',
      );
      SalvamontPoint? routedTarget;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SosTriggerDialog(
              isRo: true,
              salvamontResolution: omuRes,
              onRouteToSalvamont: (pt) => routedTarget = pt,
            ),
          ),
        ),
      );

      expect(find.byKey(const ValueKey('sos-call-112-btn')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('sos-call-salvamont-btn')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('sos-salvamont-nearest-card')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('sos-ridge-border-badge')),
        findsOneWidget,
      );

      for (final svc in omuRes.activeServices) {
        expect(
          find.byKey(ValueKey('sos-call-local-${svc.service.id}')),
          findsOneWidget,
        );
      }

      await tester.tap(
        find.byKey(const ValueKey('sos-route-to-salvamont-btn')),
      );
      await tester.pumpAndSettle();
      expect(routedTarget?.id, omuRes.nearestBases.first.point.id);
    },
  );

  group('H.2-6b: no hardcoded Romanian default without isRo', () {
    // No AppLocalizations delegate -> the widgets must resolve the texts
    // themselves from the contextual Localizations locale / device locale.
    Future<void> pumpIn(
      WidgetTester tester,
      Locale appLocale,
      Widget child, {
      bool fullScreen = false,
    }) async {
      final body = fullScreen
          ? child
          : Scaffold(body: SingleChildScrollView(child: child));
      await tester.pumpWidget(
        MaterialApp(
          // Nested Localizations with the framework delegates only: the
          // Localizations locale is [appLocale] (even an unsupported one) but
          // no contextual AppLocalizations exists.
          home: Localizations(
            locale: appLocale,
            delegates: const [
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            child: body,
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    for (final locale in AppLocalizations.supportedLocales) {
      final code = locale.languageCode;
      testWidgets('SosEmergencyPhoneButtonsRow() reads $code', (tester) async {
        await pumpIn(tester, locale, const SosEmergencyPhoneButtonsRow());
        final l10n = lookupAppLocalizations(locale);
        expect(
          find.text(
            l10n.sos_active_salvamont_national(kSalvamontNationalDisplay),
          ),
          findsOneWidget,
        );
      });

      testWidgets('SosSendFailedCard() reads $code', (tester) async {
        await pumpIn(tester, locale, const SosSendFailedCard());
        final l10n = lookupAppLocalizations(locale);
        expect(find.text(l10n.sos_send_failed_title), findsOneWidget);
      });

      testWidgets('SosTriggerDialog() reads $code', (tester) async {
        await pumpIn(
          tester,
          locale,
          const SosTriggerDialog(),
          fullScreen: true,
        );
        final l10n = lookupAppLocalizations(locale);
        expect(find.text(l10n.sos_locating), findsWidgets);
      });
    }

    testWidgets('unsupported app locale falls to device locale (fr)', (
      tester,
    ) async {
      tester.platformDispatcher.localeTestValue = const Locale('fr');
      addTearDown(tester.platformDispatcher.clearLocaleTestValue);
      await pumpIn(tester, const Locale('ja'), const SosSendFailedCard());
      final fr = lookupAppLocalizations(const Locale('fr'));
      expect(find.text(fr.sos_send_failed_title), findsOneWidget);
    });

    testWidgets('unsupported app + device locale (ja) falls to English', (
      tester,
    ) async {
      tester.platformDispatcher.localeTestValue = const Locale('ja');
      addTearDown(tester.platformDispatcher.clearLocaleTestValue);
      await pumpIn(tester, const Locale('ja'), const SosSendFailedCard());
      final en = lookupAppLocalizations(const Locale('en'));
      final ro = lookupAppLocalizations(const Locale('ro'));
      expect(find.text(en.sos_send_failed_title), findsOneWidget);
      expect(find.text(ro.sos_send_failed_title), findsNothing);
    });

    testWidgets('explicit isRo still forces ro / en', (tester) async {
      await pumpIn(
        tester,
        const Locale('de'),
        const SosEmergencyPhoneButtonsRow(isRo: true),
      );
      final ro = lookupAppLocalizations(const Locale('ro'));
      expect(
        find.text(ro.sos_active_salvamont_national(kSalvamontNationalDisplay)),
        findsOneWidget,
      );
    });

    test('sosLastSignText without l10n/isRo resolves the device locale', () {
      final de = lookupAppLocalizations(const Locale('de'));
      expect(
        sosLastSignText(de, const Duration(minutes: 5)),
        de.sos_last_seen_minutes(5),
      );
      expect(
        sosLastSignText(null, const Duration(minutes: 5), isRo: false),
        lookupAppLocalizations(const Locale('en')).sos_last_seen_minutes(5),
      );
      expect(
        sosLastSignText(null, const Duration(minutes: 5), isRo: true),
        lookupAppLocalizations(const Locale('ro')).sos_last_seen_minutes(5),
      );
    });

    testWidgets('SosLastSignLine() without isRo reads app locale (es)', (
      tester,
    ) async {
      final now = DateTime.now();
      final sos = SosAlertModel.fromJson({
        'id': 's1',
        'lat': 45.0,
        'lon': 25.0,
        'createdAt': now.subtract(const Duration(minutes: 7)).toIso8601String(),
        'lastSeenAt': now
            .subtract(const Duration(minutes: 7))
            .toIso8601String(),
      });
      await pumpIn(tester, const Locale('es'), SosLastSignLine(sos: sos));
      final es = lookupAppLocalizations(const Locale('es'));
      expect(find.text(es.sos_last_seen_minutes(7)), findsOneWidget);
    });
  });
}
