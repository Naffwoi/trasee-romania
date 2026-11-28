<script lang="ts">
	import { formatDecimal, formatGroupedInt } from "#lib/util/format_util.ts";
	import { onMount } from "svelte";
	import { _, locale } from "svelte-i18n";

	interface Props {
		trailId: string;
		maxElevationM?: number | null;
		locationLabel?: string | null;
		weatherHeading?: string | null;
	}
	let {
		trailId,
		maxElevationM = null,
		locationLabel = null,
		weatherHeading = null,
	}: Props = $props();

	interface DailyForecast {
		date: string;
		weatherCode: number;
		tMaxC: number;
		tMinC: number;
		precipMm: number;
	}

	interface EnvResponse {
		weather: {
			elevationM: number;
			temperatureC: number;
			apparentTempC: number;
			weatherCode?: number;
			windSpeed10mKmh?: number;
			windGustsKmh: number;
			ridgeWindPeakKmh: number;
			ridgeWindNowKmh?: number;
			ridgeGustNowKmh?: number;
			ridgeWindPeakTime?: string;
			ridgeWindSeverity: "none" | "warning" | "danger";
			freezingLevelM: number;
			freezingOnTrail: boolean;
			snowDepthCm: number;
			thunderstormRisk: boolean;
			attribution?: string;
			daily?: DailyForecast[];
			rain3dMm?: number;
			sunset?: string;
		} | null;
		gorgeFlood: {
			forecastPeakM3s: number;
			ratioToMedian: number;
			warning: boolean;
			severity: "none" | "warning" | "danger";
			attribution?: string;
		} | null;
		hazards: Array<{
			id: string;
			hazardType: "wildfire" | "forest_disturbance";
			severity: "warning" | "danger";
			title: string;
			detectedAt: string;
		}>;
	}

	let envData = $state<EnvResponse | null>(null);

	const isEn = $derived(($locale ?? "ro").toLowerCase().startsWith("en"));

	function formatTemp(value: number, maxDecimals = 1): string {
		return `${formatDecimal(value, { maxDecimals, locale: isEn ? "en" : "ro" })}°`;
	}

	function formatTempWhole(value: number): string {
		return `${formatGroupedInt(Math.round(value))}°`;
	}

	function dayShortLabel(isoDate: string, index: number): string {
		if (index === 0) return isEn ? "Today" : "Azi";
		const parsed = new Date(`${isoDate}T12:00:00Z`);
		if (!Number.isFinite(parsed.getTime())) return isoDate;
		const roDays = ["Dum", "Lun", "Mar", "Mie", "Joi", "Vin", "Sâm"];
		const enDays = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"];
		const idx = parsed.getUTCDay();
		return (isEn ? enDays : roDays)[idx] ?? isoDate;
	}

	function weatherKind(code?: number): "sun" | "cloud" | "rain" | "snow" | "storm" {
		if (code == null) return "cloud";
		if (code >= 95) return "storm";
		if ((code >= 71 && code <= 77) || code === 85 || code === 86) return "snow";
		if ((code >= 51 && code <= 67) || (code >= 80 && code <= 82)) return "rain";
		if (code === 0 || code === 1) return "sun";
		return "cloud";
	}

	function formatSunsetClock(raw: string): string {
		const trimmed = raw.trim();
		const timeMatch = trimmed.match(/T(\d{2}:\d{2})/);
		if (timeMatch) return timeMatch[1];
		const hhmmMatch = trimmed.match(/^(\d{2}:\d{2})$/);
		if (hhmmMatch) return hhmmMatch[1];
		const parsed = new Date(trimmed);
		if (Number.isFinite(parsed.getTime())) {
			return `${parsed.getHours().toString().padStart(2, "0")}:${parsed.getMinutes().toString().padStart(2, "0")}`;
		}
		return trimmed;
	}

	const forecastDays = $derived((envData?.weather?.daily ?? []).slice(0, 5));

	onMount(() => {
		if (!trailId) return;
		const qs =
			maxElevationM && maxElevationM > 0 ? `?maxEle=${Math.round(maxElevationM)}` : "";
		void fetch(`/api/v1/live/trail/${encodeURIComponent(trailId)}/environment${qs}`)
			.then((r) => (r.ok ? r.json() : null))
			.then((d) => {
				if (d) envData = d as EnvResponse;
			})
			.catch(() => {});
	});
