import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hiiko/components/base/hiiko_layout.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/i18n/app_localizations_ro.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/router_provider.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/theme/theme.dart';

class _SignedOutAuth extends Auth {
  @override
  UserEntity? build() => null;
}

class _Online extends OnlineStatus {
  @override
  bool build() => true;
}

Future<GoRouter> _pumpLayout(
  WidgetTester tester, {
  String initialLocation = '/map',
  TargetPlatform platform = TargetPlatform.android,
  Size? size,
  double textScale = 1.0,
  bool disableAnimations = false,
  Brightness brightness = Brightness.light,
}) async {
  if (size != null) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
  }

  final router = GoRouter(
    initialLocation: initialLocation,
    routes: [
      ShellRoute(
        builder: (context, state, child) => HiikoLayout(child: child),
        routes: [
          GoRoute(
            path: '/map',
            builder: (_, _) => const Center(child: Text('page-map')),
          ),
          GoRoute(
            path: '/community',
            builder: (_, _) => const Center(child: Text('page-community')),
          ),
          GoRoute(
            path: '/profile',
            builder: (_, _) => const Center(child: Text('page-profile')),
          ),
          // Non-root routes placed inside ShellRoute to verify HiikoLayout
          // itself hides the capsule on non-root destinations.
          GoRoute(
            path: '/trail/:id',
            builder: (_, state) =>
                Center(child: Text('page-trail-${state.pathParameters['id']}')),
            routes: [
              GoRoute(
                path: 'navigate',
                builder: (_, state) => Center(
                  child: Text('page-nav-${state.pathParameters['id']}'),
                ),
              ),
            ],
          ),
          GoRoute(
            path: '/record',
            builder: (_, _) => const Center(child: Text('page-record')),
          ),
        ],
      ),
    ],
  );
  addTearDown(router.dispose);

  final baseTheme = AppTheme.createTheme(brightness);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        authProvider.overrideWith(_SignedOutAuth.new),
        onlineStatusProvider.overrideWith(_Online.new),
        routerProvider.overrideWithValue(router),
      ],
      child: MaterialApp.router(
        theme: baseTheme.copyWith(platform: platform),
        routerConfig: router,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('ro'),
        builder: (context, child) {
          final data = MediaQuery.of(context);
          return MediaQuery(
            data: data.copyWith(
              textScaler: TextScaler.linear(textScale),
              disableAnimations: disableAnimations,
            ),
            child: child!,
          );
        },
      ),
    ),
  );
  await tester.pumpAndSettle();
  return router;
}

Color? _tabTextColor(WidgetTester tester, String label) {
  final text = tester.widget<Text>(find.text(label));
  return text.style?.color;
}

BoxDecoration? _tabPillDecoration(WidgetTester tester, Key tabKey) {
  final animated = tester.widget<AnimatedContainer>(
    find.descendant(
      of: find.byKey(tabKey),
      matching: find.byType(AnimatedContainer),
    ),
  );
  return animated.decoration as BoxDecoration?;
}

