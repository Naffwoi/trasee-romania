<script lang="ts">
	import { PRELAUNCH_PHOTOS } from "#lib/components/prelaunch/prelaunch_photos.ts";
	import { _ } from "svelte-i18n";
</script>

<section class="max-w-[1440px] mx-auto px-4 sm:px-8 pt-4 sm:pt-6">
	<!-- Temporary photo until launch, see prelaunch_photos.ts -->
	<div
		class="relative isolate rounded-[28px] sm:rounded-[40px] overflow-hidden bg-ink text-white"
	>
		<img
			src={PRELAUNCH_PHOTOS.hero.src}
			alt=""
			aria-hidden="true"
			class="absolute inset-0 -z-20 w-full h-full object-cover"
			style:object-position={PRELAUNCH_PHOTOS.hero.position ?? "center"}
			fetchpriority="high"
		/>
		<div
			class="absolute inset-0 -z-10 bg-gradient-to-r from-ink/85 via-ink/55 to-ink/25"
			aria-hidden="true"
		></div>

		<div
			class="grid grid-cols-1 lg:grid-cols-12 gap-8 lg:gap-10 items-center px-6 py-8 sm:px-14 sm:py-12 lg:py-14"
		>
			<div class="lg:col-span-7 space-y-5">
				<span
					class="inline-flex items-center px-3.5 py-1.5 rounded-full bg-white/15 backdrop-blur-sm border border-white/15 text-[12.5px] font-semibold text-white"
				>
					{$_("site-why-offline-badge")}
				</span>

				<h1
					class="text-[36px] sm:text-[50px] lg:text-[60px] font-extrabold tracking-[-0.025em] leading-[1.06] text-white max-w-[580px]"
				>
					{$_("site-safety-hero-heading")}
				</h1>

				<p class="text-[16px] sm:text-[18px] text-white/85 leading-relaxed max-w-[540px]">
					{$_("site-safety-hero-subtitle")}
				</p>
			</div>

			<div class="lg:col-span-5 flex justify-center lg:justify-end">
				<div
					class="w-full max-w-[330px] rounded-[28px] bg-white dark:bg-menu-background text-content p-7 sm:p-8 text-center shadow-xl border border-border/50"
				>
					<p class="text-[13px] font-medium text-text-muted dark:text-content/70">
						{$_("site-safety-card-hold")}
					</p>

					<!-- Static illustration of the app SOS hold target (non-interactive) -->
					<div
						class="mt-5 mx-auto w-[144px] h-[144px] rounded-full bg-danger-bg dark:bg-sos/25 flex items-center justify-center"
						aria-hidden="true"
					>
						<div
							class="w-[124px] h-[124px] rounded-full bg-sos text-white font-extrabold text-[30px] tracking-[0.04em] flex items-center justify-center shadow-sm"
						>
							{$_("site-safety-card-sos")}
						</div>
					</div>

					<p
						class="mt-5 text-[18px] font-extrabold tracking-[-0.015em] leading-snug text-content tabular-nums"
					>
						<span class="block">{$_("site-safety-card-coords-lat")}</span>
						<span class="block">{$_("site-safety-card-coords-lon")}</span>
					</p>

					<p class="mt-1.5 text-[12.5px] font-medium text-text-muted dark:text-content/70 tabular-nums">
						{$_("site-safety-card-elevation-place")}
					</p>
				</div>
			</div>
		</div>
	</div>
</section>
