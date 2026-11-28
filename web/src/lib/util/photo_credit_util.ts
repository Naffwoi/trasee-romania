import type { Trail, TrailPhotoCredit } from "#lib/models/trail.ts";
import { getFileURL } from "#lib/util/file_util.ts";
import { safeCreditHref } from "#lib/util/safe_credit_href.ts";

const UNSPLASH_UTM_SOURCE = "hiiko";
const UNSPLASH_UTM_MEDIUM = "referral";
const LEADING_MASSIF_PREFIX_RE = /^(?:mun[țţt]ii(?:\s+|$))+/i;

function hasDomain(url: unknown, domain: string): boolean {
	const safe = safeCreditHref(url);
	if (!safe) return false;
	try {
		const host = new URL(safe).hostname.toLowerCase();
		return host === domain || host.endsWith(`.${domain}`);
	} catch {
		return false;
	}
}

/**
 * Validates `url` via `safeCreditHref` and appends Unsplash referral UTM params
 * (`utm_source=hiiko&utm_medium=referral`) on `unsplash.com` / `*.unsplash.com`.
 */
export function withUnsplashUtm(url: unknown): string | undefined {
	const safe = safeCreditHref(url);
	if (!safe) return undefined;
	try {
		const parsed = new URL(safe);
		const host = parsed.hostname.toLowerCase();
		if (host === "unsplash.com" || host.endsWith(".unsplash.com")) {
			parsed.searchParams.set("utm_source", UNSPLASH_UTM_SOURCE);
			parsed.searchParams.set("utm_medium", UNSPLASH_UTM_MEDIUM);
			return parsed.toString();
		}
		return safe;
	} catch {
		return undefined;
	}
}

export function isIllustrativeCredit(credit: TrailPhotoCredit | null | undefined): boolean {
	if (!credit || typeof credit !== "object") return false;
	return typeof credit.match === "string" && credit.match.trim().toLowerCase() === "illustrative";
}

export function isUnsplashCredit(credit: TrailPhotoCredit | null | undefined): boolean {
	if (!credit || typeof credit !== "object") return false;
	if (typeof credit.source_name === "string" && credit.source_name.toLowerCase().includes("unsplash")) {
		return true;
	}
	return (
		hasDomain(credit.source_url, "unsplash.com") ||
		hasDomain(credit.author_url, "unsplash.com") ||
		hasDomain(credit.image_url, "unsplash.com")
	);
}

export function isPexelsCredit(credit: TrailPhotoCredit | null | undefined): boolean {
	if (!credit || typeof credit !== "object") return false;
	if (typeof credit.source_name === "string" && credit.source_name.toLowerCase().includes("pexels")) {
		return true;
	}
	return (
		hasDomain(credit.source_url, "pexels.com") ||
		hasDomain(credit.author_url, "pexels.com") ||
		hasDomain(credit.image_url, "pexels.com")
	);
}

/**
 * Strips any leading "Munții " prefix (including diacritic-free/repeated forms) so
 * localized labels like "Imagine ilustrativă · Munții {massif}" never duplicate "Munții".
 */
export function cleanMassifLabel(location: string | null | undefined): string {
	if (typeof location !== "string") return "";
	return location.trim().replace(LEADING_MASSIF_PREFIX_RE, "").trim();
}

export type TrailPhotoSourceRecord = Pick<Trail, "id" | "photos" | "photo_credits"> & {
	collectionId?: string;
	collectionName?: string;
};

/**
 * Resolves header/gallery photos for a trail: prepends uploaded trail photos via `getFileURL`,
 * appends safe hotlink `image_url` entries when `hotlink_required` is true, and falls back to
 * `fallbackPhotos` when neither source yields a photo.
 */
export function resolveTrailHeaderPhotos(
	trail: TrailPhotoSourceRecord | null | undefined,
	fallbackPhotos: string[],
	thumb: string = "600x0",
): string[] {
	if (!trail || typeof trail !== "object") {
		return [...fallbackPhotos];
	}

	const resolved: string[] = [];
	const seen = new Set<string>();
	const thumbArg = thumb || undefined;

	if (Array.isArray(trail.photos)) {
		for (const file of trail.photos) {
			if (typeof file !== "string" || !file.trim()) continue;
			const url = getFileURL(trail, file, thumbArg);
			if (url && !seen.has(url)) {
				seen.add(url);
				resolved.push(url);
			}
		}
	}

	if (Array.isArray(trail.photo_credits)) {
		for (const credit of trail.photo_credits) {
			if (!credit || typeof credit !== "object" || !credit.hotlink_required) continue;
			const safeUrl = safeCreditHref(credit.image_url);
			if (safeUrl && !seen.has(safeUrl)) {
				seen.add(safeUrl);
				resolved.push(safeUrl);
			}
		}
	}

	return resolved.length > 0 ? resolved : [...fallbackPhotos];
}