void main() {
  final ro = AppLocalizationsRo();

  testWidgets('bottom tab capsule is text-only with zero icons or avatars (VF1-4)', (tester) async {
    await _pumpLayout(tester);
    final capsule = find.byKey(const ValueKey('nav-capsule'));
    expect(
      find.descendant(of: capsule, matching: find.byType(Icon)),
      findsNothing,
    );
    expect(
      find.descendant(of: capsule, matching: find.byType(CircleAvatar)),
      findsNothing,
    );
  });

  testWidgets(
    'shows exactly 3 destinations (Hartă, Comunitate, Eu) without + or Salvate and navigates on tap',
    (tester) async {
      final router = await _pumpLayout(tester, initialLocation: '/map');

      final mapFinder = find.text(ro.tab_map);
      final communityFinder = find.text(ro.tab_community);
      final meFinder = find.text(ro.tab_me);

      expect(ro.tab_map, 'Hartă');
      expect(ro.tab_community, 'Comunitate');
      expect(ro.tab_me, 'Eu');

      expect(mapFinder, findsOneWidget);
      expect(communityFinder, findsOneWidget);
      expect(meFinder, findsOneWidget);

      // No +, no Salvate tab, no legacy Explorează label in the shell bar.
      expect(find.bySemanticsLabel(ro.plus_open_a11y), findsNothing);
      expect(find.text(ro.tab_saved), findsNothing);
      expect(find.text(ro.explore), findsNothing);

      // Left-to-right order: Hartă < Comunitate < Eu.
      final xs = [
        tester.getCenter(mapFinder).dx,
        tester.getCenter(communityFinder).dx,
        tester.getCenter(meFinder).dx,
      ];
      expect(xs[0], lessThan(xs[1]));
      expect(xs[1], lessThan(xs[2]));

      // Tap targets >= 48x48 dp.
      for (final key in const [
        ValueKey('nav-tab-map'),
        ValueKey('nav-tab-community'),
        ValueKey('nav-tab-me'),
      ]) {
        final size = tester.getSize(find.byKey(key));
        expect(size.width, greaterThanOrEqualTo(48));
        expect(size.height, greaterThanOrEqualTo(48));
      }

      // /map -> Hartă selected with white pill & ink label.
      expect(
        _tabPillDecoration(tester, const ValueKey('nav-tab-map'))?.color,
        Colors.white,
      );
      expect(_tabTextColor(tester, ro.tab_map), HiikoTokens.ink);
      expect(
        _tabPillDecoration(tester, const ValueKey('nav-tab-community'))?.color,
        Colors.transparent,
      );
      expect(
        _tabPillDecoration(tester, const ValueKey('nav-tab-me'))?.color,
        Colors.transparent,
      );

      await tester.tap(communityFinder);
      await tester.pumpAndSettle();
      expect(router.state.uri.path, '/community');
      expect(find.text('page-community'), findsOneWidget);
      expect(
        _tabPillDecoration(tester, const ValueKey('nav-tab-community'))?.color,
        Colors.white,
      );
      expect(_tabTextColor(tester, ro.tab_community), HiikoTokens.ink);

      await tester.tap(meFinder);
      await tester.pumpAndSettle();
      expect(router.state.uri.path, '/profile');
      expect(find.text('page-profile'), findsOneWidget);
      expect(
        _tabPillDecoration(tester, const ValueKey('nav-tab-me'))?.color,
        Colors.white,
      );
      expect(_tabTextColor(tester, ro.tab_me), HiikoTokens.ink);

      await tester.tap(mapFinder);
      await tester.pumpAndSettle();
      expect(router.state.uri.path, '/map');
      expect(find.text('page-map'), findsOneWidget);
      expect(
        _tabPillDecoration(tester, const ValueKey('nav-tab-map'))?.color,
        Colors.white,
      );
    },
  );

  testWidgets(
    'floating dark capsule is hidden on /trail/:id, /record, and /trail/:id/navigate',
    (tester) async {
      final router = await _pumpLayout(tester, initialLocation: '/map');
      expect(find.byKey(const ValueKey('nav-capsule')), findsOneWidget);

      for (final hiddenPath in ['/trail/42', '/record', '/trail/42/navigate']) {
        router.go(hiddenPath);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('nav-capsule')),
          findsNothing,
          reason: 'Capsule must be hidden on $hiddenPath',
        );
        expect(find.text(ro.tab_map), findsNothing);
      }

      // Returning to a root tab restores the capsule.
      router.go('/community');
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('nav-capsule')), findsOneWidget);
    },
  );

  testWidgets(
    'capsule is solid HiikoTokens.ink with zero BackdropFilter on Android and iOS (VF0-2)',
    (tester) async {
      await _pumpLayout(tester, platform: TargetPlatform.android);
      expect(find.byType(BackdropFilter), findsNothing);

      final androidCapsule = tester.widget<Container>(
        find.byKey(const ValueKey('nav-capsule')),
      );
      final androidDec = androidCapsule.decoration! as BoxDecoration;
      expect(androidDec.color, HiikoTokens.ink);
      expect(androidDec.borderRadius, BorderRadius.circular(32));

      await _pumpLayout(tester, platform: TargetPlatform.iOS);
      expect(find.byType(BackdropFilter), findsNothing);

      final iosCapsule = tester.widget<Container>(
        find.byKey(const ValueKey('nav-capsule')),
      );
      final iosDec = iosCapsule.decoration! as BoxDecoration;
      expect(iosDec.color, HiikoTokens.ink);
      expect(iosDec.borderRadius, BorderRadius.circular(32));
    },
  );

  testWidgets('respects MediaQuery.disableAnimations for tab pill transition', (
    tester,
  ) async {
    await _pumpLayout(tester, disableAnimations: true);
    final animated = tester.widget<AnimatedContainer>(
      find.descendant(
        of: find.byKey(const ValueKey('nav-tab-map')),
        matching: find.byType(AnimatedContainer),
      ),
    );
    expect(animated.duration, Duration.zero);
  });

  testWidgets(
    'floating capsule does not overflow at 320x568 with textScale 1.3',
    (tester) async {
      await _pumpLayout(
        tester,
        size: const Size(320, 568),
        textScale: 1.3,
      );
      expect(tester.takeException(), isNull);
      expect(find.byKey(const ValueKey('nav-capsule')), findsOneWidget);
      for (final key in const [
        ValueKey('nav-tab-map'),
        ValueKey('nav-tab-community'),
        ValueKey('nav-tab-me'),
      ]) {
        final size = tester.getSize(find.byKey(key));
        expect(size.width, greaterThanOrEqualTo(48));
        expect(size.height, greaterThanOrEqualTo(48));
      }
    },
  );

  testWidgets('floating capsule does not overflow at 375x667 and 430x932', (
    tester,
  ) async {
    for (final viewport in const [Size(375, 667), Size(430, 932)]) {
      await _pumpLayout(tester, size: viewport);
      expect(tester.takeException(), isNull);
      expect(find.byKey(const ValueKey('nav-capsule')), findsOneWidget);
    }
  });

  testWidgets('floating capsule is centered and narrower than full width (VF1-4 follow-up)', (
    tester,
  ) async {
    await _pumpLayout(tester, size: const Size(402, 874));
    final capsuleRect = tester.getRect(find.byKey(const ValueKey('nav-capsule')));
    expect(capsuleRect.width, lessThan(340));
    expect(capsuleRect.height, inInclusiveRange(52.0, 54.0));
    expect((capsuleRect.center.dx - 201.0).abs(), lessThan(2.0));

    final pillRect = tester.getRect(
      find.descendant(
        of: find.byKey(const ValueKey('nav-tab-map')),
        matching: find.byType(AnimatedContainer),
      ),
    );
    expect(pillRect.height, inInclusiveRange(36.0, 38.0));

    for (final key in const [
      ValueKey('nav-tab-map'),
      ValueKey('nav-tab-community'),
      ValueKey('nav-tab-me'),
    ]) {
      final size = tester.getSize(find.byKey(key));
      expect(size.width, greaterThanOrEqualTo(48.0));
      expect(size.height, greaterThanOrEqualTo(48.0));
    }
  });
}
