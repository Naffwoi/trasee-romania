import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/routes/settings_about_screen.dart';

Widget _app(SettingsAboutScreen screen) => MaterialApp(
  localizationsDelegates: const [
    AppLocalizations.delegate,
    GlobalMaterialLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
    GlobalCupertinoLocalizations.delegate,
  ],
  supportedLocales: AppLocalizations.supportedLocales,
  locale: const Locale('ro'),
  home: screen,
);

void main() {
  setUp(() {
    PackageInfo.setMockInitialValues(
      appName: 'app',
      packageName: 'pkg',
      version: '0.2.1',
      buildNumber: '33',
      buildSignature: '',
    );
  });

  testWidgets('the row shares the zipped error log', (tester) async {
    File? shared;
    await tester.pumpWidget(
      _app(
        SettingsAboutScreen(
          buildErrorLog: () async => File('error-log.zip'),
          shareErrorLog: (file, origin) async => shared = file,
        ),
      ),
    );
    await tester.pumpAndSettle();

    final row = find.text('Trimite jurnalul de erori');
    expect(row, findsOneWidget);
    // Directly below the bug-report row.
    final bugY = tester.getTopLeft(find.byType(ListTile).at(2)).dy;
    final rowY = tester
        .getTopLeft(find.ancestor(of: row, matching: find.byType(ListTile)))
        .dy;
    expect(rowY, greaterThan(bugY));

    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(shared?.path, 'error-log.zip');
  });

  testWidgets('a failure shows the generic error toast', (tester) async {
    await tester.pumpWidget(
      _app(
        SettingsAboutScreen(
          buildErrorLog: () async => throw const FileSystemException('disk'),
          shareErrorLog: (file, origin) async {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Trimite jurnalul de erori'));
    await tester.pumpAndSettle();
    expect(find.text('Ceva nu a mers bine'), findsOneWidget);
  });
}
