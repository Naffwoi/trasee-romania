import {
	forwardBackendFetch,
	resolveAuthHeader,
	toProxiedJsonResponse,
} from "#lib/server/backend_proxy.ts";
import type { RequestEvent } from "@sveltejs/kit";

const ALLOWED_QUERY_PARAMS = ["tab", "limit", "cursor", "lat", "lon", "radiusM"] as const;

export async function GET(event: RequestEvent): Promise<Response> {
	const params = new URLSearchParams();
	for (const key of ALLOWED_QUERY_PARAMS) {
		const value = event.url.searchParams.get(key)?.trim();
		if (value) {
			params.set(key, value);
		}
	}

	const qs = params.toString();
	const backendPath = `/community/reels${qs ? `?${qs}` : ""}`;

	const headers: Record<string, string> = {
		Accept: "application/json",
	};
	const authHeader = resolveAuthHeader(event);
	if (authHeader) {
		headers.Authorization = authHeader;
	}

	const result = await forwardBackendFetch(event, backendPath, {
		method: "GET",
		headers,
	});
	if ("error" in result) {
		return result.error;
	}

	return toProxiedJsonResponse(result.response);
}
