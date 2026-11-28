<script lang="ts">
    import {
        beforeNavigate,
        goto,
        refreshAll,
    } from "$app/navigation";

    import { page } from "$app/state";
    import { PUBLIC_IS_DEMO } from "$app/env/public";
    import Toast from "#lib/components/base/toast.svelte";
    import Footer from "#lib/components/footer.svelte";
    import NavBar from "#lib/components/nav_bar.svelte";
    import PageLoadingBar from "#lib/components/page_loading_bar.svelte";
    import UploadDialog from "#lib/components/settings/upload_dialog.svelte";
    import { getPb } from "#lib/pocketbase.ts";
    import { currentUser } from "#lib/stores/user_store.ts";
    import { load_plugin_data_once } from "#lib/stores/plugin_store.ts";
    import { show_toast } from "#lib/stores/toast_store.svelte.ts";
    import { isRouteProtected } from "#lib/util/authorization_util.ts";
    import { buildLoginRedirectUrl } from "#lib/util/consent_util.ts";
    import { onMount, type Snippet } from "svelte";
    import { slide } from "svelte/transition";
    import { _ } from "svelte-i18n";
    import "../css/app.css";
    import "../css/components.css";
    import "../css/theme.css";
    import type { LayoutData } from "./$types";

    interface Props {
        data: LayoutData;
        children?: Snippet;
    }

    let { data, children }: Props = $props();

    beforeNavigate((n) => {
        if (!$currentUser && isRouteProtected(n.to?.url)) {
            n.cancel();
            goto(buildLoginRedirectUrl(n.to?.url));
        }
    });

    onMount(() => {
        try {
            const settingsSaveFailed = sessionStorage.getItem("registration-settings-save-failed");
            sessionStorage.removeItem("registration-settings-save-failed");
            if (settingsSaveFailed === "1") {
                show_toast({ icon: "close", type: "error", text: $_("error-saving-settings") });
            }
        } catch {
            // The notice is optional when browser storage is disabled.
        }
        const configuredOrigin = page.data.origin;
        const allowedOrigins = new Set(
            [configuredOrigin, "https://maps.skillfy.ro", "https://trasee.skillfy.ro"].filter(Boolean),
        );
        if (configuredOrigin && !allowedOrigins.has(location.origin)) {
            showWarning = true;
        }
        if (data.user) {
            load_plugin_data_once();
        }
    });

    type AuthIdentity = string | null;

    interface ClientAuthSession {
        identity: AuthIdentity;
        key: string;
    }

    // This is deliberately not reactive. It is a guard against scheduling the
    // same invalidation again when SvelteKit replaces `data` after a load but
    // the server still rejects the client's auth identity.
    let lastRequestedAuthSessionKey: string | undefined;
    let queuedAuthSession: ClientAuthSession | undefined;
    let authRefreshInFlight: Promise<void> | undefined;

    function clientAuthSession(): ClientAuthSession | undefined {
        if ($currentUser === undefined) {
            return undefined;
        }

        const identity = $currentUser?.id ?? null;
        return {
            identity,
            // Include the token so a same-user reauthentication cannot be
            // mistaken for the session whose request is currently in flight.
            key: `${identity ?? ""}\u0000${getPb().authStore.token}`,
        };
    }

    function serverAuthIdentity(): AuthIdentity {
        return data.user?.id ?? null;
    }

    async function runAuthRefreshQueue() {
        while (queuedAuthSession !== undefined) {
            const expectedClientSession = queuedAuthSession;
            queuedAuthSession = undefined;

            try {
                await refreshAll();
            } catch {
                // A later auth or data change may retry a failed load.
                if (
                    clientAuthSession()?.key === expectedClientSession.key &&
                    lastRequestedAuthSessionKey === expectedClientSession.key
                ) {
                    lastRequestedAuthSessionKey = undefined;
                }
                continue;
            }

            const currentClientSession = clientAuthSession();
            const pb = getPb();
            if (currentClientSession?.key === expectedClientSession.key) {
                // The server refresh may rotate the token even when the user ID
                // stays the same. Keep LocalAuthStore aligned with the response
                // cookie, including when the server rejected and cleared it.
                pb.authStore.loadFromCookie(document.cookie);
            } else if (currentClientSession) {
                // A newer login/logout won the race. The older HTTP response may
                // already have overwritten its cookie, so restore the current
                // client session instead of importing the stale response.
                document.cookie = pb.authStore.exportToCookie({
                    httpOnly: false,
                    secure: location.protocol === "https:",
                    sameSite: "Lax",
                });
            }
        }
    }

    function requestAuthRefresh(session: ClientAuthSession): Promise<void> {
        // Keep at most one invalidation in flight. If auth changes during it,
        // the queue performs one follow-up load for the latest session.
        queuedAuthSession = session;
        if (!authRefreshInFlight) {
            authRefreshInFlight = runAuthRefreshQueue().finally(() => {
                authRefreshInFlight = undefined;
                if (queuedAuthSession !== undefined) {
                    void requestAuthRefresh(queuedAuthSession);
                }
            });
        }
        return authRefreshInFlight;
    }

    // PocketBase propagates auth changes between tabs through localStorage.
    // Keep server-loaded data aligned with the client auth identity.
    $effect(() => {
        const clientSession = clientAuthSession();
        if (clientSession === undefined) {
            return;
        }

        if (clientSession.identity === serverAuthIdentity()) {
            lastRequestedAuthSessionKey = undefined;
            return;
        }

        if (clientSession.key !== lastRequestedAuthSessionKey) {
            lastRequestedAuthSessionKey = clientSession.key;
            void requestAuthRefresh(clientSession);
        }
    });

    async function handlePageShow(event: PageTransitionEvent) {
        if (!event.persisted) {
            return;
        }

        // A page restored from the browser's back-forward cache keeps its old
        // JavaScript state. Reload auth from the current cookie before
        // invalidating all server data so private records cannot survive a
        // login/logout that happened while the page was cached.
        const pb = getPb();
        pb.authStore.loadFromCookie(document.cookie);

        const restoredSession = clientAuthSession();
        if (!restoredSession) {
            return;
        }
        lastRequestedAuthSessionKey = restoredSession.key;
        await requestAuthRefresh(restoredSession);
    }

    let hideDemoHint = $state(false);
    let showWarning = $state(false);
    const isNavigateRoute = $derived(page.url.pathname.endsWith("/navigate"));
    const isAuthRoute = $derived(
        page.url.pathname === "/login" || page.url.pathname === "/register",
    );
    const isUndeRoute = $derived(page.url.pathname.startsWith("/unde/"));
    const isMinimalShellRoute = $derived(
        isNavigateRoute || isAuthRoute || isUndeRoute,
    );
    const isFullScreenMapRoute = $derived(
        page.url.pathname === "/map" || isNavigateRoute,
    );
