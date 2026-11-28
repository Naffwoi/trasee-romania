import {
	bearingDegrees,
	haversineMeters,
	interpolateTrackAtDistance,
	lowerBound,
	normalizeBearingDelta,
	projectOntoSegment,
} from "./geo_math";
import {
	FAR_PREVIEW_THRESHOLD_METERS,
	type NavGpsFix,
	type NavMatchResult,
	type NavTrackPoint,
	type RouteMapMatcherOptions,
} from "./types";

interface Hypothesis {
	segmentIndex: number;
	alongTrackMeters: number;
	score: number;
}

interface Candidate {
	segmentIndex: number;
	alongTrackMeters: number;
	crossTrackMeters: number;
	bearingDegrees: number;
}

interface GlobalNearestMatch {
	segmentIndex: number;
	alongTrackMeters: number;
	crossTrackMeters: number;
	matchedLat: number;
	matchedLon: number;
	matchedEle: number;
	currentGradePct: number;
}

function logGaussian(x: number, sigma: number): number {
	const s = sigma <= 0 ? 1e-6 : sigma;
	return -0.5 * (x * x) / (s * s);
}

const METERS_PER_DEGREE = 111_320;
const GRID_CELL_METERS = 200;
const CELL_OFFSET = 0x80000; // 524,288 cells (~104,857 km), exact in IEEE-754 53-bit ints
const CELL_STRIDE = 0x100000;

/**
 * Shared off-trail / canopy-corridor cross-track threshold (metres) used by
 * both `RouteMapMatcher` and `GpsPaceCoaster` (`XDUP-21`), matching Dart
 * `TrackPositionMatcher.matchDetailed`.
 */
export function computeOffTrailEntryThreshold(
	accuracy?: number | null,
	offTrailFloorM = 35,
): number {
	const acc =
		accuracy !== null && accuracy !== undefined && Number.isFinite(accuracy)
			? Math.max(0, accuracy)
			: 15;
	if (acc > 25) {
		return Math.max(offTrailFloorM, Math.min(140, 2.2 * acc));
	}
	return Math.max(offTrailFloorM, Math.min(75, 1.5 * acc));
}

/**
 * Online Viterbi HMM map matcher with loop/hairpin protection, 200m spatial
 * grid indexing (`XDUP-06`), and off-trail hysteresis.
 */
export class RouteMapMatcher {
	private readonly points: NavTrackPoint[];
	private readonly cumulative: number[];
	private readonly totalLength: number;

	private readonly originLat: number;
	private readonly originLon: number;
	private readonly originCosLat: number;
	private readonly segCosMidLat: Float64Array;
	private readonly segAbX: Float64Array;
	private readonly segAbY: Float64Array;
	private readonly segLenSq: Float64Array;
	private readonly spatialBuckets = new Map<number, Int32Array>();

	private readonly offTrailThresholdMeters: number;
	private readonly offTrailConfirmFixes: number;
	private readonly rejoinThresholdMeters: number;

	private readonly accuracyFloor = 8;
	private readonly transitionSigma = 12;
	private readonly headingSigma = 35;
	private readonly topK = 3;
	private readonly coldStartLookAhead = 1000;
	private readonly warmWindowFactor = 6;
	private readonly warmWindowFloor = 25;
	private readonly warmWindowCap = 180;
	private readonly warmWindowCapSpeedCoeff = 20;
	private readonly backMargin = 15;
	private readonly movingSpeedThreshold = 0.3;
	private readonly recoveryLookAhead = 600;
	private readonly recoveryTransitionSigmaMultiplier = 20;
	private readonly commitConfirmFixes = 3;

	private hypotheses: Hypothesis[] = [];
	private lastPos: { lat: number; lon: number } | null = null;
	private committedAtd = 0;
	private committedSegmentIndex = 0;
	private pendingJumpAtd: number | null = null;
	private pendingJumpFixes = 0;
	private isOffTrailState = false;
	private consecutiveOffTrailFixesCount = 0;

