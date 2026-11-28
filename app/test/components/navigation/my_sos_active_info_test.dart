import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/navigation/my_sos_overlay.dart';
import 'package:hiiko/components/navigation/nav_live_overlays.dart';
import 'package:hiiko/components/navigation/sos_banner_and_dialog.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/emergency/salvamont_models.dart';
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/provider/foreground_position_stream_provider.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/salvamont_provider.dart';
import 'package:hiiko/services/sos/sos_controller.dart';
import 'package:hiiko/util/emergency/gsm_viewshed.dart';
import 'package:hiiko/util/emergency/rescue_coordinates.dart';
import 'package:hiiko/util/emergency/salvamont_resolver.dart';
import 'package:hiiko/util/navigation/off_trail_router.dart';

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

const _malaiestiDataset = SalvamontDataset(
  version: 1,
  emergency112: '112',
  nationalDispatchPhone: '+40725826668',
  nationalDispatchLabel: '0-SALVAMONT (0725 826 668)',
  services: {
    'ro-bv-bran': SalvamontService(
      id: 'ro-bv-bran',
      name: 'Formația Salvamont Bran',
      shortName: 'Salvamont Bran',
      level: 'local',
      countyCode: 'BV',
      ansmrId: 31,
      primaryPhone: '+40723350697',
      secondaryPhones: [],
      phoneRoleRo: 'Formația locală Bran (Mălăiești)',
      massifs: ['Bucegi'],
    ),
  },
  points: [
    SalvamontPoint(
      id: 'refugiu-salvamont-malaiesti',
      name: 'Refugiul Salvamont Mălăiești',
      kind: SalvamontPointKind.post,
      permanence: SalvamontPermanence.seasonal,
      lat: 45.46546,
      lon: 25.45311,
      ele: 1720,
      massif: 'Bucegi',
      countyCode: 'BV',
      serviceId: 'ro-bv-bran',
    ),
  ],
);

SosAlertModel _activeAlert({
  String status = 'active',
  double lat = 45.4457,
  double lon = 25.4563,
  double ele = 2507,
  bool viaBluetooth = true,
}) => SosAlertModel(
  id: 'srv-1',
  clientSosId: '0123456789abcdef',
  status: status,
  lat: lat,
  lon: lon,
  ele: ele,
  isMine: true,
  viaBluetooth: viaBluetooth,
);

Future<_StubSos> _pumpOverlay(
  WidgetTester tester,
  MySosState initial, {
  Locale locale = const Locale('ro'),
  Size? size,
  SalvamontDataset dataset = _malaiestiDataset,
  Future<void> Function(String)? dialer,
}) async {
  if (size != null) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
  }
  final stub = _StubSos(initial);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        onlineStatusProvider.overrideWith(_StubOnline.new),
        localeProvider.overrideWithValue(locale),
        mySosProvider.overrideWith(() => stub),
        salvamontDatasetProvider.overrideWith((ref) async => dataset),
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
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(8),
            child: MySosOverlay(dialer: dialer),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
  return stub;
}

