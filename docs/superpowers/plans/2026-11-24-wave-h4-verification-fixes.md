# Wave H.4 — Fixes from the Wave H.3 verification — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans. Steps use checkbox (`- [ ]`) syntax. **Tests first** for every behaviour change: write the test, see it fail for the reason the step predicts, then fix.
>
> **Execution in this repo:** Antigravity orchestrates; Claude Code verifies afterwards. The four streams below touch disjoint files and run **in parallel**. Inside stream W, do H.4-1a before H.4-1b (same files). Pick each subagent's model from the triage table.
>
> **Deviations are allowed** (a better fix, a plan error, a file outside the Ownership row that must change). Rules: never let two subagents edit the same file at once; keep tests-first; at the end write a **„Wave H.4 — Deviations”** section at the bottom of this file: task ID, what you did instead, why, files touched. List skipped tasks and failing tests too.
>
> **Hard limits (no deviation):** nobody commits, pushes, deploys, runs `pod install`, touches `app/ios/Podfile.lock`, or sends an SOS to `trasee.skillfy.ro`.
>
> **Precondition:** Wave H.3 is in the working tree on `feat/accounts` (uncommitted, HEAD `a522f128`). Line numbers were read on 2026-11-24; re-read each file before editing.

**Goal:** Close the one real safety gap found when verifying Wave H.3 (a stale web SOS identity can swallow a new emergency), plus four small robustness fixes.

**Architecture:** The web SOS attempt identity gets a scope (trail + age) and is cleared when the user's own SOS ends; the send path also detects a reply that points at an already-closed SOS and retries once with a fresh identity. The rest are local guards: a body cap on an internal Go route, a softer seed guard in three data scripts, error visibility for stale-push reporting, and a race fix in the app's background SOS-closure check.

**Tech Stack:** SvelteKit 2 / Svelte 5 + Vitest (web), Go + PocketBase (db), Python 3.12 unittest (scripts), Flutter / Dart (app).

**Spec:** `docs/superpowers/audits/2026-11-23-wave-h-verification.md`, sections „Wave H.3 — verification” and „Wave H.4 — fixes for Antigravity”. Where they differ, this file wins.

## Global Constraints

- No new runtime dependencies. `fake_async` moves to `dev_dependencies` at the version already locked (`pubspec.lock` keeps the same sha256).
- Every `sessionStorage` access stays inside try/catch and must not break SSR.
- User-facing text: none added in this wave.
- Baselines to keep: `flutter analyze` 0 warnings / 0 errors; `npm run check` 0 / 0; vitest failures only `sanitize_html.test.ts`, `http.test.ts` (Node 22.14) and the timing-sensitive `slope_aspect.test.ts` when run in parallel; `make scripts-test` all green; `go test -count=1 ./...` green.

---

## Task triage

| Task | Stream | Severity | Complexity | Model tier | Estimate |
|---|---|---|---|---|---|
| H.4-1a Scoped SOS attempt identity | W | high | M | strong | 35 min |
| H.4-1b Page wiring + closed-SOS retry | W | high | M | strong | 30 min |
| H.4-2 Internal stale-push body cap | G | low | S | light | 10 min |
| H.4-3 Scripts seed guard compares counts | S | low | S | light | 20 min |
| H.4-4a Stale-push report logs failures | W2 | low | S | light | 10 min |
| H.4-4b App closure check: race + persist | A | low | S | mid | 20 min |
| H.4-4c `fake_async` as dev dependency | A | info | S | light | 5 min |
| Integration + full verification | — | — | M | strong | 35 min |

Critical path ≈ stream W (65 min) + integration (35 min) ≈ **1 h 40 min**.

## Ownership (one owner per file)

| Stream | Files |
|---|---|
| W | `web/src/lib/emergency/sos_actions.ts`, `web/src/lib/emergency/sos_actions.test.ts`, `web/src/lib/live/live_client_sos_timeout.test.ts`, `web/src/routes/map/trail/[handle]/[id]/navigate/+page.svelte`, `web/src/lib/components/navigation/sos_modal_and_banner.test.ts` |
| W2 | `web/src/lib/server/live/device_identity.ts`, `web/src/lib/server/live/live_api.test.ts` |
| G | `db/routes/trail_live.go` (only `ReportStalePushEndpoints`), `db/routes/trail_live_push_test.go` |
| S | `scripts/extract_romania_peaks.py`, `scripts/build_salvamont_ro.py`, `scripts/extract_romania_cell_towers.py` and their `scripts/test_*.py` |
| A | `app/lib/services/trail_live_service.dart` (only `_verifyAbsentSosClosures`), `app/test/services/trail_live_service_sos_notify_test.dart`, `app/pubspec.yaml`, `app/pubspec.lock` |

