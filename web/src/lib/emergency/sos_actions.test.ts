// @vitest-environment node
import { afterEach, describe, expect, it, vi } from "vitest";
import type { SosAlertDto } from "#lib/live/live_client.ts";
import {
    attemptResolveSos,
    attemptSendSos,
    createSosAttemptIdentity,
    createSosModalAttemptTracker,
    resolveOwnSos,
    runSosSend,
    runWithBusyFlag,
    sendSosWithAttempt,
    SOS_ATTEMPT_MAX_AGE_MS,
    SOS_ATTEMPT_STORAGE_KEY,
    SOS_SEND_ERROR_RO,
    type SosAttemptStorage,
} from "./sos_actions.ts";

function flag(initial = false) {
    let value = initial;
    return { get: () => value, set: (v: boolean) => (value = v) };
}

describe("runWithBusyFlag — sosBusy separate from liveBusy (H.1-2)", () => {
    it("a pending report/vote (liveBusy) keeps sosBusy false and SOS dispatches immediately", async () => {
        const liveBusy = flag();
        const sosBusy = flag();

        let releaseReport!: () => void;
        const reportPending = runWithBusyFlag(
            liveBusy,
            () => new Promise<void>((r) => (releaseReport = r)),
            undefined,
        );
        expect(liveBusy.get()).toBe(true);
        expect(sosBusy.get()).toBe(false);

        const dispatch = vi.fn(async () => {
            expect(sosBusy.get()).toBe(true);
            return true;
        });
        const sent = runWithBusyFlag(sosBusy, dispatch, false);
        expect(dispatch).toHaveBeenCalledTimes(1); // dispatched synchronously, not queued behind the report
        expect(await sent).toBe(true);
        expect(sosBusy.get()).toBe(false);
        expect(liveBusy.get()).toBe(true); // report still pending

        releaseReport();
        await reportPending;
        expect(liveBusy.get()).toBe(false);
    });

    it("skips (returns the fallback) when the same flag is already busy", async () => {
        const sosBusy = flag(true);
        const fn = vi.fn(async () => true);
        expect(await runWithBusyFlag(sosBusy, fn, false)).toBe(false);
        expect(fn).not.toHaveBeenCalled();
        expect(sosBusy.get()).toBe(true);
    });

    it("always clears the flag, even when the action throws", async () => {
        const sosBusy = flag();
        await expect(
            runWithBusyFlag(sosBusy, async () => {
                throw new Error("net");
            }, false),
        ).rejects.toThrow("net");
        expect(sosBusy.get()).toBe(false);
    });
});

describe("runSosSend (H.1-1)", () => {
    it("returns the 'Sună la 112' error text when onTriggerSos resolves false", async () => {
        const res = await runSosSend(async () => false, { reason: "lost" });
        expect(res).toEqual({ ok: false, errorText: SOS_SEND_ERROR_RO });
        expect(res.errorText).toBe("Nu am putut trimite SOS. Sună la 112.");
    });

    it("returns the error text when onTriggerSos throws or is missing", async () => {
        expect(
            await runSosSend(async () => {
                throw new Error("timeout");
            }, {}),
        ).toEqual({ ok: false, errorText: SOS_SEND_ERROR_RO });
        expect(await runSosSend(undefined, {})).toEqual({ ok: false, errorText: SOS_SEND_ERROR_RO });
    });

    it("returns no error on an explicit true", async () => {
        expect(await runSosSend(async () => true, {})).toEqual({ ok: true, errorText: null });
    });
});

const sos = (id: string) => ({ id }) as unknown as SosAlertDto;

describe("resolveOwnSos (H2.1)", () => {
    it("removes the alert and returns true when updateSos succeeds", async () => {
        const update = vi.fn().mockResolvedValue(sos("a"));
        const res = await resolveOwnSos("a", [sos("a"), sos("b")], update);
        expect(update).toHaveBeenCalledWith("a", { status: "resolved" });
        expect(res.ok).toBe(true);
        expect(res.alerts.map((s) => s.id)).toEqual(["b"]);
    });

    it("keeps the alert and returns false when updateSos returns null", async () => {
        const list = [sos("a"), sos("b")];
        const res = await resolveOwnSos("a", list, vi.fn().mockResolvedValue(null));
        expect(res.ok).toBe(false);
        expect(res.alerts).toBe(list);
    });

    it("keeps the alert and returns false when updateSos throws", async () => {
        const list = [sos("a")];
        const res = await resolveOwnSos("a", list, vi.fn().mockRejectedValue(new Error("net")));
        expect(res.ok).toBe(false);
        expect(res.alerts).toBe(list);
    });
});

