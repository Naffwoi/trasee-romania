<script lang="ts">
	import SafetyChecklist from "#lib/components/safety/safety_checklist.svelte";
	import SafetyEmergencyBanner from "#lib/components/safety/safety_emergency_banner.svelte";
	import SafetyHero from "#lib/components/safety/safety_hero.svelte";
	import SafetySosTimeline from "#lib/components/safety/safety_sos_timeline.svelte";
	import SafetyStatsBand from "#lib/components/safety/safety_stats_band.svelte";
	import { _ } from "svelte-i18n";
</script>

<svelte:head>
	<title>{$_("site-safety-title")}</title>
</svelte:head>

<main class="bg-menu-background dark:bg-background text-content">
	<SafetyHero />

	<SafetySosTimeline />

	<SafetyStatsBand
		sectionLabel={$_("site-salvamont-heading")}
		interventionsValue={$_("site-salvamont-interventions-value")}
		interventionsLabel={$_("site-salvamont-interventions-label")}
		rescuedValue={$_("site-salvamont-rescued-value")}
		rescuedLabel={$_("site-salvamont-rescued-label")}
		sourceHref="https://www.salvamontromania.ro/"
		sourceLabel={$_("site-salvamont-source-label")}
	/>

	<SafetyChecklist />

	<SafetyEmergencyBanner
		emergencyHref="tel:112"
		salvamontHref="tel:0725826668"
		salvamontDisplay="0725 826 668"
	/>
</main>
