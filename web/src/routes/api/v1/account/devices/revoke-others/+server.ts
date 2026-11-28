import { proxyDeviceAccountRequest } from "#lib/server/auth_cache.ts";
import type { RequestEvent } from "@sveltejs/kit";

export async function POST(event: RequestEvent) {
    return proxyDeviceAccountRequest(
        event,
        "/account/devices/revoke-others",
        "POST",
        { invalidateOnSuccess: true },
    );
}
