import {
	computeHybridOffTrailReroute,
	FAR_PREVIEW_THRESHOLD_METERS,
	haversineMeters,
	type EtaCalculator,
	type NavMatchResult,
	type NavTerrainClient,
	type ObstaclePolygon,
} from "#lib/navigation/index.ts";
import type { NavMapController } from "#lib/navigation/nav_map_controller.ts";
import type { NavPageState } from "#lib/navigation/nav_session_util.ts";

export function createRerouteCoordinator(deps: {
	nav: NavPageState;
	getIsCycling: () => boolean;
	getLocaleCode: () => string;
	getTerrainClient: () => NavTerrainClient | null;
	getEtaCalculator: () => EtaCalculator | null;
	getLastRealFixMs: () => number | null;
	getCustomObstacles: () => ObstaclePolygon[] | null;
	getMapController: () => NavMapController;
	activeSampler: (lat: number, lon: number) => number | null;
	syncNavGeoJson: () => void;
}) {
	const { nav } = deps;
	let lastReroutePos: { lat: number; lon: number } | null = null;
	let lastHybridRerouteAt = 0;
	let lastHybridReroutePos: { lat: number; lon: number } | null = null;
	let hybridReqSeq = 0;
	let localRerouteSeq = 0;

	function reset() {
		lastReroutePos = null;
		lastHybridReroutePos = null;
		hybridReqSeq++;
		localRerouteSeq++;
	}

	function recompute(
		fix: { lat: number; lon: number; altitude: number | null },
		matched: NavMatchResult,
		force = false,
	): void {
		const terrainClient = deps.getTerrainClient();
		if (
			!matched.isOffTrail ||
			matched.crossTrackMeters > FAR_PREVIEW_THRESHOLD_METERS ||
			nav.activePoints.length === 0 ||
			!terrainClient
		) {
			reset();
			nav.reroute = null;
			return;
		}

		const evalUserEle =
			fix.altitude !== null && Number.isFinite(fix.altitude)
				? fix.altitude
				: (deps.activeSampler(fix.lat, fix.lon) ?? matched.matchedEle);

		const shouldRunLocal =
			force ||
			!nav.reroute ||
			!lastReroutePos ||
			haversineMeters(lastReroutePos.lat, lastReroutePos.lon, fix.lat, fix.lon) >= 15;
		if (!shouldRunLocal) return;

		const { obstacles, preferredPaths } = deps
			.getMapController()
			.gatherCorridorObstacles(fix.lat, fix.lon, matched, deps.getCustomObstacles());

		lastReroutePos = { lat: fix.lat, lon: fix.lon };
		const lSeq = ++localRerouteSeq;
		void terrainClient
			.computeReroute({
				userLat: fix.lat,
				userLon: fix.lon,
				userEle: evalUserEle,
				lastAlongTrackM: matched.alongTrackMeters,
				mode: nav.offTrailMode,
				locale: deps.getLocaleCode(),
				obstacles,
				preferredPaths,
			})
			.then((localRes) => {
				if (lSeq !== localRerouteSeq || !nav.matchResult?.isOffTrail || nav.isFarPreview) {
					return;
				}
				nav.reroute = localRes;
				const etaCalc = deps.getEtaCalculator();
				if (etaCalc) {
					const extra = localRes
						? {
								distanceM: localRes.distanceM,
								durationSec: localRes.estimatedSeconds,
								ascentM: localRes.ascentM,
								rejoinAlongTrackM: localRes.rejoinAlongTrackM,
							}
						: null;
					nav.etaSnapshot = etaCalc.compute(
						nav.alongTrackMeters,
						deps.getLastRealFixMs() ?? Date.now(),
						extra,
					);
				}
				deps.syncNavGeoJson();

				const now = Date.now();
				const movedHybrid =
					!lastHybridReroutePos ||
					haversineMeters(
						lastHybridReroutePos.lat,
						lastHybridReroutePos.lon,
						fix.lat,
						fix.lon,
					) >= 20;
				if (localRes && (force || movedHybrid || now - lastHybridRerouteAt >= 10_000)) {
					const hSeq = ++hybridReqSeq;
					lastHybridRerouteAt = now;
					lastHybridReroutePos = { lat: fix.lat, lon: fix.lon };
					void computeHybridOffTrailReroute({
						userLat: fix.lat,
						userLon: fix.lon,
						userEle: evalUserEle,
						trailPoints: nav.activePoints,
						lastAlongTrackM: matched.alongTrackMeters,
						sampler: deps.activeSampler,
						mode: nav.offTrailMode,
						locale: deps.getLocaleCode(),
						isCycling: deps.getIsCycling(),
						obstacles,
						preferredPaths,
						precomputedLocal: localRes,
						connectorSolver: (c) =>
							terrainClient.computeConnector({
								...c,
								userEle: evalUserEle,
								mode: nav.offTrailMode,
								obstacles,
								preferredPaths,
							}),
					}).then((hybridRes) => {
						if (hSeq !== hybridReqSeq) return;
						if (
							!nav.matchResult?.isOffTrail ||
							nav.isFarPreview ||
							nav.signalState === "degraded" ||
							nav.signalState === "coasting"
						) {
							return;
						}
						if (hybridRes) {
							nav.reroute = hybridRes;
							const etaNow = deps.getEtaCalculator();
							if (etaNow) {
								nav.etaSnapshot = etaNow.compute(
									nav.alongTrackMeters,
									deps.getLastRealFixMs() ?? Date.now(),
									{
										distanceM: hybridRes.distanceM,
										durationSec: hybridRes.estimatedSeconds,
										ascentM: hybridRes.ascentM,
										rejoinAlongTrackM: hybridRes.rejoinAlongTrackM,
									},
								);
							}
							deps.syncNavGeoJson();
						}
					});
				}
			});
	}

	return { reset, recompute };
}
