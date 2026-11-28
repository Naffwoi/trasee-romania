<script lang="ts">
    import {
        SOS_REASON_META,
        type SosAlertDto,
        type SosReason,
    } from "#lib/live/live_client.ts";
    import {
        formatRoPhoneDisplay,
        resolveNearestSalvamont,
        type SalvamontPoint,
    } from "#lib/emergency/salvamont_resolver.ts";
    import type { GsmSignalRecommendation } from "#lib/emergency/gsm_viewshed.ts";
    import type { DemTileGrid } from "#lib/navigation/dem_tile_grid.ts";
    import { haversineMeters } from "#lib/navigation/index.ts";
    import type { DirectRescueRouteResult } from "#lib/navigation/off_trail_router.ts";
    import { formatDistance } from "#lib/util/format_util.ts";
    import { formatSosLastSeen } from "#lib/live/sos_last_seen.ts";
    import { attemptResolveSos, runSosSend } from "#lib/emergency/sos_actions.ts";
    import RescueCoordinatesAndSignalCard from "./rescue_coordinates_and_signal_card.svelte";
    import SosInlineError from "./sos_inline_error.svelte";

    interface Props {
        modalOpen?: boolean;
        myActiveSos: SosAlertDto | null;
        nearbySos: SosAlertDto | null;
        userLat?: number | null;
        userLon?: number | null;
        userEle?: number | null;
        userAccuracy?: number | null;
        demGrid?: Pick<DemTileGrid, "sampleElevation"> | null;
        trailPoints?: ReadonlyArray<{ lat: number; lon: number; distanceM?: number }>;
        alongTrackM?: number;
        onShowSignalTarget?: (rec: GsmSignalRecommendation) => void;
        activeRescueRoute?: DirectRescueRouteResult | null;
        activeRescueSosId?: string | null;
        submitting?: boolean;
        onTriggerSos?: (payload: {
            reason: SosReason;
            message: string;
            requesterName: string;
        }) => Promise<boolean> | boolean;
        onResolveMySos?: () => Promise<boolean> | boolean;
        onRespondSos?: (sos: SosAlertDto) => Promise<void> | void;
        onCancelRespondSos?: (sos: SosAlertDto) => Promise<void> | void;
        onRouteToSalvamont?: (point: SalvamontPoint) => void;
    }

    let {
        modalOpen = $bindable(false),
        myActiveSos,
        nearbySos,
        userLat = null,
        userLon = null,
        userEle = null,
        userAccuracy = null,
        demGrid = null,
        trailPoints = [],
        alongTrackM = 0,
        onShowSignalTarget,
        activeRescueRoute = null,
        activeRescueSosId = null,
        submitting = false,
        onTriggerSos,
        onResolveMySos,
        onRespondSos,
        onCancelRespondSos,
        onRouteToSalvamont,
    }: Props = $props();

    const salvamontRes = $derived(
        userLat !== null && userLon !== null && Number.isFinite(userLat) && Number.isFinite(userLon)
            ? resolveNearestSalvamont(userLat, userLon, { userEle, locale: "ro" })
            : null,
    );

    let selectedReason = $state<SosReason>("lost");
    let message = $state("");
    let sendError = $state(false);
    let resolveError = $state(false);

    $effect(() => {
        if (!modalOpen) sendError = false;
    });
    $effect(() => {
        if (!myActiveSos) resolveError = false;
    });

    const reasons: SosReason[] = ["lost", "injury", "exhaustion", "other"];
    const SHORT_REASON_RO: Record<SosReason, string> = {
        lost: "Rătăcit",
        injury: "Accidentare",
        exhaustion: "Epuizat",
        other: "Altul",
    };

    const mySosStatusText = $derived.by(() => {
        if (!myActiveSos) return "";
        const count = myActiveSos.responderCount;
        if (count <= 0) {
            return "SOS Activ · Alertă trimisă în zonă";
        }
        const peopleLabel =
            count === 1 ? "1 persoană vine spre tine" : `${count} persoane vin spre tine`;
        if (
            myActiveSos.nearestDistanceM !== null &&
            myActiveSos.nearestDistanceM > 0
        ) {
            const distLabel = formatDistance(Math.round(myActiveSos.nearestDistanceM), {
                compact: true,
            });
            const etaMin = Math.max(
                1,
                Math.round((myActiveSos.nearestEtaSec ?? 60) / 60),
            );
            return `SOS Activ · ${peopleLabel} · cel mai aproape la ${distLabel} (~${etaMin} min)`;
        }
        return `SOS Activ · ${peopleLabel}`;
    });

    let nowMs = $state(Date.now());
    $effect(() => {
        const timer = setInterval(() => (nowMs = Date.now()), 30_000);
        return () => clearInterval(timer);
    });
    const nearbyLastSeen = $derived(
        nearbySos ? formatSosLastSeen(nearbySos.lastSeenAt, nowMs) : null,
    );

    const nearbyMetrics = $derived.by(() => {
        if (!nearbySos) {
            return { distM: null as number | null, climbM: 0, etaMin: null as number | null };
        }
        if (activeRescueRoute && activeRescueSosId === nearbySos.id) {
            return {
                distM: activeRescueRoute.distanceM,
                climbM: Math.max(0, Math.round(activeRescueRoute.ascentM)),
                etaMin: Math.max(1, Math.round(activeRescueRoute.estimatedSeconds / 60)),
            };
        }
        const distM =
            userLat !== null &&
            userLon !== null &&
            Number.isFinite(userLat) &&
            Number.isFinite(userLon)
                ? haversineMeters(userLat, userLon, nearbySos.lat, nearbySos.lon)
                : null;
        const climbM =
            userEle !== null && Number.isFinite(userEle) && Number.isFinite(nearbySos.ele)
                ? Math.max(0, Math.round(nearbySos.ele - userEle))
                : 0;
        return { distM, climbM, etaMin: null };
    });

    const isRespondingToNearby = $derived(
        Boolean(
            nearbySos &&
                (nearbySos.amResponding || activeRescueSosId === nearbySos.id),
        ),
    );

    async function handleSendSos() {
        if (submitting) return;
        sendError = false;
        const { ok } = await runSosSend(onTriggerSos, {
            reason: selectedReason,
            message: message.trim().slice(0, 200),
            requesterName: "",
        });
        if (ok) {
            message = "";
            modalOpen = false;
        } else {
            sendError = true;
        }
    }

    async function handleResolveSos() {
        resolveError = false;
        const ok = await attemptResolveSos(onResolveMySos);
        if (!ok) resolveError = true;
    }
