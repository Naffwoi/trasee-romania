import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/util/navigation/cooperative_gps_fusion.dart';

// Synthetic coordinates (DF-7). At lat 45.44: 1 m N = 0.000008983°,
// 1 m E = 0.000012802°.
const _t0 = 1700000000000;

SelfGpsObservation _self(
  double lat,
  double lon,
  int tMs, {
  double acc = 9.0,
  bool? stationary,
}) => SelfGpsObservation(
  lat: lat,
  lon: lon,
  accuracy: acc,
  timestampMs: tMs,
  stationary: stationary,
);

PeerGpsObservation _peer(
  String id,
  double lat,
  double lon,
  int tMs, {
  double acc = 8.0,
  bool stale = false,
}) => PeerGpsObservation(
  memberId: id,
  lat: lat,
  lon: lon,
  accuracy: acc,
  updatedAtMs: tMs,
  stale: stale,
);

// Anchor: the terrace. P1 is 10 m north, P2 is 15 m east of it.
const _aLat = 45.44000, _aLon = 25.55000;
const _p1Lat = 45.44009, _p1Lon = 25.55000;
const _p2Lat = 45.44000, _p2Lon = 25.55019;
// The bad fix: 300 m west.
const _jLat = 45.44000, _jLon = 25.54616;
// 100 m north, where everybody walks to.
const _wLat = 45.44090, _wLon = 25.55000;

List<PeerGpsObservation> _terracePeers(int tMs) => <PeerGpsObservation>[
  _peer('p1', _p1Lat, _p1Lon, tMs),
  _peer('p2', _p2Lat, _p2Lon, tMs),
];

