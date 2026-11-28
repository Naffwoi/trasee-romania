import { proxyAccountJson } from "#lib/server/backend_proxy.ts";
import type { RequestEvent } from "@sveltejs/kit";

export async function POST(event: RequestEvent) {
    return proxyAccountJson(event, "/moderation/reports", "POST");
}
