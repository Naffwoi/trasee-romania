import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/navigation/peak_finder_sheet.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/provider/compass_heading_stream_provider.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/theme/theme.dart';
import 'package:hiiko/util/navigation/peak_finder_engine.dart';
import 'package:hiiko/util/navigation/smart_outdoor_prefs_store.dart';

class _FakeOutdoorPrefsStore extends SmartOutdoorPrefsStore {
  _FakeOutdoorPrefsStore([this.stored = const SmartOutdoorPrefs()]);

  SmartOutdoorPrefs stored;

  @override
  Future<SmartOutdoorPrefs> load() async => stored;

  @override
  Future<void> save(SmartOutdoorPrefs prefs) async {
    stored = prefs;
  }

  @override
  Future<SmartOutdoorPrefs> update(
    SmartOutdoorPrefs Function(SmartOutdoorPrefs current) transform,
  ) async {
    final next = transform(stored);
    await save(next);
    return next;
  }
}

const _north = PeakEntryModel(
  id: 1,
  name: 'Vf. Nord',
  lat: 45.49,
  lon: 25.50,
  ele: 1800,
  prominenceM: 400,
  kind: 'peak',
);
const _east = PeakEntryModel(
  id: 2,
  name: 'Vf. Est',
  lat: 45.40,
  lon: 25.628,
  ele: 1800,
  prominenceM: 400,
  kind: 'peak',
);
const _later = PeakEntryModel(
  id: 3,
  name: 'Vf. Nou',
  lat: 45.47,
  lon: 25.51,
  ele: 1900,
  prominenceM: 300,
  kind: 'peak',
);

HorizonPanorama _pano(List<PeakEntryModel> peaks) => computeHorizonPanorama(
  sample: (_, _) => 1000.0,
  peaks: peaks,
  lat: 45.40,
  lon: 25.50,
);

