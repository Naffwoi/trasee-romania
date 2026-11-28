<script lang="ts">
	import { PRELAUNCH_PHOTOS } from "#lib/components/prelaunch/prelaunch_photos.ts";
	import { _ } from "svelte-i18n";

	export type AppIllustrationVariant = "offline" | "nav" | "group" | "community" | "sun3d";

	interface Props {
		variant: AppIllustrationVariant;
	}

	let { variant }: Props = $props();
</script>

{#if variant === "offline"}
	<div
		class="relative rounded-[28px] overflow-hidden bg-[#EEF2EC] border border-border/70 aspect-[16/11] p-4 sm:p-5 flex flex-col justify-end"
		aria-hidden="true"
	>
		<svg
			viewBox="0 0 560 385"
			class="absolute inset-0 w-full h-full pointer-events-none"
			preserveAspectRatio="xMidYMid slice"
		>
			<rect width="560" height="385" fill="#EEF2EC" />
			<path d="M-20 265 C90 215, 175 115, 310 120 C425 125, 495 45, 585 60 L585 395 L-20 395 Z" fill="#DDE9DF" />
			<path d="M55 385 C150 270, 235 205, 365 205 C460 205, 515 140, 585 135 L585 395 L55 395 Z" fill="#CFE0D2" />
			<path d="M-10 135 C95 105, 195 135, 290 78 C375 30, 455 25, 540 48" fill="none" stroke="#C5D8C8" stroke-width="2" />
			<path d="M84 295 C158 228, 224 185, 304 148 C368 118, 424 88, 466 58" fill="none" stroke="#FFFFFF" stroke-width="10" stroke-linecap="round" />
			<path d="M84 295 C158 228, 224 185, 304 148 C368 118, 424 88, 466 58" fill="none" stroke="#1F5A4E" stroke-width="5" stroke-linecap="round" />
		</svg>

		<div class="relative z-10 rounded-2xl bg-white px-4 py-3.5 shadow-md flex items-center justify-between gap-3">
			<div class="flex items-center gap-3 min-w-0">
				<span class="w-8 h-8 rounded-full bg-mint text-forest flex items-center justify-center shrink-0">
					<svg class="w-4 h-4" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.5" stroke-linecap="round" stroke-linejoin="round">
						<polyline points="20 6 9 17 4 12" />
					</svg>
				</span>
				<div class="min-w-0">
					<p class="text-[13.5px] sm:text-[14.5px] font-extrabold text-ink truncate">
						{$_("site-app-mock-offline-title")}
					</p>
					<p class="text-[11.5px] text-text-muted truncate tabular-nums">
						{$_("site-app-mock-offline-meta")}
					</p>
				</div>
			</div>
			<span class="px-3 py-1 rounded-full bg-mint text-forest text-[11.5px] font-bold shrink-0">
				{$_("site-why-offline-badge")}
			</span>
		</div>
	</div>
{:else if variant === "nav"}
	<div
		class="rounded-[28px] bg-sage dark:bg-menu-background border border-border/70 p-4 sm:p-6 space-y-4"
		aria-hidden="true"
	>
		<div class="rounded-2xl bg-ink text-white p-3.5 sm:p-4 flex items-center gap-3.5">
			<span class="w-10 h-10 rounded-xl bg-forest text-white flex items-center justify-center shrink-0">
				<svg class="w-5 h-5" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.3" stroke-linecap="round" stroke-linejoin="round">
					<polyline points="15 10 20 15 15 20" />
					<path d="M4 4v7a4 4 0 0 0 4 4h12" />
				</svg>
			</span>
			<div class="min-w-0">
				<p class="text-[15px] font-extrabold leading-tight truncate">
					{$_("site-app-mock-nav-instruction")}
				</p>
				<p class="text-[12px] text-white/75 truncate">
					{$_("site-app-mock-nav-sub")}
				</p>
			</div>
		</div>

		<div class="relative h-20">
			<svg viewBox="0 0 420 80" class="w-full h-full">
				<path d="M10 62 C95 45, 190 32, 395 16" fill="none" stroke="#1F5A4E" stroke-width="4" stroke-linecap="round" />
				<path d="M10 62 C110 56, 200 58, 395 34" fill="none" stroke="#4A9183" stroke-width="2.5" stroke-dasharray="4 6" stroke-linecap="round" />
				<circle cx="122" cy="40" r="6" fill="#FFFFFF" stroke="#1F5A4E" stroke-width="3" />
			</svg>
			<span class="absolute top-6 left-1/2 -translate-x-1/2 px-2.5 py-0.5 rounded-full bg-white text-ink text-[11px] font-bold shadow-xs border border-border tabular-nums">
				+25 min
			</span>
		</div>

		<div class="rounded-2xl bg-white dark:bg-background p-4 border border-border space-y-3">
			<p class="text-[15px] font-extrabold text-content">
				{$_("site-app-mock-reroute-title")}
			</p>
			<p class="text-[12.5px] text-text-muted dark:text-content/75 leading-relaxed">
				{$_("site-app-mock-reroute-body")}
			</p>
			<div class="flex items-center gap-2.5">
				<span class="flex-1 h-9 rounded-full bg-sage dark:bg-menu-background text-content text-[12.5px] font-bold flex items-center justify-center">
					{$_("site-app-mock-reroute-stay")}
				</span>
				<span class="flex-[1.3] h-9 rounded-full bg-forest text-white text-[12.5px] font-bold flex items-center justify-center">
					{$_("site-app-mock-reroute-accept")}
				</span>
			</div>
		</div>
	</div>
{:else if variant === "group"}
	<div
		class="relative rounded-[28px] overflow-hidden bg-[#EEF2EC] border border-border/70 aspect-[16/11] p-4 sm:p-5 flex items-end justify-end"
		aria-hidden="true"
	>
		<svg
			viewBox="0 0 560 385"
			class="absolute inset-0 w-full h-full pointer-events-none"
			preserveAspectRatio="xMidYMid slice"
		>
			<rect width="560" height="385" fill="#EEF2EC" />
			<path d="M-20 265 C90 215, 175 115, 310 120 C425 125, 495 45, 585 60 L585 395 L-20 395 Z" fill="#DDE9DF" />
			<path d="M55 385 C150 270, 235 205, 365 205 C460 205, 515 140, 585 135 L585 395 L55 395 Z" fill="#CFE0D2" />
			<path d="M76 292 C148 232, 224 195, 304 162 C378 132, 434 102, 480 76" fill="none" stroke="#FFFFFF" stroke-width="10" stroke-linecap="round" />
			<path d="M76 292 C148 232, 224 195, 304 162 C378 132, 434 102, 480 76" fill="none" stroke="#1F5A4E" stroke-width="5" stroke-linecap="round" />

			<circle cx="96" cy="276" r="15" fill="#5E6F69" stroke="#FFFFFF" stroke-width="3" />
			<text x="96" y="281" text-anchor="middle" fill="#FFFFFF" font-size="12" font-weight="700">R</text>

			<circle cx="242" cy="186" r="15" fill="#1F5A4E" stroke="#FFFFFF" stroke-width="3" />
			<text x="242" y="191" text-anchor="middle" fill="#FFFFFF" font-size="12" font-weight="700">A</text>

			<circle cx="348" cy="142" r="15" fill="#4A9183" stroke="#FFFFFF" stroke-width="3" />
			<text x="348" y="147" text-anchor="middle" fill="#FFFFFF" font-size="12" font-weight="700">M</text>
		</svg>

		<div class="relative z-10 w-[235px] sm:w-[255px] rounded-2xl bg-white p-4 shadow-md space-y-2 text-[12.5px]">
			<p class="font-extrabold text-ink text-[13.5px]">{$_("site-app-mock-group-title")}</p>
			<div class="flex items-center justify-between gap-2">
				<span class="font-semibold text-ink">Ana</span>
				<span class="font-semibold text-forest">{$_("site-app-mock-group-near")}</span>
			</div>
			<div class="flex items-center justify-between gap-2">
				<span class="font-semibold text-ink">Mihai</span>
				<span class="text-text-muted tabular-nums">{$_("site-app-mock-group-ahead")}</span>
			</div>
			<div class="flex items-center justify-between gap-2">
				<span class="font-semibold text-ink">Radu</span>
				<span class="font-semibold text-danger-text tabular-nums">{$_("site-app-mock-group-behind")}</span>
			</div>
		</div>
	</div>
{:else if variant === "community"}
	<div class="grid grid-cols-3 gap-3 items-end" aria-hidden="true">
		<div class="relative rounded-2xl overflow-hidden aspect-[3/5] bg-sage">
			<img src={PRELAUNCH_PHOTOS.clouds.src} alt="" class="w-full h-full object-cover" loading="lazy" />
			<div class="absolute inset-0 bg-gradient-to-t from-black/75 via-transparent to-transparent"></div>
			<p class="absolute bottom-2.5 left-2.5 right-2.5 text-[12px] font-bold text-white leading-tight">
				Valea Cerbului
			</p>
		</div>
		<div class="relative rounded-2xl overflow-hidden aspect-[3/4] bg-sage">
			<img src={PRELAUNCH_PHOTOS.tower.src} alt="" class="w-full h-full object-cover" loading="lazy" />
			<div class="absolute inset-0 bg-gradient-to-t from-black/75 via-transparent to-transparent"></div>
			<p class="absolute bottom-2.5 left-2.5 right-2.5 text-[12px] font-bold text-white leading-tight">
				Piatra Craiului
			</p>
		</div>
		<div class="relative rounded-2xl overflow-hidden aspect-[3/5] bg-sage">
			<img src={PRELAUNCH_PHOTOS.rocks.src} alt="" class="w-full h-full object-cover" loading="lazy" />
			<div class="absolute inset-0 bg-gradient-to-t from-black/75 via-transparent to-transparent"></div>
			<p class="absolute bottom-2.5 left-2.5 right-2.5 text-[12px] font-bold text-white leading-tight">
				Ciucaș
			</p>
		</div>
	</div>
{:else}
	<div
		class="relative rounded-[28px] overflow-hidden bg-[#EEF2EC] border border-border/70 aspect-[16/11] p-4 sm:p-5 flex flex-col justify-between"
		aria-hidden="true"
	>
		<div class="relative z-10 flex flex-wrap items-center gap-2">
			<span class="px-3 py-1 rounded-full bg-white text-ink text-[11.5px] font-bold shadow-xs tabular-nums">
				{$_("site-app-mock-sunset")}
			</span>
			<span class="px-3 py-1 rounded-full bg-white text-ink text-[11.5px] font-semibold shadow-xs">
				{$_("site-app-mock-sun-dir")}
			</span>
		</div>

		<svg
			viewBox="0 0 560 220"
			class="w-full flex-1"
			preserveAspectRatio="xMidYMid meet"
		>
			<circle cx="430" cy="68" r="26" fill="none" stroke="#142420" stroke-width="2" />
			<path d="M18 196 L128 118 L242 52 L348 144 L452 108 L544 196 Z" fill="#DDE9DF" />
			<path d="M242 52 L348 144 L452 108 L544 196 L242 196 Z" fill="#CFE0D2" />
			<path d="M74 196 C144 148, 198 98, 242 52" fill="none" stroke="#1F5A4E" stroke-width="4" stroke-linecap="round" />
			<polygon points="242,40 247,49 237,49" fill="#142420" />
			<text x="252" y="48" fill="#142420" font-size="11" font-weight="700">Vf. Moldoveanu 2 544 m</text>
		</svg>

		<div class="relative z-10 rounded-full bg-white px-4 py-2 shadow-xs flex items-center gap-3 text-[11.5px] font-bold text-ink tabular-nums">
			<span>07:30</span>
			<div class="flex-1 h-1.5 rounded-full bg-border relative">
				<span class="absolute left-[62%] top-1/2 -translate-y-1/2 w-3.5 h-3.5 rounded-full bg-white border-2 border-ink"></span>
			</div>
			<span>17:12</span>
		</div>
	</div>
{/if}
