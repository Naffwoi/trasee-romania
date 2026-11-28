<script lang="ts">
    import { page } from "$app/state";
    import { theme, toggleTheme } from "#lib/stores/theme_store.ts";
    import { currentUser, logout } from "#lib/stores/user_store.ts";
    import { getFileURL } from "#lib/util/file_util.ts";
    import type { AuthRecord } from "pocketbase";
    import { _ } from "svelte-i18n";
    import UrlImportModal from "./settings/url_import_modal.svelte";

    interface Props {
        user: AuthRecord;
    }

    let { user }: Props = $props();
    // `currentUser` is undefined until the client auth store has been initialised.
    const navUser = $derived($currentUser === undefined ? user : $currentUser);
    const navUsername = $derived((navUser?.username ?? "").toLowerCase());
    const navInitials = $derived.by(() => {
        const raw = (navUser?.name || navUser?.username || "H").trim();
        return raw.slice(0, 2).toUpperCase();
    });

    let profileMenuOpen = $state(false);
    let mobileMenuOpen = $state(false);
    let navElement = $state<HTMLElement>();
    let urlImportModal: UrlImportModal;

    const pathname = $derived(page.url.pathname);
    const activeTab = $derived.by(() => {
        if (pathname === "/map") return "map";
        if (
            pathname === "/trails" ||
            pathname.startsWith("/trails/") ||
            pathname.startsWith("/map/trail") ||
            pathname.startsWith("/trail/")
        ) {
            return "trails";
        }
        if (pathname === "/comunitate" || pathname.startsWith("/comunitate/")) {
            return "community";
        }
        if (pathname === "/siguranta" || pathname.startsWith("/siguranta/")) {
            return "safety";
        }
        if (
            pathname === "/aplicatia" ||
            pathname.startsWith("/aplicatia/") ||
            pathname === "/install"
        ) {
            return "app";
        }
        return "";
    });

    function closeMenus() {
        profileMenuOpen = false;
        mobileMenuOpen = false;
    }

    function handleOutsidePointer(event: PointerEvent) {
        if (!profileMenuOpen && !mobileMenuOpen) return;
        if (event.target instanceof Node && !navElement?.contains(event.target)) {
            closeMenus();
        }
    }

    function handleKeydown(event: KeyboardEvent) {
        if (event.key === "Escape" && (profileMenuOpen || mobileMenuOpen)) {
            event.preventDefault();
            closeMenus();
        }
    }

    function handleLogout() {
        closeMenus();
        void logout();
        window.location.assign("/map");
    }

    const linkClass = (tab: string) =>
        `inline-flex items-center min-h-11 border-b-2 text-[15px] font-semibold whitespace-nowrap transition-colors ${
            activeTab === tab
                ? "border-forest text-forest dark:border-primary dark:text-primary"
                : "border-transparent text-content/80 hover:text-content"
        }`;
</script>

<svelte:window onpointerdown={handleOutsidePointer} onkeydown={handleKeydown} />

<header
    bind:this={navElement}
    class="sticky top-0 inset-x-0 z-45 h-[76px] bg-menu-background/95 backdrop-blur-md border-b border-input-border/70 select-none"
