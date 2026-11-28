import type { RequestEvent } from "@sveltejs/kit";
import { describe, expect, it, vi } from "vitest";
import { POST } from "./+server";

describe("POST /api/v1/auth/login X-Consent-Required forwarding", () => {
    it("forwards X-Consent-Required header when PocketBase sets it", async () => {
        const pb: Record<string, any> = {
            afterSend: undefined,
            collection: vi.fn(() => ({
                authWithPassword: vi.fn(async () => {
                    const fakeRes = new Response(null, {
                        status: 200,
                        headers: { "X-Consent-Required": "privacy,terms" },
                    });
                    const data = { token: "jwt", record: { id: "u1" } };
                    return pb.afterSend ? pb.afterSend(fakeRes, data) : data;
                }),
            })),
        };
        const event = {
            request: new Request("http://localhost/api/v1/auth/login", {
                method: "POST",
                headers: { "Content-Type": "application/json" },
                body: JSON.stringify({ email: "a@b.ro", password: "password123" }),
            }),
            locals: { pb },
        } as unknown as RequestEvent;

        const res = await POST(event);

        expect(res.status).toBe(200);
        expect(res.headers.get("X-Consent-Required")).toBe("privacy,terms");
    });

    it("omits X-Consent-Required when PocketBase does not set it", async () => {
        const pb: Record<string, any> = {
            afterSend: undefined,
            collection: vi.fn(() => ({
                authWithPassword: vi.fn(async () => {
                    const fakeRes = new Response(null, { status: 200 });
                    const data = { token: "jwt", record: { id: "u1" } };
                    return pb.afterSend ? pb.afterSend(fakeRes, data) : data;
                }),
            })),
        };
        const event = {
            request: new Request("http://localhost/api/v1/auth/login", {
                method: "POST",
                headers: { "Content-Type": "application/json" },
                body: JSON.stringify({ email: "a@b.ro", password: "password123" }),
            }),
            locals: { pb },
        } as unknown as RequestEvent;

        const res = await POST(event);

        expect(res.status).toBe(200);
        expect(res.headers.get("X-Consent-Required")).toBeNull();
    });
});
