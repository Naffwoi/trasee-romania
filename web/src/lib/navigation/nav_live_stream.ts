import {
	connectLiveStream,
	fetchLiveGroup,
	mergeGroupMemberIntoList,
	mergeReportIntoList,
	mergeSosIntoList,
	playSosTone,
	removeGroupMemberFromList,
	type GroupMemberDto,
	type GroupSessionDto,
	type LiveStreamHandle,
	type ReportVoteType,
	type SosAlertDto,
	type TrailReportDto,
} from "#lib/live/live_client.ts";
import {
	syncGroupMapMarkers,
	syncReportMapMarkers,
	syncSosMapMarkers,
} from "#lib/live/report_markers.ts";
import type { Trail } from "#lib/models/trail.ts";
import type { PeerGpsObservation } from "#lib/navigation/index.ts";
import type { NavPageState } from "#lib/navigation/nav_session_util.ts";
import type * as M from "maplibre-gl";

export function buildPeerObservations(
	groupSession: GroupSessionDto | null,
	nowMs: number,
): PeerGpsObservation[] {
	if (!groupSession) return [];
	const out: PeerGpsObservation[] = [];
	for (const m of groupSession.members) {
		if (m.isSelf) continue;
		if (!Number.isFinite(m.lat) || !Number.isFinite(m.lon) || (m.lat === 0 && m.lon === 0)) {
			continue;
		}
		const parsedTs = m.updatedAt ? Date.parse(m.updatedAt) : NaN;
		const updatedAtMs =
			Number.isFinite(parsedTs) && parsedTs <= nowMs + 60_000 ? parsedTs : nowMs;
		out.push({
			memberId: m.memberId,
			lat: m.lat,
			lon: m.lon,
			accuracy: m.accuracy > 0 ? m.accuracy : 10,
			ele: m.ele,
			updatedAtMs,
		});
	}
	return out;
}

export function getEffectiveResponderOrigin(params: {
	nav: NavPageState;
	trail: Trail;
	latestFix: { lat: number; lon: number; altitude: number | null } | null;
	activeSampler: (lat: number, lon: number) => number | null;
}): { lat: number; lon: number; ele: number } | null {
	const { nav, trail, latestFix, activeSampler } = params;
	if (latestFix) {
		return {
			lat: latestFix.lat,
			lon: latestFix.lon,
			ele:
				nav.userEle ??
				latestFix.altitude ??
				activeSampler(latestFix.lat, latestFix.lon) ??
				0,
		};
	}
	if (nav.activePoints.length > 0) {
		const p = nav.activePoints[0];
		return { lat: p.lat, lon: p.lon, ele: p.ele };
	}
	if (trail.lat !== undefined && trail.lon !== undefined) {
		return { lat: trail.lat, lon: trail.lon, ele: 0 };
	}
	return null;
}

export function createNavStreamManager(deps: {
	nav: NavPageState;
	getTrail: () => Trail;
	getMap: () => M.Map | null;
	getLocaleCode: () => string;
	alertedSosIds: Set<string>;
	computeRescueRouteToSos: (sos: SosAlertDto) => Promise<NavPageState["activeRescueRoute"]>;
	triggerHeartbeatNow: (force?: boolean) => Promise<void>;
	handleVoteReport: (reportId: string, vote: ReportVoteType) => Promise<void>;
	handleRespondSos: (sos: SosAlertDto) => Promise<void>;
	onFocusGroupMember: (member: GroupMemberDto) => void;
	syncNavGeoJson: () => void;
}) {
	let streamHandle: LiveStreamHandle | null = null;
	let reportMarkers: M.Marker[] = [];
	let sosMarkers: M.Marker[] = [];
	let groupMarkers: M.Marker[] = [];

	return {
		getStreamHandle: () => streamHandle,
		closeStream() {
			streamHandle?.close();
			streamHandle = null;
		},
		openStream(initialGroupCode: string | null) {
			streamHandle?.close();
			const trail = deps.getTrail();
			const { nav } = deps;
			streamHandle = connectLiveStream({
				trailId: trail.id,
				lat: trail.lat ?? null,
				lon: trail.lon ?? null,
				groupCode: nav.groupSession?.code ?? initialGroupCode,
				callbacks: {
					onReportUpdate: (rep: TrailReportDto) => {
						nav.liveReports = mergeReportIntoList(nav.liveReports, rep);
					},
					onSosUpdate: (sos: SosAlertDto) => {
						if (
							!sos.isMine &&
							sos.status === "active" &&
							!deps.alertedSosIds.has(sos.id)
						) {
							deps.alertedSosIds.add(sos.id);
							playSosTone();
						}
						nav.liveSosAlerts = mergeSosIntoList(nav.liveSosAlerts, sos);
						if (nav.activeRescueSosId === sos.id) {
							if (sos.status === "active") {
								void deps.computeRescueRouteToSos(sos).then((r) => {
									nav.activeRescueRoute = r;
									deps.syncNavGeoJson();
								});
							} else {
								nav.activeRescueSosId = null;
								nav.activeRescueRoute = null;
								deps.syncNavGeoJson();
							}
						}
					},
					onGroupMemberUpdate: (member: GroupMemberDto) => {
						if (!nav.groupSession) return;
						nav.groupSession = {
							...nav.groupSession,
							members: mergeGroupMemberIntoList(nav.groupSession.members, member),
						};
					},
					onGroupMemberLeft: ({
						groupCode,
						memberId,
					}: {
						groupCode: string;
						memberId: string;
					}) => {
						if (!nav.groupSession || (groupCode && groupCode !== nav.groupSession.code)) {
							return;
						}
						nav.groupSession = {
							...nav.groupSession,
							members: removeGroupMemberFromList(nav.groupSession.members, memberId),
						};
					},
					onResyncRequired: () => {
						void deps.triggerHeartbeatNow(true);
						if (nav.groupSession) {
							void fetchLiveGroup(nav.groupSession.code).then((g) => {
								if (g) nav.groupSession = g;
							});
						}
					},
				},
			});
		},
		syncOverlays() {
			const map = deps.getMap();
			if (!map) return;
			const { nav } = deps;
			reportMarkers = syncReportMapMarkers(map, reportMarkers, nav.liveReports, {
				onVote: (id, v) => void deps.handleVoteReport(id, v),
			});
			sosMarkers = syncSosMapMarkers(map, sosMarkers, nav.liveSosAlerts, {
				onRespond: (sos) => void deps.handleRespondSos(sos),
			});
			const members = nav.groupSession?.members ?? [];
			groupMarkers = syncGroupMapMarkers(map, groupMarkers, members, {
				selfAlongTrackM: nav.alongTrackMeters,
				selfLat: nav.liveUserPos?.lat ?? null,
				selfLon: nav.liveUserPos?.lon ?? null,
				locale: deps.getLocaleCode(),
				onSelectMember: deps.onFocusGroupMember,
			});
		},
		destroyMarkers() {
			for (const m of reportMarkers) m.remove();
			reportMarkers = [];
			for (const m of sosMarkers) m.remove();
			sosMarkers = [];
			for (const m of groupMarkers) m.remove();
			groupMarkers = [];
		},
	};
}