>
    <div
        class="max-w-6xl mx-auto h-full px-4 sm:px-6 flex items-center justify-between gap-4 min-w-0"
    >
        <a
            href="/"
            onclick={closeMenus}
            aria-label={$_("site-nav-home-aria")}
            class="inline-flex items-center shrink-0 min-h-11 pr-2 rounded-xl hover:opacity-90 transition-opacity text-content"
        >
            <svg
                class="h-8 w-auto shrink-0"
                viewBox="0 0 162 56"
                fill="none"
                role="img"
                aria-label="hiiko"
            >
                <g
                    stroke="currentColor"
                    stroke-width="2.8"
                    stroke-linecap="round"
                    stroke-linejoin="round"
                >
                    <path d="M16 10V44" />
                    <path
                        d="M16 31.5C16 25 21 23.2 26.5 23.2C32 23.2 37 25 37 31.5V39.5C37 43.2 39.4 44 42.5 44C46.8 44 50.8 41.6 54 38.5"
                    />
                    <path
                        d="M54 23.5V39.5C54 43.2 56.4 44 59.5 44C63.8 44 67.8 41.6 71 38.5"
                    />
                    <path
                        d="M71 23.5V39.5C71 43.2 73.8 44 77.5 44C82.5 44 87.4 41.6 91 38.5"
                    />
                    <path d="M91 10V44" />
                    <path d="M111.5 23.5L91 36.5" />
                    <path
                        d="M98.5 31.8L110.2 42.2C112.6 44.2 115.6 44.2 119.2 43.2C122.2 42.3 124.6 40.8 126.62 38.88"
                    />
                    <circle cx="135.5" cy="33.75" r="10.25" />
                </g>
                <circle cx="54" cy="14" r="2.5" fill="#1F5A4E" />
                <circle cx="71" cy="14" r="2.5" fill="#1F5A4E" />
            </svg>
        </a>

        <nav
            aria-label="Navigare principală"
            data-testid="primary-nav"
            class="app-navbar hidden md:flex items-center justify-center gap-6 min-w-0"
        >
            <a
                href="/map"
                onclick={closeMenus}
                aria-current={activeTab === "map" ? "page" : undefined}
                class={linkClass("map")}
            >
                {$_("site-nav-map")}
            </a>
            <a
                href="/trails"
                onclick={closeMenus}
                aria-current={activeTab === "trails" ? "page" : undefined}
                class={linkClass("trails")}
            >
                {$_("site-nav-trails")}
            </a>
            <a
                href="/comunitate"
                onclick={closeMenus}
                aria-current={activeTab === "community" ? "page" : undefined}
                class={linkClass("community")}
            >
                {$_("site-nav-community")}
            </a>
            <a
                href="/siguranta"
                onclick={closeMenus}
                aria-current={activeTab === "safety" ? "page" : undefined}
                class={linkClass("safety")}
            >
                {$_("site-nav-safety")}
            </a>
            <a
                href="/aplicatia"
                onclick={closeMenus}
                aria-current={activeTab === "app" ? "page" : undefined}
                class={linkClass("app")}
            >
                {$_("site-nav-app")}
            </a>
        </nav>

        <div class="hidden md:flex items-center gap-4 shrink-0">
            {#if !navUser}
                <a
                    href="/login"
                    onclick={closeMenus}
                    class="inline-flex items-center min-h-10 px-2 text-sm font-semibold text-content/85 hover:text-content whitespace-nowrap transition-colors"
                >
                    {$_("site-nav-login")}
                </a>
                <a
                    href="/aplicatia"
                    onclick={closeMenus}
                    class="inline-flex items-center justify-center min-h-10 px-4 rounded-full bg-primary hover:bg-primary-hover text-content-inverse text-sm font-semibold whitespace-nowrap transition-colors shrink-0"
                >
                    {$_("site-nav-get-app")}
                </a>
            {:else}
                <div class="relative shrink-0">
                    <button
                        type="button"
                        aria-label={$_("site-nav-account-menu")}
                        aria-expanded={profileMenuOpen}
                        onclick={() => {
                            profileMenuOpen = !profileMenuOpen;
                        }}
                        class="min-h-11 inline-flex items-center gap-2 px-1.5 rounded-full hover:bg-secondary-hover transition-colors"
                    >
                        {#if navUser.avatar}
                            <img
                                class="rounded-full w-8 h-8 object-cover border border-input-border/80"
                                src={getFileURL(navUser, navUser.avatar, "100x100")}
                                alt=""
                            />
                        {:else}
                            <span
                                class="inline-flex items-center justify-center w-8 h-8 rounded-full bg-mint text-forest dark:bg-secondary-hover dark:text-primary text-xs font-bold border border-input-border/80"
                            >
                                {navInitials}
                            </span>
                        {/if}
                        <svg
                            class="w-3.5 h-3.5 text-content/70"
                            viewBox="0 0 20 20"
                            fill="currentColor"
                            aria-hidden="true"
                        >
                            <path
                                fill-rule="evenodd"
                                d="M5.23 7.21a.75.75 0 011.06.02L10 11.168l3.71-3.938a.75.75 0 111.08 1.04l-4.25 4.5a.75.75 0 01-1.08 0l-4.25-4.5a.75.75 0 01.02-1.06z"
                                clip-rule="evenodd"
                            />
                        </svg>
                    </button>

                    {#if profileMenuOpen}
                        <div
                            role="menu"
                            class="absolute top-14 right-0 w-56 rounded-2xl bg-menu-background text-content border border-input-border/70 shadow-[0_12px_32px_rgba(0,0,0,0.16)] p-1.5 z-60 max-h-[calc(100dvh-5rem)] overflow-y-auto"
                        >
                            <a
                                href="/profile/@{navUsername}"
                                onclick={closeMenus}
                                class="flex items-center gap-3 px-3 py-2.5 rounded-xl text-sm font-medium hover:bg-secondary-hover"
                            >
                                <span>{$_("profile")}</span>
                            </a>
                            <a
                                href="/profile/@{navUsername}/trails"
                                onclick={closeMenus}
                                class="flex items-center gap-3 px-3 py-2.5 rounded-xl text-sm font-medium hover:bg-secondary-hover"
                            >
                                <span>{$_("my-trails")}</span>
                            </a>
                            <a
                                href="/lists"
                                onclick={closeMenus}
                                class="flex items-center gap-3 px-3 py-2.5 rounded-xl text-sm font-medium hover:bg-secondary-hover"
                            >
                                <span>{$_("list", { values: { n: 2 } })}</span>
                            </a>
                            <a
                                href="/trails"
                                onclick={closeMenus}
                                class="flex items-center gap-3 px-3 py-2.5 rounded-xl text-sm font-medium hover:bg-secondary-hover"
                            >
                                <span>{$_("library", { default: "Bibliotecă" })}</span>
                            </a>

                            <div class="border-t border-input-border/50 my-1"></div>

                            <a
                                href="/trail/edit/new"
                                data-sveltekit-reload
                                onclick={closeMenus}
                                class="flex items-center gap-3 px-3 py-2.5 rounded-xl text-sm font-medium hover:bg-secondary-hover"
                            >
                                <span>{$_("new-trail")}</span>
                            </a>
                            <a
                                href="/lists/edit/new"
                                onclick={closeMenus}
                                class="flex items-center gap-3 px-3 py-2.5 rounded-xl text-sm font-medium hover:bg-secondary-hover"
                            >
                                <span>{$_("new-list")}</span>
                            </a>
                            <a
                                href="/settings/export"
                                onclick={closeMenus}
                                class="flex items-center gap-3 px-3 py-2.5 rounded-xl text-sm font-medium hover:bg-secondary-hover"
                            >
                                <span>{$_("from-file")}</span>
                            </a>
                            <button
                                type="button"
                                onclick={() => {
                                    closeMenus();
                                    urlImportModal.openModal();
                                }}
                                class="w-full flex items-center gap-3 px-3 py-2.5 rounded-xl text-sm font-medium text-left hover:bg-secondary-hover"
                            >
                                <span>{$_("from-url")}</span>
                            </button>

                            <div class="border-t border-input-border/50 my-1"></div>

                            <a
                                href="/install"
                                onclick={closeMenus}
                                class="flex items-center gap-3 px-3 py-2.5 rounded-xl text-sm font-medium hover:bg-secondary-hover"
                            >
                                <span>{$_("install-on-phone")}</span>
                            </a>
                            <a
                                href="/settings/profile"
                                onclick={closeMenus}
                                class="flex items-center gap-3 px-3 py-2.5 rounded-xl text-sm font-medium hover:bg-secondary-hover"
                            >
                                <span>{$_("settings")}</span>
                            </a>
                            <button
                                type="button"
                                onclick={toggleTheme}
                                class="w-full flex items-center gap-3 px-3 py-2.5 rounded-xl text-sm font-medium text-left hover:bg-secondary-hover"
                            >
                                <span>
                                    {$theme === "light"
                                        ? $_("dark-mode", { default: "Mod întunecat" })
                                        : $_("light-mode", { default: "Mod luminos" })}
                                </span>
                            </button>
                            <button
                                type="button"
                                onclick={handleLogout}
                                class="w-full flex items-center gap-3 px-3 py-2.5 rounded-xl text-sm font-medium text-left text-sos hover:bg-danger-bg/60 dark:hover:bg-secondary-hover"
                            >
                                <span>{$_("logout")}</span>
                            </button>
                        </div>
                    {/if}
                </div>
            {/if}
        </div>

        <div class="flex md:hidden items-center gap-2 shrink-0">
            <button
                type="button"
                aria-label={mobileMenuOpen ? $_("site-nav-close-menu") : $_("site-nav-open-menu")}
                aria-expanded={mobileMenuOpen}
                onclick={() => {
                    mobileMenuOpen = !mobileMenuOpen;
                }}
                class="w-10 h-10 rounded-full border border-input-border/80 bg-menu-background inline-flex items-center justify-center text-content hover:bg-secondary-hover transition-colors"
            >
                <svg class="w-5 h-5" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round">
                    {#if mobileMenuOpen}
                        <path d="M6 6L18 18M18 6L6 18" />
                    {:else}
                        <path d="M4 7H20M4 12H20M4 17H20" />
                    {/if}
                </svg>
            </button>
        </div>
    </div>

    {#if mobileMenuOpen}
        <div
            class="md:hidden absolute top-[76px] inset-x-0 bg-menu-background border-b border-input-border/70 px-4 py-4 shadow-lg space-y-2 z-50"
        >
            <nav aria-label="Navigare mobilă" class="flex flex-col gap-1">
                <a href="/map" onclick={closeMenus} class="px-3 py-2.5 rounded-xl text-[15px] font-semibold {activeTab === 'map' ? 'bg-mint text-forest dark:bg-secondary-hover dark:text-primary' : 'text-content/85 hover:bg-secondary-hover'}">{$_("site-nav-map")}</a>
                <a href="/trails" onclick={closeMenus} class="px-3 py-2.5 rounded-xl text-[15px] font-semibold {activeTab === 'trails' ? 'bg-mint text-forest dark:bg-secondary-hover dark:text-primary' : 'text-content/85 hover:bg-secondary-hover'}">{$_("site-nav-trails")}</a>
                <a href="/comunitate" onclick={closeMenus} class="px-3 py-2.5 rounded-xl text-[15px] font-semibold {activeTab === 'community' ? 'bg-mint text-forest dark:bg-secondary-hover dark:text-primary' : 'text-content/85 hover:bg-secondary-hover'}">{$_("site-nav-community")}</a>
                <a href="/siguranta" onclick={closeMenus} class="px-3 py-2.5 rounded-xl text-[15px] font-semibold {activeTab === 'safety' ? 'bg-mint text-forest dark:bg-secondary-hover dark:text-primary' : 'text-content/85 hover:bg-secondary-hover'}">{$_("site-nav-safety")}</a>
                <a href="/aplicatia" onclick={closeMenus} class="px-3 py-2.5 rounded-xl text-[15px] font-semibold {activeTab === 'app' ? 'bg-mint text-forest dark:bg-secondary-hover dark:text-primary' : 'text-content/85 hover:bg-secondary-hover'}">{$_("site-nav-app")}</a>
            </nav>

            <div class="border-t border-input-border/50 pt-3 flex flex-col gap-2">
                {#if !navUser}
                    <a
                        href="/login"
                        onclick={closeMenus}
                        class="w-full min-h-11 rounded-xl border border-input-border flex items-center justify-center text-sm font-semibold text-content"
                    >
                        {$_("site-nav-login")}
                    </a>
                    <a
                        href="/aplicatia"
                        onclick={closeMenus}
                        class="w-full min-h-11 rounded-full bg-primary text-content-inverse flex items-center justify-center text-sm font-semibold"
                    >
                        {$_("site-nav-get-app")}
                    </a>
                {:else}
                    <a href="/profile/@{navUsername}" onclick={closeMenus} class="px-3 py-2 rounded-xl text-sm font-medium hover:bg-secondary-hover">{$_("profile")}</a>
                    <a href="/settings/profile" onclick={closeMenus} class="px-3 py-2 rounded-xl text-sm font-medium hover:bg-secondary-hover">{$_("settings")}</a>
                    <button type="button" onclick={handleLogout} class="px-3 py-2 rounded-xl text-sm font-medium text-left text-sos hover:bg-danger-bg/60">{$_("logout")}</button>
                {/if}
            </div>
        </div>
    {/if}
</header>

<UrlImportModal bind:this={urlImportModal}></UrlImportModal>
