import type { Actor } from "./activitypub/actor";

export const TRAIL_CONDITIONS = [
    "marcaj_bun",
    "marcaj_sters",
    "noroi",
    "gheata",
    "zapada",
    "copac_cazut",
    "izvorul_curge",
    "aglomerat",
    "liniste",
] as const;

export type TrailCondition = (typeof TRAIL_CONDITIONS)[number];

export class Comment {
    id?: string;
    text: string;
    author: string;
    trail: string;
    rating?: number;
    conditions?: TrailCondition[];
    created?: string;
    updated?: string;
    iri?: string;
    expand?: {
        author: Actor
    }

    constructor(
        text: string,
        author: string,
        trail: string,
        rating?: number,
        conditions?: TrailCondition[],
    ) {
        this.text = text;
        this.author = author;
        this.trail = trail;
        this.rating = rating;
        this.conditions = conditions;
    }
}