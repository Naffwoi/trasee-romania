<script lang="ts">
	import type { AppIllustrationVariant } from "#lib/components/app_page/app_feature_illustrations.svelte";
	import AppFeatureRow from "#lib/components/app_page/app_feature_row.svelte";
	import AppHero from "#lib/components/app_page/app_hero.svelte";
	import AppCta from "#lib/components/marketing/app_cta.svelte";
	import { _ } from "svelte-i18n";

	const rows: Array<{
		id: string;
		variant: AppIllustrationVariant;
		reverse: boolean;
		eyebrowKey: string;
		titleKey: string;
		bodyKey: string;
		bulletKeys: readonly [string, string, string];
	}> = [
		{
			id: "maps",
			variant: "offline",
			reverse: false,
			eyebrowKey: "site-app-row-1-eyebrow",
			titleKey: "site-app-row-1-title",
			bodyKey: "site-app-row-1-body",
			bulletKeys: ["site-app-row-1-b1", "site-app-row-1-b2", "site-app-row-1-b3"],
		},
		{
			id: "nav",
			variant: "nav",
			reverse: true,
			eyebrowKey: "site-app-row-2-eyebrow",
			titleKey: "site-app-row-2-title",
			bodyKey: "site-app-row-2-body",
			bulletKeys: ["site-app-row-2-b1", "site-app-row-2-b2", "site-app-row-2-b3"],
		},
		{
			id: "group",
			variant: "group",
			reverse: false,
			eyebrowKey: "site-app-row-3-eyebrow",
			titleKey: "site-app-row-3-title",
			bodyKey: "site-app-row-3-body",
			bulletKeys: ["site-app-row-3-b1", "site-app-row-3-b2", "site-app-row-3-b3"],
		},
		{
			id: "community",
			variant: "community",
			reverse: true,
			eyebrowKey: "site-app-row-4-eyebrow",
			titleKey: "site-app-row-4-title",
			bodyKey: "site-app-row-4-body",
			bulletKeys: ["site-app-row-4-b1", "site-app-row-4-b2", "site-app-row-4-b3"],
		},
		{
			id: "sun3d",
			variant: "sun3d",
			reverse: false,
			eyebrowKey: "site-app-row-5-eyebrow",
			titleKey: "site-app-row-5-title",
			bodyKey: "site-app-row-5-body",
			bulletKeys: ["site-app-row-5-b1", "site-app-row-5-b2", "site-app-row-5-b3"],
		},
	];
</script>

<svelte:head>
	<title>{$_("site-app-title")}</title>
</svelte:head>

<main class="bg-menu-background dark:bg-background text-content pb-8">
	<AppHero />

	{#each rows as row (row.id)}
		<AppFeatureRow
			eyebrow={$_(row.eyebrowKey)}
			title={$_(row.titleKey)}
			body={$_(row.bodyKey)}
			bullets={row.bulletKeys.map((key) => $_(key))}
			variant={row.variant}
			reverse={row.reverse}
		/>
	{/each}

	<AppCta />
</main>
