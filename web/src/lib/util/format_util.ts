import { page } from "$app/state";
import { Parser } from "htmlparser2";

export function formatGroupedInt(value: number): string {
    const rounded = Math.round(value);
    const neg = rounded < 0;
    const digits = Math.abs(rounded).toString().replace(/\B(?=(\d{3})+(?!\d))/g, " ");
    return neg ? `-${digits}` : digits;
}

export function formatDecimal(
    value: number,
    options: { maxDecimals?: number; locale?: string } = {},
): string {
    if (!Number.isFinite(value)) return "-";
    const maxDecimals = options.maxDecimals ?? 1;
    const locale = (options.locale ?? "ro").toLowerCase();
    const sep = locale.startsWith("en") ? "." : ",";
    const factor = Math.pow(10, maxDecimals);
    const scaled = Math.round(value * factor);
    const neg = scaled < 0;
    const absScaled = Math.abs(scaled);
    const whole = Math.floor(absScaled / factor);
    const frac = absScaled % factor;
    const wholeStr = formatGroupedInt(whole);
    const sign = neg && (whole > 0 || frac > 0) ? "-" : "";
    if (maxDecimals <= 0 || frac === 0) {
        return `${sign}${wholeStr}`;
    }
    const fracStr = frac.toString().padStart(maxDecimals, "0").replace(/0+$/, "");
    return `${sign}${wholeStr}${sep}${fracStr}`;
}

export function formatTimeHHMM(seconds?: number) {
    if (seconds == null || !Number.isFinite(seconds)) {
        return "-";
    }
    if (seconds <= 0) {
        return "0 min";
    }

    const totalMinutes = Math.max(1, Math.round(seconds / 60));
    const m = totalMinutes % 60;
    const h = Math.floor(totalMinutes / 60);

    if (h > 0 && m > 0) return `${h} h ${m.toString().padStart(2, "0")}`;
    if (h > 0) return `${h} h`;
    return `${m} min`;
}

export function formatClock24h(date: Date): string {
    const hh = date.getHours().toString().padStart(2, "0");
    const mm = date.getMinutes().toString().padStart(2, "0");
    return `${hh}:${mm}`;
}

/**
 * The single implementation of the display rule: show `moving_duration`
 * (moving time, set only by app recordings) when present, otherwise fall
 * back to `duration` (GPX-derived elapsed time, always present when the
 * trail has a route). Nothing may write `moving_duration` from a GPX
 * recompute -- this function only reads it for display.
 *
 * Typed structurally (not as `Trail`) so partially-expanded records (e.g.
 * feed/search results) can be passed without importing the full model and
 * risking an import cycle.
 */
export function trailDisplayDuration(trail: {
    duration?: number;
    moving_duration?: number;
}): number | undefined {
    return trail.moving_duration != null && trail.moving_duration > 0
        ? trail.moving_duration
        : trail.duration;
}

export function isValidTrailDate(raw: unknown): raw is string | number | Date {
    if (raw === null || raw === undefined || raw === "") return false;
    let candidate: string | number | Date = raw as string | number | Date;
    if (typeof raw === "string") {
        const trimmed = raw.trim();
        if (!trimmed) return false;
        // PocketBase formats datetimes with a space ("0001-01-01 00:00:00.000Z");
        // V8 parses space-separated years < 100 as 2001 unless normalized to ISO 'T'.
        candidate = /^\d{4}-\d{2}-\d{2} /.test(trimmed)
            ? trimmed.replace(" ", "T")
            : trimmed;
    }
    const parsed = new Date(candidate);
    return Number.isFinite(parsed.getTime()) && parsed.getUTCFullYear() > 1971;
}

export function formatDistance(
    meters?: number,
    options: { compact?: boolean; locale?: string } = {},
) {
    if (meters === undefined || !Number.isFinite(meters)) {
        return "-";
    }

    let unit = "metric";
    try {
        unit = page.data?.settings?.unit ?? "metric";
    } catch {
        unit = "metric";
    }

    if (unit == "metric") {
        if (meters >= 1000) {
            const kilometers = meters / 1000;
            if (kilometers >= 100) {
                return `${formatGroupedInt(kilometers)} km`;
            }
            return `${formatDecimal(kilometers, { maxDecimals: 1, locale: options.locale ?? "ro" })} km`;
        } else {
            return `${formatGroupedInt(meters)} m`;
        }
    } else {
        const miles = meters * 0.000621371;
        return `${formatDecimal(miles, { maxDecimals: 1, locale: options.locale ?? "en" })} mi`;
    }
}

