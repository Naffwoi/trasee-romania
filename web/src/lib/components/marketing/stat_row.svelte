<script lang="ts">
    import { _ } from "svelte-i18n";

    interface Props {
        sourceHref?: string;
    }

    let { sourceHref = "https://www.salvamontromania.ro/" }: Props = $props();

    const stats = $derived([
        {
            value: $_("site-salvamont-interventions-value"),
            label: $_("site-home-stat-1-label"),
        },
        {
            value: $_("site-salvamont-rescued-value"),
            label: $_("site-home-stat-2-label"),
        },
        {
            value: $_("site-home-stat-3-value"),
            label: $_("site-home-stat-3-label"),
        },
        {
            value: $_("site-home-stat-4-value"),
            label: $_("site-home-stat-4-label"),
        },
    ]);
</script>

<section class="max-w-[1440px] mx-auto px-6 sm:px-8 lg:px-[88px] pt-10 pb-4 sm:pt-12 sm:pb-6">
    <div class="grid grid-cols-2 lg:grid-cols-4 gap-x-6 gap-y-8 sm:gap-10 pb-10 border-b border-border">
        {#each stats as stat}
            <div>
                <p
                    class="text-[36px] sm:text-[52px] xl:text-[56px] font-extrabold tracking-[-0.025em] leading-[1.05] tabular-nums text-content"
                >
                    {stat.value}
                </p>
                <p class="mt-2.5 text-[14px] sm:text-[15px] text-text-muted dark:text-content/70 leading-snug max-w-[230px]">
                    {stat.label}
                </p>
            </div>
        {/each}
    </div>

    <div class="mt-3">
        <a
            href={sourceHref}
            target="_blank"
            rel="noopener noreferrer"
            class="inline-flex items-center gap-1.5 text-xs font-medium text-text-muted dark:text-content/65 hover:text-forest dark:hover:text-primary transition-colors"
        >
            <span>{$_("site-salvamont-source-label")}</span>
            <svg class="w-3 h-3" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
                <path d="M18 13v6a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V8a2 2 0 0 1 2-2h6" />
                <polyline points="15 3 21 3 21 9" />
                <line x1="10" y1="14" x2="21" y2="3" />
            </svg>
        </a>
    </div>
</section>
