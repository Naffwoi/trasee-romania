import 'dart:math' as math;

import 'package:maplibre/maplibre.dart';
import 'package:hiiko/util/navigation/nav_fix.dart';
import 'package:hiiko/util/navigation/nav_trace.dart';

enum FusedGpsSource {
  self,
  cooperative,
  groupTether,

  /// The own fix jumped while the group and the step counter say we did not
  /// move: the last accepted position is kept (B4).
  consensusHold;

  String get wireValue => switch (this) {
    FusedGpsSource.self => 'self',
    FusedGpsSource.cooperative => 'cooperative',
    FusedGpsSource.groupTether => 'group-tether',
    FusedGpsSource.consensusHold => 'consensus-hold',
  };
}

/// An own fix older than this is sent as stale (C-9, client-side).
const int kGroupStaleFixAgeS = 60;

/// Accuracy sent for a stale own fix. Above
/// [CooperativeGpsFusion.maxPeerAccuracyMeters], so every receiver (old app
/// versions included) already ignores it; fits the BLE accuracy byte.
const double kGroupStaleWireAccuracyM = 99.0;

/// Accuracy to put on the wire (server ping and BLE) for an own fix of
/// [accuracyM] metres that is [fixAgeS] seconds old (null = unknown age).
double groupWireAccuracy(double accuracyM, int? fixAgeS) {
  final acc = (accuracyM.isFinite && accuracyM > 0) ? accuracyM : 15.0;
  if (fixAgeS != null && fixAgeS > kGroupStaleFixAgeS) {
    return math.max(acc, kGroupStaleWireAccuracyM);
  }
  return acc;
}

/// True when a received accuracy marks a stale peer fix.
bool isStaleWireAccuracy(double accuracyM) =>
    accuracyM >= kGroupStaleWireAccuracyM;

class SelfGpsObservation {
  const SelfGpsObservation({
    required this.lat,
    required this.lon,
    required this.accuracy,
    this.ele,
    required this.timestampMs,
    this.stationary,
  });

  final double lat;
  final double lon;
  final double accuracy;
  final double? ele;
  final int timestampMs;

  /// Zero-velocity state of the filter (C-1 `FilteredFix.stationary`);
  /// null when unknown (raw fixes).
  final bool? stationary;
}

/// C-1 adapter: the filtered fix (A1) as the fusion's self observation.
SelfGpsObservation selfObservationFromFilteredFix(FilteredFix f) =>
    SelfGpsObservation(
      lat: f.lat,
      lon: f.lon,
      accuracy: f.accuracyM,
      ele: f.altitudeM,
      timestampMs: f.time.millisecondsSinceEpoch,
      stationary: f.stationary,
    );

class PeerGpsObservation {
  const PeerGpsObservation({
    required this.memberId,
    required this.lat,
    required this.lon,
    required this.accuracy,
    this.ele,
    required this.updatedAtMs,
    this.fixTime,
    this.stale = false,
  });

  final String memberId;
  final double lat;
  final double lon;
  final double accuracy;
  final double? ele;

  /// Phone-clock time the position was received/seen.
  final int updatedAtMs;

  /// Phone-clock time of the peer's fix when known (C-9); informational.
  final DateTime? fixTime;

  /// The sender marked the fix as stale, or it has no timestamp: never fused,
  /// never votes.
  final bool stale;
}

class FusedGpsResult {
  const FusedGpsResult({
    required this.lat,
    required this.lon,
    required this.accuracy,
    required this.source,
    required this.fusedPeerCount,
    this.coLocatedPeerIds = const <String>{},
  });

  final double lat;
  final double lon;
  final double accuracy;
  final FusedGpsSource source;
  final int fusedPeerCount;
  final Set<String> coLocatedPeerIds;

  Geographic get geographic => Geographic(lat: lat, lon: lon);
}

enum ConsensusReason {
  firstFix,
  smallMove,
  noPeers,
  peersAgree,
  walked,
  noEvidence,
  holdCap,
  heldByGroup,
}

