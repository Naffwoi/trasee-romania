import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/services/trail_live_service.dart';
import 'package:hiiko/util/local/id.dart';

/// How often a watched trail's live summary is refreshed.
const Duration kTrailLiveSummaryInterval = Duration(seconds: 60);

/// A refresh requested sooner than this after the last fetch is skipped, so
/// several widgets polling the same trail still cause one request per minute.
const Duration kTrailLiveSummaryMinGap = Duration(seconds: 55);

/// Id of the placeholder trail shown while a real one loads.
const String kMockTrailId = 'mock-trail-id';

/// Whether the server can have a live summary for [id]. Local drafts and the
/// skeleton placeholder have none; asking only produced 404s.
bool isLiveSummaryTrailId(String? id) {
  final trimmed = id?.trim() ?? '';
  return trimmed.isNotEmpty && trimmed != kMockTrailId && !isLocalId(trimmed);
}

/// Which trail (and reference point) a summary is for. Coordinates are rounded
/// so the list, the map card and the detail page of the same trail share one
/// provider instance.
class TrailLiveKey {
  TrailLiveKey(String id, {double? lat, double? lon})
    : id = id.trim(),
      lat = _round(lat),
      lon = _round(lon);

  final String id;
  final double? lat;
  final double? lon;

  static double? _round(double? v) =>
      (v == null || !v.isFinite) ? null : (v * 1000).roundToDouble() / 1000;

  @override
  bool operator ==(Object other) =>
      other is TrailLiveKey &&
      other.id == id &&
      other.lat == lat &&
      other.lon == lon;

  @override
  int get hashCode => Object.hash(id, lat, lon);
}

/// Most trails remembered by the summary book (LRU), so a long session of
/// browsing lists cannot grow it without bound.
const int kTrailLiveSummaryBookCapacity = 200;

/// Per-trail fetch times and last good values, bounded to
/// [kTrailLiveSummaryBookCapacity] trails (least recently touched evicted).
class TrailLiveSummaryBook {
  TrailLiveSummaryBook({this.capacity = kTrailLiveSummaryBookCapacity});

  final int capacity;
  // Insertion-ordered: first key = least recently used.
  final Map<String, DateTime> fetchedAt = <String, DateTime>{};
  final Map<String, TrailLiveSummary> lastGood = <String, TrailLiveSummary>{};

  void recordFetch(String id, DateTime at) {
    fetchedAt.remove(id);
    fetchedAt[id] = at;
    _trim();
  }

  void recordGood(String id, TrailLiveSummary summary) {
    lastGood.remove(id);
    lastGood[id] = summary;
    _trim();
  }

  void _trim() {
    while (fetchedAt.length > capacity) {
      fetchedAt.remove(fetchedAt.keys.first);
    }
    while (lastGood.length > capacity) {
      lastGood.remove(lastGood.keys.first);
    }
  }
}

/// Wall clock used for the refresh gap; tests replace it (fake-async does not
/// advance [DateTime.now]).
final trailLiveClockProvider = Provider<DateTime Function()>(
  (ref) => DateTime.now,
);

@visibleForTesting
final trailLiveSummaryBookProvider = Provider<TrailLiveSummaryBook>(
  (ref) => TrailLiveSummaryBook(),
);

/// The live summary (hikers on the trail, reports, hazards) of one trail.
///
/// One shared fetch per trail: the trail page header, its badge and the
/// conditions card read the same value. The provider itself never polls;
/// [refreshTrailLiveSummary] does, driven only by the trail page and the
/// selected-trail map card. Without a poller (list rows) the value is fetched
/// once and cached for one interval, so scrolling a row away and back does not
/// refetch. A failed refresh keeps the last good value.
final trailLiveSummaryProvider = FutureProvider.autoDispose
    .family<TrailLiveSummary?, TrailLiveKey>((ref, key) async {
      if (!isLiveSummaryTrailId(key.id)) return null;
      final service = ref.watch(trailLiveServiceProvider);
      if (service == null || !service.isConfigured) return null;

      final link = ref.keepAlive();
      final cacheTimer = Timer(kTrailLiveSummaryInterval, link.close);
      ref.onDispose(cacheTimer.cancel);

      final book = ref.read(trailLiveSummaryBookProvider);
      book.recordFetch(key.id, ref.read(trailLiveClockProvider)());
      try {
        final summary = await service.fetchTrailSummary(
          key.id,
          lat: key.lat,
          lon: key.lon,
        );
        if (summary != null) book.recordGood(key.id, summary);
        return summary ?? book.lastGood[key.id];
      } catch (_) {
        // Offline or unreachable: keep showing what we last knew.
        return book.lastGood[key.id];
      }
    });

/// Re-fetches [key]'s summary unless it was fetched less than
/// [kTrailLiveSummaryMinGap] ago. Returns whether a fetch was started.
bool refreshTrailLiveSummary(WidgetRef ref, TrailLiveKey key) {
  if (!isLiveSummaryTrailId(key.id)) return false;
  final last = ref.read(trailLiveSummaryBookProvider).fetchedAt[key.id];
  final at = ref.read(trailLiveClockProvider)();
  if (last != null && at.difference(last) < kTrailLiveSummaryMinGap) {
    return false;
  }
  ref.invalidate(trailLiveSummaryProvider(key));
  return true;
}
