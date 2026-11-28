import type { Category } from "#lib/models/category.ts";
import type { Subcategory } from "#lib/models/subcategory.ts";
import type { TrailFilter } from "#lib/models/trail.ts";
import { trailSearchFilters, type TrailSearchFilterId } from "#lib/models/trail_search_settings.ts";
import {
    displayCategoryIcon,
    displayCategoryName,
    displaySubcategoryIcon,
    displaySubcategoryLabel,
} from "#lib/util/category_util.ts";
import { formatDistance, formatElevation } from "#lib/util/format_util.ts";
import { noSubcategoryFilterCategory, noSubcategoryFilterValue } from "#lib/util/trail_filter_util.ts";
import { toDraft, type TrailSearchDraft } from "#lib/util/trail_search_draft.ts";

export function hasSearchPlace(value: TrailSearchDraft): boolean {
    return Number.isFinite(value.near.lat) && Number.isFinite(value.near.lon);
}

export function formatSearchLocationName(value: TrailSearchDraft): string {
    return value.near.name || `${value.near.lat?.toFixed(3)}, ${value.near.lon?.toFixed(3)}`;
}

export function sidebarHeadingIcon(
    editor: TrailSearchFilterId,
    fallback: string,
    completed: boolean | undefined,
): string | null {
    switch (editor) {
        case "activity":
            return null;
        case "distance":
            return "fa-left-right";
        case "difficulty":
            return "fa-gauge";
        case "completed":
            return completed === undefined
                ? null
                : completed
                  ? "fa-flag-checkered"
                  : "fa-compass-drafting";
        default:
            return fallback;
    }
}

export function isSearchEditorActive(
    editor: TrailSearchFilterId,
    value: TrailSearchDraft,
    defaults: TrailFilter,
): boolean {
    switch (editor) {
        case "activity":
            return value.category.length > 0 || value.subcategory.length > 0;
        case "location":
            return hasSearchPlace(value);
        case "distance":
            return value.distanceMin > 0 || value.distanceMax < value.distanceLimit;
        case "difficulty":
            return value.difficulty.length > 0 && value.difficulty.length < 3;
        case "tags":
            return value.tags.length > 0;
        case "author":
            return Boolean(value.author);
        case "visibility":
            return (
                value.public !== defaults.public ||
                value.private !== defaults.private ||
                value.shared !== defaults.shared
            );
        case "completed":
            return value.completed !== undefined;
        case "gain":
            return value.elevationGainMin > 0 || value.elevationGainMax < value.elevationGainLimit;
        case "loss":
            return value.elevationLossMin > 0 || value.elevationLossMax < value.elevationLossLimit;
        case "date":
            return Boolean(value.startDate || value.endDate);
        case "liked":
            return Boolean(value.liked);
    }
}

export function compactRange(
    min: number,
    max: number,
    limit: number,
    format: (value: number) => string,
): string {
    const shorter = (value: number) => format(value).replace(/\.0+(?=\s)/, "");
    if (min === 0) return `≤ ${shorter(max)}`;
    if (max >= limit) return `≥ ${shorter(min)}`;
    const lower = shorter(min);
    const upper = shorter(max);
    const suffix = upper.slice(upper.lastIndexOf(" "));
    return `${lower.endsWith(suffix) ? lower.slice(0, -suffix.length) : lower}–${upper}`;
}

export function compactDates(value: TrailSearchDraft, localeValue: string | null | undefined): string {
    const date = (raw: string) => {
        const parsed = new Date(`${raw}T00:00:00Z`);
        return Number.isFinite(parsed.getTime())
            ? new Intl.DateTimeFormat(localeValue ?? "en", {
                  dateStyle: "short",
                  timeZone: "UTC",
              }).format(parsed)
            : raw;
    };
    if (!value.startDate) return `≤ ${date(value.endDate!)}`;
    if (!value.endDate) return `≥ ${date(value.startDate)}`;
    return `${date(value.startDate)}–${date(value.endDate)}`;
}

export function visibilityText(value: TrailSearchDraft, t: (key: string) => string): string {
    return (
        [value.private && t("private"), value.public && t("public"), value.shared && t("shared")]
            .filter(Boolean)
            .join(", ") || "–"
    );
}