class ConsensusDecision {
  const ConsensusDecision({
    required this.held,
    required this.reason,
    required this.lat,
    required this.lon,
    required this.accuracy,
    this.coLocatedPeerIds = const <String>{},
  });

  /// True: use [lat]/[lon] (the anchor) instead of the new fix.
  final bool held;
  final ConsensusReason reason;
  final double lat;
  final double lon;
  final double accuracy;

  /// Fresh peers within [GroupConsensusGuard.coLocatedRadiusM] of the anchor.
  final Set<String> coLocatedPeerIds;
}

/// Consensus outlier rejection (B4): a jump of the own fix is held when fresh
/// peers that were with us are still where we were AND we did not walk.
///
/// One instance per navigation session; [reset] when the group changes.
class GroupConsensusGuard {
  GroupConsensusGuard();

  static const double coLocatedRadiusM = 30.0;
  static const double jumpThresholdM = 40.0;
  static const double peerAgreeRadiusM = 40.0;
  static const double minWalkM = 20.0;
  static const double strideM = 0.9;
  static const int minStepWindowMs = 5000;
  static const int maxStepWindowMs = 120000;
  static const int maxHoldMs = 600000;

  SelfGpsObservation? _anchor;
  int? _holdStartMs;

  /// Last accepted own fix.
  SelfGpsObservation? get anchor => _anchor;

  bool get isHolding => _holdStartMs != null;

  void reset() {
    _anchor = null;
    _holdStartMs = null;
  }

  ConsensusDecision evaluate({
    required SelfGpsObservation fix,
    required List<PeerGpsObservation> peers,
    required int nowMs,
    int? Function(Duration window)? recentSteps,
  }) {
    final anchor = _anchor;
    if (anchor == null) return _accept(fix, ConsensusReason.firstFix);

    final anchorGeo = Geographic(lat: anchor.lat, lon: anchor.lon);
    final fixGeo = Geographic(lat: fix.lat, lon: fix.lon);
    final jumpM = SphericalGreatCircle(anchorGeo).distanceTo(fixGeo);
    if (!jumpM.isFinite || jumpM <= jumpThresholdM) {
      return _accept(fix, ConsensusReason.smallMove);
    }

    final coLocated = <PeerGpsObservation>[];
    for (final p in peers) {
      if (!CooperativeGpsFusion.isPeerFresh(p, nowMs)) continue;
      final d = SphericalGreatCircle(
        anchorGeo,
      ).distanceTo(Geographic(lat: p.lat, lon: p.lon));
      if (d.isFinite && d <= coLocatedRadiusM) coLocated.add(p);
    }
    if (coLocated.isEmpty) return _accept(fix, ConsensusReason.noPeers);

    for (final p in peers) {
      if (!CooperativeGpsFusion.isPeerFresh(p, nowMs)) continue;
      final d = SphericalGreatCircle(
        fixGeo,
      ).distanceTo(Geographic(lat: p.lat, lon: p.lon));
      if (d.isFinite && d <= peerAgreeRadiusM) {
        return _accept(fix, ConsensusReason.peersAgree);
      }
    }

    final windowMs = (nowMs - anchor.timestampMs).clamp(
      minStepWindowMs,
      maxStepWindowMs,
    );
    final steps = recentSteps?.call(Duration(milliseconds: windowMs));
    if (steps != null) {
      if (steps * strideM >= minWalkM) {
        return _accept(fix, ConsensusReason.walked);
      }
    } else if (fix.stationary != true) {
      return _accept(fix, ConsensusReason.noEvidence);
    }

    final holdStarting = _holdStartMs == null;
    final holdStart = _holdStartMs ??= nowMs;
    if (nowMs - holdStart >= maxHoldMs) {
      return _accept(fix, ConsensusReason.holdCap);
    }
    // One trace line per hold, not one per held fix.
    if (holdStarting) {
      NavTrace.instance.event('fusion', {
        'action': 'consensus-hold',
        'jumpM': jumpM.round(),
        'peers': coLocated.length,
        'steps': steps,
      });
    }
    return ConsensusDecision(
      held: true,
      reason: ConsensusReason.heldByGroup,
      lat: anchor.lat,
      lon: anchor.lon,
      accuracy: anchor.accuracy,
      coLocatedPeerIds: {for (final p in coLocated) p.memberId},
    );
  }