	constructor(points: NavTrackPoint[], options?: RouteMapMatcherOptions) {
		this.points = points;
		this.cumulative = points.map((p) => p.distanceM);
		this.totalLength = this.cumulative.length > 0 ? this.cumulative[this.cumulative.length - 1] : 0;
		this.offTrailThresholdMeters = options?.offTrailThresholdMeters ?? 35;
		this.offTrailConfirmFixes = Math.max(1, options?.offTrailConfirmFixes ?? 3);
		this.rejoinThresholdMeters = options?.rejoinThresholdMeters ?? 22;

		const segCount = Math.max(0, points.length - 1);
		this.segCosMidLat = new Float64Array(segCount);
		this.segAbX = new Float64Array(segCount);
		this.segAbY = new Float64Array(segCount);
		this.segLenSq = new Float64Array(segCount);
		if (segCount > 0) {
			this.originLat = points[0].lat;
			this.originLon = points[0].lon;
			this.originCosLat = Math.max(0.1, Math.cos((this.originLat * Math.PI) / 180));
			this.buildSpatialIndex(segCount);
		} else {
			this.originLat = 0;
			this.originLon = 0;
			this.originCosLat = 1;
		}
	}

	/** Number of populated 200m spatial grid cells (immutable per matcher instance). */
	get spatialBucketCount(): number {
		return this.spatialBuckets.size;
	}

	private static packCell(cx: number, cy: number): number {
		return (cx + CELL_OFFSET) * CELL_STRIDE + (cy + CELL_OFFSET);
	}

	private lonToCellX(lon: number): number {
		return Math.floor(
			((lon - this.originLon) * METERS_PER_DEGREE * this.originCosLat) / GRID_CELL_METERS,
		);
	}

	private latToCellY(lat: number): number {
		return Math.floor(((lat - this.originLat) * METERS_PER_DEGREE) / GRID_CELL_METERS);
	}

	private buildSpatialIndex(segCount: number): void {
		const tempBuckets = new Map<number, number[]>();
		for (let i = 0; i < segCount; i++) {
			const a = this.points[i];
			const b = this.points[i + 1];
			const cosMid = Math.cos((((a.lat + b.lat) * 0.5) * Math.PI) / 180);
			const abX = (b.lon - a.lon) * METERS_PER_DEGREE * cosMid;
			const abY = (b.lat - a.lat) * METERS_PER_DEGREE;
			this.segCosMidLat[i] = cosMid;
			this.segAbX[i] = abX;
			this.segAbY[i] = abY;
			this.segLenSq[i] = abX * abX + abY * abY;

			const cx0 = this.lonToCellX(Math.min(a.lon, b.lon));
			const cx1 = this.lonToCellX(Math.max(a.lon, b.lon));
			const cy0 = this.latToCellY(Math.min(a.lat, b.lat));
			const cy1 = this.latToCellY(Math.max(a.lat, b.lat));
			for (let cy = cy0; cy <= cy1; cy++) {
				for (let cx = cx0; cx <= cx1; cx++) {
					const key = RouteMapMatcher.packCell(cx, cy);
					let bucket = tempBuckets.get(key);
					if (bucket === undefined) {
						bucket = [];
						tempBuckets.set(key, bucket);
					}
					bucket.push(i);
				}
			}
		}
		for (const [key, list] of tempBuckets) {
			this.spatialBuckets.set(key, Int32Array.from(list));
		}
	}

