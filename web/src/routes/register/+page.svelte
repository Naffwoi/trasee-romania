<script lang="ts">
    import AuthSplitShell from "#lib/components/auth/auth_split_shell.svelte";
    import TextField from "#lib/components/base/text_field.svelte";
    import ConsentCheckbox from "#lib/components/legal/consent_checkbox.svelte";
    import { resolveNavigatorLocale } from "#lib/i18n/locales.ts";
    import type { Language } from "#lib/models/settings.ts";
    import type { User } from "#lib/models/user.ts";
    import { settings_for_user, settings_update } from "#lib/stores/settings_store.ts";
    import { show_toast } from "#lib/stores/toast_store.svelte.ts";
    import { login, users_create } from "#lib/stores/user_store.ts";
    import { APIError } from "#lib/util/api_util.ts";
    import { recordConsents } from "#lib/util/consent_util.ts";
    import { validator } from "#lib/vendor/felte-validator-zod/index.ts";
    import { createForm } from "felte";
    import { _ } from "svelte-i18n";
    import { z } from "zod";

    let { data } = $props();

    let loading: boolean = $state(false);
    let acceptedTerms: boolean = $state(false);
    let acceptedPrivacy: boolean = $state(false);
    let consentError: string = $state("");

    let canSubmit = $derived(acceptedTerms && acceptedPrivacy);

    const { form, errors } = createForm<User>({
        initialValues: {
            id: "",
            username: "",
            email: "",
            password: "",
        },
        extend: validator({
            schema: z.object({
                username: z
                    .string()
                    .min(
                        3,
                        $_("must-be-at-least-n-characters-long", {
                            values: { n: 3 },
                        }),
                    )
                    .regex(/^[\w][\w\.]*$/, $_("invalid-username")),
                email: z
                    .string()
                    .min(1, "required")
                    .email("not-a-valid-email-address"),
                password: z
                    .string()
                    .min(
                        8,
                        $_("must-be-at-least-n-characters-long", {
                            values: { n: 8 },
                        }),
                    )
                    .max(
                        72,
                        $_("must-be-at-most-n-characters-long", {
                            values: { n: 72 },
                        }),
                    ),
            }),
        }),
        onSubmit: async (newUser) => {
            if (!acceptedTerms || !acceptedPrivacy) {
                consentError = $_("register-consent-required");
                return;
            }
            consentError = "";
            loading = true;
            let createdUser: User;
            try {
                createdUser = await users_create(newUser);
            } catch (e) {
                if (
                    e instanceof APIError &&
                    e.detail?.data?.email?.code === "validation_not_unique"
                ) {
                    $errors.email = [$_("email-not-unique")];
                } else if (
                    e instanceof APIError &&
                    e.detail?.data?.username?.code === "validation_not_unique"
                ) {
                    $errors.username = [$_("username-not-unique")];
                } else {
                    show_toast({
                        icon: "close",
                        type: "error",
                        text: $_("error-creating-user"),
                    });
                }

                loading = false;
                return;
            }
            try {
                await login(newUser);
            } catch {
                show_toast({
                    icon: "close",
                    type: "error",
                    text: $_("error-during-login"),
                });
                loading = false;
                return;
            }
            try {
                await recordConsents([
                    { document: "terms", version: data.legalVersions?.terms },
                    { document: "privacy", version: data.legalVersions?.privacy },
                ]);
            } catch {
                show_toast({
                    icon: "close",
                    type: "error",
                    text: $_("register-consent-failed"),
                });
            }
            try {
                const settings = await settings_for_user(createdUser.id);
                const language = resolveNavigatorLocale(
                    window.navigator.languages,
                    window.navigator.language,
                ) as Language;
                await settings_update({ id: settings.id, language });
            } catch {
                try {
                    sessionStorage.setItem("registration-settings-save-failed", "1");
                } catch {
                    // Signup must also finish when browser storage is disabled.
                }
            }
            window.location.href = "/";
            loading = false;
        },
    });
</script>

<svelte:head>
    <title>{$_("register")} | hiiko</title>
</svelte:head>

<AuthSplitShell>
    <form class="w-full flex flex-col gap-5" use:form>
        <div class="space-y-2">
            <h1 class="text-[36px] sm:text-[44px] font-extrabold tracking-[-0.025em] leading-[1.1] text-ink dark:text-content">
                {$_("register")}
            </h1>
            <p class="text-base text-text-muted dark:text-content/75 leading-relaxed">
                {$_("site-auth-register-subtitle")}
            </p>
        </div>

        <div class="w-full space-y-4">
            <TextField
                name="username"
                label={$_("username")}
                pill={true}
                autocomplete="username"
                error={$errors.username}
            />
            <TextField
                name="email"
                label={$_("email")}
                type="email"
                pill={true}
                autocomplete="email"
                error={$errors.email}
            />
            <TextField
                name="password"
                label={$_("password")}
                type="password"
                pill={true}
                autocomplete="new-password"
                error={$errors.password}
            />

            <div class="space-y-2.5 pt-1 text-sm text-text-secondary dark:text-content/85">
                <ConsentCheckbox
                    id="accept-terms"
                    bind:checked={acceptedTerms}
                    prefix={$_("register-agree-terms-prefix")}
                    href="/terms"
                    linkLabel={$_("terms-short")}
                    onchange={() => {
                        if (canSubmit) consentError = "";
                    }}
                />

                <ConsentCheckbox
                    id="accept-privacy"
                    bind:checked={acceptedPrivacy}
                    prefix={$_("register-read-privacy-prefix")}
                    href="/privacy"
                    linkLabel={$_("privacy-policy")}
                    onchange={() => {
                        if (canSubmit) consentError = "";
                    }}
                />

                {#if consentError}
                    <p class="text-xs font-medium text-danger-text dark:text-record">{consentError}</p>
                {/if}
            </div>

            <button
                id="submit"
                type="submit"
                disabled={!canSubmit || loading}
                class="h-14 px-7 rounded-full bg-forest hover:bg-forest-hover disabled:opacity-50 disabled:cursor-not-allowed text-white font-bold text-base w-full inline-flex items-center justify-center gap-2 transition-colors cursor-pointer"
            >
                {#if loading}
                    <span class="h-4 w-4 rounded-full border-2 border-white/40 border-t-white animate-spin" aria-hidden="true"></span>
                {/if}
                <span>{$_("site-auth-register-cta")}</span>
            </button>
        </div>

        <p class="text-sm text-text-muted dark:text-content/80 text-center">
            {$_("already-account")}
            <a class="text-forest dark:text-primary font-semibold hover:underline" href="/login">
                {$_("site-auth-login-cta")}
            </a>
        </p>
    </form>
</AuthSplitShell>
