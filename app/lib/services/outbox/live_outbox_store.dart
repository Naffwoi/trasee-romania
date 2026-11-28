import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:hiiko/util/io/atomic_write.dart';

/// Supported item categories persisted in [LiveOutboxStore].
enum LiveOutboxKind {
  report,
  vote,
  trailEdit,
  summitLog,
  review,
  startPhoto;

  String get wireValue => switch (this) {
    LiveOutboxKind.report => 'report',
    LiveOutboxKind.vote => 'vote',
    LiveOutboxKind.trailEdit => 'trail_edit',
    LiveOutboxKind.summitLog => 'summit_log',
    LiveOutboxKind.review => 'review',
    LiveOutboxKind.startPhoto => 'start_photo',
  };

  static LiveOutboxKind? fromWire(Object? raw) => switch (raw?.toString()) {
    'report' => LiveOutboxKind.report,
    'vote' => LiveOutboxKind.vote,
    'trail_edit' => LiveOutboxKind.trailEdit,
    'summit_log' => LiveOutboxKind.summitLog,
    'review' => LiveOutboxKind.review,
    'start_photo' => LiveOutboxKind.startPhoto,
    _ => null,
  };

  /// Expiry window per D11: reports expire after 2h, votes after 24h,
  /// and trail edits / summit logs / reviews / start photos never expire.
  Duration? get ttl => switch (this) {
    LiveOutboxKind.report => LiveOutboxStore.reportTtl,
    LiveOutboxKind.vote => LiveOutboxStore.voteTtl,
    LiveOutboxKind.trailEdit => null,
    LiveOutboxKind.summitLog => null,
    LiveOutboxKind.review => null,
    LiveOutboxKind.startPhoto => null,
  };
}

/// Lifecycle state of an outbox item.
enum LiveOutboxItemState {
  pending,
  conflict;

  String get wireValue => switch (this) {
    LiveOutboxItemState.pending => 'pending',
    LiveOutboxItemState.conflict => 'conflict',
  };

  static LiveOutboxItemState fromWire(Object? raw) => switch (raw?.toString()) {
    'conflict' => LiveOutboxItemState.conflict,
    _ => LiveOutboxItemState.pending,
  };
}

/// Single persisted entry in [LiveOutboxStore].
class LiveOutboxItem {
  const LiveOutboxItem({
    required this.id,
    required this.kind,
    required this.payload,
    this.files = const <String>[],
    required this.createdAt,
    this.attempts = 0,
    required this.nextAttemptAt,
    this.state = LiveOutboxItemState.pending,
    this.serverRecord,
    this.ownerUserId,
  });

  final String id;
  final LiveOutboxKind kind;
  final Map<String, dynamic> payload;
  final List<String> files;
  final DateTime createdAt;
  final int attempts;
  final DateTime nextAttemptAt;
  final LiveOutboxItemState state;
  final Map<String, dynamic>? serverRecord;

  /// Id of the signed-in user who queued this item (`null` for a guest or an
  /// item queued before owners were recorded). A flush under a different
  /// account drops the item instead of sending it as someone else.
  final String? ownerUserId;

  Duration? get ttl => kind.ttl;

  bool isExpiredAt(DateTime now) {
    final limit = ttl;
    if (limit == null) return false;
    final utcNow = now.toUtc();
    final utcCreated = createdAt.toUtc();
    if (utcNow.isBefore(utcCreated)) return false;
    return !utcNow.isBefore(utcCreated.add(limit));
  }

  bool isDueAt(DateTime now) {
    if (state != LiveOutboxItemState.pending) return false;
    return !now.toUtc().isBefore(nextAttemptAt.toUtc());
  }

