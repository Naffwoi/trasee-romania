<script lang="ts">
    import {
        normalizeBearingDelta,
        type NavManeuver,
        type OffTrailMode,
        type OffTrailRerouteResult,
    } from "#lib/navigation/index.ts";
    import { formatDistance } from "#lib/util/format_util.ts";
    import { _ } from "svelte-i18n";

    interface Props {
        reroute: OffTrailRerouteResult | null;
        offTrailMode?: OffTrailMode;
        onModeChange?: (mode: OffTrailMode) => void;
        currentManeuver: NavManeuver | null;
        nextManeuver: NavManeuver | null;
        distanceToManeuverM: number | null;
        deviceHeading: number | null;
        waitingForGps?: boolean;
        justRejoined?: boolean;
        trailName?: string;
    }

    let {
        reroute,
        currentManeuver,
        nextManeuver,
        distanceToManeuverM,
        deviceHeading,
        waitingForGps = false,
        justRejoined = false,
        trailName = "",
    }: Props = $props();

    type VisualKind = "arrow" | "flag" | "mountain";

    function maneuverVisual(m: NavManeuver | null): { kind: VisualKind; rotateDeg: number } {
        if (!m) return { kind: "arrow", rotateDeg: 0 };
        switch (m.type) {
            case 4:
                return { kind: "flag", rotateDeg: 0 };
            case 9:
                return { kind: "arrow", rotateDeg: 45 };
            case 10:
                return { kind: "arrow", rotateDeg: 90 };
            case 11:
                return { kind: "arrow", rotateDeg: 135 };
            case 14:
                return { kind: "arrow", rotateDeg: -135 };
            case 15:
                return { kind: "arrow", rotateDeg: -90 };
            case 16:
                return { kind: "arrow", rotateDeg: -45 };
            case 8: {
                const lower = m.instruction.toLowerCase();
                if (
                    lower.includes("vârf") ||
                    lower.includes("varf") ||
                    lower.includes("peak") ||
                    lower.includes("summit") ||
                    lower.includes("climb") ||
                    lower.includes("urc") ||
                    lower.includes("cobor") ||
                    lower.includes("descent") ||
                    lower.includes("pant") ||
                    lower.includes("grade")
                ) {
                    return { kind: "mountain", rotateDeg: 0 };
                }
                return { kind: "arrow", rotateDeg: 0 };
            }
            case 1:
            default:
                return { kind: "arrow", rotateDeg: 0 };
        }
    }

    const relativeTurnDeg = $derived(
        reroute
            ? normalizeBearingDelta(deviceHeading ?? 0, reroute.initialBearingDeg)
            : 0,
    );

    const primaryVisual = $derived(maneuverVisual(currentManeuver));
    const secondaryVisual = $derived(maneuverVisual(nextManeuver));

    const formattedManeuverDistance = $derived(
        distanceToManeuverM !== null && Number.isFinite(distanceToManeuverM)
            ? formatDistance(Math.max(0, Math.round(distanceToManeuverM)), { compact: true })
            : null,
    );

    const formattedRejoinDistance = $derived(
        reroute
            ? formatDistance(Math.max(0, Math.round(reroute.distanceM)), { compact: true })
            : null,
    );
</script>

