import { proxyDeviceAccountRequest } from "#lib/server/auth_cache.ts";
import type { RequestEvent } from "@sveltejs/kit";

export async function GET(event: RequestEvent) {
    return proxyDeviceAccountRequest(event, "/account/devices", "GET");
}
