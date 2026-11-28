import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:hiiko/services/navigation/nav_session_persistence.dart'
    show navSessionIssueSink;
import 'package:hiiko/util/connectivity.dart';
import 'package:hiiko/util/io/atomic_write.dart';

/// Lifetime of a server group after its last create/join/ping
/// (`groupDefaultTTL` in db/routes/trail_live_groups.go). Offline Bluetooth
/// groups get the same lifetime from their first save.
const Duration kGroupTtl = Duration(hours: 12);

final RegExp _kCodeRe = RegExp(r'^[A-HJ-NP-Z2-9]{6}([A-HJ-NP-Z2-9]{2})?$');
final RegExp _kMemberIdRe = RegExp(r'^[0-9a-f]{12}$');
final RegExp _kTrailIdRe = RegExp(r'^[A-Za-z0-9_-]{1,64}$');

/// The group this phone is in, as saved in `group_session.json` (contract C-9).
class StoredGroupSession {
  const StoredGroupSession({
    required this.code,
    required this.selfMemberId,
    required this.trailId,
    required this.isOfflineBleGroup,
    required this.displayName,
    required this.expiresAt,
    required this.savedAt,
  });

  final String code;
  final String selfMemberId;
  final String? trailId;
  final bool isOfflineBleGroup;
  final String displayName;
  final DateTime expiresAt; // UTC
  final DateTime savedAt; // UTC

  Map<String, Object?> toJson() => <String, Object?>{
    'v': 1,
    'code': code,
    'selfMemberId': selfMemberId,
    'trailId': trailId,
    'isOfflineBleGroup': isOfflineBleGroup,
    'displayName': displayName,
    'expiresAt': expiresAt.toUtc().toIso8601String(),
    'savedAt': savedAt.toUtc().toIso8601String(),
  };

  /// Returns null for anything that is not a valid saved group.
  static StoredGroupSession? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final code = raw['code'];
    if (code is! String || !_kCodeRe.hasMatch(code)) return null;
    final selfId = raw['selfMemberId'];
    if (selfId is! String || !_kMemberIdRe.hasMatch(selfId)) return null;
    final trailId = raw['trailId'];
    if (trailId != null &&
        (trailId is! String || !_kTrailIdRe.hasMatch(trailId))) {
      return null;
    }
    final offline = raw['isOfflineBleGroup'];
    if (offline is! bool) return null;
    final rawName = raw['displayName'];
    if (rawName is! String) return null;
    final name = rawName.trim();
    if (name.isEmpty || name.runes.length > 24) return null;
    final expiresAt = _parseUtc(raw['expiresAt']);
    final savedAt = _parseUtc(raw['savedAt']);
    if (expiresAt == null || savedAt == null) return null;
    if (expiresAt.isBefore(savedAt)) return null;
    if (expiresAt.difference(savedAt) > kGroupTtl + const Duration(hours: 1)) {
      return null;
    }
    return StoredGroupSession(
      code: code,
      selfMemberId: selfId,
      trailId: trailId as String?,
      isOfflineBleGroup: offline,
      displayName: name,
      expiresAt: expiresAt,
      savedAt: savedAt,
    );
  }

  static DateTime? _parseUtc(Object? value) {
    if (value is! String) return null;
    final parsed = DateTime.tryParse(value);
    if (parsed == null) return null;
    final utc = parsed.toUtc();
    if (utc.year < 2020 || utc.year > 2100) return null;
    return utc;
  }
}

/// Why a group call failed, as far as the UI cares.
enum GroupErrorKind {
  /// Nothing (working) answered: no signal, timeout, 5xx, 408, 429.
  network,

  /// 404: the code has no active group on the server.
  expired,

  /// 400: the server refused the code.
  invalidCode,

  /// Anything else (401/403/409/parse errors).
  other,
}

class GroupActionException implements Exception {
  const GroupActionException(this.kind);
  final GroupErrorKind kind;

  @override
  String toString() => 'GroupActionException($kind)';
}

