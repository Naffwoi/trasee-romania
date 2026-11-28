import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/map/center_on_location_button.dart';
import 'package:hiiko/components/map/location_marker_layer.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/provider/compass_heading_stream_provider.dart';
import 'package:hiiko/provider/foreground_position_stream_provider.dart';
import 'package:hiiko/provider/nav_session_hibernation_provider.dart';
import 'package:hiiko/services/navigation/active_navigation_host.dart';

class _SpyForegroundPositionStream extends ForegroundPositionStream {
  int acquireCalls = 0;
  int releaseCalls = 0;
  final _ctrl = StreamController<LocationMarkerPosition?>.broadcast();

  @override
  Stream<LocationMarkerPosition?> build() {
    replaying = _ctrl.stream;
    ref.onDispose(_ctrl.close);
    return _ctrl.stream;
  }

  @override
  void acquire() {
    acquireCalls++;
  }

  @override
  void release() {
    releaseCalls++;
  }
}

class _SpyCompassStream extends CompassHeadingStream {
  int acquireCalls = 0;
  int releaseCalls = 0;
  final _ctrl = StreamController<CompassHeadingReading?>.broadcast();

  @override
  Stream<CompassHeadingReading?> build() {
    replaying = _ctrl.stream;
    ref.onDispose(_ctrl.close);
    return _ctrl.stream;
  }

  @override
  void acquire() {
    acquireCalls++;
  }

  @override
  void release() {
    releaseCalls++;
  }
}

void main() {
  testWidgets(
    'LocationMarkerLayer and CenterOnLocationButton release GPS and compass when covered by pushed route or hibernated',
    (tester) async {
      final gpsSpy = _SpyForegroundPositionStream();
      final compassSpy = _SpyCompassStream();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            foregroundPositionStreamProvider.overrideWith(() => gpsSpy),
            compassHeadingStreamProvider.overrideWith(() => compassSpy),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Builder(
              builder: (context) => Scaffold(
                body: Column(
                  children: [
                    const LocationMarkerLayer(),
                    CenterOnLocationButton(onPressed: (_) {}),
                    ElevatedButton(
                      onPressed: () {
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => const Scaffold(
                              body: Text('Top Navigation Route'),
                            ),
                          ),
                        );
                      },
                      child: const Text('Push Route'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(gpsSpy.acquireCalls, 1);
      expect(compassSpy.acquireCalls, 1);
      expect(gpsSpy.releaseCalls, 0);

      // Push an opaque route on top -> TickerMode becomes false on home route.
      await tester.tap(find.text('Push Route'));
      await tester.pumpAndSettle();

      expect(gpsSpy.releaseCalls, 1);
      expect(compassSpy.releaseCalls, 1);

      // Pop back -> sensors re-acquire cleanly.
      Navigator.of(tester.element(find.text('Top Navigation Route'))).pop();
      await tester.pumpAndSettle();

      expect(gpsSpy.acquireCalls, 2);
      expect(compassSpy.acquireCalls, 2);
    },
  );

  test('navSessionActive / navScreenVisible follow the host state', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final host = container.read(activeNavigationHostProvider.notifier);
    const session = ActiveNavSession(
      trailId: 't1',
      trailName: 'T',
      isRecordingOnly: false,
    );

    expect(container.read(navSessionActiveProvider), isFalse);
    expect(container.read(navScreenVisibleProvider), isFalse);

    host.start(session, (_) => const SizedBox());
    expect(container.read(navSessionActiveProvider), isTrue);
    expect(container.read(navScreenVisibleProvider), isTrue);

    host.minimise(openMainMap: false);
    expect(container.read(navSessionActiveProvider), isTrue);
    expect(container.read(navScreenVisibleProvider), isFalse);

    host.show();
    expect(container.read(navScreenVisibleProvider), isTrue);

    host.end();
    expect(container.read(navSessionActiveProvider), isFalse);
    expect(container.read(navScreenVisibleProvider), isFalse);
  });

  testWidgets(
    'map sensors are released while the hike is visible and come back when it is minimised',
    (tester) async {
      final gpsSpy = _SpyForegroundPositionStream();
      final compassSpy = _SpyCompassStream();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            foregroundPositionStreamProvider.overrideWith(() => gpsSpy),
            compassHeadingStreamProvider.overrideWith(() => compassSpy),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const Scaffold(body: LocationMarkerLayer()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(gpsSpy.acquireCalls, 1);

      final container = ProviderScope.containerOf(
        tester.element(find.byType(LocationMarkerLayer)),
      );
      final host = container.read(activeNavigationHostProvider.notifier);
      host.start(
        const ActiveNavSession(
          trailId: 't1',
          trailName: 'T',
          isRecordingOnly: false,
        ),
        (_) => const SizedBox(),
      );
      await tester.pumpAndSettle();
      expect(gpsSpy.releaseCalls, 1);
      expect(compassSpy.releaseCalls, 1);

      host.minimise(openMainMap: false);
      await tester.pumpAndSettle();
      expect(gpsSpy.acquireCalls, 2);
      expect(compassSpy.acquireCalls, 2);
    },
  );
}
