<script lang="ts">
    import { browser } from "$app/env";
    import type { Comment, TrailCondition } from "#lib/models/comment.ts";
    import { show_toast } from "#lib/stores/toast_store.svelte.ts";
    import {
        comments,
        comments_create,
        comments_delete,
        comments_index,
        comments_update,
    } from "#lib/stores/comment_store.ts";
    import { currentUser } from "#lib/stores/user_store.ts";
    import { getFileURL } from "#lib/util/file_util.ts";
    import { formatDecimal } from "#lib/util/format_util.ts";
    import { onMount, untrack } from "svelte";
    import { _, locale } from "svelte-i18n";
    import Button from "../../base/button.svelte";
    import Editor from "../../base/lazy_editor.svelte";
    import SkeletonNotificationCard from "../../base/skeleton_notification_card.svelte";
    import CommentCard from "../../comment/comment_card.svelte";

    interface Props {
        trailId: string;
        handle: string;
        active?: boolean;
        onSummaryChange?: (summary: { averageRating: number; ratedCount: number; totalCount: number }) => void;
    }

    let { trailId, handle, active = true, onSummaryChange }: Props = $props();

    const isEn = $derived(($locale ?? "ro").toLowerCase().startsWith("en"));

    let newComment: Comment = $state({
        text: "",
        author: "",
        trail: untrack(() => `${handle}/${trailId}`),
    });

    let commentsLoading: boolean = $state(false);
    let commentCreateLoading: boolean = $state(false);
    let composerOpen: boolean = $state(false);
    let activeFilter = $state<"newest" | "rated">("newest");

    const CONDITION_LABELS: Record<TrailCondition, { ro: string; en: string }> = {
        marcaj_bun: { ro: "Marcaj bun", en: "Clear blazes" },
        marcaj_sters: { ro: "Marcaj șters", en: "Faded blazes" },
        noroi: { ro: "Noroi", en: "Mud" },
        gheata: { ro: "Gheață", en: "Ice" },
        zapada: { ro: "Zăpadă", en: "Snow" },
        copac_cazut: { ro: "Copac căzut", en: "Fallen tree" },
        izvorul_curge: { ro: "Izvorul curge", en: "Spring flowing" },
        aglomerat: { ro: "Aglomerat", en: "Crowded" },
        liniste: { ro: "Liniște", en: "Quiet" },
    };

    const ratedComments = $derived(
        $comments.filter((c) => typeof c.rating === "number" && c.rating >= 1 && c.rating <= 5),
    );

    const hasFullRatingSummary = $derived(ratedComments.length >= 3);

    const averageRating = $derived.by(() => {
        if (!ratedComments.length) return 0;
        const sum = ratedComments.reduce((acc, c) => acc + (c.rating ?? 0), 0);
        return sum / ratedComments.length;
    });

    const ratingBuckets = $derived.by(() => {
        const counts = [0, 0, 0, 0, 0];
        for (const c of ratedComments) {
            const star = Math.min(5, Math.max(1, Math.round(c.rating ?? 0)));
            counts[5 - star] += 1;
        }
        return [5, 4, 3, 2, 1].map((star, idx) => ({
            star,
            count: counts[idx],
            pct: ratedComments.length > 0 ? Math.round((counts[idx] / ratedComments.length) * 100) : 0,
        }));
    });

    const conditionSummary = $derived.by(() => {
        const counts = new Map<TrailCondition, number>();
        for (const c of $comments) {
            for (const cond of c.conditions ?? []) {
                counts.set(cond, (counts.get(cond) ?? 0) + 1);
            }
        }
        return [...counts.entries()]
            .sort((a, b) => b[1] - a[1])
            .slice(0, 6)
            .map(([key, count]) => ({
                key,
                label: isEn ? CONDITION_LABELS[key]?.en ?? key : CONDITION_LABELS[key]?.ro ?? key,
                count,
            }));
    });

    const visibleComments = $derived(
        activeFilter === "rated"
            ? ratedComments
            : $comments,
    );

    $effect(() => {
        onSummaryChange?.({
            averageRating,
            ratedCount: ratedComments.length,
            totalCount: $comments.length,
        });
    });

    async function fetchComments() {
        if (!trailId) return;
        commentsLoading = true;
        try {
            await comments_index(trailId);
        } catch {
            // Best-effort load; avoid noisy toast on public SSR/guest page
        } finally {
            commentsLoading = false;
        }
    }

    async function createComment() {
        if (!$currentUser || !trailId) {
            return;
        }
        commentCreateLoading = true;
        newComment.author = $currentUser.actor;
        newComment.trail = trailId;

        try {
            const c = await comments_create(newComment);
            newComment.text = "";
            composerOpen = false;
            comments.set([c, ...$comments]);
        } catch {
            show_toast({
                icon: "close",
                type: "error",
                text: $_("error-posting-comment"),
            });
        } finally {
            commentCreateLoading = false;
        }
    }

    async function editComment(data: { comment: Comment; text: string }) {
        data.comment.text = data.text;
        await comments_update(data.comment);
    }

    async function deleteComment(comment: Comment) {
        await comments_delete(comment);
        comments.set($comments.filter((c) => c.id !== comment.id));
    }

    onMount(() => {
        if (browser && active && trailId) {
            void fetchComments();
        }
    });
