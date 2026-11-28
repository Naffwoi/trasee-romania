import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { subscribeWebPushIfSupported } from "./live_client.ts";

const TEST_VAPID_PUBLIC_KEY =
	"BEl62iUYgUivxIkv69yViEuiBIa-Ib9-SkvMeAtA3LFgDzkrxZJjSgSnfckjBJuBkr3qBUYIHBQFLXYp5Nksh8U";

describe("subscribeWebPushIfSupported coordinate payload handling", () => {
	const origWindow = globalThis.window;
	const origFetch = globalThis.fetch;
	const origNavigator = globalThis.navigator;
	const origNotification = (globalThis as Record<string, unknown>).Notification;
	let store: Record<string, string> = {};
	let postBodies: Array<Record<string, unknown>> = [];

	beforeEach(() => {
		store = {};
		postBodies = [];

		const mockNotification = {
			permission: "granted",
			requestPermission: vi.fn().mockResolvedValue("granted"),
		};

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
			atob: (b64: string) => Buffer.from(b64, "base64").toString("binary"),
			PushManager: class {},
			Notification: mockNotification,
		};
		(globalThis as Record<string, unknown>).Notification = mockNotification;

		Object.defineProperty(globalThis, "navigator", {
			configurable: true,
			value: {
				serviceWorker: {
					register: vi.fn().mockResolvedValue({
						pushManager: {
							getSubscription: vi.fn().mockResolvedValue({
								toJSON: () => ({
									endpoint: "https://fcm.googleapis.com/fcm/send/sub-1",
									keys: { p256dh: "k-p256dh", auth: "k-auth" },
								}),
							}),
							subscribe: vi.fn(),
						},
					}),
					ready: Promise.resolve({}),
				},
			},
		});

		globalThis.fetch = vi.fn(async (input: RequestInfo | URL, init?: RequestInit) => {
			const url = String(input);
			if (url === "/api/v1/live/push/vapid-public-key") {
				return new Response(JSON.stringify({ publicKey: TEST_VAPID_PUBLIC_KEY }), {
					status: 200,
					headers: { "Content-Type": "application/json" },
				});
			}
			if (url === "/api/v1/live/push/subscribe") {
				const parsed = JSON.parse(String(init?.body ?? "{}")) as Record<string, unknown>;
				postBodies.push(parsed);
				return new Response(JSON.stringify({ ok: true }), {
					status: 200,
					headers: { "Content-Type": "application/json" },
				});
			}
			return new Response("not found", { status: 404 });
		}) as typeof fetch;
	});

	afterEach(() => {
		(globalThis as Record<string, unknown>).window = origWindow;
		globalThis.fetch = origFetch;
		Object.defineProperty(globalThis, "navigator", {
			configurable: true,
			value: origNavigator,
		});
		if (origNotification === undefined) {
			delete (globalThis as Record<string, unknown>).Notification;
		} else {
			(globalThis as Record<string, unknown>).Notification = origNotification;
		}
		vi.restoreAllMocks();
	});

	it.each([
		{ label: "null, null", lat: null, lon: null },
		{ label: "undefined, undefined", lat: undefined, lon: undefined },
		{ label: "NaN, NaN", lat: Number.NaN, lon: Number.NaN },
		{ label: "Infinity, -Infinity", lat: Number.POSITIVE_INFINITY, lon: Number.NEGATIVE_INFINITY },
		{ label: "valid lat, null lon", lat: 45.45, lon: null },
		{ label: "null lat, valid lon", lat: null, lon: 25.55 },
		{ label: "valid lat, NaN lon", lat: 45.45, lon: Number.NaN },
	])("omits lat and lon (never 0, 0) when coordinates are $label", async ({ lat, lon }) => {
		const res = await subscribeWebPushIfSupported(lat, lon, "trail-bucegi");
		expect(res).toBe("subscribed");
		expect(postBodies).toHaveLength(1);

		const payload = postBodies[0];
		expect("lat" in payload).toBe(false);
		expect("lon" in payload).toBe(false);
		expect(payload).toEqual({
			endpoint: "https://fcm.googleapis.com/fcm/send/sub-1",
			keys: { p256dh: "k-p256dh", auth: "k-auth" },
			trailId: "trail-bucegi",
		});
	});

	it("includes lat and lon when both are valid finite numbers", async () => {
		const res = await subscribeWebPushIfSupported(45.4412, 25.4567, "trail-bucegi");
		expect(res).toBe("subscribed");
		expect(postBodies).toHaveLength(1);

		const payload = postBodies[0];
		expect(payload).toEqual({
			endpoint: "https://fcm.googleapis.com/fcm/send/sub-1",
			keys: { p256dh: "k-p256dh", auth: "k-auth" },
			lat: 45.4412,
			lon: 25.4567,
			trailId: "trail-bucegi",
		});
	});
});

