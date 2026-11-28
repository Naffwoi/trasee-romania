<script lang="ts">
    import { page } from "$app/state";
    import MetaTags from "#lib/components/base/meta_tags.svelte";
    import GroupSheet from "#lib/components/navigation/group_sheet.svelte";
    import TrailInfoPanel from "#lib/components/trail/trail_info_panel.svelte";
    import {
        connectLiveStream,
        fetchTrailLiveSummary,
        mergeReportIntoList,
        mergeSosIntoList,
        normalizeGroupCode,
        subscribeWebPushIfSupported,
        type LiveStreamHandle,
        type SosAlertDto,
        type TrailReportDto,
    } from "#lib/live/live_client.ts";
    import {
        activeGroupBusy,
        activeGroupSession,
        createSharedGroup,
        groupSheetInitialCode,
        groupSheetOpen,
        groupSheetTrailId,
        groupSheetTrailName,
        joinSharedGroup,
        leaveSharedGroup,
        openSharedGroupSheet,
        restoreSharedGroupSession,
    } from "#lib/stores/group_store.ts";
    import { currentUser } from "#lib/stores/user_store.ts";
    import { getFileURL } from "#lib/util/file_util.ts";
    import "photoswipe/style.css";
    import { onDestroy, onMount, untrack } from "svelte";
    import { _ } from "svelte-i18n";

    let { data } = $props();

    const trail = $state(untrack(() => data.trail));

    let activeHikers30m = $state<number>(0);
    let liveReports = $state<TrailReportDto[]>([]);
    let liveSosAlerts = $state<SosAlertDto[]>([]);
    let liveLoading = $state(true);

    let streamHandle: LiveStreamHandle | null = null;
    let summaryPollTimer: ReturnType<typeof setInterval> | null = null;

    const navigateHref = $derived.by(() => {
        const share = page.url.searchParams.get("share");
        const base = `/map/trail/${page.params.handle}/${trail.id ?? page.params.id}/navigate`;
        return share ? `${base}?share=${encodeURIComponent(share)}` : base;
    });

    function requestIosCompassPermissionFromStartTap() {
        try {
            if (typeof DeviceOrientationEvent !== "undefined") {
                const req = (
                    DeviceOrientationEvent as unknown as {
                        requestPermission?: () => Promise<string>;
                    }
                ).requestPermission;
                if (typeof req === "function") {
                    void req.call(DeviceOrientationEvent).catch(() => {});
                }
            }
            if (
                typeof Notification !== "undefined" &&
                Notification.permission === "granted"
            ) {
                void subscribeWebPushIfSupported(
                    trail.lat ?? null,
                    trail.lon ?? null,
                    trail.id,
                    { requestPermission: false },
                );
            }
        } catch {
            // Non-blocking best-effort iOS compass unlock on user tap
        }
    }

    async function loadLiveSummary() {
        if (!trail.id) return;
        const sum = await fetchTrailLiveSummary(trail.id, {
            lat: trail.lat ?? null,
            lon: trail.lon ?? null,
        });
        if (sum) {
            activeHikers30m = sum.activeHikers30m;
            liveReports = sum.reports;
            liveSosAlerts = sum.sosAlerts;
        }
        liveLoading = false;
    }

    onMount(() => {
        void loadLiveSummary();
        const urlGroupCode = normalizeGroupCode(page.url.searchParams.get("group"));
        if (urlGroupCode) {
            openSharedGroupSheet({
                trailId: trail.id,
                trailName: trail.name,
                joinCode: urlGroupCode,
            });
        } else {
            void restoreSharedGroupSession(trail.id);
        }

        summaryPollTimer = setInterval(() => {
            if (typeof document === "undefined" || document.visibilityState === "visible") {
                void loadLiveSummary();
            }
        }, 60_000);

        if (trail.id) {
            streamHandle = connectLiveStream({
                trailId: trail.id,
                lat: trail.lat ?? null,
                lon: trail.lon ?? null,
                callbacks: {
                    onReportUpdate: (rep) => {
                        liveReports = mergeReportIntoList(liveReports, rep);
                    },
                    onSosUpdate: (sos) => {
                        liveSosAlerts = mergeSosIntoList(liveSosAlerts, sos);
                    },
                },
            });
        }
    });

    onDestroy(() => {
        if (summaryPollTimer) {
            clearInterval(summaryPollTimer);
            summaryPollTimer = null;
        }
        streamHandle?.close();
        streamHandle = null;
    });
</script>

<MetaTags
    title={`${data.trail.name} | ${$_("trail", { values: { n: 1 } })} | hiiko`}
    openGraph={{
        title: data.trail.name,
        description: data.trail.description,
        url: page.url.origin + page.url.pathname,
        type: "article",
        article: {
            publishedTime: data.trail.created,
            modifiedTime: data.trail.updated,
            authors: [
                `${page.url.origin}/profile/@${data.trail.expand?.author?.preferred_username ?? ""}`,
            ],
            tags: [...new Set(data.trail.expand?.tags?.map((t) => t.name) ?? [])],
        },
        images: data.trail.photos
            .filter((p) => !p.endsWith(".svg"))
            .map((p) => ({
                url: page.url.origin + getFileURL(data.trail, p),
            })),
    }}
></MetaTags>

<main class="w-full bg-white dark:bg-background">
    <div class="max-w-[1440px] mx-auto px-4 sm:px-8 lg:px-[88px] pt-6 pb-16">
        <TrailInfoPanel
            handle={page.params.handle!}
            initTrail={trail}
            mode="overview"
            activeTab={parseInt(page.url.searchParams.get("t") ?? "0")}
            {navigateHref}
            {activeHikers30m}
            {liveLoading}
            onStartNavigate={requestIosCompassPermissionFromStartTap}
            onOpenGroup={() =>
                openSharedGroupSheet({
                    trailId: trail.id,
                    trailName: trail.name,
                })}
        />
    </div>
</main>

<GroupSheet
    bind:open={$groupSheetOpen}
    groupSession={$activeGroupSession}
    busy={$activeGroupBusy}
    initialDisplayName={$currentUser?.preferred_username || $currentUser?.username || ""}
    initialTrailName={$groupSheetTrailName || trail.name}
    initialJoinCode={$groupSheetInitialCode}
    onCreateGroup={(name) => void createSharedGroup(name, $groupSheetTrailId ?? trail.id)}
    onJoinGroup={(code, name) => void joinSharedGroup(code, name, $groupSheetTrailId ?? trail.id)}
    onLeaveGroup={() => void leaveSharedGroup()}
/>