export function buildSearchSummary(params: {
    value: TrailSearchDraft;
    defaults: TrailFilter;
    categories: Category[];
    subcategories: Subcategory[];
    authorLabels: Record<string, string>;
    localeValue: string | null | undefined;
    t: (key: string) => string;
}): { key: string; label: string; text?: string }[] {
    const { value, defaults, categories, subcategories, authorLabels, localeValue, t } = params;
    const difficultyName = (d: number) => t(["easy", "moderate", "difficult"][d]);
    const chips: { key: string; label: string; text?: string }[] = [];

    for (const categoryId of value.category) {
        const category = categories.find((item) => item.id === categoryId);
        if (category) {
            const subs = subcategories
                .filter((item) => item.category === categoryId && value.subcategory.includes(item.id))
                .map((item) => displaySubcategoryLabel(item, localeValue));
            if (value.subcategory.includes(noSubcategoryFilterValue(categoryId))) {
                subs.push(t("no-subcategory"));
            }
            chips.push({
                key: `category:${categoryId}`,
                label: [displayCategoryName(category, localeValue), ...subs].join(" / "),
            });
        }
    }
    // Links can select a subcategory without a parent category.
    for (const sub of subcategories.filter(
        (item) => value.subcategory.includes(item.id) && !value.category.includes(item.category),
    )) {
        chips.push({
            key: `subcategory:${sub.id}`,
            label: displaySubcategoryLabel(sub, localeValue),
        });
    }
    if (hasSearchPlace(value)) {
        chips.push({
            key: "location",
            label: `${formatSearchLocationName(value)} · ${formatDistance(value.near.radius)}`,
        });
    }
    if (isSearchEditorActive("distance", value, defaults)) {
        chips.push({
            key: "distance",
            label: `${t("distance")}: ${formatDistance(value.distanceMin)} – ${formatDistance(value.distanceMax)}`,
            text: compactRange(value.distanceMin, value.distanceMax, value.distanceLimit, formatDistance),
        });
    }
    if (isSearchEditorActive("difficulty", value, defaults)) {
        chips.push({
            key: "difficulty",
            label: value.difficulty.map(difficultyName).join(", "),
        });
    }
    if (value.tags.length) {
        chips.push({
            key: "tags",
            label: `${t("tags")}: ${value.tags.join(", ")}`,
            text: value.tags.join(", "),
        });
    }
    if (value.author) {
        chips.push({
            key: "author",
            label: authorLabels[value.author]
                ? `${t("author")}: ${authorLabels[value.author]}`
                : t("author"),
            text: authorLabels[value.author] || t("author"),
        });
    }
    if (
        value.public !== defaults.public ||
        value.private !== defaults.private ||
        value.shared !== defaults.shared
    ) {
        chips.push({
            key: "visibility",
            label: `${t("visibilty-status")}: ${visibilityText(value, t)}`,
            text: visibilityText(value, t),
        });
    }
    if (value.elevationGainMin > 0 || value.elevationGainMax < value.elevationGainLimit) {
        chips.push({
            key: "gain",
            label: `${t("elevation-gain")}: ${formatElevation(value.elevationGainMin)} – ${formatElevation(value.elevationGainMax)}`,
            text: compactRange(
                value.elevationGainMin,
                value.elevationGainMax,
                value.elevationGainLimit,
                formatElevation,
            ),
        });
    }
    if (value.elevationLossMin > 0 || value.elevationLossMax < value.elevationLossLimit) {
        chips.push({
            key: "loss",
            label: `${t("elevation-loss")}: ${formatElevation(value.elevationLossMin)} – ${formatElevation(value.elevationLossMax)}`,
            text: compactRange(
                value.elevationLossMin,
                value.elevationLossMax,
                value.elevationLossLimit,
                formatElevation,
            ),
        });
    }
    if (value.startDate || value.endDate) {
        chips.push({
            key: "date",
            label: `${t("date")}: ${value.startDate ?? "…"} – ${value.endDate ?? "…"}`,
            text: compactDates(value, localeValue),
        });
    }
    if (value.liked) chips.push({ key: "liked", label: t("liked"), text: "" });
    if (value.completed !== undefined) {
        chips.push({
            key: "completed",
            label: value.completed ? t("completed") : t("not-completed"),
        });
    }
    if (value.trainAccessible) chips.push({ key: "trainAccessible", label: "Cu trenul", text: "" });
    if (value.isLoop) chips.push({ key: "isLoop", label: t("loop-trail"), text: "" });
    return chips;
}

export function appliedSummaryIcon(
    key: string,
    categories: Category[],
    subcategories: Subcategory[],
): string {
    if (key === "trainAccessible") return "fa-train";
    if (key === "isLoop") return "fa-rotate";
    if (key.startsWith("category:")) {
        return displayCategoryIcon(categories.find((category) => category.id === key.slice(9)));
    }
    if (key.startsWith("subcategory:")) {
        const subcategory = subcategories.find((sub) => sub.id === key.slice(12));
        return displaySubcategoryIcon(
            subcategory,
            categories.find((category) => category.id === subcategory?.category),
        );
    }
    return trailSearchFilters.find((editor) => editor.id === key)?.icon ?? "fa-filter";
}

export function removeSummaryKeyFromDraft(
    key: string,
    source: TrailFilter | TrailSearchDraft,
    defaults: TrailFilter,
    subcategories: Subcategory[],
): TrailSearchDraft {
    const next = toDraft(source);
    if (key.startsWith("category:")) {
        const categoryId = key.slice(9);
        next.category = next.category.filter((item) => item !== categoryId);
        const ids = subcategories.filter((item) => item.category === categoryId).map((item) => item.id);
        next.subcategory = next.subcategory.filter(
            (item) => !ids.includes(item) && noSubcategoryFilterCategory(item) !== categoryId,
        );
    } else if (key.startsWith("subcategory:")) {
        next.subcategory = next.subcategory.filter((item) => item !== key.slice(12));
    } else {
        switch (key) {
            case "location":
                next.near = { radius: defaults.near.radius };
                break;
            case "distance":
                next.distanceMin = 0;
                next.distanceMax = next.distanceLimit;
                break;
            case "difficulty":
                next.difficulty = [...defaults.difficulty];
                break;
            case "tags":
                next.tags = [];
                break;
            case "author":
                next.author = "";
                break;
            case "visibility":
                next.public = defaults.public;
                next.private = defaults.private;
                next.shared = defaults.shared;
                break;
            case "gain":
                next.elevationGainMin = 0;
                next.elevationGainMax = next.elevationGainLimit;
                break;
            case "loss":
                next.elevationLossMin = 0;
                next.elevationLossMax = next.elevationLossLimit;
                break;
            case "date":
                next.startDate = undefined;
                next.endDate = undefined;
                break;
            case "liked":
                next.liked = false;
                break;
            case "completed":
                next.completed = undefined;
                break;
            case "trainAccessible":
                next.trainAccessible = false;
                break;
            case "isLoop":
                next.isLoop = false;
                break;
        }
    }
    return next;
}
