import { describe, expect, it, vi } from "vitest";
import { CommentCreateSchema, CommentUpdateSchema } from "#lib/models/api/comment_schema.ts";
import { PUT } from "./+server";
import { POST as UPDATE } from "./[id]/+server";

function mockPutEvent(body: unknown) {
	const create = vi.fn(async (data: Record<string, unknown>) => ({
		id: data.id ?? "cmt123456789012",
		...data,
	}));
	const url = new URL("http://localhost/api/v1/comment");
	const event = {
		url,
		request: new Request(url.toString(), {
			method: "PUT",
			headers: { "content-type": "application/json" },
			body: JSON.stringify(body),
		}),
		locals: {
			pb: {
				collection: vi.fn(() => ({ create })),
			},
		},
	} as never;
	return { event, create };
}

function mockUpdateEvent(id: string, body: unknown) {
	const update = vi.fn(async (_id: string, data: Record<string, unknown>) => ({
		id,
		...data,
	}));
	const url = new URL(`http://localhost/api/v1/comment/${id}`);
	const event = {
		params: { id },
		url,
		request: new Request(url.toString(), {
			method: "POST",
			headers: { "content-type": "application/json" },
			body: JSON.stringify(body),
		}),
		locals: {
			pb: {
				collection: vi.fn(() => ({ update })),
			},
		},
	} as never;
	return { event, update };
}

describe("PUT /api/v1/comment & comment schemas", () => {
	it("accepts optional id, rating (1..5), and conditions (max 9 enum values) and forwards them to PocketBase", async () => {
		const payload = {
			id: "abc1234567890xy",
			text: "Traseu curat, marcaj excelent",
			author: "act123456789012",
			trail: "trl123456789012",
			rating: 5,
			conditions: ["marcaj_bun", "izvorul_curge", "liniste"],
		};
		const { event, create } = mockPutEvent(payload);

		const res = await PUT(event);
		expect(res.status).toBe(200);
		expect(create).toHaveBeenCalledWith(payload, { requestKey: null });
	});

	it("returns 400 error envelope for invalid rating (0, 6, float)", async () => {
		for (const badRating of [0, 6, 3.5, -1]) {
			const { event, create } = mockPutEvent({
				text: "Test",
				author: "act123456789012",
				trail: "trl123456789012",
				rating: badRating,
			});

			const res = await PUT(event);
			expect(res.status).toBe(400);
			const body = await res.json();
			expect(body.code).toBe("bad_request");
			expect(body.message).toBe("invalid_params");
			expect(body.details?.issues?.length).toBeGreaterThan(0);
			expect(create).not.toHaveBeenCalled();
		}
	});

	it("rejects invalid id format, unknown conditions, or more than 9 conditions", async () => {
		// Invalid id (uppercase or wrong length)
		expect(
			CommentCreateSchema.safeParse({
				id: "ABC123456789012",
				text: "ok",
				author: "act123456789012",
				trail: "trl123456789012",
			}).success,
		).toBe(false);
		expect(
			CommentCreateSchema.safeParse({
				id: "short",
				text: "ok",
				author: "act123456789012",
				trail: "trl123456789012",
			}).success,
		).toBe(false);

		// Unknown condition enum value
		const { event } = mockPutEvent({
			text: "ok",
			author: "act123456789012",
			trail: "trl123456789012",
			conditions: ["unknown_condition"],
		});
		const res = await PUT(event);
		expect(res.status).toBe(400);

		// More than 9 conditions
		expect(
			CommentCreateSchema.safeParse({
				text: "ok",
				author: "act123456789012",
				trail: "trl123456789012",
				conditions: [
					"marcaj_bun",
					"marcaj_sters",
					"noroi",
					"gheata",
					"zapada",
					"copac_cazut",
					"izvorul_curge",
					"aglomerat",
					"liniste",
					"noroi",
				],
			}).success,
		).toBe(false);
	});

	it("supports rating and conditions in CommentUpdateSchema and rejects invalid update rating with 400", async () => {
		const { event, update } = mockUpdateEvent("cmt123456789012", {
			rating: 4,
			conditions: ["noroi", "copac_cazut"],
		});
		const okRes = await UPDATE(event);
		expect(okRes.status).toBe(200);
		expect(update).toHaveBeenCalledWith(
			"cmt123456789012",
			{ rating: 4, conditions: ["noroi", "copac_cazut"] },
			{},
		);

		expect(CommentUpdateSchema.safeParse({ id: "abc1234567890xy", rating: 1 }).success).toBe(true);

		const bad = mockUpdateEvent("cmt123456789012", { rating: 6 });
		const badRes = await UPDATE(bad.event);
		expect(badRes.status).toBe(400);
		const body = await badRes.json();
		expect(body.code).toBe("bad_request");
		expect(bad.update).not.toHaveBeenCalled();
	});
});
