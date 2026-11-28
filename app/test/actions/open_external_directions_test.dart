import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:hiiko/actions/open_external_directions.dart';
import 'package:hiiko/util/route/map_app.dart';

void main() {
  group('openExternalDirections', () {
    testWidgets('on Android builds and launches geo:lat,lon?q=lat,lon', (
      tester,
    ) async {
      final probed = <Uri>[];
      final launched = <(Uri, LaunchMode)>[];
      late BuildContext capturedContext;

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              capturedContext = context;
              return const SizedBox.shrink();
            },
          ),
        ),
      );

      await openExternalDirections(
        capturedContext,
        45.4119,
        25.5378,
        isIOS: false,
        canLaunch: (uri) async {
          probed.add(uri);
          return true;
        },
        launch: (uri, {LaunchMode mode = LaunchMode.platformDefault}) async {
          launched.add((uri, mode));
          return true;
        },
      );

      expect(probed, [Uri.parse('geo:45.4119,25.5378?q=45.4119,25.5378')]);
      expect(launched.length, 1);
      expect(
        launched.single.$1,
        Uri.parse('geo:45.4119,25.5378?q=45.4119,25.5378'),
      );
    });

    testWidgets(
      'on Android falls back to OSM directions when geo intent unavailable',
      (tester) async {
        final launched = <(Uri, LaunchMode)>[];
        late BuildContext capturedContext;

        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (context) {
                capturedContext = context;
                return const SizedBox.shrink();
              },
            ),
          ),
        );

        await openExternalDirections(
          capturedContext,
          45.4119,
          25.5378,
          isIOS: false,
          canLaunch: (_) async => false,
          launch: (uri, {LaunchMode mode = LaunchMode.platformDefault}) async {
            launched.add((uri, mode));
            return true;
          },
        );

        expect(launched.length, 1);
        expect(
          launched.single.$1,
          Uri.parse(
            'https://www.openstreetmap.org/directions?to=45.4119,25.5378',
          ),
        );
        expect(launched.single.$2, LaunchMode.externalApplication);
      },
    );

    testWidgets(
      'on iOS launches lone installed map app directly without chooser',
      (tester) async {
        final launched = <Uri>[];
        late BuildContext capturedContext;
        final apple = iosMapApps.last;

        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (context) {
                capturedContext = context;
                return const SizedBox.shrink();
              },
            ),
          ),
        );

        await openExternalDirections(
          capturedContext,
          45.4119,
          25.5378,
          isIOS: true,
          installedApps: () async => [apple],
          launch: (uri, {LaunchMode mode = LaunchMode.platformDefault}) async {
            launched.add(uri);
            return true;
          },
        );

        expect(launched, [Uri.parse(apple.directionsUrl(45.4119, 25.5378))]);
      },
    );
  });
}
