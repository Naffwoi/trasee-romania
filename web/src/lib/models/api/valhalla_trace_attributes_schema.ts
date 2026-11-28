import { z } from "zod";

const TraceAttributesRequestSchema = z.object({
  shape: z
    .array(
      z.object({
        lat: z.number().min(-90).max(90),
        lon: z.number().min(-180).max(180),
      })
    )
    .min(2, "at_least_two_shape_points")
    .max(500),
  costing: z.enum(["pedestrian", "bicycle"]).default("pedestrian"),
  costing_options: z.record(z.string(), z.unknown()).optional(),
});

export type TraceAttributesEdge = {
  surface?: string;
  use?: string;
  sac_scale?: string;
  bicycle_network?: number;
  mtb_scale?: number | string;
  length?: number;
  mean_elevation?: number;
  [key: string]: unknown;
};

export type TraceAttributesMatchedPoint = {
  lat?: number;
  lon?: number;
  type?: string;
  edge_index?: number;
  distance_along_edge?: number;
  distance_from_trace_point?: number;
  [key: string]: unknown;
};

export type TraceAttributesResponse = {
  edges: TraceAttributesEdge[];
  matched_points: TraceAttributesMatchedPoint[];
};

export { TraceAttributesRequestSchema };
