import { describe, expect, it, vi } from "vitest";
import {
    REAUTH_DELETE_LOGIN_URL,
    buildEmergencyPayload,
    buildProfilePatchPayload,
    initialAccountLanguage,
    isDeleteReauthRequired,
    reauthenticateForDelete,
    recordEmergencyDataConsent,
    resolveDeleteAccountErrorKey,
} from "./account_settings_helpers";

describe("account_settings_helpers", () => {
    describe("initialAccountLanguage & buildProfilePatchPayload", () => {
        it("starts language from stored value and does not default to ro when unset", () => {
            expect(initialAccountLanguage(null)).toBe("");
            expect(initialAccountLanguage({ language: "" })).toBe("");
            expect(initialAccountLanguage({ language: "en" })).toBe("en");
            expect(initialAccountLanguage({ language: "ro" })).toBe("ro");
        });

        it("omits language on first save when stored language is empty", () => {
            const payload = buildProfilePatchPayload({
                displayName: "  Ion Popescu  ",
                phone: " 0712345678 ",
                city: " Brașov ",
                language: "",
                experienceLevel: "intermediate",
            });

            expect(payload).toEqual({
                display_name: "Ion Popescu",
                phone: "0712345678",
                city: "Brașov",
                experience_level: "intermediate",
            });
            expect("language" in payload).toBe(false);
        });

        it("sends empty string for experience_level when 'Not specified' is chosen", () => {
            const payload = buildProfilePatchPayload({
                displayName: "Ion",
                phone: "",
                city: "",
                language: "en",
                experienceLevel: "",
            });

            expect(payload).toEqual({
                display_name: "Ion",
                phone: "",
                city: "",
                language: "en",
                experience_level: "",
            });
        });
    });

    describe("buildEmergencyPayload", () => {
        it("always sends medical_notes when emergency_data consent is present, even if cleared or checkbox unticked", () => {
            const withNotes = buildEmergencyPayload({
                name: " Ana ",
                phone: " 0700111222 ",
                relation: " Sora ",
                medicalNotes: " Astm ",
                hasEmergencyConsent: true,
            });
            expect(withNotes).toEqual({
                name: "Ana",
                phone: "0700111222",
                relation: "Sora",
                medical_notes: "Astm",
            });

            const cleared = buildEmergencyPayload({
                name: "Ana",
                phone: "0700111222",
                relation: "Sora",
                medicalNotes: "   ",
                hasEmergencyConsent: true,
            });
            expect(cleared).toEqual({
                name: "Ana",
                phone: "0700111222",
                relation: "Sora",
                medical_notes: "",
            });
        });

        it("omits medical_notes when emergency_data consent is not present", () => {
            const payload = buildEmergencyPayload({
                name: "Ana",
                phone: "0700111222",
                relation: "Sora",
                medicalNotes: "Should not be sent",
                hasEmergencyConsent: false,
            });
            expect(payload).toEqual({
                name: "Ana",
                phone: "0700111222",
                relation: "Sora",
            });
            expect("medical_notes" in payload).toBe(false);
        });
    });

    describe("resolveDeleteAccountErrorKey", () => {
        it("returns reauth_required key for 403 { error: 'reauth_required' }", () => {
            expect(
                resolveDeleteAccountErrorKey(403, { error: "reauth_required" }, false),
            ).toBe("account-delete-reauth-required");
            expect(
                resolveDeleteAccountErrorKey(403, { error: "reauth_required" }, true),
            ).toBe("account-delete-reauth-required");
        });

        it("returns password-required vs wrong-password keys for 400 invalid_password and backwards-compatible 403", () => {
            expect(
                resolveDeleteAccountErrorKey(400, { error: "invalid_password" }, true),
            ).toBe("account-delete-wrong-password");
            expect(
                resolveDeleteAccountErrorKey(400, { error: "invalid_password" }, false),
            ).toBe("account-delete-password-required");
            expect(
                resolveDeleteAccountErrorKey(400, { error: "something_else" }, true),
            ).toBe("account-delete-failed");
            expect(
                resolveDeleteAccountErrorKey(403, { message: "Invalid password" }, false),
            ).toBe("account-delete-password-required");
            expect(
                resolveDeleteAccountErrorKey(403, { message: "Invalid password" }, true),
            ).toBe("account-delete-wrong-password");
        });

        it("detects reauth_required strictly on 403 { error: 'reauth_required' }", () => {
            expect(isDeleteReauthRequired(403, { error: "reauth_required" })).toBe(true);
            expect(isDeleteReauthRequired(400, { error: "invalid_password" })).toBe(false);
            expect(isDeleteReauthRequired(403, { message: "Invalid password" })).toBe(false);
            expect(isDeleteReauthRequired(500, null)).toBe(false);
        });

        it("logs out, clears user, and redirects to /login?r=/settings/account on reauth", async () => {
            const calls: string[] = [];
            await reauthenticateForDelete({
                logout: async () => {
                    calls.push("logout");
                },
                clearUser: () => {
                    calls.push("clearUser");
                },
                navigate: (url) => {
                    calls.push(`navigate:${url}`);
                },
            });

            expect(REAUTH_DELETE_LOGIN_URL).toBe("/login?r=/settings/account");
            expect(calls).toEqual([
                "logout",
                "clearUser",
                "navigate:/login?r=/settings/account",
            ]);
        });

        it("still clears user and redirects to login when logout throws during reauth", async () => {
            const clearUser = vi.fn();
            const navigate = vi.fn();
            await reauthenticateForDelete({
                logout: async () => {
                    throw new Error("expired");
                },
                clearUser,
                navigate,
            });

            expect(clearUser).toHaveBeenCalledOnce();
            expect(navigate).toHaveBeenCalledWith("/login?r=/settings/account");
        });

        it("returns rate-limited and generic error keys for 429 and other errors", () => {
            expect(resolveDeleteAccountErrorKey(429, null, true)).toBe(
                "account-delete-rate-limited",
            );
            expect(resolveDeleteAccountErrorKey(500, null, true)).toBe(
                "account-delete-failed",
            );
        });
    });

    describe("recordEmergencyDataConsent", () => {
        it("fetches /api/v1/legal/privacy and posts that version instead of 0.1-draft", async () => {
            const fetchMock = vi
                .fn<typeof fetch>()
                .mockResolvedValueOnce(
                    Response.json({ document: "privacy", version: "2.3" }, { status: 200 }),
                )
                .mockResolvedValueOnce(
                    Response.json(
                        { document: "emergency_data", version: "2.3" },
                        { status: 201 },
                    ),
                );

            const res = await recordEmergencyDataConsent(fetchMock);

            expect(res.status).toBe(201);
            expect(fetchMock).toHaveBeenCalledTimes(2);
            expect(fetchMock.mock.calls[0][0]).toBe("/api/v1/legal/privacy");
            const [postUrl, postInit] = fetchMock.mock.calls[1];
            expect(postUrl).toBe("/api/v1/account/consents");
            expect(postInit?.method).toBe("POST");
            expect(new Headers(postInit?.headers).get("Authorization")).toBeNull();
            expect(JSON.parse(String(postInit?.body))).toEqual({
                document: "emergency_data",
                version: "2.3",
            });
        });

        it("retries once with fresh privacy version on 409 version_mismatch", async () => {
            const fetchMock = vi
                .fn<typeof fetch>()
                .mockResolvedValueOnce(
                    Response.json({ document: "privacy", version: "2.3" }, { status: 200 }),
                )
                .mockResolvedValueOnce(
                    Response.json(
                        { error: "version_mismatch", expected_version: "2.4" },
                        { status: 409 },
                    ),
                )
                .mockResolvedValueOnce(
                    Response.json({ document: "privacy", version: "2.4" }, { status: 200 }),
                )
                .mockResolvedValueOnce(
                    Response.json(
                        { document: "emergency_data", version: "2.4" },
                        { status: 201 },
                    ),
                );

            const res = await recordEmergencyDataConsent(fetchMock);

            expect(res.status).toBe(201);
            expect(fetchMock).toHaveBeenCalledTimes(4);
            expect(JSON.parse(String(fetchMock.mock.calls[3][1]?.body))).toEqual({
                document: "emergency_data",
                version: "2.4",
            });
        });
    });
});