</script>

{#if envData && (envData.weather || envData.gorgeFlood?.warning || envData.hazards.length > 0)}
	<section
		data-testid="trail-environment-card"
		class="space-y-4 text-ink dark:text-content"
	>
		<div class="flex flex-wrap items-baseline justify-between gap-2">
			<h2 class="text-2xl font-extrabold tracking-[-0.02em]">
				{#if weatherHeading}
					{weatherHeading}
				{:else if locationLabel}
					{isEn ? `Weather in ${locationLabel}` : `Vremea în ${locationLabel}`}
				{:else}
					{isEn ? "Mountain weather" : "Vremea pe traseu"}
				{/if}
			</h2>
			{#if envData.weather}
				<span class="text-xs font-medium text-text-muted dark:text-content/65 tabular-nums">
					{isEn
						? `at ${formatGroupedInt(envData.weather.elevationM)} m`
						: `la ${formatGroupedInt(envData.weather.elevationM)} m`}
				</span>
			{/if}
		</div>

		{#if envData.weather}
			{#if forecastDays.length > 0}
				<div class="grid grid-cols-2 sm:grid-cols-5 gap-2.5">
					{#each forecastDays as day, idx (day.date)}
						{@const kind = weatherKind(day.weatherCode)}
						{@const isSnowOrSubZero = day.tMaxC <= 0 || kind === "snow" || (day.tMaxC + day.tMinC) / 2 < 0}
						{@const displayKind = kind === "rain" && isSnowOrSubZero ? "snow" : kind}
						{@const isToday = idx === 0}
						{@const ridgeWind = Math.round(envData.weather.ridgeWindPeakKmh)}
						{@const isStrongWind = isToday && envData.weather.ridgeWindSeverity !== "none"}
						<div
							class="rounded-[18px] border px-3.5 py-3.5 flex flex-col gap-2 {isToday
								? 'bg-mint border-forest/20 dark:bg-secondary-hover dark:border-primary/30'
								: 'bg-sage border-border dark:bg-menu-background dark:border-input-border'}"
						>
							<span class="text-xs font-bold {isToday ? 'text-forest dark:text-primary' : 'text-text-muted dark:text-content/70'}">
								{dayShortLabel(day.date, idx)}
							</span>

							<div class="text-ink dark:text-content" aria-hidden="true">
								{#if displayKind === "sun"}
									<svg class="w-5 h-5" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
										<circle cx="12" cy="12" r="4" />
										<path d="M12 2v2M12 20v2M4.93 4.93l1.41 1.41M17.66 17.66l1.41 1.41M2 12h2M20 12h2M6.34 17.66l-1.41 1.41M19.07 4.93l-1.41 1.41" />
									</svg>
								{:else if displayKind === "rain"}
									<svg class="w-5 h-5" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
										<path d="M4 14.899A7 7 0 1 1 15.71 8h1.79a4.5 4.5 0 0 1 2.5 8.242" />
										<path d="M8 19v2M12 17v2M16 19v2" />
									</svg>
								{:else if displayKind === "snow"}
									<svg class="w-5 h-5" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
										<path d="M4 14.899A7 7 0 1 1 15.71 8h1.79a4.5 4.5 0 0 1 2.5 8.242" />
										<path d="M8 19h.01M12 18h.01M16 19h.01" />
									</svg>
								{:else if displayKind === "storm"}
									<svg class="w-5 h-5" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
										<path d="M6 16.326A7 7 0 1 1 15.71 8h1.79a4.5 4.5 0 0 1 .5 8.973" />
										<path d="m13 12-3 5h4l-3 5" />
									</svg>
								{:else}
									<svg class="w-5 h-5" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
										<path d="M17.5 19H9a7 7 0 1 1 6.71-9h1.79a4.5 4.5 0 1 1 0 9Z" />
									</svg>
								{/if}
							</div>

							<div class="text-base font-extrabold tabular-nums text-ink dark:text-content">
								{formatTempWhole(day.tMaxC)} / {formatTempWhole(day.tMinC)}
							</div>

							<div class="text-[11px] font-medium tabular-nums {isStrongWind ? 'text-danger-text dark:text-record' : 'text-text-muted dark:text-content/65'}">
								{#if isToday}
									{isEn ? `Wind ${ridgeWind} km/h` : `Vânt ${ridgeWind} km/h`}
								{:else if day.precipMm >= 0.5}
									{#if isSnowOrSubZero}
										{isEn
											? `Snow ${formatDecimal(day.precipMm, { maxDecimals: 1, locale: "en" })} mm`
											: `Ninsoare ${formatDecimal(day.precipMm, { maxDecimals: 1, locale: "ro" })} mm`}
									{:else}
										{isEn
											? `Rain ${formatDecimal(day.precipMm, { maxDecimals: 1, locale: "en" })} mm`
											: `Ploaie ${formatDecimal(day.precipMm, { maxDecimals: 1, locale: "ro" })} mm`}
									{/if}
								{:else}
									{isSnowOrSubZero
										? (isEn ? "No snow" : "Fără ninsoare")
										: (isEn ? "Dry" : "Fără ploaie")}
								{/if}
							</div>
						</div>
					{/each}
				</div>
			{/if}

			<div class="grid grid-cols-1 sm:grid-cols-3 gap-2.5 text-xs">
				<div class="rounded-2xl bg-sage dark:bg-menu-background border border-border dark:border-input-border px-3.5 py-2.5">
					<div class="text-text-muted dark:text-content/65">
						{isEn ? "Current temperature" : "Temperatură acum"}
					</div>
					<div class="font-bold text-sm tabular-nums mt-0.5">
						{formatTemp(envData.weather.temperatureC, 1)}
					</div>
					<div class="text-[11px] text-text-muted dark:text-content/65 tabular-nums">
						{isEn ? "Feels like" : "Resimțită"} {formatTemp(envData.weather.apparentTempC, 0)}
					</div>
				</div>

				<div class="rounded-2xl bg-sage dark:bg-menu-background border border-border dark:border-input-border px-3.5 py-2.5">
					{#if (envData.weather.ridgeWindNowKmh ?? 0) > 0 || (envData.weather.ridgeGustNowKmh ?? 0) > 0}
						<div class="text-text-muted dark:text-content/65">
							{isEn ? "Ridge wind" : "Vânt pe creastă"}
						</div>
						<div class="font-bold text-sm tabular-nums mt-0.5">
							{$_("trail-weather-ridge-now", {
								values: {
									wind: Math.round(envData.weather.ridgeWindNowKmh ?? 0),
									gust: Math.round(envData.weather.ridgeGustNowKmh ?? 0),
								},
							})}
						</div>
						{#if envData.weather.ridgeWindPeakTime}
							<div class="text-[11px] font-medium text-forest dark:text-primary tabular-nums">
								{$_("trail-weather-ridge-later", {
									values: {
										time: envData.weather.ridgeWindPeakTime,
										wind: Math.round(envData.weather.ridgeWindPeakKmh),
									},
								})}
							</div>
						{/if}
					{:else}
						<div class="text-text-muted dark:text-content/65">
							{isEn ? "Ridge wind" : "Vânt pe creastă"}
						</div>
						<div class="font-bold text-sm tabular-nums mt-0.5">
							{Math.round(envData.weather.ridgeWindPeakKmh)} km/h
						</div>
					{/if}
					<div class="text-[11px] text-text-muted dark:text-content/65 tabular-nums">
						{isEn ? "Freezing level" : "Limită 0°"}: {formatGroupedInt(envData.weather.freezingLevelM)} m
					</div>
				</div>

				<div class="rounded-2xl bg-sage dark:bg-menu-background border border-border dark:border-input-border px-3.5 py-2.5">
					<div class="text-text-muted dark:text-content/65">
						{isEn ? "Snow depth" : "Strat de zăpadă"}
					</div>
					<div class="font-bold text-sm tabular-nums mt-0.5">
						{formatDecimal(envData.weather.snowDepthCm, { maxDecimals: 1, locale: isEn ? "en" : "ro" })} cm
					</div>
					{#if envData.weather.sunset}
						<div class="text-[11px] text-text-muted dark:text-content/65 tabular-nums">
							{isEn ? "Sunset" : "Apus"}: {formatSunsetClock(envData.weather.sunset)}
						</div>
					{/if}
				</div>
			</div>
		{/if}

		{#if (envData.weather?.ridgeWindSeverity !== "none" && envData.weather) || envData.weather?.thunderstormRisk || envData.gorgeFlood?.warning || envData.hazards.length > 0}
			<div class="flex flex-wrap gap-2">
				{#if envData.weather?.ridgeWindSeverity !== "none" && envData.weather}
					<span
						class="inline-flex items-center gap-1.5 rounded-full px-3 py-1 text-xs font-semibold {envData.weather.ridgeWindSeverity === 'danger'
							? 'bg-danger-bg text-danger-text dark:bg-input-background-error'
							: 'bg-mint text-forest dark:bg-secondary-hover dark:text-primary'}"
					>
						<svg class="w-3.5 h-3.5" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
							<path d="M17.7 7.7a2.5 2.5 0 1 1 1.8 4.3H2" />
							<path d="M9.6 4.6A2 2 0 1 1 11 8H2" />
							<path d="M12.6 19.4A2 2 0 1 0 14 16H2" />
						</svg>
						{isEn
							? `Strong ridge wind (${Math.round(envData.weather.ridgeWindPeakKmh)} km/h)`
							: `Vânt puternic pe creastă (${Math.round(envData.weather.ridgeWindPeakKmh)} km/h)`}
					</span>
				{/if}
				{#if envData.weather?.thunderstormRisk}
					<span
						class="inline-flex items-center gap-1.5 rounded-full bg-danger-bg text-danger-text dark:bg-input-background-error px-3 py-1 text-xs font-semibold"
					>
						<svg class="w-3.5 h-3.5" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
							<path d="M13 2 3 14h9l-1 8 10-12h-9l1-8z" />
						</svg>
						{isEn ? "Thunderstorm risk" : "Risc de furtună electrică"}
					</span>
				{/if}
				{#if envData.gorgeFlood?.warning}
					<span
						class="inline-flex items-center gap-1.5 rounded-full bg-danger-bg text-danger-text dark:bg-input-background-error px-3 py-1 text-xs font-semibold"
					>
						<svg class="w-3.5 h-3.5" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
							<path d="M2 6c.6.5 1.2 1 2.5 1C7 7 7 5 9.5 5c2.6 0 2.4 2 5 2 2.5 0 2.5-2 5-2 1.3 0 1.9.5 2.5 1" />
							<path d="M2 12c.6.5 1.2 1 2.5 1 2.5 0 2.5-2 5-2 2.6 0 2.4 2 5 2 2.5 0 2.5-2 5-2 1.3 0 1.9.5 2.5 1" />
							<path d="M2 18c.6.5 1.2 1 2.5 1 2.5 0 2.5-2 5-2 2.6 0 2.4 2 5 2 2.5 0 2.5-2 5-2 1.3 0 1.9.5 2.5 1" />
						</svg>
						{isEn
							? `High gorge water flow (${formatDecimal(envData.gorgeFlood.ratioToMedian, { maxDecimals: 1, locale: "en" })}x normal)`
							: `Debit crescut în chei (${formatDecimal(envData.gorgeFlood.ratioToMedian, { maxDecimals: 1, locale: "ro" })}x față de medie)`}
					</span>
				{/if}
				{#each envData.hazards as hz (hz.id)}
					<span
						class="inline-flex items-center gap-1.5 rounded-full px-3 py-1 text-xs font-semibold {hz.severity === 'danger'
							? 'bg-danger-bg text-danger-text dark:bg-input-background-error'
							: 'bg-mint text-forest dark:bg-secondary-hover dark:text-primary'}"
					>
						<svg class="w-3.5 h-3.5" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
							<path d="m21.73 18-8-14a2 2 0 0 0-3.48 0l-8 14A2 2 0 0 0 4 21h16a2 2 0 0 0 1.73-3Z" />
							<path d="M12 9v4M12 17h.01" />
						</svg>
						{hz.title}
					</span>
				{/each}
			</div>
		{/if}
	</section>
{/if}
