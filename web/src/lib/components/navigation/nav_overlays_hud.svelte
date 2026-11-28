<script lang="ts">
    import SlopeLegendPill from "#lib/components/map/slope_legend_pill.svelte";
    import SolarTimeScrubber from "#lib/components/map/solar_time_scrubber.svelte";
    import GroupSheet from "#lib/components/navigation/group_sheet.svelte";
    import PeakFinderSheet from "#lib/components/navigation/peak_finder_sheet.svelte";
    import type {
        GroupMemberDto,
        GroupSessionDto,
        SosAlertDto,
    } from "#lib/live/live_client.ts";
    import type {
        HorizonPanorama,
        NavTrackPoint,
        OfflinePeakFinder,
    } from "#lib/navigation/index.ts";
    import { _ } from "svelte-i18n";

    interface Props {
        floatingBottomPx: number;
        pushSupported: boolean;
        pushSubscribed: boolean;
        myActiveSos: SosAlertDto | null;
        sosModalOpen: boolean;
        groupSheetOpen: boolean;
        reportSheetOpen: boolean;
        peakFinderOpen: boolean;
        groupSession: GroupSessionDto | null;
        groupMembers: GroupMemberDto[];
        groupBusy: boolean;
        savedGroupName: string;
        liveUserPos: { lat: number; lon: number } | null;
        activePoints: NavTrackPoint[];
        is3D: boolean;
        isFollowing: boolean;
        forwardAlongTrackM: number;
        activeOverlays: { avalancheSlope: boolean; solarShadows: boolean };
        simulatedTimeMs: number | null;
        currentPanorama: HorizonPanorama | null;
        deviceHeading: number | null;
        peakFinder: OfflinePeakFinder;
        onEnableWebPush: () => void;
        onOpenSosModal: () => void;
        onOpenPeakFinder: () => void;
        onTogglePitch: () => void;
        onRecenter: () => void;
        onCreateGroup: (name: string) => Promise<void>;
        onJoinGroup: (code: string, name: string) => Promise<void>;
        onLeaveGroup: () => Promise<void>;
        onFocusGroupMember: (member: GroupMemberDto) => void;
        onSolarTimeChange: (nextMs: number) => void;
        onSelectPeakOnMap: (peak: { lat: number; lon: number }) => void;
    }

    let {
        floatingBottomPx,
        pushSupported,
        pushSubscribed,
        myActiveSos,
        sosModalOpen = $bindable(),
        groupSheetOpen = $bindable(),
        reportSheetOpen = $bindable(),
        peakFinderOpen = $bindable(),
        groupSession,
        groupMembers,
        groupBusy,
        savedGroupName,
        liveUserPos,
        activePoints,
        is3D,
        isFollowing,
        forwardAlongTrackM,
        activeOverlays,
        simulatedTimeMs,
        currentPanorama,
        deviceHeading,
        peakFinder,
        onEnableWebPush,
        onOpenSosModal,
        onOpenPeakFinder,
        onTogglePitch,
        onRecenter,
        onCreateGroup,
        onJoinGroup,
        onLeaveGroup,
        onFocusGroupMember,
        onSolarTimeChange,
        onSelectPeakOnMap,
    }: Props = $props();
</script>

<!-- Floating Left Controls: Secondary Navigation Tools (Peak Finder, Group, Report, 3D, Recenter, Push) -->
<div
    class="fixed left-3 z-40 flex flex-col items-start gap-2 pointer-events-none transition-all duration-200"
    style="bottom: calc({floatingBottomPx}px + env(safe-area-inset-bottom, 0px));"