</script>

{#if myActiveSos}
    <div
        data-testid="my-active-sos-bar"
        class="bg-sos text-white rounded-2xl shadow-xl p-3 border border-white/25 pointer-events-auto"
        role="status"
    >
        <div class="flex items-center justify-between gap-2.5 flex-wrap">
            <div class="min-w-0 flex-1">
                <p class="text-xs font-extrabold leading-snug">
                    {mySosStatusText}
                </p>
                <div class="mt-0.5 flex items-center gap-2 text-[11px] text-white/90 flex-wrap">
                    <a href="tel:112" class="underline font-bold text-white">112</a>
                    <span>·</span>
                    <a href="tel:+40725826668" class="underline font-bold text-white">0-SALVAMONT</a>
                    {#if salvamontRes?.activeServices[0]}
                        <span>·</span>
                        <a
                            href={`tel:${salvamontRes.activeServices[0].service.primaryPhone}`}
                            class="underline font-bold text-white"
                        >
                            {salvamontRes.activeServices[0].service.shortName}
                        </a>
                    {/if}
                </div>
            </div>
            <button
                type="button"
                data-testid="sos-resolve-btn"
                disabled={submitting}
                onclick={handleResolveSos}
                class="px-3 py-1.5 rounded-full bg-white text-danger-text hover:bg-danger-bg font-extrabold text-xs cursor-pointer shadow-sm shrink-0"
            >
                Oprește SOS
            </button>
        </div>
        {#if resolveError}
            <div class="mt-2">
                <SosInlineError kind="resolve" testid="sos-resolve-error" />
            </div>
        {/if}
    </div>
{/if}

{#if nearbySos && !nearbySos.isMine}
    {@const rMeta = SOS_REASON_META[nearbySos.reason] ?? SOS_REASON_META.other}
    <div
        data-testid="sos-rescue-banner"
        data-sos-id={nearbySos.id}
        class="bg-sos text-white rounded-2xl shadow-2xl p-3 border-2 border-white/40 pointer-events-auto"
        role="alert"
    >
        <div class="flex flex-wrap items-center gap-1.5">
            <span class="px-2 py-0.5 rounded-full bg-black/25 text-[11px] font-extrabold uppercase">
                SOS în apropiere
            </span>
            <span class="text-xs font-extrabold">
                {rMeta.emoji} {rMeta.labelRo}
            </span>
        </div>

        <div class="mt-1 flex flex-wrap items-center gap-2 text-xs font-bold tabular-nums text-white/95">
            {#if nearbyMetrics.distM !== null}
                <span>{formatDistance(Math.round(nearbyMetrics.distM), { compact: true })}</span>
            {/if}
            <span>+{nearbyMetrics.climbM}m</span>
            {#if nearbyMetrics.etaMin !== null}
                <span>~{nearbyMetrics.etaMin} min</span>
            {/if}
        </div>

        {#if nearbyLastSeen}
            <p
                data-testid="sos-last-seen"
                data-stale={nearbyLastSeen.stale}
                class="mt-1 inline-block text-xs rounded-lg px-2 py-0.5 {nearbyLastSeen.stale
                    ? 'bg-danger-bg text-danger-text font-extrabold'
                    : 'text-white/90 font-semibold'}"
            >
                {nearbyLastSeen.text}
            </p>
        {/if}

        {#if nearbySos.message}
            <p class="mt-1 text-xs text-white/95 bg-black/15 rounded-lg px-2.5 py-1 line-clamp-2">
                „{nearbySos.message}”
            </p>
        {/if}

        <div class="mt-2 flex flex-wrap items-center gap-2">
            {#if !isRespondingToNearby}
                <button
                    type="button"
                    data-testid="sos-respond-btn"
                    disabled={submitting}
                    onclick={() => onRespondSos?.(nearbySos)}
                    class="flex-1 py-2 px-4 rounded-full bg-white text-danger-text hover:bg-danger-bg font-extrabold text-xs shadow-md cursor-pointer text-center"
                >
                    Pot să vin să ajut
                </button>
            {:else}
                <span class="inline-flex items-center gap-1.5 px-3 py-1.5 rounded-full bg-forest text-white text-xs font-extrabold shadow-sm">
                    <span>Rută DEM activă spre victimă</span>
                </span>
                <button
                    type="button"
                    data-testid="sos-cancel-respond-btn"
                    disabled={submitting}
                    onclick={() => onCancelRespondSos?.(nearbySos)}
                    class="px-3 py-1.5 rounded-full bg-black/25 hover:bg-black/35 text-white text-xs font-semibold cursor-pointer"
                >
                    Oprește
                </button>
            {/if}
        </div>
    </div>
{/if}

{#if modalOpen}
    <div
        data-testid="sos-modal"
        class="fixed inset-0 z-50 flex items-end sm:items-center justify-center bg-black/55 backdrop-blur-xs p-0 sm:p-4 pointer-events-auto"
        role="dialog"
        aria-modal="true"
        aria-label="SOS"
    >
        <button
            type="button"
            aria-label="Închide"
            class="fixed inset-0 w-full h-full cursor-default"
            onclick={() => (modalOpen = false)}
        ></button>

        <div
            style="padding-bottom: calc(1rem + env(safe-area-inset-bottom, 0px));"
            class="relative z-10 w-full max-w-sm max-h-[90dvh] overflow-y-auto bg-menu-background text-content rounded-t-3xl sm:rounded-3xl shadow-2xl border border-sos/40 px-4 pt-3"
        >
            <div class="w-10 h-1 rounded-full bg-content/20 mx-auto mb-2.5"></div>

            <div class="flex items-center justify-between gap-2 mb-3">
                <h2 class="text-sm font-extrabold text-sos dark:text-record">
                    SOS Urgență
                </h2>
                <button
                    type="button"
                    aria-label="Închide"
                    onclick={() => (modalOpen = false)}
                    class="w-7 h-7 rounded-full bg-content/[0.08] hover:bg-secondary-hover flex items-center justify-center text-xs cursor-pointer"
                >
                    <svg class="w-3.5 h-3.5" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
                        <path d="M18 6 6 18" />
                        <path d="m6 6 12 12" />
                    </svg>
                </button>
            </div>

            <div class="grid grid-cols-2 gap-2 mb-3">
                <a
                    href="tel:112"
                    data-testid="sos-call-112"
                    class="py-2.5 px-3 rounded-full bg-sos hover:bg-sos/90 text-white font-extrabold text-xs flex items-center justify-center gap-1.5 shadow-sm"
                >
                    <svg class="w-3.5 h-3.5" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
                        <path d="M22 16.92v3a2 2 0 0 1-2.18 2 19.79 19.79 0 0 1-8.63-3.07 19.5 19.5 0 0 1-6-6 19.79 19.79 0 0 1-3.07-8.67A2 2 0 0 1 4.11 2h3a2 2 0 0 1 2 1.72 12.84 12.84 0 0 0 .7 2.81 2 2 0 0 1-.45 2.11L8.09 9.91a16 16 0 0 0 6 6l1.27-1.27a2 2 0 0 1 2.11-.45 12.84 12.84 0 0 0 2.81.7A2 2 0 0 1 22 16.92z" />
                    </svg>
                    <span>112</span>
                </a>
                <a
                    href="tel:+40725826668"
                    data-testid="sos-call-salvamont"
                    class="py-2.5 px-3 rounded-full bg-ink hover:opacity-90 text-white font-extrabold text-xs flex items-center justify-center gap-1.5 shadow-sm"
                >
                    <svg class="w-3.5 h-3.5" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
                        <path d="m8 3 4 8 5-5 5 15H2L8 3z" />
                    </svg>
                    <span>0-SALVAMONT</span>
                </a>
            </div>

            {#if salvamontRes?.isMountainZone && salvamontRes.nearestBases.length > 0}
                {@const primaryBase = salvamontRes.nearestBases[0]}
                <div
                    data-testid="sos-salvamont-nearest-card"
                    class="mb-3 rounded-2xl bg-sage dark:bg-content/[0.04] border border-border dark:border-input-border/60 p-2.5 text-xs space-y-2"
                >
                    <div class="flex items-center justify-between gap-2 flex-wrap">
                        <span class="font-extrabold text-content">
                            {primaryBase.point.name} ({formatDistance(Math.round(primaryBase.distanceM), { compact: true })} {primaryBase.cardinal})
                        </span>
                        {#if salvamontRes.isRidgeBorderZone}
                            <span
                                data-testid="sos-ridge-border-badge"
                                class="px-2 py-0.5 rounded-full bg-mint text-forest dark:bg-secondary-hover dark:text-primary text-[10px] font-bold"
                            >
                                Graniță ({salvamontRes.borderCountyCodes.join(" / ")})
                            </span>
                        {/if}
                    </div>

                    {#if salvamontRes.nearestRefuge && salvamontRes.nearestRefuge.distanceM < primaryBase.distanceM}
                        <p class="text-[11px] text-content/75">
                            Refugiu mai apropiat: <strong>{salvamontRes.nearestRefuge.point.name}</strong> ({formatDistance(Math.round(salvamontRes.nearestRefuge.distanceM), { compact: true })} {salvamontRes.nearestRefuge.cardinal})
                        </p>
                    {/if}

                    <div class="flex flex-wrap gap-1.5">
                        {#each salvamontRes.activeServices as svcEntry (svcEntry.service.id)}
                            <a
                                href={`tel:${svcEntry.service.primaryPhone}`}
                                data-testid={`sos-call-local-${svcEntry.service.id}`}
                                class="px-2.5 py-1.5 rounded-full bg-menu-background border border-input-border/70 text-content font-bold text-[11px] inline-flex items-center gap-1 shadow-2xs"
                            >
                                <span>{svcEntry.service.shortName}: {formatRoPhoneDisplay(svcEntry.service.primaryPhone)}</span>
                            </a>
                        {/each}
                    </div>

                    {#if onRouteToSalvamont}
                        <button
                            type="button"
                            data-testid="sos-route-to-salvamont-btn"
                            onclick={() => {
                                modalOpen = false;
                                onRouteToSalvamont(primaryBase.point);
                            }}
                            class="w-full py-2 px-3 rounded-full bg-ink text-white font-bold text-[11px] cursor-pointer"
                        >
                            Rută pe teren spre {primaryBase.point.name}
                        </button>
                    {/if}
                </div>
            {/if}

            <RescueCoordinatesAndSignalCard
                lat={userLat ?? null}
                lon={userLon ?? null}
                ele={userEle ?? null}
                accuracy={userAccuracy ?? null}
                reasonRo={SHORT_REASON_RO[selectedReason]}
                {demGrid}
                {trailPoints}
                {alongTrackM}
                {onShowSignalTarget}
            />

            <div class="grid grid-cols-4 gap-1.5 mb-2.5">
                {#each reasons as r (r)}
                    {@const meta = SOS_REASON_META[r]}
                    {@const active = selectedReason === r}
                    <button
                        type="button"
                        data-testid={`sos-reason-${r}`}
                        aria-pressed={active}
                        onclick={() => (selectedReason = r)}
                        class={`rounded-xl py-2 px-1 border flex flex-col items-center gap-1 cursor-pointer transition-all ${
                            active
                                ? "border-sos bg-danger-bg dark:bg-sos/20 ring-2 ring-sos/35"
                                : "border-input-border/60 bg-content/[0.03] hover:bg-content/[0.07]"
                        }`}
                    >
                        <span class="text-lg leading-none" aria-hidden="true">
                            {meta.emoji}
                        </span>
                        <span class="text-[11px] font-bold text-content leading-tight">
                            {SHORT_REASON_RO[r]}
                        </span>
                    </button>
                {/each}
            </div>

            <input
                type="text"
                maxlength="200"
                data-testid="sos-message-input"
                bind:value={message}
                placeholder="Detalii scurte (opțional)..."
                class="w-full rounded-full bg-content/[0.05] border border-input-border/60 px-4 py-2.5 text-xs text-content placeholder:text-content/45 focus:outline-none focus:ring-2 focus:ring-sos/35 mb-3"
            />

            {#if sendError}
                <div class="mb-2">
                    <SosInlineError kind="send" testid="sos-send-error" />
                </div>
            {/if}

            <button
                type="button"
                data-testid="sos-submit-btn"
                disabled={submitting}
                onclick={handleSendSos}
                class="w-full py-3 px-4 rounded-full bg-sos hover:bg-sos/90 disabled:opacity-60 text-white font-extrabold text-xs shadow-lg cursor-pointer transition-colors"
            >
                {submitting ? "Se trimite..." : "Trimite SOS în zonă"}
            </button>
        </div>
    </div>
{/if}
