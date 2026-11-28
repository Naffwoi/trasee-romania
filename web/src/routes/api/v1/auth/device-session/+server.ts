import { errorJson } from "#lib/server/api_error_envelope.ts";
import { proxyAccountJson, resolveAuthHeader } from "#lib/server/backend_proxy.ts";
import type { RequestEvent } from "@sveltejs/kit";

export async function POST(event: RequestEvent) {
    if (!resolveAuthHeader(event)) {
        return errorJson(401, "unauthorized", "Unauthorized");
    }
    return proxyAccountJson(event, "/auth/device-session", "POST");
}
