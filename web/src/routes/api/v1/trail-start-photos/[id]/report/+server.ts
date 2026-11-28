import { proxyAccountJson } from "#lib/server/backend_proxy.ts";
import type { RequestEvent } from "@sveltejs/kit";

export async function POST(event: RequestEvent) {
	const photoId = event.params.id?.trim() ?? "";
	if (!photoId) {
		return Response.json({ message: "missing_photo_id" }, { status: 400 });
	}
	return proxyAccountJson(
		event,
		`/api/v1/trail-start-photos/${encodeURIComponent(photoId)}/report`,
		"POST",
	);
}
