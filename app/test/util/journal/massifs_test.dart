import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/models/journal/hike_summary.dart';
import 'package:hiiko/util/journal/massifs.dart';

File _resolveAssetFile(String relativePath) {
  final direct = File(relativePath);
  if (direct.existsSync()) return direct;
  final fromRepoRoot = File('app/$relativePath');
  if (fromRepoRoot.existsSync()) return fromRepoRoot;
  throw StateError('Asset file not found: $relativePath');
}

void main() {
  const expectedIds = <String>{
    'bucegi',
    'fagaras',
    'retezat',
    'parang',
    'rodna',
    'piatra_craiului',
    'ceahlau',
    'ciucas',
    'postavarul',
    'piatra_mare',
    'iezer',
    'cozia',
    'buila',
    'lotrului',
    'cindrel',
    'sureanu',
    'tarcu',
    'godeanu',
    'valcan',
    'mehedinti',
    'semenic',
    'bihor',
    'vladeasa',
    'gilau',
    'trascau',
    'calimani',
    'rarau',
    'hasmas',
    'harghita',
    'maramures',
    'gutai',
    'penteleu',
  };

  test('ro_massifs_v1.json has 32 unique massifs and every anchor matches romania_peaks_v1.json within 1e-4 deg', () {
    final massifsRaw = _resolveAssetFile('assets/data/ro_massifs_v1.json').readAsStringSync();
    final peaksRaw = _resolveAssetFile('assets/data/romania_peaks_v1.json').readAsStringSync();

    final massifsJson = jsonDecode(massifsRaw) as Map<String, dynamic>;
    expect(massifsJson['version'], 1);

    final index = MassifIndex.fromJson(massifsJson);
    final massifs = index.massifs;
    expect(massifs, hasLength(32));

    final ids = massifs.map((m) => m.id).toSet();
    expect(ids, hasLength(32));
    expect(ids, expectedIds);

    final peaksJson = jsonDecode(peaksRaw) as Map<String, dynamic>;
    final count = peaksJson['count'] as int;
    final names = peaksJson['names'] as List<dynamic>;
    final lats = peaksJson['lats'] as List<dynamic>;
    final lons = peaksJson['lons'] as List<dynamic>;
    final eles = peaksJson['eles'] as List<dynamic>;

    for (final massif in massifs) {
      expect(massif.name.trim(), isNotEmpty);
      expect(massif.anchors, isNotEmpty, reason: 'Massif ${massif.id} must have anchors');
      for (final anchor in massif.anchors) {
        var found = false;
        for (var i = 0; i < count; i++) {
          final pName = names[i] as String;
          final pLat = (lats[i] as num).toDouble();
          final pLon = (lons[i] as num).toDouble();
          final pEle = (eles[i] as num).toInt();
          if (pName == anchor.peak &&
              (pLat - anchor.lat).abs() <= 1e-4 &&
              (pLon - anchor.lon).abs() <= 1e-4) {
            if (anchor.ele != null) {
              expect(anchor.ele, pEle, reason: 'Elevation mismatch for ${anchor.peak}');
            }
            found = true;
            break;
          }
        }
        expect(
          found,
          isTrue,
          reason:
              'Anchor "${anchor.peak}" (${anchor.lat}, ${anchor.lon}) of ${massif.id} not found in romania_peaks_v1.json',
        );
      }
    }
  });

  group('massifFor & MassifIndex', () {
    late List<Massif> loaded;

    setUpAll(() {
      final raw = _resolveAssetFile('assets/data/ro_massifs_v1.json').readAsStringSync();
      loaded = parseMassifsJson(raw);
      expect(loaded, hasLength(32));
    });

    test('kDefaultRomaniaMassifs matches ro_massifs_v1.json 1:1', () {
      expect(kDefaultRomaniaMassifs, hasLength(loaded.length));
      for (var i = 0; i < loaded.length; i++) {
        expect(kDefaultRomaniaMassifs[i].id, loaded[i].id);
        expect(kDefaultRomaniaMassifs[i].name, loaded[i].name);
        expect(
          kDefaultRomaniaMassifs[i].anchors.length,
          loaded[i].anchors.length,
        );
        for (var j = 0; j < loaded[i].anchors.length; j++) {
          expect(
            kDefaultRomaniaMassifs[i].anchors[j].peak,
            loaded[i].anchors[j].peak,
          );
          expect(
            kDefaultRomaniaMassifs[i].anchors[j].lat,
            loaded[i].anchors[j].lat,
          );
          expect(
            kDefaultRomaniaMassifs[i].anchors[j].lon,
            loaded[i].anchors[j].lon,
          );
          expect(
            kDefaultRomaniaMassifs[i].anchors[j].ele,
            loaded[i].anchors[j].ele,
          );
        }
      }
    });

    test('maps Vârful Omu to bucegi', () {
      final m = massifFor(45.44572, 25.45628, massifs: loaded);
      expect(m, isNotNull);
      expect(m!.id, 'bucegi');
      expect(massifFor(45.44572, 25.45628)?.id, 'bucegi');
    });

    test('picks the nearer massif for points between Postăvaru and Piatra Mare', () {
      // Postăvaru: (45.56883, 25.56667), Piatra Mare: (45.54986, 25.64589)
      // 35% from Postăvaru toward Piatra Mare -> nearer to Postăvaru
      final nearPostavaruLat = 45.56883 * 0.65 + 45.54986 * 0.35;
      final nearPostavaruLon = 25.56667 * 0.65 + 25.64589 * 0.35;
      expect(massifFor(nearPostavaruLat, nearPostavaruLon)?.id, 'postavarul');

      // 65% from Postăvaru toward Piatra Mare -> nearer to Piatra Mare
      final nearPiatraMareLat = 45.56883 * 0.35 + 45.54986 * 0.65;
      final nearPiatraMareLon = 25.56667 * 0.35 + 25.64589 * 0.65;
      expect(massifFor(nearPiatraMareLat, nearPiatraMareLon)?.id, 'piatra_mare');
    });

    test('returns null for Cluj-Napoca city centre (> 15 km from any anchor)', () {
      expect(massifFor(46.7712, 23.6236), isNull);
    });

    test('massifForTrack uses highest elevation point or start when no elevation', () {
      // Track starting in Cluj (low ele) and climbing to Omu (high ele) -> bucegi
      final withEle = <(double, double, double?)>[
        (46.7712, 23.6236, 350.0),
        (45.44572, 25.45628, 2505.0),
      ];
      expect(massifForTrack(withEle)?.id, 'bucegi');

      // Track without elevation uses start point
      final withoutEle = <(double, double, double?)>[
        (45.36619, 22.89389, null),
        (46.7712, 23.6236, null),
      ];
      expect(massifForTrack(withoutEle)?.id, 'retezat');

      expect(massifForTrack(const []), isNull);
    });
  });
}
