import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:hiiko/routes/trail_create_screen.dart';

class _FakeImagePicker extends ImagePicker {
  double? capturedMaxWidth;
  int? capturedImageQuality;
  int callCount = 0;

  @override
  Future<List<XFile>> pickMultiImage({
    double? maxWidth,
    double? maxHeight,
    int? imageQuality,
    int? limit,
    bool requestFullMetadata = true,
  }) async {
    callCount++;
    capturedMaxWidth = maxWidth;
    capturedImageQuality = imageQuality;
    return const <XFile>[];
  }
}

void main() {
  test(
    'P3: pickTrailWaypointPhotos passes maxWidth: 2560 and imageQuality: 85',
    () async {
      final picker = _FakeImagePicker();
      final result = await pickTrailWaypointPhotos(picker: picker);

      expect(result, isEmpty);
      expect(picker.callCount, 1);
      expect(picker.capturedMaxWidth, 2560);
      expect(picker.capturedImageQuality, 85);
    },
  );
}