export function formatElevation(meters?: number) {
    if (meters === undefined || !Number.isFinite(meters)) {
        return "-";
    }

    let unit = "metric";
    try {
        unit = page.data?.settings?.unit ?? "metric";
    } catch {
        unit = "metric";
    }

    if (unit == "metric") {
        return `${formatGroupedInt(meters)} m`;
    } else {
        const feet = meters * 3.28084;
        return `${formatGroupedInt(feet)} ft`;
    }
}

export function formatSpeed(speed?: number, fractionDigits?: number) {
    if (speed === undefined) {
        return "-";
    }

    const unit = page.data.settings?.unit ?? "metric";

    if (unit == "metric") {
        return `${(speed * 3.6).toFixed(fractionDigits ?? 2)} km/h`
    } else {
        const mph = speed * 3.6 * 0.621371;

        const formattedMph =
            fractionDigits === undefined
                ? Math.round(mph)
                : mph.toFixed(fractionDigits);
        return `${formattedMph} mp/h`;
    }
}

export function formatTimeSince(date: Date) {
    const seconds = Math.floor((new Date().getTime() - date.getTime()) / 1000);

    let interval = seconds / 31536000;
    if (interval > 1) {
        return { unit: "years", value: Math.floor(interval) };
    }
    interval = seconds / 2592000;
    if (interval > 1) {
        return { unit: "months", value: Math.floor(interval) };
    }
    interval = seconds / 86400;
    if (interval > 1) {
        return { unit: "days", value: Math.floor(interval) };
    }
    interval = seconds / 3600;
    if (interval > 1) {
        return { unit: "hours", value: Math.floor(interval) };
    }
    interval = seconds / 60;
    if (interval > 1) {
        return { unit: "minutes", value: Math.floor(interval) };
    }
    return { unit: "seconds", value: seconds };
}

const blockTags = new Set([
    "address",
    "article",
    "aside",
    "blockquote",
    "div",
    "figure",
    "footer",
    "h1",
    "h2",
    "h3",
    "h4",
    "h5",
    "h6",
    "header",
    "li",
    "main",
    "nav",
    "ol",
    "p",
    "pre",
    "section",
    "table",
    "td",
    "th",
    "tr",
    "ul",
]);

/**
 * Converts rich text to plain text.
 *
 * Use the same parser during SSR and in the browser to avoid hydration differences.
 * The result is plain text, including decoded entities, and must be rendered as
 * text rather than inserted as HTML.
 */
export function formatHTMLAsText(html?: string) {
    if (!html) {
        return "";
    }

    const text: string[] = [];
    let ignoredDepth = 0;
    const parser = new Parser({
        onopentag(name) {
            if (ignoredDepth > 0 || name === "script" || name === "style") {
                ignoredDepth++;
            } else if (name === "br" || blockTags.has(name)) {
                text.push("\n");
            }
        },
        ontext(value) {
            if (ignoredDepth === 0) text.push(value);
        },
        onclosetag(name) {
            if (ignoredDepth > 0) {
                ignoredDepth--;
            } else if (blockTags.has(name)) {
                text.push("\n");
            }
        },
    });
    parser.end(html);

    return text.join("")
        .replace(/\u00a0/g, " ")
        .replace(/\r\n?/g, "\n")
        .replace(/[ \t]+\n/g, "\n") // trailing spaces
        .replace(/\n[ \t]+/g, "\n") // leading spaces
        .replace(/\n{3,}/g, "\n\n") // collapse 3+ newlines
        .replace(/[ \t]{2,}/g, "  ") // collapse multiple spaces to two
        .trim();
}

/**
 * Plain-text preview of rich text, truncated to `maxLength` characters.
 *
 * Truncating the HTML itself would tear tags in half, which is what broke
 * shared list rendering (#1128). Counts code points so the cutoff never splits
 * an astral character such as an emoji.
 */
export function formatHTMLAsTextPreview(
    html: string | undefined,
    maxLength: number,
): { text: string; truncated: boolean } {
    const text = formatHTMLAsText(html);
    const characters = Array.from(text);

    if (characters.length <= maxLength) {
        return { text, truncated: false };
    }

    return { text: characters.slice(0, maxLength).join(""), truncated: true };
}
