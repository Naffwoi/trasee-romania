import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:hiiko/util/io/atomic_write.dart';

/// User pace calibration tiers used in route planning, sunset checks, and
/// initial EMA prior during live navigation.
enum FitnessPaceLevel {
  relaxed(1.28, 0.78),
  steady(1.11, 0.90),
  moderate(1.00, 1.00),
  fast(0.88, 1.14),
  veryFast(0.78, 1.28);

  const FitnessPaceLevel(this.durationMultiplier, this.speedMultiplier);

  /// Multiplier applied to baseline walking duration.
  final double durationMultiplier;

  /// Inverse speed multiplier relative to baseline pace.
  final double speedMultiplier;
}

/// Swiss Alpine Club (SAC) hiking technical scale (`T1`..`T6`).
enum SacHikingGrade {
  t1,
  t2,
  t3,
  t4,
  t5,
  t6;

  /// Valhalla `max_hiking_difficulty` integer value (`1`..`6`).
  int get valhallaDifficulty => index + 1;

  /// Uppercase short code (`T1`..`T6`).
  String get code => name.toUpperCase();
}

/// Screen behavior policy while active navigation is running.
enum ScreenTimeoutMode { keepOn, systemDefault, wakeForTurns }

/// Auto-drawer behavior when approaching or riding a climb segment.
enum ClimbsAutoSwitchMode { off, climbsOnly, both }

/// User-selected sport / snow mode for recording, calorie math, and recap (`CK-1`).
enum ActivitySportMode {
  hiking,
  skiTouring,
  alpineSki,
  snowboard,
  snowshoe;

  bool get isWinterSnow => this != ActivitySportMode.hiking;

  /// Wire value persisted on `summit_logs.activity_type` (`RD12-1`).
  String get apiActivityType => switch (this) {
    ActivitySportMode.hiking => 'hike',
    ActivitySportMode.skiTouring => 'ski_touring',
    ActivitySportMode.alpineSki || ActivitySportMode.snowboard => 'resort_ski',
    ActivitySportMode.snowshoe => 'snowshoe',
  };

  /// Parses a wire `activity_type` value into [ActivitySportMode], falling
  /// back to [ActivitySportMode.hiking] for null, empty, or unknown values.
  static ActivitySportMode fromApiActivityType(String? raw) =>
      switch (raw?.trim().toLowerCase()) {
        'ski_touring' => ActivitySportMode.skiTouring,
        'resort_ski' => ActivitySportMode.alpineSki,
        'snowshoe' => ActivitySportMode.snowshoe,
        _ => ActivitySportMode.hiking,
      };
}

/// Network policy for silent background offline region/massif updates (`CK-1`, `DK-13`).
enum OfflineAutoUpdatePolicy { wifiOnly, wifiAndCellular, manual }

T _parseEnum<T extends Enum>(List<T> values, Object? raw, T fallback) {
  if (raw is String) {
    for (final v in values) {
      if (v.name == raw) return v;
    }
  }
  return fallback;
}

T? _parseNullableEnum<T extends Enum>(List<T> values, Object? raw) {
  if (raw is String) {
    for (final v in values) {
      if (v.name == raw) return v;
    }
  }
  return null;
}

/// User preferences for outdoor features across Waves I1-I4 and Wave J
/// (voice coaching, sun mode, compass calibration, offline downloads,
/// calorie estimation, fitness pace, SAC cap, screen timeout, climbs drawer).
class SmartOutdoorPrefs {
  const SmartOutdoorPrefs({
    this.sunModeEnabled = false,
    this.voiceCoachEnabled = false,
    this.voiceMinIntervalSeconds = 20,
    this.voiceAnnounceMarkings = true,
    this.peakFinderCompassOffsetDeg,
    this.wifiAutoDownloadSaved = false,
    this.userWeightKg = 75.0,
    this.packWeightKg = 6.0,
    this.fitnessPaceLevel = FitnessPaceLevel.moderate,
    this.maxSacGrade,
    this.avoidSteepHills = false,
    this.screenTimeoutMode = ScreenTimeoutMode.systemDefault,
    this.climbsAutoSwitchMode = ClimbsAutoSwitchMode.climbsOnly,
    this.offlineIncludeDem = true,
    this.offlineIncludePhotos = false,
    this.offlineIncludeHighlights = true,
    this.preferredSportMode = ActivitySportMode.hiking,
    this.replaySkipPausesAndLifts = true,
    this.offlineAutoUpdatePolicy = OfflineAutoUpdatePolicy.wifiOnly,
    this.offlineLastAutoUpdateAtMs,
  });

