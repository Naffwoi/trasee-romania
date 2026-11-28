import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/util/io/atomic_write.dart';

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('atomic_write_test_');
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  List<FileSystemEntity> leftoverTmpFiles(Directory dir) {
    if (!dir.existsSync()) return const <FileSystemEntity>[];
    return dir
        .listSync()
        .where((e) => e.path.contains('.tmp'))
        .toList(growable: false);
  }

  group('atomicWriteString', () {
    test('creates missing parent directories and writes UTF-8 text', () async {
      final target = File('${tempDir.path}/nested/deep/config.json');

      await atomicWriteString(target, '{"ok":true,"label":"Bucegi — 2505m"}');

      expect(await target.exists(), isTrue);
      expect(
        await target.readAsString(),
        '{"ok":true,"label":"Bucegi — 2505m"}',
      );
      expect(leftoverTmpFiles(target.parent), isEmpty);
    });

    test('overwrites existing file atomically with optional flush=false', () async {
      final target = File('${tempDir.path}/state.json');
      await target.writeAsString('old-content');

      await atomicWriteString(target, 'new-content', flush: false);

      expect(await target.readAsString(), 'new-content');
      expect(leftoverTmpFiles(tempDir), isEmpty);
    });

    test('uses unique temp filenames under concurrent writes', () async {
      final target = File('${tempDir.path}/concurrent.txt');
      final payloads = List<String>.generate(
        16,
        (i) => 'payload-$i-${'x' * 512}',
      );

      await Future.wait(
        payloads.map((p) => atomicWriteString(target, p)),
      );

      final finalContent = await target.readAsString();
      expect(payloads, contains(finalContent));
      expect(leftoverTmpFiles(tempDir), isEmpty);
    });

    test('cleans up temp file and rethrows on rename error', () async {
      // Make target path a non-empty directory so POSIX rename fails.
      final targetDir = Directory('${tempDir.path}/blocked_target');
      await targetDir.create(recursive: true);
      await File('${targetDir.path}/keep.txt').writeAsString('occupied');

      await expectLater(
        atomicWriteString(File(targetDir.path), 'should-fail'),
        throwsA(isA<FileSystemException>()),
      );

      expect(leftoverTmpFiles(tempDir), isEmpty);
    });
  });

  group('atomicWriteBytes', () {
    test('creates missing parent directories and writes exact bytes', () async {
      final target = File('${tempDir.path}/tiles/12/34/56.pbf');
      final bytes = utf8.encode('tile-binary-payload-0123456789');

      await atomicWriteBytes(target, bytes);

      expect(await target.exists(), isTrue);
      expect(await target.readAsBytes(), bytes);
      expect(leftoverTmpFiles(target.parent), isEmpty);
    });

    test('supports flush=false and overwrites existing bytes', () async {
      final target = File('${tempDir.path}/cache.bin');
      await target.writeAsBytes(<int>[1, 2, 3]);

      await atomicWriteBytes(target, <int>[9, 8, 7, 6], flush: false);

      expect(await target.readAsBytes(), <int>[9, 8, 7, 6]);
      expect(leftoverTmpFiles(tempDir), isEmpty);
    });

    test('uses unique temp filenames under concurrent writes', () async {
      final target = File('${tempDir.path}/concurrent.bin');
      final payloads = List<List<int>>.generate(
        16,
        (i) => List<int>.filled(1024, i),
      );

      await Future.wait(
        payloads.map((b) => atomicWriteBytes(target, b)),
      );

      final finalBytes = await target.readAsBytes();
      expect(finalBytes.length, 1024);
      expect(finalBytes.every((b) => b == finalBytes.first), isTrue);
      expect(leftoverTmpFiles(tempDir), isEmpty);
    });

    test('cleans up temp file and rethrows on rename error', () async {
      final targetDir = Directory('${tempDir.path}/blocked_bytes_target');
      await targetDir.create(recursive: true);
      await File('${targetDir.path}/keep.bin').writeAsBytes(<int>[42]);

      await expectLater(
        atomicWriteBytes(File(targetDir.path), <int>[1, 2, 3]),
        throwsA(isA<FileSystemException>()),
      );

      expect(leftoverTmpFiles(tempDir), isEmpty);
    });
  });
}