describe("attemptSendSos / attemptResolveSos (H2.1)", () => {
    it("send is successful only for an explicit true", async () => {
        expect(await attemptSendSos(async () => true, {})).toBe(true);
        expect(await attemptSendSos(async () => false, {})).toBe(false);
        expect(await attemptSendSos(() => undefined, {})).toBe(false);
        expect(await attemptSendSos(undefined, {})).toBe(false);
        expect(
            await attemptSendSos(async () => {
                throw new Error("x");
            }, {}),
        ).toBe(false);
    });

    it("resolve is successful only for an explicit true", async () => {
        expect(await attemptResolveSos(async () => true)).toBe(true);
        expect(await attemptResolveSos(async () => false)).toBe(false);
        expect(await attemptResolveSos(() => undefined)).toBe(false);
        expect(
            await attemptResolveSos(async () => {
                throw new Error("x");
            }),
        ).toBe(false);
    });
});

describe("SOS modal attempt identity (H.2-2)", () => {
    it("createSosAttemptIdentity returns a 16-hex clientSosId and a 32-hex sosClaimSecret", () => {
        const id = createSosAttemptIdentity();
        expect(id.clientSosId).toMatch(/^[0-9a-f]{16}$/);
        expect(id.sosClaimSecret).toMatch(/^[0-9a-f]{32}$/);
        const other = createSosAttemptIdentity();
        expect(other.clientSosId).not.toBe(id.clientSosId);
        expect(other.sosClaimSecret).not.toBe(id.sosClaimSecret);
    });

    it("one modal session reuses one identity pair across retries", () => {
        const tracker = createSosModalAttemptTracker();
        const first = tracker.currentOrCreate("trail-a");
        expect(first.clientSosId).toMatch(/^[0-9a-f]{16}$/);
        expect(first.sosClaimSecret).toMatch(/^[0-9a-f]{32}$/);
        const retry = tracker.currentOrCreate("trail-a");
        expect(retry).toEqual(first);
    });

    it("markSucceeded makes the next attempt use a brand-new pair", () => {
        const tracker = createSosModalAttemptTracker();
        const first = tracker.currentOrCreate("trail-a");
        tracker.markSucceeded();
        const next = tracker.currentOrCreate("trail-a");
        expect(next.clientSosId).not.toBe(first.clientSosId);
        expect(next.sosClaimSecret).not.toBe(first.sosClaimSecret);
    });

    it("reset (modal closed/cancelled) makes reopening use a brand-new pair", () => {
        const tracker = createSosModalAttemptTracker();
        const first = tracker.currentOrCreate("trail-a");
        tracker.reset();
        const reopened = tracker.currentOrCreate("trail-a");
        expect(reopened.clientSosId).not.toBe(first.clientSosId);
        expect(reopened.sosClaimSecret).not.toBe(first.sosClaimSecret);
        expect(tracker.currentOrCreate("trail-a")).toEqual(reopened);
    });
});

function createMemoryStorage(initial: Record<string, string> = {}): SosAttemptStorage & {
    dump: () => Record<string, string>;
} {
    const map = new Map<string, string>(Object.entries(initial));
    return {
        getItem: (key) => map.get(key) ?? null,
        setItem: (key, value) => {
            map.set(key, value);
        },
        removeItem: (key) => {
            map.delete(key);
        },
        dump: () => Object.fromEntries(map),
    };
}

