import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/routes/settings_screen.dart';

class _StubAuth extends Auth {
  @override
  Future<UserEntity?> build() async => null;
}

void main() {
  testWidgets(
    'settings screen renders Account, Map and app, About sections in order with Offline maps',
    (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [authProvider.overrideWith(_StubAuth.new)],
          child: const MaterialApp(
            localizationsDelegates: [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            locale: Locale('en'),
            home: SettingsScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final l10n = lookupAppLocalizations(const Locale('en'));
      final appHeader = find.text(l10n.settings_section_on_mountain);
      final aboutHeader = find.text(l10n.about);
      final offlineMapsRow = find.text('Offline maps');

      expect(appHeader, findsOneWidget);
      expect(aboutHeader, findsOneWidget);
      expect(offlineMapsRow, findsOneWidget);

      final appY = tester.getTopLeft(appHeader).dy;
      final offlineMapsY = tester.getTopLeft(offlineMapsRow).dy;
      final aboutY = tester.getTopLeft(aboutHeader.first).dy;

      expect(appY, lessThan(offlineMapsY));
      expect(offlineMapsY, lessThan(aboutY));
    },
  );
}
