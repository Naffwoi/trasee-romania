<script lang="ts">
    import Button from "#lib/components/base/button.svelte";
    import ConsentCheckbox from "#lib/components/legal/consent_checkbox.svelte";
    import LogoTextTwoLineDark from "#lib/components/logo/logo_text_two_line_dark.svelte";
    import LogoTextTwoLineLight from "#lib/components/logo/logo_text_two_line_light.svelte";
    import { theme } from "#lib/stores/theme_store.ts";
    import { show_toast } from "#lib/stores/toast_store.svelte.ts";
    import { currentUser, logout } from "#lib/stores/user_store.ts";
    import { recordConsents, type LegalDocName } from "#lib/util/consent_util.ts";
    import { _ } from "svelte-i18n";
    import { submitConsentForm } from "./submit_helper.ts";

    let { data } = $props();

    let needsTerms = $derived(data.requiredDocs.includes("terms"));
    let needsPrivacy = $derived(data.requiredDocs.includes("privacy"));

    let acceptedTerms: boolean = $state(false);
    let acceptedPrivacy: boolean = $state(false);
    let saving: boolean = $state(false);
    let errorMessage: string = $state("");

    let canSubmit = $derived(
        (!needsTerms || acceptedTerms) && (!needsPrivacy || acceptedPrivacy),
    );

    async function handleSubmit(e: SubmitEvent) {
        e.preventDefault();
        if (saving) return;
        await submitConsentForm({
            getSaving: () => saving,
            setSaving: (value) => {
                saving = value;
            },
            canSubmit: () => canSubmit,
            onValidationError: () => {
                errorMessage = $_("register-consent-required");
            },
            clearError: () => {
                errorMessage = "";
            },
            requiredDocs: data.requiredDocs as LegalDocName[],
            legalVersions: data.legalVersions,
            next: data.next,
            recordConsentsFn: recordConsents,
            navigate: (url) => window.location.assign(url),
            onSaveError: () => {
                errorMessage = $_("consent-page-save-error");
                show_toast({
                    icon: "close",
                    type: "error",
                    text: $_("consent-page-save-error"),
                });
            },
        });
    }

    async function handleSignOut() {
        await logout();
        currentUser.set(null);
        window.location.assign("/");
    }
</script>

<svelte:head>
    <title>{$_("consent-page-title")} | hiiko</title>
</svelte:head>

<main class="flex justify-center">
    <form
        class="login-panel max-w-md border border-input-border rounded-xl p-8 flex flex-col justify-center items-center gap-6 w-[28rem] mt-8"
        onsubmit={handleSubmit}
    >
        {#if $theme == "light"}
            <LogoTextTwoLineDark></LogoTextTwoLineDark>
        {:else}
            <LogoTextTwoLineLight></LogoTextTwoLineLight>
        {/if}

        <div class="text-center space-y-2">
            <h1 class="text-xl font-semibold">{$_("consent-page-title")}</h1>
            <p class="text-sm text-gray-500">
                {$_("consent-page-description")}
            </p>
        </div>

        <div class="space-y-4 w-80 text-sm">
            {#if needsTerms}
                <ConsentCheckbox
                    id="consent-terms"
                    bind:checked={acceptedTerms}
                    prefix={$_("register-agree-terms-prefix")}
                    href="/terms"
                    linkLabel={$_("terms-and-conditions")}
                    onchange={() => {
                        if (canSubmit) errorMessage = "";
                    }}
                />
            {/if}

            {#if needsPrivacy}
                <ConsentCheckbox
                    id="consent-privacy"
                    bind:checked={acceptedPrivacy}
                    prefix={$_("register-read-privacy-prefix")}
                    href="/privacy"
                    linkLabel={$_("privacy-policy")}
                    onchange={() => {
                        if (canSubmit) errorMessage = "";
                    }}
                />
            {/if}

            {#if errorMessage}
                <p class="text-xs text-red-400">{errorMessage}</p>
            {/if}

            <Button
                id="accept-consents"
                primary={true}
                extraClasses={"min-w-full"}
                type="submit"
                disabled={!canSubmit}
                loading={saving}
            >
                {$_("consent-page-accept")}
            </Button>

            <button
                type="button"
                class="btn-secondary min-w-full"
                onclick={handleSignOut}
            >
                {$_("consent-page-sign-out")}
            </button>
        </div>
    </form>
</main>