  LiveOutboxItem copyWith({
    String? id,
    LiveOutboxKind? kind,
    Map<String, dynamic>? payload,
    List<String>? files,
    DateTime? createdAt,
    int? attempts,
    DateTime? nextAttemptAt,
    LiveOutboxItemState? state,
    Map<String, dynamic>? serverRecord,
    bool clearServerRecord = false,
    String? ownerUserId,
  }) {
    return LiveOutboxItem(
      id: id ?? this.id,
      kind: kind ?? this.kind,
      payload: payload ?? this.payload,
      files: files ?? this.files,
      createdAt: createdAt ?? this.createdAt,
      attempts: attempts ?? this.attempts,
      nextAttemptAt: nextAttemptAt ?? this.nextAttemptAt,
      state: state ?? this.state,
      serverRecord: clearServerRecord
          ? null
          : (serverRecord ?? this.serverRecord),
      ownerUserId: ownerUserId ?? this.ownerUserId,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'kind': kind.wireValue,
      'payload': payload,
      'files': files,
      'createdAt': createdAt.toUtc().toIso8601String(),
      'attempts': attempts,
      'nextAttemptAt': nextAttemptAt.toUtc().toIso8601String(),
      'state': state.wireValue,
      if (serverRecord != null) 'serverRecord': serverRecord,
      if (ownerUserId != null) 'ownerUserId': ownerUserId,
    };
  }

  static LiveOutboxItem? tryFromJson(Map<String, dynamic> json) {
    final id = json['id']?.toString().trim() ?? '';
    if (id.isEmpty) return null;

    final kind = LiveOutboxKind.fromWire(json['kind']);
    if (kind == null) return null;

    final rawPayload = json['payload'];
    if (rawPayload is! Map) return null;
    final payload = Map<String, dynamic>.from(rawPayload);

    final files = <String>[];
    final rawFiles = json['files'];
    if (rawFiles is List) {
      for (final f in rawFiles) {
        final text = f?.toString() ?? '';
        if (text.isNotEmpty) files.add(text);
      }
    }

    final createdRaw = json['createdAt']?.toString();
    final createdAt = createdRaw == null
        ? null
        : DateTime.tryParse(createdRaw)?.toUtc();
    if (createdAt == null) return null;

    final nextRaw = json['nextAttemptAt']?.toString();
    final nextAttemptAt =
        (nextRaw == null ? null : DateTime.tryParse(nextRaw)?.toUtc()) ??
        createdAt;

    final rawAttempts = json['attempts'];
    final attempts = rawAttempts is int
        ? rawAttempts
        : (rawAttempts is num ? rawAttempts.toInt() : 0);

    final state = LiveOutboxItemState.fromWire(json['state']);

    Map<String, dynamic>? serverRecord;
    final rawServer = json['serverRecord'];
    if (rawServer is Map) {
      serverRecord = Map<String, dynamic>.from(rawServer);
    }

    final rawOwner = json['ownerUserId']?.toString().trim();

    return LiveOutboxItem(
      id: id,
      kind: kind,
      payload: payload,
      files: List<String>.unmodifiable(files),
      createdAt: createdAt,
      attempts: attempts < 0 ? 0 : attempts,
      nextAttemptAt: nextAttemptAt,
      state: state,
      serverRecord: serverRecord,
      ownerUserId: (rawOwner == null || rawOwner.isEmpty) ? null : rawOwner,
    );
  }
}

/// Generates a random 24-character hex identifier for outbox items.
String generateLiveOutboxItemId({math.Random? random}) {
  final rng = random ?? math.Random.secure();
  final sb = StringBuffer();
  for (var i = 0; i < 12; i++) {
    sb.write(rng.nextInt(256).toRadixString(16).padLeft(2, '0'));
  }
  return sb.toString();
}

