<script lang="ts">
    import { page } from "$app/state";
    import { _, locale } from "svelte-i18n";

    function t(key: string, fallback: string): string {
        return $locale ? $_(key, { default: fallback }) : fallback;
    }

    const copy = $derived.by(() => {
        if (page.status === 404) {
            return {
                title: t("site-error-404-title", "Nu am găsit pagina"),
                body: t("site-error-404-body", "Linkul poate fi vechi sau scris greșit."),
            };
        }
        if (page.status === 403) {
            return {
                title: t("site-error-403-title", "Acces restricționat"),
                body: t("site-error-403-body", "Nu ai permisiunea să vezi această pagină."),
            };
        }
        if (page.status === 422 && page.error?.message) {
            return {
                title: t("site-error-500-title", "A apărut o eroare"),
                body: page.error.message,
            };
        }
        return {
            title: t("site-error-500-title", "A apărut o eroare"),
            body: t("site-error-500-body", "Ceva nu a mers cum trebuie. Încearcă din nou."),
        };
    });
</script>

<svelte:head>
    <title>{copy.title} | hiiko</title>
</svelte:head>

<main class="min-h-[calc(100dvh-160px)] flex items-center justify-center px-6 py-16 bg-background text-content">
    <div class="max-w-md w-full text-center space-y-6">
        <div class="mx-auto w-24 h-24 rounded-[28px] bg-mint dark:bg-secondary-hover flex items-center justify-center shadow-xs">
            <img
                src="/svgs/logo_mark_light.svg"
                alt="hiiko"
                class="w-16 h-16 rounded-2xl"
            />
        </div>

        <div class="space-y-2.5">
            <span class="inline-flex items-center rounded-full bg-mint dark:bg-secondary-hover text-forest dark:text-primary px-3 py-1 text-xs font-bold tabular-nums">
                {page.status}
            </span>
            <h1 class="text-3xl sm:text-4xl font-extrabold tracking-[-0.02em] text-ink dark:text-content">
                {copy.title}
            </h1>
            <p class="text-base text-text-muted dark:text-content/75 leading-relaxed">
                {copy.body}
            </p>
        </div>

        <div class="flex flex-col sm:flex-row items-center justify-center gap-4 pt-2">
            <a
                href="/map"
                class="h-13 px-7 rounded-full bg-forest hover:bg-forest-hover text-white font-bold text-sm inline-flex items-center justify-center transition-colors"
            >
                {t("site-error-back-map", "Înapoi la hartă")}
            </a>
            <a
                href="/"
                class="text-sm font-semibold text-forest dark:text-primary hover:underline px-3 py-2"
            >
                {t("site-error-home", "Acasă")}
            </a>
        </div>

        {#if page.error?.originURL}
            <p class="pt-2">
                <a
                    class="text-sm font-semibold text-forest dark:text-primary hover:underline"
                    href={page.error.originURL}
                    rel="noreferrer"
                >
                    {t("site-error-original-instance", "Vezi pe instanța originală")}
                </a>
            </p>
        {/if}
    </div>
</main>
