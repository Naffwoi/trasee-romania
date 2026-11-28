import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/provider/trail/tour_publish_provider.dart';

void main() {
  test('photo whose EXIF strip fails is excluded, never the raw original',
      () async {
    final dir = await Directory.systemTemp.createTemp('photo_privacy_');
    addTearDown(() => dir.delete(recursive: true));
    final bad = File('${dir.path}/heic_like.jpg')
      ..writeAsBytesSync([1, 2, 3, 4]);
    final res = await sanitizePhotoFilesToTemp([bad.path]);
    addTearDown(res.cleanup);
    expect(res.paths, isEmpty);
    expect(res.paths, isNot(contains(bad.path)));
  });
}
