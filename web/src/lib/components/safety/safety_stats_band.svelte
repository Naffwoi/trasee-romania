<script lang="ts">
	import { _ } from "svelte-i18n";

	interface Props {
		sectionLabel: string;
		interventionsValue: string;
		interventionsLabel: string;
		rescuedValue: string;
		rescuedLabel: string;
		sourceHref: string;
		sourceLabel: string;
	}

	let {
		sectionLabel,
		interventionsValue,
		interventionsLabel,
		rescuedValue,
		rescuedLabel,
		sourceHref,
		sourceLabel,
	}: Props = $props();
</script>

<section
	aria-label={sectionLabel}
	class="max-w-[1440px] mx-auto px-4 sm:px-8 lg:px-[88px] py-4 sm:py-6"
>
	<div class="bg-sage dark:bg-menu-background rounded-[28px] sm:rounded-[32px] p-7 sm:p-11 lg:p-12">
		<div class="grid grid-cols-1 lg:grid-cols-12 gap-8 lg:gap-10 items-center pb-8 border-b border-border">
			<div class="lg:col-span-5">
				<p class="text-[12px] font-bold uppercase tracking-[0.08em] text-forest dark:text-primary">
					{$_("site-safety-why-eyebrow")}
				</p>
				<h2 class="mt-2 text-[26px] sm:text-[32px] font-extrabold tracking-[-0.02em] leading-[1.15] text-content">
					{$_("site-safety-why-heading")}
				</h2>
			</div>

			<div class="lg:col-span-3 lg:border-l lg:border-border lg:pl-8">
				<p class="text-[44px] sm:text-[52px] font-extrabold tracking-[-0.025em] leading-none tabular-nums text-content">
					{interventionsValue}
				</p>
				<p class="mt-2 text-[14px] text-text-muted dark:text-content/70">
					{interventionsLabel}
				</p>
			</div>

			<div class="lg:col-span-4 lg:border-l lg:border-border lg:pl-8">
				<p class="text-[44px] sm:text-[52px] font-extrabold tracking-[-0.025em] leading-none tabular-nums text-content">
					{rescuedValue}
				</p>
				<p class="mt-2 text-[14px] text-text-muted dark:text-content/70">
					{rescuedLabel}
				</p>
			</div>
		</div>

		<div class="pt-5">
			<a
				href={sourceHref}
				target="_blank"
				rel="noopener noreferrer"
				class="inline-flex items-center gap-1.5 text-[13px] font-medium text-text-muted dark:text-content/70 hover:text-forest dark:hover:text-primary transition-colors"
			>
				<span>{sourceLabel}</span>
				<svg
					class="w-3.5 h-3.5"
					viewBox="0 0 24 24"
					fill="none"
					stroke="currentColor"
					stroke-width="2"
					stroke-linecap="round"
					stroke-linejoin="round"
					aria-hidden="true"
				>
					<path d="M18 13v6a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V8a2 2 0 0 1 2-2h6" />
					<polyline points="15 3 21 3 21 9" />
					<line x1="10" y1="14" x2="21" y2="3" />
				</svg>
			</a>
		</div>
	</div>
</section>
