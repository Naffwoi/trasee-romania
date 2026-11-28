// @vitest-environment node
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

vi.mock("maplibre-gl", () => {
	class MockPopup {
		setDOMContent() {
			return this;
		}
	}
	class MockMarker {
		setLngLat() {
			return this;
		}
		setPopup() {
			return this;
		}
		addTo() {
			return this;
		}
		remove() {}
	}
	return { Marker: MockMarker, Popup: MockPopup };
});

import { SOS_REQUEST_TIMEOUT_MS, triggerSos } from "./live_client.ts";
import {
	createSosModalAttemptTracker,
	runSosSend,
	SOS_SEND_ERROR_RO,
} from "#lib/emergency/sos_actions.ts";

const SOS_PARAMS = {
	trailId: "bucegi-1",
	reason: "injury" as const,
	lat: 45.41,
	lon: 25.45,
};

/** fetch that never settles unless its `init.signal` aborts (then rejects with the abort reason). */
function hangingFetch() {
	const seenSignals: Array<AbortSignal | null | undefined> = [];
	const fn = vi.fn((_input: RequestInfo | URL, init?: RequestInit) => {
		seenSignals.push(init?.signal);
		return new Promise<Response>((_resolve, reject) => {
			const signal = init?.signal;
			if (!signal) return; // hangs forever
			if (signal.aborted) {
				reject(signal.reason);
				return;
			}
			signal.addEventListener("abort", () => reject(signal.reason), { once: true });
		});
	});
	return { fn, seenSignals };
}

/** Fails fast (instead of hanging until the Vitest timeout) if `p` does not settle within `ms`. */
function within<T>(p: Promise<T>, ms: number): Promise<T> {
	return Promise.race([
		p,
		new Promise<T>((_, reject) =>
			setTimeout(() => reject(new Error(`did not settle within ${ms} ms`)), ms),
		),
	]);
}

describe("triggerSos 12 s timeout (H.1-1)", () => {
	const origWindow = globalThis.window;
	const origFetch = globalThis.fetch;

	beforeEach(() => {
		const store: Record<string, string> = {};
		(globalThis as Record<string, unknown>).window = {
			localStorage: {
				getItem: (k: string) => store[k] ?? null,
				setItem: (k: string, v: string) => {
					store[k] = v;
				},
				removeItem: (k: string) => {
					delete store[k];
				},
			},
		};
	});

	afterEach(() => {
		(globalThis as Record<string, unknown>).window = origWindow;
		globalThis.fetch = origFetch;
		vi.restoreAllMocks();
	});

	it("exports a 12 000 ms default SOS request timeout", () => {
		expect(SOS_REQUEST_TIMEOUT_MS).toBe(12_000);
	});

	it("aborts a never-resolving fetch and returns null within the timeout", async () => {
		const { fn, seenSignals } = hangingFetch();
		globalThis.fetch = fn as unknown as typeof fetch;

		const started = Date.now();
		const result = await within(triggerSos(SOS_PARAMS, { timeoutMs: 50 }), 2_000);
		const elapsed = Date.now() - started;

		expect(result).toBeNull();
		expect(elapsed).toBeLessThan(2_000);
		expect(fn).toHaveBeenCalledTimes(1);
		expect(seenSignals[0]).toBeInstanceOf(AbortSignal);
		expect(seenSignals[0]?.aborted).toBe(true);
	});

	it("always attaches an AbortSignal to the SOS POST, even with the default timeout", async () => {
		const timeoutSpy = vi.spyOn(AbortSignal, "timeout");
		const seen: Array<RequestInit | undefined> = [];
		globalThis.fetch = vi.fn(async (_input: RequestInfo | URL, init?: RequestInit) => {
			seen.push(init);
			return new Response(JSON.stringify({ sos: { id: "s1", status: "active" } }), {
				status: 200,
				headers: { "content-type": "application/json" },
			});
		}) as unknown as typeof fetch;

		const result = await triggerSos(SOS_PARAMS);
		expect(result?.id).toBe("s1");
		expect(seen[0]?.method).toBe("POST");
		expect(seen[0]?.signal).toBeInstanceOf(AbortSignal);
		expect(timeoutSpy).toHaveBeenCalledWith(SOS_REQUEST_TIMEOUT_MS);
	});

	it("returns null (never throws) on a network failure", async () => {
		globalThis.fetch = vi.fn(async () => {
			throw new TypeError("Failed to fetch");
		}) as unknown as typeof fetch;
		await expect(triggerSos(SOS_PARAMS, { timeoutMs: 50 })).resolves.toBeNull();
	});

	it("a timed-out SOS surfaces the 'Sună la 112' error instead of hanging the modal", async () => {
		const { fn } = hangingFetch();
		globalThis.fetch = fn as unknown as typeof fetch;

		const onTriggerSos = async () => (await triggerSos(SOS_PARAMS, { timeoutMs: 50 })) !== null;
		const outcome = await within(runSosSend(onTriggerSos, {}), 2_000);

		expect(outcome).toEqual({ ok: false, errorText: SOS_SEND_ERROR_RO });
		expect(outcome.errorText).toBe("Nu am putut trimite SOS. Sună la 112.");
	});
	it("H.2-2: retries after a timeout carry the SAME clientSosId + sosClaimSecret; a new pair after success", async () => {
		const bodies: Array<Record<string, unknown>> = [];
		let mode: "hang" | "fail" | "ok" = "hang";
		globalThis.fetch = vi.fn((_input: RequestInfo | URL, init?: RequestInit) => {
			bodies.push(JSON.parse(String(init?.body ?? "{}")));
			if (mode === "fail") return Promise.reject(new TypeError("Failed to fetch"));
			if (mode === "ok") {
				return Promise.resolve(
					new Response(JSON.stringify({ sos: { id: `s${bodies.length}`, status: "active" } }), {
						status: 200,
						headers: { "content-type": "application/json" },
					}),
				);
			}
			return new Promise<Response>((_resolve, reject) => {
				const signal = init?.signal;
				signal?.addEventListener("abort", () => reject(signal.reason), { once: true });
			});
		}) as unknown as typeof fetch;

		const tracker = createSosModalAttemptTracker();
		// Same shape as navigate/+page.svelte handleTriggerSos.
		const send = async () => {
			const { clientSosId, sosClaimSecret } = tracker.currentOrCreate("trail-a");
			const created = await triggerSos(
				{ ...SOS_PARAMS, clientSosId, sosClaimSecret },
				{ timeoutMs: 50 },
			);
			if (created != null) tracker.markSucceeded();
			return created;
		};

		expect(await within(send(), 2_000)).toBeNull(); // timeout
		mode = "fail";
		expect(await send()).toBeNull(); // network failure
		mode = "ok";
		expect((await send())?.id).toBe("s3"); // success on the third try
		expect((await send())?.id).toBe("s4"); // a new, separate SOS

		expect(bodies).toHaveLength(4);
		const [a, b, c, d] = bodies;
		expect(a.clientSosId).toMatch(/^[0-9a-f]{16}$/);
		expect(a.sosClaimSecret).toMatch(/^[0-9a-f]{32}$/);
		for (const retry of [b, c]) {
			expect(retry.clientSosId).toBe(a.clientSosId);
			expect(retry.sosClaimSecret).toBe(a.sosClaimSecret);
		}
		expect(d.clientSosId).toMatch(/^[0-9a-f]{16}$/);
		expect(d.sosClaimSecret).toMatch(/^[0-9a-f]{32}$/);
		expect(d.clientSosId).not.toBe(a.clientSosId);
		expect(d.sosClaimSecret).not.toBe(a.sosClaimSecret);
	});
});