</script>

<section
    id="reviews"
    data-testid="trail-reviews-section"
    class={!commentsLoading && !hasFullRatingSummary && visibleComments.length === 0 && !$currentUser
        ? "space-y-3"
        : "space-y-5"}
>
    <div class="flex flex-wrap items-baseline justify-between gap-2">
        <h2 class="text-2xl font-extrabold tracking-[-0.02em] text-ink dark:text-content">
            {isEn ? "What hikers say" : "Ce zic drumeții"}
        </h2>
        {#if !hasFullRatingSummary && $comments.length > 0}
            <span class="text-xs font-medium text-text-muted dark:text-content/65 tabular-nums">
                {$comments.length} {isEn ? "comments" : ($comments.length === 1 ? "comentariu" : "comentarii")}
            </span>
        {/if}
    </div>

    {#if !commentsLoading && !hasFullRatingSummary && visibleComments.length === 0 && !$currentUser}
        <div class="flex items-center justify-between gap-3">
            <p class="text-sm text-text-muted dark:text-content/65">
                {isEn
                    ? "No hiker notes yet on this trail."
                    : "Încă nu sunt impresii de la drumeți pentru acest traseu."}
            </p>
            <a
                href="/login"
                class="shrink-0 whitespace-nowrap rounded-full border border-border-strong dark:border-input-border bg-white dark:bg-menu-background hover:bg-sage px-4 py-2 text-xs font-bold text-ink dark:text-content transition-colors"
            >
                {isEn ? "Sign in to comment" : "Intră în cont pentru a scrie"}
            </a>
        </div>
    {:else}
        {#if hasFullRatingSummary}
            <div
                data-testid="trail-rating-summary"
                class="rounded-2xl bg-sage dark:bg-menu-background border border-border/70 dark:border-input-border p-5 grid grid-cols-1 sm:grid-cols-[auto_1fr_auto] gap-6 items-center"
            >
                <div>
                    <div class="text-4xl font-extrabold tracking-tight text-ink dark:text-content tabular-nums leading-none">
                        {formatDecimal(averageRating, { maxDecimals: 1, locale: isEn ? "en" : "ro" })}
                    </div>
                    <div class="flex items-center gap-0.5 mt-2 text-ink dark:text-content" aria-hidden="true">
                        {#each [1, 2, 3, 4, 5] as star}
                            <svg class="w-3.5 h-3.5 {star <= Math.round(averageRating) ? 'fill-current' : 'fill-border dark:fill-input-border'}" viewBox="0 0 24 24">
                                <path d="M12 2l3.09 6.26L22 9.27l-5 4.87 1.18 6.88L12 17.77l-6.18 3.25L7 14.14 2 9.27l6.91-1.01L12 2z" />
                            </svg>
                        {/each}
                    </div>
                    <div class="text-xs text-text-muted dark:text-content/65 mt-1 tabular-nums">
                        {ratedComments.length} {isEn ? "reviews" : "recenzii"}
                    </div>
                </div>

                <div class="space-y-1.5 min-w-[160px]">
                    {#each ratingBuckets as bucket}
                        <div class="flex items-center gap-2 text-xs text-text-muted dark:text-content/70 tabular-nums">
                            <span class="w-3 text-right font-semibold">{bucket.star}</span>
                            <div class="flex-1 h-1.5 rounded-full bg-border dark:bg-input-border overflow-hidden">
                                <div
                                    class="h-full rounded-full bg-forest dark:bg-primary"
                                    style={`width: ${bucket.pct}%`}
                                ></div>
                            </div>
                        </div>
                    {/each}
                </div>

                {#if conditionSummary.length > 0}
                    <div class="space-y-2">
                        <div class="text-xs font-bold text-ink dark:text-content">
                            {isEn ? "Trail conditions" : "Pe potecă acum"}
                        </div>
                        <div class="flex flex-wrap gap-1.5">
                            {#each conditionSummary as cond}
                                <span class="rounded-full bg-white dark:bg-secondary-hover border border-border dark:border-input-border px-2.5 py-1 text-xs font-semibold text-ink dark:text-content tabular-nums">
                                    {cond.label} · {cond.count}
                                </span>
                            {/each}
                        </div>
                    </div>
                {/if}
            </div>
        {/if}

        <div class="flex flex-wrap items-center justify-between gap-3">
            {#if hasFullRatingSummary}
                <div class="flex items-center gap-2">
                    <button
                        type="button"
                        onclick={() => (activeFilter = "newest")}
                        class="rounded-full px-4 py-1.5 text-xs font-bold transition-colors cursor-pointer {activeFilter === 'newest'
                            ? 'bg-ink text-white dark:bg-primary dark:text-ink'
                            : 'bg-white dark:bg-menu-background border border-border dark:border-input-border text-ink dark:text-content hover:bg-sage'}"
                    >
                        {isEn ? "Newest" : "Cele mai noi"}
                    </button>
                    <button
                        type="button"
                        onclick={() => (activeFilter = "rated")}
                        class="rounded-full px-4 py-1.5 text-xs font-bold transition-colors cursor-pointer {activeFilter === 'rated'
                            ? 'bg-ink text-white dark:bg-primary dark:text-ink'
                            : 'bg-white dark:bg-menu-background border border-border dark:border-input-border text-ink dark:text-content hover:bg-sage'}"
                    >
                        {isEn ? "With rating" : "Cu stele"}
                    </button>
                </div>
            {:else}
                <div></div>
            {/if}

            {#if $currentUser}
                <button
                    type="button"
                    onclick={() => (composerOpen = !composerOpen)}
                    class="rounded-full border border-border-strong dark:border-input-border bg-white dark:bg-menu-background hover:bg-sage px-4 py-2 text-xs font-bold text-ink dark:text-content transition-colors cursor-pointer"
                >
                    {composerOpen
                        ? (isEn ? "Cancel" : "Renunță")
                        : (isEn ? "Write a comment" : "Scrie un comentariu")}
                </button>
            {:else}
                <a
                    href="/login"
                    class="rounded-full border border-border-strong dark:border-input-border bg-white dark:bg-menu-background hover:bg-sage px-4 py-2 text-xs font-bold text-ink dark:text-content transition-colors"
                >
                    {isEn ? "Sign in to comment" : "Intră în cont pentru a scrie"}
                </a>
            {/if}
        </div>

        {#if $currentUser && (composerOpen || ($comments.length === 0 && !commentsLoading))}
            <div class="rounded-2xl border border-border dark:border-input-border bg-white dark:bg-menu-background p-4 space-y-3">
                <div class="flex items-start gap-3">
                    <img
                        class="rounded-full w-9 h-9 object-cover shrink-0"
                        src={getFileURL(
                            $currentUser,
                            $currentUser.avatar,
                            "100x100",
                        ) || "/svgs/logo_mark_light.svg"}
                        alt="avatar"
                    />
                    <div class="flex-1 min-w-0">
                        <Editor
                            bind:value={newComment.text}
                            extraClasses="min-h-24 max-w-full"
                            placeholder={isEn ? "Share trail conditions or tips..." : "Cum a fost poteca? Lasă un mesaj pentru ceilalți drumeți..."}
                        ></Editor>
                    </div>
                </div>
                <div class="flex justify-end">
                    <Button
                        onclick={createComment}
                        loading={commentCreateLoading}
                        primary={true}
                        disabled={commentCreateLoading || newComment.text.trim().length === 0}
                    >
                        {isEn ? "Post" : "Publică"}
                    </Button>
                </div>
            </div>
        {/if}

        {#if commentsLoading}
            <div class="space-y-3">
                {#each { length: 2 } as _}
                    <SkeletonNotificationCard></SkeletonNotificationCard>
                {/each}
            </div>
        {:else if visibleComments.length === 0}
            <p class="text-sm text-text-muted dark:text-content/65">
                {isEn
                    ? "No hiker notes yet on this trail."
                    : "Încă nu sunt impresii de la drumeți pentru acest traseu."}
            </p>
        {:else}
            <ul class="divide-y divide-border dark:divide-input-border">
                {#each visibleComments as comment (comment.id ?? comment.created)}
                    <li class="py-4 first:pt-1">
                        <CommentCard
                            {comment}
                            mode={comment.author == $currentUser?.actor ? "edit" : "show"}
                            ondelete={deleteComment}
                            onedit={editComment}
                        ></CommentCard>
                    </li>
                {/each}
            </ul>
        {/if}
    {/if}
</section>
