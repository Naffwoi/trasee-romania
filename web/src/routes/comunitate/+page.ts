import type { Load } from "@sveltejs/kit";

export interface CommunityReelItem {
	id: string;
	summitLogId: string;
	trailId: string;
	trailName: string;
	location: string;
	photoUrl: string;
	photoIndex: number;
	photoCount: number;
	polyline: string;
	showStart: boolean;
	activityType: string;
	authorId: string;
	authorName: string;
	authorHandle: string;
	authorAvatar: string;
	created: string;
	distanceM?: number;
	elevationGainM?: number;
	durationS?: number;
	text: string;
	likeCount: number;
	likedByMe: boolean;
	commentCount: number;
}

export interface CommunityReelsPageData {
	items: CommunityReelItem[];
	nextCursor: string;
	hasMore: boolean;
	loadError: boolean;
}

export function _parseCommunityReelsPayload(raw: unknown): {
	items: CommunityReelItem[];
	nextCursor: string;
	hasMore: boolean;
} {
	if (!raw || typeof raw !== "object") {
		return { items: [], nextCursor: "", hasMore: false };
	}
	const record = raw as Record<string, unknown>;
	const items = Array.isArray(record.items) ? (record.items as CommunityReelItem[]) : [];
	const nextCursor = typeof record.nextCursor === "string" ? record.nextCursor : "";
	const hasMore = Boolean(record.hasMore) && nextCursor.length > 0;
	return { items, nextCursor, hasMore };
}

export const load: Load = async ({ fetch }): Promise<CommunityReelsPageData> => {
	try {
		const res = await fetch("/api/v1/community/reels?tab=country&limit=18", {
			headers: { Accept: "application/json" },
		});
		if (!res.ok) {
			return { items: [], nextCursor: "", hasMore: false, loadError: true };
		}
		const body: unknown = await res.json();
		const parsed = _parseCommunityReelsPayload(body);
		return {
			...parsed,
			loadError: false,
		};
	} catch {
		return { items: [], nextCursor: "", hasMore: false, loadError: true };
	}
};
