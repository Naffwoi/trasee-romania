import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:hiiko/util/navigation/dem_tile_grid.dart';

class _PngAdapter implements HttpClientAdapter {
  _PngAdapter(this.png);
  final Uint8List png;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async => ResponseBody.fromBytes(png, 200);

  @override
  void close({bool force = false}) {}
}

Uint8List _terrariumPng(int size) {
  final image = img.Image(width: size, height: size, numChannels: 4);
  for (var y = 0; y < size; y++) {
    for (var x = 0; x < size; x++) {
      final v = 32768 + 1200 + x * 3 + y; // 1200 m + gradient
      image.setPixelRgba(x, y, v >> 8, v & 0xFF, 0, 255);
    }
  }
  return Uint8List.fromList(img.encodePng(image));
}

Future<List<double?>> _decodeVia({
  required bool offUi,
  required Directory cache,
}) async {
  DemTileGrid.decodeOffUiIsolate = offUi;
  final dio = Dio()..httpClientAdapter = _PngAdapter(_terrariumPng(64));
  final grid = DemTileGrid(
    dio: dio,
    tileUrlTemplate: 'https://example.test/{z}/{x}/{y}.png',
    cacheRootProvider: () async => cache,
  );
  await grid.ensureTileLoaded(2338, 1468);
  final t = grid.getDecodedTile(2338, 1468)!;
  return [for (var i = 0; i < 64; i++) t.pixel(i, (i * 7) % 64)];
}

void main() {
  tearDown(() => DemTileGrid.decodeOffUiIsolate = true);

  test('decoding off the UI isolate gives the same elevations', () async {
    final a = Directory.systemTemp.createTempSync('dem_a');
    final b = Directory.systemTemp.createTempSync('dem_b');
    addTearDown(() {
      a.deleteSync(recursive: true);
      b.deleteSync(recursive: true);
    });
    final onUi = await _decodeVia(offUi: false, cache: a);
    final offUi = await _decodeVia(offUi: true, cache: b);
    expect(onUi.every((e) => e != null), isTrue);
    expect(offUi, onUi);
  });

  test('snapshotAround + fromSnapshot keep the 3x3 tiles', () {
    final grid = DemTileGrid();
    for (var dy = -1; dy <= 1; dy++) {
      for (var dx = -1; dx <= 1; dx++) {
        final rgba = Uint8List(16);
        for (var i = 0; i < 16; i++) {
          rgba[i] = i % 4 == 3 ? 255 : 128 + dx + dy;
        }
        grid.putTileRgbaForTest(
          2338 + dx,
          1468 + dy,
          width: 2,
          height: 2,
          rgba: rgba,
        );
      }
    }
    grid.putTileRgbaForTest(10, 10, width: 2, height: 2, rgba: Uint8List(16));
    final snap = grid.snapshotAround(2338, 1468);
    expect(snap.tiles, hasLength(9));
    final copy = DemTileGrid.fromSnapshot(snap);
    expect(copy.cachedTileCount, 9);
    expect(
      copy.getDecodedTile(2338, 1468)!.pixel(0, 0),
      grid.getDecodedTile(2338, 1468)!.pixel(0, 0),
    );
    expect(copy.getDecodedTile(10, 10), isNull);
  });

  test('trimMemory keeps the most recently used tiles', () {
    final grid = DemTileGrid();
    for (var i = 0; i < 20; i++) {
      grid.putTileRgbaForTest(
        100 + i,
        100,
        width: 1,
        height: 1,
        rgba: Uint8List(4),
      );
    }
    grid.getDecodedTile(100, 100); // touch the oldest → most recent
    final dropped = grid.trimMemory(keepTiles: 9);
    expect(dropped, 11);
    expect(grid.cachedTileCount, 9);
    expect(grid.getDecodedTile(100, 100), isNotNull);
    expect(grid.getDecodedTile(101, 100), isNull);
  });
}
