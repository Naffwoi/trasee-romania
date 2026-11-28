<script lang="ts">
    import { goto } from "$app/navigation";
    import type { SearchItem } from "#lib/components/base/search.svelte";
    import SearchList from "#lib/components/base/search_list.svelte";
    import AppCta from "#lib/components/marketing/app_cta.svelte";
    import FeatureCard, {
        type FeatureIcon,
    } from "#lib/components/marketing/feature_card.svelte";
    import HomeFaq from "#lib/components/marketing/home_faq.svelte";
    import HomeMapIllustration from "#lib/components/marketing/home_map_illustration.svelte";
    import StatRow from "#lib/components/marketing/stat_row.svelte";
    import { PRELAUNCH_PHOTOS } from "#lib/components/prelaunch/prelaunch_photos.ts";
    import {
        trailCardSearchAttributes,
        type TrailSearchResult,
    } from "#lib/models/trail.ts";
    import {
        searchActors,
        searchMulti,
        type ListSearchResult,
        type LocationSearchResult,
    } from "#lib/stores/search_store.ts";
    import { getFileURL, isVideoURL } from "#lib/util/file_util.ts";
    import { getIconForLocation } from "#lib/util/location_icon_util.ts";
    import { isPlaceholderPhotoName } from "#lib/util/photo_util.ts";
    import { _ } from "svelte-i18n";

    let { data } = $props();

    let searchQuery = $state("");
    let searchDropdownItems: SearchItem[] = $state([]);
    let searchFocused = $state(false);
    let searchWrapper: HTMLDivElement | undefined = $state();
    let typingTimer: ReturnType<typeof setTimeout> | undefined;
    let lastSearch = "";

    const dropDownOpen = $derived(
        searchFocused && searchQuery.trim().length > 0 && searchDropdownItems.length > 0,
    );

    const whyCards = $derived<
        Array<{ icon: FeatureIcon; title: string; body: string; offline: boolean }>
    >([
        {
            icon: "pin",
            title: $_("site-why-112-title"),
            body: $_("site-why-112-body"),
            offline: true,
        },
        {
            icon: "volume",
            title: $_("site-why-ble-title"),
            body: $_("site-why-ble-body"),
            offline: true,
        },
        {
            icon: "signal",
            title: $_("site-why-signal-title"),
            body: $_("site-why-signal-body"),
            offline: true,
        },
        {
            icon: "phone",
            title: $_("site-why-salvamont-title"),
            body: $_("site-why-salvamont-body"),
            offline: false,
        },
        {
            icon: "trend",
            title: $_("site-why-offtrail-title"),
            body: $_("site-why-offtrail-body"),
            offline: true,
        },
        {
            icon: "users",
            title: $_("site-why-group-title"),
            body: $_("site-why-group-body"),
            offline: true,
        },
        {
            icon: "download",
            title: $_("site-why-offline-title"),
            body: $_("site-why-offline-body"),
            offline: true,
        },
        {
            icon: "alert",
            title: $_("site-why-hazards-title"),
            body: $_("site-why-hazards-body"),
            offline: true,
        },
    ]);

    const prelaunchGallery = [
        {
            photo: PRELAUNCH_PHOTOS.tower,
            title: "Piatra Craiului",
            caption: "Fotografie ilustrativă · Carpații Meridionali",
        },
        {
            photo: PRELAUNCH_PHOTOS.clouds,
            title: "Valea Cerbului",
            caption: "Fotografie ilustrativă · Munții Bucegi",
        },
        {
            photo: PRELAUNCH_PHOTOS.rocks,
            title: "Ciucaș",
            caption: "Fotografie ilustrativă · Carpații de Curbură",
        },
        {
            photo: PRELAUNCH_PHOTOS.ridge,
            title: "Creasta Bucegilor",
            caption: "Fotografie ilustrativă · Munții Bucegi",
        },
    ];

    const galleryCards = $derived.by(() => {
        const realTrails = (data.trails ?? [])
            .map((trail) => {
                const rawThumbName = trail.photos.length
                    ? (trail.photos.at(trail.thumbnail ?? 0) ?? trail.photos[0])
                    : null;
                if (!rawThumbName || isPlaceholderPhotoName(rawThumbName)) return null;
                const mediaUrl = getFileURL(trail, rawThumbName, "600x0");
                if (!mediaUrl || isVideoURL(mediaUrl)) return null;
                return {
                    src: mediaUrl,
                    alt: trail.name,
                    title: trail.name,
                    caption: trail.location ?? "",
                    href: `/map/trail/@${trail.author}${trail.domain ? "@" + trail.domain : ""}/${trail.id}`,
                    position: "center",
                };
            })
            .filter((card): card is NonNullable<typeof card> => card !== null)
            .slice(0, 4);

        if (realTrails.length >= 4) {
            return realTrails;
        }

        return prelaunchGallery.map((entry) => ({
            src: entry.photo.src,
            alt: entry.photo.alt,
            title: entry.title,
            caption: entry.caption,
            href: "/comunitate",
            position: "center",
        }));
    });

    async function runSearch(q: string) {
        const trimmed = q.trim();
        if (!trimmed) {
            searchDropdownItems = [];
            return;
        }
        if (trimmed.startsWith("@")) {
            const actors = await searchActors(trimmed);
            searchDropdownItems = actors.map((a) => ({
                text: a.username,
                description: `@${a.preferred_username}${a.is_local ? "" : "@" + a.domain}`,
                value: a,
                icon:
                    a.icon ||
                    `https://api.dicebear.com/7.x/initials/svg?seed=${a.preferred_username}&backgroundType=gradientLinear`,
            }));
            return;
        }
        const r = await searchMulti({
            queries: [
                {
                    indexUid: "trails",
                    attributesToRetrieve: trailCardSearchAttributes,
                    q: trimmed,
                    limit: 3,
                },
                {
                    indexUid: "lists",
                    q: trimmed,
                    limit: 3,
                },
                {
                    indexUid: "locations",
                    q: trimmed,
                    limit: 5,
                },
            ],
        });
        const trailItems = r[0].hits.map((t: TrailSearchResult) => ({
            text: t.name,
            description: `${$_("trail", { values: { n: 1 } })}${t.location.length ? ", " + t.location : ""}`,
            value: `@${t.author_name}${t.domain ? `@${t.domain}` : ""}/${t.id}`,
            icon: "route",
        }));
        const listItems = r[1].hits.map((t: ListSearchResult) => ({
            text: t.name,
            description: `${$_("list", { values: { n: 1 } })}, ${t.trails} ${$_("trail", { values: { n: t.trails } })}`,
            value: `@${t.author_name}${t.domain ? `@${t.domain}` : ""}/${t.id}`,
            icon: "layer-group",
        }));
        const cityItems = r[2].hits.map((c: LocationSearchResult) => ({
            text: c.name,
            description: c.description,
            value: c,
            icon: getIconForLocation(c),
        }));
        searchDropdownItems = [...trailItems, ...listItems, ...cityItems];
    }

    function handleSearchInput() {
        searchFocused = true;
        clearTimeout(typingTimer);
        if (Math.abs(searchQuery.length - lastSearch.length) > 5) {
            lastSearch = searchQuery;
            void runSearch(searchQuery);
            return;
        }
        typingTimer = setTimeout(() => {
            lastSearch = searchQuery;
            void runSearch(searchQuery);
        }, 400);
    }

    function handleSearchClick(item: SearchItem) {
        searchFocused = false;
        if (item.icon === "route") {
            goto(`/map/trail/${item.value}`);
        } else if (item.icon === "layer-group") {
            goto(`/lists/${item.value}`);
        } else if (item.value.preferred_username) {
            goto(
                `/profile/@${item.value.preferred_username}${item.value.is_local ? "" : "@" + item.value.domain}`,
            );
        } else {
            goto(`/map?lat=${item.value.lat}&lon=${item.value.lon}`);
        }
    }

    function handleSearchSubmit(event: SubmitEvent) {
        event.preventDefault();
        searchFocused = false;
        const q = searchQuery.trim();
        goto(q ? `/map?q=${encodeURIComponent(q)}` : "/map");
    }

    function handleOutsidePointer(event: Event) {
        if (!searchFocused || !searchWrapper) return;
        if (event.target instanceof Node && !searchWrapper.contains(event.target)) {
            searchFocused = false;
        }
    }
