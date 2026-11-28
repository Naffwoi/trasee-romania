<script lang="ts">
    import { page } from "$app/state";
    import { PUBLIC_DISABLE_SIGNUP } from "$app/env/public";
    import AuthSplitShell from "#lib/components/auth/auth_split_shell.svelte";
    import TextField from "#lib/components/base/text_field.svelte";
    import type { User } from "#lib/models/user.ts";
    import { show_toast } from "#lib/stores/toast_store.svelte.ts";
    import { login } from "#lib/stores/user_store.ts";
    import { APIError } from "#lib/util/api_util.ts";
    import { buildPostLoginRedirect } from "#lib/util/consent_util.ts";
    import { validator } from "#lib/vendor/felte-validator-zod/index.ts";
    import { createForm } from "felte";
    import { type AuthProviderInfo } from "pocketbase";
    import { _ } from "svelte-i18n";
    import { z } from "zod";
    import type { PageProps } from "./$types";
    import { saveOAuthProviderState } from "./oauth_state.ts";

    let loading: boolean = $state(false);

    let { data: pageData }: PageProps = $props();

    const authProviders = $derived.by(
        () => pageData.authMethods.oauth2.providers,
    );

    const { form, errors } = createForm<User>({
        initialValues: {
            id: "",
            username: "",
            password: "",
        },
        extend: validator({
            schema: z.object({
                username: z.string().min(1, "required"),
                password: z
                    .string()
                    .min(1, "required")
                    .max(
                        72,
                        $_("must-be-at-most-n-characters-long", {
                            values: { n: 72 },
                        }),
                    ),
            }),
        }),
        onSubmit: async (newUser) => {
            loading = true;

            try {
                const { consentRequired } = await login(newUser);
                window.location.href = buildPostLoginRedirect(
                    consentRequired,
                    page.url.searchParams.get("r"),
                );
            } catch (e) {
                if (
                    e instanceof APIError &&
                    e.message == "Failed to authenticate."
                ) {
                    show_toast({
                        icon: "close",
                        type: "error",
                        text: $_("wrong-username-or-password"),
                    });
                } else {
                    show_toast({
                        icon: "close",
                        type: "error",
                        text: $_("error-during-login"),
                    });
                }
            } finally {
                loading = false;
            }
        },
    });

    function setProvider(provider: AuthProviderInfo) {
        saveOAuthProviderState(
            localStorage,
            provider,
            page.url.searchParams.get("r"),
        );
    }

    function isAppleProvider(provider: AuthProviderInfo): boolean {
        const key = `${provider.name ?? ""} ${provider.displayName ?? ""}`.toLowerCase();
        return key.includes("apple");
    }

    function isGoogleProvider(provider: AuthProviderInfo): boolean {
        const key = `${provider.name ?? ""} ${provider.displayName ?? ""}`.toLowerCase();
        return key.includes("google");
    }
</script>

<svelte:head>
    <title>{$_("site-auth-login-title", { default: "Intră în cont" })} | hiiko</title>
</svelte:head>

