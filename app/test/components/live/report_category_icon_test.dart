import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/live/report_category_icon.dart';
import 'package:hiiko/components/navigation/nav_map_marker_layers.dart';
import 'package:hiiko/components/trail/active_hikers_badge.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/provider/foreground_position_stream_provider.dart'
    show LocationMarkerPosition;
import 'package:hiiko/theme/hiiko_tokens.dart';

const Set<int> _kForbiddenSosRedValues = <int>{
  0xFFB62F24,
  0xFFC8261B,
  0xFFDC2626,
};

bool _isForbiddenGoldYellow(Color color) {
  final hsl = HSLColor.fromColor(color);
  return hsl.hue >= 35.0 && hsl.hue <= 60.0 && hsl.saturation > 0.35;
}

void main() {
  group('RD11-1 report_category_icon', () {
    test('maps all 9 TrailReportCategory values to distinct Material icons', () {
      final icons = <IconData>{};
      for (final cat in TrailReportCategory.values) {
        final icon = reportCategoryIconData(cat);
        expect(icon.fontFamily, 'MaterialIcons');
        icons.add(icon);
      }
      expect(icons, hasLength(TrailReportCategory.values.length));
    });

    test(
      'reportCategoryPalette uses non-SOS-red danger tokens for hazards and forest/mint for positive/permanent',
      () {
        const hazards = <TrailReportCategory>{
          TrailReportCategory.bear,
          TrailReportCategory.shepherdDogs,
          TrailReportCategory.iceMud,
          TrailReportCategory.fallenTreeTerrain,
          TrailReportCategory.snow,
        };
        const positiveOrPermanent = <TrailReportCategory>{
          TrailReportCategory.deer,
          TrailReportCategory.spring,
          TrailReportCategory.viewpoint,
          TrailReportCategory.shelter,
        };

        for (final isDark in const [false, true]) {
          for (final cat in TrailReportCategory.values) {
            final palette = reportCategoryPalette(cat, isDark: isDark);
            final accent = reportCategoryAccentColor(cat, isDark: isDark);
            expect(accent, palette.fg);

            // Hard limits: never SOS red, never forbidden yellow/gold.
            expect(
              _kForbiddenSosRedValues.contains(palette.bg.toARGB32()),
              isFalse,
              reason: '$cat bg must never use SOS red',
            );
            expect(
              _kForbiddenSosRedValues.contains(palette.fg.toARGB32()),
              isFalse,
              reason: '$cat fg must never use SOS red',
            );
            expect(
              _isForbiddenGoldYellow(palette.bg),
              isFalse,
              reason: '$cat bg must not be yellow/gold',
            );
            expect(
              _isForbiddenGoldYellow(palette.fg),
              isFalse,
              reason: '$cat fg must not be yellow/gold',
            );

            if (hazards.contains(cat)) {
              expect(
                palette.bg,
                isDark ? HiikoTokens.darkDangerBg : HiikoTokens.dangerBg,
              );
              expect(
                palette.fg,
                isDark ? HiikoTokens.darkDangerText : HiikoTokens.dangerText,
              );
            } else {
              expect(positiveOrPermanent.contains(cat), isTrue);
              expect(
                palette.bg,
                isDark ? HiikoTokens.darkSurfaceElevated : HiikoTokens.mint,
              );
              expect(
                palette.fg,
                isDark ? HiikoTokens.darkPrimary : HiikoTokens.forest,
              );
            }
          }
        }
      },
    );

    testWidgets(
      'ReportCategoryIcon renders Material line icons with zero emoji in well and plain modes',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Wrap(
                children: [
                  for (final cat in TrailReportCategory.values)
                    ReportCategoryIcon(
                      category: cat,
                      wellSize: 36,
                      size: 18,
                      semanticLabel: cat.apiValue,
                    ),
                  for (final cat in TrailReportCategory.values)
                    ReportCategoryIcon(
                      category: cat,
                      withWell: false,
                      size: 16,
                    ),
                ],
              ),
            ),
          ),
        );

        expect(
          find.byType(Icon),
          findsNWidgets(TrailReportCategory.values.length * 2),
        );
        expect(find.byType(Text), findsNothing);
        for (final cat in TrailReportCategory.values) {
          expect(find.text(cat.emoji), findsNothing);
          expect(find.byIcon(reportCategoryIconData(cat)), findsNWidgets(2));
        }
      },
    );

    testWidgets(
      'ActiveHikersBadge uses hiiko mint/forest in light mode and darkSurfaceElevated/darkPrimary in dark mode',
      (tester) async {
        await tester.pumpWidget(
          const ProviderScope(
            child: MaterialApp(
              localizationsDelegates: [
                AppLocalizations.delegate,
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
              locale: Locale('ro'),
              home: Scaffold(body: ActiveHikersBadge(countOverride: 4)),
            ),
          ),
        );

        final lightBadge = tester.widget<Container>(
          find.byKey(const ValueKey('active-hikers-badge')),
        );
        expect((lightBadge.decoration as BoxDecoration).color, HiikoTokens.mint);
        final lightText = tester.widget<Text>(
          find.text('4 drumeți pe traseu acum'),
        );
        expect(lightText.style?.color, HiikoTokens.forest);

        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              theme: ThemeData.dark(),
              localizationsDelegates: const [
                AppLocalizations.delegate,
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
              locale: const Locale('ro'),
              home: const Scaffold(body: ActiveHikersBadge(countOverride: 4)),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final darkBadge = tester.widget<Container>(
          find.byKey(const ValueKey('active-hikers-badge')),
        );
        expect(
          (darkBadge.decoration as BoxDecoration).color,
          HiikoTokens.darkSurfaceElevated,
        );
        final darkText = tester.widget<Text>(
          find.text('4 drumeți pe traseu acum'),
        );
        expect(darkText.style?.color, HiikoTokens.darkPrimary);
      },
    );

    testWidgets(
      'NavLiveCommunityMarkerLayer compiles cleanly with ReportCategoryIcon and zero emoji',
      (tester) async {
        final reports = ValueNotifier<List<TrailReportModel>>([
          const TrailReportModel(
            id: 'r-bear',
            category: TrailReportCategory.bear,
            kind: 'hazard',
            isPermanent: false,
            lat: 45.44,
            lon: 25.45,
          ),
        ]);
        final sos = ValueNotifier<List<SosAlertModel>>(const []);
        final group = ValueNotifier<GroupSessionModel?>(null);
        final selectedPeer = ValueNotifier<GroupMemberModel?>(null);
        final along = ValueNotifier<double?>(null);
        final pos = ValueNotifier<LocationMarkerPosition?>(null);
        addTearDown(() {
          reports.dispose();
          sos.dispose();
          group.dispose();
          selectedPeer.dispose();
          along.dispose();
          pos.dispose();
        });

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: NavLiveCommunityMarkerLayer(
                reports: reports,
                sosAlerts: sos,
                groupSession: group,
                selectedGroupMember: selectedPeer,
                userAlongTrackM: along,
                userPosition: pos,
                isRo: true,
                onReportTap: (_) {},
                onSosTap: (_) {},
                onGroupMemberTap: (_) {},
              ),
            ),
          ),
        );

        expect(find.text('🐻'), findsNothing);
      },
    );
  });
}
