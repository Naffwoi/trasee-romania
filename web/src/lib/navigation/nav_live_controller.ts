import type { SalvamontPoint } from "#lib/emergency/salvamont_resolver.ts";
import {
	createSosModalAttemptTracker,
	resolveOwnSos,
	runWithBusyFlag,
	sendSosWithAttempt,
	type BusyFlag,
} from "#lib/emergency/sos_actions.ts";
import {
	clearHeartbeat,
	createLiveGroup,
	createReport,
	joinLiveGroup,
	leaveLiveGroup,
	mergeReportIntoList,
	mergeSosIntoList,
	pingLiveGroup,
	playSosTone,
	respondToSos,
	sendHeartbeat,
	subscribeWebPushIfSupported,
	triggerSos,
	updateSos,
	voteReport,
	type GroupMemberDto,
	type ReportVoteType,
	type SosAlertDto,
	type SosReason,
	type TrailReportCategory,
} from "#lib/live/live_client.ts";
import type { Trail } from "#lib/models/trail.ts";
import {
	computeDirectRescueRoute,
	haversineMeters,
	type DirectRescueRouteResult,
	type NavTerrainClient,
} from "#lib/navigation/index.ts";
import {
	createNavStreamManager,
	getEffectiveResponderOrigin,
} from "#lib/navigation/nav_live_stream.ts";
import type { NavPageState } from "#lib/navigation/nav_session_util.ts";
import type { PwaPowerGovernor } from "#lib/navigation/pwa_power_governor.ts";
import type * as M from "maplibre-gl";

export interface NavLiveControllerDeps {
	nav: NavPageState;
	getMap: () => M.Map | null;
	getTrail: () => Trail;
	getTerrainClient: () => NavTerrainClient | null;
	getPowerGovernor: () => PwaPowerGovernor | null;
	getActiveSampler: () => (lat: number, lon: number) => number | null;
	getLocaleCode: () => string;
	getLatestFix: () => {
		lat: number;
		lon: number;
		accuracy: number;
		altitude: number | null;
		heading: number | null;
		speed: number | null;
	} | null;
	getForwardAlongTrackMeters: () => number;
	getResolveHeadingDeg: () => number | null;
	getCurrentWatchHighAccuracy: () => boolean;
	rebindGeolocationWatch: (highAccuracy: boolean) => void;
	setCoLocatedPeerIds: (ids: Set<string>) => void;
	syncNavGeoJson: () => void;
	onFocusGroupMember: (member: GroupMemberDto) => void;
	onRespondSosFromMarker?: (sos: SosAlertDto) => Promise<void>;
}

