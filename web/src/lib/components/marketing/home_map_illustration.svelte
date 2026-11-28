<script lang="ts">
    import { _ } from "svelte-i18n";
</script>

<section class="max-w-[1440px] mx-auto px-4 sm:px-8 lg:px-[88px] py-6 sm:py-10">
    <div
        class="bg-mint dark:bg-secondary-hover rounded-[28px] sm:rounded-[40px] p-7 sm:p-12 lg:p-14 grid grid-cols-1 lg:grid-cols-12 gap-8 lg:gap-10 items-center"
    >
        <div class="lg:col-span-5">
            <h2 class="text-[32px] sm:text-[40px] font-extrabold tracking-[-0.025em] leading-[1.1] text-ink dark:text-content">
                {$_("site-home-map-heading")}
            </h2>
            <p class="mt-4 text-[15.5px] sm:text-base text-text-secondary dark:text-content/80 leading-relaxed max-w-[400px]">
                {$_("site-home-map-body")}
            </p>
            <div class="mt-7">
                <a
                    href="/map"
                    class="inline-flex items-center justify-center h-[48px] px-7 rounded-full bg-ink hover:bg-forest text-white font-semibold text-[15px] transition-colors"
                >
                    {$_("site-home-cta-map")}
                </a>
            </div>
        </div>

        <div class="lg:col-span-7">
            <div
                class="relative rounded-[24px] sm:rounded-[28px] overflow-hidden bg-[#EEF2EC] shadow-[0_14px_36px_rgba(20,36,32,0.08)] border border-border/60 aspect-[16/10]"
                aria-hidden="true"
            >
                <div class="absolute top-4 left-4 z-10 flex flex-wrap items-center gap-2">
                    <span class="px-3.5 py-1.5 rounded-full bg-forest text-white text-xs font-semibold shadow-sm">
                        {$_("site-home-map-chip-train")}
                    </span>
                    <span class="px-3.5 py-1.5 rounded-full bg-white text-ink text-xs font-semibold shadow-sm">
                        {$_("site-home-map-chip-easy")}
                    </span>
                    <span class="px-3.5 py-1.5 rounded-full bg-white text-ink text-xs font-semibold shadow-sm">
                        {$_("site-home-map-chip-short")}
                    </span>
                </div>

                <svg
                    viewBox="0 0 560 350"
                    class="w-full h-full block"
                    preserveAspectRatio="xMidYMid slice"
                >
                    <rect width="560" height="350" fill="#EEF2EC" />
                    <path
                        d="M-20 260 C90 215, 160 115, 290 120 C410 125, 480 40, 580 55 L580 370 L-20 370 Z"
                        fill="#DDE9DF"
                    />
                    <path
                        d="M60 350 C145 250, 225 185, 345 190 C445 194, 505 130, 580 125 L580 370 L60 370 Z"
                        fill="#CFE0D2"
                    />
                    <path
                        d="M-10 140 C85 110, 175 140, 260 85 C330 40, 415 25, 515 45"
                        fill="none"
                        stroke="#D5E2D7"
                        stroke-width="2"
                    />
                    <path
                        d="M15 315 C115 265, 200 220, 315 235 C425 248, 490 190, 565 170"
                        fill="none"
                        stroke="#C2D5C5"
                        stroke-width="1.5"
                    />

                    <!-- Alternate dotted route -->
                    <path
                        d="M210 175 C270 198, 325 225, 395 190 C425 175, 445 145, 455 110"
                        fill="none"
                        stroke="#4A9183"
                        stroke-width="3.5"
                        stroke-dasharray="2 9"
                        stroke-linecap="round"
                    />

                    <!-- Main forest route with white casing -->
                    <path
                        d="M78 292 C142 225, 198 184, 272 152 C344 122, 404 92, 448 64"
                        fill="none"
                        stroke="#FFFFFF"
                        stroke-width="9"
                        stroke-linecap="round"
                        stroke-linejoin="round"
                    />
                    <path
                        d="M78 292 C142 225, 198 184, 272 152 C344 122, 404 92, 448 64"
                        fill="none"
                        stroke="#1F5A4E"
                        stroke-width="4.5"
                        stroke-linecap="round"
                        stroke-linejoin="round"
                    />

                    <!-- Cluster 18 -->
                    <circle cx="176" cy="148" r="17" fill="#1F5A4E" stroke="#FFFFFF" stroke-width="3" />
                    <text
                        x="176"
                        y="153"
                        text-anchor="middle"
                        fill="#FFFFFF"
                        font-size="13"
                        font-weight="700"
                        font-family="Figtree, system-ui, sans-serif"
                    >
                        18
                    </text>

                    <!-- Cluster 6 -->
                    <circle cx="442" cy="212" r="15" fill="#1F5A4E" stroke="#FFFFFF" stroke-width="3" />
                    <text
                        x="442"
                        y="217"
                        text-anchor="middle"
                        fill="#FFFFFF"
                        font-size="13"
                        font-weight="700"
                        font-family="Figtree, system-ui, sans-serif"
                    >
                        6
                    </text>
                </svg>
            </div>
        </div>
    </div>
</section>
