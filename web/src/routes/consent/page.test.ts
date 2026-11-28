import { describe, expect, it, vi } from "vitest";
import { load } from "./+page";

describe("/consent +page.ts load", () => {
    it("redirects immediately to next when GET /api/v1/account reports empty missing_consents (no POST)", async () => {
        const fetchMock = vi.fn<typeof fetch>(async (input, init) => {
            expect(init?.method ?? "GET").toBe("GET");
            if (String(input) === "/api/v1/account") {
                return Response.json({ id: "u1", missing_consents: [] }, { status: 200 });
            }
            return new Response(null, { status: 404 });
        });

        await expect(
            load({
                fetch: fetchMock,
                url: new URL("http://localhost/consent?docs=privacy,terms&next=%2Fsettings%2Faccount"),
            } as any),
        ).rejects.toMatchObject({ status: 302, location: "/settings/account" });

        expect(fetchMock).toHaveBeenCalledTimes(1);
        expect(fetchMock).toHaveBeenCalledWith("/api/v1/account");
    });

    it("normalizes next=/consent to / when redirecting already-accepted user", async () => {
        const fetchMock = vi.fn<typeof fetch>(async (input) => {
            if (String(input) === "/api/v1/account") {
                return Response.json({ id: "u1", missing_consents: [] }, { status: 200 });
            }
            return new Response(null, { status: 404 });
        });

        await expect(
            load({
                fetch: fetchMock,
                url: new URL("http://localhost/consent?next=%2Fconsent%3Fdocs%3Dprivacy"),
            } as any),
        ).rejects.toMatchObject({ status: 302, location: "/" });
    });

    it("shows only documents reported in account missing_consents and sanitizes looping next", async () => {
        const fetchMock = vi.fn<typeof fetch>(async (input) => {
            const url = String(input);
            if (url === "/api/v1/account") {
                return Response.json({ id: "u1", missing_consents: ["terms"] }, { status: 200 });
            }
            if (url.endsWith("/privacy")) {
                return Response.json({ version: "0.2" }, { status: 200 });
            }
            if (url.endsWith("/terms")) {
                return Response.json({ version: "0.3" }, { status: 200 });
            }
            return new Response(null, { status: 404 });
        });

        const result = (await load({
            fetch: fetchMock,
            url: new URL("http://localhost/consent?docs=privacy,terms&next=%2Fconsent"),
        } as any)) as any;

        expect(result.requiredDocs).toEqual(["terms"]);
        expect(result.next).toBe("/");
        expect(result.legalVersions).toEqual({
            terms: "0.3",
        });
        const fetchedUrls = fetchMock.mock.calls.map(([input]) => String(input));
        expect(fetchedUrls).toEqual(["/api/v1/account", "/api/v1/legal/terms"]);
    });

    it("falls back to docs and safe next query params when /api/v1/account is unavailable", async () => {
        const fetchMock = vi.fn<typeof fetch>(async (input) => {
            const url = String(input);
            if (url.endsWith("/privacy")) {
                return Response.json({ version: "0.2" }, { status: 200 });
            }
            if (url.endsWith("/terms")) {
                return Response.json({ version: "0.3" }, { status: 200 });
            }
            return new Response(null, { status: 404 });
        });

        const result = (await load({
            fetch: fetchMock,
            url: new URL("http://localhost/consent?docs=privacy&next=%2Fsettings%2Faccount"),
        } as any)) as any;

        expect(result.requiredDocs).toEqual(["privacy"]);
        expect(result.next).toBe("/settings/account");
        expect(result.legalVersions).toEqual({
            privacy: "0.2",
        });
        const fetchedUrls = fetchMock.mock.calls.map(([input]) => String(input));
        expect(fetchedUrls).toEqual(["/api/v1/account", "/api/v1/legal/privacy"]);
    });

    it("defaults to both privacy and terms and root next when params are missing or unsafe", async () => {
        const fetchMock = vi.fn<typeof fetch>(async () => new Response(null, { status: 500 }));

        const result = (await load({
            fetch: fetchMock,
            url: new URL("http://localhost/consent?next=https://evil.example"),
        } as any)) as any;

        expect(result.requiredDocs).toEqual(["privacy", "terms"]);
        expect(result.next).toBe("/");
        expect(result.legalVersions).toEqual({
            privacy: "0.1-draft",
            terms: "0.1-draft",
        });
    });
});
