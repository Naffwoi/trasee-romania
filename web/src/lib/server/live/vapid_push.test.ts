// @vitest-environment node
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

vi.mock("$app/env/private", () => ({
	UPLOAD_FOLDER: undefined,
}));

vi.mock("web-push", async (importOriginal) => {
	const actual = await importOriginal<typeof import("web-push")>();
	return {
		...actual,
		sendNotification: vi.fn(),
	};
});

import * as webpush from "web-push";
import {
	dispatchSosPushNotifications,
	isAllowedWebPushEndpoint,
	isPublicHttpsPushEndpoint,
	resetVapidKeysCache,
	type SosPushTarget,
} from "./vapid_push.ts";

describe("isPublicHttpsPushEndpoint / isAllowedWebPushEndpoint", () => {
	it("exports isAllowedWebPushEndpoint alias", () => {
		expect(isAllowedWebPushEndpoint).toBe(isPublicHttpsPushEndpoint);
	});

	it("accepts valid HTTPS Web Push endpoints on allowlisted push provider hosts", () => {
		const validEndpoints = [
			"https://fcm.googleapis.com/fcm/send/abc",
			"https://fcm.googleapis.com:443/fcm/send/abc",
			"https://updates.push.services.mozilla.com/wpush/v2/xyz",
			"https://wns2-bl2p.notify.windows.com/w/?token=abc",
			"https://web.push.apple.com/QAbc",
			"https://api.sandbox.push.apple.com/3/device/abc",
			"  https://fcm.googleapis.com/fcm/send/with-surrounding-spaces  ",
			"HTTPS://fcm.googleapis.com/fcm/send/upper-scheme",
			"https://fcm.googleapis.com./fcm/send/trailing-dot",
		];

		for (const endpoint of validEndpoints) {
			expect(isPublicHttpsPushEndpoint(endpoint), `expected valid: ${endpoint}`).toBe(true);
		}
	});

	it("rejects arbitrary/spoofed domains, bare allowlist parents, non-443 ports, and DNS-rebinding vectors", () => {
		const rejectedUrls = [
			"https://evil.com/push",
			"https://push.example/ok-1",
			"https://fcm.googleapis.com.evil.com/push",
			"https://attacker.fcm.googleapis.com/push",
			"https://push.services.mozilla.com/push",
			"https://.push.services.mozilla.com/push",
			"https://notify.windows.com/push",
			"https://.notify.windows.com/push",
			"https://push.apple.com/push",
			"https://.push.apple.com/push",
			"https://fcm.googleapis.com:8443/fcm/send/a",
			"https://updates.push.services.mozilla.com:8443/wpush/v2/xyz",
			"https://1.1.1.1/push",
			"https://8.8.8.8/push",
			"https://[2606:4700:4700::1111]/push",
		];

		for (const raw of rejectedUrls) {
			expect(isPublicHttpsPushEndpoint(raw), `expected rejected: ${raw}`).toBe(false);
		}
	});

	it("rejects non-HTTPS schemes, credentials, localhost, single-label hosts, and malformed URLs", () => {
		const rejectedUrls = [
			// Non-HTTPS schemes
			"http://fcm.googleapis.com/x",
			"ftp://fcm.googleapis.com/x",
			"ws://fcm.googleapis.com/x",
			"wss://fcm.googleapis.com/x",
			// Credentials in URL (including empty userinfo)
			"https://user:pass@fcm.googleapis.com/x",
			"https://user@fcm.googleapis.com/x",
			"https://@fcm.googleapis.com/x",
			"https://:@fcm.googleapis.com/x",
			// Single-label hostnames
			"https://intranet/push",
			"https://search:7700/indexes",
			"https://search./indexes",
			// localhost & *.localhost
			"https://localhost/push",
			"https://localhost./push",
			"https://sub.localhost/push",
			"https://deep.sub.localhost./push",
			// Malformed / relative / opaque URLs
			"",
			"   ",
			"://bad",
			"/relative/push",
			"fcm.googleapis.com/fcm/send/abc",
			"https:///no-host",
			"https:fcm.googleapis.com/x",
			"https://foo..bar/push",
			"https://intranet../push",
			"https://fcm.googleapis.com\n/x",
		];

		for (const raw of rejectedUrls) {
			expect(isPublicHttpsPushEndpoint(raw), `expected rejected: ${JSON.stringify(raw)}`).toBe(
				false,
			);
		}
	});

	it("rejects IPv4 loopback, private, link-local, CGNAT, multicast, and reserved addresses", () => {
		const rejectedIpv4Urls = [
			"https://127.0.0.1/push",
			"https://127.255.255.254:8443/push",
			"https://10.0.0.1/push",
			"https://172.16.0.1/push",
			"https://172.31.255.255/push",
			"https://192.168.1.1/push",
			"https://169.254.169.254/latest/meta-data",
			"https://100.64.0.1/push",
			"https://100.127.255.254/push",
			"https://0.0.0.0/push",
			"https://0.1.2.3/push",
			"https://192.0.0.1/push",
			"https://192.0.2.1/push",
			"https://192.88.99.1/push",
			"https://198.18.0.1/push",
			"https://198.51.100.1/push",
			"https://203.0.113.1/push",
			"https://224.0.0.1/push",
			"https://240.0.0.1/push",
			"https://255.255.255.255/push",
		];

		for (const raw of rejectedIpv4Urls) {
			expect(isPublicHttpsPushEndpoint(raw), `expected rejected IPv4: ${raw}`).toBe(false);
		}
	});

	it("rejects IPv6 loopback, ULA, link-local, IPv4-mapped (dotted & hex), and transition addresses", () => {
		const rejectedIpv6Urls = [
			"https://[::1]/push",
			"https://[::]/push",
			"https://[fc00::1]/push",
			"https://[fd00::1]/push",
			"https://[fe80::1]/push",
			"https://[::ffff:127.0.0.1]/push",
			"https://[::ffff:10.0.0.5]/push",
			"https://[::ffff:192.168.1.1]/push",
			"https://[::ffff:169.254.169.254]/push",
			"https://[::ffff:100.64.0.1]/push",
			"https://[::ffff:7f00:1]/push",
			"https://[::ffff:a00:5]/push",
			"https://[::ffff:a9fe:a9fe]/push",
			"https://[::7f00:1]/push",
			"https://[64:ff9b::7f00:1]/push",
			"https://[2002:c0a8:101::]/push",
			"https://[2001:0:53aa:64c::3f57:fefe]/push",
			"https://[2001:db8::1]/push",
			"https://[ff02::1]/push",
		];

		for (const raw of rejectedIpv6Urls) {
			expect(isPublicHttpsPushEndpoint(raw), `expected rejected IPv6: ${raw}`).toBe(false);
		}
	});
});

