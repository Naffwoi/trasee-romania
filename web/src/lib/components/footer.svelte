<script lang="ts">
    import { theme, toggleTheme } from "#lib/stores/theme_store.ts";
    import { _ } from "svelte-i18n";
</script>

<footer
    class="app-footer bg-menu-background text-text-muted w-full border-t border-border"
>
    <div
        class="max-w-[1440px] mx-auto px-6 sm:px-[88px] py-6 flex flex-col sm:flex-row items-center justify-between gap-3 text-[13px] sm:text-sm"
    >
        <span>{$_("site-footer-slim-left")}</span>

        <div class="flex items-center gap-4">
            <a href="/privacy" class="hover:text-content transition-colors">
                {$_("privacy-policy")}
            </a>
            <span aria-hidden="true">·</span>
            <a href="/terms" class="hover:text-content transition-colors">
                {$_("terms-and-conditions")}
            </a>
            <span aria-hidden="true">·</span>
            <button
                type="button"
                onclick={toggleTheme}
                aria-label={$_("site-nav-toggle-theme")}
                class="hover:text-content transition-colors cursor-pointer"
            >
                {$theme === "light"
                    ? $_("dark-mode", { default: "Mod întunecat" })
                    : $_("light-mode", { default: "Mod luminos" })}
            </button>
        </div>

        <span>
            {$_("site-footer-emergency")}:
            <a href="tel:112" class="hover:text-content font-semibold transition-colors">
                112
            </a>
            · {$_("site-footer-salvamont")}:
            <a href="tel:0725826668" class="hover:text-content font-semibold transition-colors">
                0725 826 668
            </a>
        </span>
    </div>
</footer>
