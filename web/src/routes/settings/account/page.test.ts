import { render } from "svelte/server";
import { addMessages, init, locale } from "svelte-i18n";
import { beforeAll, describe, expect, it, vi } from "vitest";
import en from "#lib/i18n/locales/en.json";
import ro from "#lib/i18n/locales/ro.json";

vi.mock("$app/env", () => ({ browser: false }));
vi.mock("$app/env/public", () => ({ PUBLIC_POCKETBASE_URL: "http://127.0.0.1:8090" }));
vi.mock("$app/navigation", () => ({ refreshAll: vi.fn() }));
vi.mock("#lib/stores/api_token_store.ts", () => ({
    api_tokens_index: vi.fn(async () => ({ items: [], totalItems: 0 })),
    api_tokens_create: vi.fn(),
    api_tokens_delete: vi.fn(),
}));

import { currentUser } from "#lib/stores/user_store.ts";
import Page from "./+page.svelte";
import { load } from "./+page";
import {
    revokeConnectedDevice,
    revokeOtherConnectedDevices,
} from "./account_settings_helpers";

beforeAll(() => {
    addMessages("en", en);
    addMessages("ro", ro);
    init({ fallbackLocale: "en", initialLocale: "ro" });
});

describe("settings/account +page.ts safe load", () => {
    it("treats 404 on emergency contact as empty without setting error", async () => {
        const fetchMock = vi.fn<typeof fetch>(async (input) => {
            const url = String(input);
            if (url === "/api/v1/account") {
                return Response.json(
                    {
                        id: "u1",
                        email: "u@example.ro",
                        verified: true,
                        display_name: "Ion",
                        phone: "",
                        city: "Brașov",
                        language: "en",
                        experience_level: "",
                        avatar_url: "",
                        created: "2026-11-19T00:00:00Z",
                    },
                    { status: 200 },
                );
            }
            if (url === "/api/v1/account/emergency") {
                return Response.json({ message: "not found" }, { status: 404 });
            }
            if (url === "/api/v1/account/consents") {
                return Response.json([], { status: 200 });
            }
            return new Response(null, { status: 404 });
        });

        const result = (await load({ fetch: fetchMock } as any)) as any;

        expect(result.account?.display_name).toBe("Ion");
        expect(result.accountError).toBe(false);
        expect(result.emergency).toBeNull();
        expect(result.emergencyError).toBe(false);
        expect(result.consentsError).toBe(false);
        expect(result.consents).toEqual([]);
    });

    it("marks accountError true when /api/v1/account returns 500", async () => {
        const fetchMock = vi.fn<typeof fetch>(async (input) => {
            const url = String(input);
            if (url === "/api/v1/account") {
                return Response.json({ message: "boom" }, { status: 500 });
            }
            if (url === "/api/v1/account/emergency") {
                return new Response(null, { status: 404 });
            }
            if (url === "/api/v1/account/consents") {
                return Response.json([], { status: 200 });
            }
            return new Response(null, { status: 404 });
        });

        const result = (await load({ fetch: fetchMock } as any)) as any;

        expect(result.account).toBeNull();
        expect(result.accountError).toBe(true);
        expect(result.emergencyError).toBe(false);
    });

    it("marks emergencyError true on non-404 status (503) or network failure", async () => {
        const fetchMock = vi.fn<typeof fetch>(async (input) => {
            const url = String(input);
            if (url === "/api/v1/account") {
                return Response.json({ id: "u1" }, { status: 200 });
            }
            if (url === "/api/v1/account/emergency") {
                return Response.json({ message: "unavailable" }, { status: 503 });
            }
            if (url === "/api/v1/account/consents") {
                throw new Error("network down");
            }
            return new Response(null, { status: 404 });
        });

        const result = (await load({ fetch: fetchMock } as any)) as any;

        expect(result.accountError).toBe(false);
        expect(result.emergency).toBeNull();
        expect(result.emergencyError).toBe(true);
        expect(result.consentsError).toBe(true);
    });

    it("marks emergencyError true when consents fails with 500 even if emergency succeeded", async () => {
        const fetchMock = vi.fn<typeof fetch>(async (input) => {
            const url = String(input);
            if (url === "/api/v1/account") {
                return Response.json({ id: "u1" }, { status: 200 });
            }
            if (url === "/api/v1/account/emergency") {
                return Response.json(
                    { name: "Ana", phone: "0700", relation: "Sora", medical_notes: "Alergii" },
                    { status: 200 },
                );
            }
            if (url === "/api/v1/account/consents") {
                return Response.json({ message: "db error" }, { status: 500 });
            }
            return new Response(null, { status: 404 });
        });

        const result = (await load({ fetch: fetchMock } as any)) as any;

        expect(result.consentsError).toBe(true);
        expect(result.emergencyError).toBe(true);
    });

    it("loads connected devices from /api/v1/account/devices and handles errors independently", async () => {
        const devices = [
            {
                id: "dev-1",
                name: "iPhone 16 Pro",
                platform: "ios",
                created: "2026-11-18T10:00:00Z",
                last_used_at: "2026-11-19T15:30:00Z",
                current: true,
            },
            {
                id: "dev-2",
                name: "Pixel 9",
                platform: "android",
                created: "2026-11-10T08:00:00Z",
                last_used_at: "2026-11-17T09:15:00Z",
                current: false,
            },
        ];
        const fetchMock = vi.fn<typeof fetch>(async (input) => {
            const url = String(input);
            if (url === "/api/v1/account") {
                return Response.json({ id: "u1" }, { status: 200 });
            }
            if (url === "/api/v1/account/consents") {
                return Response.json([], { status: 200 });
            }
            if (url === "/api/v1/account/devices") {
                return Response.json(devices, { status: 200 });
            }
            return new Response(null, { status: 404 });
        });

        const result = (await load({ fetch: fetchMock } as any)) as any;

        expect(result.devices).toEqual(devices);
        expect(result.devicesError).toBe(false);
    });
});

