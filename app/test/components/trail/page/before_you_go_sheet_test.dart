import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpx/gpx.dart';
import 'package:hiiko/components/trail/page/before_you_go_sheet.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/tag.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/models/waypoint.dart';
import 'package:hiiko/provider/account_provider.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/services/account_api.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/navigation/sun_calc.dart';

class _StubEmergencyContact extends EmergencyContactNotifier {
  _StubEmergencyContact(this._contact);
  final EmergencyContact? _contact;

  @override
  Future<EmergencyContact?> build() async => _contact;
}

bool _isForbiddenYellowOrGold(Color? color) {
  if (color == null || color.a == 0) return false;
  final hsl = HSLColor.fromColor(color);
  return hsl.hue >= 35.0 && hsl.hue <= 60.0 && hsl.saturation > 0.35;
}

void _expectNoYellowChrome(WidgetTester tester) {
  for (final widget in tester.allWidgets) {
    if (widget is Icon) {
      expect(
        _isForbiddenYellowOrGold(widget.color),
        isFalse,
        reason: 'Forbidden yellow/gold icon color: ${widget.color}',
      );
    } else if (widget is Container && widget.decoration is BoxDecoration) {
      final dec = widget.decoration! as BoxDecoration;
      expect(
        _isForbiddenYellowOrGold(dec.color),
        isFalse,
        reason: 'Forbidden yellow/gold container color: ${dec.color}',
      );
    } else if (widget is Text) {
      expect(
        _isForbiddenYellowOrGold(widget.style?.color),
        isFalse,
        reason: 'Forbidden yellow/gold text color: ${widget.style?.color}',
      );
    }
  }
}

Gpx _bucegiGpx() => Gpx()
  ..trks = [
    Trk(
      trksegs: [
        Trkseg(
          trkpts: [
            Wpt(lat: 45.40, lon: 25.50, ele: 1200),
            Wpt(lat: 45.42, lon: 25.52, ele: 1950),
            Wpt(lat: 45.44, lon: 25.54, ele: 1200),
          ],
        ),
      ],
    ),
  ];

Trail _sampleTrail({
  bool withGpx = true,
  bool isWaterGorge = false,
  List<String> tags = const [],
  List<Tag>? expandTags,
  List<Waypoint>? waypoints,
  double duration = 7200, // 2h
}) => Trail(
  id: 'tr-byg-1',
  name: 'Creasta Pietrei Craiului',
  distance: 12400,
  elevationGain: 850,
  duration: duration,
  isWaterGorge: isWaterGorge,
  tags: tags,
  expand: TrailExpand(
    gpx: withGpx ? _bucegiGpx() : null,
    tags: expandTags,
    waypointsViaTrail: waypoints,
  ),
  created: DateTime.utc(2026, 1, 1),
  updated: DateTime.utc(2026, 1, 1),
);

