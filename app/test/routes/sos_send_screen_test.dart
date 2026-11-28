import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/emergency/salvamont_models.dart';
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/provider/account_provider.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/salvamont_provider.dart';
import 'package:hiiko/routes/sos_send_screen.dart';
import 'package:hiiko/services/account_api.dart';
import 'package:hiiko/services/sos/sos_controller.dart';
import 'package:hiiko/util/emergency/salvamont_resolver.dart';

class _StubOnline extends OnlineStatus {
  _StubOnline(this._online);
  final bool _online;
  @override
  bool build() => _online;
}

class _StubEmergencyContact extends EmergencyContactNotifier {
  _StubEmergencyContact(this._contact);
  final EmergencyContact? _contact;
  @override
  Future<EmergencyContact?> build() async => _contact;
}

class _StubSosController extends MySosController {
  _StubSosController(this._initial);
  final MySosState _initial;
  int cancels = 0;

  @override
  MySosState build() => _initial;

  @override
  Future<void> cancel() async {
    cancels++;
    state = const MySosState();
  }
}

const _malaiestiDataset = SalvamontDataset(
  version: 1,
  emergency112: '112',
  nationalDispatchPhone: '+40725826668',
  nationalDispatchLabel: '0-SALVAMONT',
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
      phoneRoleRo: 'Formația locală Bran',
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

Widget _wrap({
  required Widget child,
  bool isOnline = true,
  EmergencyContact? contact,
  MySosState sosState = const MySosState(),
  _StubSosController? sosController,
  Locale locale = const Locale('ro'),
  double textScale = 1.0,
  bool disableAnimations = false,
}) {
  final controller = sosController ?? _StubSosController(sosState);
  return ProviderScope(
    overrides: [
      onlineStatusProvider.overrideWith(() => _StubOnline(isOnline)),
      localeProvider.overrideWithValue(locale),
      salvamontDatasetProvider.overrideWith((_) async => _malaiestiDataset),
      emergencyContactProvider.overrideWith(
        () => _StubEmergencyContact(contact),
      ),
      mySosProvider.overrideWith(() => controller),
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
      builder: (context, inner) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(textScale),
          disableAnimations: disableAnimations,
        ),
        child: inner!,
      ),
      home: child,
    ),
  );
}