## Progress taskbar (keep updated until everything is finished)

Update when a task starts, when it ends, at least every 30 minutes, and at the end. Statuses: `⬜ todo`, `🔄 running`, `✅ done`, `⚠️ done with deviation`, `❌ failed`, `⏭ skipped`. For each task: start, end, actual, estimate, diff (actual − estimate), model. Remaining = largest stream remaining (estimates of unfinished tasks × that stream's actual/estimate ratio, 1.0 if none finished) + integration.

```
Wave H.4                    [████████████████████] 100 %   updated: 2026-11-24 10:11
Elapsed: 17 min (09:54–10:11)   Remaining (recalculated): 0 min   Pace: 0.19× estimate

| Task | Status | Worker | Model | Start | End | Actual | Estimate | Diff | Note |
|---|---|---|---|---|---|---|---|---|---|
| H.4-1a | ⚠️ | wh4-web-sos | gemini-4-neon-xhigh | 09:54 | 09:57 | 3 min | 35 min | -32 | Scoped/10m SOS attempt tracker (`42/42`); 5 `.toMatchObject` updates |
| H.4-1b | ⚠️ | wh4-web-sos | gemini-4-neon-xhigh | 09:57 | 10:00 | 3 min | 30 min | -27 | `sendSosWithAttempt` (`trailId?: string`), page reset (`52/52`, `check` 0/0) |
| H.4-2 | ✅ | wh4-go-push | gemini-4-carbon-medium | 09:54 | 09:58 | 3 min | 10 min | -7 | `http.MaxBytesReader` 64 KiB cap; `TestPush*` + `go vet` pass |
| H.4-3 | ⚠️ | wh4-scripts | gemini-4-carbon-high | 09:55 | 10:00 | 5 min | 20 min | -15 | Missing-PBF seed guard compares counts (`88/88`); `Warning` after check |
| H.4-4a | ✅ | wh4-web-server | gemini-4-carbon-medium | 09:54 | 09:57 | 2 min | 10 min | -8 | Body drain + warn on HTTP/net error (`29/29`); no URL logged |
| H.4-4b | ⚠️ | wh4-app-sos | gemini-4-neon-high | 09:55 | 09:58 | 3 min | 20 min | -17 | Snapshot `checkedAtByKey` + `!identical` + `finally` persist (`43/43`) |
| H.4-4c | ✅ | wh4-app-sos | gemini-4-neon-high | 09:58 | 10:00 | 2 min | 5 min | -3 | `fake_async: ^1.3.3` direct dev; lock sha unchanged; 175 infos |
| H.4-INT | ✅ | coordinator | gemini-4-neon-xhigh | 10:01 | 10:11 | 10 min | 35 min | -25 | Go 26/26; Flutter 0/0 (`175` infos) & `3540/1 skip`; Web check `0/0`, vitest `172/176` + baseline + `slope_aspect` `3/3`; Scripts `88/88`; HEAD `a522f128`; Podfile.lock `Nov 20 02:17` |
```

---

## Stream W — web SOS identity (high)

**Why:** `createSosModalAttemptTracker` (`web/src/lib/emergency/sos_actions.ts:207-242`) keeps `{clientSosId, sosClaimSecret}` in `sessionStorage` under `wanderer_live_sos_attempt_v1` until `markSucceeded()`. Nothing else clears it: no age limit, no trail scope, no clear when the user's SOS is resolved. Failure: the POST reaches Go and creates the SOS, but the reply times out (12 s), so the id stays stored. Later, in the same tab, the user sends a new SOS. The old id is reused, Go finds the old row (`db/routes/trail_live.go:1124-1166`), and if it is `resolved`/`cancelled` it stays terminal (`:1150-1154`), so no new alert goes out and no push is sent (`:1241`, `!claimedExisting || reactivated`).

### Task H.4-1a: Scoped, expiring attempt identity

**Files:**
- Modify: `web/src/lib/emergency/sos_actions.ts:118-242`
- Test: `web/src/lib/emergency/sos_actions.test.ts` (existing `describe("SOS attempt persistence across reload & reopen (H.3-4)")` at `:197`, helper `createMemoryStorage` at `:181`)

**Interfaces:**
- Produces:
  - `export const SOS_ATTEMPT_MAX_AGE_MS = 10 * 60_000;`
  - `SosAttemptTrackerOptions` gains `now?: () => number` (default `Date.now`).
  - `SosModalAttemptTracker.currentOrCreate(trailId: string): SosAttemptIdentity` (the parameter is new and required).
  - `markSucceeded()` and `reset()` unchanged.
  - Stored JSON shape: `{ clientSosId, sosClaimSecret, trailId, createdAt }` (`createdAt` = epoch ms).

- [x] **Step 1: Write the failing tests** (append to the H.3-4 `describe`; update the existing calls `tracker.currentOrCreate()` → `tracker.currentOrCreate("trail-a")` in this file):

```ts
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
```

Also add `SOS_ATTEMPT_MAX_AGE_MS` to the import list at the top of the test file, and update the other caller `web/src/lib/live/live_client_sos_timeout.test.ts:169` to `tracker.currentOrCreate("trail-a")`. Change the first H.3-4 test's `expect(JSON.parse(raw!)).toEqual(id)` to `expect(JSON.parse(raw!)).toMatchObject(id)`.

- [x] **Step 2: Run, expect FAIL** (`SOS_ATTEMPT_MAX_AGE_MS` not exported; other-trail pair equals the first):
`cd web && npx vitest run src/lib/emergency/sos_actions.test.ts`

- [x] **Step 3: Implement** in `sos_actions.ts`:

```ts
export const SOS_ATTEMPT_MAX_AGE_MS = 10 * 60_000;

interface StoredSosAttempt extends SosAttemptIdentity {
    trailId: string;
    createdAt: number;
}

export interface SosAttemptTrackerOptions {
    createIdentity?: () => SosAttemptIdentity;
    storage?: SosAttemptStorage | null;
    storageKey?: string;
    now?: () => number;
}

export interface SosModalAttemptTracker {
    /** Identity for an SOS on `trailId`: the stored one if same trail and younger than SOS_ATTEMPT_MAX_AGE_MS, else a new one. */
    currentOrCreate: (trailId: string) => SosAttemptIdentity;
    markSucceeded: () => void;
    reset: () => void;
}
```

`readStoredIdentity` returns `StoredSosAttempt | null`: additionally require `typeof trailId === "string"` and `typeof createdAt === "number" && Number.isFinite(createdAt)`; otherwise `null`. `writeStoredIdentity` takes a `StoredSosAttempt`.

```ts
    const now = options.now ?? Date.now;
    let current: StoredSosAttempt | null = null;
    const isUsable = (a: StoredSosAttempt | null, trailId: string): a is StoredSosAttempt =>
        !!a && a.trailId === trailId && now() - a.createdAt >= 0 && now() - a.createdAt < SOS_ATTEMPT_MAX_AGE_MS;

    return {
        currentOrCreate: (trailId) => {
            if (isUsable(current, trailId)) return pick(current);
            const storage = getStorage();
            const stored = readStoredIdentity(storage, storageKey);
            if (isUsable(stored, trailId)) {
                current = stored;
                return pick(stored);
            }
            const created: StoredSosAttempt = { ...createIdentity(), trailId, createdAt: now() };
            current = created;
            writeStoredIdentity(storage, storageKey, created);
            return pick(created);
        },
        markSucceeded: clear,
        reset: clear,
    };
```

with `const pick = (a: StoredSosAttempt): SosAttemptIdentity => ({ clientSosId: a.clientSosId, sosClaimSecret: a.sosClaimSecret });`.

- [x] **Step 4: Run, expect PASS:** `cd web && npx vitest run src/lib/emergency/sos_actions.test.ts`

### Task H.4-1b: Page wiring — pass the trail, clear on resolve, retry once if the reply is a closed SOS

**Files:**
- Modify: `web/src/lib/emergency/sos_actions.ts` (new helper)
- Modify: `web/src/routes/map/trail/[handle]/[id]/navigate/+page.svelte:1454-1505` (`handleTriggerSos`, `handleResolveMySos`)
- Test: `web/src/lib/emergency/sos_actions.test.ts`, `web/src/lib/components/navigation/sos_modal_and_banner.test.ts:122-142`

**Interfaces:**
- Consumes: `SosModalAttemptTracker.currentOrCreate(trailId)` from H.4-1a.
- Produces:
  ```ts
  export async function sendSosWithAttempt(
      tracker: SosModalAttemptTracker,
      trailId: string,
      send: (identity: SosAttemptIdentity) => Promise<SosAlertDto | null>,
  ): Promise<SosAlertDto | null>
  ```
  Calls `send(tracker.currentOrCreate(trailId))`. If the result is `null` → return `null` (identity kept for retry). If `result.status === "active"` → `tracker.markSucceeded()`, return it. Otherwise (the reply is an old resolved/cancelled SOS) → `tracker.reset()`, call `send(tracker.currentOrCreate(trailId))` **once more**; if that returns an `active` SOS → `markSucceeded()` and return it; else return `null`.

- [x] **Step 1: Write the failing tests** in `sos_actions.test.ts` (add `sendSosWithAttempt` to the import list):

```ts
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
```

Replace the two source-regex tests in `sos_modal_and_banner.test.ts:122-142` with:

```ts
describe("navigate page SOS attempt identity wiring (H.4-1)", () => {
    it("handleTriggerSos sends through sendSosWithAttempt scoped to trail.id", () => {
        const src = readFileSync(PAGE_PATH, "utf8");
        const start = src.indexOf("async function handleTriggerSos(");
        const end = src.indexOf("\n    async function ", start + 1);
        const b = src.slice(start, end);
        expect(b).toMatch(/sendSosWithAttempt\(\s*sosAttemptTracker,\s*trail\.id,/);
        expect(b).not.toContain(".currentOrCreate(");
        expect(src).not.toMatch(/if\s*\(\s*!sosModalOpen\s*\)\s*sosAttemptTracker\.reset/);
    });

    it("handleResolveMySos resets the attempt identity only after a successful resolve", () => {
        const src = readFileSync(PAGE_PATH, "utf8");
        const start = src.indexOf("async function handleResolveMySos(");
        const end = src.indexOf("\n    async function ", start + 1);
        const b = src.slice(start, end);
        expect(b).toMatch(/if \(res\.ok\)\s*sosAttemptTracker\.reset\(\)/);
        expect(src.match(/sosAttemptTracker\.reset\(\)/g) ?? []).toHaveLength(1);
    });
});
```

- [x] **Step 2: Run, expect FAIL:**
`cd web && npx vitest run src/lib/emergency/sos_actions.test.ts src/lib/components/navigation/sos_modal_and_banner.test.ts`

- [x] **Step 3: Implement the helper** in `sos_actions.ts` (import type `SosAlertDto` from `#lib/live/live_client.ts` if not already imported):

```ts
export async function sendSosWithAttempt(
    tracker: SosModalAttemptTracker,
    trailId: string,
    send: (identity: SosAttemptIdentity) => Promise<SosAlertDto | null>,
): Promise<SosAlertDto | null> {
    const first = await send(tracker.currentOrCreate(trailId));
    if (!first) return null;
    if (first.status === "active") {
        tracker.markSucceeded();
        return first;
    }
    // The stored id pointed at an SOS that is already closed: start a new one.
    tracker.reset();
    const second = await send(tracker.currentOrCreate(trailId));
    if (second?.status === "active") {
        tracker.markSucceeded();
        return second;
    }
    return null;
}
```

- [x] **Step 4: Wire the page.** In `handleTriggerSos` replace the body of the `try` (`+page.svelte:1466-1487`) with:

```ts
                const created = await sendSosWithAttempt(sosAttemptTracker, trail.id, (identity) =>
                    triggerSos({
                        trailId: trail.id,
                        reason: payload.reason,
                        message: payload.message,
                        requesterName: payload.requesterName,
                        lat: origin.lat,
                        lon: origin.lon,
                        ele: origin.ele,
                        clientSosId: identity.clientSosId,
                        sosClaimSecret: identity.sosClaimSecret,
                    }),
                );
                if (created) {
                    lastMySosPatchAt = Date.now();
                    lastMySosPos = { lat: origin.lat, lon: origin.lon };
                    liveSosAlerts = mergeSosIntoList(liveSosAlerts, created);
                    return true;
                }
                return false;
```

In `handleResolveMySos`, after `liveSosAlerts = res.alerts;` add `if (res.ok) sosAttemptTracker.reset();`. Add `sendSosWithAttempt` to the import from `#lib/emergency/sos_actions.ts` (near `:47`).

- [x] **Step 5: Run, expect PASS:** the two test files above, then `cd web && npm run check` (0 / 0).

---

## Stream G — Go (low)

### Task H.4-2: Body cap on internal `POST /live/push/stale`

**Files:**
- Modify: `db/routes/trail_live.go:1954-1962` (`ReportStalePushEndpoints`)
- Test: `db/routes/trail_live_push_test.go` (inside `TestPushStaleEndpointsInternalRouteAuthValidationAndDeletion`, `:550`)

**Interfaces:** Consumes `maxPublicLiveJSONBodyBytes` (`db/routes/trail_live_public.go:20`, = 64 KiB).

- [x] **Step 1: Failing test** — add after the auth checks, using the existing `callMux` helper and `testLiveSecret`:

```go
	// H.4-2: oversize body is rejected before decoding.
	big := `{"endpoints":["` + strings.Repeat("a", maxPublicLiveJSONBodyBytes+1) + `"]}`
	if st, raw := callMux(http.MethodPost, "/live/push/stale", big, testLiveSecret, "", ""); st != http.StatusBadRequest && st != http.StatusRequestEntityTooLarge {
		t.Fatalf("oversize body -> %d (%s), want 400/413", st, raw)
	}
```

- [x] **Step 2: Run, expect FAIL** (today it decodes the whole body and returns 200 with `deleted: 0`):
`cd db && go test -count=1 -run TestPushStaleEndpointsInternalRouteAuthValidationAndDeletion ./routes/`

- [x] **Step 3: Implement** — right after `verifyLiveInternalSecret` succeeds:

```go
	e.Request.Body = http.MaxBytesReader(e.Response, e.Request.Body, maxPublicLiveJSONBodyBytes)
```

- [x] **Step 4: Run, expect PASS** (same command), then `go vet ./routes/`.

---

## Stream S — scripts (low)

### Task H.4-3: Missing `--pbf` + `--seed-curated` refuses only when it would shrink the data

**Why:** today the guard refuses whenever the existing output has any rows (`extract_romania_peaks.py:495`, `build_salvamont_ro.py:742-752`, `extract_romania_cell_towers.py:693-704`), so re-running the seed over a seed-only file fails. The aim is "never replace real data with the smaller seed".

**Files:**
- Modify: the three scripts above.
- Test: `scripts/test_extract_romania_peaks.py`, `scripts/test_build_salvamont_ro.py`, `scripts/test_extract_romania_cell_towers.py` (next to each `test_missing_pbf_with_seed_curated_refuses_to_overwrite_existing_data`).

**Rule (same in all three):** when `--pbf` is given, the file is missing and `--seed-curated` is set, **build the seed output first**, then refuse (exit 1, write nothing) only if an existing output has **more** rows than the seed output (peaks: catalog count; Salvamont: `len(points)`; cell towers: towers **or** landmarks). Equal or fewer rows → write the seed. Existing tests that put a large real file in place must still exit 1.

- [x] **Step 1: Failing test per script** — copy the structure of the script's existing `test_missing_pbf_with_seed_curated_falls_back_when_output_missing_empty_or_corrupt` and add a case where the output file **already contains exactly the seed output** (produce it by first running the script with `--seed-curated` only, no `--pbf`, into the temp path). Then run with `--pbf <missing> --seed-curated` and assert exit code 0 and that the row counts in the file are unchanged (do not compare bytes: the cell-tower bundle carries a `generatedAt` timestamp).

- [x] **Step 2: Run, expect FAIL** (exit 1 today): `make scripts-test`

- [x] **Step 3: Implement.** Move each script's guard to the point where the seed payload is built and before any write:
  - **Peaks:** in the missing-pbf branch only set a flag `seed_fallback = True` (keep the warning print). After `catalog = build_columnar_catalog(nodes, min_ele_m=min_ele)` and before the write loop: `if seed_fallback and _read_existing_peak_count(args.out) > _catalog_count(catalog): <same error print>; raise SystemExit(1)`, where `_catalog_count(catalog)` uses the same rules as `_read_existing_peak_count` (`count`, else `len(ids)`, else `len(names)`).
  - **Salvamont:** flag in the missing-pbf branch; after the dataset dict is built (before the writes at `:792-794`): refuse if `_read_existing_point_count((args.out_web, args.out_app)) > len(dataset["points"])`.
  - **Cell towers:** flag in the missing-pbf branch; just before `write_bundle(targets, payload)` (`:773`): `existing_towers, existing_peaks = _read_existing_emergency_counts(targets)`; refuse if `existing_towers > len(deduped_towers)` or `existing_peaks > len(deduped_peaks)`.

- [x] **Step 4: Run, expect PASS:** `make scripts-test` (all green, including the existing refuse tests).

---

## Stream W2 — web server (low)

### Task H.4-4a: `reportStalePushEndpoint` reads the reply and logs failures

**Files:**
- Modify: `web/src/lib/server/live/device_identity.ts:292-306`
- Test: `web/src/lib/server/live/live_api.test.ts` (next to the test at `:240`)

- [x] **Step 1: Failing test:**

```ts
it("reportStalePushEndpoint logs non-2xx and network errors without throwing (H.4-4a)", async () => {
    const warn = vi.spyOn(console, "warn").mockImplementation(() => {});
    const failing = vi.fn().mockResolvedValue(new Response("nope", { status: 500 }));
    await expect(
        reportStalePushEndpoint("https://fcm.googleapis.com/fcm/send/x", failing as unknown as typeof fetch),
    ).resolves.toBeUndefined();
    const throwing = vi.fn().mockRejectedValue(new Error("down"));
    await expect(
        reportStalePushEndpoint("https://fcm.googleapis.com/fcm/send/y", throwing as unknown as typeof fetch),
    ).resolves.toBeUndefined();
    expect(warn).toHaveBeenCalledTimes(2);
    warn.mockRestore();
});
```

- [x] **Step 2: Run, expect FAIL** (no warn; the throwing case rejects): `cd web && npx vitest run src/lib/server/live/live_api.test.ts`

- [x] **Step 3: Implement:**

```ts
	try {
		const res = await forwardLiveToDb(
			"/push/stale",
			{ method: "POST", body: JSON.stringify({ endpoint: clean }) },
			"",
			"",
			fetchImpl,
		);
		await res.body?.cancel().catch(() => {});
		if (!res.ok) console.warn(`[push] stale endpoint report failed: HTTP ${res.status}`);
	} catch (err) {
		console.warn("[push] stale endpoint report failed:", err instanceof Error ? err.message : err);
	}
```

Do not log the endpoint itself (it is a per-device capability URL).

- [x] **Step 4: Run, expect PASS** (same file), then `npm run check`.

---

## Stream A — app (low)

### Task H.4-4b: Background closure check — skip keys seen active again, always persist

**Why:** in `_verifyAbsentSosClosures` (`app/lib/services/trail_live_service.dart:864-899`): (1) if the SOS is seen active again while the `GET /live/sos/{id}` is in flight, the late "closed" answer still removes the refreshed entry and cancels the notification; (2) if `cancelForKey` throws, `_persistNotified()` is skipped, so the removed key comes back after a restart.

**Files:**
- Modify: `app/lib/services/trail_live_service.dart:864-899`
- Test: `app/test/services/trail_live_service_sos_notify_test.dart` (near the H.3-3 tests at `:918`; reuse that file's service/fake-client setup and `flushPendingSosClosureChecksForTest()`)

- [x] **Step 1: Failing tests** (follow the setup of the existing H.3-3 tests in the same file):
  1. *Re-activated during check:* notified SOS `k`, heartbeat without `k` starts a closure check whose fake `GET` is held by a `Completer`; meanwhile a heartbeat **with** `k` active (clock advanced 1 s) refreshes `trackedAt`; then complete the `GET` with `{"status":"resolved"}` and flush. Expect: `cancelForKey(k)` **not** called, `k` still tracked.
  2. *Cancel throws:* fake notification helper whose `cancelForKey` throws; closure check resolves `k`; flush; create a **new** service over the same notified-ids file. Expect: `k` is not tracked after restart.

- [x] **Step 2: Run, expect FAIL:** `cd app && flutter test test/services/trail_live_service_sos_notify_test.dart`

- [x] **Step 3: Implement:**

```dart
    if (confirmedClosed.isEmpty) return;
    var changed = false;
    try {
      await _ensureNotifiedLoaded();
      for (final item in batch) {
        if (!confirmedClosed.contains(item.key)) continue;
        final entry = _onlineNotifiedSosKeys[item.key];
        if (entry == null) continue;
        final checkedAt = item.entry.lastCheckedAt;
        // Seen active again after this check was issued: the closed answer is stale.
        if (checkedAt != null && entry.trackedAt.isAfter(checkedAt)) continue;
        _onlineNotifiedSosKeys.remove(item.key);
        changed = true;
        for (final k in entry.ids) {
          _notifiedSosIds.remove(k);
        }
        IncomingSosBus.instance.resolve(item.key);
        try {
          await _notificationHelper.cancelForKey(item.key);
        } catch (_) {
          // Notification may already be gone; state below is still persisted.
        }
      }
    } catch (_) {
      // Best-effort cleanup in background closure check.
    } finally {
      if (changed) {
        try {
          await _persistNotified();
        } catch (_) {}
      }
    }
```

(`confirmedClosed` may become a `Set<String>`.)

- [x] **Step 4: Run, expect PASS** (same file), then `flutter analyze --no-fatal-infos lib/services/trail_live_service.dart`.

### Task H.4-4c: `fake_async` as a declared dev dependency

**Files:** `app/pubspec.yaml` (`dev_dependencies`, `:77`), `app/pubspec.lock`

- [x] **Step 1:** Read the locked version: `grep -n -A6 '^  fake_async:' app/pubspec.lock`.
- [x] **Step 2:** Add `  fake_async: ^<that version>` under `dev_dependencies` (alphabetical, before `flutter_lints`). Run `cd app && flutter pub get`. Expected lock diff: only `dependency: transitive` → `dependency: "direct dev"` for `fake_async`, same sha256. If anything else in the lock changes, revert and report it as a deviation.
- [x] **Step 3:** `cd app && flutter analyze --no-fatal-infos` → the `depend_on_referenced_packages` info for `test/util/map/safe_camera_test.dart` is gone; still 0 warnings / 0 errors.

---

## Task H.4-INT: Integration and full verification

Run sequentially after all streams finish, and paste the results into the progress table note:

1. `cd db && go vet ./... && go test -count=1 ./...`
2. `cd app && flutter analyze --no-fatal-infos && flutter test`
3. `cd web && npm run check && npx vitest run` (allowed failures listed in Global Constraints only)
4. `make scripts-test`
5. `git log -1 --oneline` is still `a522f128`; `app/ios/Podfile.lock` mtime unchanged (2026-11-20 02:17).

Then write the „Wave H.4 — Deviations” section below.

## Self-review notes (plan author)

- Spec coverage: H.4-1 → H.4-1a/b; H.4-2 → H.4-2; H.4-3 → H.4-3; H.4-4 (web log, app finally, fake_async) → H.4-4a/b/c, plus the app re-activation race found in the same verification.
- Not in scope: the native app's own SOS create path (it does not use the web tracker); `--seed-curated` without `--pbf` still overwrites on purpose (explicit seed request, covered by existing tests).

---

## Wave H.4 — Deviations

- **H.4-1a (`wh4-web-sos`):**
  - **What:** Updated all 5 raw-storage equality assertions (`expect(JSON.parse(...)).toEqual(...)` → `.toMatchObject(...)`) in `web/src/lib/emergency/sos_actions.test.ts` (not just the first H.3-4 test at `:225`, also `:306, :313, :317, :415`), and evaluated `const age = now() - a.createdAt` once inside `isUsable` (`web/src/lib/emergency/sos_actions.ts:247`).
  - **Why:** Persisted JSON now includes `trailId` and `createdAt`, so the 4 additional raw-storage `.toEqual` checks in `sos_actions.test.ts` also needed `.toMatchObject`; computing `age` once ensures a single monotonic timestamp per check.
  - **Files touched:** `web/src/lib/emergency/sos_actions.ts`, `web/src/lib/emergency/sos_actions.test.ts`, `web/src/lib/live/live_client_sos_timeout.test.ts`.
- **H.4-1b (`wh4-web-sos`):**
  - **What:** Typed `sendSosWithAttempt`'s `trailId` parameter as `string | undefined` and normalized `const scope = trailId ?? ""` before calling `tracker.currentOrCreate(scope)` (`web/src/lib/emergency/sos_actions.ts:278-284`).
  - **Why:** `Trail.id` is optional (`id?: string`) in the web model, causing `svelte-check` to reject `trail.id` on `navigate/+page.svelte:1468` under strict `trailId: string`; normalizing at the boundary preserves `SosModalAttemptTracker.currentOrCreate(trailId: string)` and matches `triggerSos` / `getSavedGroupSession`.
  - **Files touched:** `web/src/lib/emergency/sos_actions.ts`, `web/src/lib/emergency/sos_actions.test.ts`, `web/src/routes/map/trail/[handle]/[id]/navigate/+page.svelte`, `web/src/lib/components/navigation/sos_modal_and_banner.test.ts`.
- **H.4-3 (`wh4-scripts`):**
  - **What:** Deferred the missing-PBF `Warning:` stderr message in all three scripts (`scripts/extract_romania_peaks.py:549-552`, `scripts/build_salvamont_ro.py:788-791`, `scripts/extract_romania_cell_towers.py:754-757`) until after the post-build seed-vs-existing row count check, instead of printing `Warning` inside the early `--pbf` check branch.
  - **Why:** Refused runs (`existing > seed`) exit 1 with `Error:` and write nothing; printing `Warning: ... using/falling back ...` before knowing whether the run will refuse would contradict the error exit.
  - **Files touched:** `scripts/extract_romania_peaks.py`, `scripts/test_extract_romania_peaks.py`, `scripts/build_salvamont_ro.py`, `scripts/test_build_salvamont_ro.py`, `scripts/extract_romania_cell_towers.py`, `scripts/test_extract_romania_cell_towers.py`.
- **H.4-4b (`wh4-app-sos`):**
  - **What:** Snapshotted `checkedAtByKey` before `await Future.wait(...)` and added an `!identical(entry, item.entry)` check alongside `entry.trackedAt.isAfter(checkedAt)` (`app/lib/services/trail_live_service.dart:867-898`); in `app/test/services/trail_live_service_sos_notify_test.dart`, added a `_ThrowingCancelNotificationHelper` subclass overriding `cancelForKey` and verified persistence across restart via a second `TrailLiveService` heartbeat over the same store file.
  - **Why:** Reading `item.entry.lastCheckedAt` after `Future.wait` can race if a subsequent heartbeat updates `lastCheckedAt` while another request in the batch is still in flight, and `!identical` protects against map entry replacement; `SosLocalNotificationHelper.cancelForKey` catches plugin errors internally, and `_ensureNotifiedLoaded()` loads lazily on the first service action after restart.
  - **Files touched:** `app/lib/services/trail_live_service.dart`, `app/test/services/trail_live_service_sos_notify_test.dart`.
- **H.4-INT (`coordinator`):**
  - **Skipped tasks / failing tests:** None skipped. `cd web && npx vitest run` exited 1 solely on the two known Node 22.14 `undici` baseline suites (`src/lib/util/sanitize_html.test.ts`, `src/lib/server/http.test.ts`) plus the parallel-load timing test `src/lib/navigation/slope_aspect.test.ts` (`38.17 ms` vs `< 35 ms`), which passed when re-run standalone (`npx vitest run src/lib/navigation/slope_aspect.test.ts` → `3/3`, `22 ms < 35 ms`). All Go (`26/26` tested packages + `go vet`), Flutter (`flutter analyze --no-fatal-infos`: 0 errors / 0 warnings / 175 infos; `flutter test`: `3540 passed, 1 skipped`), `npm run check` (0 / 0), and `make scripts-test` (`88/88`) suites passed; `HEAD` remains `a522f128` and `app/ios/Podfile.lock` mtime remains `2026-11-20 02:17`.