void main() {
  String? clipboardText;

  setUp(() {
    clipboardText = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.setData') {
            final args = call.arguments as Map?;
            clipboardText = args?['text']?.toString();
            return null;
          }
          if (call.method == 'Clipboard.getData') {
            return <String, dynamic>{'text': clipboardText};
          }
          return null;
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
  });

  testWidgets(
    'active banner shows coordinates, altitude, copy, nearest Salvamont base, 112 + Salvamont buttons without overflow at 320px',
    (tester) async {
      final dialed = <String>[];
      await _pumpOverlay(
        tester,
        MySosState(active: _activeAlert()),
        size: const Size(320, 640),
        dialer: (n) async {
          dialed.add(n);
        },
      );

      expect(find.text('Ești aici'), findsOneWidget);
      expect(find.text('45.44570, 25.45630'), findsOneWidget);
      expect(find.textContaining('2 507 m'), findsOneWidget);

      final copyBtn = find.byKey(const ValueKey('sos-active-copy-coords'));
      expect(copyBtn, findsOneWidget);
      await tester.tap(copyBtn);
      await tester.pump();
      expect(clipboardText, isNotNull);
      expect(clipboardText, contains('45.4457'));
      expect(clipboardText, contains('25.4563'));

      final salvamontBtn = find.byKey(
        const ValueKey('sos-active-salvamont-btn'),
      );
      expect(salvamontBtn, findsOneWidget);
      expect(find.text('Salvamont 0725 826 668'), findsOneWidget);
      final btn112 = find.text('112');
      expect(btn112, findsOneWidget);
      // At 320 px the two phone buttons are stacked, so the Salvamont number
      // keeps its full size.
      expect(
        tester.getCenter(salvamontBtn).dy - tester.getCenter(btn112).dy,
        greaterThan(30),
      );

      await tester.ensureVisible(salvamontBtn);
      await tester.pump();
      await tester.tap(salvamontBtn);
      await tester.tap(btn112);
      expect(dialed, ['+40725826668', '112']);

      final baseFinder = find.byKey(const ValueKey('sos-active-nearest-base'));
      expect(baseFinder, findsOneWidget);
      expect(
        find.text(
          'Cea mai apropiată bază: Refugiul Salvamont Mălăiești · 0723 350 697',
        ),
        findsOneWidget,
      );
      await tester.tap(baseFinder);
      expect(dialed.last, '+40723350697');

      // Status line and resolve button remain present.
      expect(
        find.text(
          'SOS Activ · Alertă trimisă drumeților pe 5 km (0 persoane confirmate încă)',
        ),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('sos-resolve-mine-btn')),
        findsOneWidget,
      );
      expect(find.text('Am rezolvat / Anulează SOS'), findsOneWidget);
    },
  );

  testWidgets(
    'expired banner shows coordinates block, nearest base, and both phone buttons',
    (tester) async {
      final dialed = <String>[];
      await _pumpOverlay(
        tester,
        MySosState(active: _activeAlert(status: 'expired')),
        size: const Size(320, 640),
        dialer: (n) async {
          dialed.add(n);
        },
      );

      expect(find.text('SOS expirat pe server'), findsOneWidget);
      expect(find.text('Ești aici'), findsOneWidget);
      expect(find.text('45.44570, 25.45630'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('sos-active-copy-coords')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('sos-active-nearest-base')),
        findsOneWidget,
      );
      expect(find.text('Salvamont 0725 826 668'), findsOneWidget);
      expect(find.text('112'), findsOneWidget);

      // The expired card is taller than the 60 % cap: the phone buttons sit
      // below the fold, behind the cancel and resend actions.
      await tester.ensureVisible(
        find.byKey(const ValueKey('sos-active-salvamont-btn')),
      );
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('sos-active-salvamont-btn')));
      expect(dialed, ['+40725826668']);
    },
  );

  testWidgets(
    'sending card shows coordinates block, nearest base, and both phone buttons',
    (tester) async {
      final dialed = <String>[];
      await _pumpOverlay(
        tester,
        MySosState(submitting: true, active: _activeAlert(viaBluetooth: false)),
        size: const Size(320, 640),
        dialer: (n) async {
          dialed.add(n);
        },
      );

      expect(find.text('Se trimite SOS…'), findsOneWidget);
      expect(find.text('Ești aici'), findsOneWidget);
      expect(find.text('45.44570, 25.45630'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('sos-active-copy-coords')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('sos-active-nearest-base')),
        findsOneWidget,
      );
      expect(find.text('Salvamont 0725 826 668'), findsOneWidget);
      expect(find.text('112'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('sos-active-salvamont-btn')));
      expect(dialed, ['+40725826668']);
    },
  );

  testWidgets(
    'failed card shows coordinates block, nearest base, and Salvamont phone number button',
    (tester) async {
      final dialed = <String>[];
      final res = resolveNearestSalvamont(
        _malaiestiDataset,
        45.4457,
        25.4563,
        userEle: 2507,
        localeCode: 'ro',
      );
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('ro'),
          home: Scaffold(
            body: SosSendFailedCard(
              lat: 45.4457,
              lon: 25.4563,
              ele: 2507,
              salvamont: res,
              onDial: (n) async {
                dialed.add(n);
                return true;
              },
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Ești aici'), findsOneWidget);
      expect(find.text('45.44570, 25.45630'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('sos-active-copy-coords')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('sos-active-nearest-base')),
        findsOneWidget,
      );
      expect(find.text('Sună 112'), findsOneWidget);
      expect(find.text('Salvamont 0725 826 668'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('sos-failed-call-112-btn')));
      await tester.tap(
        find.byKey(const ValueKey('sos-failed-call-salvamont-btn')),
      );
      await tester.tap(find.byKey(const ValueKey('sos-active-nearest-base')));
      expect(dialed, ['112', '+40725826668', '+40723350697']);
    },
  );

  testWidgets(
    'SOS without coordinates (0, 0) shows phone buttons and no coordinates block',
    (tester) async {
      final dialed = <String>[];
      await _pumpOverlay(
        tester,
        MySosState(active: _activeAlert(lat: 0, lon: 0, ele: 0)),
        dialer: (n) async {
          dialed.add(n);
        },
      );

      expect(find.text('Ești aici'), findsNothing);
      expect(
        find.byKey(const ValueKey('sos-active-copy-coords')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('sos-active-nearest-base')),
        findsNothing,
      );
      expect(find.text('112'), findsOneWidget);
      expect(find.text('Salvamont 0725 826 668'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('sos-active-salvamont-btn')));
      expect(dialed, ['+40725826668']);
    },
  );

  testWidgets(
    'MySosOverlay caps height at 60% of screen and scrolls when taller',
    (tester) async {
      await _pumpOverlay(
        tester,
        MySosState(failed: true, active: _activeAlert()),
        size: const Size(320, 420),
      );

      final overlayRect = tester.getRect(find.byType(MySosOverlay));
      expect(overlayRect.height, lessThanOrEqualTo(420 * 0.6 + 0.5));
      expect(
        find.descendant(
          of: find.byType(MySosOverlay),
          matching: find.byType(SingleChildScrollView),
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'NavLiveSosOverlays shows coordinates, Salvamont base, and Salvamont 0725 826 668 on active and failed SOS',
    (tester) async {
      final liveActionBusy = ValueNotifier<bool>(false);
      final myActiveSos = ValueNotifier<SosAlertModel?>(_activeAlert());
      final nearbySosAlerts = ValueNotifier<List<SosAlertModel>>(const []);
      final rescueRoute = ValueNotifier<OffTrailRerouteResult?>(null);
      final currentPosition = ValueNotifier<LocationMarkerPosition?>(null);
      final sosSendFailed = ValueNotifier<bool>(true);
      addTearDown(() {
        liveActionBusy.dispose();
        myActiveSos.dispose();
        nearbySosAlerts.dispose();
        rescueRoute.dispose();
        currentPosition.dispose();
        sosSendFailed.dispose();
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            onlineStatusProvider.overrideWith(_StubOnline.new),
            salvamontDatasetProvider.overrideWith(
              (ref) async => _malaiestiDataset,
            ),
          ],
          child: MaterialApp(
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('ro'),
            home: Scaffold(
              body: SingleChildScrollView(
                child: NavLiveSosOverlays(
                  liveActionBusyListenable: liveActionBusy,
                  myActiveSosListenable: myActiveSos,
                  nearbySosAlertsListenable: nearbySosAlerts,
                  rescueRouteListenable: rescueRoute,
                  currentPositionListenable: currentPosition,
                  fallbackHeading: () => null,
                  isRo: true,
                  onResolveMySos: (_) {},
                  onRespondComing: (_) {},
                  onCancelRespond: (_) {},
                  sosSendFailedListenable: sosSendFailed,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();

      // A failed send shows the failed card only: one coordinates block.
      expect(
        find.byKey(const ValueKey('sos-send-failed-card')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('my-active-sos-banner')), findsNothing);
      expect(find.text('45.44570, 25.45630'), findsOneWidget);
      expect(
        find.text(
          'Cea mai apropiată bază: Refugiul Salvamont Mălăiești · 0723 350 697',
        ),
        findsOneWidget,
      );
      expect(find.text('Salvamont 0725 826 668'), findsOneWidget);

      // Without the failure, the active banner shows the same data.
      sosSendFailed.value = false;
      await tester.pump();
      expect(
        find.byKey(const ValueKey('my-active-sos-banner')),
        findsOneWidget,
      );
      expect(find.text('45.44570, 25.45630'), findsOneWidget);
      expect(find.text('Salvamont 0725 826 668'), findsOneWidget);
    },
  );

  group('failed send with an active SOS keeps cancel reachable', () {
    testWidgets('MySosOverlay failed card offers the banner cancel', (
      tester,
    ) async {
      final stub = await _pumpOverlay(
        tester,
        MySosState(failed: true, active: _activeAlert()),
        size: const Size(360, 640),
      );
      expect(find.byKey(const ValueKey('my-active-sos-banner')), findsNothing);
      final cancel = find.descendant(
        of: find.byKey(const ValueKey('sos-send-failed-card')),
        matching: find.byKey(const ValueKey('sos-resolve-mine-btn')),
      );
      expect(cancel, findsOneWidget);
      // First visible row area: above the phone buttons.
      expect(
        tester.getRect(cancel).bottom,
        lessThanOrEqualTo(
          tester
              .getRect(find.byKey(const ValueKey('sos-failed-call-112-btn')))
              .top,
        ),
      );
      await tester.tap(cancel);
      await tester.pump();
      expect(stub.cancels, 1);
    });

    testWidgets('NavLiveSosOverlays failed card offers the banner cancel', (
      tester,
    ) async {
      final busy = ValueNotifier<bool>(false);
      final mine = ValueNotifier<SosAlertModel?>(_activeAlert());
      final nearby = ValueNotifier<List<SosAlertModel>>(const []);
      final route = ValueNotifier<OffTrailRerouteResult?>(null);
      final pos = ValueNotifier<LocationMarkerPosition?>(null);
      final failed = ValueNotifier<bool>(true);
      addTearDown(() {
        busy.dispose();
        mine.dispose();
        nearby.dispose();
        route.dispose();
        pos.dispose();
        failed.dispose();
      });
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final resolved = <SosAlertModel>[];
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            onlineStatusProvider.overrideWith(_StubOnline.new),
            salvamontDatasetProvider.overrideWith(
              (ref) async => _malaiestiDataset,
            ),
          ],
          child: MaterialApp(
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('ro'),
            home: Scaffold(
              body: Column(
                children: [
                  NavLiveSosOverlays(
                    liveActionBusyListenable: busy,
                    myActiveSosListenable: mine,
                    nearbySosAlertsListenable: nearby,
                    rescueRouteListenable: route,
                    currentPositionListenable: pos,
                    fallbackHeading: () => null,
                    isRo: true,
                    onResolveMySos: resolved.add,
                    onRespondComing: (_) {},
                    onCancelRespond: (_) {},
                    sosSendFailedListenable: failed,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(find.byKey(const ValueKey('my-active-sos-banner')), findsNothing);
      final cancel = find.descendant(
        of: find.byKey(const ValueKey('sos-send-failed-card')),
        matching: find.byKey(const ValueKey('sos-resolve-mine-btn')),
      );
      expect(cancel, findsOneWidget);
      await tester.tap(cancel);
      await tester.pump();
      expect(resolved, hasLength(1));
      expect(resolved.single.clientSosId, '0123456789abcdef');
    });

    testWidgets('failed card without an active SOS has no cancel', (
      tester,
    ) async {
      await _pumpOverlay(tester, const MySosState(failed: true));
      expect(
        find.byKey(const ValueKey('sos-resolve-mine-btn')),
        findsNothing,
      );
    });
  });

  group('SOS phone button label colours (light theme)', () {
    double contrast(Color a, Color b) {
      final la = a.computeLuminance();
      final lb = b.computeLuminance();
      final hi = la > lb ? la : lb;
      final lo = la > lb ? lb : la;
      return (hi + 0.05) / (lo + 0.05);
    }

    Color labelColor(WidgetTester tester, Finder f) {
      final p = tester.renderObject<RenderParagraph>(f);
      return p.text.style!.color!;
    }

    testWidgets('Salvamont label is readable on the red card, like 112', (
      tester,
    ) async {
      await _pumpOverlay(
        tester,
        MySosState(failed: true, active: _activeAlert()),
        size: const Size(360, 640),
      );
      const bg = Color(0xFF991B1B);
      final salv = find.descendant(
        of: find.byKey(const ValueKey('sos-failed-call-salvamont-btn')),
        matching: find.text('Salvamont 0725 826 668'),
      );
      expect(contrast(labelColor(tester, salv), bg), greaterThanOrEqualTo(4.5));
    });

    testWidgets('active row: Salvamont label colour equals the 112 label', (
      tester,
    ) async {
      await _pumpOverlay(
        tester,
        MySosState(active: _activeAlert()),
        size: const Size(360, 800),
      );
      final salv = find.descendant(
        of: find.byKey(const ValueKey('sos-active-salvamont-btn')),
        matching: find.text('Salvamont 0725 826 668'),
      );
      final b112 = find.descendant(
        of: find.byKey(const ValueKey('sos-active-112-btn')),
        matching: find.text('112'),
      );
      expect(salv, findsOneWidget);
      expect(
        labelColor(tester, salv),
        equals(labelColor(tester, b112)),
      );
    });
  });

  group('W1 - small phones', () {
    Future<void> pumpBox(
      WidgetTester tester,
      Widget child, {
      required double width,
      required double height,
      Size view = const Size(420, 900),
      List<Override> overrides = const [],
    }) async {
      tester.view.physicalSize = view;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            onlineStatusProvider.overrideWith(_StubOnline.new),
            localeProvider.overrideWithValue(const Locale('ro')),
            salvamontDatasetProvider.overrideWith(
              (ref) async => _malaiestiDataset,
            ),
            ...overrides,
          ],
          child: MaterialApp(
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('ro'),
            home: Scaffold(
              body: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(width: width, height: height, child: child),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
    }

    /// The font size the user really sees: the declared size times the scale
    /// of any FittedBox above the text.
    double effectiveFontSize(WidgetTester tester, Finder textFinder) {
      final rich = find.descendant(
        of: textFinder.first,
        matching: find.byType(RichText),
      );
      final ro = tester.renderObject<RenderParagraph>(rich.first);
      final declared = ro.text.style?.fontSize ?? 14.0;
      // A FittedBox above the text shrinks it by the ratio of its own size
      // to the size the text lays out at.
      final boxes = find.ancestor(
        of: textFinder.first,
        matching: find.byType(FittedBox),
      );
      var scale = 1.0;
      if (boxes.evaluate().isNotEmpty) {
        final box = tester.getSize(boxes.first);
        final text = tester.getSize(textFinder.first);
        scale = (box.width / text.width).clamp(0.0, 1.0);
        final h = (box.height / text.height).clamp(0.0, 1.0);
        if (h < scale) scale = h;
      }
      return declared * scale;
    }

    SosAlertModel offlineAlert() => const SosAlertModel(
      id: 'local-1',
      clientSosId: '0123456789abcdef',
      lat: 45.4457,
      lon: 25.4563,
      ele: 2507,
      isMine: true,
      viaBluetooth: true,
    );

    testWidgets(
      'banner at the 228 px Explore width keeps the Salvamont number readable '
      'and stacks the two phone buttons',
      (tester) async {
        await pumpBox(
          tester,
          MyActiveSosBanner(
            sos: _activeAlert(),
            onResolve: () {},
            dialer: (_) async {},
          ),
          width: 228,
          height: 500,
        );
        expect(tester.takeException(), isNull);
        final label = find.text('Salvamont 0725 826 668');
        expect(label, findsOneWidget);
        expect(effectiveFontSize(tester, label), greaterThanOrEqualTo(13));
        final b112 = tester.getRect(
          find.byKey(const ValueKey('sos-active-112-btn')),
        );
        final bSalv = tester.getRect(
          find.byKey(const ValueKey('sos-active-salvamont-btn')),
        );
        expect(b112.bottom, lessThanOrEqualTo(bSalv.top + 0.5));
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('sos-active-salvamont-btn')),
            matching: find.text('Salvamont 0725 826 668'),
          ),
          findsOneWidget,
        );
        expect(tester.getRect(label).right, lessThanOrEqualTo(bSalv.right));
      },
    );

    testWidgets('failed card at 328 px keeps the Salvamont number readable', (
      tester,
    ) async {
      await pumpBox(
        tester,
        const SosSendFailedCard(lat: 45.4457, lon: 25.4563, ele: 2507),
        width: 328,
        height: 600,
      );
      expect(tester.takeException(), isNull);
      final label = find.descendant(
        of: find.byKey(const ValueKey('sos-failed-call-salvamont-btn')),
        matching: find.text('Salvamont 0725 826 668'),
      );
      expect(label, findsOneWidget);
      expect(effectiveFontSize(tester, label), greaterThanOrEqualTo(13));
    });

    testWidgets(
      'failed send with an active SOS shows one coordinates block (overlay)',
      (tester) async {
        await pumpBox(
          tester,
          MySosOverlay(dialer: (_) async {}),
          width: 360,
          height: 800,
          overrides: [
            mySosProvider.overrideWith(
              () => _StubSos(MySosState(failed: true, active: _activeAlert())),
            ),
          ],
        );
        expect(
          find.byKey(const ValueKey('sos-active-copy-coords')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('sos-send-failed-card')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('my-active-sos-banner')),
          findsNothing,
        );
      },
    );

    testWidgets(
      'offline banner in 60 percent of a 640 dp screen keeps the cancel '
      'button in view',
      (tester) async {
        await pumpBox(
          tester,
          MyActiveSosBanner(
            sos: offlineAlert(),
            onResolve: () {},
            isOnline: false,
            dialer: (_) async {},
          ),
          width: 360,
          height: 380,
        );
        expect(tester.takeException(), isNull);
        final cancel = tester.getRect(
          find.byKey(const ValueKey('sos-resolve-mine-btn')),
        );
        expect(cancel.bottom, lessThanOrEqualTo(380));
        expect(cancel.top, greaterThanOrEqualTo(0));
      },
    );

    testWidgets(
      'NavLiveSosOverlays mounted as in navigation caps its height and does '
      'not overflow',
      (tester) async {
        final busy = ValueNotifier<bool>(false);
        final mine = ValueNotifier<SosAlertModel?>(offlineAlert());
        final nearby = ValueNotifier<List<SosAlertModel>>(const []);
        final route = ValueNotifier<OffTrailRerouteResult?>(null);
        final pos = ValueNotifier<LocationMarkerPosition?>(null);
        final failed = ValueNotifier<bool>(true);
        addTearDown(() {
          busy.dispose();
          mine.dispose();
          nearby.dispose();
          route.dispose();
          pos.dispose();
          failed.dispose();
        });
        tester.view.physicalSize = const Size(360, 640);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              onlineStatusProvider.overrideWith(() => _StubOffline()),
              salvamontDatasetProvider.overrideWith(
                (ref) async => _malaiestiDataset,
              ),
            ],
            child: MaterialApp(
              localizationsDelegates: const [
                AppLocalizations.delegate,
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
              locale: const Locale('ro'),
              home: Scaffold(
                body: SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        NavLiveSosOverlays(
                          liveActionBusyListenable: busy,
                          myActiveSosListenable: mine,
                          nearbySosAlertsListenable: nearby,
                          rescueRouteListenable: route,
                          currentPositionListenable: pos,
                          fallbackHeading: () => null,
                          isRo: true,
                          onResolveMySos: (_) {},
                          onRespondComing: (_) {},
                          onCancelRespond: (_) {},
                          sosSendFailedListenable: failed,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump();
        expect(tester.takeException(), isNull);
        // Failed: only the failed card, one coordinates block.
        expect(
          find.byKey(const ValueKey('sos-active-copy-coords')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('my-active-sos-banner')),
          findsNothing,
        );

        failed.value = false;
        await tester.pump();
        await tester.pump();
        expect(tester.takeException(), isNull);
        final rect = tester.getRect(find.byType(NavLiveSosOverlays));
        expect(rect.height, lessThanOrEqualTo(640 * 0.6 + 0.5));
        expect(
          find.byKey(const ValueKey('sos-resolve-mine-btn')),
          findsOneWidget,
        );
        expect(
          tester
              .getRect(find.byKey(const ValueKey('sos-resolve-mine-btn')))
              .bottom,
          lessThanOrEqualTo(rect.bottom + 0.5),
        );
      },
    );

    testWidgets(
      'copy puts the same text on the clipboard as the form, with landmark '
      'and accuracy',
      (tester) async {
        final index = EmergencySpatialIndex.fromJson({
          'towers': <dynamic>[],
          'peaks': [
            [4543000, 2545000, 2505, 0, 'Vârful Omu'],
          ],
        });
        await pumpBox(
          tester,
          SosActiveCoordsBlock(
            lat: 45.4457,
            lon: 25.4563,
            ele: 2507,
            accuracyM: 12,
            spatialIndex: index,
          ),
          width: 360,
          height: 300,
        );
        await tester.tap(find.byKey(const ValueKey('sos-active-copy-coords')));
        await tester.pump();
        final lm = index.findNearestLandmark(45.4457, 25.4563)!;
        final expected = formatRescueCoordinates(
          lat: 45.4457,
          lon: 25.4563,
          elevationM: 2507,
          accuracyM: 12,
          landmark: (name: lm.name, lat: lm.lat, lon: lm.lon, eleM: lm.eleM),
        ).clipboardFullCardRo;
        String withoutClock(String t) =>
            t.split('\n').where((l) => !l.startsWith('Ora:')).join('\n');
        expect(clipboardText, isNotNull);
        expect(clipboardText, contains('Reper:'));
        expect(clipboardText, contains('±12 m'));
        expect(withoutClock(clipboardText!), withoutClock(expected));
      },
    );
  });
}

class _StubOffline extends OnlineStatus {
  @override
  bool build() => false;
}