describe("dispatchSosPushNotifications endpoint re-validation", () => {
	let tempDir: string;

	beforeEach(() => {
		resetVapidKeysCache();
		tempDir = fs.mkdtempSync(path.join(os.tmpdir(), "vapid-endpoint-test-"));
		vi.mocked(webpush.sendNotification).mockReset();
		vi.mocked(webpush.sendNotification).mockResolvedValue({
			statusCode: 201,
			body: "",
			headers: {},
		});
	});

	afterEach(() => {
		resetVapidKeysCache();
		fs.rmSync(tempDir, { recursive: true, force: true });
	});

	it("never calls web-push sendNotification for invalid or private endpoints and counts them as failed", async () => {
		const staleRemoved: string[] = [];
		const targets: SosPushTarget[] = [
			{
				endpoint: "http://fcm.googleapis.com/x",
				p256dh: "key-p256dh-1",
				auth: "key-auth-1",
			},
			{
				endpoint: "https://user:pass@fcm.googleapis.com/x",
				p256dh: "key-p256dh-2",
				auth: "key-auth-2",
			},
			{
				endpoint: "https://intranet/push",
				p256dh: "key-p256dh-3",
				auth: "key-auth-3",
			},
			{
				endpoint: "https://localhost/push",
				p256dh: "key-p256dh-4",
				auth: "key-auth-4",
			},
			{
				endpoint: "https://127.0.0.1/push",
				p256dh: "key-p256dh-5",
				auth: "key-auth-5",
			},
			{
				endpoint: "https://169.254.169.254/latest/meta-data",
				p256dh: "key-p256dh-6",
				auth: "key-auth-6",
			},
			{
				endpoint: "https://[::1]/push",
				p256dh: "key-p256dh-7",
				auth: "key-auth-7",
			},
			{
				endpoint: "https://[::ffff:7f00:1]/push",
				p256dh: "key-p256dh-8",
				auth: "key-auth-8",
			},
			{
				endpoint: "https://evil.com/push",
				p256dh: "key-p256dh-9",
				auth: "key-auth-9",
			},
			{
				endpoint: "https://fcm.googleapis.com.evil.com/push",
				p256dh: "key-p256dh-10",
				auth: "key-auth-10",
			},
			{
				endpoint: "https://attacker.fcm.googleapis.com/push",
				p256dh: "key-p256dh-11",
				auth: "key-auth-11",
			},
			{
				endpoint: "https://fcm.googleapis.com:8443/fcm/send/a",
				p256dh: "key-p256dh-12",
				auth: "key-auth-12",
			},
			{
				endpoint: "https://1.1.1.1/push",
				p256dh: "key-p256dh-13",
				auth: "key-auth-13",
			},
			{
				endpoint: "https://fcm.googleapis.com/fcm/send/abc",
				p256dh: "key-p256dh-valid-1",
				auth: "key-auth-valid-1",
				distanceM: 350,
			},
			{
				endpoint: "https://web.push.apple.com/QAbc",
				p256dh: "key-p256dh-valid-2",
				auth: "key-auth-valid-2",
				distanceM: 900,
			},
		];

		const summary = await dispatchSosPushNotifications(
			{
				id: "sos-sec-1",
				trailId: "fagaras-1",
				reason: "injury",
				requesterName: "Elena",
			},
			targets,
			(stale) => {
				staleRemoved.push(stale);
			},
			{
				uploadFolder: tempDir,
			},
		);

		expect(summary).toEqual({
			sent: 2,
			staleRemoved: 0,
			failed: 13,
		});
		expect(staleRemoved).toEqual([]);

		const sendMock = vi.mocked(webpush.sendNotification);
		expect(sendMock).toHaveBeenCalledTimes(2);
		const calledEndpoints = sendMock.mock.calls.map((call) => call[0].endpoint).sort();
		expect(calledEndpoints).toEqual([
			"https://fcm.googleapis.com/fcm/send/abc",
			"https://web.push.apple.com/QAbc",
		]);
	});

	it("handles 404/410 stale endpoints cleanly when removeStaleEndpoint is omitted or null", async () => {
		const mockSendNotification = vi.fn(async (sub: { endpoint: string }) => {
			if (sub.endpoint.endsWith("410")) {
				throw Object.assign(new Error("Gone"), { statusCode: 410 });
			}
			return { statusCode: 404, body: "", headers: {} };
		});

		const targets: SosPushTarget[] = [
			{
				endpoint: "https://fcm.googleapis.com/fcm/send/stale-410",
				p256dh: "key-p256dh-1",
				auth: "key-auth-1",
			},
			{
				endpoint: "https://updates.push.services.mozilla.com/wpush/v2/stale-404",
				p256dh: "key-p256dh-2",
				auth: "key-auth-2",
			},
		];

		const summaryOmitted = await dispatchSosPushNotifications(
			{ id: "sos-stale-1", reason: "lost" },
			targets,
			undefined,
			{ uploadFolder: tempDir, sendNotification: mockSendNotification as never },
		);
		expect(summaryOmitted).toEqual({ sent: 0, staleRemoved: 2, failed: 0 });

		const summaryNull = await dispatchSosPushNotifications(
			{ id: "sos-stale-2", reason: "lost" },
			targets,
			null,
			{ uploadFolder: tempDir, sendNotification: mockSendNotification as never },
		);
		expect(summaryNull).toEqual({ sent: 0, staleRemoved: 2, failed: 0 });
	});
});
