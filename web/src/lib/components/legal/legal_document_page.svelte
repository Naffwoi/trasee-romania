<script lang="ts">
    import { isLegalPlaceholder, type LegalDocument } from "#lib/util/consent_util.ts";
    import { sanitizeHTML } from "#lib/util/sanitize_html.ts";
    import { marked } from "marked";
    import { _ } from "svelte-i18n";

    let {
        legal,
        fallbackTitle,
        otherHref,
        otherLabel,
    }: {
        legal: LegalDocument;
        fallbackTitle: string;
        otherHref: string;
        otherLabel: string;
    } = $props();

    let pageTitle = $derived(legal.title?.trim() || fallbackTitle);
    let isPlaceholder = $derived(isLegalPlaceholder(legal.body_md));
    let renderedHtml = $derived(
        isPlaceholder
            ? ""
            : sanitizeHTML(marked.parse(legal.body_md ?? "", { async: false })),
    );
</script>

<svelte:head>
    <title>{pageTitle} | hiiko</title>
</svelte:head>

<main class="max-w-3xl mx-auto px-4 py-10 space-y-6">
    <div class="flex flex-wrap items-center justify-between gap-3 border-b border-input-border pb-4">
        <h1 class="text-3xl font-bold">{pageTitle}</h1>
        <span
            class="inline-flex items-center rounded-full border border-input-border px-3 py-1 text-xs font-medium text-gray-500"
        >
            v{legal.version}
        </span>
    </div>

    {#if isPlaceholder}
        <div
            role="status"
            class="rounded-lg border border-amber-400/60 bg-amber-50 dark:bg-amber-950/30 px-4 py-3 text-sm text-amber-900 dark:text-amber-200"
        >
            {$_("legal-draft-placeholder")}
        </div>
    {:else}
        <article class="prose dark:prose-invert max-w-none">
            {@html renderedHtml}
        </article>
    {/if}

    <div class="pt-6 border-t border-input-border flex items-center gap-6 text-sm">
        <a href={otherHref} class="text-blue-500 underline">{otherLabel}</a>
        <a href="/" class="text-blue-500 underline">{$_("legal-back-home")}</a>
    </div>
</main>
