<script lang="ts">
	import { _ } from "svelte-i18n";

	const items = [
		{ id: 1, checked: true, titleKey: "site-safety-prep-1-title", bodyKey: "site-safety-prep-1-body" },
		{ id: 2, checked: true, titleKey: "site-safety-prep-2-title", bodyKey: "site-safety-prep-2-body" },
		{ id: 3, checked: false, titleKey: "site-safety-prep-3-title", bodyKey: "site-safety-prep-3-body" },
		{ id: 4, checked: false, titleKey: "site-safety-prep-4-title", bodyKey: "site-safety-prep-4-body" },
		{ id: 5, checked: false, titleKey: "site-safety-prep-5-title", bodyKey: "site-safety-prep-5-body" },
		{ id: 6, checked: false, titleKey: "site-safety-prep-6-title", bodyKey: "site-safety-prep-6-body" },
		{ id: 7, checked: false, titleKey: "site-safety-prep-7-title", bodyKey: "site-safety-prep-7-body" },
		{ id: 8, checked: false, titleKey: "site-safety-prep-8-title", bodyKey: "site-safety-prep-8-body" },
	] as const;
</script>

<section
	aria-labelledby="safety-prep-heading"
	class="max-w-[1440px] mx-auto px-6 sm:px-8 lg:px-[88px] py-12 sm:py-16"
>
	<div class="grid grid-cols-1 lg:grid-cols-12 gap-8 lg:gap-12 items-start">
		<div class="lg:col-span-4">
			<h2
				id="safety-prep-heading"
				class="text-[32px] sm:text-[40px] font-extrabold tracking-[-0.025em] leading-[1.08] text-content"
			>
				{$_("site-safety-prep-heading")}
			</h2>
			<p class="mt-4 text-[15px] text-text-muted dark:text-content/70 leading-relaxed max-w-[300px]">
				{$_("site-safety-prep-subtitle")}
			</p>
		</div>

		<ul class="lg:col-span-8 grid grid-cols-1 sm:grid-cols-2 gap-3.5">
			{#each items as item (item.id)}
				<li
					class="rounded-2xl border border-border bg-menu-background p-4 sm:p-5 flex items-start gap-3.5"
				>
					<span
						aria-hidden="true"
						class={`mt-0.5 w-6 h-6 rounded-md flex items-center justify-center shrink-0 ${
							item.checked
								? "bg-forest text-white dark:bg-primary dark:text-content-inverse"
								: "border-2 border-border-strong bg-menu-background"
						}`}
					>
						{#if item.checked}
							<svg
								class="w-3.5 h-3.5"
								viewBox="0 0 24 24"
								fill="none"
								stroke="currentColor"
								stroke-width="3"
								stroke-linecap="round"
								stroke-linejoin="round"
							>
								<polyline points="20 6 9 17 4 12" />
							</svg>
						{/if}
					</span>

					<div class="min-w-0">
						<p class="text-[15px] font-bold leading-snug text-content">
							{$_(item.titleKey)}
						</p>
						<p class="mt-1 text-[13.5px] text-text-muted dark:text-content/70 leading-relaxed">
							{$_(item.bodyKey)}
						</p>
					</div>
				</li>
			{/each}
		</ul>
	</div>
</section>