  ConsensusDecision _accept(SelfGpsObservation fix, ConsensusReason reason) {
    _anchor = fix;
    _holdStartMs = null;
    return ConsensusDecision(
      held: false,
      reason: reason,
      lat: fix.lat,
      lon: fix.lon,
      accuracy: fix.accuracy,
    );
  }
}

/// Best Linear Unbiased Estimator (Inverse-Variance Weighting) in local tangent
/// ENU coordinates for nearby live hiking group peers, guarded by a strict
/// proximity gate (`dist <= max(35 m, selfAcc + peerAcc)`) and freshness gate
/// (`age <= 30 s`, not stale), plus automatic `groupTether` when own GPS drops
/// out `> 6 s`, plus the optional [GroupConsensusGuard] veto on jumps.
class CooperativeGpsFusion {
  const CooperativeGpsFusion._();

  static const int maxOwnFixAgeMs = 6000;
  static const int maxPeerAgeMs = 30000;
  static const double minProximityGateMeters = 35.0;
  static const double maxPeerAccuracyMeters = 60.0;
  static const double tetherLastKnownMaxDistM = 45.0;
  static const double sharpSelfAccuracyM = 12.0;

  /// Fresh = valid coordinates and accuracy (≤ 60 m), not stale, seen within
  /// [maxPeerAgeMs] and at most 5 s in the future (clock skew).
  static bool isPeerFresh(PeerGpsObservation p, int nowMs) {
    if (p.stale) return false;
    if (!p.lat.isFinite || !p.lon.isFinite) return false;
    if (!p.accuracy.isFinite ||
        p.accuracy <= 0.0 ||
        p.accuracy > maxPeerAccuracyMeters) {
      return false;
    }
    final ageMs = nowMs - p.updatedAtMs;
    return ageMs <= maxPeerAgeMs && ageMs >= -5000;
  }

