import { proxyPbSend } from "#lib/server/backend_proxy.ts";
import type { RequestEvent } from "@sveltejs/kit";

/**
 * @swagger
 * /api/v1/plugin-system/category-remap/apply:
 *   post:
 *     summary: Apply plugin category remap
 *     description: Updates imported trails to the category configured for their stored provider category in the current plugin instance mapping.
 *     tags:
 *       - Plugins
 *     requestBody:
 *       required: true
 *       content:
 *         application/json:
 *           schema:
 *             type: object
 *             required:
 *               - instanceId
 *             properties:
 *               instanceId:
 *                 type: string
 *                 description: Plugin instance record ID
 *     responses:
 *       200:
 *         description: Remap result
 *       400:
 *         description: Bad Request
 *       401:
 *         description: Unauthorized
 *       404:
 *         description: Not Found
 *       500:
 *         description: Internal Server Error
 */
export async function POST(event: RequestEvent) {
    return proxyPbSend(event, "/plugins/category-remap/apply", "POST");
}