export function createNavLiveController(deps: NavLiveControllerDeps) {
	const { nav } = deps;
	const sosAttemptTracker = createSosModalAttemptTracker();
	const sosBusyFlag: BusyFlag = {
		get: () => nav.sosBusy,
		set: (busy) => (nav.sosBusy = busy),
	};
	const alertedSosIds = new Set<string>();
	let lastHeartbeatSentAt = 0;
	let lastGroupPingAt = 0;
	let lastGroupPingPos: { lat: number; lon: number } | null = null;
	let lastMySosPatchAt = 0;
	let lastMySosPos: { lat: number; lon: number } | null = null;
	let lastResponderUpdateAt = 0;
	let lastResponderPos: { lat: number; lon: number } | null = null;
	let lastRescueCalcPos: { lat: number; lon: number } | null = null;

	function origin() {
		return getEffectiveResponderOrigin({
			nav,
			trail: deps.getTrail(),
			latestFix: deps.getLatestFix(),
			activeSampler: deps.getActiveSampler(),
		});
	}

	async function computeRescueRouteToSos(
		sos: SosAlertDto,
	): Promise<DirectRescueRouteResult | null> {
		const orig = origin();
		const terrainClient = deps.getTerrainClient();
		if (!orig || !terrainClient) return null;
		lastRescueCalcPos = { lat: orig.lat, lon: orig.lon };
		return terrainClient.computeRescueRoute({
			fromLat: orig.lat,
			fromLon: orig.lon,
			fromEle: orig.ele,
			targetLat: sos.lat,
			targetLon: sos.lon,
			targetEle: sos.ele,
			mode: nav.offTrailMode,
			locale: deps.getLocaleCode(),
		});
	}

	async function computeRescueRouteToSalvamont(
		point: SalvamontPoint,
	): Promise<DirectRescueRouteResult | null> {
		const orig = origin();
		if (!orig) return null;
		lastRescueCalcPos = { lat: orig.lat, lon: orig.lon };
		const terrainClient = deps.getTerrainClient();
		if (terrainClient) {
			return terrainClient.computeRescueRoute({
				fromLat: orig.lat,
				fromLon: orig.lon,
				fromEle: orig.ele,
				targetLat: point.lat,
				targetLon: point.lon,
				targetEle: point.ele > 0 ? point.ele : 0,
				mode: nav.offTrailMode,
				locale: deps.getLocaleCode(),
			});
		}
		return computeDirectRescueRoute({
			fromLat: orig.lat,
			fromLon: orig.lon,
			fromEle: orig.ele,
			targetLat: point.lat,
			targetLon: point.lon,
			targetEle: point.ele > 0 ? point.ele : 0,
			trailPoints: nav.activePoints,
			sampler: deps.getActiveSampler(),
			mode: nav.offTrailMode,
			locale: deps.getLocaleCode(),
		});
	}

	function ingestSosListWithTone(incomingList: SosAlertDto[]) {
		for (const s of incomingList) {
			if (!s.isMine && s.status === "active" && !alertedSosIds.has(s.id)) {
				alertedSosIds.add(s.id);
				playSosTone();
			}
		}
		nav.liveSosAlerts = incomingList;
	}

	async function triggerHeartbeatNow(force = false) {
		const latestFix = deps.getLatestFix();
		if (!latestFix) return;
		const now = Date.now();
		const isStationary = deps.getPowerGovernor()?.snapshot().isStationary ?? false;
		const minInterval = isStationary ? 110_000 : 18_000;
		if (!force && now - lastHeartbeatSentAt < minInterval) return;
		lastHeartbeatSentAt = now;
		const res = await sendHeartbeat({
			trailId: deps.getTrail().id,
			lat: latestFix.lat,
			lon: latestFix.lon,
			ele: nav.userEle ?? latestFix.altitude,
			inNavigation: true,
			stationary: isStationary,
		});
		if (res) {
			nav.activeHikersCount = res.activeHikers30m;
			nav.liveReports = res.reports;
			ingestSosListWithTone(res.sosAlerts);
		}
	}

	async function triggerGroupPingIfDue(force = false) {
		const latestFix = deps.getLatestFix();
		if (!nav.groupSession || !latestFix) return;
		const now = Date.now();
		const movedM = lastGroupPingPos
			? haversineMeters(
					lastGroupPingPos.lat,
					lastGroupPingPos.lon,
					latestFix.lat,
					latestFix.lon,
				)
			: Infinity;
		const isStationary = deps.getPowerGovernor()?.snapshot().isStationary ?? false;
		const minIntervalMs = isStationary ? 45_000 : movedM >= 4 ? 5_500 : 18_000;
		if (!force && now - lastGroupPingAt < minIntervalMs) return;

		lastGroupPingAt = now;
		lastGroupPingPos = { lat: latestFix.lat, lon: latestFix.lon };
		const code = nav.groupSession.code;
		const updated = await pingLiveGroup(code, {
			lat: latestFix.lat,
			lon: latestFix.lon,
			ele: nav.userEle ?? latestFix.altitude,
			accuracy: nav.effectiveAccuracyM ?? latestFix.accuracy,
			heading: deps.getResolveHeadingDeg(),
			speed: latestFix.speed,
			alongTrackM: deps.getForwardAlongTrackMeters(),
			inNavigation: true,
			stationary: isStationary,
		});
		if (updated && nav.groupSession?.code === code) {
			nav.groupSession = {
				...nav.groupSession,
				...updated,
				trailId: updated.trailId || nav.groupSession.trailId,
				expiresAt: updated.expiresAt || nav.groupSession.expiresAt,
			};
		}
	}

	async function handleVoteReport(reportId: string, vote: ReportVoteType) {
		nav.votedReportMap = { ...nav.votedReportMap, [reportId]: vote };
		const updated = await voteReport(reportId, vote);
		if (updated) {
			nav.liveReports = mergeReportIntoList(nav.liveReports, updated);
		} else if (vote === "dismiss" || vote === "spam") {
			nav.snoozedReportIds = { ...nav.snoozedReportIds, [reportId]: true };
		}
	}

	async function handleRespondSos(sos: SosAlertDto) {
		const orig = origin();
		if (!orig) return;
		deps.getPowerGovernor()?.resetToMoving(Date.now());
		if (!deps.getCurrentWatchHighAccuracy()) {
			deps.rebindGeolocationWatch(true);
		}
		await runWithBusyFlag(
			sosBusyFlag,
			async () => {
				nav.activeRescueSosId = sos.id;
				const initialRoute = await computeRescueRouteToSos(sos);
				nav.activeRescueRoute = initialRoute;
				deps.syncNavGeoJson();

				void deps
					.getTerrainClient()
					?.prefetchCorridor(
						[
							{ lat: orig.lat, lon: orig.lon },
							{ lat: sos.lat, lon: sos.lon },
						],
						350,
					)
					.then(async () => {
						if (nav.activeRescueSosId === sos.id) {
							nav.activeRescueRoute = await computeRescueRouteToSos(sos);
							deps.syncNavGeoJson();
						}
					});

				lastResponderUpdateAt = Date.now();
				lastResponderPos = { lat: orig.lat, lon: orig.lon };
				const updated = await respondToSos(sos.id, {
					status: "coming",
					lat: orig.lat,
					lon: orig.lon,
					ele: orig.ele,
					distanceM:
						initialRoute?.distanceM ??
						haversineMeters(orig.lat, orig.lon, sos.lat, sos.lon),
					etaSec: initialRoute?.estimatedSeconds ?? 0,
				});
				if (updated) {
					nav.liveSosAlerts = mergeSosIntoList(nav.liveSosAlerts, updated);
				} else {
					nav.liveSosAlerts = nav.liveSosAlerts.map((item) =>
						item.id === sos.id ? { ...item, amResponding: true } : item,
					);
				}
			},
			undefined,
		);
	}

	const stream = createNavStreamManager({
		nav,
		getTrail: deps.getTrail,
		getMap: deps.getMap,
		getLocaleCode: deps.getLocaleCode,
		alertedSosIds,
		computeRescueRouteToSos,
		triggerHeartbeatNow,
		handleVoteReport,
		handleRespondSos: (sos) =>
			deps.onRespondSosFromMarker ? deps.onRespondSosFromMarker(sos) : handleRespondSos(sos),
		onFocusGroupMember: deps.onFocusGroupMember,
		syncNavGeoJson: deps.syncNavGeoJson,
	});

	return {
		getEffectiveResponderOrigin: origin,
		markMySosSent(pos: { lat: number; lon: number }) {
			lastMySosPatchAt = Date.now();
			lastMySosPos = pos;
		},
		markResponderUpdated(pos: { lat: number; lon: number }) {
			lastResponderUpdateAt = Date.now();
			lastResponderPos = pos;
		},
		resetRescueCalcPos() {
			lastRescueCalcPos = null;
		},
		getStreamHandle: stream.getStreamHandle,
		closeStream: stream.closeStream,
		openNavLiveStream: stream.openStream,
		syncLiveMapOverlays: stream.syncOverlays,
		ingestSosListWithTone,
		computeRescueRouteToSos,
		triggerHeartbeatNow,
		triggerGroupPingIfDue,
		handleRouteToSalvamont: async (point: SalvamontPoint) => {
			nav.activeRescueSosId = null;
			nav.activeSalvamontTarget = point;
			nav.activeRescueRoute = await computeRescueRouteToSalvamont(point);
			deps.syncNavGeoJson();
		},
		handleSubmitReport: async (payload: {
			category: TrailReportCategory;
			note: string;
			photoBlob?: Blob | null;
			photoFilename?: string;
			photoVerified?: boolean;
		}) => {
			const orig = origin();
			if (!orig) return;
			nav.liveBusy = true;
			try {
				const totalDist =
					nav.activePoints.length > 0
						? nav.activePoints[nav.activePoints.length - 1].distanceM
						: 0;
				const forwardAlongM = nav.reversed
					? Math.max(0, totalDist - nav.alongTrackMeters)
					: nav.alongTrackMeters;
				const created = await createReport({
					trailId: deps.getTrail().id,
					category: payload.category,
					note: payload.note,
					lat: orig.lat,
					lon: orig.lon,
					ele: orig.ele,
					alongTrackM: forwardAlongM,
					photoBlob: payload.photoBlob,
					photoFilename: payload.photoFilename,
					photoVerified: payload.photoVerified,
				});
				if (created) {
					nav.votedReportMap = { ...nav.votedReportMap, [created.id]: "confirm" };
					nav.liveReports = mergeReportIntoList(nav.liveReports, created);
				}
			} finally {
				nav.liveBusy = false;
			}
		},
		handleVoteReport,
		handleSnoozeReport: (reportId: string) => {
			nav.snoozedReportIds = { ...nav.snoozedReportIds, [reportId]: true };
		},
		handleTriggerSos: async (payload: {
			reason: SosReason;
			message: string;
			requesterName: string;
		}): Promise<boolean> => {
			const orig = origin();
			if (!orig) return false;
			deps.getPowerGovernor()?.resetToMoving(Date.now());
			if (!deps.getCurrentWatchHighAccuracy()) {
				deps.rebindGeolocationWatch(true);
			}
			const trail = deps.getTrail();
			return runWithBusyFlag(
				sosBusyFlag,
				async () => {
					try {
						const created = await sendSosWithAttempt(
							sosAttemptTracker,
							trail.id,
							(identity) =>
								triggerSos({
									trailId: trail.id,
									reason: payload.reason,
									message: payload.message,
									requesterName: payload.requesterName,
									lat: orig.lat,
									lon: orig.lon,
									ele: orig.ele,
									clientSosId: identity.clientSosId,
									sosClaimSecret: identity.sosClaimSecret,
								}),
						);
						if (created) {
							lastMySosPatchAt = Date.now();
							lastMySosPos = { lat: orig.lat, lon: orig.lon };
							nav.liveSosAlerts = mergeSosIntoList(nav.liveSosAlerts, created);
							return true;
						}
						return false;
					} catch {
						return false;
					}
				},
				false,
			);
		},
		handleResolveMySos: async (myActiveSos: SosAlertDto | null): Promise<boolean> => {
			if (!myActiveSos) return false;
			return runWithBusyFlag(
				sosBusyFlag,
				async () => {
					const res = await resolveOwnSos(myActiveSos.id, nav.liveSosAlerts, updateSos);
					nav.liveSosAlerts = res.alerts;
					if (res.ok) sosAttemptTracker.reset();
					return res.ok;
				},
				false,
			);
		},
		handleRespondSos,
		handleCancelRespondSos: async (sos: SosAlertDto) => {
			const orig = origin();
			nav.activeRescueSosId = null;
			nav.activeRescueRoute = null;
			lastRescueCalcPos = null;
			deps.syncNavGeoJson();
			if (!orig) return;
			const updated = await respondToSos(sos.id, {
				status: "cancelled",
				lat: orig.lat,
				lon: orig.lon,
				ele: orig.ele,
				distanceM: 0,
				etaSec: 0,
			});
			if (updated) {
				nav.liveSosAlerts = mergeSosIntoList(nav.liveSosAlerts, updated);
			} else {
				nav.liveSosAlerts = nav.liveSosAlerts.map((item) =>
					item.id === sos.id ? { ...item, amResponding: false } : item,
				);
			}
		},
		handleCreateGroup: async (displayName: string) => {
			nav.groupBusy = true;
			try {
				const orig = origin();
				const latestFix = deps.getLatestFix();
				const created = await createLiveGroup({
					displayName,
					trailId: deps.getTrail().id,
					lat: latestFix ? latestFix.lat : (orig?.lat ?? null),
					lon: latestFix ? latestFix.lon : (orig?.lon ?? null),
					ele: nav.userEle ?? orig?.ele ?? null,
					accuracy: nav.effectiveAccuracyM ?? latestFix?.accuracy ?? null,
					alongTrackM: deps.getForwardAlongTrackMeters(),
					inNavigation: true,
				});
				if (created) {
					nav.savedGroupName = displayName;
					nav.groupSession = created;
					stream.getStreamHandle()?.updateGroupCode(created.code);
				}
			} finally {
				nav.groupBusy = false;
			}
		},
		handleJoinGroup: async (code: string, displayName: string) => {
			nav.groupBusy = true;
			try {
				const orig = origin();
				const latestFix = deps.getLatestFix();
				const joined = await joinLiveGroup(code, {
					displayName,
					trailId: deps.getTrail().id,
					lat: latestFix ? latestFix.lat : (orig?.lat ?? null),
					lon: latestFix ? latestFix.lon : (orig?.lon ?? null),
					ele: nav.userEle ?? orig?.ele ?? null,
					accuracy: nav.effectiveAccuracyM ?? latestFix?.accuracy ?? null,
					alongTrackM: deps.getForwardAlongTrackMeters(),
					inNavigation: true,
				});
				if (joined) {
					nav.savedGroupName = displayName;
					nav.groupSession = joined;
					stream.getStreamHandle()?.updateGroupCode(joined.code);
				}
			} finally {
				nav.groupBusy = false;
			}
		},
		handleLeaveGroup: async () => {
			if (!nav.groupSession) return;
			const code = nav.groupSession.code;
			nav.groupBusy = true;
			try {
				await leaveLiveGroup(code);
				nav.groupSession = null;
				deps.setCoLocatedPeerIds(new Set());
				stream.getStreamHandle()?.updateGroupCode(null);
			} finally {
				nav.groupBusy = false;
			}
		},
		handleEnableWebPush: async () => {
			const orig = origin();
			const status = await subscribeWebPushIfSupported(
				orig?.lat ?? null,
				orig?.lon ?? null,
				deps.getTrail().id,
				{ requestPermission: true },
			);
			if (status === "subscribed") nav.pushSubscribed = true;
		},
		syncActiveSosAfterFix(
			raw: { lat: number; lon: number },
			altitude: number | null,
			myActiveSos: SosAlertDto | null,
		) {
			if (myActiveSos) {
				const movedMine =
					!lastMySosPos ||
					haversineMeters(lastMySosPos.lat, lastMySosPos.lon, raw.lat, raw.lon) >= 25;
				if (movedMine && Date.now() - lastMySosPatchAt >= 15_000) {
					lastMySosPatchAt = Date.now();
					lastMySosPos = { lat: raw.lat, lon: raw.lon };
					void updateSos(myActiveSos.id, {
						lat: raw.lat,
						lon: raw.lon,
						ele: nav.userEle ?? altitude,
					}).then((updated) => {
						if (updated) nav.liveSosAlerts = mergeSosIntoList(nav.liveSosAlerts, updated);
					});
				}
			}

			if (nav.activeRescueSosId) {
				const targetSos = nav.liveSosAlerts.find(
					(s) => s.id === nav.activeRescueSosId && s.status === "active",
				);
				if (targetSos) {
					const movedForRoute =
						!lastRescueCalcPos ||
						haversineMeters(
							lastRescueCalcPos.lat,
							lastRescueCalcPos.lon,
							raw.lat,
							raw.lon,
						) >= 15;
					if (movedForRoute) {
						void computeRescueRouteToSos(targetSos).then((r) => {
							nav.activeRescueRoute = r;
							deps.syncNavGeoJson();
						});
					}
					const movedForApi =
						!lastResponderPos ||
						haversineMeters(
							lastResponderPos.lat,
							lastResponderPos.lon,
							raw.lat,
							raw.lon,
						) >= 30;
					if (
						nav.activeRescueRoute &&
						movedForApi &&
						Date.now() - lastResponderUpdateAt >= 18_000
					) {
						lastResponderUpdateAt = Date.now();
						lastResponderPos = { lat: raw.lat, lon: raw.lon };
						void respondToSos(targetSos.id, {
							status: "coming",
							lat: raw.lat,
							lon: raw.lon,
							ele: nav.userEle ?? altitude,
							distanceM: nav.activeRescueRoute.distanceM,
							etaSec: nav.activeRescueRoute.estimatedSeconds,
						}).then((updated) => {
							if (updated) {
								nav.liveSosAlerts = mergeSosIntoList(nav.liveSosAlerts, updated);
							}
						});
					}
				}
			}
		},
		destroy() {
			if (deps.getLatestFix()) void clearHeartbeat();
			stream.closeStream();
			stream.destroyMarkers();
		},
	};
}

export type NavLiveController = ReturnType<typeof createNavLiveController>;