{#if reroute !== null}
    <div
        data-testid="nav-banner"
        data-nav-state="off-trail"
        class="max-w-md mx-auto bg-ink text-white rounded-[20px] shadow-xl border border-white/10 pointer-events-auto overflow-hidden"
        role="region"
        aria-label={$_("nav-off-trail-title", { default: "Off trail" })}
    >
        <div class="px-3.5 py-3 flex items-center gap-3.5">
            <div
                class="w-11 h-11 rounded-[14px] bg-sos text-white flex items-center justify-center shrink-0"
                aria-hidden="true"
            >
                <svg
                    class="w-5 h-5 transition-transform duration-150"
                    style="transform: rotate({relativeTurnDeg}deg)"
                    viewBox="0 0 24 24"
                    fill="none"
                    stroke="currentColor"
                    stroke-width="2.4"
                    stroke-linecap="round"
                    stroke-linejoin="round"
                >
                    <path d="M12 19V5" />
                    <path d="m5 12 7-7 7 7" />
                </svg>
            </div>

            <div class="flex-1 min-w-0">
                <div class="flex flex-wrap items-baseline gap-x-2 gap-y-0.5">
                    <span class="text-base font-extrabold leading-tight tracking-tight text-white tabular-nums">
                        {formattedRejoinDistance} → {$_("nav-to-trail", { default: "potecă" })}
                    </span>
                    {#if reroute.ascentM >= 1}
                        <span class="text-xs font-semibold text-mint tabular-nums">
                            +{Math.round(reroute.ascentM)} m
                        </span>
                    {/if}
                </div>

                <p class="text-xs font-medium text-white/80 leading-snug truncate mt-0.5">
                    {reroute.instruction}
                </p>
            </div>
        </div>
    </div>
{:else}
    <div
        data-testid="nav-banner"
        data-nav-state="on-trail"
        class="max-w-md mx-auto bg-ink text-white rounded-[20px] shadow-xl border border-white/10 pointer-events-auto overflow-hidden"
        role="region"
        aria-label={currentManeuver?.instruction || trailName || "Navigation"}
    >
        <div class="px-3.5 py-3 flex items-center gap-3.5">
            <div
                class="w-11 h-11 rounded-[14px] bg-forest text-white flex items-center justify-center shrink-0"
                aria-hidden="true"
            >
                {#if primaryVisual.kind === "flag"}
                    <svg class="w-5 h-5" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round">
                        <path d="M4 15s1-1 4-1 5 2 8 2 4-1 4-1V3s-1 1-4 1-5-2-8-2-4 1-4 1z" />
                        <line x1="4" x2="4" y1="22" y2="15" />
                    </svg>
                {:else if primaryVisual.kind === "mountain"}
                    <svg class="w-5 h-5" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round">
                        <path d="m8 3 4 8 5-5 5 15H2L8 3z" />
                    </svg>
                {:else}
                    <svg
                        class="w-5 h-5 transition-transform duration-150"
                        style={primaryVisual.rotateDeg
                            ? `transform: rotate(${primaryVisual.rotateDeg}deg)`
                            : undefined}
                        viewBox="0 0 24 24"
                        fill="none"
                        stroke="currentColor"
                        stroke-width="2.4"
                        stroke-linecap="round"
                        stroke-linejoin="round"
                    >
                        <path d="M12 19V5" />
                        <path d="m5 12 7-7 7 7" />
                    </svg>
                {/if}
            </div>

            <div class="flex-1 min-w-0">
                <div class="flex flex-wrap items-center gap-2">
                    {#if formattedManeuverDistance !== null}
                        <span class="text-base font-extrabold leading-tight tracking-tight text-white tabular-nums">
                            {$_("nav-in-distance", {
                                values: { distance: formattedManeuverDistance },
                                default: `in ${formattedManeuverDistance}`,
                            })}
                        </span>
                    {/if}
                    {#if justRejoined}
                        <span
                            data-testid="nav-rejoined-badge"
                            class="inline-flex items-center gap-1 px-2 py-0.5 rounded-full bg-mint text-forest text-[11px] font-bold"
                        >
                            <span>{$_("nav-off-trail-rejoined", { default: "Back on trail" })}</span>
                        </span>
                    {:else if waitingForGps}
                        <span
                            data-testid="nav-waiting-gps-badge"
                            class="inline-flex items-center gap-1 px-2 py-0.5 rounded-full bg-white/15 text-white/85 text-[11px] font-medium"
                        >
                            {$_("nav-waiting-gps", { default: "Waiting for GPS…" })}
                        </span>
                    {/if}
                </div>
                <p class="text-xs font-medium text-white/85 leading-snug line-clamp-1 mt-0.5">
                    {currentManeuver?.instruction || trailName}
                </p>
            </div>
        </div>

        {#if nextManeuver}
            <div
                class="bg-white/[0.06] px-3.5 py-2 flex items-center gap-2 text-xs text-white/80 border-t border-white/10"
            >
                <span class="text-white/65 shrink-0">{$_("nav-then", { default: "Then" })}</span>
                {#if secondaryVisual.kind === "flag"}
                    <svg class="w-3.5 h-3.5 shrink-0" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
                        <path d="M4 15s1-1 4-1 5 2 8 2 4-1 4-1V3s-1 1-4 1-5-2-8-2-4 1-4 1z" />
                        <line x1="4" x2="4" y1="22" y2="15" />
                    </svg>
                {:else if secondaryVisual.kind === "mountain"}
                    <svg class="w-3.5 h-3.5 shrink-0" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
                        <path d="m8 3 4 8 5-5 5 15H2L8 3z" />
                    </svg>
                {:else}
                    <svg
                        class="w-3.5 h-3.5 shrink-0"
                        style={secondaryVisual.rotateDeg
                            ? `transform: rotate(${secondaryVisual.rotateDeg}deg)`
                            : undefined}
                        viewBox="0 0 24 24"
                        fill="none"
                        stroke="currentColor"
                        stroke-width="2.4"
                        stroke-linecap="round"
                        stroke-linejoin="round"
                        aria-hidden="true"
                    >
                        <path d="M12 19V5" />
                        <path d="m5 12 7-7 7 7" />
                    </svg>
                {/if}
                <span class="font-medium truncate">{nextManeuver.instruction}</span>
            </div>
        {/if}
    </div>
{/if}