/// Persistent atomic JSON file store for generic live/offline actions
/// (`report`, `vote`, `trail_edit`) in
/// `<ApplicationSupportDirectory>/hiiko_live_outbox.json`.
///
/// Mirrors the atomic temp-file + rename & corrupt-file quarantine pattern of
/// `SosOutboxAndRelayStore`, while keeping all mutations serialized so
/// concurrent `add` + `flush` operations never clobber one another.
class LiveOutboxStore {
  LiveOutboxStore({
    File? customFile,
    Directory? customFilesDir,
    Future<Directory> Function()? directoryProvider,
    DateTime Function()? now,
  }) : _customFile = customFile,
       _customFilesDir = customFilesDir,
       _directoryProvider = directoryProvider ?? getApplicationSupportDirectory,
       _now = now ?? _defaultNow;

  static const String fileName = 'hiiko_live_outbox.json';
  static const String filesDirName = 'hiiko_live_outbox_files';

  static const Duration reportTtl = Duration(hours: 2);
  static const Duration voteTtl = Duration(hours: 24);

  final File? _customFile;
  final Directory? _customFilesDir;
  final Future<Directory> Function() _directoryProvider;
  final DateTime Function() _now;

  final List<LiveOutboxItem> _items = <LiveOutboxItem>[];
  bool _loaded = false;
  bool _readFailed = false;
  File? _knownFile;
  Directory? _knownFilesDir;

  // Serializes every load/mutation/persist operation in FIFO order.
  Future<void> _opQueue = Future<void>.value();

  static DateTime _defaultNow() => DateTime.now().toUtc();

  DateTime _utcNow() => _now().toUtc();

  List<LiveOutboxItem> get cachedItems =>
      List<LiveOutboxItem>.unmodifiable(_items);

  Future<T> _serialized<T>(Future<T> Function() action) {
    final completer = Completer<T>();
    _opQueue = _opQueue.then((_) async {
      try {
        completer.complete(await action());
      } catch (e, st) {
        completer.completeError(e, st);
      }
    });
    return completer.future;
  }

  /// Ensures disk state is loaded, prunes expired items, and returns an
  /// immutable snapshot of current items.
  Future<List<LiveOutboxItem>> loadItems() => _serialized(() async {
    await _ensureLoadedLocked();
    final removedFiles = _pruneExpiredLocked();
    if (removedFiles.isNotEmpty) {
      await _persistLocked();
      await deleteOutboxFiles(removedFiles);
    }
    return List<LiveOutboxItem>.unmodifiable(_items);
  });

  /// Appends [item] (or replaces an existing item with the same id) and
  /// atomically persists to disk.
  Future<LiveOutboxItem> add(LiveOutboxItem item) => _serialized(() async {
    await _ensureLoadedLocked();
    final removedFiles = _pruneExpiredLocked();
    final idx = _items.indexWhere((e) => e.id == item.id);
    if (idx >= 0) {
      _items[idx] = item;
    } else {
      _items.add(item);
    }
    await _persistLocked();
    if (removedFiles.isNotEmpty) {
      await deleteOutboxFiles(removedFiles);
    }
    return item;
  });

  /// Transforms the item with [id] in place and atomically persists.
  /// Returns the updated item, or `null` if [id] is no longer present.
  Future<LiveOutboxItem?> update(
    String id,
    LiveOutboxItem Function(LiveOutboxItem current) transform,
  ) => _serialized(() async {
    await _ensureLoadedLocked();
    final idx = _items.indexWhere((e) => e.id == id);
    if (idx < 0) return null;
    final updated = transform(_items[idx]);
    _items[idx] = updated;
    await _persistLocked();
    return updated;
  });

  /// Removes the item with [id] and atomically persists.
  /// When [deleteFiles] is true, deletes any copied files attached to the item.
  Future<LiveOutboxItem?> remove(String id, {bool deleteFiles = false}) =>
      _serialized(() async {
        await _ensureLoadedLocked();
        final idx = _items.indexWhere((e) => e.id == id);
        if (idx < 0) return null;
        final removed = _items.removeAt(idx);
        await _persistLocked();
        if (deleteFiles && removed.files.isNotEmpty) {
          await deleteOutboxFiles(removed.files);
        }
        return removed;
      });

