import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/routes/low_battery_screen.dart';
import 'package:hiiko/theme/theme.dart';

void main() {
  Widget wrap(
    Widget child, {
    Locale locale = const Locale('ro'),
    ThemeData? theme,
    double textScale = 1.0,
    bool disableAnimations = false,
  }) {
    return MaterialApp(
      theme: theme ?? AppTheme.lightTheme,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: locale,
      builder: (context, inner) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(textScale),
          disableAnimations: disableAnimations,
        ),
        child: inner!,
      ),
      home: child,
    );
  }

  group('LowBatteryScreen (G8)', () {
    testWidgets('renders all three suggestion cards without automatic OS toggles', (
      tester,
    ) async {
      final ro = lookupAppLocalizations(const Locale('ro'));

      await tester.pumpWidget(wrap(const LowBatteryScreen()));
      await tester.pumpAndSettle();

      expect(find.text(ro.low_battery_title), findsOneWidget);
      expect(find.text(ro.low_battery_subtitle), findsOneWidget);
      expect(find.text(ro.low_battery_tip_brightness_title), findsOneWidget);
      expect(find.text(ro.low_battery_tip_brightness_body), findsOneWidget);
      expect(find.text(ro.low_battery_tip_map_title), findsOneWidget);
      expect(find.text(ro.low_battery_tip_map_body), findsOneWidget);
      expect(find.text(ro.low_battery_tip_share_title), findsOneWidget);
      expect(find.text(ro.low_battery_tip_share_body), findsOneWidget);

      // Zero automatic OS mutation switches or sliders.
      expect(find.byType(Switch), findsNothing);
      expect(find.byType(Slider), findsNothing);

      // Optional CTAs hidden when callbacks omitted.
      expect(
        find.byKey(const ValueKey('low-battery-offline-maps-btn')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('low-battery-share-location-btn')),
        findsNothing,
      );

      // Back button has tooltip and >= 48x48 tap target.
      final backBtnFinder = find.byKey(const ValueKey('low-battery-back-btn'));
      final backBtn = tester.widget<IconButton>(
        find.descendant(of: backBtnFinder, matching: find.byType(IconButton)),
      );
      expect(backBtn.tooltip, isNotNull);
      expect(backBtn.tooltip, isNotEmpty);
      final backSize = tester.getSize(backBtnFinder);
      expect(backSize.width, greaterThanOrEqualTo(48));
      expect(backSize.height, greaterThanOrEqualTo(48));
    });

    testWidgets(
      'invokes onOpenOfflineMaps and onShareLocation with >= 48dp targets and guards double-tap',
      (tester) async {
        var offlineTapped = 0;
        var shareCalls = 0;
        final shareCompleter = Completer<void>();

        await tester.pumpWidget(
          wrap(
            LowBatteryScreen(
              onOpenOfflineMaps: () => offlineTapped++,
              onShareLocation: () async {
                shareCalls++;
                await shareCompleter.future;
              },
            ),
            locale: const Locale('en'),
            disableAnimations: true,
          ),
        );
        await tester.pumpAndSettle();

        final en = lookupAppLocalizations(const Locale('en'));
        final offlineBtn = find.byKey(
          const ValueKey('low-battery-offline-maps-btn'),
        );
        final shareBtn = find.byKey(
          const ValueKey('low-battery-share-location-btn'),
        );

        expect(find.text(en.low_battery_action_offline_maps), findsOneWidget);
        expect(find.text(en.low_battery_action_share_now), findsOneWidget);

        expect(tester.getSize(offlineBtn).height, greaterThanOrEqualTo(48));
        expect(tester.getSize(shareBtn).height, greaterThanOrEqualTo(48));

        await tester.tap(offlineBtn);
        await tester.pump();
        expect(offlineTapped, 1);

        await tester.ensureVisible(shareBtn);
        await tester.pump();
        await tester.tap(shareBtn);
        await tester.pump();
        await tester.tap(shareBtn);
        await tester.pump();
        expect(shareCalls, 1);

        shareCompleter.complete();
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'zero RenderFlex overflow across 320x568@1.3x, 375x667, and 430x932',
      (tester) async {
        final sizes = <({Size size, double scale, ThemeData theme})>[
          (size: const Size(320, 568), scale: 1.3, theme: AppTheme.lightTheme),
          (size: const Size(375, 667), scale: 1.0, theme: AppTheme.darkTheme),
          (size: const Size(430, 932), scale: 1.0, theme: AppTheme.sunTheme),
        ];

        for (final entry in sizes) {
          tester.view.physicalSize = entry.size;
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);

          final errors = <FlutterErrorDetails>[];
          final prevOnError = FlutterError.onError;
          FlutterError.onError = errors.add;
          addTearDown(() => FlutterError.onError = prevOnError);

          await tester.pumpWidget(
            wrap(
              LowBatteryScreen(
                onOpenOfflineMaps: () {},
                onShareLocation: () async {},
              ),
              textScale: entry.scale,
              theme: entry.theme,
            ),
          );
          await tester.pumpAndSettle();

          FlutterError.onError = prevOnError;
          expect(
            errors,
            isEmpty,
            reason: 'Overflow or layout error at ${entry.size} @ ${entry.scale}x',
          );
        }
      },
    );
  });
}
