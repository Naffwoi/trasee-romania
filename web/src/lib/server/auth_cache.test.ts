import { describe, expect, it } from "vitest";
import { AuthCache, hashAuthCredential, type AuthCacheEntry } from "./auth_cache";

function makeEntry(userId: string, overrides: Partial<AuthCacheEntry> = {}): AuthCacheEntry {
    return {
        pbToken: `jwt-for-${userId}`,
        record: { id: userId, collectionName: "users", name: "Hiker" },
        settings: { id: `set-${userId}`, user: userId, language: "ro" } as any,
        actorId: `actor-${userId}`,
        missingConsents: [],
        ...overrides,
    };
}

describe("AuthCache", () => {
    it("hashes credentials deterministically with SHA-256 hex", () => {
        const h1 = hashAuthCredential("wds_abc123");
        const h2 = hashAuthCredential("wds_abc123");
        const h3 = hashAuthCredential("wds_other");
        expect(h1).toHaveLength(64);
        expect(h1).toBe(h2);
        expect(h1).not.toBe(h3);
    });

    it("fills a missing meilisearch token without extending the entry's TTL", () => {
        let nowMs = 1_000_000;
        const cache = new AuthCache({ now: () => nowMs });
        const key = hashAuthCredential("wds_tok-fill");
        cache.set(key, makeEntry("user-1"));
        expect(cache.get(key)?.meilisearchToken).toBeUndefined();

        nowMs += 30_000;
        cache.setMeilisearchToken(key, "ms-token");
        expect(cache.get(key)?.meilisearchToken).toBe("ms-token");

        nowMs += 30_000;
        expect(cache.get(key)).toBeUndefined();
        // No entry: no-op, never creates one.
        cache.setMeilisearchToken(key, "ms-token");
        expect(cache.get(key)).toBeUndefined();
    });

    it("returns cached entry before 60s TTL and expires at 60s", () => {
        let nowMs = 1_000_000;
        const cache = new AuthCache({ now: () => nowMs });
        const key = hashAuthCredential("wds_tok1");
        const entry = makeEntry("user-1", {
            deviceSessionId: "sess-1",
            missingConsents: ["terms"],
        });

        cache.set(key, entry);

        nowMs += 59_999;
        const hit = cache.get(key);
        expect(hit).toEqual(entry);

        // Mutating returned object must not corrupt cached entry
        hit!.record.language = "en";
        hit!.missingConsents.push("privacy");
        expect(cache.get(key)?.record.language).toBeUndefined();
        expect(cache.get(key)?.missingConsents).toEqual(["terms"]);

        nowMs += 1; // 60_000 ms elapsed
        expect(cache.get(key)).toBeUndefined();
    });

    it("stores negative entries for 10s TTL and clears them afterwards", () => {
        let nowMs = 5_000;
        const cache = new AuthCache({ now: () => nowMs });
        const key = hashAuthCredential("wds_revoked");

        cache.setNegative(key, "session_revoked");
        expect(cache.get(key)).toBeUndefined();
        expect(cache.getNegative(key)).toEqual({ reason: "session_revoked" });

        nowMs += 9_999;
        expect(cache.getNegative(key)).toEqual({ reason: "session_revoked" });

        nowMs += 1; // 10_000 ms elapsed
        expect(cache.getNegative(key)).toBeUndefined();
    });

    it("enforces LRU max entries cap and refreshes recency on get", () => {
        const nowMs = 10_000;
        const cache = new AuthCache({ maxEntries: 3, now: () => nowMs });
        const k1 = hashAuthCredential("cred-1");
        const k2 = hashAuthCredential("cred-2");
        const k3 = hashAuthCredential("cred-3");
        const k4 = hashAuthCredential("cred-4");

        cache.set(k1, makeEntry("u1"));
        cache.set(k2, makeEntry("u2"));
        cache.set(k3, makeEntry("u3"));

        // Touch k1 so k2 becomes least-recently-used
        expect(cache.get(k1)?.record.id).toBe("u1");

        cache.set(k4, makeEntry("u4"));

        expect(cache.get(k2)).toBeUndefined();
        expect(cache.get(k1)?.record.id).toBe("u1");
        expect(cache.get(k3)?.record.id).toBe("u3");
        expect(cache.get(k4)?.record.id).toBe("u4");
    });

    it("invalidates all cached credentials for a user via reverse index without affecting others", () => {
        const nowMs = 20_000;
        const cache = new AuthCache({ now: () => nowMs });
        const user1Cookie = hashAuthCredential("cookie-jwt-u1");
        const user1DeviceA = hashAuthCredential("wds_u1_a");
        const user1DeviceB = hashAuthCredential("wds_u1_b");
        const user2Device = hashAuthCredential("wds_u2_a");

        cache.set(user1Cookie, makeEntry("u1"));
        cache.set(user1DeviceA, makeEntry("u1", { deviceSessionId: "sA" }));
        cache.set(user1DeviceB, makeEntry("u1", { deviceSessionId: "sB" }));
        cache.set(user2Device, makeEntry("u2", { deviceSessionId: "s2" }));

        cache.invalidateUser("u1");

        expect(cache.get(user1Cookie)).toBeUndefined();
        expect(cache.get(user1DeviceA)).toBeUndefined();
        expect(cache.get(user1DeviceB)).toBeUndefined();
        expect(cache.get(user2Device)?.record.id).toBe("u2");
    });
});