	update(fix: NavGpsFix): NavMatchResult {
		if (this.points.length === 0) {
			return {
				isOffTrail: false,
				alongTrackMeters: 0,
				crossTrackMeters: 0,
				matchedLat: fix.lat,
				matchedLon: fix.lon,
				matchedEle: 0,
				currentGradePct: 0,
				segmentIndex: 0,
				consecutiveOffTrailFixes: 0,
			};
		}

		if (this.points.length === 1) {
			const p = this.points[0];
			const dist = haversineMeters(fix.lat, fix.lon, p.lat, p.lon);
			const threshold = this.computeThreshold(fix.accuracy);
			this.updateSinglePointOffTrail(dist, threshold);
			return {
				isOffTrail: this.isOffTrailState,
				alongTrackMeters: 0,
				crossTrackMeters: dist,
				matchedLat: p.lat,
				matchedLon: p.lon,
				matchedEle: p.ele,
				currentGradePct: p.gradePct,
				segmentIndex: 0,
				consecutiveOffTrailFixes: this.consecutiveOffTrailFixesCount,
			};
		}

		const prevPos = this.lastPos;
		const isFirstFix = prevPos === null;
		const groundDistance = isFirstFix
			? 0
			: haversineMeters(prevPos.lat, prevPos.lon, fix.lat, fix.lon);
		this.lastPos = { lat: fix.lat, lon: fix.lon };

		const threshold = this.computeThreshold(fix.accuracy);
		const teleportSnapThreshold = Math.max(90, threshold);
		const globalNearest = this.findGlobalNearest(fix.lat, fix.lon);

		if (this.isOffTrailState) {
			if (globalNearest.crossTrackMeters <= this.rejoinThresholdMeters) {
				this.snapToGlobalNearest(globalNearest);
				this.isOffTrailState = false;
				this.consecutiveOffTrailFixesCount = 0;
				return {
					isOffTrail: false,
					alongTrackMeters: globalNearest.alongTrackMeters,
					crossTrackMeters: globalNearest.crossTrackMeters,
					matchedLat: globalNearest.matchedLat,
					matchedLon: globalNearest.matchedLon,
					matchedEle: globalNearest.matchedEle,
					currentGradePct: globalNearest.currentGradePct,
					segmentIndex: globalNearest.segmentIndex,
					consecutiveOffTrailFixes: 0,
				};
			}

			this.consecutiveOffTrailFixesCount += 1;
			if (globalNearest.crossTrackMeters <= FAR_PREVIEW_THRESHOLD_METERS) {
				this.advanceCommittedAlongForwardCorridor(
					fix.lat,
					fix.lon,
					prevPos,
					groundDistance,
				);
			}
			const held = interpolateTrackAtDistance(this.points, this.committedAtd);
			return {
				isOffTrail: true,
				alongTrackMeters: this.committedAtd,
				crossTrackMeters: globalNearest.crossTrackMeters,
				matchedLat: held.lat,
				matchedLon: held.lon,
				matchedEle: held.ele,
				currentGradePct: held.gradePct,
				segmentIndex: this.committedSegmentIndex,
				consecutiveOffTrailFixes: this.consecutiveOffTrailFixesCount,
			};
		}

		const sources: Hypothesis[] =
			this.hypotheses.length > 0
				? this.hypotheses
				: [{ segmentIndex: 0, alongTrackMeters: 0, score: 0 }];

		let baseAtd = Infinity;
		let maxSourceAtd = -Infinity;
		for (const h of sources) {
			if (h.alongTrackMeters < baseAtd) baseAtd = h.alongTrackMeters;
			if (h.alongTrackMeters > maxSourceAtd) maxSourceAtd = h.alongTrackMeters;
		}

		const effSpeed = Math.max(0, fix.speed ?? 0);
		const effectiveWarmWindowCap =
			this.warmWindowCap + this.warmWindowCapSpeedCoeff * effSpeed;
		const plausibleStep = Math.max(
			this.warmWindowFloor,
			groundDistance * this.warmWindowFactor,
		);

		let candidates: Candidate[];
		let effectiveTransitionSigma = this.transitionSigma;

		if (isFirstFix) {
			const coldMax = Math.min(this.totalLength, baseAtd + this.coldStartLookAhead);
			const coldCandidates = this.candidatesInWindow(fix.lat, fix.lon, 0, coldMax);
			const bestColdCross = this.minCrossTrack(coldCandidates);
			if (bestColdCross <= threshold) {
				candidates = coldCandidates;
			} else {
				// Allow mid-trail starts while still preferring trailhead when near start.
				candidates = this.candidatesInWindow(fix.lat, fix.lon, 0, this.totalLength);
			}
		} else {
			const normalWindow = Math.min(
				effectiveWarmWindowCap,
				Math.max(this.warmWindowFloor, groundDistance * this.warmWindowFactor),
			);
			const normalMin = Math.max(0, baseAtd - this.backMargin);
			const normalMax = Math.min(this.totalLength, maxSourceAtd + normalWindow);
			const normalCandidates = this.candidatesInWindow(fix.lat, fix.lon, normalMin, normalMax);
			const bestNormalCross = this.minCrossTrack(normalCandidates);

			if (bestNormalCross > threshold) {
				if (
					bestNormalCross > teleportSnapThreshold &&
					globalNearest.crossTrackMeters <= this.rejoinThresholdMeters
				) {
					// Large single-fix jump along the trail (e.g. simulated teleport on-trail).
					this.snapToGlobalNearest(globalNearest);
					this.consecutiveOffTrailFixesCount = 0;
					this.isOffTrailState = false;
					return {
						isOffTrail: false,
						alongTrackMeters: globalNearest.alongTrackMeters,
						crossTrackMeters: globalNearest.crossTrackMeters,
						matchedLat: globalNearest.matchedLat,
						matchedLon: globalNearest.matchedLon,
						matchedEle: globalNearest.matchedEle,
						currentGradePct: globalNearest.currentGradePct,
						segmentIndex: globalNearest.segmentIndex,
						consecutiveOffTrailFixes: 0,
					};
				}

				const nextConsecutive = this.consecutiveOffTrailFixesCount + 1;

				if (globalNearest.crossTrackMeters > threshold) {
					this.consecutiveOffTrailFixesCount = nextConsecutive;
					if (nextConsecutive >= this.offTrailConfirmFixes) {
						this.isOffTrailState = true;
						if (globalNearest.crossTrackMeters <= FAR_PREVIEW_THRESHOLD_METERS) {
							this.advanceCommittedAlongForwardCorridor(
								fix.lat,
								fix.lon,
								prevPos,
								groundDistance,
							);
						}
					}
					const held = interpolateTrackAtDistance(this.points, this.committedAtd);
					return {
						isOffTrail: this.isOffTrailState,
						alongTrackMeters: this.committedAtd,
						crossTrackMeters: globalNearest.crossTrackMeters,
						matchedLat: held.lat,
						matchedLon: held.lon,
						matchedEle: held.ele,
						currentGradePct: held.gradePct,
						segmentIndex: this.committedSegmentIndex,
						consecutiveOffTrailFixes: this.consecutiveOffTrailFixesCount,
					};
				}

				this.consecutiveOffTrailFixesCount = nextConsecutive;

				if (nextConsecutive >= this.offTrailConfirmFixes) {
					const recMax = Math.min(this.totalLength, maxSourceAtd + this.recoveryLookAhead);
					candidates = this.candidatesInWindow(fix.lat, fix.lon, normalMin, recMax);
					effectiveTransitionSigma =
						this.transitionSigma * this.recoveryTransitionSigmaMultiplier;
				} else {
					candidates = normalCandidates;
				}
			} else {
				this.consecutiveOffTrailFixesCount = 0;
				candidates = normalCandidates;
			}
		}

		// Handle very first fix starting off-trail (requires offTrailConfirmFixes consecutive bad fixes).
		if (isFirstFix) {
			const bestCross = this.minCrossTrack(candidates);
			if (bestCross > threshold) {
				this.snapToGlobalNearest(globalNearest);
				this.consecutiveOffTrailFixesCount = 1;
				this.isOffTrailState = this.offTrailConfirmFixes <= 1;
				return {
					isOffTrail: this.isOffTrailState,
					alongTrackMeters: globalNearest.alongTrackMeters,
					crossTrackMeters: globalNearest.crossTrackMeters,
					matchedLat: globalNearest.matchedLat,
					matchedLon: globalNearest.matchedLon,
					matchedEle: globalNearest.matchedEle,
					currentGradePct: globalNearest.currentGradePct,
					segmentIndex: globalNearest.segmentIndex,
					consecutiveOffTrailFixes: 1,
				};
			}
		}

		const sigmaZ = Math.max(this.accuracyFloor, fix.accuracy ?? this.accuracyFloor);
		const useHeading =
			fix.heading !== null &&
			fix.heading !== undefined &&
			Number.isFinite(fix.heading) &&
			(fix.speed === null || fix.speed === undefined || fix.speed >= this.movingSpeedThreshold);

		const scored: Hypothesis[] = [];
		for (const c of candidates) {
			const headingDelta = useHeading
				? Math.abs(normalizeBearingDelta(c.bearingDegrees, fix.heading!))
				: 0;
			const emission =
				logGaussian(c.crossTrackMeters, sigmaZ) +
				(useHeading ? logGaussian(headingDelta, this.headingSigma) : 0);

			let best = -Infinity;
			if (isFirstFix) {
				best = -1e-6 * Math.abs(c.alongTrackMeters - baseAtd);
			} else {
				for (const source of sources) {
					const delta = c.alongTrackMeters - source.alongTrackMeters;
					if (delta < -this.backMargin) continue;
					const mismatch = Math.abs(delta - groundDistance);
					const transition = logGaussian(mismatch, effectiveTransitionSigma);
					const score = source.score + transition;
					if (score > best) best = score;
				}
			}
			if (best === -Infinity) continue;

			scored.push({
				segmentIndex: c.segmentIndex,
				alongTrackMeters: c.alongTrackMeters,
				score: best + emission,
			});
		}

		if (scored.length === 0) {
			const held = interpolateTrackAtDistance(this.points, this.committedAtd);
			return {
				isOffTrail: this.isOffTrailState,
				alongTrackMeters: this.committedAtd,
				crossTrackMeters: globalNearest.crossTrackMeters,
				matchedLat: held.lat,
				matchedLon: held.lon,
				matchedEle: held.ele,
				currentGradePct: held.gradePct,
				segmentIndex: this.committedSegmentIndex,
				consecutiveOffTrailFixes: this.consecutiveOffTrailFixesCount,
			};
		}

		scored.sort((a, b) => b.score - a.score);
		const globalBest = scored[0];

		const continuation = isFirstFix
			? null
			: this.findContinuation(scored, this.committedAtd, groundDistance, plausibleStep);

		let kept = scored.slice(0, this.topK);
		if (
			continuation !== null &&
			!kept.some(
				(h) =>
					h.segmentIndex === continuation.segmentIndex &&
					h.alongTrackMeters === continuation.alongTrackMeters,
			)
		) {
			kept = [...kept.slice(0, Math.max(0, this.topK - 1)), continuation];
		}

		const maxScore = Math.max(...kept.map((h) => h.score));
		this.hypotheses = kept.map((h) => ({
			segmentIndex: h.segmentIndex,
			alongTrackMeters: h.alongTrackMeters,
			score: h.score - maxScore,
		}));

		if (isFirstFix) {
			this.committedAtd = globalBest.alongTrackMeters;
			this.committedSegmentIndex = globalBest.segmentIndex;
			this.pendingJumpAtd = null;
			this.pendingJumpFixes = 0;
		} else {
			this.gateCommit(globalBest, plausibleStep, groundDistance);
		}

		const matched = interpolateTrackAtDistance(this.points, this.committedAtd);
		const crossTrack = haversineMeters(fix.lat, fix.lon, matched.lat, matched.lon);

		return {
			isOffTrail: this.isOffTrailState,
			alongTrackMeters: this.committedAtd,
			crossTrackMeters: crossTrack,
			matchedLat: matched.lat,
			matchedLon: matched.lon,
			matchedEle: matched.ele,
			currentGradePct: matched.gradePct,
			segmentIndex: this.committedSegmentIndex,
			consecutiveOffTrailFixes: this.consecutiveOffTrailFixesCount,
		};
	}

