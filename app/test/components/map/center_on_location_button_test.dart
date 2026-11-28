import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:hiiko/components/map/center_on_location_button.dart';
import 'package:hiiko/components/map/location_marker_layer.dart'
    show kUserLocationColor;
import 'package:hiiko/components/map/map_screen_controls.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/provider/compass_heading_stream_provider.dart';
import 'package:hiiko/provider/foreground_position_stream_provider.dart';
import 'package:hiiko/provider/location_tracking_mode_provider.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/theme/theme.dart';

void main() {
  testWidgets(
    'CenterOnLocationButton cycles freeTracking -> followNorthUp -> followHeadingUp -> followNorthUp',
    (tester) async {
      final posController =
          StreamController<LocationMarkerPosition?>.broadcast(sync: true);
      final compassController =
          StreamController<CompassHeadingReading?>.broadcast(sync: true);
      final modeNotifier = ValueNotifier(LocationTrackingMode.freeTracking);

      addTearDown(() async {
        modeNotifier.dispose();
        await posController.close();
        await compassController.close();
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            liveLocationProvider.overrideWithValue(posController.stream),
            liveCompassProvider.overrideWithValue(compassController.stream),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('en'),
            home: Scaffold(
              body: CenterOnLocationButton(
                trackingMode: modeNotifier,
                onPressed: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      // Disabled before any GPS fix arrives
      expect(tester.widget<IconButton>(find.byType(IconButton)).onPressed, isNull);

      posController.add(
        const LocationMarkerPosition(
          latitude: 45.64,
          longitude: 25.58,
          accuracy: 12,
        ),
      );
      compassController.add(const CompassHeadingReading(heading: 95));
      await tester.pump();

      expect(
        tester.widget<IconButton>(find.byType(IconButton)).onPressed,
        isNotNull,
      );
      expect(modeNotifier.value, LocationTrackingMode.freeTracking);
      expect(
        tester.widget<FaIcon>(find.byType(FaIcon)).icon?.codePoint,
        FontAwesomeIcons.locationArrow.codePoint,
      );

      // Tap 1 -> followNorthUp (active blue navigation arrow)
      await tester.tap(find.byType(IconButton));
      await tester.pump();
      expect(modeNotifier.value, LocationTrackingMode.followNorthUp);
      var faIcon = tester.widget<FaIcon>(find.byType(FaIcon));
      expect(
        faIcon.icon?.codePoint,
        FontAwesomeIcons.locationArrow.codePoint,
      );
      expect(faIcon.color, kUserLocationColor);

      // Tap 2 -> followHeadingUp (blue locationArrow)
      await tester.tap(find.byType(IconButton));
      await tester.pump();
      expect(modeNotifier.value, LocationTrackingMode.followHeadingUp);
      faIcon = tester.widget<FaIcon>(find.byType(FaIcon));
      expect(faIcon.icon?.codePoint, FontAwesomeIcons.locationArrow.codePoint);
      expect(faIcon.color, kUserLocationColor);

      // Tap 3 -> followNorthUp
      await tester.tap(find.byType(IconButton));
      await tester.pump();
      expect(modeNotifier.value, LocationTrackingMode.followNorthUp);
      faIcon = tester.widget<FaIcon>(find.byType(FaIcon));
      expect(
        faIcon.icon?.codePoint,
        FontAwesomeIcons.locationArrow.codePoint,
      );
      expect(faIcon.color, kUserLocationColor);
    },
  );

  testWidgets(
    'CenterOnLocationButton stays in followNorthUp when no heading is available',
    (tester) async {
      final posController =
          StreamController<LocationMarkerPosition?>.broadcast(sync: true);
      final compassController =
          StreamController<CompassHeadingReading?>.broadcast(sync: true);
      final modeNotifier = ValueNotifier(LocationTrackingMode.freeTracking);

      addTearDown(() async {
        modeNotifier.dispose();
        await posController.close();
        await compassController.close();
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            liveLocationProvider.overrideWithValue(posController.stream),
            liveCompassProvider.overrideWithValue(compassController.stream),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('en'),
            home: Scaffold(
              body: CenterOnLocationButton(
                trackingMode: modeNotifier,
                onPressed: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      posController.add(
        const LocationMarkerPosition(
          latitude: 45.64,
          longitude: 25.58,
          accuracy: 12,
        ),
      );
      await tester.pump();
      expect(
        tester.widget<IconButton>(find.byType(IconButton)).onPressed,
        isNotNull,
      );

      await tester.tap(find.byType(IconButton));
      await tester.pump();
      expect(modeNotifier.value, LocationTrackingMode.followNorthUp);

      await tester.tap(find.byType(IconButton));
      await tester.pump();
      expect(modeNotifier.value, LocationTrackingMode.followNorthUp);
    },
  );

  testWidgets(
    'CenterOnLocationButton and MapRecordPillButton add lighter surface + 1 px border only in dark mode',
    (tester) async {
      final posController =
          StreamController<LocationMarkerPosition?>.broadcast(sync: true);
      final compassController =
          StreamController<CompassHeadingReading?>.broadcast(sync: true);
      addTearDown(() async {
        await posController.close();
        await compassController.close();
      });

      Widget buildControls(ThemeData theme) => ProviderScope(
        overrides: [
          liveLocationProvider.overrideWithValue(posController.stream),
          liveCompassProvider.overrideWithValue(compassController.stream),
        ],
        child: MaterialApp(
          key: ValueKey(theme.brightness),
          theme: theme,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('ro'),
          home: Scaffold(
            body: Column(
              children: [
                CenterOnLocationButton(onPressed: (_) {}),
                const MapRecordPillButton(),
              ],
            ),
          ),
        ),
      );

      await tester.pumpWidget(buildControls(AppTheme.lightTheme));
      posController.add(
        const LocationMarkerPosition(
          latitude: 45.418,
          longitude: 25.531,
          accuracy: 10,
        ),
      );
      await tester.pump();

      final lightLocMat = tester
          .widgetList<Material>(
            find.descendant(
              of: find.byType(CenterOnLocationButton),
              matching: find.byType(Material),
            ),
          )
          .first;
      final lightRecMat = tester.widget<Material>(
        find.byKey(const ValueKey('map-screen-record-btn')),
      );
      expect(lightLocMat.color, Colors.white);
      expect((lightLocMat.shape! as CircleBorder).side, BorderSide.none);
      expect(lightRecMat.color, HiikoTokens.ink);
      expect((lightRecMat.shape! as StadiumBorder).side, BorderSide.none);

      await tester.pumpWidget(buildControls(AppTheme.darkTheme));
      posController.add(
        const LocationMarkerPosition(
          latitude: 45.418,
          longitude: 25.531,
          accuracy: 10,
        ),
      );
      await tester.pump();

      final darkLocMat = tester
          .widgetList<Material>(
            find.descendant(
              of: find.byType(CenterOnLocationButton),
              matching: find.byType(Material),
            ),
          )
          .first;
      final darkRecMat = tester.widget<Material>(
        find.byKey(const ValueKey('map-screen-record-btn')),
      );
      expect(darkLocMat.color, HiikoTokens.darkSurfaceElevated);
      expect((darkLocMat.shape! as CircleBorder).side.width, 1);
      expect(darkRecMat.color, HiikoTokens.darkSurfaceElevated);
      expect((darkRecMat.shape! as StadiumBorder).side.width, 1);
    },
  );
}
