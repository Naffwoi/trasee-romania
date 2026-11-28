import 'dart:async';
import 'dart:math' as math;

import 'package:dio/dio.dart' show DioException;
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/services/ble/sos_crypto_and_outbox.dart';
import 'package:hiiko/services/trail_live_service.dart';

/// What a failed relay upload means for the mule queue.
enum RelayErrorVerdict {
  /// The server will never take this entry (403, 404, 410, other permanent
  /// 4xx): drop it from the upload queue.
  drop,

  /// 429: the relay limit (20 / 5 min) is used up; stop and wait.
  backoff,

  /// Network error, timeout, 5xx, 401, 408: try again later.
  keep,
}

RelayErrorVerdict relayErrorVerdict(Object e) {
  if (e is! DioException) return RelayErrorVerdict.keep;
  final code = e.response?.statusCode;
  if (code == null) return RelayErrorVerdict.keep;
  if (code == 429) return RelayErrorVerdict.backoff;
  if (code == 401 || code == 408) return RelayErrorVerdict.keep;
  if (code >= 400 && code < 500) return RelayErrorVerdict.drop;
  return RelayErrorVerdict.keep;
}

/// The store-and-forward mule flush: uploads relayed Bluetooth SOS packets of
/// other hikers to `/live/sos/relay`.
///
/// - a permanently refused entry (403 / other 4xx) is dropped from the queue, a
///   server answer of `expired` / a terminal status counts as done: neither is
///   retried forever (they would starve the 20 / 5 min relay limit);
/// - 429 stops the flush and backs off ([backoffDefault], or `Retry-After`);
/// - network errors keep the entry for the next flush.
class SosRelayFlusher {
  SosRelayFlusher({
    DateTime Function()? now,
    this.backoffDefault = const Duration(minutes: 5),
  }) : _now = now ?? DateTime.now;

  final DateTime Function() _now;
  final Duration backoffDefault;
  DateTime? _backoffUntil;

  bool get backingOff {
    final until = _backoffUntil;
    return until != null && _now().isBefore(until);
  }

  /// Uploads the pending entries of [store]. [onUploaded] runs for an entry the
  /// server took as a LIVE alert ([sos] is the server record, or null when it
  /// answered without one). [shouldStop] ends the loop early (screen closed).
  Future<void> flush({
    required SosOutboxAndRelayStore store,
    required TrailLiveService service,
    bool Function()? shouldStop,
    Future<void> Function(RelayedSosEntry item, SosAlertModel? sos)? onUploaded,
  }) async {
    if (backingOff) return;
    for (final item in store.pendingRelayUploads) {
      if (shouldStop?.call() ?? false) return;
      try {
        final relayed = await service.relaySos(
          item.toRelayApiJson(
            nowEpochSec: _now().toUtc().millisecondsSinceEpoch ~/ 1000,
          ),
        );
        // `expired` / `resolved` / tombstoned answers are final too.
        final live = relayed != null && relayed.status == 'active';
        final terminal = relayed != null && relayed.status != 'active';
        await store.markRelayedUploaded(
          item.clientSosId,
          serverSosId: terminal ? null : relayed?.id,
          resolved: item.isResolved,
        );
        if (!item.isResolved && !terminal) {
          await onUploaded?.call(item, live ? relayed : null);
        }
      } catch (e) {
        switch (relayErrorVerdict(e)) {
          case RelayErrorVerdict.drop:
            debugPrint(
              'SosRelayFlusher: server refused relay of ${item.clientSosId} '
              '(${(e as DioException).response?.statusCode}); dropped',
            );
            await store.markRelayedUploaded(
              item.clientSosId,
              resolved: item.isResolved,
            );
          case RelayErrorVerdict.backoff:
            final wait = _retryAfter(e) ?? backoffDefault;
            _backoffUntil = _now().add(wait);
            debugPrint('SosRelayFlusher: rate limited, pausing $wait');
            return;
          case RelayErrorVerdict.keep:
            debugPrint(
              'SosRelayFlusher: relay of ${item.clientSosId} kept: $e',
            );
        }
      }
    }
  }

  Duration? _retryAfter(Object e) {
    if (e is! DioException) return null;
    final raw = e.response?.headers.value('retry-after');
    final secs = int.tryParse(raw ?? '');
    if (secs == null) return null;
    return Duration(seconds: math.min(math.max(secs, 30), 900));
  }
}
