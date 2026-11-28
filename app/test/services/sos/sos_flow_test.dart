import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre/maplibre.dart' as ml;
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/emergency/salvamont_models.dart';
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/foreground_position_stream_provider.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/offline_since_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/salvamont_provider.dart';
import 'package:hiiko/services/sos/sos_controller.dart';
import 'package:hiiko/services/sos/sos_flow.dart';
import 'package:hiiko/services/sos/sos_location.dart';
import 'package:hiiko/services/sos/sos_sender.dart';
import 'package:hiiko/services/trail_live_service.dart';

class _StubAuth extends Auth {
  @override
  UserEntity? build() => null;
}

class _StubOnline extends OnlineStatus {
  @override
  bool build() => true;
}

class _StubOfflineSince extends OfflineSinceNotifier {
  @override
  DateTime? build() => null;
}

class _StubForegroundPositionStream extends ForegroundPositionStream {
  @override
  Stream<LocationMarkerPosition?> build() {
    replaying = const Stream<LocationMarkerPosition?>.empty();
    return replaying;
  }

  @override
  void acquire() {}

  @override
  void release() {}
}

/// Records what the screen flow hands to the one SOS pipeline. The pipeline
/// itself (BLE + server with `location: null`) is covered by sos_sender_test.
class _RecordingSosController extends MySosController {
  final List<SosSendRequest> sent = <SosSendRequest>[];

  @override
  MySosState build() => const MySosState();

  @override
  Future<SosSendResult> send(SosSendRequest request) async {
    sent.add(request);
    return const SosSendResult(
      outcome: SosSendOutcome.synced,
      sos: SosAlertModel(id: 'srv-1', lat: 0, lon: 0, isMine: true),
      clientSosId: '0123456789abcdef',
    );
  }

  @override
  void reportFailure() => fail('a locationless SOS must still be sent');
}

const _emptySalvamont = SalvamontDataset(
  version: 1,
  emergency112: '112',
  nationalDispatchPhone: '+40725826668',
  nationalDispatchLabel: '0-SALVAMONT',
  services: {},
  points: [],
);

Future<_RecordingSosController> _pumpFlow(
  WidgetTester tester, {
  ml.Geographic? seedPosition,
  double seedAccuracy = 0,
  DateTime? seedAt,
}) async {
  final controller = _RecordingSosController();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        authProvider.overrideWith(_StubAuth.new),
        onlineStatusProvider.overrideWith(_StubOnline.new),
        offlineSinceProvider.overrideWith(_StubOfflineSince.new),
        localeProvider.overrideWithValue(const Locale('ro')),
        salvamontDatasetProvider.overrideWith((_) async => _emptySalvamont),
        foregroundPositionStreamProvider.overrideWith(
          _StubForegroundPositionStream.new,
        ),
        trailLiveServiceProvider.overrideWithValue(null),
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
        locale: const Locale('ro'),
        home: Scaffold(
          body: Consumer(
            builder: (context, ref, _) => ElevatedButton(
              key: const ValueKey('open-sos-btn'),
              onPressed: () => startSosFromScreen(
                context,
                ref,
                trailId: 'trail-1',
                seedPosition: seedPosition,
                seedAccuracy: seedAccuracy,
                seedAt: seedAt,
              ),
              child: const Text('SOS'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('open-sos-btn')));
  await tester.pumpAndSettle();
  return controller;
}

Future<void> _submit(WidgetTester tester) async {
  final submit = find.byKey(const ValueKey('sos-countdown-send-now-btn'));
  await tester.ensureVisible(submit);
  expect(tester.widget<ButtonStyleButton>(submit).onPressed, isNotNull);
  await tester.tap(submit);
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'S0-1: a stale seed (> 60 s) is flagged in the dialog AND in the payload',
    (tester) async {
      final controller = await _pumpFlow(
        tester,
        seedPosition: const ml.Geographic(lat: 45.4, lon: 25.4),
        seedAccuracy: 10,
        seedAt: DateTime.now().subtract(
          const Duration(minutes: 15, seconds: 5),
        ),
      );

      expect(
        find.byKey(const ValueKey('sos-approximate-location-note')),
        findsOneWidget,
      );
      expect(find.text('Poziție veche, de acum 15 min'), findsOneWidget);

      await _submit(tester);

      final req = controller.sent.single;
      expect(req.lat, 45.4);
      expect(req.lon, 25.4);
      expect(req.trailId, 'trail-1');
      expect(req.message, contains('Poziție veche, de acum 15 min'));
      expect(req.locationAgeSec, inInclusiveRange(900, 960));
    },
  );

  testWidgets('S0-1: a fresh seed (< 60 s) is sent as-is, not flagged', (
    tester,
  ) async {
    final controller = await _pumpFlow(
      tester,
      seedPosition: const ml.Geographic(lat: 45.4, lon: 25.4),
      seedAccuracy: 10,
      seedAt: DateTime.now().subtract(const Duration(seconds: 10)),
    );

    expect(
      find.byKey(const ValueKey('sos-approximate-location-note')),
      findsNothing,
    );
    await _submit(tester);

    final req = controller.sent.single;
    expect(req.lat, 45.4);
    expect(req.message, isNot(contains('Poziție veche')));
    expect(req.locationAgeSec, inInclusiveRange(9, 12));
  });

  testWidgets(
    'S0-2: with no position at all the SOS is still sent (lat/lon null)',
    (tester) async {
      final controller = await _pumpFlow(tester);

      await _submit(tester);

      final req = controller.sent.single;
      expect(req.lat, isNull);
      expect(req.lon, isNull);
      expect(req.hasLocation, isFalse);
      expect(req.trailId, 'trail-1');
    },
  );

  test(
    'SosLocationSession.pickFreshest flags a stale fix > 60 s with its age',
    () async {
      final now = DateTime.utc(2026, 11, 26, 10, 0, 0);
      final session = SosLocationSession.forTesting(
        seed: const LocationMarkerPosition(
          latitude: 45.4,
          longitude: 25.4,
          accuracy: 10,
        ),
        seedAt: now.subtract(const Duration(minutes: 5)),
        lastKnown: () async => null,
      );
      final choice = session.pickFreshest(now: now)!;
      expect(choice.isApproximate, isTrue);
      expect(choice.isStale, isTrue);
      expect(choice.age, const Duration(minutes: 5));
      session.dispose();
    },
  );
}
