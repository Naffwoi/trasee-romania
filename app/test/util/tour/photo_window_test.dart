import 'dart:typed_data';

import 'package:exif/exif.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:maplibre/maplibre.dart' show Geographic;
import 'package:hiiko/util/tour/photo_window.dart';

Uint8List _buildExifJpeg({
  int width = 320,
  int height = 240,
  String? exifDateTime,
  String? exifOffset,
  double? lat,
  double? lon,
}) {
  final image = img.Image(width: width, height: height);
  img.fill(image, color: img.ColorRgb8(40, 80, 120));

  if (exifDateTime != null) {
    image.exif.exifIfd['DateTimeOriginal'] = img.IfdValueAscii(exifDateTime);
  }
  if (exifOffset != null) {
    image.exif.exifIfd['OffsetTimeOriginal'] = img.IfdValueAscii(exifOffset);
  }
  if (lat != null && lon != null) {
    image.exif.gpsIfd[0x0001] = img.IfdValueAscii(lat >= 0 ? 'N' : 'S');
    final absLat = lat.abs();
    final latDeg = absLat.floor();
    final latMinFull = (absLat - latDeg) * 60.0;
    final latMin = latMinFull.floor();
    final latSecHundredths = ((latMinFull - latMin) * 60.0 * 100).round();
    image.exif.gpsIfd[0x0002] = img.IfdValueRational(latDeg, 1)
      ..value.add(img.IfdValueRational(latMin, 1).value.first)
      ..value.add(img.IfdValueRational(latSecHundredths, 100).value.first);

    image.exif.gpsIfd[0x0003] = img.IfdValueAscii(lon >= 0 ? 'E' : 'W');
    final absLon = lon.abs();
    final lonDeg = absLon.floor();
    final lonMinFull = (absLon - lonDeg) * 60.0;
    final lonMin = lonMinFull.floor();
    final lonSecHundredths = ((lonMinFull - lonMin) * 60.0 * 100).round();
    image.exif.gpsIfd[0x0004] = img.IfdValueRational(lonDeg, 1)
      ..value.add(img.IfdValueRational(lonMin, 1).value.first)
      ..value.add(img.IfdValueRational(lonSecHundredths, 100).value.first);
  }

  return img.encodeJpg(image, quality: 88);
}

void main() {
  final startedAt = DateTime.utc(2026, 8, 15, 8, 0, 0);
  final endedAt = DateTime.utc(2026, 8, 15, 12, 0, 0);
  final track = const <Geographic>[
    Geographic(lat: 45.4000, lon: 25.4500),
    Geographic(lat: 45.4200, lon: 25.4500),
    Geographic(lat: 45.4458, lon: 25.4563),
  ];

  final cases = <({
    String description,
    String? exifDate,
    String? exifOffset,
    double? lat,
    double? lon,
    bool expectedMatch,
  })>[
    (
      description: 'inside hike time and right on track -> selected',
      exifDate: '2026:08:15 10:15:00',
      exifOffset: '+00:00',
      lat: 45.4100,
      lon: 25.4500,
      expectedMatch: true,
    ),
    (
      description: '9 minutes before startedAt (within -10m grace) and 300m off track -> selected',
      exifDate: '2026:08:15 07:51:00',
      exifOffset: '+00:00',
      lat: 45.4000,
      lon: 25.4538, // ~297 m east
      expectedMatch: true,
    ),
    (
      description: '9 minutes after endedAt (within +10m grace) -> selected',
      exifDate: '2026:08:15 12:09:00',
      exifOffset: '+00:00',
      lat: 45.4458,
      lon: 25.4563,
      expectedMatch: true,
    ),
    (
      description: '15 minutes before startedAt -> rejected',
      exifDate: '2026:08:15 07:45:00',
      exifOffset: '+00:00',
      lat: 45.4000,
      lon: 25.4500,
      expectedMatch: false,
    ),
    (
      description: '15 minutes after endedAt -> rejected',
      exifDate: '2026:08:15 12:15:00',
      exifOffset: '+00:00',
      lat: 45.4458,
      lon: 25.4563,
      expectedMatch: false,
    ),
    (
      description: 'inside time window but > 500 m from track -> rejected',
      exifDate: '2026:08:15 10:00:00',
      exifOffset: '+00:00',
      lat: 45.4100,
      lon: 25.4600, // ~780 m east
      expectedMatch: false,
    ),
    (
      description: 'missing GPS coordinates -> rejected',
      exifDate: '2026:08:15 10:00:00',
      exifOffset: '+00:00',
      lat: null,
      lon: null,
      expectedMatch: false,
    ),
    (
      description: 'missing DateTime -> rejected',
      exifDate: null,
      exifOffset: null,
      lat: 45.4100,
      lon: 25.4500,
      expectedMatch: false,
    ),
  ];

  group('photo_window EXIF extraction & window selection table tests', () {
    for (final c in cases) {
      test(c.description, () async {
        final bytes = _buildExifJpeg(
          exifDateTime: c.exifDate,
          exifOffset: c.exifOffset,
          lat: c.lat,
          lon: c.lon,
        );
        final matched = await isPhotoBytesInTourWindow(
          bytes,
          startedAt: startedAt,
          endedAt: endedAt,
          trackPoints: track,
        );
        expect(matched, c.expectedMatch);
      });
    }
  });

  test('selectPhotosInTourWindow returns subset matching both time and track', () async {
    final good = _buildExifJpeg(
      exifDateTime: '2026:08:15 09:30:00',
      exifOffset: '+00:00',
      lat: 45.4200,
      lon: 25.4500,
    );
    final far = _buildExifJpeg(
      exifDateTime: '2026:08:15 09:30:00',
      exifOffset: '+00:00',
      lat: 45.5000,
      lon: 25.6000,
    );
    final selected = await selectPhotosInTourWindow<String>(
      candidates: ['good.jpg', 'far.jpg'],
      readBytes: (item) async => item == 'good.jpg' ? good : far,
      startedAt: startedAt,
      endedAt: endedAt,
      trackPoints: track,
    );
    expect(selected, ['good.jpg']);
  });

  test('stripTourPhotoBytes strips EXIF from multi-hour/old high-res photos', () async {
    final dirty = _buildExifJpeg(
      width: 1600,
      height: 1200,
      exifDateTime: '2025:01:10 14:22:00',
      exifOffset: '+02:00',
      lat: 45.4458,
      lon: 25.4563,
    );
    final pre = await readExifFromBytes(dirty);
    expect(pre.keys.any((k) => k.startsWith('GPS')), isTrue);

    final stripped = await stripTourPhotoBytes(dirty);
    final post = await readExifFromBytes(stripped);
    expect(
      post.keys.where((k) => k.startsWith('GPS') || k.contains('DateTime')),
      isEmpty,
    );
    final decoded = img.decodeImage(stripped)!;
    expect(decoded.width, 1280);
    expect(decoded.height, 960);
  });
}
