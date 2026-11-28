// @vitest-environment node
import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { render } from "svelte/server";
import { describe, expect, it } from "vitest";
import type { SosAlertDto } from "#lib/live/live_client.ts";
import { SOS_RESOLVE_ERROR_RO, SOS_SEND_ERROR_RO } from "#lib/emergency/sos_actions.ts";
import SosInlineError from "./sos_inline_error.svelte";
import SosModalAndBanner from "./sos_modal_and_banner.svelte";

const text = (html: string) => html.replace(/<!--.*?-->/g, "").replace(/<[^>]+>/g, "");

describe("SosInlineError (H2.1)", () => {
    it("send error shows the message and a clickable tel:112 link", () => {
        const { body } = render(SosInlineError, {
            props: { kind: "send", testid: "sos-send-error" },
        });
        expect(text(body).replace(/\s+/g, " ").trim()).toBe(SOS_SEND_ERROR_RO);
        expect(body).toContain('data-testid="sos-send-error"');
        expect(body).toContain('href="tel:112"');
        expect(body).toContain('role="alert"');
    });

    it("resolve error shows 'Nu am putut anula' and no 112 link", () => {
        const { body } = render(SosInlineError, {
            props: { kind: "resolve", testid: "sos-resolve-error" },
        });
        expect(text(body).trim()).toBe(SOS_RESOLVE_ERROR_RO);
        expect(body).not.toContain("tel:112");
    });
});

const PAGE_PATH = fileURLToPath(
    new URL("../../../routes/map/trail/[handle]/[id]/navigate/+page.svelte", import.meta.url),
);

function sosDto(over: Partial<SosAlertDto>): SosAlertDto {
    return {
        id: "s1",
        trailId: "t1",
        status: "active",
        reason: "lost",
        message: "",
        requesterName: "",
        lat: 45.41,
        lon: 25.45,
        ele: 1500,
        responderCount: 0,
        nearestEtaSec: null,
        nearestDistanceM: null,
        isMine: false,
        amResponding: false,
        createdAt: new Date().toISOString(),
        expiresAt: null,
        lastSeenAt: new Date().toISOString(),
        ...over,
    };
}

/** Returns the opening tag of the element carrying `data-testid="<id>"`. */
function tagFor(html: string, testid: string): string {
    const m = html.match(new RegExp(`<[^>]*data-testid="${testid}"[^>]*>`));
    if (!m) throw new Error(`no element with data-testid="${testid}"`);
    return m[0];
}

describe("SOS controls stay enabled while reports/votes are busy (H.1-2)", () => {
    it("renders SOS submit/resolve/respond enabled with submitting={sosBusy=false} while liveBusy=true", () => {
        const liveBusy = true;
        const sosBusy = false;

        const sos = render(SosModalAndBanner, {
            props: {
                modalOpen: true,
                myActiveSos: sosDto({ id: "mine", isMine: true }),
                nearbySos: sosDto({ id: "other" }),
                submitting: sosBusy,
            },
        }).body;
        for (const id of ["sos-submit-btn", "sos-resolve-btn", "sos-respond-btn"]) {
            expect(tagFor(sos, id)).not.toMatch(/\sdisabled(=|\s|>)/);
        }
        expect(sos).toContain("Trimite SOS în zonă");
        expect(sos).not.toContain("Se trimite...");

        // Report/vote components (WazeNearbyPrompt voting / WazeReportSheet submitting) receive
        // liveBusy=true independently; that wiring is asserted on the page source below.
        expect(liveBusy).toBe(true);
    });

    it("navigate page wires SosModalAndBanner to a dedicated sosBusy flag", () => {
        const src = readFileSync(PAGE_PATH, "utf8");
        expect(src).toMatch(/let sosBusy = \$state\(false\);/);
        expect(src).toMatch(/let liveBusy = \$state\(false\);/);

        const modal = src.match(/<SosModalAndBanner[\s\S]*?\/>/)?.[0] ?? "";
        expect(modal).toContain("submitting={sosBusy}");
        expect(modal).not.toContain("liveBusy");

        const body = (name: string) => {
            const start = src.indexOf(`async function ${name}(`);
            expect(start, name).toBeGreaterThan(-1);
            const next = src.indexOf("\n    async function ", start + 1);
            const nextFn = src.indexOf("\n    function ", start + 1);
            const end = Math.min(...[next, nextFn].filter((i) => i > -1));
            return src.slice(start, end);
        };
        for (const fn of ["handleTriggerSos", "handleResolveMySos", "handleRespondSos"]) {
            const b = body(fn);
            expect(b, fn).not.toContain("liveBusy");
            expect(b, fn).toContain("sosBusy");
        }
        expect(body("handleSubmitReport")).toContain("liveBusy");
        expect(body("handleSubmitReport")).not.toContain("sosBusy");

        // Report/vote UI keeps using liveBusy.
        expect(src).toMatch(/<WazeNearbyPrompt[\s\S]*?voting=\{liveBusy\}/);
        expect(src).toMatch(/<WazeReportSheet[\s\S]*?submitting=\{liveBusy\}/);
    });
});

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