  static FusedGpsResult? fuse({
    required SelfGpsObservation? selfFix,
    required List<PeerGpsObservation> peers,
    Set<String> lastCoLocatedPeerIds = const <String>{},
    required int nowMs,
    GroupConsensusGuard? consensus,
    int? Function(Duration window)? recentSteps,
  }) {
    final hasValidSelfCoords =
        selfFix != null && selfFix.lat.isFinite && selfFix.lon.isFinite;
    final hasFreshSelf =
        selfFix != null &&
        hasValidSelfCoords &&
        (nowMs - selfFix.timestampMs) <= maxOwnFixAgeMs;

    if (!hasFreshSelf) {
      final tetherPeers = <PeerGpsObservation>[];
      for (final p in peers) {
        if (!isPeerFresh(p, nowMs)) continue;

        var wasNearby = lastCoLocatedPeerIds.contains(p.memberId);
        if (!wasNearby && selfFix != null && hasValidSelfCoords) {
          final d = SphericalGreatCircle(
            Geographic(lat: selfFix.lat, lon: selfFix.lon),
          ).distanceTo(Geographic(lat: p.lat, lon: p.lon));
          if (d.isFinite && d <= tetherLastKnownMaxDistM) {
            wasNearby = true;
          }
        }
        if (wasNearby) {
          tetherPeers.add(p);
        }
      }

      if (tetherPeers.isEmpty) {
        return null;
      }

      final origin = tetherPeers.first;
      const mPerDegLat = 111320.0;
      final mPerDegLon =
          111320.0 * math.max(0.1, math.cos(origin.lat * math.pi / 180.0));

      var sumW = 0.0;
      var sumE = 0.0;
      var sumN = 0.0;
      final coLocated = <String>{};

      for (final p in tetherPeers) {
        coLocated.add(p.memberId);
        final e = (p.lon - origin.lon) * mPerDegLon;
        final n = (p.lat - origin.lat) * mPerDegLat;
        // 15 m formation dispersion -> hypot(peer.accuracy, 15.0) for 1 peer.
        final w = 1.0 / (p.accuracy * p.accuracy + 225.0);
        sumW += w;
        sumE += w * e;
        sumN += w * n;
      }

      return FusedGpsResult(
        lat: origin.lat + (sumN / sumW) / mPerDegLat,
        lon: origin.lon + (sumE / sumW) / mPerDegLon,
        accuracy: math.sqrt(1.0 / sumW),
        source: FusedGpsSource.groupTether,
        fusedPeerCount: tetherPeers.length,
        coLocatedPeerIds: coLocated,
      );
    }

    if (consensus != null) {
      final decision = consensus.evaluate(
        fix: selfFix,
        peers: peers,
        nowMs: nowMs,
        recentSteps: recentSteps,
      );
      if (decision.held) {
        return FusedGpsResult(
          lat: decision.lat,
          lon: decision.lon,
          accuracy: decision.accuracy,
          source: FusedGpsSource.consensusHold,
          fusedPeerCount: 0,
          coLocatedPeerIds: decision.coLocatedPeerIds,
        );
      }
    }

    final selfAcc = (selfFix.accuracy.isFinite && selfFix.accuracy > 0.0)
        ? selfFix.accuracy
        : 15.0;
    final selfGeo = Geographic(lat: selfFix.lat, lon: selfFix.lon);
    final eligiblePeers = <PeerGpsObservation>[];
    final nextCoLocated = <String>{};

    for (final p in peers) {
      if (!isPeerFresh(p, nowMs)) continue;

      final distM = SphericalGreatCircle(
        selfGeo,
      ).distanceTo(Geographic(lat: p.lat, lon: p.lon));
      if (!distM.isFinite) continue;

      final gateM = math.max(minProximityGateMeters, selfAcc + p.accuracy);
      if (distM <= tetherLastKnownMaxDistM || distM <= gateM) {
        nextCoLocated.add(p.memberId);
      }
      if (distM <= gateM) {
        eligiblePeers.add(p);
      }
    }

    if (selfAcc <= sharpSelfAccuracyM || eligiblePeers.isEmpty) {
      return FusedGpsResult(
        lat: selfFix.lat,
        lon: selfFix.lon,
        accuracy: selfAcc,
        source: FusedGpsSource.self,
        fusedPeerCount: 0,
        coLocatedPeerIds: nextCoLocated,
      );
    }

    const mPerDegLat = 111320.0;
    final mPerDegLon =
        111320.0 * math.max(0.1, math.cos(selfFix.lat * math.pi / 180.0));

    final wSelf = 1.0 / math.max(9.0, selfAcc * selfAcc);
    var sumW = wSelf;
    var sumE = 0.0;
    var sumN = 0.0;

    for (final p in eligiblePeers) {
      final e = (p.lon - selfFix.lon) * mPerDegLon;
      final n = (p.lat - selfFix.lat) * mPerDegLat;
      final w = 1.0 / (p.accuracy * p.accuracy + 64.0);
      sumW += w;
      sumE += w * e;
      sumN += w * n;
    }

    return FusedGpsResult(
      lat: selfFix.lat + (sumN / sumW) / mPerDegLat,
      lon: selfFix.lon + (sumE / sumW) / mPerDegLon,
      accuracy: math.sqrt(1.0 / sumW),
      source: FusedGpsSource.cooperative,
      fusedPeerCount: eligiblePeers.length,
      coLocatedPeerIds: nextCoLocated,
    );
  }
}