Widget _buildHost({
  required Trail trail,
  required bool availableOffline,
  EmergencyContact? emergencyContact,
  VoidCallback? onDownloadOffline,
  Future<int?> Function()? batteryLevelLoader,
  Future<void> Function(String text)? onShareText,
  VoidCallback? onSetEmergencyContact,
  DateTime Function()? clock,
  ValueChanged<bool>? onResult,
  ThemeData? theme,
  Locale locale = const Locale('ro'),
  double textScale = 1.0,
  bool disableAnimations = false,
}) => ProviderScope(
  overrides: [
    emergencyContactProvider.overrideWith(
      () => _StubEmergencyContact(emergencyContact),
    ),
    unitProvider.overrideWithValue('metric'),
  ],
  child: MaterialApp(
    theme:
        theme ??
        ThemeData.light().copyWith(extensions: const [OutdoorTokens.light()]),
    localizationsDelegates: const [
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    supportedLocales: AppLocalizations.supportedLocales,
    locale: locale,
    builder: (context, home) => MediaQuery(
      data: MediaQuery.of(context).copyWith(
        textScaler: TextScaler.linear(textScale),
        disableAnimations: disableAnimations,
      ),
      child: home!,
    ),
    home: Scaffold(
      body: Consumer(
        builder: (context, ref, _) => Center(
          child: ElevatedButton(
            key: const ValueKey('open-sheet-btn'),
            onPressed: () async {
              final started = await showBeforeYouGoSheet(
                context: context,
                ref: ref,
                trail: trail,
                availableOffline: availableOffline,
                onDownloadOffline: onDownloadOffline,
                batteryLevelLoader: batteryLevelLoader,
                onShareText: onShareText,
                onSetEmergencyContact: onSetEmergencyContact,
                clock: clock,
              );
              onResult?.call(started);
            },
            child: const Text('Open'),
          ),
        ),
      ),
    ),
  ),
);

void main() {
  group('SharedPrefsBeforeYouGoSeenStore', () {
    test('falls back safely to in-memory set on MissingPluginException', () async {
      final store = SharedPrefsBeforeYouGoSeenStore(
        directory: () => Future.error(MissingPluginException('no plugin')),
      );

      expect(await store.hasSeen('trail-1'), isFalse);
      await store.markSeen('trail-1');
      expect(await store.hasSeen('trail-1'), isTrue);
      expect(await store.hasSeen('trail-2'), isFalse);
    });

    test('persists seen flag on disk across instances using versioned key', () async {
      final tempDir = Directory.systemTemp.createTempSync('byg_seen_test_');
      addTearDown(() {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });

      final store1 = SharedPrefsBeforeYouGoSeenStore(
        directory: () async => tempDir,
      );
      expect(await store1.hasSeen('trail-42'), isFalse);
      await store1.markSeen('trail-42');

      final store2 = SharedPrefsBeforeYouGoSeenStore(
        directory: () async => tempDir,
      );
      expect(await store2.hasSeen('trail-42'), isTrue);
      expect(await store2.hasSeen('trail-99'), isFalse);

      final rawFile = File('${tempDir.path}/before_you_go_seen_v1.json');
      expect(rawFile.existsSync(), isTrue);
      expect(
        rawFile.readAsStringSync(),
        contains('hiiko_before_you_go_seen_v1_trail-42'),
      );
    });
  });

  group('hasReportedWaterOnTrail', () {
    test('detects gorge, water tags, waypoints, and avoids snow false positives', () {
      expect(hasReportedWaterOnTrail(_sampleTrail(isWaterGorge: true)), isTrue);
      expect(hasReportedWaterOnTrail(_sampleTrail(tags: ['izvor'])), isTrue);
      expect(hasReportedWaterOnTrail(_sampleTrail(tags: ['Apă potabilă'])), isTrue);
      expect(hasReportedWaterOnTrail(_sampleTrail(tags: ['CascadaUrlatoarea'])), isTrue);
      expect(
        hasReportedWaterOnTrail(
          _sampleTrail(
            waypoints: [
              Waypoint(
                id: 'wp-1',
                name: 'Spring fountain',
                lat: 45.4,
                lon: 25.5,
                created: DateTime.utc(2026, 1, 1),
                updated: DateTime.utc(2026, 1, 1),
              ),
            ],
          ),
        ),
        isTrue,
      );
      // "zăpadă" contains "apa" as a substring — must NOT falsely report water
      expect(hasReportedWaterOnTrail(_sampleTrail(tags: ['zăpadă'])), isFalse);
      expect(hasReportedWaterOnTrail(_sampleTrail()), isFalse);
    });
  });

  group('BeforeYouGoSheet', () {
    final referenceDay = DateTime.utc(2026, 7, 15, 12);
    final sunsetUtc = getSunTimes(referenceDay, 45.44, 25.54).sunset!;

    testWidgets(
      'renders all 6 warning/ready rows, invokes action callbacks, enforces C8 honesty copy, and "Pornește oricum" is always enabled',
      (tester) async {
        final l10n = lookupAppLocalizations(const Locale('ro'));
        var downloadTapped = false;
        var contactTapped = false;
        String? sharedMessage;
        bool? sheetResult;

        // Clock 1h before sunset with 2h duration => TrailTimeStatus.late
        DateTime lateClock() => sunsetUtc.subtract(const Duration(hours: 1));

        await tester.pumpWidget(
          _buildHost(
            trail: _sampleTrail(withGpx: true, duration: 7200),
            availableOffline: false,
            emergencyContact: null,
            onDownloadOffline: () => downloadTapped = true,
            batteryLevelLoader: () async => 28,
            onSetEmergencyContact: () => contactTapped = true,
            onShareText: (txt) async => sharedMessage = txt,
            clock: lateClock,
            onResult: (r) => sheetResult = r,
          ),
        );

        await tester.tap(find.byKey(const ValueKey('open-sheet-btn')));
        await tester.pumpAndSettle();

        expect(find.text(l10n.before_you_go_title), findsOneWidget);
        expect(find.text(l10n.before_you_go_offline_missing), findsOneWidget);
        expect(find.text(l10n.before_you_go_battery_low(28)), findsOneWidget);
        expect(find.text(l10n.before_you_go_emergency_missing), findsOneWidget);
        expect(find.byKey(const ValueKey('before-you-go-row-sunset')), findsOneWidget);
        expect(find.text(l10n.before_you_go_water_unknown), findsOneWidget);
        expect(find.text(l10n.before_you_go_share_plan_label), findsOneWidget);

        // §5 C8 honesty rule: NEVER imply an automatic overdue alert
        expect(find.textContaining('te așteaptă înapoi'), findsNothing);
        expect(find.textContaining('alertă automată'), findsNothing);

        // Action callbacks work
        await tester.tap(find.byKey(const ValueKey('before-you-go-download-btn')));
        await tester.pump();
        expect(downloadTapped, isTrue);

        await tester.tap(find.byKey(const ValueKey('before-you-go-contact-btn')));
        await tester.pump();
        expect(contactTapped, isTrue);

        await tester.ensureVisible(
          find.byKey(const ValueKey('before-you-go-share-btn')),
        );
        await tester.tap(find.byKey(const ValueKey('before-you-go-share-btn')));
        await tester.pump();
        expect(sharedMessage, isNotNull);
        expect(sharedMessage, contains('Creasta Pietrei Craiului'));
        expect(sharedMessage, contains('12,4 km'));
        expect(sharedMessage, contains('850 m'));
        expect(sharedMessage, isNot(contains('te așteaptă înapoi')));

        // Primary CTA is ALWAYS enabled even with all warnings active
        final startBtnFinder = find.byKey(
          const ValueKey('before-you-go-start-btn'),
        );
        final startBtn = tester.widget<FilledButton>(startBtnFinder);
        expect(startBtn.onPressed, isNotNull);
        expect(find.text(l10n.before_you_go_start_anyway), findsOneWidget);

        await tester.tap(startBtnFinder);
        await tester.pumpAndSettle();
        expect(sheetResult, isTrue);
      },
    );

    testWidgets(
      'shows green ready states for offline, >=50% battery, emergency contact, sunset ok/tight, water reported, and hides null battery/sunset',
      (tester) async {
        final l10n = lookupAppLocalizations(const Locale('ro'));
        String? sharedNoEta;
        bool? closeResult;

        // First: all ready with morning clock (TrailTimeStatus.ok)
        await tester.pumpWidget(
          _buildHost(
            trail: _sampleTrail(
              withGpx: true,
              isWaterGorge: true,
              duration: 7200,
            ),
            availableOffline: true,
            emergencyContact: const EmergencyContact(
              name: 'Maria Pop',
              phone: '+40700111222',
              relation: 'Sora',
            ),
            batteryLevelLoader: () async => 82,
            clock: () => sunsetUtc.subtract(const Duration(hours: 5)),
            onResult: (r) => closeResult = r,
          ),
        );

        await tester.tap(find.byKey(const ValueKey('open-sheet-btn')));
        await tester.pumpAndSettle();

        expect(find.text(l10n.before_you_go_offline_ready), findsOneWidget);
        expect(
          find.byKey(const ValueKey('before-you-go-download-btn')),
          findsNothing,
        );
        expect(find.text(l10n.before_you_go_battery_ok(82)), findsOneWidget);
        expect(
          find.text(l10n.before_you_go_emergency_set('Maria Pop')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('before-you-go-contact-btn')),
          findsNothing,
        );
        expect(find.byKey(const ValueKey('before-you-go-row-sunset')), findsOneWidget);
        expect(find.text(l10n.before_you_go_water_reported), findsOneWidget);

        // Close button has tooltip, >= 48x48dp, and pops false
        final closeFinder = find.byKey(const ValueKey('before-you-go-close-btn'));
        final closeBtn = tester.widget<IconButton>(closeFinder);
        expect(closeBtn.tooltip, isNotNull);
        expect(closeBtn.tooltip, isNotEmpty);
        final closeSize = tester.getSize(closeFinder);
        expect(closeSize.width, greaterThanOrEqualTo(48));
        expect(closeSize.height, greaterThanOrEqualTo(48));

        await tester.tap(closeFinder);
        await tester.pumpAndSettle();
        expect(closeResult, isFalse);

        // Second: null battery + no GPX hides battery & sunset rows and uses no-ETA share template
        await tester.pumpWidget(
          _buildHost(
            trail: _sampleTrail(withGpx: false),
            availableOffline: true,
            batteryLevelLoader: () async => null,
            onShareText: (txt) async => sharedNoEta = txt,
          ),
        );
        await tester.tap(find.byKey(const ValueKey('open-sheet-btn')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('before-you-go-row-battery')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey('before-you-go-row-sunset')),
          findsNothing,
        );

        await tester.tap(find.byKey(const ValueKey('before-you-go-share-btn')));
        await tester.pump();
        expect(
          sharedNoEta,
          l10n.before_you_go_share_message_no_eta(
            'Creasta Pietrei Craiului',
            '12,4 km',
            '850 m',
          ),
        );
      },
    );

    testWidgets(
      'sunset tight state renders before_you_go_sunset_tight and zero yellow in dark/sun modes',
      (tester) async {
        final l10n = lookupAppLocalizations(const Locale('ro'));
        DateTime tightClock() =>
            sunsetUtc.subtract(const Duration(hours: 2, minutes: 15));

        for (final theme in [
          ThemeData.light().copyWith(extensions: const [OutdoorTokens.light()]),
          ThemeData.dark().copyWith(extensions: const [OutdoorTokens.dark()]),
          ThemeData.light().copyWith(extensions: const [OutdoorTokens.sun()]),
        ]) {
          await tester.pumpWidget(
            _buildHost(
              trail: _sampleTrail(withGpx: true, duration: 7200),
              availableOffline: false,
              onDownloadOffline: () {},
              batteryLevelLoader: () async => 30,
              clock: tightClock,
              theme: theme,
              disableAnimations: true,
            ),
          );
          await tester.tap(find.byKey(const ValueKey('open-sheet-btn')));
          await tester.pumpAndSettle();

          final localSunset = sunsetUtc.toLocal();
          final sunsetHhMm =
              '${localSunset.hour.toString().padLeft(2, '0')}:${localSunset.minute.toString().padLeft(2, '0')}';
          expect(
            find.text(l10n.before_you_go_sunset_tight(sunsetHhMm)),
            findsOneWidget,
          );

          _expectNoYellowChrome(tester);

          await tester.tap(find.byKey(const ValueKey('before-you-go-close-btn')));
          await tester.pumpAndSettle();
        }
      },
    );

    testWidgets(
      'zero RenderFlex overflow & >=48dp tap targets at 320x568@1.3x, 375x667, 430x932',
      (tester) async {
        final viewports = <(Size, double)>[
          (const Size(320, 568), 1.3),
          (const Size(375, 667), 1.0),
          (const Size(430, 932), 1.0),
        ];

        for (final (size, scale) in viewports) {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);

          await tester.pumpWidget(
            _buildHost(
              trail: _sampleTrail(withGpx: true, duration: 7200),
              availableOffline: false,
              onDownloadOffline: () {},
              batteryLevelLoader: () async => 25,
              onSetEmergencyContact: () {},
              onShareText: (_) async {},
              clock: () => sunsetUtc.subtract(const Duration(hours: 1)),
              textScale: scale,
            ),
          );

          await tester.tap(find.byKey(const ValueKey('open-sheet-btn')));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          final startSize = tester.getSize(
            find.byKey(const ValueKey('before-you-go-start-btn')),
          );
          expect(startSize.height, greaterThanOrEqualTo(52));

          final dlSize = tester.getSize(
            find.byKey(const ValueKey('before-you-go-download-btn')),
          );
          expect(dlSize.height, greaterThanOrEqualTo(48));
          expect(dlSize.width, greaterThanOrEqualTo(48));

          await tester.tap(find.byKey(const ValueKey('before-you-go-close-btn')));
          await tester.pumpAndSettle();
        }
      },
    );
  });
}