>
    {#if pushSupported && !pushSubscribed}
        <button
            type="button"
            data-testid="nav-push-bell-btn"
            onclick={onEnableWebPush}
            title="Activează notificările SOS pe o rază de 5 km"
            aria-label="Activează notificările SOS"
            class="pointer-events-auto h-10 w-10 rounded-full bg-menu-background/95 backdrop-blur-md text-ink dark:text-content border border-border dark:border-input-border shadow-md flex items-center justify-center hover:bg-sage dark:hover:bg-secondary-hover cursor-pointer transition-colors"
        >
            <svg class="w-4 h-4" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
                <path d="M6 8a6 6 0 0 1 12 0c0 7 3 9 3 9H3s3-2 3-9" />
                <path d="M10.3 21a1.94 1.94 0 0 0 3.4 0" />
            </svg>
        </button>
    {/if}

    <button
        type="button"
        data-testid="nav-peak-finder-btn"
        onclick={onOpenPeakFinder}
        aria-label="Ce vârf văd în față?"
        title="Ce vârf văd în față?"
        class="pointer-events-auto h-10 w-10 rounded-full bg-menu-background/95 backdrop-blur-md hover:bg-sage dark:hover:bg-secondary-hover text-ink dark:text-content border border-border dark:border-input-border shadow-md flex items-center justify-center cursor-pointer transition-colors"
    >
        <svg class="w-4 h-4" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
            <path d="m8 3 4 8 5-5 5 15H2L8 3z" />
        </svg>
    </button>

    <button
        type="button"
        data-testid="nav-group-btn"
        onclick={() => (groupSheetOpen = true)}
        aria-label="Grup Live"
        title="Grup Live"
        class="pointer-events-auto relative h-10 w-10 rounded-full bg-menu-background/95 backdrop-blur-md hover:bg-sage dark:hover:bg-secondary-hover text-ink dark:text-content border border-border dark:border-input-border shadow-md flex items-center justify-center cursor-pointer transition-colors"
    >
        <svg class="w-4 h-4" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
            <path d="M16 21v-2a4 4 0 0 0-4-4H6a4 4 0 0 0-4 4v2" />
            <circle cx="9" cy="7" r="4" />
            <path d="M22 21v-2a4 4 0 0 0-3-3.87" />
            <path d="M16 3.13a4 4 0 0 1 0 7.75" />
        </svg>
        {#if groupMembers.length > 1}
            <span
                data-testid="nav-group-count-badge"
                class="absolute -top-1 -right-1 min-w-[18px] h-[18px] px-1 rounded-full bg-ink text-white text-[10px] font-extrabold flex items-center justify-center border border-white"
            >
                {groupMembers.length}
            </span>
        {/if}
    </button>

    <button
        type="button"
        data-testid="nav-waze-report-btn"
        onclick={() => (reportSheetOpen = true)}
        aria-label="Raportează pe potecă"
        title="Raportează pe potecă"
        class="pointer-events-auto relative h-10 w-10 rounded-full bg-menu-background/95 backdrop-blur-md hover:bg-sage dark:hover:bg-secondary-hover text-ink dark:text-content border border-border dark:border-input-border shadow-md flex items-center justify-center cursor-pointer transition-colors"
    >
        <svg class="w-4 h-4" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
            <path d="M20 10c0 6-8 12-8 12s-8-6-8-12a8 8 0 0 1 16 0Z" />
            <circle cx="12" cy="10" r="3" />
        </svg>
    </button>

    <button
        type="button"
        data-testid="nav-pitch-toggle"
        aria-pressed={is3D}
        aria-label={is3D
            ? $_("nav-switch-2d", { default: "2D" })
            : $_("nav-switch-3d", { default: "3D" })}
        onclick={onTogglePitch}
        class="pointer-events-auto h-10 px-3 rounded-full bg-menu-background/95 backdrop-blur-md text-ink dark:text-content border border-border dark:border-input-border shadow-md text-xs font-bold flex items-center gap-1.5 hover:bg-sage dark:hover:bg-secondary-hover cursor-pointer transition-colors"
    >
        <span>{is3D ? $_("nav-switch-3d", { default: "3D" }) : $_("nav-switch-2d", { default: "2D" })}</span>
    </button>

    {#if !isFollowing}
        <button
            type="button"
            data-testid="nav-recenter-btn"
            onclick={onRecenter}
            class="pointer-events-auto h-10 px-3.5 rounded-full bg-menu-background/95 backdrop-blur-md hover:bg-sage dark:hover:bg-secondary-hover text-ink dark:text-content border border-border dark:border-input-border shadow-md text-xs font-bold flex items-center gap-1.5 cursor-pointer transition-colors"
        >
            <svg class="w-3.5 h-3.5" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
                <circle cx="12" cy="12" r="3" />
                <path d="M12 2v3" />
                <path d="M12 19v3" />
                <path d="M2 12h3" />
                <path d="M19 12h3" />
            </svg>
            <span>{$_("nav-recenter", { default: "Recentrează" })}</span>
        </button>
    {/if}
</div>

<!-- Prominent Bottom-Right 62px Round SOS Button (W09NavigareWeb canvas, visible for guests too) -->
<div
    class="fixed right-4 z-40 pointer-events-none transition-all duration-200"
    style="bottom: calc({floatingBottomPx}px + env(safe-area-inset-bottom, 0px));"
>
    <button
        type="button"
        data-testid="nav-sos-btn"
        aria-label="SOS Urgență"
        title="SOS Urgență"
        onclick={onOpenSosModal}
        class={`pointer-events-auto w-[62px] h-[62px] rounded-full bg-sos hover:bg-sos/90 text-white font-extrabold text-sm tracking-wide shadow-[0_6px_20px_rgba(182,47,36,0.4)] flex items-center justify-center cursor-pointer transition-transform active:scale-95 ${
            myActiveSos ? "ring-4 ring-white/80 animate-pulse" : ""
        }`}
    >
        SOS
    </button>
</div>

<GroupSheet
    bind:open={groupSheetOpen}
    {groupSession}
    busy={groupBusy}
    initialDisplayName={savedGroupName}
    selfLat={liveUserPos?.lat ?? null}
    selfLon={liveUserPos?.lon ?? null}
    selfAlongTrackM={forwardAlongTrackM}
    {onCreateGroup}
    {onJoinGroup}
    {onLeaveGroup}
    onFocusMember={onFocusGroupMember}
/>

{#if activeOverlays.avalancheSlope || activeOverlays.solarShadows}
    <div
        class="fixed left-3 z-35 flex flex-col gap-2 pointer-events-none"
        style="top: var(--nav-top-offset, calc(12.25rem + env(safe-area-inset-top, 0px)));"
    >
        {#if activeOverlays.avalancheSlope}
            <SlopeLegendPill />
        {/if}
        {#if activeOverlays.solarShadows}
            <SolarTimeScrubber
                lat={liveUserPos?.lat ?? activePoints[0]?.lat ?? 45.44}
                lon={liveUserPos?.lon ?? activePoints[0]?.lon ?? 25.45}
                simulatedTimeMs={simulatedTimeMs ?? Date.now()}
                onChange={onSolarTimeChange}
            />
        {/if}
    </div>
{/if}

<PeakFinderSheet
    bind:open={peakFinderOpen}
    panorama={currentPanorama}
    compassHeadingDeg={deviceHeading}
    finder={peakFinder}
    nowMs={simulatedTimeMs ?? Date.now()}
    onClose={() => (peakFinderOpen = false)}
    {onSelectPeakOnMap}
/>