describe("settings/account connected devices UI & helpers", () => {
    it("renders Dispozitive conectate with name, platform, last used, current badge, icon-only revoke button, and revoke-others", () => {
        locale.set("ro");
        currentUser.set({ id: "u1", email: "ion@example.ro", name: "Ion" } as any);

        const { body } = render(Page, {
            props: {
                data: {
                    apiTokens: { items: [], totalItems: 0, page: 1, perPage: 30, totalPages: 0 },
                    account: {
                        id: "u1",
                        email: "ion@example.ro",
                        verified: true,
                        display_name: "Ion",
                        phone: "",
                        city: "",
                        language: "ro",
                        experience_level: "",
                        avatar_url: "",
                        created: "2026-11-19T00:00:00Z",
                    },
                    accountError: false,
                    emergency: null,
                    emergencyError: false,
                    consents: [],
                    consentsError: false,
                    devicesError: false,
                    devices: [
                        {
                            id: "dev-1",
                            name: "iPhone 16 Pro",
                            platform: "ios",
                            created: "2026-11-18T10:00:00Z",
                            last_used_at: "2026-11-19T15:30:00Z",
                            current: true,
                        },
                        {
                            id: "dev-2",
                            name: "Pixel 9",
                            platform: "android",
                            created: "2026-11-10T08:00:00Z",
                            last_used_at: "2026-11-17T09:15:00Z",
                            current: false,
                        },
                    ],
                } as any,
            },
        });

        expect(body).toContain("Dispozitive conectate");
        expect(body).toContain("iPhone 16 Pro");
        expect(body).toContain("iOS");
        expect(body).toContain("Pixel 9");
        expect(body).toContain("Android");
        expect(body).toContain("Folosit ultima dată");
        expect(body).toContain("Acest dispozitiv");
        expect(body).toContain('aria-label="Deconectează"');
        expect(body).toContain("Deconectează celelalte dispozitive");
    });

    it("calls DELETE /api/v1/account/devices/:id and POST /api/v1/account/devices/revoke-others", async () => {
        const fetchMock = vi.fn<typeof fetch>(async () => new Response(null, { status: 204 }));

        const delRes = await revokeConnectedDevice("dev-2", fetchMock);
        expect(delRes.status).toBe(204);
        expect(fetchMock).toHaveBeenNthCalledWith(1, "/api/v1/account/devices/dev-2", {
            method: "DELETE",
        });

        const othersRes = await revokeOtherConnectedDevices(fetchMock);
        expect(othersRes.status).toBe(204);
        expect(fetchMock).toHaveBeenNthCalledWith(2, "/api/v1/account/devices/revoke-others", {
            method: "POST",
        });
    });
});
