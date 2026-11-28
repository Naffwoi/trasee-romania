import 'package:flutter/foundation.dart';

/// Community and weather-derived trail surface firmness classification (`K2-1`).
enum SurfaceFirmness {
  powder,
  packed,
  granular,
  icy,
  wet,
  mud;

  String get wireValue => name;

  static SurfaceFirmness? tryFromWire(Object? raw) {
    final value = raw?.toString().trim().toLowerCase() ?? '';
    for (final item in SurfaceFirmness.values) {
      if (item.name == value) return item;
    }
    return null;
  }

  static SurfaceFirmness fromWire(
    Object? raw, {
    SurfaceFirmness fallback = SurfaceFirmness.packed,
  }) {
    return tryFromWire(raw) ?? fallback;
  }
}

/// Fused community + mountain weather surface condition verdict for a trail.
@immutable
class TrailRideVerdict {
  const TrailRideVerdict({
    required this.trailId,
    required this.firmness,
    this.firmnessScores = const <SurfaceFirmness, double>{},
    this.recentVotesCount = 0,
    this.isWeatherEstimated = false,
    this.cramponsRecommended = false,
    this.windHoldRisk = false,
    this.snowDepthCm = 0.0,
    this.updatedAt,
    this.fromCache = false,
    this.isPendingSync = false,
  });

  final String trailId;
  final SurfaceFirmness firmness;
  final Map<SurfaceFirmness, double> firmnessScores;
  final int recentVotesCount;
  final bool isWeatherEstimated;
  final bool cramponsRecommended;
  final bool windHoldRisk;
  final double snowDepthCm;
  final DateTime? updatedAt;
  final bool fromCache;
  final bool isPendingSync;

  TrailRideVerdict copyWith({
    String? trailId,
    SurfaceFirmness? firmness,
    Map<SurfaceFirmness, double>? firmnessScores,
    int? recentVotesCount,
    bool? isWeatherEstimated,
    bool? cramponsRecommended,
    bool? windHoldRisk,
    double? snowDepthCm,
    DateTime? updatedAt,
    bool? fromCache,
    bool? isPendingSync,
  }) {
    return TrailRideVerdict(
      trailId: trailId ?? this.trailId,
      firmness: firmness ?? this.firmness,
      firmnessScores: firmnessScores ?? this.firmnessScores,
      recentVotesCount: recentVotesCount ?? this.recentVotesCount,
      isWeatherEstimated: isWeatherEstimated ?? this.isWeatherEstimated,
      cramponsRecommended: cramponsRecommended ?? this.cramponsRecommended,
      windHoldRisk: windHoldRisk ?? this.windHoldRisk,
      snowDepthCm: snowDepthCm ?? this.snowDepthCm,
      updatedAt: updatedAt ?? this.updatedAt,
      fromCache: fromCache ?? this.fromCache,
      isPendingSync: isPendingSync ?? this.isPendingSync,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'trailId': trailId,
      'firmness': firmness.wireValue,
      'firmnessScores': <String, double>{
        for (final entry in firmnessScores.entries)
          entry.key.wireValue: entry.value,
      },
      'recentVotesCount': recentVotesCount,
      'isWeatherEstimated': isWeatherEstimated,
      'cramponsRecommended': cramponsRecommended,
      'windHoldRisk': windHoldRisk,
      'snowDepthCm': snowDepthCm,
      if (updatedAt != null) 'updatedAt': updatedAt!.toUtc().toIso8601String(),
    };
  }

  static TrailRideVerdict fromJson(
    Map<String, dynamic> json, {
    bool fromCache = false,
    bool isPendingSync = false,
  }) {
    final rawScores =
        json['firmnessScores'] ?? json['scores'] ?? json['breakdown'];
    final scores = <SurfaceFirmness, double>{};
    if (rawScores is Map) {
      for (final entry in rawScores.entries) {
        final key = SurfaceFirmness.tryFromWire(entry.key);
        if (key == null) continue;
        final val = _parseDouble(entry.value, -1.0);
        if (val >= 0) {
          scores[key] = val;
        }
      }
    }

    return TrailRideVerdict(
      trailId: json['trailId']?.toString().trim() ?? '',
      firmness: SurfaceFirmness.fromWire(json['firmness']),
      firmnessScores: Map<SurfaceFirmness, double>.unmodifiable(scores),
      recentVotesCount: _parseInt(
        json['recentVotesCount'] ??
            json['recentVoteCount'] ??
            json['votesCount'],
      ),
      isWeatherEstimated: _parseBool(json['isWeatherEstimated']),
      cramponsRecommended: _parseBool(json['cramponsRecommended']),
      windHoldRisk: _parseBool(json['windHoldRisk']),
      snowDepthCm: _parseDouble(json['snowDepthCm']),
      updatedAt: _parseOptionalDate(json['updatedAt']),
      fromCache: fromCache,
      isPendingSync: isPendingSync,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is TrailRideVerdict &&
        other.trailId == trailId &&
        other.firmness == firmness &&
        mapEquals(other.firmnessScores, firmnessScores) &&
        other.recentVotesCount == recentVotesCount &&
        other.isWeatherEstimated == isWeatherEstimated &&
        other.cramponsRecommended == cramponsRecommended &&
        other.windHoldRisk == windHoldRisk &&
        other.snowDepthCm == snowDepthCm &&
        other.updatedAt == updatedAt &&
        other.fromCache == fromCache &&
        other.isPendingSync == isPendingSync;
  }

  @override
  int get hashCode => Object.hash(
    trailId,
    firmness,
    Object.hashAllUnordered(
      firmnessScores.entries.map((e) => Object.hash(e.key, e.value)),
    ),
    recentVotesCount,
    isWeatherEstimated,
    cramponsRecommended,
    windHoldRisk,
    snowDepthCm,
    updatedAt,
    fromCache,
    isPendingSync,
  );
}

DateTime? _parseOptionalDate(Object? raw) {
  if (raw == null) return null;
  if (raw is DateTime) return raw.toUtc();
  final text = raw.toString().trim();
  if (text.isEmpty) return null;
  return DateTime.tryParse(text)?.toUtc();
}

double _parseDouble(Object? raw, [double fallback = 0.0]) {
  if (raw is num) {
    final v = raw.toDouble();
    return v.isFinite ? v : fallback;
  }
  if (raw is String) {
    final v = double.tryParse(raw.trim());
    if (v != null && v.isFinite) return v;
  }
  return fallback;
}

int _parseInt(Object? raw, [int fallback = 0]) {
  if (raw is int) return raw;
  if (raw is num) return raw.isFinite ? raw.round() : fallback;
  if (raw is String) return int.tryParse(raw.trim()) ?? fallback;
  return fallback;
}

bool _parseBool(Object? raw, [bool fallback = false]) {
  if (raw is bool) return raw;
  if (raw is num) return raw != 0;
  if (raw is String) {
    final lower = raw.trim().toLowerCase();
    if (lower == 'true' || lower == '1') return true;
    if (lower == 'false' || lower == '0') return false;
  }
  return fallback;
}
