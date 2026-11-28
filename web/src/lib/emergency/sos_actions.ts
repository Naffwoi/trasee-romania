import type { SosAlertDto } from "#lib/live/live_client.ts";

export const SOS_SEND_ERROR_RO = "Nu am putut trimite SOS. Sună la 112.";
export const SOS_RESOLVE_ERROR_RO = "Nu am putut anula. Încearcă din nou.";

type MaybeOk = Promise<boolean | void> | boolean | void;

/**
 * Runs the send-SOS callback. Only an explicit `true` counts as success;
 * `false`, `undefined`, or a thrown/rejected callback is a failure so the UI
 * never closes the modal (and drops the typed message) on a failed send.
 */
export async function attemptSendSos<P>(
    onTriggerSos: ((payload: P) => MaybeOk) | undefined,
    payload: P,
): Promise<boolean> {
    if (!onTriggerSos) return false;
    try {
        return (await onTriggerSos(payload)) === true;
    } catch {
        return false;
    }
}

/**
 * Runs the send-SOS callback and maps the outcome to the inline error the
 * modal must show. A `false`/thrown/timed-out send yields the Romanian
 * "call 112" message so the user is never left waiting on a dead request.
 */
export async function runSosSend<P>(
    onTriggerSos: ((payload: P) => MaybeOk) | undefined,
    payload: P,
): Promise<{ ok: boolean; errorText: string | null }> {
    const ok = await attemptSendSos(onTriggerSos, payload);
    return ok ? { ok: true, errorText: null } : { ok: false, errorText: SOS_SEND_ERROR_RO };
}

/** Runs the resolve-my-SOS callback; only an explicit `true` is success. */
export async function attemptResolveSos(
    onResolveMySos: (() => MaybeOk) | undefined,
): Promise<boolean> {
    if (!onResolveMySos) return false;
    try {
        return (await onResolveMySos()) === true;
    } catch {
        return false;
    }
}

/**
 * Marks an own SOS as resolved on the server. The local alert list is only
 * filtered when the server confirmed the update (non-null result).
 */
export async function resolveOwnSos(
    sosId: string,
    alerts: SosAlertDto[],
    update: (id: string, patch: { status: "resolved" }) => Promise<SosAlertDto | null>,
): Promise<{ ok: boolean; alerts: SosAlertDto[] }> {
    try {
        const updated = await update(sosId, { status: "resolved" });
        if (!updated) return { ok: false, alerts };
        return { ok: true, alerts: alerts.filter((s) => s.id !== sosId) };
    } catch {
        return { ok: false, alerts };
    }
}

/** A get/set pair over a single busy flag (e.g. a Svelte `$state` variable). */
export interface BusyFlag {
    get: () => boolean;
    set: (busy: boolean) => void;
}

/**
 * Runs `fn` guarded by its OWN busy flag: if that flag is already set, returns
 * `whenBusy` without running; otherwise sets it for the duration of `fn` and
 * always clears it afterwards. SOS actions use a dedicated `sosBusy` flag so a
 * pending report/vote (`liveBusy`) can never delay or block an SOS dispatch.
 */
export async function runWithBusyFlag<T>(
    flag: BusyFlag,
    fn: () => Promise<T> | T,
    whenBusy: T,
): Promise<T> {
    if (flag.get()) return whenBusy;
    flag.set(true);
    try {
        return await fn();
    } finally {
        flag.set(false);
    }
}

/**
 * Idempotency identity for one SOS create attempt. The server (SvelteKit and
 * Go) requires a 16-lowercase-hex `clientSosId` together with a
 * 32-lowercase-hex `sosClaimSecret`; retries of the same attempt must resend
 * the exact same pair so a slow-but-delivered first POST is deduplicated.
 */
export interface SosAttemptIdentity {
    clientSosId: string;
    sosClaimSecret: string;
}

function randomHex(bytes: number): string {
    const buf = new Uint8Array(bytes);
    globalThis.crypto.getRandomValues(buf);
    let out = "";
    for (const b of buf) out += b.toString(16).padStart(2, "0");
    return out;
}

/** A fresh 16-hex `clientSosId` + 32-hex `sosClaimSecret` from a CSPRNG. */
export function createSosAttemptIdentity(): SosAttemptIdentity {
    return { clientSosId: randomHex(8), sosClaimSecret: randomHex(16) };
}

export const SOS_ATTEMPT_STORAGE_KEY = "hiiko_live_sos_attempt_v1";
export const SOS_ATTEMPT_MAX_AGE_MS = 10 * 60_000;

interface StoredSosAttempt extends SosAttemptIdentity {
    trailId: string;
    createdAt: number;
}

export type SosAttemptStorage = Pick<Storage, "getItem" | "setItem" | "removeItem">;

export interface SosAttemptTrackerOptions {
    createIdentity?: () => SosAttemptIdentity;
    storage?: SosAttemptStorage | null;
    storageKey?: string;
    now?: () => number;
}

export interface SosModalAttemptTracker {
    /** The identity of the current SOS attempt for `trailId`, loaded from storage or created on first use. */
    currentOrCreate: (trailId: string) => SosAttemptIdentity;
    /** The SOS was created: clear memory and sessionStorage so the next send gets a new identity. */
    markSucceeded: () => void;
    /** Explicit reset: clear memory and sessionStorage so the next send gets a new identity. */
    reset: () => void;
}

