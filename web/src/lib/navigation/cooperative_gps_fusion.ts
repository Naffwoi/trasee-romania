import { EARTH_RADIUS_M, haversineMeters } from "./geo_math";
import type {
	FusedGpsResult,
	NavGpsFixWithMeta,
	PeerGpsObservation,
} from "./types";

const DEG_TO_RAD = Math.PI / 180;
const METERS_PER_DEG_LAT = DEG_TO_RAD * EARTH_RADIUS_M;
const MAX_PEER_AGE_MS = 30_000;
const MAX_PEER_CLOCK_SKEW_MS = 5_000;
const MAX_PEER_ACCURACY_M = 60;
const GROUP_STALE_WIRE_ACCURACY_M = 99;
const GROUP_FORMATION_VARIANCE_M2 = 64; // 8m natural trail spacing variance
const TETHER_FORMATION_VARIANCE_M2 = 225; // 15m tether formation dispersion (matches Dart)

export type ConsensusReason =
	| "firstFix"
	| "smallMove"
	| "noPeers"
	| "peersAgree"
	| "walked"
	| "noEvidence"
	| "holdCap"
	| "heldByGroup";

export interface ConsensusSelfFix {
	lat: number;
	lon: number;
	accuracy: number;
	timestampMs: number;
	stationary?: boolean | null;
}

export interface ConsensusDecision {
	held: boolean;
	reason: ConsensusReason;
	lat: number;
	lon: number;
	accuracy: number;
	coLocatedPeerIds: Set<string>;
}

/**
 * Mirrors Dart `GroupConsensusGuard` (`NAV-11`): holds sudden >40 m own-GPS jumps
 * when fresh peers that were co-located at our anchor are still there AND we did
 * not walk (or are flagged stationary).
 */
export class GroupConsensusGuard {
	static readonly coLocatedRadiusM = 30;
	static readonly jumpThresholdM = 40;
	static readonly peerAgreeRadiusM = 40;
	static readonly minWalkM = 20;
	static readonly strideM = 0.9;
	static readonly minStepWindowMs = 5_000;
	static readonly maxStepWindowMs = 120_000;
	static readonly maxHoldMs = 600_000;

	private _anchor: ConsensusSelfFix | null = null;
	private _holdStartMs: number | null = null;

	get anchor(): ConsensusSelfFix | null {
		return this._anchor;
	}

	get isHolding(): boolean {
		return this._holdStartMs !== null;
	}

	reset(): void {
		this._anchor = null;
		this._holdStartMs = null;
	}

	evaluate(input: {
		fix: ConsensusSelfFix;
		peers: readonly PeerGpsObservation[];
		nowMs: number;
		recentSteps?: (windowMs: number) => number | null;
	}): ConsensusDecision {
		const { fix, peers, nowMs, recentSteps } = input;
		const anchor = this._anchor;
		if (anchor === null) return this.accept(fix, "firstFix");

		const jumpM = haversineMeters(anchor.lat, anchor.lon, fix.lat, fix.lon);
		if (!Number.isFinite(jumpM) || jumpM <= GroupConsensusGuard.jumpThresholdM) {
			return this.accept(fix, "smallMove");
		}

		const coLocated: PeerGpsObservation[] = [];
		for (const p of peers) {
			if (!isPeerFresh(p, nowMs)) continue;
			const d = haversineMeters(anchor.lat, anchor.lon, p.lat, p.lon);
			if (Number.isFinite(d) && d <= GroupConsensusGuard.coLocatedRadiusM) {
				coLocated.push(p);
			}
		}
		if (coLocated.length === 0) return this.accept(fix, "noPeers");

		for (const p of peers) {
			if (!isPeerFresh(p, nowMs)) continue;
			const d = haversineMeters(fix.lat, fix.lon, p.lat, p.lon);
			if (Number.isFinite(d) && d <= GroupConsensusGuard.peerAgreeRadiusM) {
				return this.accept(fix, "peersAgree");
			}
		}

		const windowMs = Math.min(
			GroupConsensusGuard.maxStepWindowMs,
			Math.max(GroupConsensusGuard.minStepWindowMs, nowMs - anchor.timestampMs),
		);
		const steps = recentSteps?.(windowMs) ?? null;
		if (steps !== null) {
			if (steps * GroupConsensusGuard.strideM >= GroupConsensusGuard.minWalkM) {
				return this.accept(fix, "walked");
			}
		} else if (fix.stationary !== true) {
			return this.accept(fix, "noEvidence");
		}

		const holdStart = this._holdStartMs ?? (this._holdStartMs = nowMs);
		if (nowMs - holdStart >= GroupConsensusGuard.maxHoldMs) {
			return this.accept(fix, "holdCap");
		}

		return {
			held: true,
			reason: "heldByGroup",
			lat: anchor.lat,
			lon: anchor.lon,
			accuracy: anchor.accuracy,
			coLocatedPeerIds: new Set(coLocated.map((p) => p.memberId)),
		};
	}