  final bool sunModeEnabled;
  final bool voiceCoachEnabled;
  final int voiceMinIntervalSeconds; // default 20
  final bool voiceAnnounceMarkings; // default true
  final double? peakFinderCompassOffsetDeg; // null => uncalibrated
  final bool wifiAutoDownloadSaved; // default false
  final double? userWeightKg; // optional for Pandolf I4-4 (default 75.0)
  final double? packWeightKg; // optional backpack (default 6.0)
  final FitnessPaceLevel fitnessPaceLevel; // default moderate
  final SacHikingGrade? maxSacGrade; // default null (no cap)
  final bool avoidSteepHills; // default false
  final ScreenTimeoutMode screenTimeoutMode; // default systemDefault
  final ClimbsAutoSwitchMode climbsAutoSwitchMode; // default climbsOnly
  final bool offlineIncludeDem; // default true
  final bool offlineIncludePhotos; // default false
  final bool offlineIncludeHighlights; // default true
  final ActivitySportMode preferredSportMode; // default hiking
  final bool replaySkipPausesAndLifts; // default true
  final OfflineAutoUpdatePolicy offlineAutoUpdatePolicy; // default wifiOnly
  final int? offlineLastAutoUpdateAtMs; // default null

  SmartOutdoorPrefs copyWith({
    bool? sunModeEnabled,
    bool? voiceCoachEnabled,
    int? voiceMinIntervalSeconds,
    bool? voiceAnnounceMarkings,
    double? peakFinderCompassOffsetDeg,
    bool clearPeakFinderCompassOffsetDeg = false,
    bool? wifiAutoDownloadSaved,
    double? userWeightKg,
    bool clearUserWeightKg = false,
    double? packWeightKg,
    bool clearPackWeightKg = false,
    FitnessPaceLevel? fitnessPaceLevel,
    SacHikingGrade? maxSacGrade,
    bool clearMaxSacGrade = false,
    bool? avoidSteepHills,
    ScreenTimeoutMode? screenTimeoutMode,
    ClimbsAutoSwitchMode? climbsAutoSwitchMode,
    bool? offlineIncludeDem,
    bool? offlineIncludePhotos,
    bool? offlineIncludeHighlights,
    ActivitySportMode? preferredSportMode,
    bool? replaySkipPausesAndLifts,
    OfflineAutoUpdatePolicy? offlineAutoUpdatePolicy,
    int? offlineLastAutoUpdateAtMs,
    bool clearOfflineLastAutoUpdateAtMs = false,
  }) {
    return SmartOutdoorPrefs(
      sunModeEnabled: sunModeEnabled ?? this.sunModeEnabled,
      voiceCoachEnabled: voiceCoachEnabled ?? this.voiceCoachEnabled,
      voiceMinIntervalSeconds:
          voiceMinIntervalSeconds ?? this.voiceMinIntervalSeconds,
      voiceAnnounceMarkings:
          voiceAnnounceMarkings ?? this.voiceAnnounceMarkings,
      peakFinderCompassOffsetDeg: clearPeakFinderCompassOffsetDeg
          ? null
          : (peakFinderCompassOffsetDeg ?? this.peakFinderCompassOffsetDeg),
      wifiAutoDownloadSaved:
          wifiAutoDownloadSaved ?? this.wifiAutoDownloadSaved,
      userWeightKg:
          clearUserWeightKg ? null : (userWeightKg ?? this.userWeightKg),
      packWeightKg:
          clearPackWeightKg ? null : (packWeightKg ?? this.packWeightKg),
      fitnessPaceLevel: fitnessPaceLevel ?? this.fitnessPaceLevel,
      maxSacGrade: clearMaxSacGrade ? null : (maxSacGrade ?? this.maxSacGrade),
      avoidSteepHills: avoidSteepHills ?? this.avoidSteepHills,
      screenTimeoutMode: screenTimeoutMode ?? this.screenTimeoutMode,
      climbsAutoSwitchMode: climbsAutoSwitchMode ?? this.climbsAutoSwitchMode,
      offlineIncludeDem: offlineIncludeDem ?? this.offlineIncludeDem,
      offlineIncludePhotos: offlineIncludePhotos ?? this.offlineIncludePhotos,
      offlineIncludeHighlights:
          offlineIncludeHighlights ?? this.offlineIncludeHighlights,
      preferredSportMode: preferredSportMode ?? this.preferredSportMode,
      replaySkipPausesAndLifts:
          replaySkipPausesAndLifts ?? this.replaySkipPausesAndLifts,
      offlineAutoUpdatePolicy:
          offlineAutoUpdatePolicy ?? this.offlineAutoUpdatePolicy,
      offlineLastAutoUpdateAtMs: clearOfflineLastAutoUpdateAtMs
          ? null
          : (offlineLastAutoUpdateAtMs ?? this.offlineLastAutoUpdateAtMs),
    );
  }