void main() {
  group('buildEmergencySmsUri (D3)', () {
    test('builds clean sms URI with encoded body and cleaned phone', () {
      final uri = buildEmergencySmsUri(
        phone: ' +40 (722) 111-222 ',
        body: 'SOS de pe munte! Locația mea: 45,45 · 25,46.',
      );
      expect(uri, isNotNull);
      expect(uri!.scheme, 'sms');
      expect(uri.path, '+40722111222');
      expect(
        uri.queryParameters['body'],
        'SOS de pe munte! Locația mea: 45,45 · 25,46.',
      );
      expect(uri.toString(), isNot(contains('+de+')));
    });

    test('returns null for null, empty, or non-digit phone', () {
      expect(buildEmergencySmsUri(phone: null, body: 'SOS'), isNull);
      expect(buildEmergencySmsUri(phone: '', body: 'SOS'), isNull);
      expect(buildEmergencySmsUri(phone: '   ', body: 'SOS'), isNull);
      expect(buildEmergencySmsUri(phone: '--- ()', body: 'SOS'), isNull);
    });
  });

  group('SosSendScreen Phase A (5 s countdown)', () {
    testWidgets(
      'counts down 5..4..3..2..1..0, fires onSend once at 0, and transitions to Phase B without popping',
      (tester) async {
        var sends = 0;
        await tester.pumpWidget(
          _wrap(
            child: SosSendScreen(
              userLat: 45.4457,
              userLon: 25.4563,
              userEle: 2507,
              onSend: () async => sends++,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Trimitem alerta SOS'), findsOneWidget);
        expect(find.text('Se trimite în 5 s'), findsOneWidget);
        expect(find.byKey(const ValueKey('sos-call-112-btn')), findsOneWidget);
        expect(
          find.byKey(const ValueKey('sos-call-salvamont-btn')),
          findsOneWidget,
        );
        expect(sends, 0);

        for (final expected in [4, 3, 2, 1]) {
          await tester.pump(const Duration(seconds: 1));
          expect(find.text('Se trimite în $expected s'), findsOneWidget);
          expect(sends, 0);
        }

        await tester.pump(const Duration(seconds: 1));
        await tester.pumpAndSettle();

        expect(sends, 1);
        expect(find.byType(SosSendScreen), findsOneWidget);
        expect(find.text('Ce se întâmplă acum'), findsOneWidget);

        // Further time passes: NEVER double-sends.
        await tester.pump(const Duration(seconds: 5));
        expect(sends, 1);
      },
    );

    testWidgets(
      'tapping Anulează (>= 54dp) cancels timer and pops with ZERO send calls',
      (tester) async {
        var sends = 0;
        await tester.pumpWidget(
          _wrap(
            child: Builder(
              builder: (context) => Scaffold(
                body: ElevatedButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      fullscreenDialog: true,
                      builder: (_) => SosSendScreen(
                        onSend: () async => sends++,
                      ),
                    ),
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();

        final cancelBtn = find.byKey(const ValueKey('sos-countdown-cancel-btn'));
        expect(cancelBtn, findsOneWidget);
        expect(tester.getSize(cancelBtn).height, greaterThanOrEqualTo(54));

        await tester.pump(const Duration(seconds: 2));
        expect(find.text('Se trimite în 3 s'), findsOneWidget);

        await tester.tap(cancelBtn);
        await tester.pumpAndSettle();

        expect(find.byType(SosSendScreen), findsNothing);
        await tester.pump(const Duration(seconds: 10));
        expect(sends, 0);
      },
    );

    testWidgets(
      'tapping Trimite acum (>= 48dp) sends immediately once and never double-sends on timer',
      (tester) async {
        var sends = 0;
        await tester.pumpWidget(
          _wrap(
            child: SosSendScreen(
              userLat: 45.4457,
              userLon: 25.4563,
              onSend: () async => sends++,
            ),
          ),
        );
        await tester.pumpAndSettle();

        final sendNowBtn = find.byKey(
          const ValueKey('sos-countdown-send-now-btn'),
        );
        expect(sendNowBtn, findsOneWidget);
        expect(tester.getSize(sendNowBtn).height, greaterThanOrEqualTo(48));

        await tester.tap(sendNowBtn);
        await tester.pumpAndSettle();

        expect(sends, 1);
        expect(find.text('Ce se întâmplă acum'), findsOneWidget);

        await tester.pump(const Duration(seconds: 6));
        expect(sends, 1);
      },
    );

    testWidgets(
      'respects disableAnimations: runs 5s countdown with static ring and no TweenAnimationBuilder',
      (tester) async {
        var sends = 0;
        await tester.pumpWidget(
          _wrap(
            disableAnimations: true,
            child: SosSendScreen(onSend: () async => sends++),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.descendant(
            of: find.byType(SosSendScreen),
            matching: find.byType(TweenAnimationBuilder<double>),
          ),
          findsNothing,
        );
        expect(find.byType(CircularProgressIndicator), findsOneWidget);

        for (var i = 0; i < 5; i++) {
          await tester.pump(const Duration(seconds: 1));
        }
        await tester.pumpAndSettle();
        expect(sends, 1);
      },
    );

    testWidgets('direct 112 and Salvamont buttons work during countdown', (
      tester,
    ) async {
      final dialed = <String>[];
      await tester.pumpWidget(
        _wrap(
          child: SosSendScreen(
            dialer: (n) async {
              dialed.add(n);
              return true;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('sos-call-112-btn')));
      await tester.tap(find.byKey(const ValueKey('sos-call-salvamont-btn')));
      await tester.pump();

      expect(dialed, ['112', '+40725826668']);
    });
  });

  group('SosSendScreen Phase B (D1 honest status, D3 manual SMS, Ajutorul vine)', () {
    testWidgets(
      'D1 honest copy, live server/BLE status, mandatory BLE caveat, and zero emoji',
      (tester) async {
        final peers = ValueNotifier<int>(0);
        addTearDown(peers.dispose);

        await tester.pumpWidget(
          _wrap(
            isOnline: false,
            sosState: const MySosState(
              active: SosAlertModel(
                id: 'local-0123456789abcdef',
                clientSosId: '0123456789abcdef',
                lat: 45.4457,
                lon: 25.4563,
                ele: 2507,
                isMine: true,
                viaBluetooth: true,
              ),
            ),
            child: SosSendScreen(
              initialPhase: SosSendPhase.active,
              userLat: 45.4457,
              userLon: 25.4563,
              userEle: 2507,
              nearbyPeerCount: peers,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Honest offline waiting + BLE zero + mandatory Salvamont caveat.
        expect(
          find.text('Fără semnal — se trimite automat când revine'),
          findsOneWidget,
        );
        expect(
          find.text('Căutăm telefoane hiiko prin Bluetooth în jur'),
          findsOneWidget,
        );
        expect(
          find.text(
            'Ajunge la Salvamont doar dacă un telefon din apropiere are semnal.',
          ),
          findsOneWidget,
        );

        // D1 forbidden claims MUST NEVER appear.
        expect(find.textContaining('Am trimis locația la 112'), findsNothing);
        expect(
          find.textContaining('Am trimis locația la Salvamont'),
          findsNothing,
        );
        expect(find.textContaining('Mama a primit mesaj'), findsNothing);

        // Zero emoji in SOS UI widgets.
        for (final emoji in const ['📡', '🔋', '🆘', '✓', '⚠️']) {
          expect(find.textContaining(emoji), findsNothing);
        }

        // BLE peer count updates live.
        peers.value = 3;
        await tester.pump();
        expect(
          find.text('Drumeții din jur anunțați prin Bluetooth (3 detectați)'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'D3 manual SMS button opens sms: URI with coordinates for emergency contact',
      (tester) async {
        final launchedUris = <Uri>[];
        await tester.pumpWidget(
          _wrap(
            isOnline: true,
            contact: const EmergencyContact(
              name: 'Mama',
              phone: '+40 722 111 222',
              relation: 'Mamă',
            ),
            sosState: const MySosState(
              active: SosAlertModel(
                id: 'srv-1',
                clientSosId: '0123456789abcdef',
                lat: 45.4457,
                lon: 25.4563,
                ele: 2507,
                isMine: true,
                viaBluetooth: true,
              ),
            ),
            child: SosSendScreen(
              initialPhase: SosSendPhase.active,
              userLat: 45.4457,
              userLon: 25.4563,
              userEle: 2507,
              trailName: 'Valea Cerbului',
              smsLauncher: (uri) async {
                launchedUris.add(uri);
                return true;
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.text('Alertă trimisă grupului și drumeților activi din zonă'),
          findsOneWidget,
        );

        final smsBtn = find.byKey(const ValueKey('sos-send-sms-btn'));
        expect(smsBtn, findsOneWidget);
        expect(find.text('Trimite SMS lui Mama'), findsOneWidget);
        expect(tester.getSize(smsBtn).height, greaterThanOrEqualTo(48));

        await tester.ensureVisible(smsBtn);
        await tester.tap(smsBtn);
        await tester.pump();

        expect(launchedUris, hasLength(1));
        expect(launchedUris.single.scheme, 'sms');
        expect(launchedUris.single.path, '+40722111222');
        expect(
          launchedUris.single.queryParameters['body'],
          contains('45.44570, 25.45630'),
        );
        expect(
          launchedUris.single.queryParameters['body'],
          contains('Valea Cerbului'),
        );
      },
    );

    testWidgets('D3 hides SMS button when no emergency phone is configured', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          contact: null,
          child: const SosSendScreen(initialPhase: SosSendPhase.active),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('sos-send-sms-btn')), findsNothing);
    });

    testWidgets(
      'Ajutorul vine shows responder ETA (via estimateEtaToMeMinutes) and nearest Salvamont without inventing Salvamont ETA',
      (tester) async {
        final now = DateTime.utc(2026, 11, 26, 12, 0, 0);
        final salvamontRes = resolveNearestSalvamont(
          _malaiestiDataset,
          45.4457,
          25.4563,
          userEle: 2507,
          localeCode: 'ro',
        );
        await tester.pumpWidget(
          _wrap(
            sosState: const MySosState(
              active: SosAlertModel(
                id: 'srv-1',
                clientSosId: '0123456789abcdef',
                lat: 45.4457,
                lon: 25.4563,
                ele: 2507,
                responderCount: 2,
                isMine: true,
              ),
            ),
            child: SosSendScreen(
              initialPhase: SosSendPhase.active,
              userLat: 45.4457,
              userLon: 25.4563,
              userEle: 2507,
              salvamontResolution: salvamontRes,
              responderLat: 45.4547, // ~1 km away -> ~15 min at 4 km/h
              responderLon: 25.4563,
              responderPositionUpdatedAt: now.subtract(
                const Duration(seconds: 30),
              ),
              clock: () => now,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Ajutorul vine'), findsOneWidget);
        expect(find.textContaining('~15 min'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('sos-salvamont-nearest-card')),
          findsOneWidget,
        );
        expect(
          find.textContaining('Refugiul Salvamont Mălăiești'),
          findsWidgets,
        );
      },
    );

    testWidgets('Anulează SOS calls controller.cancel and pops', (
      tester,
    ) async {
      final controller = _StubSosController(
        const MySosState(
          active: SosAlertModel(
            id: 'srv-1',
            clientSosId: '0123456789abcdef',
            lat: 45.4457,
            lon: 25.4563,
            isMine: true,
          ),
        ),
      );
      await tester.pumpWidget(
        _wrap(
          sosController: controller,
          child: Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    fullscreenDialog: true,
                    builder: (_) => const SosSendScreen(
                      initialPhase: SosSendPhase.active,
                    ),
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      final resolveBtn = find.byKey(const ValueKey('sos-resolve-mine-btn'));
      expect(resolveBtn, findsOneWidget);
      await tester.ensureVisible(resolveBtn);
      await tester.tap(resolveBtn);
      await tester.pumpAndSettle();

      expect(controller.cancels, 1);
      expect(find.byType(SosSendScreen), findsNothing);
    });
  });

  group('SosSendScreen overflow matrix (320x568@1.3x, 375x667, 430x932)', () {
    for (final entry in const [
      (Size(320, 568), 1.3),
      (Size(375, 667), 1.0),
      (Size(430, 932), 1.0),
    ]) {
      for (final phase in SosSendPhase.values) {
        testWidgets(
          'zero overflow in ${phase.name} at ${entry.$1.width.toInt()}x${entry.$1.height.toInt()} @ ${entry.$2}x',
          (tester) async {
            tester.view.physicalSize = entry.$1;
            tester.view.devicePixelRatio = 1.0;
            addTearDown(tester.view.reset);

            final salvamontRes = resolveNearestSalvamont(
              _malaiestiDataset,
              45.4457,
              25.4563,
              userEle: 2507,
              localeCode: 'ro',
            );

            await tester.pumpWidget(
              _wrap(
                textScale: entry.$2,
                contact: const EmergencyContact(
                  name: 'Maria Ionescu',
                  phone: '+40722111222',
                  relation: 'Soție',
                ),
                sosState: const MySosState(
                  active: SosAlertModel(
                    id: 'srv-1',
                    clientSosId: '0123456789abcdef',
                    lat: 45.4457,
                    lon: 25.4563,
                    ele: 2507,
                    responderCount: 1,
                    nearestEtaSec: 900,
                    isMine: true,
                    viaBluetooth: true,
                  ),
                ),
                child: SosSendScreen(
                  initialPhase: phase,
                  userLat: 45.4457,
                  userLon: 25.4563,
                  userEle: 2507,
                  isApproximateLocation: true,
                  approximateText: 'Poziție veche, de acum 15 min',
                  salvamontResolution: salvamontRes,
                ),
              ),
            );
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);
          },
        );
      }
    }
  });
}