void main() {
  group('GroupConsensusGuard', () {
    test('field pattern: still at the terrace, own fix jumps 300 m → hold; '
        'then everyone walks away together → accept', () {
      final guard = GroupConsensusGuard();
      var d = guard.evaluate(
        fix: _self(_aLat, _aLon, _t0),
        peers: _terracePeers(_t0),
        nowMs: _t0,
        recentSteps: (_) => 0,
      );
      expect(d.held, isFalse);
      expect(d.reason, ConsensusReason.firstFix);

      d = guard.evaluate(
        fix: _self(_jLat, _jLon, _t0 + 10000),
        peers: _terracePeers(_t0 + 9000),
        nowMs: _t0 + 10000,
        recentSteps: (_) => 0,
      );
      expect(d.held, isTrue);
      expect(d.reason, ConsensusReason.heldByGroup);
      expect(d.lat, _aLat);
      expect(d.lon, _aLon);
      expect(d.coLocatedPeerIds, <String>{'p1', 'p2'});
      expect(guard.isHolding, isTrue);

      d = guard.evaluate(
        fix: _self(_jLat, _jLon, _t0 + 20000),
        peers: _terracePeers(_t0 + 19000),
        nowMs: _t0 + 20000,
        recentSteps: (_) => 2,
      );
      expect(d.held, isTrue, reason: '2 steps = 1.8 m is not walking');

      final walking = <PeerGpsObservation>[
        _peer('p1', _wLat + 0.00009, _wLon, _t0 + 89000),
        _peer('p2', _wLat, _wLon + 0.00019, _t0 + 89000),
      ];
      d = guard.evaluate(
        fix: _self(_wLat, _wLon, _t0 + 90000),
        peers: walking,
        nowMs: _t0 + 90000,
        recentSteps: (_) => 110,
      );
      expect(d.held, isFalse);
      expect(guard.isHolding, isFalse);
      expect(guard.anchor!.lat, _wLat);
    });

    test('enough steps accept the jump even with peers at the terrace', () {
      final guard = GroupConsensusGuard();
      guard.evaluate(
        fix: _self(_aLat, _aLon, _t0),
        peers: _terracePeers(_t0),
        nowMs: _t0,
        recentSteps: (_) => 0,
      );
      final d = guard.evaluate(
        fix: _self(_jLat, _jLon, _t0 + 60000),
        peers: _terracePeers(_t0 + 59000),
        nowMs: _t0 + 60000,
        recentSteps: (_) => 140,
      );
      expect(d.held, isFalse);
      expect(d.reason, ConsensusReason.walked);
    });

    test('peers that moved with us accept the jump with 0 steps', () {
      final guard = GroupConsensusGuard();
      guard.evaluate(
        fix: _self(_aLat, _aLon, _t0),
        peers: _terracePeers(_t0),
        nowMs: _t0,
        recentSteps: (_) => 0,
      );
      final d = guard.evaluate(
        fix: _self(_jLat, _jLon, _t0 + 30000),
        peers: <PeerGpsObservation>[
          _peer('p1', _jLat + 0.00009, _jLon, _t0 + 29000),
          _peer('p2', _jLat, _jLon + 0.00019, _t0 + 29000),
        ],
        nowMs: _t0 + 30000,
        recentSteps: (_) => 0,
      );
      expect(d.held, isFalse);
    });

    test('walking away alone (60 steps) is accepted', () {
      final guard = GroupConsensusGuard();
      guard.evaluate(
        fix: _self(_aLat, _aLon, _t0),
        peers: _terracePeers(_t0),
        nowMs: _t0,
        recentSteps: (_) => 0,
      );
      final d = guard.evaluate(
        fix: _self(_aLat + 0.00054, _aLon, _t0 + 45000), // 60 m north
        peers: _terracePeers(_t0 + 44000),
        nowMs: _t0 + 45000,
        recentSteps: (_) => 60,
      );
      expect(d.held, isFalse);
      expect(d.reason, ConsensusReason.walked);
    });

    test('a jump below 40 m is never held', () {
      final guard = GroupConsensusGuard();
      guard.evaluate(
        fix: _self(_aLat, _aLon, _t0),
        peers: _terracePeers(_t0),
        nowMs: _t0,
        recentSteps: (_) => 0,
      );
      final d = guard.evaluate(
        fix: _self(_aLat, _aLon + 0.00038, _t0 + 5000), // ~30 m east
        peers: _terracePeers(_t0 + 4000),
        nowMs: _t0 + 5000,
        recentSteps: (_) => 0,
      );
      expect(d.held, isFalse);
      expect(d.reason, ConsensusReason.smallMove);
    });

    test('stale or old peers do not vote', () {
      final guard = GroupConsensusGuard();
      guard.evaluate(
        fix: _self(_aLat, _aLon, _t0),
        peers: const <PeerGpsObservation>[],
        nowMs: _t0,
        recentSteps: (_) => 0,
      );
      final stale = <PeerGpsObservation>[
        _peer('p1', _p1Lat, _p1Lon, _t0 + 9000, stale: true),
        _peer('p2', _p2Lat, _p2Lon, _t0 + 9000, acc: 99),
        _peer('p3', _p1Lat, _p2Lon, _t0 + 10000 - 31000),
      ];
      final d = guard.evaluate(
        fix: _self(_jLat, _jLon, _t0 + 10000),
        peers: stale,
        nowMs: _t0 + 10000,
        recentSteps: (_) => 0,
      );
      expect(d.held, isFalse);
      expect(d.reason, ConsensusReason.noPeers);
    });

    test('a 25 s old peer still votes', () {
      final guard = GroupConsensusGuard();
      guard.evaluate(
        fix: _self(_aLat, _aLon, _t0),
        peers: const <PeerGpsObservation>[],
        nowMs: _t0,
        recentSteps: (_) => 0,
      );
      final d = guard.evaluate(
        fix: _self(_jLat, _jLon, _t0 + 30000),
        peers: <PeerGpsObservation>[_peer('p1', _p1Lat, _p1Lon, _t0 + 5000)],
        nowMs: _t0 + 30000,
        recentSteps: (_) => 0,
      );
      expect(d.held, isTrue);
    });

    test('without a step counter: hold only when the filter says stationary', () {
      GroupConsensusGuard primed() {
        final g = GroupConsensusGuard();
        g.evaluate(
          fix: _self(_aLat, _aLon, _t0),
          peers: _terracePeers(_t0),
          nowMs: _t0,
        );
        return g;
      }

      final held = primed().evaluate(
        fix: _self(_jLat, _jLon, _t0 + 10000, stationary: true),
        peers: _terracePeers(_t0 + 9000),
        nowMs: _t0 + 10000,
      );
      expect(held.held, isTrue);

      final unknown = primed().evaluate(
        fix: _self(_jLat, _jLon, _t0 + 10000),
        peers: _terracePeers(_t0 + 9000),
        nowMs: _t0 + 10000,
        recentSteps: (_) => null,
      );
      expect(unknown.held, isFalse);
      expect(unknown.reason, ConsensusReason.noEvidence);
    });

    test('a hold ends after 10 min', () {
      final guard = GroupConsensusGuard();
      guard.evaluate(
        fix: _self(_aLat, _aLon, _t0),
        peers: _terracePeers(_t0),
        nowMs: _t0,
        recentSteps: (_) => 0,
      );
      final first = guard.evaluate(
        fix: _self(_jLat, _jLon, _t0 + 10000),
        peers: _terracePeers(_t0 + 9000),
        nowMs: _t0 + 10000,
        recentSteps: (_) => 0,
      );
      expect(first.held, isTrue);
      final late = guard.evaluate(
        fix: _self(_jLat, _jLon, _t0 + 10000 + 600000),
        peers: _terracePeers(_t0 + 609000),
        nowMs: _t0 + 610000,
        recentSteps: (_) => 0,
      );
      expect(late.held, isFalse);
      expect(late.reason, ConsensusReason.holdCap);
      expect(guard.anchor!.lon, _jLon);
    });

    test('the step window is the time since the anchor, clamped to 5–120 s', () {
      final guard = GroupConsensusGuard();
      final windows = <Duration>[];
      guard.evaluate(
        fix: _self(_aLat, _aLon, _t0),
        peers: _terracePeers(_t0),
        nowMs: _t0,
        recentSteps: (_) => 0,
      );
      for (final dt in <int>[2000, 60000, 300000]) {
        guard.evaluate(
          fix: _self(_jLat, _jLon, _t0 + dt),
          peers: _terracePeers(_t0 + dt - 1000),
          nowMs: _t0 + dt,
          recentSteps: (w) {
            windows.add(w);
            return 0;
          },
        );
      }
      expect(windows, const <Duration>[
        Duration(seconds: 5),
        Duration(seconds: 60),
        Duration(seconds: 120),
      ]);
    });
  });

  group('CooperativeGpsFusion with consensus', () {
    test('a sharp (9 m) jumped fix is held, not passed through', () {
      final guard = GroupConsensusGuard();
      CooperativeGpsFusion.fuse(
        selfFix: _self(_aLat, _aLon, _t0),
        peers: _terracePeers(_t0),
        nowMs: _t0,
        consensus: guard,
        recentSteps: (_) => 0,
      );
      final r = CooperativeGpsFusion.fuse(
        selfFix: _self(_jLat, _jLon, _t0 + 10000),
        peers: _terracePeers(_t0 + 9000),
        nowMs: _t0 + 10000,
        consensus: guard,
        recentSteps: (_) => 0,
      )!;
      expect(r.source, FusedGpsSource.consensusHold);
      expect(r.source.wireValue, 'consensus-hold');
      expect(r.lat, _aLat);
      expect(r.lon, _aLon);
      expect(r.coLocatedPeerIds, <String>{'p1', 'p2'});
    });

    test('without a guard the behaviour is unchanged (sharp self wins)', () {
      final r = CooperativeGpsFusion.fuse(
        selfFix: _self(_jLat, _jLon, _t0 + 10000),
        peers: _terracePeers(_t0 + 9000),
        nowMs: _t0 + 10000,
      )!;
      expect(r.source, FusedGpsSource.self);
      expect(r.lon, _jLon);
    });

    test('stale peers are not fused', () {
      final r = CooperativeGpsFusion.fuse(
        selfFix: _self(_aLat, _aLon, _t0, acc: 30),
        peers: <PeerGpsObservation>[
          _peer('p1', _p1Lat, _p1Lon, _t0, stale: true),
        ],
        nowMs: _t0,
      )!;
      expect(r.source, FusedGpsSource.self);
      expect(r.fusedPeerCount, 0);
    });

    test('peer freshness is 30 s', () {
      expect(
        CooperativeGpsFusion.isPeerFresh(_peer('p', 0, 0, _t0 - 25000), _t0),
        isTrue,
      );
      expect(
        CooperativeGpsFusion.isPeerFresh(_peer('p', 0, 0, _t0 - 31000), _t0),
        isFalse,
      );
      expect(
        CooperativeGpsFusion.isPeerFresh(_peer('p', 0, 0, _t0 + 6000), _t0),
        isFalse,
        reason: 'more than 5 s in the future',
      );
    });
  });

  group('groupWireAccuracy', () {
    test('marks fixes older than 60 s as stale', () {
      expect(groupWireAccuracy(8, 10), 8);
      expect(groupWireAccuracy(8, 60), 8);
      expect(groupWireAccuracy(8, 61), 99);
      expect(groupWireAccuracy(150, 61), 150);
      expect(groupWireAccuracy(8, null), 8);
      expect(groupWireAccuracy(double.nan, 10), 15);
      expect(groupWireAccuracy(0, 10), 15);
      expect(isStaleWireAccuracy(99), isTrue);
      expect(isStaleWireAccuracy(60), isFalse);
    });
  });
}
