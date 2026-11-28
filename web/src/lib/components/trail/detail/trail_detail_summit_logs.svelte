<script lang="ts">
    import { browser } from "$app/env";
    import { SummitLog } from "#lib/models/summit_log.ts";
    import type { Trail } from "#lib/models/trail.ts";
    import {
        summit_logs_create,
        summit_logs_delete,
        summit_logs_index,
        summit_logs_update,
        summitLog,
        summitLogs,
    } from "#lib/stores/summit_log_store.ts";
    import { show_toast } from "#lib/stores/toast_store.svelte.ts";
    import { trails_update } from "#lib/stores/trail_store.ts";
    import { currentUser } from "#lib/stores/user_store.ts";
    import { tick, untrack } from "svelte";
    import { _, locale } from "svelte-i18n";
    import SkeletonTable from "../../base/skeleton_table.svelte";
    import ConfirmModal from "../../confirm_modal.svelte";
    import type SummitLogModalType from "../../summit_log/summit_log_modal.svelte";
    import SummitLogTable from "../../summit_log/summit_log_table.svelte";

    interface Props {
        trail: Trail;
        handle: string;
        active?: boolean;
        autoFetch?: boolean;
        loading?: boolean;
    }

    let {
        trail,
        handle,
        active = true,
        autoFetch = true,
        loading = $bindable(false),
    }: Props = $props();

    const isEn = $derived(($locale ?? "ro").toLowerCase().startsWith("en"));

    let summitLogModal: SummitLogModalType | undefined = $state();
    let SummitLogModalComponent = $state<typeof SummitLogModalType | null>(null);
    let confirmModal: ConfirmModal;
    let markTrailAsCompletedModal: ConfirmModal;
    let summitLogsLoading: boolean = $state(untrack(() => autoFetch && active));

    async function fetchSummitLog() {
        summitLogsLoading = true;
        const trailId = trail.iri ? trail.iri : trail.id;
        try {
            await summit_logs_index({ trail: trailId, category: [] }, handle);
        } catch (e) {
            show_toast({
                type: "error",
                icon: "close",
                text: "Error loading summit logs.",
            });
        } finally {
            summitLogsLoading = false;
        }
    }

    $effect(() => {
        if (browser && autoFetch && active) {
            void fetchSummitLog();
        }
    });

    export async function openModal(currentSummitLog?: SummitLog) {
        currentSummitLog ??= new SummitLog(
            new Date().toISOString().split("T")[0],
        );

        summitLog.set(currentSummitLog);
        if (!SummitLogModalComponent) {
            const mod = await import("../../summit_log/summit_log_modal.svelte");
            SummitLogModalComponent = mod.default;
            await tick();
        }
        summitLogModal?.openModal();
    }

    async function saveSummitLog(log: SummitLog) {
        loading = true;
        if (log.id) {
            let oldLogIndex = $summitLogs.findIndex((l) => l.id === log.id);
            if (oldLogIndex < 0) {
                loading = false;
                return;
            }
            const updatedLog = await summit_logs_update(
                $summitLogs[oldLogIndex],
                log,
            );
            $summitLogs[oldLogIndex] = updatedLog;
        } else {
            log.trail = trail.id;
            const newLog = await summit_logs_create(log);
            summitLogs.set([...$summitLogs, newLog]);
            if (
                $summitLogs.length == 1 &&
                trail.author == $currentUser?.actor &&
                !trail.completed
            ) {
                markTrailAsCompletedModal.openModal();
            }
        }
        loading = false;
    }

    function beforeConfirmModalOpen(currentSummitLog: SummitLog) {
        summitLog.set(currentSummitLog);
        confirmModal.openModal();
    }

    async function deleteSummitLog() {
        await summit_logs_delete($summitLog);
        const newSummitLogList = $summitLogs.filter(
            (l) => l.id !== $summitLog.id,
        );
        summitLogs.set(newSummitLogList);
    }

    async function markTrailAsCompleted() {
        const oldestSummitLogDate = $summitLogs
            .map((log) => log.date)
            .sort()[0];
        const updatedTrail: Trail = {
            ...trail,
            completed: true,
            completed_at: trail.completed_at || oldestSummitLogDate,
        };
        await trails_update(trail, updatedTrail);
    }
</script>

{#if active && ($summitLogs.length > 0 || $currentUser)}
    {#if summitLogsLoading}
        <div class="overflow-x-auto overflow-y-clip pb-3 scroll-x-only min-h-[175px]">
            <SkeletonTable></SkeletonTable>
        </div>
    {:else if $summitLogs.length > 0}
        <div class="overflow-x-auto overflow-y-clip pb-3 scroll-x-only min-h-[175px]">
            <SummitLogTable
                {handle}
                summitLogs={$summitLogs}
                showAuthor
                showRoute
                showPhotos
                showMenu
                onedit={(log) => openModal(log)}
                ondelete={(log) => beforeConfirmModalOpen(log)}
            ></SummitLogTable>
        </div>
    {:else}
        <p class="text-sm text-text-muted dark:text-content/65">
            {isEn
                ? "No summit log entries yet."
                : "Încă nu sunt înregistrări în jurnal pentru acest traseu."}
        </p>
    {/if}
{/if}

{#if SummitLogModalComponent}
    <SummitLogModalComponent
        bind:this={summitLogModal}
        onsave={(log) => saveSummitLog(log)}
    ></SummitLogModalComponent>
{/if}

<ConfirmModal
    id="mark-trail-as-completed-modal"
    title={$_("mark-trail-as-completed")}
    text={$_("mark-trail-as-completed-modal-text")}
    action={$_("yes")}
    deny={$_("no")}
    bind:this={markTrailAsCompletedModal}
    onconfirm={markTrailAsCompleted}
></ConfirmModal>

<ConfirmModal
    id="confirm-summit-log-delete-modal"
    text={$_("delete-summit-log-confirm")}
    bind:this={confirmModal}
    onconfirm={deleteSummitLog}
></ConfirmModal>