  Map<String, dynamic> toJson() => {
    'sunModeEnabled': sunModeEnabled,
    'voiceCoachEnabled': voiceCoachEnabled,
    'voiceMinIntervalSeconds': voiceMinIntervalSeconds,
    'voiceAnnounceMarkings': voiceAnnounceMarkings,
    'peakFinderCompassOffsetDeg': peakFinderCompassOffsetDeg,
    'wifiAutoDownloadSaved': wifiAutoDownloadSaved,
    'userWeightKg': userWeightKg,
    'packWeightKg': packWeightKg,
    'fitnessPaceLevel': fitnessPaceLevel.name,
    'maxSacGrade': maxSacGrade?.name,
    'avoidSteepHills': avoidSteepHills,
    'screenTimeoutMode': screenTimeoutMode.name,
    'climbsAutoSwitchMode': climbsAutoSwitchMode.name,
    'offlineIncludeDem': offlineIncludeDem,
    'offlineIncludePhotos': offlineIncludePhotos,
    'offlineIncludeHighlights': offlineIncludeHighlights,
    'preferredSportMode': preferredSportMode.name,
    'replaySkipPausesAndLifts': replaySkipPausesAndLifts,
    'offlineAutoUpdatePolicy': offlineAutoUpdatePolicy.name,
    'offlineLastAutoUpdateAtMs': offlineLastAutoUpdateAtMs,
  };

  factory SmartOutdoorPrefs.fromJson(Map<String, dynamic> json) {
    return SmartOutdoorPrefs(
      sunModeEnabled: json['sunModeEnabled'] as bool? ?? false,
      voiceCoachEnabled: json['voiceCoachEnabled'] as bool? ?? false,
      voiceMinIntervalSeconds:
          (json['voiceMinIntervalSeconds'] as num?)?.toInt() ?? 20,
      voiceAnnounceMarkings: json['voiceAnnounceMarkings'] as bool? ?? true,
      peakFinderCompassOffsetDeg:
          (json['peakFinderCompassOffsetDeg'] as num?)?.toDouble(),
      wifiAutoDownloadSaved: json['wifiAutoDownloadSaved'] as bool? ?? false,
      userWeightKg: json.containsKey('userWeightKg')
          ? (json['userWeightKg'] as num?)?.toDouble()
          : 75.0,
      packWeightKg: json.containsKey('packWeightKg')
          ? (json['packWeightKg'] as num?)?.toDouble()
          : 6.0,
      fitnessPaceLevel: _parseEnum(
        FitnessPaceLevel.values,
        json['fitnessPaceLevel'],
        FitnessPaceLevel.moderate,
      ),
      maxSacGrade: _parseNullableEnum(
        SacHikingGrade.values,
        json['maxSacGrade'],
      ),
      avoidSteepHills: json['avoidSteepHills'] as bool? ?? false,
      screenTimeoutMode: _parseEnum(
        ScreenTimeoutMode.values,
        json['screenTimeoutMode'],
        ScreenTimeoutMode.systemDefault,
      ),
      climbsAutoSwitchMode: _parseEnum(
        ClimbsAutoSwitchMode.values,
        json['climbsAutoSwitchMode'],
        ClimbsAutoSwitchMode.climbsOnly,
      ),
      offlineIncludeDem: json['offlineIncludeDem'] as bool? ?? true,
      offlineIncludePhotos: json['offlineIncludePhotos'] as bool? ?? false,
      offlineIncludeHighlights:
          json['offlineIncludeHighlights'] as bool? ?? true,
      preferredSportMode: _parseEnum(
        ActivitySportMode.values,
        json['preferredSportMode'],
        ActivitySportMode.hiking,
      ),
      replaySkipPausesAndLifts:
          json['replaySkipPausesAndLifts'] as bool? ?? true,
      offlineAutoUpdatePolicy: _parseEnum(
        OfflineAutoUpdatePolicy.values,
        json['offlineAutoUpdatePolicy'],
        OfflineAutoUpdatePolicy.wifiOnly,
      ),
      offlineLastAutoUpdateAtMs:
          (json['offlineLastAutoUpdateAtMs'] as num?)?.toInt(),
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is SmartOutdoorPrefs &&
        other.sunModeEnabled == sunModeEnabled &&
        other.voiceCoachEnabled == voiceCoachEnabled &&
        other.voiceMinIntervalSeconds == voiceMinIntervalSeconds &&
        other.voiceAnnounceMarkings == voiceAnnounceMarkings &&
        other.peakFinderCompassOffsetDeg == peakFinderCompassOffsetDeg &&
        other.wifiAutoDownloadSaved == wifiAutoDownloadSaved &&
        other.userWeightKg == userWeightKg &&
        other.packWeightKg == packWeightKg &&
        other.fitnessPaceLevel == fitnessPaceLevel &&
        other.maxSacGrade == maxSacGrade &&
        other.avoidSteepHills == avoidSteepHills &&
        other.screenTimeoutMode == screenTimeoutMode &&
        other.climbsAutoSwitchMode == climbsAutoSwitchMode &&
        other.offlineIncludeDem == offlineIncludeDem &&
        other.offlineIncludePhotos == offlineIncludePhotos &&
        other.offlineIncludeHighlights == offlineIncludeHighlights &&
        other.preferredSportMode == preferredSportMode &&
        other.replaySkipPausesAndLifts == replaySkipPausesAndLifts &&
        other.offlineAutoUpdatePolicy == offlineAutoUpdatePolicy &&
        other.offlineLastAutoUpdateAtMs == offlineLastAutoUpdateAtMs;
  }

  @override
  int get hashCode => Object.hashAll([
    sunModeEnabled,
    voiceCoachEnabled,
    voiceMinIntervalSeconds,
    voiceAnnounceMarkings,
    peakFinderCompassOffsetDeg,
    wifiAutoDownloadSaved,
    userWeightKg,
    packWeightKg,
    fitnessPaceLevel,
    maxSacGrade,
    avoidSteepHills,
    screenTimeoutMode,
    climbsAutoSwitchMode,
    offlineIncludeDem,
    offlineIncludePhotos,
    offlineIncludeHighlights,
    preferredSportMode,
    replaySkipPausesAndLifts,
    offlineAutoUpdatePolicy,
    offlineLastAutoUpdateAtMs,
  ]);
}

/// Atomic file store for [SmartOutdoorPrefs] in the application support
/// directory (`smart_outdoor_prefs.json`), matching the tmp+rename pattern of
/// `StrideStore`.
class SmartOutdoorPrefsStore {
  SmartOutdoorPrefsStore({
    Future<Directory> Function()? directory,
  }) : _directory = directory ?? getApplicationSupportDirectory;

