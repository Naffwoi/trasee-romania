import {
	forwardAndProxyLiveJson,
	resolveActorId,
	resolveDeviceIdentity,
} from "#lib/server/live/device_identity.ts";
import { resolveAuthHeader } from "#lib/server/backend_proxy.ts";
import type { RequestEvent } from "@sveltejs/kit";

const ALLOWED_PERIODS = new Set(["month", "all", "friends"]);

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
	const periodRaw = event.url.searchParams.get("period")?.trim() ?? "";
	if (periodRaw && ALLOWED_PERIODS.has(periodRaw)) {
		qs.set("period", periodRaw);
	}

	const limitRaw = event.url.searchParams.get("limit")?.trim() ?? "";
	if (limitRaw) {
		const limit = Number(limitRaw);
		if (Number.isInteger(limit) && limit >= 1 && limit <= 50) {
			qs.set("limit", String(limit));
		}
	}

	const querySuffix = qs.size > 0 ? `?${qs.toString()}` : "";

	// The upstream resolves `me` / friends from the caller's auth token, so forward it.
	const authHeader = resolveAuthHeader(event);

	return forwardAndProxyLiveJson(
		`/trail/${encodeURIComponent(id)}/leaderboard${querySuffix}`,
		{ method: "GET", headers: authHeader ? { Authorization: authHeader } : {} },
		identity.deviceHash,
		resolveActorId(event),
	);
}
