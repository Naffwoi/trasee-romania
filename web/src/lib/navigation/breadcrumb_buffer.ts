import type { FeatureCollection } from "geojson";
import { haversineMeters } from "./geo_math";

export const DEFAULT_BREADCRUMB_MAX_POINTS = 1000;
export const DEFAULT_BREADCRUMB_MIN_STEP_M = 5;
export const DEFAULT_BREADCRUMB_SYNC_MIN_INTERVAL_MS = 2000;
export const DEFAULT_BREADCRUMB_SYNC_MIN_POINTS = 3;

const EMPTY_FC: FeatureCollection = { type: "FeatureCollection", features: [] };

export interface BreadcrumbBufferOptions {
	maxPoints?: number;
	minStepM?: number;
	syncMinIntervalMs?: number;
	syncMinPoints?: number;
}

export class BreadcrumbBuffer {
	private coords: [number, number][] = [];
	private readonly maxPoints: number;
	private readonly minStepM: number;
	private readonly syncMinIntervalMs: number;
	private readonly syncMinPoints: number;
	private version = 0;
	private lastSyncedVersion = 0;
	private pendingSinceSync = 0;
	private lastSyncMs = -Infinity;

	constructor(options: BreadcrumbBufferOptions = {}) {
		this.maxPoints = Math.max(4, options.maxPoints ?? DEFAULT_BREADCRUMB_MAX_POINTS);
		this.minStepM = Math.max(0, options.minStepM ?? DEFAULT_BREADCRUMB_MIN_STEP_M);
		this.syncMinIntervalMs = Math.max(
			0,
			options.syncMinIntervalMs ?? DEFAULT_BREADCRUMB_SYNC_MIN_INTERVAL_MS,
		);
		this.syncMinPoints = Math.max(1, options.syncMinPoints ?? DEFAULT_BREADCRUMB_SYNC_MIN_POINTS);
	}

	get length(): number {
		return this.coords.length;
	}

	get coordinates(): readonly [number, number][] {
		return this.coords;
	}

	append(lon: number, lat: number): boolean {
		const last = this.coords[this.coords.length - 1];
		if (last && haversineMeters(last[1], last[0], lat, lon) < this.minStepM) {
			return false;
		}
		this.coords.push([lon, lat]);
		if (this.coords.length > this.maxPoints) {
			this.downsampleOlderHalf();
		}
		this.version++;
		this.pendingSinceSync++;
		return true;
	}

	shouldSync(nowMs: number, force = false): boolean {
		if (force) {
			return this.coords.length >= 2 || this.version !== this.lastSyncedVersion;
		}
		if (this.version === this.lastSyncedVersion) {
			return false;
		}
		if (this.coords.length < 2) {
			return this.lastSyncedVersion > 0;
		}
		if (this.lastSyncedVersion === 0) {
			return true;
		}
		return (
			this.pendingSinceSync >= this.syncMinPoints ||
			nowMs - this.lastSyncMs >= this.syncMinIntervalMs
		);
	}

	markSynced(nowMs: number): void {
		this.lastSyncedVersion = this.version;
		this.pendingSinceSync = 0;
		this.lastSyncMs = nowMs;
	}

	toFeatureCollection(): FeatureCollection {
		if (this.coords.length < 2) {
			return EMPTY_FC;
		}
		return {
			type: "FeatureCollection",
			features: [
				{
					type: "Feature",
					properties: {},
					geometry: {
						type: "LineString",
						coordinates: this.coords,
					},
				},
			],
		};
	}

	reset(): void {
		this.coords = [];
		this.version++;
		this.pendingSinceSync = 0;
		this.lastSyncMs = -Infinity;
	}

	private downsampleOlderHalf(): void {
		const splitIdx = Math.floor(this.coords.length / 2);
		const thinned: [number, number][] = [this.coords[0]];
		for (let i = 2; i < splitIdx; i += 2) {
			thinned.push(this.coords[i]);
		}
		for (let i = splitIdx; i < this.coords.length; i++) {
			thinned.push(this.coords[i]);
		}
		this.coords = thinned;
	}
}