describe("subscribeWebPushIfSupported re-registers once on 403 (H.2-3)", () => {
	const origWindow = globalThis.window;
	const origFetch = globalThis.fetch;
	const origNavigator = globalThis.navigator;
	const origNotification = (globalThis as Record<string, unknown>).Notification;

	function makeSub(endpoint: string) {
		return {
			toJSON: () => ({ endpoint, keys: { p256dh: `p256dh-${endpoint}`, auth: `auth-${endpoint}` } }),
			unsubscribe: vi.fn().mockResolvedValue(true),
		};
	}

	let oldSub: ReturnType<typeof makeSub>;
	let newSub: ReturnType<typeof makeSub>;
	let pushManager: { getSubscription: ReturnType<typeof vi.fn>; subscribe: ReturnType<typeof vi.fn> };
	let subscribeStatuses: number[];
	let postBodies: Array<Record<string, unknown>>;

	beforeEach(() => {
		const store: Record<string, string> = {};
		oldSub = makeSub("https://push.example/old");
		newSub = makeSub("https://push.example/new");
		postBodies = [];
		subscribeStatuses = [];
		pushManager = {
			getSubscription: vi.fn().mockResolvedValue(oldSub),
			subscribe: vi.fn().mockResolvedValue(newSub),
		};
		const mockNotification = { permission: "granted", requestPermission: vi.fn() };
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
			atob: (b64: string) => Buffer.from(b64, "base64").toString("binary"),
			PushManager: class {},
			Notification: mockNotification,
		};
		(globalThis as Record<string, unknown>).Notification = mockNotification;
		Object.defineProperty(globalThis, "navigator", {
			configurable: true,
			value: {
				serviceWorker: {
					register: vi.fn().mockResolvedValue({ pushManager }),
					ready: Promise.resolve({}),
				},
			},
		});
		globalThis.fetch = vi.fn(async (input: RequestInfo | URL, init?: RequestInit) => {
			const url = String(input);
			if (url === "/api/v1/live/push/vapid-public-key") {
				return new Response(JSON.stringify({ publicKey: TEST_VAPID_PUBLIC_KEY }), {
					status: 200,
					headers: { "Content-Type": "application/json" },
				});
			}
			if (url === "/api/v1/live/push/subscribe") {
				postBodies.push(JSON.parse(String(init?.body ?? "{}")) as Record<string, unknown>);
				const status = subscribeStatuses.shift() ?? 200;
				return new Response(JSON.stringify(status === 200 ? { ok: true } : { message: "forbidden" }), {
					status,
					headers: { "Content-Type": "application/json" },
				});
			}
			return new Response("not found", { status: 404 });
		}) as typeof fetch;
	});

	afterEach(() => {
		(globalThis as Record<string, unknown>).window = origWindow;
		globalThis.fetch = origFetch;
		Object.defineProperty(globalThis, "navigator", { configurable: true, value: origNavigator });
		if (origNotification === undefined) {
			delete (globalThis as Record<string, unknown>).Notification;
		} else {
			(globalThis as Record<string, unknown>).Notification = origNotification;
		}
		vi.restoreAllMocks();
	});

	it("403 -> unsubscribes the stale subscription, re-subscribes, and retries once with the new endpoint", async () => {
		subscribeStatuses = [403, 200];
		const res = await subscribeWebPushIfSupported(45.44, 25.45, "trail-bucegi");

		expect(res).toBe("subscribed");
		expect(oldSub.unsubscribe).toHaveBeenCalledTimes(1);
		expect(pushManager.subscribe).toHaveBeenCalledTimes(1);
		expect(pushManager.subscribe.mock.calls[0][0]).toMatchObject({ userVisibleOnly: true });
		expect(pushManager.subscribe.mock.calls[0][0].applicationServerKey).toBeInstanceOf(Uint8Array);
		expect(postBodies).toHaveLength(2);
		expect(postBodies[0].endpoint).toBe("https://push.example/old");
		expect(postBodies[1]).toEqual({
			endpoint: "https://push.example/new",
			keys: { p256dh: "p256dh-https://push.example/new", auth: "auth-https://push.example/new" },
			lat: 45.44,
			lon: 25.45,
			trailId: "trail-bucegi",
		});
	});

	it("a second 403 on the retry returns 'error' (exactly one retry, no loop)", async () => {
		subscribeStatuses = [403, 403, 403];
		const res = await subscribeWebPushIfSupported(45.44, 25.45, "trail-bucegi");

		expect(res).toBe("error");
		expect(postBodies).toHaveLength(2);
		expect(pushManager.subscribe).toHaveBeenCalledTimes(1);
		expect(oldSub.unsubscribe).toHaveBeenCalledTimes(1);
		expect(newSub.unsubscribe).not.toHaveBeenCalled();
	});

	it("a non-403 failure (500) does not re-register", async () => {
		subscribeStatuses = [500];
		const res = await subscribeWebPushIfSupported(45.44, 25.45, "trail-bucegi");

		expect(res).toBe("error");
		expect(postBodies).toHaveLength(1);
		expect(oldSub.unsubscribe).not.toHaveBeenCalled();
		expect(pushManager.subscribe).not.toHaveBeenCalled();
	});
});