	private computeThreshold(accuracy?: number | null): number {
		return computeOffTrailEntryThreshold(accuracy, this.offTrailThresholdMeters);
	}

	private advanceCommittedAlongForwardCorridor(
		lat: number,
		lon: number,
		prevPos: { lat: number; lon: number } | null,
		groundDistance: number,
	): void {
		const winMin = Math.max(0, this.committedAtd - 15);
		const winMax = Math.min(
			this.totalLength,
			this.committedAtd + Math.max(400, 4 * groundDistance),
		);
		const corridorCandidates = this.candidatesInWindow(lat, lon, winMin, winMax);
		if (corridorCandidates.length === 0) return;

		const hasMoveBearing = prevPos !== null && groundDistance >= 3;
		const moveBearing = hasMoveBearing
			? bearingDegrees(prevPos.lat, prevPos.lon, lat, lon)
			: 0;

		const alignedCandidates = hasMoveBearing
			? corridorCandidates.filter(
					(c) => Math.abs(normalizeBearingDelta(moveBearing, c.bearingDegrees)) <= 95,
				)
			: corridorCandidates;
		const pool = alignedCandidates.length > 0 ? alignedCandidates : corridorCandidates;

		const expectedAtd = this.committedAtd + groundDistance;
		let forwardProj: Candidate = pool[0];
		for (let i = 1; i < pool.length; i++) {
			const c = pool[i];
			const strictlyCloser = c.crossTrackMeters < forwardProj.crossTrackMeters - 1e-3;
			const tieCloserToStep =
				Math.abs(c.crossTrackMeters - forwardProj.crossTrackMeters) <= 1e-3 &&
				Math.abs(c.alongTrackMeters - expectedAtd) <
					Math.abs(forwardProj.alongTrackMeters - expectedAtd);
			if (strictlyCloser || tieCloserToStep) {
				forwardProj = c;
			}
		}

		if (forwardProj.alongTrackMeters > this.committedAtd) {
			this.committedAtd = forwardProj.alongTrackMeters;
			this.committedSegmentIndex = forwardProj.segmentIndex;
			this.hypotheses = [
				{
					segmentIndex: this.committedSegmentIndex,
					alongTrackMeters: this.committedAtd,
					score: 0,
				},
			];
		}
	}

