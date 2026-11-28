import { readFileSync } from "node:fs";
import { resolve } from "node:path";
import { describe, expect, it } from "vitest";
import en from "./locales/en.json";
import ro from "./locales/ro.json";

const WEB_SRC = resolve(import.meta.dirname, "../..");

const REQUIRED_KEYS = [
    // Legal / Footer
    "footer-legal",
    "footer-contact",
    "privacy-policy",
    "terms-and-conditions",
    "terms-short",
    "legal-draft-placeholder",
    "legal-back-home",

    // Register
    "register-consent-required",
    "register-consent-failed",
    "register-agree-terms-prefix",
    "register-read-privacy-prefix",

    // Consent page
    "consent-page-title",
    "consent-page-description",
    "consent-page-accept",
    "consent-page-sign-out",
    "consent-page-save-error",

    // Settings / Account
    "account-profile-title",
    "account-profile-load-error",
    "account-profile-save-error",
    "account-phone",
    "account-city",
    "account-language-not-set",
    "account-experience-level",
    "account-experience-none",
    "account-experience-beginner",
    "account-experience-intermediate",
    "account-experience-advanced",
    "account-emergency-title",
    "account-emergency-load-error",
    "account-emergency-name",
    "account-emergency-phone",
    "account-emergency-relation",
    "account-emergency-consent-label",
    "account-emergency-consent-note",
    "account-emergency-consent-saved",
    "account-emergency-consent-error",
    "account-emergency-medical-notes",
    "account-emergency-medical-notes-hint",
    "account-emergency-required",
    "account-emergency-consent-required",
    "account-emergency-save-error",
    "account-export-title",
    "account-export-description",
    "account-export-button",
    "account-export-error",
    "account-delete-warning",
    "account-delete-password-required",
    "account-delete-wrong-password",
    "account-delete-reauth-required",
    "account-delete-sign-in-again",
    "account-delete-rate-limited",
    "account-delete-failed",
    "account-delete-network-error",
    "error-updating-email",
] as const;

describe("account / legal / consent i18n and UI wiring", () => {
    it("defines every required key in both en.json and ro.json", () => {
        const enMap = en as Record<string, unknown>;
        const roMap = ro as Record<string, unknown>;

        for (const key of REQUIRED_KEYS) {
            expect(enMap[key], `en.json missing ${key}`).toBeTruthy();
            expect(roMap[key], `ro.json missing ${key}`).toBeTruthy();
        }
    });

    it("has exact required Romanian reauth_required message and sign-in-again button label", () => {
        expect((ro as Record<string, unknown>)["account-delete-reauth-required"]).toBe(
            "Pentru siguranță, intră din nou în cont și apoi șterge contul.",
        );
        expect((ro as Record<string, unknown>)["account-delete-sign-in-again"]).toBe(
            "Intră din nou",
        );
    });

    it.each([
        "routes/register/+page.svelte",
        "routes/settings/account/+page.svelte",
        "lib/components/footer.svelte",
        "lib/components/legal/legal_document_page.svelte",
        "lib/components/legal/consent_checkbox.svelte",
        "routes/privacy/+page.svelte",
        "routes/terms/+page.svelte",
        "routes/consent/+page.svelte",
    ])("has no isRo ternaries in %s", (relPath) => {
        const src = readFileSync(resolve(WEB_SRC, relPath), "utf8");
        expect(src).not.toMatch(/\bisRo\b/);
    });

    it("register page uses recordConsents helper without Authorization header", () => {
        const src = readFileSync(resolve(WEB_SRC, "routes/register/+page.svelte"), "utf8");
        expect(src).toContain("recordConsents");
        expect(src).not.toContain("Authorization");
        expect(src).not.toContain("getPb");
    });

    it("legal pages show draft banner only when body is the placeholder", () => {
        const sharedSrc = readFileSync(
            resolve(WEB_SRC, "lib/components/legal/legal_document_page.svelte"),
            "utf8",
        );
        expect(sharedSrc).toContain("isLegalPlaceholder");
        expect(sharedSrc).toContain("{:else}");
        expect(sharedSrc).not.toContain('endsWith("-draft")');

        for (const relPath of ["routes/privacy/+page.svelte", "routes/terms/+page.svelte"]) {
            const src = readFileSync(resolve(WEB_SRC, relPath), "utf8");
            expect(src).toContain("LegalDocumentPage");
        }
    });

    it("login and oauth redirect pages wire buildPostLoginRedirect for X-Consent-Required", () => {
        const loginSrc = readFileSync(resolve(WEB_SRC, "routes/login/+page.svelte"), "utf8");
        const oauthSrc = readFileSync(
            resolve(WEB_SRC, "routes/login/redirect/+page.svelte"),
            "utf8",
        );
        expect(loginSrc).toContain("buildPostLoginRedirect");
        expect(oauthSrc).toContain("buildPostLoginRedirect");
    });

    it("settings/account page has no hardcoded email error toast or hardcoded 0.1-draft consent version", () => {
        const src = readFileSync(
            resolve(WEB_SRC, "routes/settings/account/+page.svelte"),
            "utf8",
        );
        expect(src).not.toContain('"Error updating email"');
        expect(src).toContain('$_("error-updating-email")');
        expect(src).not.toContain('"0.1-draft"');
        expect(src).toContain("recordEmergencyDataConsent");
        expect(src).toContain("reauthenticateForDelete");
        expect(src).toContain('$_("account-delete-sign-in-again")');
    });

    it("legal page loaders have no hardcoded fallback titles and pages fall back to i18n keys", () => {
        const privacyLoader = readFileSync(resolve(WEB_SRC, "routes/privacy/+page.ts"), "utf8");
        const termsLoader = readFileSync(resolve(WEB_SRC, "routes/terms/+page.ts"), "utf8");
        expect(privacyLoader).not.toContain("Politica de confidențialitate");
        expect(privacyLoader).not.toContain("Privacy policy");
        expect(termsLoader).not.toContain("Termeni și condiții");
        expect(termsLoader).not.toContain("Terms and conditions");

        const privacyPage = readFileSync(resolve(WEB_SRC, "routes/privacy/+page.svelte"), "utf8");
        const termsPage = readFileSync(resolve(WEB_SRC, "routes/terms/+page.svelte"), "utf8");
        expect(privacyPage).toContain('$_("privacy-policy")');
        expect(termsPage).toContain('$_("terms-and-conditions")');
    });
});