</script>

<svelte:window onpageshow={handlePageShow} />

{#if PUBLIC_IS_DEMO === "true" && !hideDemoHint}
    <div
        class="instance-hint flex items-center justify-between bg-mint text-ink dark:bg-secondary-hover dark:text-content border-b border-input-border text-center p-4 text-sm"
        out:slide
    >
        <div></div>
        <span
            >This is a demo instance. Do not store any relevant data here. You
            can use the user 'demo' and password 'password' to login.
        </span>
        <button
            aria-label="Close"
            class="btn-icon self-end"
            onclick={() => (hideDemoHint = true)}
            ><i class="fa fa-close"></i></button
        >
    </div>
{/if}

{#if showWarning}
    <div
        class="instance-hint flex items-center justify-between bg-danger-bg text-danger-text border-b border-sos/20 text-center p-4 text-sm"
        out:slide
    >
        <div></div>
        <p>
            You are accessing hiiko from <span class="font-mono bg-menu-background/80 px-1 rounded"
                >{location.origin}</span
            >
            but your ORIGIN environment variable is set to
            <span class="font-mono bg-menu-background/80 px-1 rounded">{page.data.origin}</span>. This
            may cause errors.
        </p>
        <button
            aria-label="Close"
            class="btn-icon self-end"
            onclick={() => (showWarning = false)}
            ><i class="fa fa-close"></i></button
        >
    </div>
{/if}

<PageLoadingBar class="text-content"></PageLoadingBar>
<Toast></Toast>
<UploadDialog></UploadDialog>
{#if !isMinimalShellRoute}
    <NavBar user={data.user}></NavBar>
{/if}
{#if isFullScreenMapRoute}
    {@render children?.()}
{:else}
    <div class={`${isMinimalShellRoute ? "min-h-dvh" : "min-h-[calc(100dvh-76px)]"} flex flex-col overflow-x-clip`}>
        <div class="flex-1">{@render children?.()}</div>
        {#if !isMinimalShellRoute}
            <Footer />
        {/if}
    </div>
{/if}
