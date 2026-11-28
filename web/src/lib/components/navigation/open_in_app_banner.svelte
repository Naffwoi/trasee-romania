<script lang="ts">
    import { _ } from "svelte-i18n";

    interface Props {
        trailId?: string;
        onDismiss?: () => void;
    }

    let { trailId = "", onDismiss }: Props = $props();

    const deepLinkHref = $derived(
        trailId ? `hiiko://trail/${encodeURIComponent(trailId)}/navigate` : "hiiko://",
    );

    function handleOpenInApp(e: MouseEvent) {
        if (typeof window === "undefined") return;
        e.preventDefault();
        let appOpened = false;
        const markOpened = () => {
            appOpened = true;
        };
        const cleanup = () => {
            window.removeEventListener("pagehide", markOpened);
            document.removeEventListener("visibilitychange", onVis);
        };
        const onVis = () => {
            if (document.visibilityState === "hidden") markOpened();
        };
        window.addEventListener("pagehide", markOpened, { once: true });
        document.addEventListener("visibilitychange", onVis);

        window.location.href = deepLinkHref;
        window.setTimeout(() => {
            cleanup();
            if (!appOpened) {
                window.location.assign("/aplicatia");
            }
        }, 900);
    }
</script>

<div
    data-testid="nav-open-app-banner"
    class="max-w-md mx-auto rounded-[20px] bg-menu-background/95 dark:bg-menu-background backdrop-blur-md border border-border/80 dark:border-input-border shadow-md px-3.5 py-2.5 flex items-center justify-between gap-3 pointer-events-auto"
>
    <div class="flex items-center gap-3 min-w-0">
        <img
            src="/svgs/logo_mark_light.svg"
            alt=""
            class="w-9 h-9 rounded-[10px] shrink-0"
            aria-hidden="true"
        />
        <p class="text-sm text-ink dark:text-content truncate">
            <span>{$_("nav-open-app-prompt", { default: "Ai aplicația?" })}</span>
            {" "}
            <a
                href={deepLinkHref}
                onclick={handleOpenInApp}
                class="font-bold text-forest dark:text-primary hover:underline"
            >
                {$_("nav-open-app-cta", { default: "Deschide în hiiko" })}
            </a>
        </p>
    </div>

    <button
        type="button"
        data-testid="nav-open-app-dismiss"
        aria-label={$_("close", { default: "Închide" })}
        onclick={() => onDismiss?.()}
        class="w-8 h-8 rounded-full hover:bg-sage dark:hover:bg-secondary-hover text-text-muted dark:text-content/70 flex items-center justify-center shrink-0 cursor-pointer transition-colors"
    >
        <svg class="w-4 h-4" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
            <path d="M18 6 6 18" />
            <path d="m6 6 12 12" />
        </svg>
    </button>
</div>