describe("SOS attempt persistence across reload & reopen (H.3-4)", () => {
    const originalSessionStorageDescriptor = Object.getOwnPropertyDescriptor(
        globalThis,
        "sessionStorage",
    );

    afterEach(() => {
        vi.unstubAllGlobals();
        if (originalSessionStorageDescriptor) {
            Object.defineProperty(globalThis, "sessionStorage", originalSessionStorageDescriptor);
        } else {
            delete (globalThis as { sessionStorage?: unknown }).sessionStorage;
        }
    });

    it("exports the expected sessionStorage key and persists { clientSosId, sosClaimSecret }", () => {
        expect(SOS_ATTEMPT_STORAGE_KEY).toBe("hiiko_live_sos_attempt_v1");
        const storage = createMemoryStorage();
        const tracker = createSosModalAttemptTracker({ storage });

        const id = tracker.currentOrCreate("trail-a");
        expect(id.clientSosId).toMatch(/^[0-9a-f]{16}$/);
        expect(id.sosClaimSecret).toMatch(/^[0-9a-f]{32}$/);

        const raw = storage.getItem(SOS_ATTEMPT_STORAGE_KEY);
        expect(raw).not.toBeNull();
        expect(JSON.parse(raw!)).toMatchObject(id);
    });

    it("resolves globalThis.sessionStorage automatically when storage option is omitted", () => {
        const storage = createMemoryStorage();
        vi.stubGlobal("sessionStorage", storage);

        const firstTracker = createSosModalAttemptTracker();
        const first = firstTracker.currentOrCreate("trail-a");

        const reloadedTracker = createSosModalAttemptTracker();
        expect(reloadedTracker.currentOrCreate("trail-a")).toEqual(first);
    });

    it("simulating page reload and modal close/reopen without markSucceeded reuses the exact same pair", () => {
        const storage = createMemoryStorage();

        // First modal open & failed attempt
        const beforeReload = createSosModalAttemptTracker({ storage });
        const first = beforeReload.currentOrCreate("trail-a");
        expect(beforeReload.currentOrCreate("trail-a")).toEqual(first);

        // User closes modal (no reset called) and reloads page: brand-new tracker over same storage
        const afterReload = createSosModalAttemptTracker({ storage });
        const second = afterReload.currentOrCreate("trail-a");
        expect(second).toEqual(first);

        // Another close/reopen or reload still keeps the same pair until markSucceeded()
        const afterSecondReload = createSosModalAttemptTracker({ storage });
        expect(afterSecondReload.currentOrCreate("trail-a")).toEqual(first);
    });

    it("markSucceeded removes the sessionStorage key so the next SOS attempt generates a brand-new pair", () => {
        const storage = createMemoryStorage();
        const tracker = createSosModalAttemptTracker({ storage });

        const first = tracker.currentOrCreate("trail-a");
        expect(storage.getItem(SOS_ATTEMPT_STORAGE_KEY)).not.toBeNull();

        // Reload before succeeding, then succeed on retry
        const reloaded = createSosModalAttemptTracker({ storage });
        expect(reloaded.currentOrCreate("trail-a")).toEqual(first);
        reloaded.markSucceeded();

        expect(storage.getItem(SOS_ATTEMPT_STORAGE_KEY)).toBeNull();

        const nextSameSession = reloaded.currentOrCreate("trail-a");
        expect(nextSameSession.clientSosId).toMatch(/^[0-9a-f]{16}$/);
        expect(nextSameSession.sosClaimSecret).toMatch(/^[0-9a-f]{32}$/);
        expect(nextSameSession.clientSosId).not.toBe(first.clientSosId);
        expect(nextSameSession.sosClaimSecret).not.toBe(first.sosClaimSecret);

        // A subsequent reload sees the new pair
        const afterNextReload = createSosModalAttemptTracker({ storage });
        expect(afterNextReload.currentOrCreate("trail-a")).toEqual(nextSameSession);
    });

    it("reset removes the sessionStorage key as well", () => {
        const storage = createMemoryStorage();
        const tracker = createSosModalAttemptTracker({ storage });
        const first = tracker.currentOrCreate("trail-a");

        tracker.reset();
        expect(storage.getItem(SOS_ATTEMPT_STORAGE_KEY)).toBeNull();

        const reloaded = createSosModalAttemptTracker({ storage });
        const next = reloaded.currentOrCreate("trail-a");
        expect(next.clientSosId).not.toBe(first.clientSosId);
        expect(next.sosClaimSecret).not.toBe(first.sosClaimSecret);
    });

    it("supports legacy callback argument and custom storageKey / null storage", () => {
        const storage = createMemoryStorage();
        vi.stubGlobal("sessionStorage", storage);

        const customId = {
            clientSosId: "0123456789abcdef",
            sosClaimSecret: "0123456789abcdef0123456789abcdef",
        };
        const legacyTracker = createSosModalAttemptTracker(() => customId);
        expect(legacyTracker.currentOrCreate("trail-a")).toEqual(customId);
        expect(JSON.parse(storage.getItem(SOS_ATTEMPT_STORAGE_KEY)!)).toMatchObject(customId);

        const customKeyTracker = createSosModalAttemptTracker({
            storage,
            storageKey: "custom_sos_key",
        });
        const customKeyPair = customKeyTracker.currentOrCreate("trail-a");
        expect(JSON.parse(storage.getItem("custom_sos_key")!)).toMatchObject(customKeyPair);

        const memoryOnlyTracker = createSosModalAttemptTracker({ storage: null });
        const memPair = memoryOnlyTracker.currentOrCreate("trail-a");
        expect(JSON.parse(storage.getItem(SOS_ATTEMPT_STORAGE_KEY)!)).toMatchObject(customId);
        expect(memoryOnlyTracker.currentOrCreate("trail-a")).toEqual(memPair);
    });

    it("falls back cleanly in memory when sessionStorage getItem/setItem/removeItem throw SecurityError", () => {
        const securityError = () => new DOMException("Storage disabled", "SecurityError");
        const throwingStorage: SosAttemptStorage = {
            getItem: () => {
                throw securityError();
            },
            setItem: () => {
                throw securityError();
            },
            removeItem: () => {
                throw securityError();
            },
        };

        const tracker = createSosModalAttemptTracker({ storage: throwingStorage });
        const first = tracker.currentOrCreate("trail-a");
        expect(first.clientSosId).toMatch(/^[0-9a-f]{16}$/);
        expect(first.sosClaimSecret).toMatch(/^[0-9a-f]{32}$/);
        expect(tracker.currentOrCreate("trail-a")).toEqual(first);

        expect(() => tracker.markSucceeded()).not.toThrow();
        const second = tracker.currentOrCreate("trail-a");
        expect(second.clientSosId).not.toBe(first.clientSosId);
        expect(second.sosClaimSecret).not.toBe(first.sosClaimSecret);

        expect(() => tracker.reset()).not.toThrow();
        const third = tracker.currentOrCreate("trail-a");
        expect(third.clientSosId).not.toBe(second.clientSosId);
    });

    it("falls back cleanly in memory when accessing globalThis.sessionStorage throws SecurityError", () => {
        Object.defineProperty(globalThis, "sessionStorage", {
            configurable: true,
            get() {
                throw new DOMException("The operation is insecure.", "SecurityError");
            },
        });

        const tracker = createSosModalAttemptTracker();
        const first = tracker.currentOrCreate("trail-a");
        expect(first.clientSosId).toMatch(/^[0-9a-f]{16}$/);
        expect(first.sosClaimSecret).toMatch(/^[0-9a-f]{32}$/);
        expect(tracker.currentOrCreate("trail-a")).toEqual(first);

        expect(() => tracker.markSucceeded()).not.toThrow();
        const second = tracker.currentOrCreate("trail-a");
        expect(second.clientSosId).not.toBe(first.clientSosId);
    });

    it.each([
        ["corrupt JSON", "{not valid json"],
        ["JSON null", "null"],
        ["JSON array", "[]"],
        ["JSON string", '"0123456789abcdef"'],
        ["missing sosClaimSecret", JSON.stringify({ clientSosId: "0123456789abcdef" })],
        [
            "short clientSosId",
            JSON.stringify({
                clientSosId: "0123456789abcde",
                sosClaimSecret: "0123456789abcdef0123456789abcdef",
            }),
        ],
        [
            "uppercase hex in clientSosId",
            JSON.stringify({
                clientSosId: "0123456789ABCDEF",
                sosClaimSecret: "0123456789abcdef0123456789abcdef",
            }),
        ],
        [
            "non-hex in sosClaimSecret",
            JSON.stringify({
                clientSosId: "0123456789abcdef",
                sosClaimSecret: "zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz",
            }),
        ],
        [
            "wrong length sosClaimSecret",
            JSON.stringify({
                clientSosId: "0123456789abcdef",
                sosClaimSecret: "0123456789abcdef0123456789abcdef00",
            }),
        ],
    ])("ignores and replaces invalid stored payload (%s)", (_label, rawPayload) => {
        const storage = createMemoryStorage({ [SOS_ATTEMPT_STORAGE_KEY]: rawPayload });
        const tracker = createSosModalAttemptTracker({ storage });

        const fresh = tracker.currentOrCreate("trail-a");
        expect(fresh.clientSosId).toMatch(/^[0-9a-f]{16}$/);
        expect(fresh.sosClaimSecret).toMatch(/^[0-9a-f]{32}$/);

        const storedAfter = storage.getItem(SOS_ATTEMPT_STORAGE_KEY);
        expect(storedAfter).not.toBeNull();
        expect(storedAfter).not.toBe(rawPayload);
        expect(JSON.parse(storedAfter!)).toMatchObject(fresh);

        // Reloading now recovers the clean replacement
        expect(createSosModalAttemptTracker({ storage }).currentOrCreate("trail-a")).toEqual(fresh);
    });

    it("reuses the stored pair only for the same trail and within SOS_ATTEMPT_MAX_AGE_MS (H.4-1)", () => {
        const storage = createMemoryStorage();
        let t = 1_000_000;
        const now = () => t;
        const first = createSosModalAttemptTracker({ storage, now }).currentOrCreate("trail-a");

        // reload, same trail, 9 min later → same pair
        t += 9 * 60_000;
        expect(createSosModalAttemptTracker({ storage, now }).currentOrCreate("trail-a")).toEqual(first);

        // reload, other trail → new pair, and storage now holds the new one
        const other = createSosModalAttemptTracker({ storage, now }).currentOrCreate("trail-b");
        expect(other.clientSosId).not.toBe(first.clientSosId);
        expect(JSON.parse(storage.getItem(SOS_ATTEMPT_STORAGE_KEY)!).trailId).toBe("trail-b");
    });

    it("drops a stored pair older than SOS_ATTEMPT_MAX_AGE_MS (H.4-1)", () => {
        const storage = createMemoryStorage();
        let t = 5_000_000;
        const now = () => t;
        const first = createSosModalAttemptTracker({ storage, now }).currentOrCreate("trail-a");
        t += SOS_ATTEMPT_MAX_AGE_MS + 1;
        const later = createSosModalAttemptTracker({ storage, now }).currentOrCreate("trail-a");
        expect(later.clientSosId).not.toBe(first.clientSosId);
    });

    it("ignores the pre-H.4 stored shape without trailId/createdAt (H.4-1)", () => {
        const legacy = { clientSosId: "0123456789abcdef", sosClaimSecret: "0123456789abcdef0123456789abcdef" };
        const storage = createMemoryStorage({ [SOS_ATTEMPT_STORAGE_KEY]: JSON.stringify(legacy) });
        const id = createSosModalAttemptTracker({ storage }).currentOrCreate("trail-a");
        expect(id.clientSosId).not.toBe(legacy.clientSosId);
    });

    it("an in-memory identity for another trail is not reused (H.4-1)", () => {
        const storage = createMemoryStorage();
        const tracker = createSosModalAttemptTracker({ storage });
        const a = tracker.currentOrCreate("trail-a");
        expect(tracker.currentOrCreate("trail-b").clientSosId).not.toBe(a.clientSosId);
    });
});

