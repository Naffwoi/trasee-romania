<script lang="ts">
    import { PRELAUNCH_PHOTOS } from "#lib/components/prelaunch/prelaunch_photos.ts";
    import type { Snippet } from "svelte";
    import { _ } from "svelte-i18n";

    interface Props {
        children: Snippet;
    }

    let { children }: Props = $props();
</script>

<main class="min-h-dvh bg-menu-background dark:bg-background text-ink dark:text-content">
    <div class="mx-auto max-w-[1440px] min-h-dvh p-4 sm:p-6 grid grid-cols-1 lg:grid-cols-[696px_1fr] gap-6 lg:gap-10 items-stretch">
        <!-- Left Photo Card (desktop, matches W05WebIntra canvas) -->
        <aside class="hidden lg:block relative rounded-[32px] overflow-hidden min-h-[760px] bg-ink">
            <img
                src={PRELAUNCH_PHOTOS.ridge.src}
                alt={PRELAUNCH_PHOTOS.ridge.alt}
                class="absolute inset-0 w-full h-full object-cover"
            />
            <div
                class="absolute inset-0 bg-gradient-to-t from-black/75 via-black/15 to-black/20"
                aria-hidden="true"
            ></div>

            <a
                href="/"
                aria-label={$_("site-nav-home-aria", { default: "hiiko — Acasă" })}
                class="absolute top-8 left-9 text-white hover:opacity-90 transition-opacity"
            >
                <svg
                    viewBox="0 0 162 56"
                    fill="none"
                    class="h-10 w-auto"
                    role="img"
                    aria-label="hiiko"
                >
                    <g stroke="currentColor" stroke-width="2.8" stroke-linecap="round" stroke-linejoin="round">
                        <path d="M16 10V44" />
                        <path d="M16 31.5C16 25 21 23.2 26.5 23.2C32 23.2 37 25 37 31.5V39.5C37 43.2 39.4 44 42.5 44C46.8 44 50.8 41.6 54 38.5" />
                        <path d="M54 23.5V39.5C54 43.2 56.4 44 59.5 44C63.8 44 67.8 41.6 71 38.5" />
                        <path d="M71 23.5V39.5C71 43.2 73.8 44 77.5 44C82.5 44 87.4 41.6 91 38.5" />
                        <path d="M91 10V44" />
                        <path d="M111.5 23.5L91 36.5" />
                        <path d="M98.5 31.8L110.2 42.2C112.6 44.2 115.6 44.2 119.2 43.2C122.2 42.3 124.6 40.8 126.62 38.88" />
                        <circle cx="135.5" cy="33.75" r="10.25" />
                    </g>
                    <circle cx="54" cy="14" r="2.5" fill="currentColor" />
                    <circle cx="71" cy="14" r="2.5" fill="currentColor" />
                </svg>
            </a>

            <div class="absolute inset-x-9 bottom-9 text-white space-y-4">
                <p class="text-[28px] font-extrabold leading-[1.18] tracking-[-0.02em] max-w-[34rem]">
                    {$_("site-auth-photo-quote", {
                        default: "Harta descărcată îți arată poteca și pe ceață, fără semnal.",
                    })}
                </p>
                <div class="text-sm leading-snug">
                    <p class="font-bold">
                        {$_("site-auth-photo-location", { default: "Valea Cerbului" })}
                    </p>
                    <p class="text-white/80">
                        {$_("site-auth-photo-credit", { default: "Bucegi, în fotografie" })}
                    </p>
                </div>
            </div>
        </aside>

        <!-- Right Form Column -->
        <section class="flex flex-col min-w-0">
            <div class="flex items-center justify-between lg:justify-end pt-1 sm:pt-3 pb-4">
                <a
                    href="/"
                    aria-label={$_("site-nav-home-aria", { default: "hiiko — Acasă" })}
                    class="lg:hidden text-ink dark:text-content"
                >
                    <svg
                        viewBox="0 0 162 56"
                        fill="none"
                        class="h-8 w-auto"
                        role="img"
                        aria-label="hiiko"
                    >
                        <g stroke="currentColor" stroke-width="2.8" stroke-linecap="round" stroke-linejoin="round">
                            <path d="M16 10V44" />
                            <path d="M16 31.5C16 25 21 23.2 26.5 23.2C32 23.2 37 25 37 31.5V39.5C37 43.2 39.4 44 42.5 44C46.8 44 50.8 41.6 54 38.5" />
                            <path d="M54 23.5V39.5C54 43.2 56.4 44 59.5 44C63.8 44 67.8 41.6 71 38.5" />
                            <path d="M71 23.5V39.5C71 43.2 73.8 44 77.5 44C82.5 44 87.4 41.6 91 38.5" />
                            <path d="M91 10V44" />
                            <path d="M111.5 23.5L91 36.5" />
                            <path d="M98.5 31.8L110.2 42.2C112.6 44.2 115.6 44.2 119.2 43.2C122.2 42.3 124.6 40.8 126.62 38.88" />
                            <circle cx="135.5" cy="33.75" r="10.25" />
                        </g>
                        <circle cx="54" cy="14" r="2.5" fill="#1F5A4E" />
                        <circle cx="71" cy="14" r="2.5" fill="#1F5A4E" />
                    </svg>
                </a>

                <a
                    href="/"
                    class="inline-flex items-center gap-1.5 text-sm font-medium text-text-secondary dark:text-content/80 hover:text-ink dark:hover:text-content min-h-11 px-2"
                >
                    <svg class="w-4 h-4" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
                        <path d="m15 18-6-6 6-6" />
                    </svg>
                    <span>{$_("site-auth-back-site", { default: "Înapoi la site" })}</span>
                </a>
            </div>

            <div class="flex-1 flex items-center justify-center py-4 sm:py-8">
                <div class="w-full max-w-[420px]">
                    {@render children()}
                </div>
            </div>
        </section>
    </div>
</main>