	private accept(fix: ConsensusSelfFix, reason: ConsensusReason): ConsensusDecision {
		this._anchor = fix;
		this._holdStartMs = null;
		return {
			held: false,
			reason,
			lat: fix.lat,
			lon: fix.lon,
			accuracy: fix.accuracy,
			coLocatedPeerIds: new Set(),
		};
	}
}

/**
 * Mirrors Dart `CooperativeGpsFusion.isPeerFresh`:
 * finite coordinates/timestamp, accuracy in `(0, 60]` (rejecting the app's `99 m`
 * `kGroupStaleWireAccuracyM` stale marker), and age within `[-5_000, 30_000]` ms.
 */
function isPeerFresh(peer: PeerGpsObservation, nowMs: number): boolean {
	if (
		!Number.isFinite(peer.lat) ||
		!Number.isFinite(peer.lon) ||
		!Number.isFinite(peer.accuracy) ||
		!Number.isFinite(peer.updatedAtMs)
	) {
		return false;
	}
	if (
		peer.accuracy <= 0 ||
		peer.accuracy > MAX_PEER_ACCURACY_M ||
		peer.accuracy >= GROUP_STALE_WIRE_ACCURACY_M
	) {
		return false;
	}
	const ageMs = nowMs - peer.updatedAtMs;
	return ageMs <= MAX_PEER_AGE_MS && ageMs >= -MAX_PEER_CLOCK_SKEW_MS;
}

/**
 * Returns the set of peer memberIds currently co-located with `selfFix` (within `maxDistanceM`
 * or overlapping accuracy circles) and fresh (`<= 30s`, clock skew `<= 5s`), suitable for tracking `lastCoLocatedPeerIds`.
 */
export function findCoLocatedPeerIds(
	selfFix: { lat: number; lon: number; accuracy?: number | null },
	peers: readonly PeerGpsObservation[],
	nowMs: number = Date.now(),
	maxDistanceM = 45,
): Set<string> {
	const result = new Set<string>();
	if (!Number.isFinite(selfFix.lat) || !Number.isFinite(selfFix.lon)) {
		return result;
	}
	const selfAcc =
		selfFix.accuracy !== null &&
		selfFix.accuracy !== undefined &&
		Number.isFinite(selfFix.accuracy) &&
		selfFix.accuracy > 0
			? selfFix.accuracy
			: 15;

	for (const peer of peers) {
		if (!peer.memberId || !isPeerFresh(peer, nowMs)) continue;
		const dist = haversineMeters(selfFix.lat, selfFix.lon, peer.lat, peer.lon);
		if (dist <= Math.max(maxDistanceM, selfAcc + peer.accuracy)) {
			result.add(peer.memberId);
		}
	}
	return result;
}

