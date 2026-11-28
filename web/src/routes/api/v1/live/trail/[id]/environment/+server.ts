import {
	forwardAndProxyLiveJson,
	resolveActorId,
	resolveDeviceIdentity,
} from "#lib/server/live/device_identity.ts";
import type { RequestEvent } from "@sveltejs/kit";

const RFC3339_RE = /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}(?::\d{2}(?:\.\d{1,9})?)?(?:Z|[+-]\d{2}:\d{2})$/i;

export async function GET(event: RequestEvent) {
	const id = event.params.id?.trim();
	if (!id) {
		return Response.json({ message: "invalid_trail_id" }, { status: 400 });
	}

	const identity = resolveDeviceIdentity(event, { optional: true });
	if (!identity.ok) {
		return identity.response;
	}

	const qs = new URLSearchParams();
	const maxEleRaw = event.url.searchParams.get("maxEle")?.trim() ?? "";
	if (maxEleRaw) {
		const maxEle = Number(maxEleRaw);
		if (Number.isFinite(maxEle) && maxEle >= -500 && maxEle <= 9000) {
			qs.set("maxEle", String(Math.round(maxEle)));
		}
	}

	const arriveAtRaw = event.url.searchParams.get("arriveAt")?.trim() ?? "";
	if (
		arriveAtRaw &&
		arriveAtRaw.length <= 40 &&
		RFC3339_RE.test(arriveAtRaw) &&
		Number.isFinite(Date.parse(arriveAtRaw))
	) {
		qs.set("arriveAt", arriveAtRaw);
	}

	const topEleRaw = event.url.searchParams.get("topEle")?.trim() ?? "";
	if (topEleRaw) {
		const topEle = Number(topEleRaw);
		if (Number.isFinite(topEle) && topEle >= -500 && topEle <= 9000) {
			qs.set("topEle", String(Math.round(topEle)));
		}
	}

	const topLatRaw = event.url.searchParams.get("topLat")?.trim() ?? "";
	const topLonRaw = event.url.searchParams.get("topLon")?.trim() ?? "";
	if (topLatRaw && topLonRaw) {
		const topLat = Number(topLatRaw);
		const topLon = Number(topLonRaw);
		if (
			Number.isFinite(topLat) &&
			topLat >= -90 &&
			topLat <= 90 &&
			Number.isFinite(topLon) &&
			topLon >= -180 &&
			topLon <= 180
		) {
			qs.set("topLat", String(topLat));
			qs.set("topLon", String(topLon));
		}
	}

	const querySuffix = qs.size > 0 ? `?${qs.toString()}` : "";

	return forwardAndProxyLiveJson(
		`/trail/${encodeURIComponent(id)}/environment${querySuffix}`,
		{ method: "GET" },
		identity.deviceHash,
		resolveActorId(event),
	);
}
