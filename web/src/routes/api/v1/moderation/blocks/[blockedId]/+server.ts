import { errorJson } from "#lib/server/api_error_envelope.ts";
import {
    forwardBackendFetch,
    resolveAuthHeader,
    toProxiedJsonResponse,
} from "#lib/server/backend_proxy.ts";
import type { RequestEvent } from "@sveltejs/kit";

const SAFE_ID_RE = /^[A-Za-z0-9_-]{1,128}$/;

export async function DELETE(event: RequestEvent) {
    const authHeader = resolveAuthHeader(event);
    if (!authHeader) {
        return Response.json({ message: "Unauthorized" }, { status: 401 });
    }

    const blockedId = (event.params.blockedId ?? "").trim();
    if (!SAFE_ID_RE.test(blockedId)) {
        return errorJson(400, "bad_request", "invalid_blocked_id");
    }

    const result = await forwardBackendFetch(
        event,
        `/moderation/blocks/${encodeURIComponent(blockedId)}`,
        {
            method: "DELETE",
            headers: {
                Authorization: authHeader,
                Accept: "application/json",
            },
        },
    );
    if ("error" in result) {
        return result.error;
    }

    return toProxiedJsonResponse(result.response);
}
