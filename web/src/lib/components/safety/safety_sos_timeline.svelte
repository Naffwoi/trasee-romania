<script lang="ts">
	import { _ } from "svelte-i18n";

	const steps = [
		{
			num: 1,
			primary: true,
			offline: true,
			titleKey: "site-safety-step-1-title",
			bodyKey: "site-safety-step-1-body",
		},
		{
			num: 2,
			primary: false,
			offline: true,
			titleKey: "site-safety-step-2-title",
			bodyKey: "site-safety-step-2-body",
		},
		{
			num: 3,
			primary: false,
			offline: false,
			titleKey: "site-safety-step-3-title",
			bodyKey: "site-safety-step-3-body",
		},
		{
			num: 4,
			primary: false,
			offline: true,
			titleKey: "site-safety-step-4-title",
			bodyKey: "site-safety-step-4-body",
		},
		{
			num: 5,
			primary: false,
			offline: false,
			titleKey: "site-safety-step-5-title",
			bodyKey: "site-safety-step-5-body",
		},
	] as const;

	const limitKeys = [
		"site-safety-limits-list-1",
		"site-safety-limits-list-2",
		"site-safety-limits-list-3",
	] as const;
</script>

<section
	aria-labelledby="safety-timeline-heading"
	class="max-w-[1440px] mx-auto px-6 sm:px-8 lg:px-[88px] py-12 sm:py-16"
>
	<div class="flex flex-col lg:flex-row lg:items-end justify-between gap-4 lg:gap-8">
		<h2
			id="safety-timeline-heading"
			class="text-[30px] sm:text-[40px] font-extrabold tracking-[-0.025em] leading-[1.1] text-content"
		>
			{$_("site-safety-timeline-heading")}
		</h2>
		<p class="text-[14.5px] sm:text-[15px] text-text-muted dark:text-content/70 leading-relaxed max-w-[310px]">
			{$_("site-safety-timeline-note")}
		</p>
	</div>

	<ol class="mt-10 grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-5 gap-8 lg:gap-5">
		{#each steps as step, idx (step.num)}
			<li class="flex flex-col items-start min-w-0">
				<div class="w-full flex items-center">
					<span
						class={`w-10 h-10 rounded-full font-bold text-[15px] flex items-center justify-center shrink-0 tabular-nums ${
							step.primary
								? "bg-sos text-white"
								: "border-2 border-forest dark:border-primary bg-menu-background dark:bg-background text-forest dark:text-primary"
						}`}
					>
						{step.num}
					</span>
					{#if idx < steps.length - 1}
						<span class="hidden lg:block h-px flex-1 bg-border ml-3" aria-hidden="true"></span>
					{/if}
				</div>

				<h3 class="mt-5 text-[17px] font-extrabold tracking-[-0.015em] leading-snug text-content">
					{$_(step.titleKey)}
				</h3>

				<p class="mt-2 text-[14px] text-text-secondary dark:text-content/75 leading-relaxed">
					{$_(step.bodyKey)}
				</p>

				{#if step.offline}
					<span
						class="mt-4 inline-flex items-center px-3 py-1 rounded-full bg-mint text-forest dark:bg-secondary-hover dark:text-primary text-[12px] font-bold"
					>
						{$_("site-why-offline-badge")}
					</span>
				{/if}
			</li>
		{/each}
	</ol>

	<div
		aria-labelledby="safety-limits-heading"
		class="mt-10 rounded-2xl bg-sage dark:bg-menu-background border border-border p-5 sm:p-6"
	>
		<div class="flex flex-col md:flex-row md:items-start gap-4 md:gap-8">
			<div class="flex items-center gap-2.5 md:w-[240px] shrink-0">
				<svg
					class="w-5 h-5 text-forest dark:text-primary shrink-0"
					viewBox="0 0 24 24"
					fill="none"
					stroke="currentColor"
					stroke-width="2"
					stroke-linecap="round"
					stroke-linejoin="round"
					aria-hidden="true"
				>
					<circle cx="12" cy="12" r="10" />
					<line x1="12" y1="16" x2="12" y2="12" />
					<line x1="12" y1="8" x2="12.01" y2="8" />
				</svg>
				<h3 id="safety-limits-heading" class="text-[15px] font-extrabold text-content">
					{$_("site-safety-limits-heading")}
				</h3>
			</div>

			<ul class="flex-1 space-y-2 text-[13.5px] sm:text-[14px] text-text-secondary dark:text-content/80 leading-relaxed">
				{#each limitKeys as key (key)}
					<li class="flex items-start gap-2.5">
						<span class="mt-2 w-1.5 h-1.5 rounded-full bg-forest dark:bg-primary shrink-0" aria-hidden="true"></span>
						<span>{$_(key)}</span>
					</li>
				{/each}
			</ul>
		</div>
	</div>
</section>
