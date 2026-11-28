import 'package:hiiko/util/navigation/nav_fix.dart';

/// Mountain-adapted cold-start warm-up gate (DI-1, CI-2).
///
/// Suppresses initial GPS trailhead spidering until [requiredGoodFixes] fixes
/// with `accuracyM <= maxWarmupAccuracyM` accumulate, or [maxWarmupWait] elapses
/// from `sessionStart` (preventing track loss in deep canyons or dense forest).
class ColdStartWarmupGate {
  ColdStartWarmupGate({
    this.requiredGoodFixes = 6,
    this.maxWarmupAccuracyM = 12.0,
    this.maxWarmupWait = const Duration(seconds: 15),
  });

  final int requiredGoodFixes;
  final double maxWarmupAccuracyM;
  final Duration maxWarmupWait;

  int _acceptedWarmupFixes = 0;
  bool _isLocked = false;

  int get acceptedWarmupFixes => _acceptedWarmupFixes;
  bool get isLocked => _isLocked;

  /// Returns `true` after [requiredGoodFixes] fixes with
  /// `accuracyM <= maxWarmupAccuracyM` OR once [maxWarmupWait] has elapsed since
  /// [sessionStart].
  bool evaluate(NavFix fix, {required DateTime sessionStart}) {
    if (_isLocked) return true;
    if (!fix.isValid) return false;
    if (fix.accuracyM <= maxWarmupAccuracyM) {
      _acceptedWarmupFixes++;
    }
    if (_acceptedWarmupFixes >= requiredGoodFixes ||
        fix.time.difference(sessionStart) >= maxWarmupWait) {
      _isLocked = true;
    }
    return _isLocked;
  }

  void reset() {
    _acceptedWarmupFixes = 0;
    _isLocked = false;
  }
}
