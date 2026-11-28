import type { Trail } from '#lib/models/trail.ts';
import { Collection, handleError, uploadCreate } from '#lib/util/api_util.ts';
import { truncateTrailDates } from '#lib/util/date_util.ts';
import type { RequestEvent } from '@sveltejs/kit';

/**
 * @swagger
 * /api/v1/trail/form:
 *   put:
 *     summary: Create trail with file upload
 *     description: Creates a new trail with file upload (GPX/photos) and date normalization
 *     tags:
 *       - Trails
 *     requestBody:
 *       required: true
 *       content:
 *         multipart/form-data:
 *           schema:
 *             $ref: '#/components/schemas/TrailCreateInput'
 *     responses:
 *       201:
 *         description: Trail created
 *         content:
 *           application/json:
 *             schema:
 *               $ref: '#/components/schemas/Trail'
 *       400:
 *         description: Bad Request
 *       500:
 *         description: Internal Server Error
 */
export async function PUT(event: RequestEvent) {
    try {        
        const r = await uploadCreate<Trail>(event, Collection.trails)
        truncateTrailDates(r);
        return Response.json(r);
    } catch (e) {
        return handleError(e)
    }
}