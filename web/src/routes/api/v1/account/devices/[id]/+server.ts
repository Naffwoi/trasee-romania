import { errorJson } from "#lib/server/api_error_envelope.ts";
import { proxyDeviceAccountRequest } from "#lib/server/auth_cache.ts";
import type { RequestEvent } from "@sveltejs/kit";

const SAFE_DEVICE_ID_RE = /^[A-Za-z0-9_-]{1,64}$/;

export async function DELETE(event: RequestEvent) {
    const id = (event.params.id ?? "").trim();
    if (!SAFE_DEVICE_ID_RE.test(id)) {
        return errorJson(400, "bad_request", "invalid_device_id");
    }
    return proxyDeviceAccountRequest(
        event,
        `/account/devices/${encodeURIComponent(id)}`,
        "DELETE",
        { invalidateOnSuccess: true },
    );
}
