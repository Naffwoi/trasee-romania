import {
  TraceAttributesRequestSchema,
  type TraceAttributesResponse,
} from '#lib/models/api/valhalla_trace_attributes_schema.ts';
import { getValhallaUrl } from '#lib/server/valhalla.ts';
import { handleError } from '#lib/util/api_util.ts';
import { json, type RequestEvent } from '@sveltejs/kit';

const TRACE_ATTRIBUTES_FILTER = {
  attributes: [
    'edge.surface',
    'edge.use',
    'edge.sac_scale',
    'edge.bicycle_network',
    'edge.mtb_scale',
    'edge.length',
    'edge.mean_elevation',
    'matched.point',
    'matched.distance_from_trace_point',
  ],
  action: 'include',
} as const;

/**
 * @swagger
 * /api/v1/valhalla/trace-attributes:
 *   post:
 *     summary: Map-match a route shape and return edge surface/waytype/SAC attributes
 *     description: Queries Valhalla's trace_attributes endpoint with map_snap and filtered edge attributes for surface, waytype, SAC scale, and MTB scale analysis.
 *     tags:
 *       - Valhalla
 *     requestBody:
 *       required: true
 *       content:
 *         application/json:
 *           schema:
 *             type: object
 *             required:
 *               - shape
 *             properties:
 *               shape:
 *                 type: array
 *                 minItems: 2
 *                 maxItems: 500
 *                 items:
 *                   type: object
 *                   required: [lat, lon]
 *                   properties:
 *                     lat:
 *                       type: number
 *                       minimum: -90
 *                       maximum: 90
 *                     lon:
 *                       type: number
 *                       minimum: -180
 *                       maximum: 180
 *               costing:
 *                 type: string
 *                 enum: [pedestrian, bicycle]
 *                 default: pedestrian
 *               costing_options:
 *                 type: object
 *     responses:
 *       200:
 *         description: Matched Valhalla edge attributes and matched trace points
 *       400:
 *         description: Invalid request body or missing VALHALLA_URL
 *       502:
 *         description: Valhalla upstream error
 */
export async function POST(event: RequestEvent) {
  try {
    // Check the base before appending the path: null + '/trace_attributes' would
    // be the truthy string "null/trace_attributes".
    const valhallaUrl = getValhallaUrl();
    if (!valhallaUrl) {
      return json({ message: 'VALHALLA_URL not set' }, { status: 400 });
    }
    const traceAttributesUrl = valhallaUrl + '/trace_attributes';

    const body = TraceAttributesRequestSchema.parse(await event.request.json());

    const valhallaReq = {
      shape: body.shape,
      costing: body.costing,
      ...(body.costing_options ? { costing_options: body.costing_options } : {}),
      shape_match: 'map_snap',
      filters: TRACE_ATTRIBUTES_FILTER,
    };

    let res: Response;
    try {
      res = await event.fetch(traceAttributesUrl, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify(valhallaReq),
      });
    } catch {
      return json({ message: 'Valhalla request failed' }, { status: 502 });
    }

    if (!res.ok) {
      const detail = await res.text();
      return json({ message: 'valhalla_error', detail }, { status: 502 });
    }

    let data: unknown;
    try {
      data = await res.json();
    } catch {
      return json(
        { message: 'valhalla_error', detail: 'invalid json response' },
        { status: 502 },
      );
    }

    const parsed = data as { edges?: unknown; matched_points?: unknown } | null;
    if (!parsed || typeof parsed !== 'object' || !Array.isArray(parsed.edges)) {
      return json(
        { message: 'valhalla_error', detail: 'unexpected response shape' },
        { status: 502 },
      );
    }

    const response: TraceAttributesResponse = {
      edges: parsed.edges,
      matched_points: Array.isArray(parsed.matched_points)
        ? parsed.matched_points
        : [],
    };
    return json(response);
  } catch (e: any) {
    return handleError(e);
  }
}
