import { Parser } from "htmlparser2";

export interface ExtractedTrailMetadata {
    marcaj?: string;
    traseu?: string;
    diferentaNivel?: string;
    retea?: string;
    accesTren?: string;
    lungime?: string;
    altitudine?: string;
    sursa?: string;
}

export interface ParsedTrailDescription {
    cleanHtml: string;
    cleanText: string;
    extracted: ExtractedTrailMetadata;
}

type MetadataField = keyof ExtractedTrailMetadata;

const METADATA_RULES: Array<{ field: MetadataField; re: RegExp }> = [
    {
        field: "marcaj",
        re: /^marcaj(?:\s+turistic)?\s*:\s*(.*)$/i,
    },
    {
        field: "traseu",
        re: /^traseu\s*:\s*(.*)$/i,
    },
    {
        field: "diferentaNivel",
        re: /^diferen[țţt][aă]\s+de\s+nivel\s*:\s*(.*)$/i,
    },
    {
        field: "retea",
        re: /^re[țţt]ea\s*:\s*(.*)$/i,
    },
    {
        field: "accesTren",
        re: /^acces(?:\s+cu)?\s+trenul\s*:\s*(.*)$/i,
    },
    {
        field: "lungime",
        re: /^lungime\s*:\s*(.*)$/i,
    },
    {
        field: "altitudine",
        re: /^altitudine\s*:\s*(.*)$/i,
    },
    {
        field: "sursa",
        re: /^surs[aă]\s*:\s*(.*)$/i,
    },
];

const BLOCK_TAGS = new Set([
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

function htmlToPlainText(html: string): string {
    if (!html) return "";
    const parts: string[] = [];
    let ignoredDepth = 0;
    const parser = new Parser({
        onopentag(name) {
            if (ignoredDepth > 0 || name === "script" || name === "style") {
                ignoredDepth++;
            } else if (name === "br" || BLOCK_TAGS.has(name)) {
                parts.push("\n");
            }
        },
        ontext(value) {
            if (ignoredDepth === 0) {
                parts.push(value);
            }
        },
        onclosetag(name) {
            if (ignoredDepth > 0) {
                ignoredDepth--;
            } else if (BLOCK_TAGS.has(name)) {
                parts.push("\n");
            }
        },
    });
    parser.end(html);

    return parts
        .join("")
        .replace(/\u00a0/g, " ")
        .replace(/\r\n?/g, "\n")
        .replace(/[ \t]+\n/g, "\n")
        .replace(/\n[ \t]+/g, "\n")
        .replace(/\n{3,}/g, "\n\n")
        .trim();
}

function matchMetadataLine(plainLine: string): { field: MetadataField; value: string } | null {
    const normalized = plainLine
        .replace(/^[\s•*\-–—]+/, "")
        .replace(/\s+/g, " ")
        .trim();
    if (!normalized) return null;

    for (const rule of METADATA_RULES) {
        const m = normalized.match(rule.re);
        if (m) {
            return { field: rule.field, value: m[1].trim() };
        }
    }
    return null;
}

function recordExtracted(
    extracted: ExtractedTrailMetadata,
    match: { field: MetadataField; value: string },
) {
    if (match.value && !extracted[match.field]) {
        extracted[match.field] = match.value;
    }
}

function escapeHtml(text: string): string {
    return text
        .replace(/&/g, "&amp;")
        .replace(/</g, "&lt;")
        .replace(/>/g, "&gt;")
        .replace(/"/g, "&quot;");
}

function splitHtmlByLineBreaks(segment: string): string[] {
    return segment.split(/<br\s*\/?>/i);
}

function cleanBlockFragment(rawFragment: string, extracted: ExtractedTrailMetadata): string {
    const lineFragments = splitHtmlByLineBreaks(rawFragment);
    const keptLines: string[] = [];

    for (const frag of lineFragments) {
        const plain = htmlToPlainText(frag);
        if (!plain) continue;
        const meta = matchMetadataLine(plain);
        if (meta) {
            recordExtracted(extracted, meta);
            continue;
        }
        keptLines.push(frag.trim());
    }

    return keptLines.join("<br>");
}

/**
 * Strips imported metadata lines ("Marcaj turistic:", "Traseu:",
 * "Diferență de nivel:", "Rețea:", "Acces cu trenul:") from a trail's
 * HTML or plain-text description and reports whether any descriptive text remains.
 */
export function parseTrailDescription(raw?: string | null): ParsedTrailDescription {
    const extracted: ExtractedTrailMetadata = {};
    if (typeof raw !== "string" || !raw.trim()) {
        return { cleanHtml: "", cleanText: "", extracted };
    }

    const trimmed = raw.trim();
    const hasHtmlTags = /<[a-z][^>]*>/i.test(trimmed);

    if (!hasHtmlTags) {
        const lines = trimmed.split(/\r?\n/);
        const kept: string[] = [];
        for (const line of lines) {
            const meta = matchMetadataLine(line);
            if (meta) {
                recordExtracted(extracted, meta);
                continue;
            }
            if (line.trim() || (kept.length > 0 && kept[kept.length - 1] !== "")) {
                kept.push(line.trim());
            }
        }
        const cleanText = kept.join("\n").trim();
        if (!cleanText) {
            return { cleanHtml: "", cleanText: "", extracted };
        }
        const cleanHtml = cleanText
            .split(/\n{2,}/)
            .map((p) => `<p>${escapeHtml(p).replace(/\n/g, "<br>")}</p>`)
            .join("");
        return { cleanHtml, cleanText, extracted };
    }

    // Remove or clean common block elements (<p>, <div>, <li>, <h1>-<h6>, <blockquote>)
    const blockRe = /<(p|div|li|blockquote|h[1-6])(\b[^>]*)>([\s\S]*?)<\/\1>/gi;
    let cursor = 0;
    const outChunks: string[] = [];
    let match: RegExpExecArray | null;

    while ((match = blockRe.exec(trimmed)) !== null) {
        if (match.index > cursor) {
            const between = trimmed.slice(cursor, match.index);
            const cleanedBetween = cleanBlockFragment(between, extracted);
            if (cleanedBetween) {
                outChunks.push(cleanedBetween);
            } else if (/^<\/?(?:ul|ol)\b[^>]*>$/i.test(between.trim())) {
                outChunks.push(between.trim());
            }
        }
        const [fullMatch, tag, attrs, inner] = match;
        // Skip nested cleaning if inner itself contains block elements
        if (/<(?:p|div|li|blockquote|h[1-6])\b/i.test(inner)) {
            outChunks.push(fullMatch);
        } else {
            const cleanedInner = cleanBlockFragment(inner, extracted);
            if (cleanedInner) {
                outChunks.push(`<${tag}${attrs}>${cleanedInner}</${tag}>`);
            }
        }
        cursor = match.index + fullMatch.length;
    }

    if (cursor < trimmed.length) {
        const tail = trimmed.slice(cursor);
        const cleanedTail = cleanBlockFragment(tail, extracted);
        if (cleanedTail) {
            outChunks.push(cleanedTail);
        } else if (/^<\/(?:ul|ol)\b[^>]*>$/i.test(tail.trim())) {
            outChunks.push(tail.trim());
        }
    }

    // Drop empty <ul></ul> or <ol></ol> left after removing all <li> metadata items
    const cleanHtml = outChunks
        .join("")
        .replace(/<(ul|ol)\b[^>]*>\s*<\/\1>/gi, "")
        .trim();
    const cleanText = htmlToPlainText(cleanHtml);

    if (!cleanText) {
        return { cleanHtml: "", cleanText: "", extracted };
    }

    return { cleanHtml, cleanText, extracted };
}
