import 'dart:convert';
import 'dart:io';

int _atomicWriteSeq = 0;

File _uniqueTempFile(File target) {
  final seq = ++_atomicWriteSeq;
  final ts = DateTime.now().microsecondsSinceEpoch;
  return File('${target.path}.tmp.$pid.$ts.$seq');
}

/// Atomically writes [contents] to [target] via a unique sibling temp file
/// followed by [File.rename].
///
/// Creates [target]'s parent directory recursively if it does not exist.
/// When [flush] is true (the default), flushes data to disk before renaming.
/// On any write or rename error, removes the temp file on a best-effort basis
/// and rethrows the original error.
Future<void> atomicWriteString(
  File target,
  String contents, {
  bool flush = true,
  Encoding encoding = utf8,
}) async {
  await target.parent.create(recursive: true);
  final tmp = _uniqueTempFile(target);
  try {
    await tmp.writeAsString(contents, flush: flush, encoding: encoding);
    await tmp.rename(target.path);
  } catch (_) {
    await _deleteQuietly(tmp);
    rethrow;
  }
}

/// Atomically writes [bytes] to [target] via a unique sibling temp file
/// followed by [File.rename].
///
/// Creates [target]'s parent directory recursively if it does not exist.
/// When [flush] is true (the default), flushes data to disk before renaming.
/// On any write or rename error, removes the temp file on a best-effort basis
/// and rethrows the original error.
Future<void> atomicWriteBytes(
  File target,
  List<int> bytes, {
  bool flush = true,
}) async {
  await target.parent.create(recursive: true);
  final tmp = _uniqueTempFile(target);
  try {
    await tmp.writeAsBytes(bytes, flush: flush);
    await tmp.rename(target.path);
  } catch (_) {
    await _deleteQuietly(tmp);
    rethrow;
  }
}

Future<void> _deleteQuietly(File file) async {
  try {
    if (await file.exists()) {
      await file.delete();
    }
  } catch (_) {}
}
