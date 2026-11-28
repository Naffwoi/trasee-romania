import { describe, expect, it } from "vitest";
import { PwaPowerGovernor } from "./pwa_power_governor";

describe("PwaPowerGovernor (>90s Stationary Cabana Sleep + SOS override)", () => {
	it("transitions MOVING -> SCRAMBLE_GRACE -> STATIONARY_CABANA_SLEEP after >90s within 8m and wakes on 2 IMU steps", () => {
		const gov = new PwaPowerGovernor();
		const t0 = 1_700_000_000_000;

		// Initial moving fix
		const s0 = gov.ingestFix({ lat: 45.44, lon: 25.55, speed: 1.2, nowMs: t0, hasActiveSos: false });
		expect(s0.state).toBe("moving");
		expect(s0.highAccuracyGps).toBe(true);
		expect(s0.isStationary).toBe(false);

		// Stop at mountain hut at t0 + 30s -> scramble_grace (still high accuracy!)
		const s1 = gov.ingestFix({ lat: 45.44001, lon: 25.55001, speed: 0.05, nowMs: t0 + 30_000, hasActiveSos: false });
		expect(s1.state).toBe("scramble_grace");
		expect(s1.highAccuracyGps).toBe(true);

		// 92s stationary elapsed since stopping (t0 + 122s) within <8m radius and speed <0.25 m/s -> enters stationary_cabana_sleep!
		const s2 = gov.ingestFix({ lat: 45.44002, lon: 25.55001, speed: 0.0, nowMs: t0 + 122_000, hasActiveSos: false });
		expect(s2.state).toBe("stationary_cabana_sleep");
		expect(s2.highAccuracyGps).toBe(false);
		expect(s2.isStationary).toBe(true);
		expect(s2.recommendedGroupPingMs).toBe(45_000);
		expect(s2.recommendedHeartbeatMs).toBe(120_000);

		// Single bump on table (1 step) does NOT false-wake
		expect(gov.ingestLinearAcceleration(1.5, 0, 0, t0 + 125_000)).toBe(false);
		// Second walking step within 2.5s window wakes immediately back to moving!
		expect(gov.ingestLinearAcceleration(0, 1.6, 0, t0 + 125_650)).toBe(true);
		expect(gov.currentState).toBe("moving");
		expect(gov.isHighAccuracy).toBe(true);
	});

	it("supports 45s Expedition Mode and enforces mandatory SOS max-precision override", () => {
		const gov = new PwaPowerGovernor({ expeditionMode: true });
		const t0 = 1_700_000_000_000;

		gov.ingestFix({ lat: 45.44, lon: 25.55, speed: 0, nowMs: t0, hasActiveSos: false });
		const sleepSnap = gov.ingestFix({
			lat: 45.44001,
			lon: 25.55,
			speed: 0,
			nowMs: t0 + 46_000,
			hasActiveSos: false,
		});
		expect(sleepSnap.state).toBe("stationary_cabana_sleep");
		expect(sleepSnap.highAccuracyGps).toBe(false);

		// Triggering SOS or responding to SOS immediately overrides sleep -> highAccuracyGps: true!
		const sosSnap = gov.ingestFix({
			lat: 45.44001,
			lon: 25.55,
			speed: 0,
			nowMs: t0 + 50_000,
			hasActiveSos: true,
		});
		expect(sosSnap.state).toBe("moving");
		expect(sosSnap.highAccuracyGps).toBe(true);
		expect(sosSnap.isStationary).toBe(false);
	});

	it("XDUP-16: matches Dart MountainPowerEngine (0.4 m/s + accuracy<=20m speed gate, accuracy-scaled 8.5m anchor, 3-fix displacement wake)", () => {
		const gov = new PwaPowerGovernor();
		const t0 = 1_700_000_000_000;

		// Put governor into stationary_cabana_sleep at anchor (45.44, 25.55)
		gov.ingestFix({ lat: 45.44, lon: 25.55, speed: 0, accuracy: 8, nowMs: t0 });
		const asleep = gov.ingestFix({
			lat: 45.44,
			lon: 25.55,
			speed: 0,
			accuracy: 8,
			nowMs: t0 + 95_000,
		});
		expect(asleep.state).toBe("stationary_cabana_sleep");

		// 1. Speed 0.30 m/s (< 0.4 m/s Dart threshold) must NOT wake
		const slowSnap = gov.ingestFix({
			lat: 45.44001,
			lon: 25.55,
			speed: 0.3,
			accuracy: 6,
			nowMs: t0 + 100_000,
		});
		expect(slowSnap.state).toBe("stationary_cabana_sleep");

		// 2. Speed 0.9 m/s with poor accuracy (30m > 20m) must NOT wake
		const noisySpeedSnap = gov.ingestFix({
			lat: 45.44001,
			lon: 25.55,
			speed: 0.9,
			accuracy: 30,
			nowMs: t0 + 105_000,
		});
		expect(noisySpeedSnap.state).toBe("stationary_cabana_sleep");

		// 3. Accuracy-scaled anchor radius: at accuracy 20m, radius = 8.5 + 0.35*20 = 15.5m.
		//    Three fixes at ~13m north (0.000117 deg) stay inside 15.5m and do NOT wake.
		for (let i = 0; i < 3; i++) {
			const withinScaled = gov.ingestFix({
				lat: 45.440117,
				lon: 25.55,
				speed: 0.1,
				accuracy: 20,
				nowMs: t0 + 110_000 + i * 2_000,
			});
			expect(withinScaled.state).toBe("stationary_cabana_sleep");
		}

		// 4. Single displaced fix outside anchor (~25m north, 0.000225 deg) must NOT wake!
		const disp1 = gov.ingestFix({
			lat: 45.440225,
			lon: 25.55,
			speed: 0.1,
			accuracy: 8,
			nowMs: t0 + 120_000,
		});
		expect(disp1.state).toBe("stationary_cabana_sleep");

		// Second consistent displaced fix still does NOT wake (needs 3)
		const disp2 = gov.ingestFix({
			lat: 45.44024,
			lon: 25.55,
			speed: 0.1,
			accuracy: 8,
			nowMs: t0 + 122_000,
		});
		expect(disp2.state).toBe("stationary_cabana_sleep");

		// Third consistent displaced fix DOES wake to moving!
		const disp3 = gov.ingestFix({
			lat: 45.44026,
			lon: 25.55,
			speed: 0.1,
			accuracy: 8,
			nowMs: t0 + 124_000,
		});
		expect(disp3.state).toBe("moving");
		expect(disp3.highAccuracyGps).toBe(true);
	});
});
