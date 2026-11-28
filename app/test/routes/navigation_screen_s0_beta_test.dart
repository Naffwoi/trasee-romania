import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/provider/toast_provider.dart';
import 'package:hiiko/routes/navigation_screen.dart';
import 'package:hiiko/services/sos/sos_location.dart';

void main() {
  group('S0-15 waiting-for-position feedback', () {
    test('buildWaitingForPositionToast carries localized RO/EN waiting text', () {
      final ro = lookupAppLocalizations(const Locale('ro'));
      final en = lookupAppLocalizations(const Locale('en'));

      final roToast = buildWaitingForPositionToast(ro.nav_waiting_for_position);
      expect(roToast.type, ToastType.info);
      expect(roToast.text, 'Așteptăm poziția…');

      final enToast = buildWaitingForPositionToast(en.nav_waiting_for_position);
      expect(enToast.type, ToastType.info);
      expect(enToast.text, 'Waiting for position…');
    });
  });

  group('S0-17 NavEnvHazardBanner', () {
    testWidgets(
      'renders wildfire and forest_disturbance banners, falls back to ARB label when title empty, and dismisses',
      (tester) async {
        final notifier = ValueNotifier<List<TrailEnvHazardModel>>(
          const <TrailEnvHazardModel>[],
        );
        addTearDown(notifier.dispose);
        final dismissed = <String>[];

        await tester.pumpWidget(
          MaterialApp(
            locale: const Locale('ro'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: NavEnvHazardBanner(
                envHazardsListenable: notifier,
                onDismiss: (id) {
                  dismissed.add(id);
                  notifier.value = notifier.value
                      .where((h) => h.id != id)
                      .toList(growable: false);
                },
              ),
            ),
          ),
        );

        expect(find.byType(Material), findsOneWidget); // only Scaffold

        // Live wildfire (with explicit title) + forest disturbance (empty title -> ARB fallback).
        notifier.value = const <TrailEnvHazardModel>[
          TrailEnvHazardModel(
            id: 'hz-fire-1',
            hazardType: 'wildfire',
            severity: 'danger',
            title: 'Incendiu activ lângă traseu',
          ),
          TrailEnvHazardModel(
            id: 'hz-dist-2',
            hazardType: 'forest_disturbance',
            severity: 'warning',
            title: '',
          ),
        ];
        await tester.pump();

        expect(find.byKey(const ValueKey('nav-env-hazard-hz-fire-1')), findsOneWidget);
        expect(find.text('Incendiu activ lângă traseu'), findsOneWidget);
        expect(find.byKey(const ValueKey('nav-env-hazard-hz-dist-2')), findsOneWidget);
        expect(find.text('Doborâturi / perturbare forestieră'), findsOneWidget);

        await tester.tap(
          find.byKey(const ValueKey('nav-env-hazard-dismiss-hz-fire-1')),
        );
        await tester.pump();

        expect(dismissed, <String>['hz-fire-1']);
        expect(find.byKey(const ValueKey('nav-env-hazard-hz-fire-1')), findsNothing);
        expect(find.byKey(const ValueKey('nav-env-hazard-hz-dist-2')), findsOneWidget);
      },
    );
  });

  group('S0-2 buildNavSosSendRequest (no-position & stale-age handling)', () {
    test('builds a locationless SosSendRequest when sendChoice is null', () {
      final req = buildNavSosSendRequest(
        reason: SosReason.lost,
        message: 'Fără GPS în vale',
        requesterName: 'Ana',
        sendChoice: null,
        lastKnownAltitudeM: 1350.0,
        resolvedEle: null,
        trailId: 'trail-1',
        isStationary: true,
      );
      expect(req.hasLocation, isFalse);
      expect(req.lat, isNull);
      expect(req.lon, isNull);
      expect(req.ele, 1350.0);
      expect(req.locationAgeSec, isNull);
      expect(req.reason, SosReason.lost);
      expect(req.message, 'Fără GPS în vale');
      expect(req.requesterName, 'Ana');
      expect(req.trailId, 'trail-1');
      expect(req.isStationary, isTrue);
    });

    test('forwards locationAgeSec for stale fixes and omits it for fresh live fixes', () {
      const staleFix = SosFixCandidate(
        lat: 45.4,
        lon: 25.4,
        ele: 1800.0,
        isLive: false,
      );
      final staleReq = buildNavSosSendRequest(
        reason: SosReason.injury,
        message: 'Gleznă',
        requesterName: 'Mihai',
        sendChoice: const SosFixChoice(
          staleFix,
          isApproximate: true,
          isStale: true,
          age: Duration(minutes: 15),
        ),
        lastKnownAltitudeM: null,
        resolvedEle: null,
        trailId: 'trail-2',
        isStationary: false,
      );
      expect(staleReq.hasLocation, isTrue);
      expect(staleReq.lat, 45.4);
      expect(staleReq.lon, 25.4);
      expect(staleReq.ele, 1800.0);
      expect(staleReq.locationAgeSec, 900);

      const liveFix = SosFixCandidate(
        lat: 45.41,
        lon: 25.41,
        ele: 1810.0,
        isLive: true,
      );
      final liveReq = buildNavSosSendRequest(
        reason: SosReason.other,
        message: '',
        requesterName: 'Mihai',
        sendChoice: const SosFixChoice(
          liveFix,
          isApproximate: false,
          isStale: false,
          age: Duration.zero,
        ),
        lastKnownAltitudeM: 1820.0,
        resolvedEle: 1800.0,
        trailId: null,
        isStationary: false,
      );
      expect(liveReq.hasLocation, isTrue);
      expect(liveReq.ele, 1820.0);
      expect(liveReq.locationAgeSec, 0);
    });
  });
}
