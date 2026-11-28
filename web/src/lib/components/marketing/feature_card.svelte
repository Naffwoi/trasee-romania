<script lang="ts">
    export type FeatureIcon =
        | "pin"
        | "volume"
        | "signal"
        | "phone"
        | "trend"
        | "users"
        | "download"
        | "alert";

    interface Props {
        icon: FeatureIcon;
        title: string;
        body: string;
        badge?: string;
    }

    let { icon, title, body, badge }: Props = $props();
</script>

<article
    class="bg-sage dark:bg-menu-background rounded-[22px] sm:rounded-3xl p-5 sm:p-7 flex flex-row sm:flex-col items-start gap-4 sm:gap-0"
>
    <div
        class="w-10 h-10 sm:w-12 sm:h-12 rounded-full bg-white dark:bg-secondary-hover flex items-center justify-center text-forest dark:text-primary shrink-0 sm:mb-6"
        aria-hidden="true"
    >
        {#if icon === "pin"}
            <svg class="w-5 h-5" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
                <path d="M12 21s-6-5.33-6-10a6 6 0 1 1 12 0c0 4.67-6 10-6 10z" />
                <circle cx="12" cy="11" r="2.2" />
            </svg>
        {:else if icon === "volume"}
            <svg class="w-5 h-5" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
                <path d="M11 5L6 9H3v6h3l5 4V5z" />
                <path d="M15.54 8.46a5 5 0 0 1 0 7.07" />
                <path d="M18.36 5.64a9 9 0 0 1 0 12.73" />
            </svg>
        {:else if icon === "signal"}
            <svg class="w-5 h-5" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
                <path d="M4.93 19.07a10 10 0 0 1 0-14.14" />
                <path d="M7.76 16.24a6 6 0 0 1 0-8.48" />
                <circle cx="12" cy="12" r="1.5" fill="currentColor" />
                <path d="M16.24 7.76a6 6 0 0 1 0 8.48" />
                <path d="M19.07 4.93a10 10 0 0 1 0 14.14" />
            </svg>
        {:else if icon === "phone"}
            <svg class="w-5 h-5" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
                <path d="M22 16.92v3a2 2 0 0 1-2.18 2 19.79 19.79 0 0 1-8.63-3.07 19.5 19.5 0 0 1-6-6 19.79 19.79 0 0 1-3.07-8.67A2 2 0 0 1 4.11 2h3a2 2 0 0 1 2 1.72 12.84 12.84 0 0 0 .7 2.81 2 2 0 0 1-.45 2.11L8.09 9.91a16 16 0 0 0 6 6l1.27-1.27a2 2 0 0 1 2.11-.45 12.84 12.84 0 0 0 2.81.7A2 2 0 0 1 22 16.92z" />
            </svg>
        {:else if icon === "trend"}
            <svg class="w-5 h-5" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
                <polyline points="22 7 13.5 15.5 8.5 10.5 2 17" />
                <polyline points="16 7 22 7 22 13" />
            </svg>
        {:else if icon === "users"}
            <svg class="w-5 h-5" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
                <path d="M16 21v-2a4 4 0 0 0-4-4H6a4 4 0 0 0-4 4v2" />
                <circle cx="9" cy="7" r="3.5" />
                <path d="M22 21v-2a4 4 0 0 0-3-3.87" />
                <path d="M16 3.13a3.5 3.5 0 0 1 0 6.75" />
            </svg>
        {:else if icon === "download"}
            <svg class="w-5 h-5" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
                <path d="M12 3v12" />
                <polyline points="7 10 12 15 17 10" />
                <path d="M5 20h14" />
            </svg>
        {:else}
            <svg class="w-5 h-5" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
                <path d="M10.29 3.86L1.82 18a2 2 0 0 0 1.71 3h16.94a2 2 0 0 0 1.71-3L13.71 3.86a2 2 0 0 0-3.42 0z" />
                <line x1="12" y1="9" x2="12" y2="13" />
                <line x1="12" y1="17" x2="12.01" y2="17" />
            </svg>
        {/if}
    </div>

    <div class="min-w-0 flex-1 flex flex-col items-start sm:w-full sm:flex-1">
        <h3 class="text-[17px] sm:text-[21px] font-extrabold tracking-[-0.015em] leading-[1.25] text-content">
            {title}
        </h3>
        <p class="mt-1.5 sm:mt-2.5 text-[14px] sm:text-[15.5px] text-text-secondary dark:text-content/75 leading-relaxed sm:flex-1">
            {body}
        </p>
        {#if badge}
            <span
                class="mt-3 sm:mt-5 inline-flex items-center px-3 py-1 rounded-full bg-mint text-forest dark:bg-secondary-hover dark:text-primary text-[12px] sm:text-[12.5px] font-bold"
            >
                {badge}
            </span>
        {/if}
    </div>
</article>