void main() {
  late StreamController<CompassHeadingReading?> compass;
  late ValueNotifier<HorizonPanorama> panorama;
  late List<PeakEntryModel> selected;

  setUp(() {
    compass = StreamController<CompassHeadingReading?>.broadcast(sync: true);
    panorama = ValueNotifier(_pano(const [_north, _east]));
    selected = <PeakEntryModel>[];
  });
  tearDown(() => compass.close());

  final navigatorKey = GlobalKey<NavigatorState>();

  Future<void> pumpSheet(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [liveCompassProvider.overrideWithValue(compass.stream)],
        child: MaterialApp(
          locale: const Locale('ro'),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          navigatorKey: navigatorKey,
          home: const Scaffold(body: Text('base')),
        ),
      ),
    );
    // The sheet pops itself on tap, so it must not be the only route.
    unawaited(
      navigatorKey.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => Scaffold(
            body: PeakFinderSheet(
              panorama: panorama,
              finder: OfflinePeakFinder.fromPeaks(const [
                _north,
                _east,
                _later,
              ]),
              onSelectPeak: selected.add,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('localized title; turns with the compass; 60° view', (
    tester,
  ) async {
    await pumpSheet(tester);
    compass.add(const CompassHeadingReading(heading: 0, accuracy: 10));
    await tester.pump();
    expect(find.text('Ce vârf văd în față?'), findsOneWidget);
    expect(find.text('Vf. Nord'), findsOneWidget);
    expect(find.text('Vf. Est'), findsNothing, reason: '90° is outside ±30°');
    expect(find.text('Pe hartă'), findsWidgets);
    expect(find.byKey(const ValueKey('peak-finder-calibrate-hint')), findsNothing);

    compass.add(const CompassHeadingReading(heading: 90, accuracy: 10));
    await tester.pump();
    expect(find.text('Vf. Est'), findsOneWidget);
    expect(find.text('Vf. Nord'), findsNothing);
  });

  testWidgets('bad accuracy shows the hint and freezes the list', (
    tester,
  ) async {
    await pumpSheet(tester);
    compass.add(const CompassHeadingReading(heading: 0, accuracy: 10));
    await tester.pump();
    compass.add(const CompassHeadingReading(heading: 90, accuracy: 40));
    await tester.pump();
    expect(
      find.byKey(const ValueKey('peak-finder-calibrate-hint')),
      findsOneWidget,
    );
    expect(
      find.text('Calibrează busola: mișcă telefonul în formă de 8'),
      findsOneWidget,
    );
    expect(find.text('Vf. Nord'), findsOneWidget, reason: 'list frozen');
    expect(find.text('Vf. Est'), findsNothing);

    compass.add(const CompassHeadingReading(heading: 90, accuracy: null));
    await tester.pump();
    expect(
      find.byKey(const ValueKey('peak-finder-calibrate-hint')),
      findsOneWidget,
    );

    compass.add(const CompassHeadingReading(heading: 90, accuracy: 12));
    await tester.pump();
    expect(
      find.byKey(const ValueKey('peak-finder-calibrate-hint')),
      findsNothing,
    );
    expect(find.text('Vf. Est'), findsOneWidget);
  });

  testWidgets('a recomputed panorama replaces the list', (tester) async {
    await pumpSheet(tester);
    compass.add(const CompassHeadingReading(heading: 0, accuracy: 10));
    await tester.pump();
    expect(find.text('Vf. Nou'), findsNothing);
    panorama.value = _pano(const [_north, _east, _later]);
    await tester.pump();
    expect(find.text('Vf. Nou'), findsOneWidget);
  });

  testWidgets('unverified peaks are labelled; tap selects once', (
    tester,
  ) async {
    panorama.value = computeHorizonPanorama(
      sample: (lat, _) => lat > 45.42 && lat < 45.46 ? null : 1000.0,
      peaks: const [_north],
      lat: 45.40,
      lon: 25.50,
    );
    await pumpSheet(tester);
    compass.add(const CompassHeadingReading(heading: 0, accuracy: 10));
    await tester.pump();
    expect(find.textContaining('neverificat'), findsOneWidget);
    await tester.tap(find.text('Vf. Nord'));
    await tester.pumpAndSettle();
    expect(selected, [_north]);
    expect(find.text('base'), findsOneWidget, reason: 'exactly one pop');
  });

  group('I3-5: PeakFinderSheet persistent calibration & panorama export', () {
    testWidgets(
      'hydrates saved offset (-12.5°), saves drag offset with badge, resets to 0° (null), uses readable error color, and exports PNG',
      (tester) async {
        final fakeStore = _FakeOutdoorPrefsStore(
          const SmartOutdoorPrefs(peakFinderCompassOffsetDeg: -12.5),
        );
        Uint8List? sharedPng;
        String? sharedCaption;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              liveCompassProvider.overrideWithValue(compass.stream),
              smartOutdoorPrefsStoreProvider.overrideWithValue(fakeStore),
            ],
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              locale: const Locale('ro'),
              localizationsDelegates: const [
                AppLocalizations.delegate,
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
              home: Scaffold(
                body: PeakFinderSheet(
                  panorama: panorama,
                  finder: OfflinePeakFinder.fromPeaks(const [_north, _east]),
                  onSelectPeak: selected.add,
                  onSharePanorama: (pngBytes, caption) async {
                    sharedPng = pngBytes;
                    sharedCaption = caption;
                  },
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 1. Heading 12.5° + saved offset (-12.5°) => centerDeg = 0° N!
        compass.add(const CompassHeadingReading(heading: 12.5, accuracy: 8));
        await tester.pump();
        expect(find.text('0° N'), findsOneWidget);

        // 2. Horizontal drag updates & persists offset, showing calibration badge.
        final canvasFinder = find.byKey(
          const ValueKey('peak-finder-panorama-boundary'),
        );
        await tester.drag(canvasFinder, const Offset(-50.0, 0.0));
        await tester.pump();

        expect(fakeStore.stored.peakFinderCompassOffsetDeg, isNotNull);
        expect(
          fakeStore.stored.peakFinderCompassOffsetDeg!,
          closeTo(2.5, 0.5),
        );
        expect(find.textContaining('Calibrare busolă salvată'), findsOneWidget);

        // Reset 0° clears offset back to 0.0 and stores null.
        await tester.tap(
          find.byKey(const ValueKey('peak-finder-reset-offset-btn')),
        );
        await tester.pumpAndSettle();
        expect(fakeStore.stored.peakFinderCompassOffsetDeg, isNull);

        // 3. Bad compass accuracy uses high-contrast HiikoTokens.sos error color.
        compass.add(const CompassHeadingReading(heading: 0, accuracy: 40));
        await tester.pump();
        final errIcon = tester.widget<Icon>(
          find.descendant(
            of: find.byKey(const ValueKey('peak-finder-calibrate-hint')),
            matching: find.byType(Icon),
          ),
        );
        expect(errIcon.color, HiikoTokens.sos);

        // 4. Export panorama captures PNG bytes and invokes share callback offline.
        await tester.runAsync(() async {
          await tester.tap(
            find.byKey(const ValueKey('peak-finder-export-btn')),
          );
          await Future<void>.delayed(const Duration(milliseconds: 50));
        });
        await tester.pump();

        expect(sharedPng, isNotNull);
        expect(sharedPng!.length, greaterThan(20));
        expect(sharedCaption, isNotNull);
        expect(sharedCaption!, contains('Vf. Nord'));
      },
    );
  });
}
