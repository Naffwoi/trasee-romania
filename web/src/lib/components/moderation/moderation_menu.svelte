<script lang="ts">
    import Modal from "#lib/components/base/modal.svelte";
    import ConfirmModal from "#lib/components/confirm_modal.svelte";
    import {
        blockAuthor,
        MODERATION_REASONS,
        reportContent,
        type ModerationReason,
        type ModerationTargetType,
    } from "#lib/stores/moderation_store.ts";
    import { show_toast } from "#lib/stores/toast_store.svelte.ts";
    import { currentUser } from "#lib/stores/user_store.ts";
    import { _ } from "svelte-i18n";

    interface Props {
        targetType: ModerationTargetType;
        targetId: string;
        authorId?: string;
        authorLabel?: string;
        onreported?: () => void;
        onblocked?: (actorId: string) => void;
    }

    const uid = $props.id();

    let {
        targetType,
        targetId,
        authorId = "",
        authorLabel = "",
        onreported,
        onblocked,
    }: Props = $props();

    let menuOpen = $state(false);
    let selectedReason: ModerationReason | "" = $state("");
    let note = $state("");
    let submitting = $state(false);

    let reportModal: Modal | undefined = $state();
    let blockConfirmModal: ConfirmModal | undefined = $state();

    const canBlock = $derived(
        Boolean(authorId && authorId !== $currentUser?.actor),
    );
    const displayName = $derived(authorLabel.trim() || authorId);

    function toggleMenu(e: MouseEvent) {
        e.preventDefault();
        e.stopPropagation();
        menuOpen = !menuOpen;
    }

    function openReportModal(e: MouseEvent) {
        e.preventDefault();
        e.stopPropagation();
        menuOpen = false;
        selectedReason = "";
        note = "";
        reportModal?.openModal();
    }

    function openBlockModal(e: MouseEvent) {
        e.preventDefault();
        e.stopPropagation();
        menuOpen = false;
        blockConfirmModal?.openModal();
    }

    async function submitReport() {
        if (!selectedReason || submitting) return;
        submitting = true;
        const res = await reportContent({
            targetType,
            targetId,
            reason: selectedReason,
            note,
        });
        submitting = false;

        if (res.ok) {
            reportModal?.closeModal();
            show_toast({
                type: "success",
                icon: "check",
                text: $_("moderation.report_sent"),
            });
            onreported?.();
        } else if (res.rateLimited) {
            show_toast({
                type: "warning",
                icon: "clock",
                text: $_("moderation.report_rate_limited"),
            });
        } else {
            show_toast({
                type: "error",
                icon: "exclamation",
                text: $_("moderation.report_error"),
            });
        }
    }

    async function confirmBlock() {
        if (!canBlock) return;
        const ok = await blockAuthor(authorId);
        if (ok) {
            show_toast({
                type: "info",
                icon: "ban",
                text: $_("moderation.blocked_toast", {
                    values: { name: displayName },
                }),
            });
            onblocked?.(authorId);
        } else {
            show_toast({
                type: "error",
                icon: "exclamation",
                text: $_("moderation.block_error"),
            });
        }
    }
</script>

<div class="relative inline-block">
    <button
        type="button"
        class="btn-icon text-gray-500 hover:text-gray-800 dark:hover:text-gray-200"
        aria-label={$_("moderation.more_actions")}
        aria-expanded={menuOpen}
        data-testid="moderation-more-btn"
        onclick={toggleMenu}
    >
        <i class="fa fa-ellipsis"></i>
    </button>

    {#if menuOpen}
        <div
            class="absolute right-0 mt-1 z-30 min-w-48 rounded-lg border border-input-border bg-white dark:bg-gray-900 shadow-lg py-1"
            role="menu"
        >
            <button
                type="button"
                role="menuitem"
                data-testid="moderation-report-btn"
                class="w-full text-left px-3 py-2 text-sm hover:bg-gray-100 dark:hover:bg-gray-800 flex items-center gap-2"
                onclick={openReportModal}
            >
                <i class="fa fa-flag text-xs"></i>
                <span>{$_("moderation.report")}</span>
            </button>
            {#if canBlock}
                <button
                    type="button"
                    role="menuitem"
                    data-testid="moderation-block-btn"
                    class="w-full text-left px-3 py-2 text-sm text-red-600 dark:text-red-400 hover:bg-gray-100 dark:hover:bg-gray-800 flex items-center gap-2"
                    onclick={openBlockModal}
                >
                    <i class="fa fa-ban text-xs"></i>
                    <span>
                        {displayName
                            ? $_("moderation.block_user", {
                                  values: { name: displayName },
                              })
                            : $_("moderation.block_generic")}
                    </span>
                </button>
            {/if}
        </div>
    {/if}
</div>

<Modal
    id={`moderation-report-modal-${uid}`}
    title={$_("moderation.report_title")}
    bind:this={reportModal}
>
    {#snippet content()}
        <p class="text-sm text-gray-500 mb-3">
            {$_("moderation.report_subtitle")}
        </p>
        <div class="space-y-2 mb-4">
            {#each MODERATION_REASONS as reason}
                <label class="flex items-center gap-2 text-sm cursor-pointer">
                    <input
                        type="radio"
                        name={`moderation-reason-${uid}`}
                        value={reason}
                        bind:group={selectedReason}
                        disabled={submitting}
                    />
                    <span>{$_(`moderation.reason_${reason}`)}</span>
                </label>
            {/each}
        </div>
        <textarea
            class="w-full rounded-md border border-input-border p-2 text-sm bg-transparent"
            rows="2"
            maxlength="500"
            placeholder={$_("moderation.report_note_hint")}
            bind:value={note}
            disabled={submitting}
        ></textarea>
    {/snippet}
    {#snippet footer()}
        <div class="flex items-center gap-3">
            <button
                type="button"
                class="btn-secondary"
                onclick={() => reportModal?.closeModal()}
            >
                {$_("moderation.cancel")}
            </button>
            <button
                type="button"
                class="btn-primary"
                data-testid="moderation-report-submit"
                disabled={!selectedReason || submitting}
                onclick={submitReport}
            >
                {$_("moderation.report_submit")}
            </button>
        </div>
    {/snippet}
</Modal>

{#if canBlock}
    <ConfirmModal
        id={`moderation-block-modal-${uid}`}
        title={$_("moderation.block_confirm_title", {
            values: { name: displayName },
        })}
        text={$_("moderation.block_confirm_body", {
            values: { name: displayName },
        })}
        action="moderation.block_confirm_action"
        deny="moderation.cancel"
        bind:this={blockConfirmModal}
        onconfirm={confirmBlock}
    />
{/if}
