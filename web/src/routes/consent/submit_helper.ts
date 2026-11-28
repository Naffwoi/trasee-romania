import type { LegalDocName } from "#lib/util/consent_util.ts";

export interface ConsentSubmitDeps {
    getSaving: () => boolean;
    setSaving: (value: boolean) => void;
    canSubmit: () => boolean;
    onValidationError: () => void;
    clearError: () => void;
    requiredDocs: LegalDocName[];
    legalVersions?: Partial<Record<LegalDocName, string>>;
    next?: string | null;
    recordConsentsFn: (docs: Array<{ document: LegalDocName; version?: string }>) => Promise<void>;
    navigate: (url: string) => void;
    onSaveError: () => void;
}

export async function submitConsentForm(deps: ConsentSubmitDeps): Promise<boolean> {
    if (deps.getSaving()) {
        return false;
    }
    if (!deps.canSubmit()) {
        deps.onValidationError();
        return false;
    }
    deps.clearError();
    deps.setSaving(true);
    try {
        const docsToPost = deps.requiredDocs.map((doc) => ({
            document: doc,
            version: deps.legalVersions?.[doc],
        }));
        await deps.recordConsentsFn(docsToPost);
        deps.navigate(deps.next || "/");
        return true;
    } catch {
        deps.onSaveError();
        deps.setSaving(false);
        return false;
    }
}
