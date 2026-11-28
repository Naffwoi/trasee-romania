<script lang="ts">
    import { _ } from "svelte-i18n";
    import type { ChangeEventHandler, FocusEventHandler, FormEventHandler } from "svelte/elements";

    interface Props {
        name?: string;
        value?: string | number;
        placeholder?: string;
        disabled?: boolean;
        label?: string;
        error?: string | string[] | null;
        icon?: string;
        extraClasses?: string;
        pill?: boolean;
        type?: "text" | "password" | "search" | "url" | "email";
        autocomplete?: AutoFill;
        onchange?: ChangeEventHandler<HTMLInputElement>;
        oninput?: FormEventHandler<HTMLInputElement>;
        onfocusin?: FocusEventHandler<HTMLInputElement>;
        onfocusout?: FocusEventHandler<HTMLInputElement>;
    }

    let {
        name = "",
        value = $bindable(""),
        placeholder = "",
        disabled = false,
        label = "",
        error = "",
        icon = "",
        extraClasses = "",
        pill = false,
        type = "text",
        autocomplete = "on",
        onchange,
        oninput,
        onfocusin,
        onfocusout
    }: Props = $props();
    function typeAction(node: HTMLInputElement) {
        node.type = type;
    }

    const baseClasses = $derived(
        pill
            ? "bg-input-background border border-border-strong dark:border-input-border rounded-full h-14 px-6 text-base text-ink dark:text-content placeholder:text-text-muted/70 transition-colors focus:border-forest dark:focus:border-input-border-focus focus:outline-none focus:ring-2 focus:ring-cabinet/30 w-full"
            : "bg-input-background border border-input-border rounded-md p-3 transition-colors focus:border-input-border-focus focus:outline-none focus:ring-0 w-full",
    );
</script>

<div class="w-full">
    {#if label.length}
        <label
            for={name}
            class={pill
                ? "block text-sm font-semibold text-ink dark:text-content mb-2"
                : "text-sm font-medium pb-1"}
        >
            {label}
        </label>
    {/if}
    <div class="flex items-center gap-2">
        {#if icon.length > 0}
            <div class="w-6">
                <i class="fa fa-{icon}"></i>
            </div>
        {/if}
        <input
            id={name || undefined}
            {name}
            class="{baseClasses} {extraClasses}"
            class:border-sos={(error?.length ?? 0) > 0}
            class:bg-input-background-error={(error?.length ?? 0) > 0}
            class:text-text-muted={disabled}
            {disabled}
            {autocomplete}
            use:typeAction
            bind:value
            {onchange}
            {oninput}
            {onfocusin}
            {onfocusout}
            {placeholder}
        />
    </div>

    {#if error}
        <span class="textfield-error block mt-1.5 text-xs font-medium text-danger-text dark:text-record">
            {error instanceof Array ? $_(error[0]) : error}
        </span>
    {/if}
</div>

<style>
    :global(input[type="search"]::-webkit-search-cancel-button) {
        -webkit-appearance: none;
        appearance: none;
    }
</style>
