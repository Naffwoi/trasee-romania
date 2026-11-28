<script lang="ts">
    import type { Trail, TrailPhotoCredit } from "#lib/models/trail.ts";
    import { isVideoURL } from "#lib/util/file_util.ts";
    import {
        cleanMassifLabel,
        isIllustrativeCredit,
        isPexelsCredit,
        isUnsplashCredit,
        resolveTrailHeaderPhotos,
        withUnsplashUtm,
    } from "#lib/util/photo_credit_util.ts";
    import { safeCreditHref } from "#lib/util/safe_credit_href.ts";
    import { tick } from "svelte";
    import { _, locale } from "svelte-i18n";
    import EmptyStatePhotos from "../../empty_states/empty_state_photos.svelte";
    import type PhotoGalleryType from "../../photo_gallery.svelte";

    interface Props {
        trail: Trail;
        mode?: "overview" | "map" | "list";
        variant?: "header" | "gallery";
        onback?: () => void;
    }

    let {
        trail,
        mode = "map",
        variant = "header",
        onback,
    }: Props = $props();

    let gallery: PhotoGalleryType | undefined = $state();
    let PhotoGalleryComponent = $state<typeof PhotoGalleryType | null>(null);

    const isEn = $derived(($locale ?? "ro").toLowerCase().startsWith("en"));

    const galleryPhotos = $derived(resolveTrailHeaderPhotos(trail, [], ""));
    const galleryThumbPhotos = $derived(resolveTrailHeaderPhotos(trail, [], "600x0"));
    const heroPhotos = $derived(galleryThumbPhotos.slice(0, 5));
    const hasTrailPhotos = $derived(galleryPhotos.length > 0);
    const validPhotoCredits = $derived(
        Array.isArray(trail.photo_credits)
            ? trail.photo_credits.filter(
                  (c): c is TrailPhotoCredit => Boolean(c) && typeof c === "object",
              )
            : [],
    );
    const primaryPhotoCredit = $derived.by(() => {
        if (!validPhotoCredits.length) return undefined;
        const primaryFile = trail.photos?.[0];
        if (primaryFile) {
            const matched = validPhotoCredits.find(
                (c) => typeof c.file === "string" && c.file.length > 0 && c.file === primaryFile,
            );
            if (matched) return matched;
        }
        return validPhotoCredits[0];
    });
    const primaryIllustrativeLabel = $derived.by(() => {
        if (!isIllustrativeCredit(primaryPhotoCredit)) return "";
        const massif = cleanMassifLabel(trail.location);
        return massif
            ? $_("photo-credit-illustrative", { values: { massif } })
            : $_("photo-credit-illustrative-generic");
    });

    function allPhotosLabel(count: number): string {
        if (isEn) {
            return count === 1 ? "View photo" : `All ${count} photos`;
        }
        if (count === 1) return "Vezi poza";
        const mod = count % 100;
        const prep = count >= 20 && (mod === 0 || mod >= 20) ? " de" : "";
        return `Toate cele ${count}${prep} poze`;
    }

    const CREDIT_AUTHOR_SENTINEL = "\u0000";

    function splitPlatformCredit(
        templateWithSentinel: string,
        platformName: string,
    ): { beforeAuthor: string; between: string; afterPlatform: string } | null {
        const authorIdx = templateWithSentinel.indexOf(CREDIT_AUTHOR_SENTINEL);
        if (authorIdx === -1) return null;
        const beforeAuthor = templateWithSentinel.slice(0, authorIdx);
        const afterAuthor = templateWithSentinel.slice(authorIdx + CREDIT_AUTHOR_SENTINEL.length);
        const platformIdx = afterAuthor.indexOf(platformName);
        if (platformIdx === -1) return null;
        return {
            beforeAuthor,
            between: afterAuthor.slice(0, platformIdx),
            afterPlatform: afterAuthor.slice(platformIdx + platformName.length),
        };
    }

    export async function openPhotoGallery(idx: number) {
        if (!hasTrailPhotos) return;
        if (!PhotoGalleryComponent) {
            const mod = await import("../../photo_gallery.svelte");
            PhotoGalleryComponent = mod.default;
            await tick();
        }
        gallery?.openGallery(idx);
    }
</script>

