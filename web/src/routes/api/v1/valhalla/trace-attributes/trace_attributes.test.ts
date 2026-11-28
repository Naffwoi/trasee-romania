import type { RequestEvent } from "@sveltejs/kit";
import { beforeEach, describe, expect, it, vi } from "vitest";

const { mockGetValhallaUrl } = vi.hoisted(() => ({
  mockGetValhallaUrl: vi.fn<() => string | null>(() => "http://valhalla.local:8002"),
}));

vi.mock("#lib/server/valhalla.ts", () => ({
  getValhallaUrl: mockGetValhallaUrl,
}));

import { POST } from "./+server";

function makeEvent(
  body: unknown,
  opts?: {
    fetchImpl?: typeof fetch;
    authenticated?: boolean;
    rawBody?: string;
  },
): RequestEvent {
  const payload = opts?.rawBody ?? JSON.stringify(body);
  return {
    request: new Request("http://localhost/api/v1/valhalla/trace-attributes", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: payload,
    }),
    locals: {
      pb: { authStore: { record: opts?.authenticated ? { id: "user" } : null } },
      user: opts?.authenticated ? { id: "user" } : null,
    },
    fetch: opts?.fetchImpl ?? vi.fn(),
  } as unknown as RequestEvent;
}

const VALID_SHAPE = [
  { lat: 45.4, lon: 25.4 },
  { lat: 45.41, lon: 25.41 },
];

const EXPECTED_FILTER_ATTRIBUTES = [
  "edge.surface",
  "edge.use",
  "edge.sac_scale",
  "edge.bicycle_network",
  "edge.mtb_scale",
  "edge.length",
  "edge.mean_elevation",
  "matched.point",
  "matched.distance_from_trace_point",
];