GroupErrorKind classifyGroupError(Object error) {
  if (error is GroupActionException) return error.kind;
  if (error is DioException) {
    if (isConnectionFailure(error)) return GroupErrorKind.network;
    if (error.type == DioExceptionType.sendTimeout ||
        error.type == DioExceptionType.receiveTimeout) {
      return GroupErrorKind.network;
    }
    final status = error.response?.statusCode;
    if (status == 404) return GroupErrorKind.expired;
    if (status == 400) return GroupErrorKind.invalidCode;
    if (status != null && (status >= 500 || status == 408 || status == 429)) {
      return GroupErrorKind.network;
    }
    return GroupErrorKind.other;
  }
  if (error is SocketException ||
      error is TimeoutException ||
      error is HttpException) {
    return GroupErrorKind.network;
  }
  return GroupErrorKind.other;
}

/// Saves the current group (and the last group the user left) as small JSON
/// files in the app documents directory. Every write is atomic (write
/// `<name>.tmp`, then rename) and all operations run one after another, so a
/// `clear` issued after a `save` always wins. Never throws.
class GroupSessionStore {
  GroupSessionStore({Future<Directory> Function()? directory})
    : _directory = directory ?? getApplicationDocumentsDirectory;

  factory GroupSessionStore.forDirectory(Directory dir) =>
      GroupSessionStore(directory: () async => dir);

  static const String fileName = 'group_session.json';
  static const String lastLeftFileName = 'group_session_last.json';

  final Future<Directory> Function() _directory;
  Future<void> _tail = Future<void>.value();

  Future<StoredGroupSession?> load() => _serial(() => _read(fileName));
  Future<void> save(StoredGroupSession session) =>
      _serial(() => _write(fileName, session));
  Future<void> clear() => _serial(() => _delete(fileName));

  Future<StoredGroupSession?> loadLastLeft() =>
      _serial(() => _read(lastLeftFileName));
  Future<void> saveLastLeft(StoredGroupSession session) =>
      _serial(() => _write(lastLeftFileName, session));
  Future<void> clearLastLeft() => _serial(() => _delete(lastLeftFileName));

  Future<T> _serial<T>(Future<T> Function() op) {
    final completer = Completer<T>();
    _tail = _tail.then((_) async {
      try {
        completer.complete(await op());
      } catch (e, st) {
        completer.completeError(e, st);
      }
    });
    return completer.future;
  }

  Future<File?> _file(String name) async {
    try {
      final dir = await _directory();
      return File(p.join(dir.path, name));
    } catch (_) {
      return null;
    }
  }

  Future<StoredGroupSession?> _read(String name) async {
    final file = await _file(name);
    if (file == null) return null;
    try {
      if (!await file.exists()) return null;
      final parsed = StoredGroupSession.fromJson(
        jsonDecode(await file.readAsString()),
      );
      if (parsed == null) {
        _reportDropped(name);
        await _deleteFile(file);
      }
      return parsed;
    } catch (_) {
      _reportDropped(name);
      await _deleteFile(file);
      return null;
    }
  }

  /// C7 bullet 4 (G3 note 8): an invalid saved group is dropped and logged.
  static void _reportDropped(String name) {
    try {
      navSessionIssueSink(
        'bad_session',
        '$name dropped invalid values',
        const <String, Object?>{'dropped': 1},
      );
    } catch (_) {}
  }

  Future<void> _write(String name, StoredGroupSession session) async {
    final json = session.toJson();
    if (StoredGroupSession.fromJson(json) == null) return;
    final file = await _file(name);
    if (file == null) return;
    try {
      await atomicWriteString(file, jsonEncode(json));
    } catch (_) {
      // Best effort: worst case the group is not restored after a crash.
    }
  }

  Future<void> _delete(String name) async {
    final file = await _file(name);
    if (file != null) await _deleteFile(file);
  }

  static Future<void> _deleteFile(File file) async {
    try {
      if (await file.exists()) await file.delete();
    } catch (_) {}
  }
}
