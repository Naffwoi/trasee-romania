import { describe, expect, it, vi } from "vitest";
import { submitConsentForm } from "./submit_helper";

describe("consent submitConsentForm double-submit guard", () => {
    it("ignores a second submit while the first save is in flight and keeps saving=true after success", async () => {
        let saving = false;
        let resolveSave!: () => void;
        const recordConsentsFn = vi.fn(
            () =>
                new Promise<void>((resolve) => {
                    resolveSave = resolve;
                }),
        );
        const navigate = vi.fn();
        const onValidationError = vi.fn();
        const clearError = vi.fn();
        const onSaveError = vi.fn();

        const deps = {
            getSaving: () => saving,
            setSaving: (v: boolean) => {
                saving = v;
            },
            canSubmit: () => true,
            onValidationError,
            clearError,
            requiredDocs: ["privacy", "terms"] as Array<"privacy" | "terms">,
            legalVersions: { privacy: "1.0", terms: "1.1" },
            next: "/settings/account",
            recordConsentsFn,
            navigate,
            onSaveError,
        };

        const first = submitConsentForm(deps);
        expect(saving).toBe(true);

        // Concurrent double-submit while first request is still pending
        const second = await submitConsentForm(deps);
        expect(second).toBe(false);
        expect(recordConsentsFn).toHaveBeenCalledTimes(1);

        resolveSave();
        const firstResult = await first;
        expect(firstResult).toBe(true);
        expect(navigate).toHaveBeenCalledTimes(1);
        expect(navigate).toHaveBeenCalledWith("/settings/account");

        // saving stays true after success (navigation follows)
        expect(saving).toBe(true);

        // Another submit after success while navigation is pending is also ignored
        const third = await submitConsentForm(deps);
        expect(third).toBe(false);
        expect(recordConsentsFn).toHaveBeenCalledTimes(1);
        expect(navigate).toHaveBeenCalledTimes(1);
        expect(onSaveError).not.toHaveBeenCalled();
    });

    it("resets saving=false on error so the user can retry", async () => {
        let saving = false;
        const recordConsentsFn = vi
            .fn<() => Promise<void>>()
            .mockRejectedValueOnce(new Error("network"))
            .mockResolvedValueOnce(undefined);
        const navigate = vi.fn();
        const onSaveError = vi.fn();

        const deps = {
            getSaving: () => saving,
            setSaving: (v: boolean) => {
                saving = v;
            },
            canSubmit: () => true,
            onValidationError: vi.fn(),
            clearError: vi.fn(),
            requiredDocs: ["terms"] as Array<"privacy" | "terms">,
            legalVersions: { terms: "1.0" },
            next: "/",
            recordConsentsFn,
            navigate,
            onSaveError,
        };

        const failed = await submitConsentForm(deps);
        expect(failed).toBe(false);
        expect(onSaveError).toHaveBeenCalledTimes(1);
        expect(saving).toBe(false);
        expect(navigate).not.toHaveBeenCalled();

        // Retry succeeds now that saving was reset
        const retried = await submitConsentForm(deps);
        expect(retried).toBe(true);
        expect(recordConsentsFn).toHaveBeenCalledTimes(2);
        expect(navigate).toHaveBeenCalledWith("/");
        expect(saving).toBe(true);
    });

    it("reports validation error and does not enter saving state when checkboxes are unchecked", async () => {
        let saving = false;
        const recordConsentsFn = vi.fn(async () => {});
        const onValidationError = vi.fn();

        const ok = await submitConsentForm({
            getSaving: () => saving,
            setSaving: (v: boolean) => {
                saving = v;
            },
            canSubmit: () => false,
            onValidationError,
            clearError: vi.fn(),
            requiredDocs: ["privacy"],
            next: "/",
            recordConsentsFn,
            navigate: vi.fn(),
            onSaveError: vi.fn(),
        });

        expect(ok).toBe(false);
        expect(onValidationError).toHaveBeenCalledTimes(1);
        expect(saving).toBe(false);
        expect(recordConsentsFn).not.toHaveBeenCalled();
    });
});
