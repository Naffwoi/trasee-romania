<script lang="ts">
    import { _ } from "svelte-i18n";

    const faqs = $derived([
        { q: $_("site-home-faq-1-q"), a: $_("site-home-faq-1-a") },
        { q: $_("site-home-faq-2-q"), a: $_("site-home-faq-2-a") },
        { q: $_("site-home-faq-3-q"), a: $_("site-home-faq-3-a") },
        { q: $_("site-home-faq-4-q"), a: $_("site-home-faq-4-a") },
    ]);
</script>

<section class="max-w-[1440px] mx-auto px-6 sm:px-8 lg:px-[88px] py-12 sm:py-20">
    <div class="grid grid-cols-1 lg:grid-cols-12 gap-8 lg:gap-12">
        <div class="lg:col-span-4">
            <h2 class="text-[32px] sm:text-[42px] font-extrabold tracking-[-0.025em] leading-tight text-content">
                {$_("site-home-faq-heading")}
            </h2>
        </div>

        <div class="lg:col-span-8">
            <dl class="divide-y divide-border border-b border-border">
                {#each faqs as item}
                    <div class="py-5 first:pt-0">
                        <dt class="text-[16px] sm:text-[17px] font-bold text-content">
                            {item.q}
                        </dt>
                        <dd class="mt-1.5 text-[14.5px] sm:text-[15.5px] text-text-muted dark:text-content/75 leading-relaxed">
                            {item.a}
                        </dd>
                    </div>
                {/each}
            </dl>
        </div>
    </div>
</section>