describe("POST /api/v1/valhalla/trace-attributes", () => {
  beforeEach(() => {
    mockGetValhallaUrl.mockReset();
    mockGetValhallaUrl.mockReturnValue("http://valhalla.local:8002");
  });

  it("forwards map_snap request with exact filters to Valhalla and returns normalized edges & matched_points (also for unauthenticated guest planner)", async () => {
    let capturedUrl = "";
    const fetchMock = vi.fn<typeof fetch>(async (input, init) => {
      capturedUrl = String(input);
      return Response.json({
        edges: [
          {
            surface: "gravel",
            use: "track",
            sac_scale: "hiking",
            bicycle_network: 0,
            mtb_scale: 0,
            length: 0.85,
            mean_elevation: 1120,
          },
        ],
        matched_points: [
          { lat: 45.4, lon: 25.4, distance_from_trace_point: 1.2 },
          { lat: 45.41, lon: 25.41, distance_from_trace_point: 0.8 },
        ],
        shape: "ignored_extra_field",
      });
    });

    const event = makeEvent(
      { shape: VALID_SHAPE, costing: "pedestrian" },
      { fetchImpl: fetchMock, authenticated: false },
    );

    const res = await POST(event);

    expect(res.status).toBe(200);
    expect(capturedUrl).toBe("http://valhalla.local:8002/trace_attributes");
    const init = fetchMock.mock.calls[0]?.[1];
    const capturedBody = JSON.parse(String(init?.body)) as Record<string, unknown>;
    expect(capturedBody).toEqual({
      shape: VALID_SHAPE,
      costing: "pedestrian",
      shape_match: "map_snap",
      filters: {
        attributes: EXPECTED_FILTER_ATTRIBUTES,
        action: "include",
      },
    });

    const json = await res.json();
    expect(json).toEqual({
      edges: [
        {
          surface: "gravel",
          use: "track",
          sac_scale: "hiking",
          bicycle_network: 0,
          mtb_scale: 0,
          length: 0.85,
          mean_elevation: 1120,
        },
      ],
      matched_points: [
        { lat: 45.4, lon: 25.4, distance_from_trace_point: 1.2 },
        { lat: 45.41, lon: 25.41, distance_from_trace_point: 0.8 },
      ],
    });
  });

  it("defaults costing to pedestrian and forwards costing_options when supplied", async () => {
    const fetchMock = vi.fn<typeof fetch>(async () => {
      return Response.json({ edges: [] });
    });

    const event = makeEvent(
      {
        shape: VALID_SHAPE,
        costing: "bicycle",
        costing_options: { bicycle: { bicycle_type: "Mountain" } },
      },
      { fetchImpl: fetchMock },
    );

    const res = await POST(event);

    expect(res.status).toBe(200);
    const init = fetchMock.mock.calls[0]?.[1];
    const capturedBody = JSON.parse(String(init?.body)) as Record<string, unknown>;
    expect(capturedBody?.costing).toBe("bicycle");
    expect(capturedBody?.costing_options).toEqual({
      bicycle: { bicycle_type: "Mountain" },
    });
    expect(await res.json()).toEqual({ edges: [], matched_points: [] });
  });

  it("defaults costing to pedestrian when omitted", async () => {
    const fetchMock = vi.fn<typeof fetch>(async () => {
      return Response.json({ edges: [], matched_points: [] });
    });

    const event = makeEvent(
      { shape: VALID_SHAPE },
      { fetchImpl: fetchMock },
    );

    const res = await POST(event);

    expect(res.status).toBe(200);
    const init = fetchMock.mock.calls[0]?.[1];
    const capturedBody = JSON.parse(String(init?.body)) as Record<string, unknown>;
    expect(capturedBody?.costing).toBe("pedestrian");
  });

  it("returns 400 when shape has fewer than 2 points", async () => {
    const fetchMock = vi.fn();
    const event = makeEvent(
      { shape: [{ lat: 45.4, lon: 25.4 }], costing: "pedestrian" },
      { fetchImpl: fetchMock as unknown as typeof fetch },
    );

    const res = await POST(event);

    expect(res.status).toBe(400);
    expect(fetchMock).not.toHaveBeenCalled();
  });

  it("returns 400 when shape exceeds 500 points", async () => {
    const fetchMock = vi.fn();
    const oversizedShape = Array.from({ length: 501 }, (_, i) => ({
      lat: 45.4 + i * 0.0001,
      lon: 25.4 + i * 0.0001,
    }));
    const event = makeEvent(
      { shape: oversizedShape, costing: "pedestrian" },
      { fetchImpl: fetchMock as unknown as typeof fetch },
    );

    const res = await POST(event);

    expect(res.status).toBe(400);
    expect(fetchMock).not.toHaveBeenCalled();
  });

  it("returns 400 when request body is malformed JSON or invalid coordinates", async () => {
    const fetchMock = vi.fn();
    const badJsonEvent = makeEvent(null, {
      rawBody: "{not json",
      fetchImpl: fetchMock as unknown as typeof fetch,
    });
    expect((await POST(badJsonEvent)).status).toBe(400);

    const badCoordEvent = makeEvent(
      {
        shape: [
          { lat: 95, lon: 25.4 },
          { lat: 45.41, lon: 25.41 },
        ],
      },
      { fetchImpl: fetchMock as unknown as typeof fetch },
    );
    expect((await POST(badCoordEvent)).status).toBe(400);
    expect(fetchMock).not.toHaveBeenCalled();
  });

  it("returns 400 with VALHALLA_URL not set when VALHALLA_URL is missing", async () => {
    mockGetValhallaUrl.mockReturnValue(null);
    const fetchMock = vi.fn();
    const event = makeEvent(
      { shape: VALID_SHAPE, costing: "pedestrian" },
      { fetchImpl: fetchMock as unknown as typeof fetch },
    );

    const res = await POST(event);

    expect(res.status).toBe(400);
    expect(await res.json()).toEqual({ message: "VALHALLA_URL not set" });
    expect(fetchMock).not.toHaveBeenCalled();
  });

  it("returns 502 on upstream non-ok response", async () => {
    const fetchMock = vi.fn(async () => new Response("map snap failed", { status: 400 }));
    const event = makeEvent(
      { shape: VALID_SHAPE, costing: "pedestrian" },
      { fetchImpl: fetchMock as unknown as typeof fetch },
    );

    const res = await POST(event);

    expect(res.status).toBe(502);
  });

  it("returns 502 on upstream network error", async () => {
    const fetchMock = vi.fn(async () => {
      throw new Error("ECONNREFUSED");
    });
    const event = makeEvent(
      { shape: VALID_SHAPE, costing: "pedestrian" },
      { fetchImpl: fetchMock as unknown as typeof fetch },
    );

    const res = await POST(event);

    expect(res.status).toBe(502);
  });

  it("returns 502 when upstream returns unexpected payload without edges array", async () => {
    const fetchMock = vi.fn(async () => Response.json({ unexpected: true }));
    const event = makeEvent(
      { shape: VALID_SHAPE, costing: "pedestrian" },
      { fetchImpl: fetchMock as unknown as typeof fetch },
    );

    const res = await POST(event);

    expect(res.status).toBe(502);
  });
});
