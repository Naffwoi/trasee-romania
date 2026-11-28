import fs from "node:fs";
import path from "node:path";
import { describe, expect, it } from "vitest";

const WEB_SRC = path.resolve(import.meta.dirname, "../..");

function readSrc(relPath: string): string {
	return fs.readFileSync(path.join(WEB_SRC, relPath), "utf8");
}

describe("RD9 Stream W — shell, home (W0), components.css, and map chrome", () => {
	it("nav_bar.svelte renders sticky top navigation with exact 3 primary links, /login pill, dark-mode contrast, and zero fa-brands", () => {
		const navSrc = readSrc("lib/components/nav_bar.svelte");

		// Sticky top shell instead of bottom 5-tab bar
		expect(navSrc).toMatch(/<header[^>]*class="[^"]*sticky[^"]*top-0[^"]*"/);
		expect(navSrc).not.toContain("fixed bottom-0");
		expect(navSrc).toMatch(/<nav[\s\S]*?class="[^"]*\bapp-navbar\b[^"]*"/);

		// Preserves getFileURL and UrlImportModal contracts for fixtures and authenticated flows
		expect(navSrc).toContain('#lib/util/file_util.ts');
		expect(navSrc).toContain("UrlImportModal");

		// Exact 5 centered links (Hartă, Trasee, Comunitate, Siguranță, Aplicația) + /login + CTA pill
		expect(navSrc).toContain('href="/map"');
		expect(navSrc).toContain('$_("site-nav-map")');
		expect(navSrc).toContain('href="/trails"');
		expect(navSrc).toContain('$_("site-nav-trails")');
		expect(navSrc).toContain('href="/comunitate"');
		expect(navSrc).toContain('$_("site-nav-community")');
		expect(navSrc).toContain('href="/siguranta"');
		expect(navSrc).toContain('$_("site-nav-safety")');
		expect(navSrc).toContain('href="/aplicatia"');
		expect(navSrc).toContain('$_("site-nav-app")');
		expect(navSrc).toContain('href="/login"');
		expect(navSrc).toContain('$_("site-nav-login")');
		expect(navSrc).toContain('$_("site-nav-get-app")');
		expect(navSrc).toContain('h-[76px]');
		expect(navSrc).toMatch(/bg-primary[^"]*text-content-inverse/);
		expect(navSrc).not.toContain("dicebear");
		expect(navSrc).not.toContain("fa-brands");
	});

	it("removes root 307 redirect (+page.server.ts) so / renders W0 WebAcasa", () => {
		expect(fs.existsSync(path.join(WEB_SRC, "routes/+page.server.ts"))).toBe(false);
		expect(fs.existsSync(path.join(WEB_SRC, "routes/+page.ts"))).toBe(true);
	});

	it("+page.svelte renders W0 De ce safety cards, Salvamont 2025 citation, and deletes 3D diorama", () => {
		const homeSrc = readSrc("routes/+page.svelte");

		expect(homeSrc).toMatch(/id="de-ce"/);
		expect(homeSrc).toContain('$_("site-why-heading")');
		expect(homeSrc).toContain('$_("site-why-112-title")');
		expect(homeSrc).toContain('$_("site-why-ble-title")');
		expect(homeSrc).toContain('$_("site-why-signal-title")');
		expect(homeSrc).toContain('$_("site-why-salvamont-title")');
		expect(homeSrc).toContain('$_("site-why-offtrail-title")');
		expect(homeSrc).toContain('$_("site-why-group-title")');
		expect(homeSrc).toContain('$_("site-why-offline-title")');
		expect(homeSrc).toContain('$_("site-why-hazards-title")');
		expect(homeSrc).toContain("https://www.salvamontromania.ro/");
		expect(homeSrc).not.toContain("fa-solid");

		expect(homeSrc).not.toContain("@threlte");
		expect(homeSrc).not.toContain("components/3D");
		expect(homeSrc).not.toContain("wanderer_diorama");
		expect(homeSrc).not.toContain("/md/about.md");
		expect(fs.existsSync(path.join(WEB_SRC, "lib/components/3D"))).toBe(false);
	});

	it("+layout.svelte mounts NavBar and Footer and removes amber demo banner chrome", () => {
		const layoutSrc = readSrc("routes/+layout.svelte");
		const footerSrc = readSrc("lib/components/footer.svelte");

		expect(layoutSrc).toContain("NavBar");
		expect(layoutSrc).toContain("Footer");
		expect(layoutSrc).toMatch(/<Footer\b/);
		expect(layoutSrc).not.toContain("bg-amber-200");

		expect(footerSrc).not.toContain("[CONTACT_EMAIL]");
		expect(footerSrc).toContain("/privacy");
		expect(footerSrc).toContain("/terms");
		expect(footerSrc).toContain("tel:112");
		expect(footerSrc).toContain("tel:0725826668");
		expect(footerSrc).toContain("site-footer-slim-left");
	});

	it("components.css uses text-content-inverse on .btn-primary and bg-sos on .btn-danger", () => {
		const css = readSrc("css/components.css");

		const primaryMatch = css.match(/\.btn-primary\s*\{([^}]*)\}/);
		expect(primaryMatch).not.toBeNull();
		expect(primaryMatch![1]).toContain("text-content-inverse");
		expect(primaryMatch![1]).not.toContain("text-white");

		const dangerMatch = css.match(/\.btn-danger\s*\{([^}]*)\}/);
		expect(dangerMatch).not.toBeNull();
		expect(dangerMatch![1]).toContain("bg-sos");
	});

	it("map/+page.svelte offsets search header below 76px top nav and fixes .filter-badge contrast", () => {
		const mapSrc = readSrc("routes/map/+page.svelte");

		const headerMatch = mapSrc.match(/\.map-search-header\s*\{([^}]*)\}/);
		expect(headerMatch).not.toBeNull();
		expect(headerMatch![1]).toContain("76px");

		const mapPageMatch = mapSrc.match(/\.map-page\s*\{([^}]*)\}/);
		expect(mapPageMatch).not.toBeNull();
		expect(mapPageMatch![1]).toContain("76px");

		const badgeMatch = mapSrc.match(/\.filter-badge\s*\{([^}]*)\}/);
		expect(badgeMatch).not.toBeNull();
		expect(badgeMatch![1]).toContain("var(--content-inverse)");
	});

	it("trail_info_panel.svelte replaces hardcoded text-gray-500 with hiiko semantic classes and tabular-nums", () => {
		const panelSrc = readSrc("lib/components/trail/trail_info_panel.svelte");

		expect(panelSrc).not.toContain("text-gray-500");
		expect(panelSrc).not.toContain("bg-amber-");
		expect(panelSrc).toContain("tabular-nums");
	});
});