	private updateSinglePointOffTrail(dist: number, threshold: number): void {
		if (this.isOffTrailState) {
			if (dist <= this.rejoinThresholdMeters) {
				this.isOffTrailState = false;
				this.consecutiveOffTrailFixesCount = 0;
			} else {
				this.consecutiveOffTrailFixesCount += 1;
			}
			return;
		}
		if (dist > threshold) {
			this.consecutiveOffTrailFixesCount += 1;
			if (this.consecutiveOffTrailFixesCount >= this.offTrailConfirmFixes) {
				this.isOffTrailState = true;
			}
		} else {
			this.consecutiveOffTrailFixesCount = 0;
		}
	}

	private snapToGlobalNearest(nearest: GlobalNearestMatch): void {
		this.committedAtd = nearest.alongTrackMeters;
		this.committedSegmentIndex = nearest.segmentIndex;
		this.hypotheses = [
			{
				segmentIndex: nearest.segmentIndex,
				alongTrackMeters: nearest.alongTrackMeters,
				score: 0,
			},
		];
		this.pendingJumpAtd = null;
		this.pendingJumpFixes = 0;
	}

	private minCrossTrack(candidates: Candidate[]): number {
		let best = Infinity;
		for (const c of candidates) {
			if (c.crossTrackMeters < best) best = c.crossTrackMeters;
		}
		return best;
	}

