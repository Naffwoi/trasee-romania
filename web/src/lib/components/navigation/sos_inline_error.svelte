<script lang="ts">
    import { SOS_RESOLVE_ERROR_RO } from "#lib/emergency/sos_actions.ts";

    interface Props {
        kind: "send" | "resolve";
        testid: string;
    }

    let { kind, testid }: Props = $props();
</script>

<p
    data-testid={testid}
    role="alert"
    class="text-[11px] font-bold leading-snug rounded-lg bg-red-600/15 text-red-700 dark:text-red-300 px-2.5 py-1.5"
>
    {#if kind === "send"}
        Nu am putut trimite SOS. Sună la
        <a href="tel:112" class="underline font-extrabold">112</a>.
    {:else}
        {SOS_RESOLVE_ERROR_RO}
    {/if}
</p>