{#snippet photoCreditItems(credits: TrailPhotoCredit[])}
    {#each credits as c}
        {@const author = typeof c.author === "string" ? c.author.trim() : ""}
        {@const sourceHref = withUnsplashUtm(c.source_url)}
        {@const authorHref = withUnsplashUtm(c.author_url) ?? sourceHref}
        {@const licenseHref = safeCreditHref(c.license_url)}
        {@const license = typeof c.license === "string" ? c.license.trim() : ""}
        {@const sourceName = typeof c.source_name === "string" ? c.source_name.trim() : ""}
        {@const notice = typeof c.notice === "string" ? c.notice.trim() : ""}
        {@const isUnsplash = isUnsplashCredit(c)}
        {@const isPexels = !isUnsplash && isPexelsCredit(c)}
        <div class="space-y-0.5">
            <p>
                {#if isUnsplash && author}
                    {@const parts = splitPlatformCredit(
                        $_("photo-credit-on-unsplash", { values: { author: CREDIT_AUTHOR_SENTINEL } }),
                        "Unsplash",
                    )}
                    {@const platformHref = sourceHref ?? withUnsplashUtm("https://unsplash.com/")}
                    {#if parts}
                        {parts.beforeAuthor}{#if authorHref}<a
                                class="underline"
                                href={authorHref}
                                rel="noopener noreferrer nofollow"
                                target="_blank">{author}</a
                            >{:else}{author}{/if}{parts.between}{#if platformHref}<a
                                class="underline"
                                href={platformHref}
                                rel="noopener noreferrer nofollow"
                                target="_blank">Unsplash</a
                            >{:else}Unsplash{/if}{parts.afterPlatform}
                    {:else}
                        {$_("photo-credit-on-unsplash", { values: { author } })}
                    {/if}
                    {#if license}
                        {" · "}{#if licenseHref}<a
                                class="underline"
                                href={licenseHref}
                                rel="noopener noreferrer nofollow"
                                target="_blank">{license}</a
                            >{:else}{license}{/if}
                    {/if}
                {:else if isPexels && author}
                    {@const parts = splitPlatformCredit(
                        $_("photo-credit-on-pexels", { values: { author: CREDIT_AUTHOR_SENTINEL } }),
                        "Pexels",
                    )}
                    {@const platformHref = sourceHref ?? safeCreditHref("https://www.pexels.com/")}
                    {#if parts}
                        {parts.beforeAuthor}{#if authorHref}<a
                                class="underline"
                                href={authorHref}
                                rel="noopener noreferrer nofollow"
                                target="_blank">{author}</a
                            >{:else}{author}{/if}{parts.between}{#if platformHref}<a
                                class="underline"
                                href={platformHref}
                                rel="noopener noreferrer nofollow"
                                target="_blank">Pexels</a
                            >{:else}Pexels{/if}{parts.afterPlatform}
                    {:else}
                        {$_("photo-credit-on-pexels", { values: { author } })}
                    {/if}
                    {#if license}
                        {" · "}{#if licenseHref}<a
                                class="underline"
                                href={licenseHref}
                                rel="noopener noreferrer nofollow"
                                target="_blank">{license}</a
                            >{:else}{license}{/if}
                    {/if}
                {:else}
                    {$_("photo-credit")}: {#if authorHref}<a
                            class="underline"
                            href={authorHref}
                            rel="noopener noreferrer nofollow"
                            target="_blank">{author}</a
                        >{:else}{author}{/if}{#if license}
                        {" · "}{#if licenseHref}<a
                                class="underline"
                                href={licenseHref}
                                rel="noopener noreferrer nofollow"
                                target="_blank">{license}</a
                            >{:else}{license}{/if}{/if}{#if sourceName && (sourceHref && sourceHref !== authorHref)}
                        {" · "}<a
                            class="underline"
                            href={sourceHref}
                            rel="noopener noreferrer nofollow"
                            target="_blank">{sourceName}</a
                        >{:else if sourceName && !license}
                        {" · "}{sourceName}{/if}
                {/if}
            </p>
            {#if notice}
                <p class="text-[11px] text-text-muted dark:text-content/60">{notice}</p>
            {/if}
        </div>
    {/each}
{/snippet}

{#snippet heroTile(photo: string, idx: number, extraClass: string)}
    {#if isVideoURL(photo)}
        <!-- svelte-ignore a11y_media_has_caption -->
        <video
            class="object-cover h-full w-full cursor-pointer {extraClass}"
            onclick={() => void openPhotoGallery(idx)}
            loop
            src={galleryPhotos[idx] ?? photo}
        ></video>
    {:else}
        <button
            type="button"
            onclick={() => void openPhotoGallery(idx)}
            class="block h-full w-full overflow-hidden cursor-pointer group focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-forest {extraClass}"
            aria-label={trail.name}
        >
            <img
                class="object-cover h-full w-full transition-transform duration-300 group-hover:scale-[1.02]"
                src={photo}
                alt={`${trail.name} — ${idx + 1}`}
            />
        </button>
    {/if}
{/snippet}

{#if PhotoGalleryComponent}
    <PhotoGalleryComponent
        photos={galleryPhotos}
        bind:this={gallery}
    ></PhotoGalleryComponent>
{/if}

{#if variant === "header"}
    <section class="relative">
        <div class="relative {mode === 'list' ? 'rounded-t-2xl' : 'rounded-[28px]'} overflow-hidden">
            {#if mode === "list" && onback}
                <button
                    type="button"
                    aria-label={$_("back")}
                    class="bg-ink/60 text-white rounded-full w-10 h-10 hover:bg-ink/80 transition-colors top-4 left-4 absolute z-10 flex items-center justify-center"
                    onclick={onback}
                >
                    <svg class="w-4 h-4" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
                        <path d="m15 18-6-6 6-6" />
                    </svg>
                </button>
            {/if}

            {#if primaryIllustrativeLabel && hasTrailPhotos}
                <span
                    data-testid="trail-illustrative-pill"
                    class="pointer-events-none absolute bottom-4 left-4 z-10 inline-flex items-center rounded-full bg-ink/75 px-3 py-1 text-xs font-medium text-white backdrop-blur-sm"
                >
                    {primaryIllustrativeLabel}
                </span>
            {/if}

            {#if heroPhotos.length === 0}
                <!-- hiiko relief SVG illustration (never navy logo) -->
                <div
                    data-testid="trail-photo-relief-fallback"
                    class="relative w-full {mode === 'list' ? 'h-56' : 'h-[240px] sm:h-[320px]'} bg-[#EEF2EC] dark:bg-secondary-hover flex items-center justify-center overflow-hidden"
                >
                    <svg
                        viewBox="0 0 1200 360"
                        preserveAspectRatio="xMidYMid slice"
                        class="w-full h-full"
                        aria-hidden="true"
                    >
                        <rect width="1200" height="360" fill="#EEF2EC" />
                        <path d="M0 240 Q 220 180 420 225 T 860 200 T 1200 230 L 1200 360 L 0 360 Z" fill="#DDE9DF" />
                        <path d="M0 275 Q 180 230 390 260 T 760 245 T 1200 265 L 1200 360 L 0 360 Z" fill="#CFE0D2" />
                        <path d="M0 190 C 160 150, 290 215, 480 175 C 670 135, 860 210, 1200 165" fill="none" stroke="#4A9183" stroke-opacity="0.28" stroke-width="2" />
                        <path d="M0 220 C 190 175, 340 245, 530 200 C 740 155, 920 235, 1200 190" fill="none" stroke="#1F5A4E" stroke-opacity="0.22" stroke-width="1.5" stroke-dasharray="6 6" />
                        <path d="M350 285 L 490 135 Q 500 124 510 135 L 595 225 L 675 120 Q 686 108 697 120 L 840 285 Z" fill="#1F5A4E" fill-opacity="0.14" />
                        <path d="M405 255 L 498 145 L 570 218 L 682 128 L 785 255" fill="none" stroke="#1F5A4E" stroke-width="3.5" stroke-linecap="round" stroke-linejoin="round" stroke-opacity="0.65" />
                        <circle cx="965" cy="86" r="24" fill="#FFFFFF" fill-opacity="0.7" />
                    </svg>
                    <span class="absolute bottom-4 left-5 rounded-full bg-white/90 dark:bg-menu-background/90 px-3.5 py-1.5 text-xs font-semibold text-text-secondary dark:text-content/80 border border-border dark:border-input-border">
                        {isEn ? "No trail photos yet" : "Încă nu sunt poze pe acest traseu"}
                    </span>
                </div>
            {:else if heroPhotos.length === 1}
                <div class="w-full {mode === 'list' ? 'h-64' : 'h-[280px] sm:h-[390px]'}">
                    {@render heroTile(heroPhotos[0], 0, "")}
                </div>
            {:else if heroPhotos.length === 2}
                <div class="grid grid-cols-1 sm:grid-cols-2 gap-2 {mode === 'list' ? 'h-64' : 'h-[280px] sm:h-[390px]'}">
                    {@render heroTile(heroPhotos[0], 0, "")}
                    {@render heroTile(heroPhotos[1], 1, "hidden sm:block")}
                </div>
            {:else if heroPhotos.length === 3}
                <div class="grid grid-cols-1 sm:grid-cols-[1.1fr_1fr] gap-2 {mode === 'list' ? 'h-64' : 'h-[280px] sm:h-[390px]'}">
                    {@render heroTile(heroPhotos[0], 0, "")}
                    <div class="hidden sm:grid grid-rows-2 gap-2 h-full min-h-0">
                        {@render heroTile(heroPhotos[1], 1, "")}
                        {@render heroTile(heroPhotos[2], 2, "")}
                    </div>
                </div>
            {:else if heroPhotos.length === 4}
                <div class="grid grid-cols-1 sm:grid-cols-[1.1fr_1fr] gap-2 {mode === 'list' ? 'h-64' : 'h-[280px] sm:h-[390px]'}">
                    {@render heroTile(heroPhotos[0], 0, "")}
                    <div class="hidden sm:grid grid-rows-2 gap-2 h-full min-h-0">
                        {@render heroTile(heroPhotos[1], 1, "")}
                        <div class="grid grid-cols-2 gap-2 h-full min-h-0">
                            {@render heroTile(heroPhotos[2], 2, "")}
                            {@render heroTile(heroPhotos[3], 3, "")}
                        </div>
                    </div>
                </div>
            {:else}
                <!-- 1 + 4 canvas photo grid -->
                <div class="grid grid-cols-1 sm:grid-cols-[1.05fr_1fr] gap-2 {mode === 'list' ? 'h-64' : 'h-[280px] sm:h-[390px]'}">
                    {@render heroTile(heroPhotos[0], 0, "")}
                    <div class="hidden sm:grid grid-cols-2 grid-rows-2 gap-2 h-full min-h-0">
                        {@render heroTile(heroPhotos[1], 1, "")}
                        {@render heroTile(heroPhotos[2], 2, "")}
                        {@render heroTile(heroPhotos[3], 3, "")}
                        {@render heroTile(heroPhotos[4], 4, "")}
                    </div>
                </div>
            {/if}

            {#if hasTrailPhotos}
                <button
                    type="button"
                    data-testid="trail-all-photos-pill"
                    onclick={() => void openPhotoGallery(0)}
                    class="absolute bottom-4 right-4 z-10 inline-flex items-center gap-2 rounded-full bg-white hover:bg-sage text-ink dark:bg-menu-background dark:text-content px-4 py-2 text-xs font-bold shadow-md border border-border/80 dark:border-input-border cursor-pointer transition-colors"
                >
                    <svg class="w-3.5 h-3.5" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
                        <rect x="3" y="3" width="7" height="7" rx="1" />
                        <rect x="14" y="3" width="7" height="7" rx="1" />
                        <rect x="14" y="14" width="7" height="7" rx="1" />
                        <rect x="3" y="14" width="7" height="7" rx="1" />
                    </svg>
                    <span>{allPhotosLabel(galleryPhotos.length)}</span>
                </button>
            {/if}
        </div>
        {#if validPhotoCredits.length}
            <div class="pt-2 text-xs text-text-muted dark:text-content/65 space-y-0.5 {mode === 'list' ? 'px-4' : ''}">
                {@render photoCreditItems(validPhotoCredits)}
            </div>
        {/if}
    </section>
{:else}
    {#if galleryThumbPhotos.length}
        <div
            id="photo-gallery"
            class="grid grid-cols-1 {mode == 'overview'
                ? 'sm:grid-cols-2 md:grid-cols-3'
                : ''} gap-4"
        >
            {#each galleryThumbPhotos as photo, i}
                <!-- svelte-ignore a11y_click_events_have_key_events -->
                <!-- svelte-ignore a11y_no_noninteractive_element_interactions -->
                {#if isVideoURL(photo)}
                    <!-- svelte-ignore a11y_media_has_caption -->
                    <video
                        controls={false}
                        loop
                        class="rounded-2xl cursor-pointer hover:scale-[1.02] transition-transform"
                        onclick={() => void openPhotoGallery(i)}
                        onmouseenter={(e) => (e.target as HTMLVideoElement).play()}
                        onmouseleave={(e) => (e.target as HTMLVideoElement).pause()}
                        src={galleryPhotos[i] ?? photo}
                    ></video>
                {:else}
                    <img
                        class="rounded-2xl cursor-pointer hover:scale-[1.02] transition-transform"
                        onclick={() => void openPhotoGallery(i)}
                        src={photo}
                        alt={`${trail.name} — ${i + 1}`}
                    />
                {/if}
            {/each}
        </div>
        {#if validPhotoCredits.length}
            <div class="mt-3 text-xs text-text-muted dark:text-content/65 space-y-1">
                {@render photoCreditItems(validPhotoCredits)}
            </div>
        {/if}
    {:else}
        <EmptyStatePhotos></EmptyStatePhotos>
    {/if}
{/if}