	private findGlobalNearest(lat: number, lon: number): GlobalNearestMatch {
		let bestApprox = Infinity;
		let bestSeg = 0;
		let bestAtd = 0;
		let inspectedAny = false;

		const evaluateSegment = (i: number): void => {
			const a = this.points[i];
			const cosMid = this.segCosMidLat[i];
			const abX = this.segAbX[i];
			const abY = this.segAbY[i];
			const segLenSq = this.segLenSq[i];
			const apX = (lon - a.lon) * METERS_PER_DEGREE * cosMid;
			const apY = (lat - a.lat) * METERS_PER_DEGREE;
			const rawT = segLenSq > 0 ? (apX * abX + apY * abY) / segLenSq : 0;
			const t = rawT < 0 ? 0 : rawT > 1 ? 1 : rawT;
			const footX = apX - t * abX;
			const footY = apY - t * abY;
			const approxDist = Math.hypot(footX, footY);
			const segLen = this.cumulative[i + 1] - this.cumulative[i];
			const atd = this.cumulative[i] + t * segLen;

			const isStrictlyBetter = approxDist < bestApprox - 1e-3;
			const isTieCloserToCommitted =
				Math.abs(approxDist - bestApprox) <= 1e-3 &&
				Math.abs(atd - this.committedAtd) < Math.abs(bestAtd - this.committedAtd);

			if (isStrictlyBetter || isTieCloserToCommitted) {
				bestApprox = approxDist;
				bestSeg = i;
				bestAtd = atd;
			}
		};

		const qx = this.lonToCellX(lon);
		const qy = this.latToCellY(lat);

		// Fast path 1: 3x3 cells (600m x 600m) covers on-trail & near-off-trail fixes.
		for (let dy = -1; dy <= 1; dy++) {
			for (let dx = -1; dx <= 1; dx++) {
				const bucket = this.spatialBuckets.get(RouteMapMatcher.packCell(qx + dx, qy + dy));
				if (bucket === undefined) continue;
				inspectedAny = true;
				for (let k = 0; k < bucket.length; k++) {
					evaluateSegment(bucket[k]);
				}
			}
		}

		// Expand to 16-cell radius (3.2 km) if 3x3 had no segments or best match
		// could sit beyond the 1-cell margin.
		if (!inspectedAny || bestApprox > GRID_CELL_METERS) {
			for (let dy = -16; dy <= 16; dy++) {
				for (let dx = -16; dx <= 16; dx++) {
					if (dx >= -1 && dx <= 1 && dy >= -1 && dy <= 1) continue;
					const bucket = this.spatialBuckets.get(
						RouteMapMatcher.packCell(qx + dx, qy + dy),
					);
					if (bucket === undefined) continue;
					inspectedAny = true;
					for (let k = 0; k < bucket.length; k++) {
						evaluateSegment(bucket[k]);
					}
				}
			}
		}

		// Calm Preview Mode (> 3.2 km from track): linear scan fallback over precomputed segments.
		if (!inspectedAny) {
			for (let i = 0; i < this.points.length - 1; i++) {
				evaluateSegment(i);
			}
		}

		const a = this.points[bestSeg];
		const b = this.points[bestSeg + 1];
		const proj = projectOntoSegment(lat, lon, a.lat, a.lon, b.lat, b.lon);
		const segLen = this.cumulative[bestSeg + 1] - this.cumulative[bestSeg];
		return {
			segmentIndex: bestSeg,
			alongTrackMeters: this.cumulative[bestSeg] + proj.t * segLen,
			crossTrackMeters: proj.crossTrackMeters,
			matchedLat: proj.projectedLat,
			matchedLon: proj.projectedLon,
			matchedEle: a.ele + proj.t * (b.ele - a.ele),
			currentGradePct: a.gradePct + proj.t * (b.gradePct - a.gradePct),
		};
	}

