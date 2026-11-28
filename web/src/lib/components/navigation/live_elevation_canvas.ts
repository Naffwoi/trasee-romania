import {
	createSalvamontProjectionCache,
	shouldSkipElevationRedraw,
	type ElevationRenderSnapshot,
	type SalvamontProjectionCache,
} from "#lib/components/navigation/live_elevation_helpers.ts";
import {
	colorForGrade,
	createReportDistanceResolver,
	interpolateElevationAt,
	resolveGroupMemberDistanceAlong,
	safeMemberColor,
	sliceWindow,
	type ChartGroupPin,
	type ChartOverlayState,
	type ChartReportPin,
} from "#lib/components/navigation/live_elevation_math.ts";
import { getSalvamontDataset } from "#lib/emergency/salvamont_resolver.ts";
import {
	getReportCategoryMeta,
	isReportVisibleOnMap,
	type GroupMemberDto,
	type TrailReportDto,
} from "#lib/live/live_client.ts";
import { getGroupMemberInitials } from "#lib/live/report_markers.ts";
import type {
	NavTrackPoint,
	OffTrailRerouteResult,
	TrailSolarForecast,
} from "#lib/navigation/index.ts";

export function createElevationCanvasRenderer() {
	const resolveReportDistanceAlong = createReportDistanceResolver();
	const salvamontProjectionCache: SalvamontProjectionCache = createSalvamontProjectionCache();
	let lastRenderSnapshot: ElevationRenderSnapshot | null = null;

	const EMPTY_OVERLAYS: ChartOverlayState = {
		markerOverlay: { x: 0, y: 0, visible: false },
		reportPinsOverlay: [],
		groupPinsOverlay: [],
		rescueTargetOverlay: { x: 0, y: 0, visible: false },
	};

	return function render(params: {
		canvas: HTMLCanvasElement | null;
		pts: NavTrackPoint[];
		alongM: number;
		rescueActive: boolean;
		activeReroute: OffTrailRerouteResult | null;
		activeReports: TrailReportDto[];
		activeGroupMembers: GroupMemberDto[];
		solarForecast: TrailSolarForecast | null;
		isRev: boolean;
		zoom: "2km" | "full";
		width: number;
		height: number;
		isDark: boolean;
		expanded: boolean;
		curEle: number;
	}): ChartOverlayState | null {
		const {
			canvas,
			pts,
			alongM,
			rescueActive,
			activeReroute,
			activeReports,
			activeGroupMembers,
			solarForecast,
			isRev,
			zoom,
			width,
			height,
			isDark,
			expanded,
			curEle,
		} = params;

		if (!canvas || !expanded) {
			lastRenderSnapshot = null;
			return EMPTY_OVERLAYS;
		}

		const dpr = typeof window !== "undefined" ? Math.min(window.devicePixelRatio || 1, 3) : 1;
		const chartTotalDist = pts.length > 0 ? pts[pts.length - 1].distanceM : 0;
		if (pts.length < 2 || chartTotalDist <= 0) {
			lastRenderSnapshot = null;
			const targetW = Math.round(width * dpr);
			const targetH = Math.round(height * dpr);
			if (canvas.width !== targetW) canvas.width = targetW;
			if (canvas.height !== targetH) canvas.height = targetH;
			const ctx = canvas.getContext("2d");
			if (ctx) {
				ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
				ctx.clearRect(0, 0, width, height);
			}
			return EMPTY_OVERLAYS;
		}

		let minDistM = 0;
		let maxDistM = chartTotalDist;
		if (!rescueActive && zoom === "2km" && chartTotalDist > 2000) {
			const anchor = Math.max(0, Math.min(alongM, chartTotalDist));
			minDistM = Math.max(0, Math.min(anchor - 250, chartTotalDist - 2000));
			maxDistM = Math.min(chartTotalDist, minDistM + 2000);
			if (activeReroute && activeReroute.rejoinAlongTrackM > maxDistM - 100) {
				maxDistM = Math.min(chartTotalDist, activeReroute.rejoinAlongTrackM + 250);
			}
		}
		const distSpan = Math.max(1, maxDistM - minDistM);
		const padLeft = 40;
		const padRight = 12;
		const padTop = 12;
		const padBottom = 18;
		const plotW = Math.max(10, width - padLeft - padRight);
		const plotH = Math.max(10, height - padTop - padBottom);

		const nextSnapshot: ElevationRenderSnapshot = {
			canvas,
			points: pts,
			rescueActive,
			reroute: activeReroute,
			reports: activeReports,
			groupMembers: activeGroupMembers,
			solarForecast,
			reversed: isRev,
			zoom,
			width,
			height,
			dpr,
			isDark,
			expanded,
			alongM,
			curEle,
			distSpan,
			plotW,
		};
		if (shouldSkipElevationRedraw(lastRenderSnapshot, nextSnapshot)) {
			return null;
		}
		lastRenderSnapshot = nextSnapshot;

		const targetW = Math.round(width * dpr);
		const targetH = Math.round(height * dpr);
		if (canvas.width !== targetW) canvas.width = targetW;
		if (canvas.height !== targetH) canvas.height = targetH;
		const ctx = canvas.getContext("2d");
		if (!ctx) return null;

		ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
		ctx.clearRect(0, 0, width, height);

		let minEle = Infinity;
		let maxEle = -Infinity;
		for (const p of pts) {
			if (p.distanceM >= minDistM - 50 && p.distanceM <= maxDistM + 50) {
				if (p.ele < minEle) minEle = p.ele;
				if (p.ele > maxEle) maxEle = p.ele;
			}
		}
		if (Number.isFinite(curEle)) {
			minEle = Math.min(minEle, curEle);
			maxEle = Math.max(maxEle, curEle);
		}
		if (activeReroute) {
			minEle = Math.min(minEle, activeReroute.rejoinEleM);
			maxEle = Math.max(maxEle, activeReroute.rejoinEleM);
			for (const rp of activeReroute.points) {
				minEle = Math.min(minEle, rp.ele);
				maxEle = Math.max(maxEle, rp.ele);
			}
		}
		if (!Number.isFinite(minEle) || !Number.isFinite(maxEle)) {
			minEle = 0;
			maxEle = 100;
		}
		const rawSpan = Math.max(20, maxEle - minEle);
		const yMin = minEle - rawSpan * 0.1;
		const yMax = maxEle + rawSpan * 0.22;
		const ySpan = Math.max(1, yMax - yMin);

		const toX = (d: number) => padLeft + ((d - minDistM) / distSpan) * plotW;
		const toY = (e: number) => padTop + (1 - (e - yMin) / ySpan) * plotH;

		const gridColor = isDark ? "rgba(255,255,255,0.10)" : "rgba(15,23,42,0.08)";
		const labelColor = isDark ? "rgba(226,232,240,0.72)" : "rgba(71,85,105,0.85)";
		ctx.font = "600 10px Figtree, system-ui, sans-serif";
		ctx.lineWidth = 1;
		for (const frac of [0, 0.5, 1]) {
			const eleVal = minEle + (maxEle - minEle) * frac;
			const y = toY(eleVal);
			ctx.strokeStyle = gridColor;
			ctx.beginPath();
			ctx.moveTo(padLeft, y);
			ctx.lineTo(width - padRight, y);
			ctx.stroke();

			ctx.fillStyle = labelColor;
			ctx.textAlign = "right";
			ctx.textBaseline = "middle";
			ctx.fillText(`${Math.round(eleVal)}m`, padLeft - 5, y);
		}

		ctx.textAlign = "center";
		ctx.textBaseline = "top";
		for (const frac of [0, 0.5, 1]) {
			const dVal = minDistM + distSpan * frac;
			const x = toX(dVal);
			const label =
				dVal >= 1000 ? `${(dVal / 1000).toFixed(1)} km` : `${Math.round(dVal)} m`;
			ctx.fillStyle = labelColor;
			ctx.textAlign = frac === 0 ? "left" : frac === 1 ? "right" : "center";
			ctx.fillText(label, x, height - padBottom + 4);
		}

		if (!rescueActive) {
			const walkedEndM = Math.min(maxDistM, Math.max(minDistM, alongM));
			const walkedSeg = sliceWindow(pts, minDistM, walkedEndM);
			if (walkedSeg.length >= 2) {
				ctx.save();
				ctx.beginPath();
				ctx.moveTo(toX(walkedSeg[0].distM), padTop + plotH);
				for (const p of walkedSeg) {
					ctx.lineTo(toX(p.distM), toY(p.ele));
				}
				ctx.lineTo(toX(walkedSeg[walkedSeg.length - 1].distM), padTop + plotH);
				ctx.closePath();
				ctx.fillStyle = "rgba(138, 154, 148, 0.16)";
				ctx.fill();

				ctx.beginPath();
				ctx.moveTo(toX(walkedSeg[0].distM), toY(walkedSeg[0].ele));
				for (let i = 1; i < walkedSeg.length; i++) {
					ctx.lineTo(toX(walkedSeg[i].distM), toY(walkedSeg[i].ele));
				}
				ctx.strokeStyle = "#8A9A94";
				ctx.lineWidth = 2.5;
				ctx.lineJoin = "round";
				ctx.lineCap = "round";
				ctx.stroke();
				ctx.restore();
			}
		}

		const upcomingStartM = activeReroute
			? Math.max(minDistM, Math.min(maxDistM, activeReroute.rejoinAlongTrackM))
			: Math.max(minDistM, Math.min(maxDistM, alongM));
		const upcomingSeg = sliceWindow(pts, upcomingStartM, maxDistM);
		if (upcomingSeg.length >= 2) {
			ctx.save();
			ctx.beginPath();
			ctx.moveTo(toX(upcomingSeg[0].distM), padTop + plotH);
			for (const p of upcomingSeg) {
				ctx.lineTo(toX(p.distM), toY(p.ele));
			}
			ctx.lineTo(toX(upcomingSeg[upcomingSeg.length - 1].distM), padTop + plotH);
			ctx.closePath();
			ctx.fillStyle = rescueActive
				? "rgba(182, 47, 36, 0.16)"
				: isDark
					? "rgba(111, 179, 164, 0.18)"
					: "rgba(31, 90, 78, 0.12)";
			ctx.fill();

			if (!rescueActive && solarForecast?.ridgeShadeAlongM != null) {
				const shadeStart = Math.max(minDistM, solarForecast.ridgeShadeAlongM);
				if (shadeStart < maxDistM) {
					ctx.save();
					ctx.fillStyle = "rgba(20, 36, 32, 0.10)";
					ctx.fillRect(toX(shadeStart), padTop, toX(maxDistM) - toX(shadeStart), plotH);
					ctx.restore();
				}
			}
			if (!rescueActive && solarForecast?.civilDuskAlongM != null) {
				const duskStart = Math.max(minDistM, solarForecast.civilDuskAlongM);
				if (duskStart < maxDistM) {
					ctx.save();
					ctx.fillStyle = "rgba(20, 36, 32, 0.22)";
					ctx.fillRect(toX(duskStart), padTop, toX(maxDistM) - toX(duskStart), plotH);
					ctx.restore();
				}
			}

			ctx.lineWidth = 3;
			ctx.lineCap = "round";
			ctx.lineJoin = "round";
			ctx.strokeStyle = rescueActive ? "#B62F24" : isDark ? "#6FB3A4" : colorForGrade(0);
			ctx.beginPath();
			ctx.moveTo(toX(upcomingSeg[0].distM), toY(upcomingSeg[0].ele));
			for (let i = 1; i < upcomingSeg.length; i++) {
				ctx.lineTo(toX(upcomingSeg[i].distM), toY(upcomingSeg[i].ele));
			}
			ctx.stroke();
			ctx.restore();
		}

		if (activeReroute) {
			const clampedAlong = Math.max(minDistM, Math.min(maxDistM, alongM));
			const clampedRejoin = Math.max(
				minDistM,
				Math.min(maxDistM, activeReroute.rejoinAlongTrackM),
			);
			const startX = toX(clampedAlong);
			const startY = toY(curEle);
			const endX = toX(clampedRejoin);
			const endY = toY(activeReroute.rejoinEleM);

			ctx.save();
			ctx.setLineDash([6, 4]);
			ctx.strokeStyle = "#4A9183";
			ctx.lineWidth = 3;
			ctx.lineCap = "round";
			ctx.lineJoin = "round";
			ctx.beginPath();
			if (
				activeReroute.points.length >= 2 &&
				Math.abs(clampedRejoin - clampedAlong) >= 5 &&
				activeReroute.distanceM > 0
			) {
				ctx.moveTo(startX, startY);
				for (let i = 1; i < activeReroute.points.length - 1; i++) {
					const rp = activeReroute.points[i];
					const f = rp.distanceM / activeReroute.distanceM;
					const d = clampedAlong + f * (clampedRejoin - clampedAlong);
					ctx.lineTo(toX(d), toY(rp.ele));
				}
				ctx.lineTo(endX, endY);
			} else {
				ctx.moveTo(startX, startY);
				ctx.lineTo(endX, endY);
			}
			ctx.stroke();
			ctx.setLineDash([]);

			ctx.beginPath();
			ctx.arc(endX, endY, 4.5, 0, Math.PI * 2);
			ctx.fillStyle = "#1F5A4E";
			ctx.fill();
			ctx.strokeStyle = "#ffffff";
			ctx.lineWidth = 1.8;
			ctx.stroke();
			ctx.restore();
		}

		const nextReportPins: ChartReportPin[] = [];
		if (!rescueActive && activeReports.length > 0) {
			const nowMs = Date.now();
			for (const rep of activeReports) {
				if (!isReportVisibleOnMap(rep, nowMs)) continue;
				const dAlong = resolveReportDistanceAlong(rep, pts, isRev, chartTotalDist);
				if (dAlong === null || dAlong < minDistM || dAlong > maxDistM) continue;
				const rx = toX(dAlong);
				const rEle = interpolateElevationAt(pts, dAlong);
				const ry = toY(rEle);
				const pinY = Math.max(11, ry - 15);
				const meta = getReportCategoryMeta(rep.category);

				ctx.save();
				ctx.strokeStyle = meta.color;
				ctx.lineWidth = 1.5;
				ctx.beginPath();
				ctx.moveTo(rx, ry);
				ctx.lineTo(rx, pinY + 6);
				ctx.stroke();

				ctx.beginPath();
				ctx.arc(rx, ry, 3, 0, Math.PI * 2);
				ctx.fillStyle = meta.color;
				ctx.fill();
				ctx.restore();

				nextReportPins.push({
					id: rep.id,
					x: rx,
					y: pinY,
					emoji: meta.emoji,
					label: meta.labelRo,
					color: meta.color,
				});
			}
		}

		if (!rescueActive && pts.length >= 2) {
			const projectedSalvamont = salvamontProjectionCache.getProjected(
				pts,
				getSalvamontDataset().points,
				300,
			);
			for (const sp of projectedSalvamont) {
				const dAlong = sp.distanceM;
				if (dAlong < minDistM || dAlong > maxDistM) continue;
				const sx = toX(dAlong);
				const sy = toY(sp.ele);
				const badgeY = Math.max(12, sy - 16);

				ctx.save();
				ctx.strokeStyle = "#142420";
				ctx.lineWidth = 1.5;
				ctx.beginPath();
				ctx.moveTo(sx, sy);
				ctx.lineTo(sx, badgeY + 6);
				ctx.stroke();

				ctx.fillStyle = "#142420";
				ctx.strokeStyle = "#ffffff";
				ctx.lineWidth = 1.5;
				ctx.beginPath();
				ctx.roundRect(sx - 6, badgeY - 6, 12, 12, 3);
				ctx.fill();
				ctx.stroke();

				ctx.strokeStyle = "#ffffff";
				ctx.lineWidth = 1.8;
				ctx.beginPath();
				ctx.moveTo(sx, badgeY - 3);
				ctx.lineTo(sx, badgeY + 3);
				ctx.moveTo(sx - 3, badgeY);
				ctx.lineTo(sx + 3, badgeY);
				ctx.stroke();
				ctx.restore();
			}
		}

		const nextGroupPins: ChartGroupPin[] = [];
		if (!rescueActive && activeGroupMembers.length > 0) {
			for (const member of activeGroupMembers) {
				if (member.isSelf) continue;
				const dAlong = resolveGroupMemberDistanceAlong(
					member,
					pts,
					isRev,
					chartTotalDist,
				);
				if (dAlong === null || dAlong < minDistM || dAlong > maxDistM) continue;
				const gx = toX(dAlong);
				const gEle = interpolateElevationAt(pts, dAlong);
				const gy = toY(gEle);
				const pinY = Math.max(11, gy - 14);
				const color = safeMemberColor(member.colorHex);

				ctx.save();
				ctx.strokeStyle = color;
				ctx.lineWidth = 1.4;
				ctx.beginPath();
				ctx.moveTo(gx, gy);
				ctx.lineTo(gx, pinY + 6);
				ctx.stroke();

				ctx.beginPath();
				ctx.arc(gx, gy, 3, 0, Math.PI * 2);
				ctx.fillStyle = color;
				ctx.fill();
				ctx.restore();

				nextGroupPins.push({
					memberId: member.memberId,
					x: gx,
					y: pinY,
					initials: getGroupMemberInitials(member.displayName),
					label: member.displayName,
					color,
				});
			}
		}

		const rescueTargetOverlay = rescueActive
			? {
					x: toX(pts[pts.length - 1].distanceM),
					y: Math.max(14, toY(pts[pts.length - 1].ele) - 12),
					visible: true,
				}
			: { x: 0, y: 0, visible: false };

		const clampedMarkerDist = Math.max(minDistM, Math.min(maxDistM, alongM));
		const mx = toX(clampedMarkerDist);
		const markerEle = activeReroute
			? curEle
			: interpolateElevationAt(pts, clampedMarkerDist);
		const my = toY(markerEle);

		ctx.save();
		ctx.beginPath();
		ctx.arc(mx, my, 8, 0, Math.PI * 2);
		ctx.fillStyle = "rgba(31, 90, 78, 0.25)";
		ctx.fill();

		ctx.beginPath();
		ctx.arc(mx, my, 5, 0, Math.PI * 2);
		ctx.fillStyle = "#1F5A4E";
		ctx.fill();
		ctx.strokeStyle = "#ffffff";
		ctx.lineWidth = 2;
		ctx.stroke();
		ctx.restore();

		return {
			markerOverlay: {
				x: mx,
				y: my,
				visible: alongM >= minDistM - 5 && alongM <= maxDistM + 5,
			},
			reportPinsOverlay: nextReportPins,
			groupPinsOverlay: nextGroupPins,
			rescueTargetOverlay,
		};
	};
}
