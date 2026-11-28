import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:hiiko/util/navigation/dem_tile_grid.dart';

class _PngAdapter implements HttpClientAdapter {
  _PngAdapter(this.bytes);
  final Uint8List bytes;
  final List<String> urls = <String>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    urls.add(options.uri.toString());
    return ResponseBody.fromBytes(
      bytes,
      200,
      headers: {
        Headers.contentTypeHeader: ['image/png'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

/// 4×4 Terrarium tile at 1500 m: 133 * 256 + 220 - 32768 = 1500.
Uint8List _terrariumPng({int r = 133, int g = 220}) {
  final image = img.Image(width: 4, height: 4, numChannels: 4);
  img.fill(image, color: img.ColorRgba8(r, g, 0, 255));
  return img.encodePng(image);
}

void main() {
  late Directory tmp;
  setUp(() async => tmp = await Directory.systemTemp.createTemp('dem_coarse'));
  tearDown(() async => tmp.delete(recursive: true));

  test('zoom-11 ring loads into its own cache and samples', () async {
    final adapter = _PngAdapter(_terrariumPng());
    final dio = Dio()..httpClientAdapter = adapter;
    final grid = DemTileGrid(
      dio: dio,
      tileUrlTemplate: 'https://dem.test/{z}/{x}/{y}.png',
      cacheRootProvider: () async => tmp,
    );
    await grid.prefetchCoarseRadius(45.40, 25.50, radiusMeters: 1000, maxTiles: 4);

    expect(adapter.urls, isNotEmpty);
    expect(adapter.urls.every((u) => u.contains('/11/')), isTrue);
    expect(grid.sampleElevation(45.40, 25.50), isNull, reason: 'zoom 12 untouched');
    expect(grid.sampleElevationCoarse(45.40, 25.50), closeTo(1500, 0.2));
    expect(grid.sampleElevationAnyZoom(45.40, 25.50), closeTo(1500, 0.2));

    final t = DemTileGrid.latLonToTileAtZoom(45.40, 25.50, DemTileGrid.coarseZoom);
    expect(
      File('${tmp.path}/hiiko_dem_v2/11_${t.x}_${t.y}_h.dem16').existsSync(),
      isTrue,
    );

    final snap = grid.terrainSnapshotAround(45.40, 25.50);
    expect(snap.tileCount, greaterThan(0));
    expect(snap.sample(45.40, 25.50), closeTo(1500, 0.2));

    grid.clearCoarseTiles();
    expect(grid.sampleElevationCoarse(45.40, 25.50), isNull);
  });

  test('latLonToTileAtZoom(…, 12) equals latLonToTile', () {
    final a = DemTileGrid.latLonToTile(45.4457, 25.4563);
    final b = DemTileGrid.latLonToTileAtZoom(45.4457, 25.4563, 12);
    expect((b.x, b.y), (a.x, a.y));
    expect(b.u, closeTo(a.u, 1e-12));
    expect(b.v, closeTo(a.v, 1e-12));
  });

  test('custom sampler wins everywhere', () {
    final grid = DemTileGrid(customSampler: (_, _) => 777.0);
    expect(grid.sampleElevationCoarse(1, 1), 777.0);
    expect(grid.sampleElevationAnyZoom(1, 1), 777.0);
    expect(grid.terrainSnapshotAround(1, 1).sample(1, 1), 777.0);
  });
}