	private gateCommit(
		globalBest: Hypothesis,
		plausibleStep: number,
		groundDistance: number,
	): void {
		const advance = globalBest.alongTrackMeters - this.committedAtd;
		if (advance <= plausibleStep) {
			this.committedAtd = globalBest.alongTrackMeters;
			this.committedSegmentIndex = globalBest.segmentIndex;
			this.pendingJumpAtd = null;
			this.pendingJumpFixes = 0;
			return;
		}

		const sameJump =
			this.pendingJumpAtd !== null &&
			Math.abs(globalBest.alongTrackMeters - this.pendingJumpAtd) <= plausibleStep;
		this.pendingJumpAtd = globalBest.alongTrackMeters;
		this.pendingJumpFixes = sameJump ? this.pendingJumpFixes + 1 : 1;

		if (this.pendingJumpFixes >= this.commitConfirmFixes) {
			this.committedAtd = globalBest.alongTrackMeters;
			this.committedSegmentIndex = globalBest.segmentIndex;
			this.pendingJumpAtd = null;
			this.pendingJumpFixes = 0;
		} else {
			this.committedAtd = Math.min(
				globalBest.alongTrackMeters,
				this.committedAtd + groundDistance,
			);
			this.committedSegmentIndex = this.shapeIndexForAlongTrack(this.committedAtd);
		}
	}

	private findContinuation(
		scored: Hypothesis[],
		committedAtd: number,
		groundDistance: number,
		plausibleStep: number,
	): Hypothesis | null {
		const target = committedAtd + groundDistance;
		let bestMatch: Hypothesis | null = null;
		let bestDistance = Infinity;
		for (const h of scored) {
			if (h.alongTrackMeters - committedAtd > plausibleStep) continue;
			const d = Math.abs(h.alongTrackMeters - target);
			if (d < bestDistance) {
				bestDistance = d;
				bestMatch = h;
			}
		}
		return bestMatch;
	}

	private shapeIndexForAlongTrack(atd: number): number {
		let idx = lowerBound(this.cumulative, atd);
		if (idx > 0) idx -= 1;
		return Math.min(this.points.length - 2, Math.max(0, idx));
	}

	private candidatesInWindow(
		lat: number,
		lon: number,
		minAtd: number,
		maxAtd: number,
	): Candidate[] {
		let start = lowerBound(this.cumulative, minAtd);
		if (start > 0) start -= 1;
		start = Math.min(this.points.length - 2, Math.max(0, start));

		const candidates: Candidate[] = [];
		for (let i = start; i < this.points.length - 1; i++) {
			if (this.cumulative[i] > maxAtd) break;
			if (this.cumulative[i + 1] < minAtd) continue;

			const a = this.points[i];
			const b = this.points[i + 1];
			const proj = projectOntoSegment(lat, lon, a.lat, a.lon, b.lat, b.lon);
			const segLen = this.cumulative[i + 1] - this.cumulative[i];
			const atd = this.cumulative[i] + proj.t * segLen;

			candidates.push({
				segmentIndex: i,
				alongTrackMeters: atd,
				crossTrackMeters: proj.crossTrackMeters,
				bearingDegrees:
					proj.segmentLengthMeters > 1e-3
						? proj.bearingDegrees
						: bearingDegrees(a.lat, a.lon, b.lat, b.lon),
			});
		}

		return candidates;
	}
}
