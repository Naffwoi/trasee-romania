import { haversineMeters } from "./geo_math";

export type PwaPowerState = "moving" | "scramble_grace" | "stationary_cabana_sleep";

export interface PwaPowerSnapshot {
	state: PwaPowerState;
	highAccuracyGps: boolean;
	isStationary: boolean;
	recommendedHeartbeatMs: number;
	recommendedGroupPingMs: number;
}

const STATIONARY_ANCHOR_RADIUS_M = 8.5;
const MOVING_SPEED_THRESHOLD_MPS = 0.4;
const GPS_SPEED_MAX_ACCURACY_M = 20;
const GPS_MOVE_CONSISTENT_FIXES = 3;
const DEFAULT_SLEEP_AFTER_MS = 90_000;
const EXPEDITION_SLEEP_AFTER_MS = 45_000;
const STEP_ACCEL_THRESHOLD_MPS2 = 1.2;
const STEP_MIN_GAP_MS = 280;
const STEP_WINDOW_MS = 2_500;

export class PwaPowerGovernor {
	private expeditionMode: boolean;
	private state: PwaPowerState = "moving";
	private anchorLat = NaN;
	private anchorLon = NaN;
	private stillSinceMs: number | null = null;
	private stepTimestampsMs: number[] = [];
	private displacedRun: Array<{ lat: number; lon: number }> = [];

	constructor(options?: { expeditionMode?: boolean }) {
		this.expeditionMode = options?.expeditionMode ?? false;
	}

	get currentState(): PwaPowerState {
		return this.state;
	}

	get isHighAccuracy(): boolean {
		return this.state !== "stationary_cabana_sleep";
	}

	setExpeditionMode(enabled: boolean): void {
		this.expeditionMode = enabled;
	}

	resetToMoving(nowMs = Date.now()): PwaPowerSnapshot {
		this.state = "moving";
		this.stillSinceMs = nowMs;
		this.stepTimestampsMs = [];
		this.displacedRun = [];
		return this.snapshot();
	}

	ingestFix(input: {
		lat: number;
		lon: number;
		speed?: number | null;
		accuracy?: number | null;
		nowMs?: number;
		hasActiveSos?: boolean;
	}): PwaPowerSnapshot {
		const nowMs = input.nowMs ?? Date.now();
		if (input.hasActiveSos) {
			this.anchorLat = input.lat;
			this.anchorLon = input.lon;
			return this.resetToMoving(nowMs);
		}

		const speedMps =
			input.speed !== undefined && input.speed !== null && Number.isFinite(input.speed)
				? Math.max(0, input.speed)
				: 0;
		const acc =
			input.accuracy === undefined || input.accuracy === null
				? 15
				: Number.isFinite(input.accuracy) && input.accuracy > 0
					? input.accuracy
					: 50;
		const speedSaysMoving =
			speedMps >= MOVING_SPEED_THRESHOLD_MPS && acc <= GPS_SPEED_MAX_ACCURACY_M;

		if (!Number.isFinite(this.anchorLat) || !Number.isFinite(this.anchorLon)) {
			this.anchorLat = input.lat;
			this.anchorLon = input.lon;
			this.stillSinceMs = speedSaysMoving ? null : nowMs;
			this.state = speedSaysMoving ? "moving" : "scramble_grace";
			this.displacedRun = [];
			return this.snapshot();
		}

		const distFromAnchorM = haversineMeters(
			this.anchorLat,
			this.anchorLon,
			input.lat,
			input.lon,
		);
		// Match Dart MountainPowerEngine: 8.5 m base anchor scaled by accuracy, capped [8.5, 22].
		const anchorRadiusM =
			acc > 8
				? Math.min(22, Math.max(STATIONARY_ANCHOR_RADIUS_M, STATIONARY_ANCHOR_RADIUS_M + 0.35 * acc))
				: STATIONARY_ANCHOR_RADIUS_M;

		let displacedConfirmed = false;
		if (distFromAnchorM > anchorRadiusM) {
			if (this.displacedRun.length > 0) {
				const prev = this.displacedRun[this.displacedRun.length - 1];
				if (haversineMeters(prev.lat, prev.lon, input.lat, input.lon) > Math.max(20, 2 * acc)) {
					this.displacedRun = [];
				}
			}
			this.displacedRun.push({ lat: input.lat, lon: input.lon });
			displacedConfirmed = this.displacedRun.length >= GPS_MOVE_CONSISTENT_FIXES;
		} else {
			this.displacedRun = [];
		}

		if (speedSaysMoving || displacedConfirmed) {
			this.anchorLat = input.lat;
			this.anchorLon = input.lon;
			this.stillSinceMs = null;
			this.state = "moving";
			this.stepTimestampsMs = [];
			this.displacedRun = [];
			return this.snapshot();
		}

		if (this.stillSinceMs === null) {
			this.anchorLat = input.lat;
			this.anchorLon = input.lon;
			this.stillSinceMs = nowMs;
		}

		const stillDurationMs = Math.max(0, nowMs - this.stillSinceMs);
		const sleepThresholdMs = this.expeditionMode
			? EXPEDITION_SLEEP_AFTER_MS
			: DEFAULT_SLEEP_AFTER_MS;

		this.state =
			stillDurationMs >= sleepThresholdMs ? "stationary_cabana_sleep" : "scramble_grace";
		return this.snapshot();
	}

	/**
	 * Processes linear acceleration (`DeviceMotionEvent.acceleration`, gravity-free) in m/s^2.
	 * Requires 2 distinct walking step peaks (`>= 1.2 m/s^2`, `>= 280 ms` apart within `2.5 s`)
	 * so setting the phone on a cabin table does not false-wake GPS.
	 */
	ingestLinearAcceleration(
		ax: number | null | undefined,
		ay: number | null | undefined,
		az: number | null | undefined,
		nowMs = Date.now(),
	): boolean {
		if (this.state !== "stationary_cabana_sleep") return false;
		const x = Number.isFinite(ax) ? Number(ax) : 0;
		const y = Number.isFinite(ay) ? Number(ay) : 0;
		const z = Number.isFinite(az) ? Number(az) : 0;
		const mag = Math.hypot(x, y, z);
		if (mag < STEP_ACCEL_THRESHOLD_MPS2) return false;

		this.stepTimestampsMs = this.stepTimestampsMs.filter((t) => nowMs - t <= STEP_WINDOW_MS);
		const lastStep = this.stepTimestampsMs[this.stepTimestampsMs.length - 1];
		if (lastStep !== undefined && nowMs - lastStep < STEP_MIN_GAP_MS) {
			return false;
		}
		this.stepTimestampsMs.push(nowMs);
		if (this.stepTimestampsMs.length >= 2) {
			this.state = "moving";
			this.stillSinceMs = null;
			this.stepTimestampsMs = [];
			this.displacedRun = [];
			return true;
		}
		return false;
	}

	snapshot(): PwaPowerSnapshot {
		const isStationary = this.state === "stationary_cabana_sleep";
		return {
			state: this.state,
			highAccuracyGps: !isStationary,
			isStationary,
			recommendedHeartbeatMs: isStationary ? 120_000 : 45_000,
			recommendedGroupPingMs: isStationary ? 45_000 : 6_000,
		};
	}
}
