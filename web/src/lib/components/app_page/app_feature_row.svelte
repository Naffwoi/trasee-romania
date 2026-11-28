<script lang="ts">
	import AppFeatureIllustrations, {
		type AppIllustrationVariant,
	} from "./app_feature_illustrations.svelte";

	interface Props {
		eyebrow: string;
		title: string;
		body: string;
		bullets: readonly string[];
		variant: AppIllustrationVariant;
		reverse?: boolean;
	}

	let { eyebrow, title, body, bullets, variant, reverse = false }: Props = $props();
</script>

<section class="max-w-[1440px] mx-auto px-6 sm:px-8 lg:px-[88px] py-8 sm:py-12">
	<div class="grid grid-cols-1 lg:grid-cols-12 gap-8 lg:gap-14 items-center">
		<div class={reverse ? "lg:col-span-6 lg:order-2" : "lg:col-span-6"}>
			<AppFeatureIllustrations {variant} />
		</div>

		<div class={reverse ? "lg:col-span-6 lg:order-1 space-y-4" : "lg:col-span-6 space-y-4"}>
			<p class="text-[12px] sm:text-[13px] font-bold uppercase tracking-[0.08em] text-forest dark:text-primary">
				{eyebrow}
			</p>

			<h2 class="text-[30px] sm:text-[38px] font-extrabold tracking-[-0.025em] leading-[1.1] text-content">
				{title}
			</h2>

			<p class="text-[15.5px] sm:text-[16.5px] text-text-secondary dark:text-content/80 leading-relaxed max-w-[500px]">
				{body}
			</p>

			<ul class="pt-2 space-y-2.5">
				{#each bullets as bullet}
					<li class="flex items-start gap-2.5 text-[14.5px] sm:text-[15px] text-content">
						<svg
							class="w-4 h-4 text-forest dark:text-primary mt-1 shrink-0"
							viewBox="0 0 24 24"
							fill="none"
							stroke="currentColor"
							stroke-width="2.5"
							stroke-linecap="round"
							stroke-linejoin="round"
							aria-hidden="true"
						>
							<polyline points="20 6 9 17 4 12" />
						</svg>
						<span>{bullet}</span>
					</li>
				{/each}
			</ul>
		</div>
	</div>
</section>
