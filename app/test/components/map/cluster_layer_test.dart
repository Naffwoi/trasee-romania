import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre/maplibre.dart' as ml;
import 'package:hiiko/components/map/cluster_layer.dart';

class _CapturingStyle extends ml.StyleController {
  final addedLayers = <ml.StyleLayer>[];

  @override
  Future<void> addSource(ml.Source source) async {}

  @override
  Future<void> addLayer(
    ml.StyleLayer layer, {
    String? belowLayerId,
    String? aboveLayerId,
    int? atIndex,
  }) async {
    addedLayers.add(layer);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('RD2-3: addClusterLayers uses HiikoTokens.forest (#1F5A4E) circle-color', () async {
    final style = _CapturingStyle();
    await addClusterLayers(
      style,
      '{"type":"FeatureCollection","features":[]}',
    );

    final clusterLayer = style.addedLayers
        .whereType<ml.CircleStyleLayer>()
        .firstWhere((l) => l.id == 'clusters');
    expect(clusterLayer.paint['circle-color'], '#1F5A4E');
    expect(clusterLayer.paint['circle-stroke-color'], '#fff');
  });
}