const HEX_16_RE = /^[0-9a-f]{16}$/;
const HEX_32_RE = /^[0-9a-f]{32}$/;

const pick = (a: StoredSosAttempt): SosAttemptIdentity => ({
    clientSosId: a.clientSosId,
    sosClaimSecret: a.sosClaimSecret,
});

function resolveSessionStorage(): SosAttemptStorage | null {
    try {
        const storage = (globalThis as { sessionStorage?: SosAttemptStorage }).sessionStorage;
        if (
            storage &&
            typeof storage.getItem === "function" &&
            typeof storage.setItem === "function" &&
            typeof storage.removeItem === "function"
        ) {
            return storage;
        }
        return null;
    } catch {
        return null;
    }
}

function readStoredIdentity(
    storage: SosAttemptStorage | null,
    key: string,
): StoredSosAttempt | null {
    if (!storage) return null;
    let raw: string | null;
    try {
        raw = storage.getItem(key);
    } catch {
        return null;
    }
    if (!raw) return null;
    try {
        const parsed: unknown = JSON.parse(raw);
        if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) return null;
        const { clientSosId, sosClaimSecret, trailId, createdAt } = parsed as Record<
            string,
            unknown
        >;
        if (
            typeof clientSosId !== "string" ||
            typeof sosClaimSecret !== "string" ||
            typeof trailId !== "string" ||
            typeof createdAt !== "number" ||
            !Number.isFinite(createdAt)
        ) {
            return null;
        }
        if (!HEX_16_RE.test(clientSosId) || !HEX_32_RE.test(sosClaimSecret)) return null;
        return { clientSosId, sosClaimSecret, trailId, createdAt };
    } catch {
        return null;
    }
}

function writeStoredIdentity(
    storage: SosAttemptStorage | null,
    key: string,
    identity: StoredSosAttempt,
): void {
    if (!storage) return;
    try {
        storage.setItem(key, JSON.stringify(identity));
    } catch {
        // Blocked or full sessionStorage (e.g. Safari private mode) degrades to in-memory tracking.
    }
}

function removeStoredIdentity(storage: SosAttemptStorage | null, key: string): void {
    if (!storage) return;
    try {
        storage.removeItem(key);
    } catch {
        // Ignore storage cleanup errors when sessionStorage is blocked.
    }
}

/**
 * Holds one `SosAttemptIdentity` across timeout/failure retries, modal close/reopen,
 * and page reloads (via `sessionStorage`) scoped to one trail and bounded by
 * `SOS_ATTEMPT_MAX_AGE_MS`, until `markSucceeded()` or `reset()` clears it.
 */
export function createSosModalAttemptTracker(
    createIdentityOrOptions?: (() => SosAttemptIdentity) | SosAttemptTrackerOptions,
): SosModalAttemptTracker {
    const options: SosAttemptTrackerOptions =
        typeof createIdentityOrOptions === "function"
            ? { createIdentity: createIdentityOrOptions }
            : (createIdentityOrOptions ?? {});
    const createIdentity = options.createIdentity ?? createSosAttemptIdentity;
    const storageKey = options.storageKey ?? SOS_ATTEMPT_STORAGE_KEY;
    const now = options.now ?? Date.now;
    const getStorage = (): SosAttemptStorage | null =>
        options.storage === undefined ? resolveSessionStorage() : options.storage;

    let current: StoredSosAttempt | null = null;
    const isUsable = (a: StoredSosAttempt | null, trailId: string): a is StoredSosAttempt => {
        if (!a || a.trailId !== trailId) return false;
        const age = now() - a.createdAt;
        return age >= 0 && age < SOS_ATTEMPT_MAX_AGE_MS;
    };
    const clear = () => {
        current = null;
        removeStoredIdentity(getStorage(), storageKey);
    };

    return {
        currentOrCreate: (trailId) => {
            if (isUsable(current, trailId)) return pick(current);
            const storage = getStorage();
            const stored = readStoredIdentity(storage, storageKey);
            if (isUsable(stored, trailId)) {
                current = stored;
                return pick(stored);
            }
            const created: StoredSosAttempt = {
                ...createIdentity(),
                trailId,
                createdAt: now(),
            };
            current = created;
            writeStoredIdentity(storage, storageKey, created);
            return pick(created);
        },
        markSucceeded: clear,
        reset: clear,
    };
}

export async function sendSosWithAttempt(
    tracker: SosModalAttemptTracker,
    trailId: string | undefined,
    send: (identity: SosAttemptIdentity) => Promise<SosAlertDto | null>,
): Promise<SosAlertDto | null> {
    const scope = trailId ?? "";
    const first = await send(tracker.currentOrCreate(scope));
    if (!first) return null;
    if (first.status === "active") {
        tracker.markSucceeded();
        return first;
    }
    // The stored id pointed at an SOS that is already closed: start a new one.
    tracker.reset();
    const second = await send(tracker.currentOrCreate(scope));
    if (second?.status === "active") {
        tracker.markSucceeded();
        return second;
    }
    return null;
}
