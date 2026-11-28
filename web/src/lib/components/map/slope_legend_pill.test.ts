import { addMessages, init } from "svelte-i18n";
import { render } from "svelte/server";
import { describe, expect, it } from "vitest";
import en from "#lib/i18n/locales/en.json" with { type: "json" };
import ro from "#lib/i18n/locales/ro.json" with { type: "json" };
import SlopeLegendPill from "./slope_legend_pill.svelte";

addMessages("ro", ro);
addMessages("en", en);
init({ fallbackLocale: "ro", initialLocale: "ro" });

describe("SlopeLegendPill (S0-25)", () => {
	it("shows 'Pante peste 30°', honest disclaimer, and ANM nivological bulletin link", () => {
		const html = render(SlopeLegendPill, { props: {} }).body.replace(/<!--.*?-->/g, "");

		expect(html).toContain("Pante peste 30°");
		expect(html).not.toContain("Înclinare pantă (avalanșă)");
		expect(html).toContain("Nu e prognoză de avalanșă.");
		expect(html).toContain("https://www.meteoromania.ro/avertizari/buletin-nivometeorologic/");
		expect(html).toContain("Buletinul nivologic ANM");
	});
});