/**
 * Inverse-Variance Weighting (BLUE) Cooperative GPS Fusion in a local ENU tangent frame,
 * guarded by a strict proximity & freshness gate so distant peers never pull the user's position.
 * Falls back to Group Tether when own GPS has dropped out (`selfFix === null`).
 */
export function fuseCooperativeGps(
	selfFix: NavGpsFixWithMeta | null,
	peers: readonly PeerGpsObservation[],
	lastCoLocatedPeerIds: ReadonlySet<string> = new Set(),
	nowMs: number = Date.now(),
): FusedGpsResult | null {
	if (selfFix === null) {
		const tetherPeers: PeerGpsObservation[] = [];
		for (const peer of peers) {
			if (!lastCoLocatedPeerIds.has(peer.memberId)) continue;
			if (!isPeerFresh(peer, nowMs)) continue;
			tetherPeers.push(peer);
		}
		if (tetherPeers.length === 0) {
			return null;
		}
		const origin = tetherPeers[0];
		const cosLat = Math.max(0.1, Math.cos(origin.lat * DEG_TO_RAD));
		const metersPerDegLon = METERS_PER_DEG_LAT * cosLat;
		let sumW = 0;
		let sumE = 0;
		let sumN = 0;
		for (const peer of tetherPeers) {
			const eastM = (peer.lon - origin.lon) * metersPerDegLon;
			const northM = (peer.lat - origin.lat) * METERS_PER_DEG_LAT;
			const w = 1 / (peer.accuracy ** 2 + TETHER_FORMATION_VARIANCE_M2);
			sumW += w;
			sumE += w * eastM;
			sumN += w * northM;
		}
		return {
			lat: origin.lat + sumN / sumW / METERS_PER_DEG_LAT,
			lon: origin.lon + sumE / sumW / metersPerDegLon,
			accuracy: Math.sqrt(1 / sumW),
			source: "group-tether",
			fusedPeerCount: tetherPeers.length,
		};
	}

	if (!Number.isFinite(selfFix.lat) || !Number.isFinite(selfFix.lon)) {
		return null;
	}

	const selfAcc =
		Number.isFinite(selfFix.accuracy) && selfFix.accuracy > 0 ? selfFix.accuracy : 15;

	const eligible: PeerGpsObservation[] = [];
	for (const peer of peers) {
		if (!isPeerFresh(peer, nowMs)) continue;

		const dist = haversineMeters(selfFix.lat, selfFix.lon, peer.lat, peer.lon);
		if (dist <= Math.max(35, selfAcc + peer.accuracy)) {
			eligible.push(peer);
		}
	}

	if (selfAcc <= 12 || eligible.length === 0) {
		return {
			lat: selfFix.lat,
			lon: selfFix.lon,
			accuracy: selfAcc,
			source: "self",
			fusedPeerCount: 0,
		};
	}

	const cosLat = Math.max(1e-6, Math.cos(selfFix.lat * DEG_TO_RAD));
	const metersPerDegLon = METERS_PER_DEG_LAT * cosLat;

	const wSelf = 1 / Math.max(9, selfAcc ** 2);
	let sumW = wSelf;
	let sumEast = 0;
	let sumNorth = 0;

	for (const peer of eligible) {
		const eastM = (peer.lon - selfFix.lon) * metersPerDegLon;
		const northM = (peer.lat - selfFix.lat) * METERS_PER_DEG_LAT;
		const wPeer = 1 / (peer.accuracy ** 2 + GROUP_FORMATION_VARIANCE_M2);
		sumW += wPeer;
		sumEast += wPeer * eastM;
		sumNorth += wPeer * northM;
	}

	const fusedEastM = sumEast / sumW;
	const fusedNorthM = sumNorth / sumW;

	return {
		lat: selfFix.lat + fusedNorthM / METERS_PER_DEG_LAT,
		lon: selfFix.lon + fusedEastM / metersPerDegLon,
		accuracy: Math.sqrt(1 / sumW),
		source: "cooperative",
		fusedPeerCount: eligible.length,
	};
}
