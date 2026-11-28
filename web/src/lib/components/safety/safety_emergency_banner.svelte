<script lang="ts">
	import { _ } from "svelte-i18n";

	interface Props {
		emergencyHref: string;
		salvamontHref: string;
		salvamontDisplay: string;
	}

	let { emergencyHref, salvamontHref, salvamontDisplay }: Props = $props();
</script>

<section
	aria-labelledby="emergency-numbers-heading"
	class="max-w-[1440px] mx-auto px-4 sm:px-8 lg:px-[88px] pb-12 sm:pb-16"
>
	<div
		class="rounded-3xl bg-danger-bg dark:bg-sos/15 p-6 sm:p-8 flex flex-col md:flex-row md:items-center justify-between gap-6"
	>
		<a
			href={emergencyHref}
			class="flex items-center gap-5 group min-w-0"
		>
			<span
				class="w-14 h-14 rounded-full bg-sos text-white flex items-center justify-center shrink-0 group-hover:opacity-95 transition-opacity"
				aria-hidden="true"
			>
				<svg
					class="w-6 h-6"
					viewBox="0 0 24 24"
					fill="none"
					stroke="currentColor"
					stroke-width="2.2"
					stroke-linecap="round"
					stroke-linejoin="round"
				>
					<path
						d="M22 16.92v3a2 2 0 0 1-2.18 2 19.79 19.79 0 0 1-8.63-3.07 19.5 19.5 0 0 1-6-6 19.79 19.79 0 0 1-3.07-8.67A2 2 0 0 1 4.11 2h3a2 2 0 0 1 2 1.72 12.84 12.84 0 0 0 .7 2.81 2 2 0 0 1-.45 2.11L8.09 9.91a16 16 0 0 0 6 6l1.27-1.27a2 2 0 0 1 2.11-.45 12.84 12.84 0 0 0 2.81.7A2 2 0 0 1 22 16.92z"
					/>
				</svg>
			</span>
			<div class="min-w-0">
				<h2
					id="emergency-numbers-heading"
					class="text-[20px] sm:text-[22px] font-extrabold tracking-[-0.015em] text-danger-text dark:text-content leading-snug group-hover:underline underline-offset-4"
				>
					{$_("site-safety-banner-title")}
				</h2>
				<p class="mt-1 text-[14px] sm:text-[15px] text-danger-text/85 dark:text-content/80 leading-relaxed">
					{$_("site-safety-banner-subtitle")}
				</p>
			</div>
		</a>

		<a
			href={salvamontHref}
			class="shrink-0 md:text-right hover:underline underline-offset-4"
		>
			<span class="block text-[12.5px] font-medium text-danger-text/80 dark:text-content/70">
				{$_("site-safety-banner-dispatch")}
			</span>
			<span class="block text-[20px] sm:text-[22px] font-extrabold text-danger-text dark:text-content tabular-nums">
				{salvamontDisplay}
			</span>
		</a>
	</div>
</section>