</script>

<svelte:document onpointerdown={handleOutsidePointer} onfocusin={handleOutsidePointer} />

<svelte:head>
    <title>{$_("site-home-title")}</title>
</svelte:head>

<main class="bg-menu-background dark:bg-background text-content">
    <!-- Hero (photo is temporary until launch, see prelaunch_photos.ts) -->
    <section class="max-w-[1440px] mx-auto px-4 sm:px-8 pt-4 sm:pt-6">
        <div
            class="hero-on-photo relative isolate min-h-[540px] sm:h-[640px] flex flex-col justify-end"
        >
            <div class="absolute inset-0 -z-10 rounded-[28px] sm:rounded-[40px] overflow-hidden">
                <img
                    src={PRELAUNCH_PHOTOS.ridge.src}
                    alt=""
                    aria-hidden="true"
                    class="w-full h-full object-cover object-center"
                    fetchpriority="high"
                />
                <div
                    class="absolute inset-0 bg-gradient-to-t from-black/55 via-black/15 to-transparent"
                    aria-hidden="true"
                ></div>
            </div>

            <div class="px-6 pb-7 pt-24 sm:px-14 sm:pb-14 sm:pt-28 max-w-[780px]">
                <h1
                    class="text-[38px] sm:text-6xl lg:text-[76px] font-extrabold tracking-[-0.025em] leading-[1.03] text-white"
                >
                    {$_("site-home-hero-heading")}
                </h1>

                <p class="mt-4 text-[16px] sm:text-[19px] text-white/90 leading-relaxed max-w-[560px]">
                    {$_("site-home-hero-subtitle")}
                </p>

                <div bind:this={searchWrapper} class="mt-7 max-w-[580px] w-full relative">
                    <form
                        onsubmit={handleSearchSubmit}
                        class="flex items-center bg-white rounded-full h-16 pl-5 pr-2 shadow-lg ring-1 ring-black/5"
                    >
                        <svg
                            class="w-5 h-5 text-text-muted shrink-0"
                            viewBox="0 0 24 24"
                            fill="none"
                            stroke="currentColor"
                            stroke-width="2"
                            stroke-linecap="round"
                            stroke-linejoin="round"
                            aria-hidden="true"
                        >
                            <circle cx="11" cy="11" r="7" />
                            <line x1="20" y1="20" x2="16.65" y2="16.65" />
                        </svg>

                        <input
                            type="search"
                            name="q"
                            autocomplete="off"
                            bind:value={searchQuery}
                            oninput={handleSearchInput}
                            onfocusin={() => (searchFocused = true)}
                            placeholder={$_("site-home-search-placeholder")}
                            aria-label={$_("site-home-search-placeholder")}
                            class="hero-search-input flex-1 min-w-0 bg-transparent border-0 text-ink placeholder:text-text-muted text-[15px] sm:text-base font-medium px-3 focus:outline-none focus:ring-0"
                        />

                        <button
                            type="submit"
                            class="hidden sm:inline-flex items-center justify-center h-12 px-7 rounded-full bg-forest hover:bg-forest-hover text-white font-semibold text-[15px] transition-colors shrink-0"
                        >
                            {$_("site-home-search-cta")}
                        </button>

                        <button
                            type="submit"
                            aria-label={$_("site-home-search-cta")}
                            class="sm:hidden inline-flex items-center justify-center w-12 h-12 rounded-full bg-forest hover:bg-forest-hover text-white transition-colors shrink-0"
                        >
                            <svg
                                class="w-5 h-5"
                                viewBox="0 0 24 24"
                                fill="none"
                                stroke="currentColor"
                                stroke-width="2.2"
                                stroke-linecap="round"
                                stroke-linejoin="round"
                                aria-hidden="true"
                            >
                                <line x1="5" y1="12" x2="19" y2="12" />
                                <polyline points="12 5 19 12 12 19" />
                            </svg>
                        </button>
                    </form>

                    {#if dropDownOpen}
                        <SearchList
                            items={searchDropdownItems}
                            extraClasses="w-full mt-2"
                            onclick={(_, item) => handleSearchClick(item)}
                        ></SearchList>
                    {/if}
                </div>
            </div>
        </div>
    </section>

    <!-- Stats Row -->
    <StatRow sourceHref="https://www.salvamontromania.ro/"></StatRow>

    <!-- De ce hiiko -->
    <section
        id="de-ce"
        class="max-w-[1440px] mx-auto px-6 sm:px-8 lg:px-[88px] py-10 sm:py-16"
    >
        <div class="flex flex-col lg:flex-row lg:items-end justify-between gap-4 lg:gap-8">
            <div>
                <p class="text-[12px] sm:text-[13px] font-bold uppercase tracking-[0.08em] text-forest dark:text-primary">
                    {$_("site-why-eyebrow")}
                </p>
                <h2 class="mt-2 text-[32px] sm:text-[44px] lg:text-[52px] font-extrabold tracking-[-0.025em] leading-[1.08] text-content max-w-[680px]">
                    {$_("site-why-heading")}
                </h2>
            </div>
            <p class="text-[15px] text-text-muted dark:text-content/70 leading-relaxed max-w-[290px] lg:pb-1">
                {$_("site-why-subtitle")}
            </p>
        </div>

        <div class="mt-8 sm:mt-12 grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-4 gap-3.5 sm:gap-5">
            {#each whyCards as card}
                <FeatureCard
                    icon={card.icon}
                    title={card.title}
                    body={card.body}
                    badge={card.offline ? $_("site-why-offline-badge") : undefined}
                ></FeatureCard>
            {/each}
        </div>
    </section>

    <!-- Web Map Illustration -->
    <HomeMapIllustration></HomeMapIllustration>

    <!-- Community Photo Cards -->
    <section class="max-w-[1440px] mx-auto px-6 sm:px-8 lg:px-[88px] py-10 sm:py-14">
        <div class="flex items-baseline justify-between gap-4 mb-6 sm:mb-8">
            <h2 class="text-[24px] sm:text-[34px] font-extrabold tracking-[-0.02em] leading-tight text-content">
                <span class="hidden sm:inline">{$_("site-home-community-heading")}</span>
                <span class="sm:hidden">{$_("site-home-community-heading-mobile")}</span>
            </h2>
            <a
                href="/comunitate"
                class="text-[14px] sm:text-[15px] font-semibold text-forest dark:text-primary hover:underline shrink-0"
            >
                <span class="hidden sm:inline">{$_("site-home-community-cta")}</span>
                <span class="sm:hidden">{$_("site-home-community-cta-mobile")}</span>
            </a>
        </div>

        <div
            class="flex sm:grid sm:grid-cols-2 lg:grid-cols-4 gap-4 sm:gap-5 overflow-x-auto sm:overflow-visible snap-x snap-mandatory pb-2 sm:pb-0 -mx-6 px-6 sm:mx-0 sm:px-0"
        >
            {#each galleryCards as card}
                <a
                    href={card.href}
                    class="shrink-0 w-[236px] sm:w-auto snap-start relative overflow-hidden rounded-[24px] sm:rounded-[28px] aspect-[3/4] group block bg-sage dark:bg-menu-background"
                >
                    <img
                        src={card.src}
                        alt={card.alt}
                        class="w-full h-full object-cover transition-transform duration-500 group-hover:scale-[1.03]"
                        style:object-position={card.position}
                        loading="lazy"
                        decoding="async"
                    />
                    <div
                        class="absolute inset-0 bg-gradient-to-t from-black/70 via-black/15 to-transparent"
                        aria-hidden="true"
                    ></div>
                    <div class="absolute inset-x-0 bottom-0 p-5 text-white">
                        <p class="text-[16px] sm:text-[17px] font-bold leading-snug">
                            {card.title}
                        </p>
                        {#if card.caption}
                            <p class="mt-0.5 text-[12.5px] text-white/80 line-clamp-1">
                                {card.caption}
                            </p>
                        {/if}
                    </div>
                </a>
            {/each}
        </div>
    </section>

    <!-- Dark App CTA -->
    <AppCta></AppCta>

    <!-- FAQ -->
    <HomeFaq></HomeFaq>
</main>

<style>
    .hero-search-input::-webkit-search-cancel-button {
        -webkit-appearance: none;
        appearance: none;
    }
</style>
