import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/base/plus_menu_sheet.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/i18n/app_localizations_ro.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/theme/theme.dart';

class _ControllableOnlineStatus extends OnlineStatus {
  _ControllableOnlineStatus(this._initial);

  final bool _initial;

  @override
  bool build() => _initial;
}

Future<void> _pumpTriggerHost(
  WidgetTester tester, {
  bool isOnline = true,
  VoidCallback? onSheetClosed,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        onlineStatusProvider.overrideWith(
          () => _ControllableOnlineStatus(isOnline),
        ),
      ],
      child: MaterialApp(
        theme: AppTheme.createTheme(Brightness.light),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('ro'),
        home: Scaffold(
          body: Center(
            child: Consumer(
              builder: (context, ref, _) => ElevatedButton(
                key: const ValueKey('open-plus-sheet-btn'),
                onPressed: () => showPlusMenuSheet(
                  context,
                  ref,
                  onSheetClosed: onSheetClosed,
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  final ro = AppLocalizationsRo();

  testWidgets(
    'showPlusMenuSheet opens modal bottom sheet with 4 rows, invokes onSheetClosed, and scrim tap closes it',
    (tester) async {
      var closedCount = 0;
      await _pumpTriggerHost(tester, onSheetClosed: () => closedCount++);

      await tester.tap(find.byKey(const ValueKey('open-plus-sheet-btn')));
      await tester.pumpAndSettle();

      // Sheet title and all 4 rows are visible.
      expect(find.text('Ce vrei să faci?'), findsOneWidget);
      expect(find.byType(PlusMenuList), findsOneWidget);
      expect(find.text(ro.plus_record_title), findsOneWidget);
      expect(find.text(ro.plus_record_body), findsOneWidget);
      expect(find.text(ro.plus_draw_title), findsOneWidget);
      expect(find.text(ro.plus_draw_body), findsOneWidget);
      expect(find.text(ro.trail_source_group_title), findsOneWidget);
      expect(find.text(ro.plus_group_body), findsOneWidget);
      expect(find.text(ro.plus_import_title), findsOneWidget);
      expect(find.text(ro.plus_import_body), findsOneWidget);

      // Scrim tap near top of screen closes the modal sheet.
      await tester.tapAt(const Offset(20, 20));
      await tester.pumpAndSettle();

      expect(find.text('Ce vrei să faci?'), findsNothing);
      expect(closedCount, 1);
    },
  );

  testWidgets('draw row is disabled while offline', (tester) async {
    await _pumpTriggerHost(tester, isOnline: false);

    await tester.tap(find.byKey(const ValueKey('open-plus-sheet-btn')));
    await tester.pumpAndSettle();

    final drawInkWell = tester.widget<InkWell>(
      find.ancestor(
        of: find.text(ro.plus_draw_title),
        matching: find.byType(InkWell),
      ),
    );
    expect(drawInkWell.onTap, isNull);

    final recordInkWell = tester.widget<InkWell>(
      find.ancestor(
        of: find.text(ro.plus_record_title),
        matching: find.byType(InkWell),
      ),
    );
    expect(recordInkWell.onTap, isNotNull);

    final groupInkWell = tester.widget<InkWell>(
      find.ancestor(
        of: find.text(ro.trail_source_group_title),
        matching: find.byType(InkWell),
      ),
    );
    expect(groupInkWell.onTap, isNotNull);

    final importInkWell = tester.widget<InkWell>(
      find.ancestor(
        of: find.text(ro.plus_import_title),
        matching: find.byType(InkWell),
      ),
    );
    expect(importInkWell.onTap, isNotNull);
  });
}
