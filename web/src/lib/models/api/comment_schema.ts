import { z, ZodType } from "zod";
import { TRAIL_CONDITIONS, type Comment } from "../comment";

const CommentIdSchema = z.string().regex(/^[a-z0-9]{15}$/);
const CommentRatingSchema = z.number().int().min(1).max(5);
const CommentConditionSchema = z.enum(TRAIL_CONDITIONS);
const CommentConditionsSchema = z.array(CommentConditionSchema).max(9);

const CommentCreateSchema = z.object({
    id: CommentIdSchema.optional(),
    text: z.string(),
    author: z.string().length(15),
    trail: z.string(),
    rating: CommentRatingSchema.optional(),
    conditions: CommentConditionsSchema.optional(),
}) satisfies ZodType<Comment>;

const CommentUpdateSchema = z.object({
    id: CommentIdSchema.optional(),
    text: z.string().optional(),
    rating: CommentRatingSchema.optional(),
    conditions: CommentConditionsSchema.optional(),
}) satisfies ZodType<Partial<Comment>>;

export { CommentCreateSchema, CommentUpdateSchema, CommentConditionSchema };