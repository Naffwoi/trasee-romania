import { z, ZodType } from "zod";
import type { Waypoint } from "../waypoint";
import { isSafeFontAwesomeSlug } from "#lib/util/location_icon_util.ts";

const iconSlugSchema = z.string().refine(isSafeFontAwesomeSlug, {
    message: "Invalid icon slug",
});

const WaypointCreateSchema = z.object({
    id: z.string().length(15).optional(),
    name: z.string().optional(),
    description: z.string().optional(),
    lat: z.coerce.number().min(-90).max(90),
    lon: z.coerce.number().min(-180).max(180),
    distance_from_start: z.coerce.number().min(0).optional(),
    icon: iconSlugSchema.optional(),
    author: z.string().length(15),
    photos: z.array(z.string()).default([]),
    trail: z.string().length(15).optional()
}) satisfies ZodType<Partial<Waypoint>>

const WaypointUpdateSchema = z.object({
    name: z.string().optional(),
    description: z.string().optional(),
    lat: z.coerce.number().min(-90).max(90).optional(),
    lon: z.coerce.number().min(-180).max(180).optional(),
    distance_from_start: z.coerce.number().min(0).optional(),
    icon: iconSlugSchema.default("circle").optional(),
    photos: z.array(z.string()).optional(),
    "photos-": z.string().optional(),
    "photos+": z.string().optional(),
}) satisfies ZodType<Partial<Waypoint>>

export { WaypointCreateSchema, WaypointUpdateSchema };
