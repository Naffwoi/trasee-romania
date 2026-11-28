import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:hiiko/util/io/atomic_write.dart';
import 'package:hiiko/util/route/multi_day_stage_splitter.dart';

/// Atomic JSON persistence store for saved [MultiDayItinerary] plans in
/// `ApplicationSupportDirectory/multi_day_plans.json` (`CJ-6`).
class MultiDayPlanStore {
  MultiDayPlanStore({
    Future<Directory> Function()? directory,
  }) : _directory = directory ?? getApplicationSupportDirectory;

  static const String fileName = 'multi_day_plans.json';

  final Future<Directory> Function() _directory;
  Future<void> _writeChain = Future<void>.value();

  Future<List<MultiDayItinerary>> loadAll() async {
    try {
      final dir = await _directory();
      final file = File(p.join(dir.path, fileName));
      if (!await file.exists()) return const <MultiDayItinerary>[];
      final raw = await file.readAsString();
      if (raw.trim().isEmpty) return const <MultiDayItinerary>[];
      final dynamic decoded = jsonDecode(raw);
      if (decoded is! List) return const <MultiDayItinerary>[];

      final plans = <MultiDayItinerary>[];
      for (final entry in decoded) {
        if (entry is Map) {
          try {
            plans.add(
              MultiDayItinerary.fromJson(Map<String, dynamic>.from(entry)),
            );
          } catch (_) {
            // Skip malformed single entry without discarding valid plans.
          }
        }
      }
      return plans;
    } catch (_) {
      return const <MultiDayItinerary>[];
    }
  }

  Future<void> save(MultiDayItinerary itinerary) {
    final next = _writeChain.then((_) async {
      final existing = await loadAll();
      final updated = <MultiDayItinerary>[
        itinerary,
        for (final plan in existing)
          if (plan.id != itinerary.id) plan,
      ];
      await _writeAtomic(updated);
    });
    _writeChain = next.catchError((_) {});
    return next;
  }

  Future<void> delete(String id) {
    final next = _writeChain.then((_) async {
      final existing = await loadAll();
      final filtered = existing.where((plan) => plan.id != id).toList();
      if (filtered.length == existing.length) return;
      await _writeAtomic(filtered);
    });
    _writeChain = next.catchError((_) {});
    return next;
  }

  Future<void> _writeAtomic(List<MultiDayItinerary> plans) async {
    final dir = await _directory();
    await atomicWriteString(
      File(p.join(dir.path, fileName)),
      jsonEncode([for (final plan in plans) plan.toJson()]),
    );
  }
}

/// Riverpod 3 provider for [MultiDayPlanStore].
final multiDayPlanStoreProvider = Provider<MultiDayPlanStore>(
  (ref) => MultiDayPlanStore(),
);
