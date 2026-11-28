import { expect, test } from "@playwright/test";

const BANNED_SAFETY_RE = /satelit|overdue|întârziere automată|avalanș/i;
const BANNED_TRAIL_COUNT_RE = /1\s*[.,]?\s*200\+\s*trasee/i;

test.use({ storageState: { cookies: [], origins: [] } });

function parseRgb(color: string): [number, number, number] | null {
	const match = color.match(/rgba?\(\s*(\d+)\s*,\s*(\d+)\s*,\s*(\d+)/);
	if (!match) return null;
	return [Number(match[1]), Number(match[2]), Number(match[3])];
}

function relativeLuminance([r, g, b]: [number, number, number]): number {
	const toLinear = (c: number) => {
		const v = c / 255;
		return v <= 0.03928 ? v / 12.92 : ((v + 0.055) / 1.055) ** 2.4;
	};
	return 0.2126 * toLinear(r) + 0.7152 * toLinear(g) + 0.0722 * toLinear(b);
}

function contrastRatio(fg: [number, number, number], bg: [number, number, number]): number {
	const l1 = relativeLuminance(fg);
	const l2 = relativeLuminance(bg);
	return (Math.max(l1, l2) + 0.05) / (Math.min(l1, l2) + 0.05);
}

test.describe("RD9 Site Honesty, Navigation, 360px Layout & Dark Mode Contrast", () => {
	test("top nav links match exact routes /map, /aplicatia, /comunitate, /login", async ({
		page,
	}) => {
		await page.goto("/");

		const nav = page.locator("header nav, nav").first();
		await expect(nav).toBeVisible();

		const expectedLinks: Array<{ href: string; label: RegExp }> = [
			{ href: "/map", label: /^(Hartă|Map)$/i },
			{ href: "/aplicatia", label: /^(Aplicația|App)$/i },
			{ href: "/comunitate", label: /^(Comunitate|Community)$/i },
			{ href: "/login", label: /^(Intră|Sign in)$/i },
		];

		for (const item of expectedLinks) {
			const link = nav.locator(`a[href="${item.href}"]`).first();
			await expect(link).toBeVisible();
			await expect(link).toHaveText(item.label);
		}
	});

	test("home (/) renders 'De ce?' heading with honest SOS pillars", async ({ page }) => {
		await page.goto("/");

		const whyHeading = page.getByRole("heading", { name: /^(De ce\?|Why\?)$/i });
		await expect(whyHeading).toBeVisible();

		const bodyText = await page.locator("body").innerText();
		expect(bodyText).toMatch(/Bluetooth către cei din jur|Bluetooth to nearby hikers/i);
		expect(bodyText).toMatch(/Coordonate pentru 112|Coordinates for 112/i);
		expect(bodyText).toMatch(/Salvamont pe hartă|Salvamont on the map/i);
		expect(bodyText).toMatch(/Contact de urgență|Emergency contact/i);
	});

	test("zero banned safety claims or fake trail counts on /, /aplicatia, /siguranta", async ({
		page,
	}) => {
		for (const path of ["/", "/aplicatia", "/siguranta"]) {
			await page.goto(path);
			await page.waitForLoadState("networkidle");
			const text = await page.locator("body").innerText();
			expect(text, `Banned safety claim found on ${path}`).not.toMatch(BANNED_SAFETY_RE);
			expect(text, `Banned trail count found on ${path}`).not.toMatch(BANNED_TRAIL_COUNT_RE);
		}
	});

	test("360px viewport has zero horizontal overflow across public & auth routes", async ({
		page,
	}) => {
		await page.setViewportSize({ width: 360, height: 780 });

		for (const path of ["/", "/comunitate", "/aplicatia", "/siguranta", "/login", "/register"]) {
			await page.goto(path);
			await page.waitForLoadState("networkidle");
			const metrics = await page.evaluate(() => ({
				scrollWidth: document.documentElement.scrollWidth,
				clientWidth: document.documentElement.clientWidth,
			}));
			expect(
				metrics.scrollWidth,
				`Horizontal overflow on ${path} at 360px: scrollWidth=${metrics.scrollWidth} > clientWidth=${metrics.clientWidth}`,
			).toBeLessThanOrEqual(metrics.clientWidth);
		}
	});

	test("dark mode primary buttons are visible with crisp WCAG AA contrast", async ({ page }) => {
		await page.addInitScript(() => {
			localStorage.setItem("theme", "dark");
		});

		for (const path of ["/", "/aplicatia", "/comunitate", "/login"]) {
			await page.goto(path);
			await page.evaluate(() => {
				document.documentElement.classList.remove("light");
				document.documentElement.classList.add("dark");
			});

			const primaryCta = page.locator(".bg-primary, .btn-primary").first();
			await expect(primaryCta, `Expected a primary CTA on ${path}`).toBeVisible();

			const colors = await primaryCta.evaluate((el) => {
				const style = window.getComputedStyle(el);
				return {
					color: style.color,
					backgroundColor: style.backgroundColor,
				};
			});

			const fg = parseRgb(colors.color);
			const bg = parseRgb(colors.backgroundColor);
			expect(fg, `Could not parse fg color on ${path}: ${colors.color}`).not.toBeNull();
			expect(bg, `Could not parse bg color on ${path}: ${colors.backgroundColor}`).not.toBeNull();

			const ratio = contrastRatio(fg!, bg!);
			expect(
				ratio,
				`Low dark-mode primary button contrast on ${path}: ${ratio.toFixed(2)} (fg=${colors.color}, bg=${colors.backgroundColor})`,
			).toBeGreaterThanOrEqual(4.5);
		}
	});
});
