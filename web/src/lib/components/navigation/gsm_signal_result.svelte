<script lang="ts">
    import type { GsmSignalRecommendation } from "#lib/emergency/gsm_viewshed.ts";

    interface Props {
        result: GsmSignalRecommendation;
    }

    let { result }: Props = $props();

    const unknown = $derived(result.status === "terrain_unknown");
</script>

<div
    data-testid="sos-gsm-viewshed-result"
    data-status={result.status}
    class="mt-1.5 rounded-xl border p-2 text-[11px] leading-snug {unknown
        ? 'bg-content/[0.04] border-input-border/60'
        : 'bg-menu-background/95 border-input-border/60'}"
>
    <p class="font-semibold text-content">{result.instructionRo}</p>
    <p class="mt-0.5 text-[10px] text-content/55">
        {#if unknown}
            Fără date de relief nu putem estima semnalul. Dacă nu ai semnal, urcă pe un loc deschis și încearcă din nou.
        {:else}
            Estimare geometrică DEM (4/3 R_Earth); pădurea deasă sau vremea pot atenua semnalul.
        {/if}
    </p>
</div>