  /// Removes expired items per D11 and deletes their copied files.
  Future<int> pruneExpired() => _serialized(() async {
    await _ensureLoadedLocked();
    final before = _items.length;
    final removedFiles = _pruneExpiredLocked();
    final removedCount = before - _items.length;
    if (removedCount > 0) {
      await _persistLocked();
      if (removedFiles.isNotEmpty) {
        await deleteOutboxFiles(removedFiles);
      }
    }
    return removedCount;
  });

  /// Clears all items from the store (mainly for tests or explicit reset).
  Future<void> clear({bool deleteFiles = true}) => _serialized(() async {
    await _ensureLoadedLocked();
    final files = <String>[for (final item in _items) ...item.files];
    _items.clear();
    await _persistLocked();
    if (deleteFiles && files.isNotEmpty) {
      await deleteOutboxFiles(files);
    }
  });

  /// Writes [bytes] into the dedicated outbox files directory and returns the
  /// absolute path, or `null` when file storage is unavailable (e.g. Web).
  Future<String?> writeBytesToOutbox(
    Uint8List bytes, {
    required String extension,
  }) async {
    final dir = await _resolveFilesDir();
    if (dir == null) return null;
    final safeExt = extension.startsWith('.') ? extension : '.$extension';
    final name = '${generateLiveOutboxItemId()}$safeExt';
    final target = File(p.join(dir.path, name));
    await atomicWriteBytes(target, bytes);
    return target.path;
  }

  /// Copies [source] into the dedicated outbox files directory so the queued
  /// edit/report remains valid even if the OS evicts the picker cache.
  Future<String?> copyFileToOutbox(File source, {String? hintName}) async {
    if (!await source.exists()) return null;
    final dir = await _resolveFilesDir();
    if (dir == null) return null;
    await dir.create(recursive: true);
    final rawBase = p.basename(hintName ?? source.path);
    final sanitized = rawBase.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    final fileName =
        '${generateLiveOutboxItemId()}_${sanitized.isEmpty ? 'file' : sanitized}';
    final target = File(p.join(dir.path, fileName));
    final tmp = File('${target.path}.tmp');
    await source.copy(tmp.path);
    await tmp.rename(target.path);
    return target.path;
  }

  /// Best-effort deletion of copied outbox files.
  Future<void> deleteOutboxFiles(Iterable<String> paths) async {
    for (final path in paths) {
      if (path.isEmpty) continue;
      try {
        final f = File(path);
        if (await f.exists()) {
          await f.delete();
        }
      } catch (e) {
        debugPrint('LiveOutboxStore: failed to delete outbox file "$path": $e');
      }
    }
  }

  Future<File?> _resolveFile() async {
    final explicit = _customFile;
    if (explicit != null) return explicit;
    final cached = _knownFile;
    if (cached != null) return cached;
    if (kIsWeb) return null;
    try {
      final dir = await _directoryProvider();
      return _knownFile = File(p.join(dir.path, fileName));
    } catch (_) {
      return null;
    }
  }

  Future<Directory?> _resolveFilesDir() async {
    final explicit = _customFilesDir;
    if (explicit != null) return explicit;
    final cached = _knownFilesDir;
    if (cached != null) return cached;
    if (kIsWeb) return null;
    final customFile = _customFile;
    if (customFile != null) {
      return _knownFilesDir = Directory(
        p.join(customFile.parent.path, filesDirName),
      );
    }
    try {
      final dir = await _directoryProvider();
      return _knownFilesDir = Directory(p.join(dir.path, filesDirName));
    } catch (_) {
      return null;
    }
  }

  Future<void> _ensureLoadedLocked() async {
    if (_loaded) return;
    final ok = await _loadFromDiskLocked();
    _readFailed = !ok;
    if (ok) {
      _loaded = true;
    }
  }

