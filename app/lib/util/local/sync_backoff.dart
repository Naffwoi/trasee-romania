/// The backoff curve and attempt ceiling, expressed as pure, testable
/// policy with no dependency beyond `dart:core`.
///
/// Under the P2 retry policy:
/// - Transient errors (connection errors, timeouts, 502/503/504, 401, 408,
///   429) do NOT consume an attempt from [kMaxSyncAttempts]; the row stays
///   pending with a short backoff.
/// - Everything else consumes an attempt: a 500 and any other 4xx (validation
///   or client error), i.e. all but 401/408/429; after
///   [kMaxSyncAttempts] such failures the row is parked as
///   [TrailSyncState.failed] and retried once per day ([kParkedSyncRetryInterval])
///   and when connected to Wi-Fi (or immediately on manual retry).
library;

/// The number of attempt-consuming failures (500, other 4xx) after which a trail's row is
/// parked as [TrailSyncState.failed]. Must stay greater than 1 -- a ceiling of
/// 1 would park a trail after its very first failure, with no retry at all.
const int kMaxSyncAttempts = 4;

/// Interval between automatic retry attempts for a parked
/// ([TrailSyncState.failed]) row when not triggered by a fresh Wi-Fi session
/// or manual tap.
const Duration kParkedSyncRetryInterval = Duration(hours: 24);

/// How long the drain should wait before retrying a trail that has already
/// failed [attempts] times.
///
/// Returns 30 seconds for attempt 1, 2 minutes for attempt 2, and 10 minutes
/// for attempt 3 and everything higher -- the curve is clamped, never
/// unbounded. `attempts <= 1` (including 0 and negative inputs) is treated
/// the same as attempt 1, so a malformed or not-yet-incremented attempt
/// count never throws and never produces a shorter-than-intended delay.
Duration syncBackoffDelay(int attempts) {
  if (attempts <= 1) return const Duration(seconds: 30);
  if (attempts == 2) return const Duration(minutes: 2);
  return const Duration(minutes: 10);
}
