import { afterEach, describe, expect, it, vi } from "vitest";
import { POST } from "./+server";

const VALID_TOKEN = "b".repeat(64);

async function forwardedBody(payload: Record<string, unknown>) {
	let sent: Record<string, unknown> | null = null;
	vi.stubGlobal(
		"fetch",
		vi.fn(async (_url: RequestInfo | URL, init?: RequestInit) => {
			sent = JSON.parse(String(init?.body));
			return Response.json({ ok: true });
		}) as typeof fetch,
	);
	const req = new Request("http://localhost/api/v1/live/heartbeat", {
		method: "POST",
		headers: { "X-Device-Token": VALID_TOKEN, "content-type": "application/json" },
		body: JSON.stringify(payload),
	});
	const res = await POST({ request: req, locals: {} } as never);
	expect(res.status).toBe(200);
	return sent as unknown as Record<string, unknown>;
}

describe("POST /api/v1/live/heartbeat", () => {
	afterEach(() => vi.restoreAllMocks());

	it("forwards presence:false so a coarse heartbeat is not recorded as full presence", async () => {
		const sent = await forwardedBody({ trailId: "t1", lat: 45.4, lon: 25.5, presence: false });
		expect(sent.presence).toBe(false);
	});

	it("forwards presence:true and omits a non-boolean presence", async () => {
		expect((await forwardedBody({ lat: 45.4, lon: 25.5, presence: true })).presence).toBe(true);
		expect("presence" in (await forwardedBody({ lat: 45.4, lon: 25.5, presence: "no" }))).toBe(false);
	});
});