  Future<bool> _loadFromDiskLocked() async {
    try {
      final file = await _resolveFile();
      if (file == null || !await file.exists()) {
        return true;
      }

      List<int>? bytes;
      Object? readError;
      for (var attempt = 0; attempt < 3 && bytes == null; attempt++) {
        try {
          bytes = await file.readAsBytes();
        } catch (e) {
          readError = e;
          await Future<void>.delayed(const Duration(milliseconds: 25));
        }
      }
      if (bytes == null) {
        debugPrint(
          'LiveOutboxStore: outbox unreadable for now, will retry — $readError',
        );
        return false;
      }

      final String raw;
      try {
        raw = utf8.decode(bytes).trim();
      } catch (e) {
        await _quarantine(file, e, move: true);
        return true;
      }
      if (raw.isEmpty) return true;

      Map<String, dynamic> map;
      try {
        final decoded = jsonDecode(raw);
        if (decoded is! Map) throw const FormatException('not a JSON object');
        map = Map<String, dynamic>.from(decoded);
      } catch (e) {
        await _quarantine(file, e, move: true);
        return true;
      }

      final rawItems = map['items'];
      if (rawItems != null && rawItems is! List) {
        await _quarantine(
          file,
          const FormatException('items is not a list'),
          move: true,
        );
        return true;
      }

      final parsed = <LiveOutboxItem>[];
      var hadPartialError = false;
      if (rawItems is List) {
        for (final entry in rawItems) {
          LiveOutboxItem? item;
          if (entry is Map) {
            try {
              item = LiveOutboxItem.tryFromJson(
                Map<String, dynamic>.from(entry),
              );
            } catch (_) {}
          }
          if (item != null) {
            parsed.add(item);
          } else {
            hadPartialError = true;
          }
        }
      }

      // Preserve any in-memory additions that arrived while disk was unreadable.
      final memById = <String, LiveOutboxItem>{
        for (final item in _items) item.id: item,
      };
      _items
        ..clear()
        ..addAll(parsed);
      for (final mem in memById.values) {
        final idx = _items.indexWhere((e) => e.id == mem.id);
        if (idx >= 0) {
          _items[idx] = mem;
        } else {
          _items.add(mem);
        }
      }

      if (hadPartialError) {
        await _quarantine(
          file,
          const FormatException('malformed outbox entry'),
          move: false,
        );
      }
      return true;
    } catch (e) {
      debugPrint('LiveOutboxStore: failed to read outbox — $e');
      return true;
    }
  }

  List<String> _pruneExpiredLocked() {
    final now = _utcNow();
    final removedFiles = <String>[];
    _items.removeWhere((item) {
      if (!item.isExpiredAt(now)) return false;
      removedFiles.addAll(item.files);
      return true;
    });
    return removedFiles;
  }

  Future<void> _persistLocked() async {
    if (_readFailed) return;
    final file = await _resolveFile();
    if (file == null) return;
    try {
      final payload = jsonEncode(<String, dynamic>{
        'version': 1,
        'items': _items.map((e) => e.toJson()).toList(growable: false),
      });
      await atomicWriteString(file, payload);
    } catch (e) {
      debugPrint('LiveOutboxStore: failed to persist outbox — $e');
    }
  }

  Future<void> _quarantine(File file, Object why, {required bool move}) async {
    try {
      var target = File('${file.path}.corrupt');
      if (await target.exists()) {
        target = File(
          '${file.path}.corrupt.${DateTime.now().millisecondsSinceEpoch}',
        );
      }
      if (move) {
        try {
          await file.rename(target.path);
        } catch (_) {
          await file.copy(target.path);
          await file.delete();
        }
      } else {
        await file.copy(target.path);
      }
      debugPrint(
        'LiveOutboxStore: outbox ${move ? 'unreadable' : 'partly unreadable'} '
        '($why), kept as ${target.path}',
      );
    } catch (e) {
      debugPrint('LiveOutboxStore: could not quarantine corrupt file — $e');
    }
  }
}
