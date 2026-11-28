import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/services/tile_proxy_server.dart';
import 'package:hiiko/util/navigation/dem_tile_grid.dart';
import 'package:hiiko/util/navigation/terrain_raster_renderer.dart';

Uint8List _tile(int size, double Function(int c, int r) ele) {
  final rgba = Uint8List(size * size * 4);
  for (var r = 0; r < size; r++) {
    for (var c = 0; c < size; c++) {
      final v = (ele(c, r) + 32768.0).clamp(0.0, 65535.0);
      final rb = (v / 256.0).floor();
      final gb = (v - rb * 256.0).floor();
      final i = (r * size + c) * 4;
      rgba[i] = rb;
      rgba[i + 1] = gb;
      rgba[i + 2] = 0;
      rgba[i + 3] = 255;
    }
  }
  return rgba;
}

DemTileGrid _grid() {
  final g = DemTileGrid();
  const tx = 2338, ty = 1468;
  for (var dy = -1; dy <= 1; dy++) {
    for (var dx = -1; dx <= 1; dx++) {
      g.putTileRgbaForTest(
        tx + dx,
        ty + dy,
        width: 128,
        height: 128,
        rgba: _tile(
          128,
          (c, r) =>
              1500 +
              400 * math.sin((c + dx * 128) / 20) +
              3 * (r + dy * 128),
        ),
      );
    }
  }
  return g;
}

void main() {
  const z = 13, x = 4676, y = 2936; // inside z12 tile (2338, 1468)

  test('slope: isolate output equals the main-isolate render + encode', () async {
    final dem = _grid();
    final expected = encodeRgbaToPng(
      renderAvalancheSlopeRgba(z, x, y, dem)!,
      256,
      256,
    );
    final got = await renderTerrainPngOffUi(
      kind: 'slope',
      z: z,
      x: x,
      y: y,
      az: 215,
      alt: 28,
      snapshot: dem.snapshotAround(x ~/ 2, y ~/ 2),
    );
    expect(got, expected);
  });

  test('shade: isolate output equals the main-isolate render + encode', () async {
    final dem = _grid();
    final expected = encodeRgbaToPng(
      renderCastShadowRgba(
        z,
        x,
        y,
        dem,
        sunAzimuthDeg: 250,
        sunAltitudeDeg: 12,
      )!,
      256,
      256,
    );
    final got = await renderTerrainPngOffUi(
      kind: 'shade',
      z: z,
      x: x,
      y: y,
      az: 250,
      alt: 12,
      snapshot: dem.snapshotAround(x ~/ 2, y ~/ 2),
    );
    expect(got, expected);
  });

  test('missing tiles → null, like the main-isolate render', () async {
    final got = await renderTerrainPngOffUi(
      kind: 'slope',
      z: 12,
      x: 100,
      y: 100,
      az: 215,
      alt: 28,
      snapshot: DemTileGrid().snapshotAround(100, 100),
    );
    expect(got, isNull);
  });

  test('TerrainPngLru keeps 24 entries, refreshes on get, clears', () {
    final lru = TerrainPngLru();
    for (var i = 0; i < 30; i++) {
      lru.put('k$i', Uint8List(10));
    }
    expect(lru.length, 24);
    expect(lru.get('k0'), isNull);
    expect(lru.get('k6'), isNotNull); // now most recent
    lru.put('new', Uint8List(10));
    expect(lru.get('k7'), isNull);
    expect(lru.get('k6'), isNotNull);
    expect(lru.totalBytes, 240);
    expect(lru.clear(), 240);
    expect(lru.length, 0);
  });
}
