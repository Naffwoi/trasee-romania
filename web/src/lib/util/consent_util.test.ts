import { describe, expect, it, vi } from "vitest";
import {
    DEFAULT_LEGAL_VERSION,
    LEGAL_PLACEHOLDER_TEXT,
    buildLoginRedirectUrl,
    buildPostLoginRedirect,
    fetchLegalVersion,
    isLegalPlaceholder,
    parseConsentRequiredHeader,
    postConsentWithRetry,
    recordConsents,
    sanitizeNextPath,
} from "./consent_util";

describe("consent_util", () => {
    describe("postConsentWithRetry / recordConsents", () => {
        it("posts consents using plain same-origin fetch with NO Authorization header", async () => {
            const fetchMock = vi.fn<typeof fetch>(async () =>
                Response.json(
                    { document: "terms", version: "0.1-draft", accepted_at: "2026-11-19T12:00:00Z" },
                    { status: 201 },
                ),
            );

            await recordConsents(
                [
                    { document: "terms", version: "0.1-draft" },
                    { document: "privacy", version: "0.1-draft" },
                ],
                fetchMock,
            );

            expect(fetchMock).toHaveBeenCalledTimes(2);
            for (const [url, init] of fetchMock.mock.calls) {
                expect(url).toBe("/api/v1/account/consents");
                expect(init?.method).toBe("POST");
                const headers = new Headers(init?.headers);
                expect(headers.get("Authorization")).toBeNull();
                expect(headers.get("Content-Type")).toBe("application/json");
            }
        });

        it("retries once with the server's expected_version without re-reading the legal doc", async () => {
            const fetchMock = vi
                .fn<typeof fetch>()
                .mockResolvedValueOnce(
                    Response.json(
                        { error: "version_mismatch", expected_version: "0.2" },
                        { status: 409 },
                    ),
                )
                .mockResolvedValueOnce(
                    Response.json(
                        { document: "privacy", version: "0.2", accepted_at: "2026-11-19T12:00:00Z" },
                        { status: 201 },
                    ),
                );

            const res = await postConsentWithRetry("privacy", "0.1-draft", fetchMock);

            expect(res.status).toBe(201);
            expect(fetchMock).toHaveBeenCalledTimes(2);
            for (const [url, init] of fetchMock.mock.calls) {
                expect(url).toBe("/api/v1/account/consents");
                expect(new Headers(init?.headers).get("Authorization")).toBeNull();
            }
            expect(JSON.parse(String(fetchMock.mock.calls[0][1]?.body))).toEqual({
                document: "privacy",
                version: "0.1-draft",
            });
            expect(JSON.parse(String(fetchMock.mock.calls[1][1]?.body))).toEqual({
                document: "privacy",
                version: "0.2",
            });
        });

        it("re-reads /api/v1/legal/{doc} with no-store only when the 409 carries no expected_version", async () => {
            const fetchMock = vi
                .fn<typeof fetch>()
                .mockResolvedValueOnce(
                    Response.json({ error: "version_mismatch" }, { status: 409 }),
                )
                .mockResolvedValueOnce(
                    Response.json({ document: "privacy", version: "0.2" }, { status: 200 }),
                )
                .mockResolvedValueOnce(Response.json({ document: "privacy", version: "0.2" }, { status: 201 }));

            const res = await postConsentWithRetry("privacy", "0.1-draft", fetchMock);

            expect(res.status).toBe(201);
            expect(fetchMock).toHaveBeenCalledTimes(3);
            const [legalUrl, legalInit] = fetchMock.mock.calls[1];
            expect(legalUrl).toBe("/api/v1/legal/privacy");
            expect(legalInit?.cache).toBe("no-store");
            expect(JSON.parse(String(fetchMock.mock.calls[2][1]?.body))).toEqual({
                document: "privacy",
                version: "0.2",
            });
        });

        it("retries at most once on repeated 409 version_mismatch and recordConsents throws", async () => {
            const fetchMock = vi
                .fn<typeof fetch>()
                .mockResolvedValueOnce(
                    Response.json(
                        { error: "version_mismatch", expected_version: "0.2" },
                        { status: 409 },
                    ),
                )
                .mockResolvedValueOnce(
                    Response.json(
                        { error: "version_mismatch", expected_version: "0.3" },
                        { status: 409 },
                    ),
                );

            await expect(
                recordConsents([{ document: "terms", version: "0.1-draft" }], fetchMock),
            ).rejects.toThrow("failed_to_record_consents");
            expect(fetchMock).toHaveBeenCalledTimes(2);
        });

        it("does not retry on non-version_mismatch 409", async () => {
            const fetchMock = vi
                .fn<typeof fetch>()
                .mockResolvedValueOnce(
                    Response.json({ error: "consent_required" }, { status: 409 }),
                );

            const res = await postConsentWithRetry("terms", "0.1-draft", fetchMock);
            expect(res.status).toBe(409);
            expect(fetchMock).toHaveBeenCalledTimes(1);
        });
    });

    describe("fetchLegalVersion", () => {
        it("returns version from /api/v1/legal/{doc}", async () => {
            const fetchMock = vi.fn<typeof fetch>(async () =>
                Response.json({ version: "1.0" }, { status: 200 }),
            );
            expect(await fetchLegalVersion(fetchMock, "privacy")).toBe("1.0");
        });

        it("falls back to DEFAULT_LEGAL_VERSION on network error", async () => {
            const fetchMock = vi.fn<typeof fetch>(async () => {
                throw new Error("offline");
            });
            expect(await fetchLegalVersion(fetchMock, "terms")).toBe(DEFAULT_LEGAL_VERSION);
        });
    });

    describe("parseConsentRequiredHeader & buildPostLoginRedirect", () => {
        it("parses valid comma-separated docs and ignores unknown values", () => {
            expect(parseConsentRequiredHeader("privacy,terms")).toEqual(["privacy", "terms"]);
            expect(parseConsentRequiredHeader(" terms , privacy , unknown , terms ")).toEqual([
                "terms",
                "privacy",
            ]);
            expect(parseConsentRequiredHeader(null)).toEqual([]);
            expect(parseConsentRequiredHeader("")).toEqual([]);
        });

        it("redirects to /consent with docs and safe next path when consent is required", () => {
            expect(buildPostLoginRedirect(["privacy", "terms"], "/settings/account")).toBe(
                "/consent?docs=privacy%2Cterms&next=%2Fsettings%2Faccount",
            );
            expect(buildPostLoginRedirect(["privacy"], "/")).toBe("/consent?docs=privacy");
            expect(buildPostLoginRedirect(["terms"], "https://evil.example/phish")).toBe(
                "/consent?docs=terms",
            );
            expect(buildPostLoginRedirect(["terms"], "/.//evil.com")).toBe(
                "/consent?docs=terms",
            );
        });

        it("redirects directly to safe next path when no consent is required", () => {
            expect(buildPostLoginRedirect([], "/trails")).toBe("/trails");
            expect(buildPostLoginRedirect([], null)).toBe("/");
            expect(buildPostLoginRedirect([], "//evil.example")).toBe("/");
            expect(buildPostLoginRedirect([], "/.//evil.com")).toBe("/");
            expect(sanitizeNextPath("javascript:alert(1)")).toBe("/");
        });
    });

    describe("sanitizeNextPath", () => {
        it.each([
            "/\\evil.com",
            "/%5Cevil.com",
            "/%5cevil.com",
            "/\t/evil.com",
            "/%09/evil.com",
            "/\n/evil.com",
            "/\r/evil.com",
            "/\u0000/evil.com",
            "/\u007f/evil.com",
            "/%00evil.com",
            "/%2Fevil.com",
            "//evil.com",
            "/.//evil.com",
            "/..//evil.com",
            "/a/..//evil.com",
            "/%2e//evil.com",
            "/%2e%2e//evil.com",
            "https://evil.com",
            "http://evil.com/path",
            "javascript:alert(1)",
            "/%E0%A4%A",
            "/consent",
            "/consent/",
            "/consent?docs=privacy",
            "/consent?docs=privacy&next=/settings",
            "/consent/step2",
            "/a/../consent",
            "/%63onsent",
        ])("rejects unsafe or looping path %j and falls back to /", (input) => {
            expect(sanitizeNextPath(input)).toBe("/");
        });

        it("caps next path input at 2048 characters", () => {
            const atLimit = "/" + "a".repeat(2047);
            const overLimit = "/" + "a".repeat(2048);
            expect(atLimit.length).toBe(2048);
            expect(overLimit.length).toBe(2049);
            expect(sanitizeNextPath(atLimit)).toBe(atLimit);
            expect(sanitizeNextPath(overLimit)).toBe("/");
        });

        it.each([
            ["/trail/abc?x=1", "/trail/abc?x=1"],
            ["/settings/account?tab=profile#top", "/settings/account?tab=profile#top"],
            ["/map?lat=45.5&lng=25.5", "/map?lat=45.5&lng=25.5"],
            ["/", "/"],
        ])("preserves safe same-origin path %j", (input, expected) => {
            expect(sanitizeNextPath(input)).toBe(expected);
        });
    });

    describe("buildLoginRedirectUrl", () => {
        it("URI-encodes pathname + search so query params are preserved through /login", () => {
            const target = new URL("https://trasee.skillfy.ro/settings/account?tab=delete&foo=a+b");
            const loginUrl = buildLoginRedirectUrl(target);
            expect(loginUrl).toBe(
                "/login?r=" + encodeURIComponent("/settings/account?tab=delete&foo=a+b"),
            );
            expect(new URL(loginUrl, "https://trasee.skillfy.ro").searchParams.get("r")).toBe(
                "/settings/account?tab=delete&foo=a+b",
            );
        });

        it("encodes pathname without query string and handles missing url", () => {
            expect(buildLoginRedirectUrl(new URL("https://trasee.skillfy.ro/settings/account"))).toBe(
                "/login?r=%2Fsettings%2Faccount",
            );
            expect(buildLoginRedirectUrl(undefined)).toBe("/login");
            expect(buildLoginRedirectUrl(null)).toBe("/login");
        });
    });

    describe("isLegalPlaceholder", () => {
        it("returns true for the placeholder text or empty body and false for real content", () => {
            expect(isLegalPlaceholder(LEGAL_PLACEHOLDER_TEXT)).toBe(true);
            expect(isLegalPlaceholder(`  ${LEGAL_PLACEHOLDER_TEXT}\n`)).toBe(true);
            expect(isLegalPlaceholder("")).toBe(true);
            expect(isLegalPlaceholder("# Privacy Policy\nReal text.")).toBe(false);
        });
    });
});
