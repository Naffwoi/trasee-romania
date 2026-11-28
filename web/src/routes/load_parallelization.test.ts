import { describe, expect, it } from "vitest";
import { load as loadHome } from "./+page";
import { load as loadProfileTrails } from "./profile/[handle]/trails/+page";
import { load as loadEditTrail } from "./trail/edit/[id]/+page";
import { load as loadSettingsProfile } from "./settings/profile/+page";
import { load as loadSettingsCategories } from "./settings/categories/+page";
import { lists_show } from "#lib/stores/list_store.ts";

function deferred<T>() {
	let resolve!: (value: T) => void;
	const promise = new Promise<T>((r) => {
		resolve = r;
	});
	return { promise, resolve };
}

const flush = () => new Promise<void>((r) => setTimeout(r, 0));

describe("WEB-12 load parallelization and ordering invariants", () => {
	it("routes/+page.ts parallelizes categories and subcategories (no feed since the hero lost its side column) while gating trails_recommend on categories+subcategories", async () => {
		const catDef = deferred<Response>();
		const subDef = deferred<Response>();
		const recDef = deferred<Response>();
		const started: string[] = [];

		const mockFetch: typeof fetch = (input) => {
			const url = String(input);
			if (url.startsWith("/api/v1/category")) {
				started.push("category");
				return catDef.promise;
			}
			if (url.startsWith("/api/v1/subcategory")) {
				started.push("subcategory");
				return subDef.promise;
			}
			if (url.startsWith("/api/v1/trail/recommend")) {
				started.push("recommend");
				return recDef.promise;
			}
			throw new Error(`Unexpected URL: ${url}`);
		};

		const loadPromise = loadHome({ fetch: mockFetch } as any);

		// Both independent requests start before any resolves; no feed request; recommend MUST NOT start yet
		expect(started).toEqual(["category", "subcategory"]);

		catDef.resolve(Response.json({ items: [{ id: "cat1", name: "Hiking", icon: "person-hiking" }] }));
		await flush();
		// Still waiting on subcategory before trails_recommend starts
		expect(started).not.toContain("recommend");

		subDef.resolve(Response.json({ items: [{ id: "sub1", name: "Alpine", category: "cat1" }] }));
		await flush();
		expect(started).toContain("recommend");

		recDef.resolve(
			Response.json([
				{
					id: "t1",
					name: "Trail 1",
					category_id: "cat1",
					subcategory_id: "sub1",
					_geo: { lat: 45, lng: 25 },
				},
			]),
		);

		const res = (await loadPromise) as any;
		expect(res.trails).toHaveLength(1);
		expect(res.trails[0].expand.category?.id).toBe("cat1");
		expect(res.trails[0].expand.subcategory?.id).toBe("sub1");
	});

	it("routes/profile/[handle]/trails/+page.ts parallelizes metadata fetches while gating profile_trails_index on stores", async () => {
		const catDef = deferred<Response>();
		const subDef = deferred<Response>();
		const subPrefDef = deferred<Response>();
		const trailsDef = deferred<Response>();
		const started: string[] = [];

		const mockFetch: typeof fetch = (input) => {
			const url = String(input);
			if (url.startsWith("/api/v1/category")) {
				started.push("category");
				return catDef.promise;
			}
			if (url.startsWith("/api/v1/user-subcategory-preference")) {
				started.push("subcategory-preference");
				return subPrefDef.promise;
			}
			if (url.startsWith("/api/v1/subcategory")) {
				started.push("subcategory");
				return subDef.promise;
			}
			if (url.startsWith("/api/v1/profile/alice/trails")) {
				started.push("profile-trails");
				return trailsDef.promise;
			}
			throw new Error(`Unexpected URL: ${url}`);
		};

		const loadPromise = loadProfileTrails({
			params: { handle: "alice" },
			fetch: mockFetch,
			parent: async () => ({ actor: { id: "actor1" } }),
		} as any);

		await flush();
		expect(started).toEqual(["category", "subcategory", "subcategory-preference"]);
		expect(started).not.toContain("profile-trails");

		catDef.resolve(Response.json({ items: [{ id: "cat1", name: "Hiking", icon: "person-hiking" }] }));
		subDef.resolve(Response.json({ items: [{ id: "sub1", name: "Alpine", category: "cat1" }] }));
		subPrefDef.resolve(Response.json({ items: [] }));

		await flush();
		expect(started).toContain("profile-trails");

		trailsDef.resolve(
			Response.json({
				page: 1,
				totalPages: 1,
				hits: [
					{
						id: "t1",
						name: "Profile Trail",
						category_id: "cat1",
						subcategory_id: "sub1",
						_geo: { lat: 45, lng: 25 },
					},
				],
			}),
		);

		const res = (await loadPromise) as any;
		expect(res.trails.items).toHaveLength(1);
		expect(res.trails.items[0].expand.category?.id).toBe("cat1");
		expect(res.trails.items[0].expand.subcategory?.id).toBe("sub1");
	});

	it("routes/settings/profile/+page.ts parallelizes categories and categoryPreferences", async () => {
		const catDef = deferred<Response>();
		const prefDef = deferred<Response>();
		const started: string[] = [];

		const mockFetch: typeof fetch = (input) => {
			const url = String(input);
			if (url.startsWith("/api/v1/user-category-preference")) {
				started.push("category-preference");
				return prefDef.promise;
			}
			if (url.startsWith("/api/v1/category")) {
				started.push("category");
				return catDef.promise;
			}
			throw new Error(`Unexpected URL: ${url}`);
		};

		const loadPromise = loadSettingsProfile({ fetch: mockFetch } as any);
		expect(started).toEqual(["category", "category-preference"]);

		catDef.resolve(Response.json({ items: [] }));
		prefDef.resolve(Response.json([]));
		const res = (await loadPromise) as any;
		expect(res).toEqual({ categories: [], categoryPreferences: [] });
	});

	it("routes/settings/categories/+page.ts starts parent() in parallel with metadata fetches", async () => {
		const parentDef = deferred<{ user: { id: string } }>();
		const started: string[] = [];

		const mockFetch: typeof fetch = async (input) => {
			started.push(String(input).split("?")[0]);
			return Response.json({ items: [] });
		};

		const loadPromise = loadSettingsCategories({
			fetch: mockFetch,
			data: { trailUsage: { categories: {}, subcategories: {} } },
			parent: () => parentDef.promise,
		} as any);

		// All 6 API calls start before parent() resolves
		expect(started).toHaveLength(6);
		parentDef.resolve({ user: { id: "u1" } });
		const res = (await loadPromise) as any;
		expect(res.user).toEqual({ id: "u1" });
	});

	it("routes/trail/edit/[id]/+page.ts starts all metadata fetches and trails_show in parallel", async () => {
		const started: string[] = [];
		const resolvers: Array<() => void> = [];

		const mockFetch: typeof fetch = (input) => {
			const url = String(input);
			started.push(url.split("?")[0]);
			return new Promise<Response>((resolve) => {
				resolvers.push(() => {
					if (url.startsWith("/api/v1/trail/trail123")) {
						resolve(
							Response.json({
								id: "trail123",
								name: "Test",
								gpx: "",
								expand: { waypoints_via_trail: [], summit_logs_via_trail: [] },
							}),
						);
					} else {
						resolve(Response.json({ items: [] }));
					}
				});
			});
		};

		const loadPromise = loadEditTrail({
			params: { id: "trail123" },
			url: new URL("http://localhost/trail/edit/trail123"),
			fetch: mockFetch,
		} as any);

		expect(started).toEqual([
			"/api/v1/trail/trail123",
			"/api/v1/category",
			"/api/v1/user-category-preference",
			"/api/v1/subcategory",
			"/api/v1/user-subcategory-preference",
			"/api/v1/list",
		]);
		for (const r of resolvers) r();
		const res = (await loadPromise) as any;
		expect(res.trail.id).toBe("trail123");
	});

	it("lists_show fetches trail GPX files in parallel", async () => {
		const gpx1 = deferred<Response>();
		const gpx2 = deferred<Response>();
		const started: string[] = [];

		const mockFetch: typeof fetch = (input) => {
			const url = String(input);
			started.push(url);
			if (url.startsWith("/api/v1/list/list1")) {
				return Promise.resolve(
					Response.json({
						id: "list1",
						expand: {
							trails: [
								{ id: "t1", collectionId: "trails", gpx: "a.gpx", expand: {} },
								{ id: "t2", collectionId: "trails", gpx: "b.gpx", expand: {} },
							],
						},
					}),
				);
			}
			if (url.includes("a.gpx")) return gpx1.promise;
			if (url.includes("b.gpx")) return gpx2.promise;
			throw new Error(`Unexpected URL: ${url}`);
		};

		const p = lists_show("list1", undefined, mockFetch);
		await flush();
		// Both GPX fetches are in-flight concurrently before either resolves
		expect(started.filter((u) => u.includes(".gpx"))).toHaveLength(2);

		gpx2.resolve(new Response("<gpx>2</gpx>"));
		gpx1.resolve(new Response("<gpx>1</gpx>"));
		const res = await p;
		expect(res.expand.trails[0].expand.gpx_data).toBe("<gpx>1</gpx>");
		expect(res.expand.trails[1].expand.gpx_data).toBe("<gpx>2</gpx>");
	});
});
