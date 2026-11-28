import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/navigation/nav_ridge_wind_card.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';

Widget _wrapCard(
  Widget child, {
  Locale locale = const Locale('ro'),
  Brightness brightness = Brightness.light,
  Size size = const Size(375, 667),
  double textScale = 1.0,
}) {
  return MediaQuery(
    data: MediaQueryData(
      size: size,
      textScaler: TextScaler.linear(textScale),
    ),
    child: MaterialApp(
      locale: locale,
      theme: brightness == Brightness.dark
          ? ThemeData.dark()
          : ThemeData.light(),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: Padding(
          padding: const EdgeInsets.all(16),
          child: child,
        ),
      ),
    ),
  );
}

void main() {
  group('NavRidgeWindCard', () {
    testWidgets('shows title, gusts/ETA body, ack button, and hides bypass when null', (
      tester,
    ) async {
      var acked = false;
      await tester.pumpWidget(
        _wrapCard(
          NavRidgeWindCard(
            windPeakKmh: 78,
            etaMinutes: 25,
            onAcknowledge: () => acked = true,
          ),
        ),
      );

      final l10n = lookupAppLocalizations(const Locale('ro'));
      expect(find.byKey(const Key('nav-ridge-wind-card')), findsOneWidget);
      expect(find.text(l10n.nav_ridge_wind_title), findsOneWidget);
      expect(find.text(l10n.nav_ridge_wind_body(78, 25)), findsOneWidget);
      expect(find.text(l10n.nav_ridge_wind_ack), findsOneWidget);
      expect(find.text(l10n.nav_ridge_wind_bypass), findsNothing);

      // Uses dangerBg/dangerText, never SOS red.
      final container = tester.widget<Container>(
        find.byKey(const Key('nav-ridge-wind-card')),
      );
      final dec = container.decoration! as BoxDecoration;
      expect(dec.color, HiikoTokens.dangerBg);
      expect(dec.color, isNot(HiikoTokens.sos));

      await tester.tap(find.text(l10n.nav_ridge_wind_ack));
      expect(acked, isTrue);
    });

    testWidgets('renders bypass button only when onBypassRidge is provided', (
      tester,
    ) async {
      var bypassed = false;
      await tester.pumpWidget(
        _wrapCard(
          NavRidgeWindCard(
            windPeakKmh: 92,
            etaMinutes: 18,
            onBypassRidge: () => bypassed = true,
            onAcknowledge: () {},
          ),
        ),
      );

      final l10n = lookupAppLocalizations(const Locale('ro'));
      expect(find.text(l10n.nav_ridge_wind_bypass), findsOneWidget);
      await tester.tap(find.text(l10n.nav_ridge_wind_bypass));
      expect(bypassed, isTrue);
    });

    testWidgets('zero overflow at 320x568 with textScaleFactor 1.3 in dark mode', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(320, 568));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        _wrapCard(
          NavRidgeWindCard(
            windPeakKmh: 105,
            etaMinutes: 42,
            onBypassRidge: () {},
            onAcknowledge: () {},
          ),
          brightness: Brightness.dark,
          size: const Size(320, 568),
          textScale: 1.3,
        ),
      );
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('nav-ridge-wind-card')), findsOneWidget);
    });
  });

  group('NavFreezingTrailChip', () {
    testWidgets('renders freezing copy, tooltipped dismiss icon, and zero overflow at 320x568 @ 1.3x', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(320, 568));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      var dismissed = false;
      await tester.pumpWidget(
        _wrapCard(
          NavFreezingTrailChip(onDismiss: () => dismissed = true),
          size: const Size(320, 568),
          textScale: 1.3,
        ),
      );
      await tester.pump();

      final l10n = lookupAppLocalizations(const Locale('ro'));
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('nav-freezing-chip')), findsOneWidget);
      expect(find.text(l10n.nav_freezing_chip), findsOneWidget);

      final closeBtn = tester.widget<IconButton>(find.byType(IconButton));
      expect(closeBtn.tooltip, isNotNull);
      expect(closeBtn.tooltip, isNotEmpty);

      await tester.tap(find.byType(IconButton));
      expect(dismissed, isTrue);
    });
  });
}
