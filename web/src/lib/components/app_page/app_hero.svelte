<script lang="ts">
	import { PRELAUNCH_PHOTOS } from "#lib/components/prelaunch/prelaunch_photos.ts";
	import { _ } from "svelte-i18n";
</script>

<section class="max-w-[1440px] mx-auto px-4 sm:px-8 pt-4 sm:pt-6">
	<div
		class="bg-mint dark:bg-secondary-hover rounded-[28px] sm:rounded-[40px] px-7 pt-9 pb-0 sm:px-14 sm:pt-14 overflow-hidden grid grid-cols-1 lg:grid-cols-12 gap-8 lg:gap-6 items-end"
	>
		<div class="lg:col-span-6 pb-8 sm:pb-14">
			<p class="text-[12px] sm:text-[12.5px] font-bold uppercase tracking-[0.08em] text-forest dark:text-primary">
				{$_("site-app-hero-eyebrow")}
			</p>

			<h1
				class="mt-3 text-[36px] sm:text-[48px] lg:text-[56px] font-extrabold tracking-[-0.025em] leading-[1.06] text-ink dark:text-content max-w-[520px]"
			>
				{$_("site-app-hero-heading")}
			</h1>

			<p class="mt-4 text-[16px] sm:text-[18px] text-text-secondary dark:text-content/80 leading-relaxed max-w-[490px]">
				{$_("site-app-hero-subtitle")}
			</p>

			<div class="mt-7 flex flex-wrap items-center gap-3">
				<a
					href="/install"
					class="inline-flex items-center justify-center h-12 px-6 rounded-full bg-ink hover:bg-forest text-white font-bold text-[15px] transition-colors"
				>
					{$_("site-home-app-store")}
				</a>
				<a
					href="/install"
					class="inline-flex items-center justify-center h-12 px-6 rounded-full bg-ink hover:bg-forest text-white font-bold text-[15px] transition-colors"
				>
					{$_("site-home-google-play")}
				</a>
			</div>
		</div>

		<div class="lg:col-span-6 flex items-end justify-center lg:justify-end gap-3 sm:gap-5 pt-2">
			<!-- Left phone mockup: offline map -->
			<div
				class="w-[162px] sm:w-[216px] h-[286px] sm:h-[372px] rounded-t-[32px] sm:rounded-t-[40px] border-[7px] border-b-0 border-ink bg-[#EEF2EC] overflow-hidden shadow-xl relative flex flex-col justify-between p-3"
				aria-hidden="true"
			>
				<svg
					viewBox="0 0 220 380"
					class="absolute inset-0 w-full h-full pointer-events-none"
					preserveAspectRatio="xMidYMid slice"
				>
					<rect width="220" height="380" fill="#EEF2EC" />
					<path d="M-10 240 C50 205, 95 130, 175 135 L230 120 L230 390 L-10 390 Z" fill="#DDE9DF" />
					<path d="M20 380 C70 280, 120 225, 225 220 L225 390 Z" fill="#CFE0D2" />
					<path
						d="M10 155 C65 135, 115 150, 180 105"
						fill="none"
						stroke="#C5D8C8"
						stroke-width="1.5"
					/>
					<path
						d="M36 280 C72 228, 108 192, 134 156 C158 124, 174 96, 186 72"
						fill="none"
						stroke="#FFFFFF"
						stroke-width="8"
						stroke-linecap="round"
					/>
					<path
						d="M36 280 C72 228, 108 192, 134 156 C158 124, 174 96, 186 72"
						fill="none"
						stroke="#1F5A4E"
						stroke-width="4"
						stroke-linecap="round"
					/>
					<circle cx="114" cy="184" r="9" fill="#1F5A4E" stroke="#FFFFFF" stroke-width="3" />
				</svg>

				<div class="relative z-10 mt-1 rounded-full bg-white px-3 py-1.5 text-[10.5px] font-medium text-text-muted shadow-xs flex items-center gap-1.5">
					<svg class="w-3 h-3 text-forest shrink-0" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2">
						<circle cx="11" cy="11" r="7" />
						<line x1="20" y1="20" x2="16.65" y2="16.65" />
					</svg>
					<span class="truncate">{$_("site-app-mock-search")}</span>
				</div>

				<div class="relative z-10 rounded-2xl bg-white p-3 shadow-md">
					<p class="text-[12.5px] sm:text-[13.5px] font-extrabold text-ink leading-tight tabular-nums">
						Vf. Omu · 1 h 20
					</p>
					<p class="mt-0.5 text-[10.5px] text-text-muted tabular-nums">
						3,1 km · ↑540 m rămași
					</p>
				</div>
			</div>

			<!-- Right phone mockup: trail photo -->
			<div
				class="w-[168px] sm:w-[224px] h-[320px] sm:h-[416px] rounded-t-[32px] sm:rounded-t-[40px] border-[7px] border-b-0 border-ink bg-ink overflow-hidden shadow-2xl relative"
				aria-hidden="true"
			>
				<img
					src={PRELAUNCH_PHOTOS.tower.src}
					alt=""
					class="w-full h-full object-cover"
					loading="eager"
					decoding="async"
				/>
				<div class="absolute inset-0 bg-gradient-to-t from-black/80 via-black/15 to-transparent"></div>
				<div class="absolute inset-x-0 bottom-0 p-3.5 sm:p-4 text-white">
					<p class="text-[14px] sm:text-[15.5px] font-extrabold leading-tight">
						Piatra Craiului
					</p>
					<p class="mt-0.5 text-[11px] text-white/80">
						Carpații Meridionali
					</p>
					<span class="mt-2.5 inline-flex items-center px-3 py-1 rounded-full bg-white text-ink text-[11px] font-bold">
						{$_("map-view-trail")}
					</span>
				</div>
			</div>
		</div>
	</div>
</section>
