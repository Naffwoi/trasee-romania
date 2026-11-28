<script lang="ts">
    let {
        id,
        checked = $bindable(false),
        disabled = false,
        prefix = "",
        href = "",
        linkLabel = "",
        onchange,
    }: {
        id: string;
        checked?: boolean;
        disabled?: boolean;
        prefix?: string;
        href?: string;
        linkLabel?: string;
        onchange?: (e: Event) => void;
    } = $props();
</script>

<label class="flex items-start gap-2 cursor-pointer">
    <input
        {id}
        type="checkbox"
        class="mt-1 h-4 w-4 accent-primary"
        bind:checked
        {disabled}
        {onchange}
    />
    <span>
        {prefix}{#if href && linkLabel}{" "}<a
                {href}
                target="_blank"
                rel="noopener noreferrer"
                class="text-forest dark:text-primary font-semibold hover:underline">{linkLabel}</a
            >{/if}
    </span>
</label>