describe("sendSosWithAttempt (H.4-1)", () => {
    const sos = (status: SosAlertDto["status"], id = "s1") => ({ id, status }) as SosAlertDto;

    it("active reply → success, storage cleared", async () => {
        const storage = createMemoryStorage();
        const tracker = createSosModalAttemptTracker({ storage });
        const send = vi.fn().mockResolvedValue(sos("active"));
        expect(await sendSosWithAttempt(tracker, "trail-a", send)).toEqual(sos("active"));
        expect(send).toHaveBeenCalledTimes(1);
        expect(storage.getItem(SOS_ATTEMPT_STORAGE_KEY)).toBeNull();
    });

    it("null reply → identity kept for the next try", async () => {
        const storage = createMemoryStorage();
        const tracker = createSosModalAttemptTracker({ storage });
        const send = vi.fn().mockResolvedValue(null);
        expect(await sendSosWithAttempt(tracker, "trail-a", send)).toBeNull();
        const firstId = send.mock.calls[0][0].clientSosId;
        await sendSosWithAttempt(tracker, "trail-a", send);
        expect(send.mock.calls[1][0].clientSosId).toBe(firstId);
    });

    it("resolved reply (stale id) → one retry with a fresh identity", async () => {
        const storage = createMemoryStorage();
        const tracker = createSosModalAttemptTracker({ storage });
        const send = vi.fn()
            .mockResolvedValueOnce(sos("resolved", "old"))
            .mockResolvedValueOnce(sos("active", "new"));
        const result = await sendSosWithAttempt(tracker, "trail-a", send);
        expect(result?.id).toBe("new");
        expect(send).toHaveBeenCalledTimes(2);
        expect(send.mock.calls[1][0].clientSosId).not.toBe(send.mock.calls[0][0].clientSosId);
        expect(storage.getItem(SOS_ATTEMPT_STORAGE_KEY)).toBeNull();
    });

    it("closed reply twice → null, no third call", async () => {
        const tracker = createSosModalAttemptTracker({ storage: createMemoryStorage() });
        const send = vi.fn().mockResolvedValue(sos("cancelled"));
        expect(await sendSosWithAttempt(tracker, "trail-a", send)).toBeNull();
        expect(send).toHaveBeenCalledTimes(2);
    });
});
