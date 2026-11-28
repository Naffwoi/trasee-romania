// ignore_for_file: depend_on_referenced_packages, implementation_imports
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre/maplibre.dart' as ml;
import 'package:maplibre_platform_interface/maplibre_platform_interface.dart'
    as mpi;
import 'package:hiiko/components/base/trail_map.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/map_style_json_provider.dart';
import 'package:hiiko/provider/region/tile_proxy_provider.dart';
import 'package:hiiko/util/map/romania_bounds.dart';

import 'map_test_harness.dart';

class _StubStyle extends ml.StyleController {
  @override
  List<String> getAttributionsSync() => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StubMapState extends mpi.MapLibreMapState {
  static _StubMapState? current;
  final _StubStyle stubStyle = _StubStyle();
  final FakeMapController controller = FakeMapController();

  @override
  ml.StyleController? get style => stubStyle;

  @override
  void initState() {
    super.initState();
    current = this;
    camera = cameraFor(zoom: 18);
    isInitialized = true;
  }

  @override
  Widget buildPlatformWidget(BuildContext context) => const SizedBox.expand();

  @override
  ml.MapCamera getCamera() => camera!;

  @override
  Offset toScreenLocation(ml.Geographic lngLat) =>
      controller.toScreenLocation(lngLat);

  @override
  ml.Geographic toLngLat(Offset screenLocation) =>
      controller.toLngLat(screenLocation);

  @override
  double getMetersPerPixelAtLatitude(double latitude) => 10.0;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StubPlatform extends mpi.MapLibrePlatform {
  @override
  mpi.MapLibreMapState createWidgetState() => _StubMapState();
}

void main() {
  testWidgets(
    'DF-6: non-interactive TrailMap frees minZoom/maxBounds; interactive keeps Romania lock',
    (tester) async {
      mpi.MapLibrePlatform.instance = _StubPlatform();
      final trail = Trail.empty().copyWith(
        id: 't1',
        lat: 45.5,
        lon: 25.0,
        minLat: 45.4,
        maxLat: 45.6,
        minLon: 24.9,
        maxLon: 25.1,
      );

      Widget host({required bool disabled}) => ProviderScope(
        overrides: [
          mapStyleJsonProvider.overrideWith(
            (ref) => '{"version":8,"sources":{},"layers":[]}',
          ),
          tileProxyBaseUrlProvider.overrideWithValue('http://127.0.0.1:43210'),
          themeModeProvider.overrideWithValue(ThemeMode.light),
          showSalvamontLayerProvider.overrideWithValue(false),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: TrailMap(
              trail: trail,
              disabled: disabled,
              embedded: disabled,
              showTrail: false,
            ),
          ),
        ),
      );

      await tester.pumpWidget(host(disabled: true));
      await tester.pump();
      expect(_StubMapState.current!.widget.options.minZoom, 0);
      expect(_StubMapState.current!.widget.options.maxBounds, isNull);

      await tester.pumpWidget(host(disabled: false));
      await tester.pump();
      expect(_StubMapState.current!.widget.options.minZoom, kRomaniaMinZoom);
      expect(_StubMapState.current!.widget.options.maxBounds, isNotNull);
    },
  );
}