  static const String fileName = 'smart_outdoor_prefs.json';

  final Future<Directory> Function() _directory;

  // Serializes every load/save/update operation in FIFO order so concurrent
  // read-modify-write callers cannot clobber each other or collide on tmp files.
  Future<void> _opQueue = Future<void>.value();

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

  /// Loads stored preferences, returning [SmartOutdoorPrefs] defaults if the
  /// file is missing, unreadable, or corrupt.
  Future<SmartOutdoorPrefs> load() => _serialized(_loadUnlocked);

  /// Atomically writes [prefs] to disk via temporary file rename.
  Future<void> save(SmartOutdoorPrefs prefs) =>
      _serialized(() => _saveUnlocked(prefs));

  /// Atomically loads the latest on-disk preferences, applies [transform],
  /// writes the result via a unique temporary file rename, and returns the
  /// persisted [SmartOutdoorPrefs].
  Future<SmartOutdoorPrefs> update(
    SmartOutdoorPrefs Function(SmartOutdoorPrefs current) transform,
  ) => _serialized(() async {
    final current = await _loadUnlocked();
    final next = transform(current);
    await _saveUnlocked(next);
    return next;
  });

  Future<SmartOutdoorPrefs> _loadUnlocked() async {
    try {
      final dir = await _directory();
      final file = File('${dir.path}/$fileName');
      if (!await file.exists()) return const SmartOutdoorPrefs();
      final content = await file.readAsString();
      final dynamic decoded = jsonDecode(content);
      if (decoded is! Map) return const SmartOutdoorPrefs();
      return SmartOutdoorPrefs.fromJson(Map<String, dynamic>.from(decoded));
    } catch (_) {
      return const SmartOutdoorPrefs();
    }
  }

  Future<void> _saveUnlocked(SmartOutdoorPrefs prefs) async {
    try {
      final dir = await _directory();
      await atomicWriteString(
        File('${dir.path}/$fileName'),
        jsonEncode(prefs.toJson()),
      );
    } catch (_) {}
  }
}
