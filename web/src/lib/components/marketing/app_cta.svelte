<script lang="ts">
    import { PRELAUNCH_PHOTOS } from "#lib/components/prelaunch/prelaunch_photos.ts";
    import { _ } from "svelte-i18n";
</script>

<section class="max-w-[1440px] mx-auto px-4 sm:px-8 lg:px-[88px] py-6 sm:py-10">
    <div
        class="bg-ink text-white rounded-[28px] sm:rounded-[40px] px-7 pt-9 pb-0 sm:px-14 sm:pt-14 sm:pb-0 overflow-hidden grid grid-cols-1 lg:grid-cols-12 gap-8 items-end"
    >
        <div class="lg:col-span-7 pb-2 sm:pb-14">
            <img
                src="/svgs/logo_mark_light.svg"
                alt=""
                aria-hidden="true"
                class="w-14 h-14 rounded-[14px]"
            />

            <h2 class="mt-6 text-[34px] sm:text-[46px] font-extrabold tracking-[-0.025em] leading-[1.08] text-white max-w-[440px]">
                {$_("site-home-app-heading")}
            </h2>

            <p class="mt-4 text-[15.5px] sm:text-[17px] text-white/75 leading-relaxed max-w-[440px]">
                {$_("site-home-app-body")}
            </p>

            <div class="mt-7 flex flex-wrap items-center gap-3">
                <a
                    href="/install"
                    class="inline-flex items-center justify-center h-12 px-6 rounded-full bg-white hover:bg-mint text-ink font-bold text-[15px] transition-colors"
                >
                    {$_("site-home-app-store")}
                </a>
                <a
                    href="/install"
                    class="inline-flex items-center justify-center h-12 px-6 rounded-full bg-white hover:bg-mint text-ink font-bold text-[15px] transition-colors"
                >
                    {$_("site-home-google-play")}
                </a>
            </div>
        </div>

        <div class="lg:col-span-5 flex justify-center lg:justify-end">
            <div
                class="w-[240px] sm:w-[290px] h-[230px] sm:h-[310px] rounded-t-[40px] border-[8px] border-b-0 border-white/15 bg-black overflow-hidden shadow-2xl"
            >
                <img
                    src={PRELAUNCH_PHOTOS.tower.src}
                    alt={PRELAUNCH_PHOTOS.tower.alt}
                    class="w-full h-full object-cover"
                    loading="lazy"
                    decoding="async"
                />
            </div>
        </div>
    </div>
</section>