<AuthSplitShell>
    <form class="w-full flex flex-col gap-6" use:form>
        <div class="space-y-2.5">
            <h1 class="text-[36px] sm:text-[44px] font-extrabold tracking-[-0.025em] leading-[1.1] text-ink dark:text-content">
                {$_("site-auth-login-title", { default: "Intră în cont" })}
            </h1>
            <p class="text-base text-text-muted dark:text-content/75 leading-relaxed">
                {$_("site-auth-login-lead", {
                    default: "Traseele salvate și turele tale, la fel pe telefon și pe site.",
                })}
            </p>
        </div>

        {#if authProviders.length}
            <div class="w-full space-y-3">
                {#each authProviders as provider}
                    {@const apple = isAppleProvider(provider)}
                    {@const google = !apple && isGoogleProvider(provider)}
                    {@const providerImg = (provider as { img?: string }).img}
                    <a
                        href={(provider as { url?: string }).url}
                        onclick={() => setProvider(provider)}
                        class={`h-14 px-6 rounded-full inline-flex items-center justify-center gap-3 w-full text-[15px] font-bold transition-colors ${
                            apple
                                ? "bg-ink hover:bg-ink/90 text-white dark:bg-background-inverse dark:text-content-inverse"
                                : "bg-menu-background hover:bg-sage dark:hover:bg-secondary-hover text-ink dark:text-content border-[1.5px] border-border-strong dark:border-input-border"
                        }`}
                    >
                        {#if apple}
                            <svg class="w-5 h-5 shrink-0" viewBox="0 0 24 24" fill="currentColor" aria-hidden="true">
                                <path d="M17.05 20.28c-.98.95-2.05.8-3.08.35-1.09-.46-2.09-.48-3.24 0-1.44.62-2.2.44-3.06-.35C2.79 15.25 3.51 7.59 9.05 7.31c1.35.07 2.29.74 3.08.8 1.18-.24 2.31-.93 3.57-.84 1.51.12 2.65.72 3.4 1.8-3.12 1.87-2.38 5.98.48 7.13-.57 1.5-1.31 2.99-2.54 4.09zM12.03 7.25c-.15-2.23 1.66-4.07 3.74-4.25.29 2.58-2.34 4.5-3.74 4.25z" />
                            </svg>
                        {:else if google}
                            <svg class="w-5 h-5 shrink-0" viewBox="0 0 24 24" aria-hidden="true">
                                <path fill="#4285F4" d="M23.745 12.27c0-.7-.06-1.4-.19-2.07H12v4.51h6.6c-.29 1.52-1.14 2.82-2.4 3.68v3.05h3.88c2.27-2.09 3.665-5.17 3.665-9.17Z" />
                                <path fill="#34A853" d="M12 24c3.24 0 5.95-1.08 7.93-2.91l-3.88-3.05c-1.08.72-2.45 1.16-4.05 1.16-3.12 0-5.77-2.11-6.72-4.96H1.29v3.14C3.26 21.3 7.31 24 12 24Z" />
                                <path fill="#FBBC05" d="M5.28 14.24c-.24-.72-.38-1.49-.38-2.24s.14-1.52.38-2.24V6.62H1.29C.47 8.24 0 10.06 0 12s.47 3.76 1.29 5.38l3.99-3.14Z" />
                                <path fill="#EA4335" d="M12 4.75c1.77 0 3.35.61 4.6 1.8l3.42-3.42C17.95 1.19 15.24 0 12 0 7.31 0 3.26 2.7 1.29 6.62l3.99 3.14c.95-2.85 3.6-4.96 6.72-4.96Z" />
                            </svg>
                        {:else if providerImg}
                            <img
                                class="w-5 aspect-square shrink-0"
                                src={providerImg}
                                alt=""
                                aria-hidden="true"
                            />
                        {/if}
                        <span class="truncate">
                            {$_("site-auth-login-with", {
                                values: { provider: provider.displayName },
                            })}
                        </span>
                    </a>
                {/each}
            </div>

            {#if page.data.authMethods.password.enabled}
                <div class="flex gap-4 items-center w-full">
                    <hr class="basis-full border-border dark:border-input-border" />
                    <span class="text-text-muted dark:text-content/60 text-xs font-medium shrink-0">
                        {$_("or")}
                    </span>
                    <hr class="basis-full border-border dark:border-input-border" />
                </div>
            {/if}
        {/if}

        {#if page.data.authMethods.password.enabled}
            <div class="w-full space-y-4">
                <TextField
                    name="username"
                    label="{$_('username')}/{$_('email')}"
                    pill={true}
                    autocomplete="username"
                    error={$errors.username}
                />

                <div class="flex flex-col">
                    <TextField
                        name="password"
                        label={$_("password")}
                        type="password"
                        pill={true}
                        autocomplete="current-password"
                        error={$errors.password}
                    />
                    <a
                        class="text-xs text-forest dark:text-primary font-semibold hover:underline mt-2 self-end"
                        href="/auth/reset"
                    >
                        {$_("forgot-your-password")}
                    </a>
                </div>

                <button
                    type="submit"
                    disabled={loading}
                    class="h-14 px-7 rounded-full bg-forest hover:bg-forest-hover disabled:opacity-60 text-white font-bold text-base w-full inline-flex items-center justify-center gap-2 transition-colors cursor-pointer"
                >
                    {#if loading}
                        <span class="h-4 w-4 rounded-full border-2 border-white/40 border-t-white animate-spin" aria-hidden="true"></span>
                    {/if}
                    <span>{$_("site-auth-login-cta")}</span>
                </button>
            </div>

            {#if PUBLIC_DISABLE_SIGNUP !== "true"}
                <p class="text-sm text-text-muted dark:text-content/80 text-center">
                    {$_("no-account")}
                    <a
                        class="text-forest dark:text-primary font-semibold hover:underline"
                        href="/register"
                    >
                        {$_("make-one")}
                    </a>
                </p>
            {/if}
        {/if}

        <div class="pt-4 border-t border-border dark:border-input-border text-xs text-text-muted dark:text-content/70 leading-relaxed text-center">
            {$_("site-auth-terms-prefix", { default: "Dacă intri, ești de acord cu" })}
            <a href="/terms" class="text-forest dark:text-primary font-semibold hover:underline">
                {$_("terms-short")}
            </a>
            {$_("site-auth-terms-and", { default: "și" })}
            <a href="/privacy" class="text-forest dark:text-primary font-semibold hover:underline">
                {$_("site-auth-terms-privacy-link", { default: "Confidențialitatea" })}
            </a>.
            {$_("site-auth-privacy-note", {
                default: "Nu vindem datele tale și nu arătăm nimănui unde ești fără acordul tău.",
            })}
        </div>
    </form>
</AuthSplitShell>
