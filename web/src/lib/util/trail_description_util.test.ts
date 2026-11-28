import { describe, expect, it } from "vitest";
import { parseTrailDescription } from "./trail_description_util";

describe("parseTrailDescription", () => {
    it("returns empty output when description is empty or undefined", () => {
        expect(parseTrailDescription(undefined)).toEqual({
            cleanHtml: "",
            cleanText: "",
            extracted: {},
        });
        expect(parseTrailDescription("   ")).toEqual({
            cleanHtml: "",
            cleanText: "",
            extracted: {},
        });
    });

    it("strips all imported metadata paragraphs and leaves empty description when nothing remains", () => {
        const html = `
            <p>Marcaj turistic: Bandă Galbenă</p>
            <p>Traseu: Bușteni – Poiana Coștilei – Cabana Omu</p>
            <p>Diferență de nivel: 1 420 m</p>
            <p>Rețea: Munții Bucegi</p>
            <p>Acces cu trenul: Gara Bușteni (450 m)</p>
        `;
        const parsed = parseTrailDescription(html);
        expect(parsed.cleanText).toBe("");
        expect(parsed.cleanHtml).toBe("");
        expect(parsed.extracted).toEqual({
            marcaj: "Bandă Galbenă",
            traseu: "Bușteni – Poiana Coștilei – Cabana Omu",
            diferentaNivel: "1 420 m",
            retea: "Munții Bucegi",
            accesTren: "Gara Bușteni (450 m)",
        });
    });

    it("strips metadata lines mixed inside <br>-separated HTML and preserves narrative paragraphs", () => {
        const html = `
            <p>Drumul clasic spre Vf. Omu, pe o vale largă.</p>
            <p><strong>Marcaj turistic:</strong> Bandă albastră<br>Traseu: Bușteni – Omu<br>Diferență de nivel: 1420 m</p>
            <p>Ultima oră este abruptă și fără umbră.</p>
        `;
        const parsed = parseTrailDescription(html);
        expect(parsed.cleanText).toBe(
            "Drumul clasic spre Vf. Omu, pe o vale largă.\n\nUltima oră este abruptă și fără umbră.",
        );
        expect(parsed.cleanHtml).toContain("Drumul clasic spre Vf. Omu");
        expect(parsed.cleanHtml).toContain("Ultima oră este abruptă");
        expect(parsed.cleanHtml).not.toContain("Marcaj turistic");
        expect(parsed.cleanHtml).not.toContain("Traseu:");
        expect(parsed.extracted.marcaj).toBe("Bandă albastră");
    });

    it("handles plain-text descriptions with metadata lines", () => {
        const text = [
            "Marcaj turistic: Cruce roșie",
            "Rețea: Salvamont Prahova",
            "Pornești din Bușteni și urci prin pădure până la Cabana Mălăiești.",
            "Acces cu trenul: Gara Bușteni",
        ].join("\n");
        const parsed = parseTrailDescription(text);
        expect(parsed.cleanText).toBe(
            "Pornești din Bușteni și urci prin pădure până la Cabana Mălăiești.",
        );
        expect(parsed.cleanHtml).toBe(
            "<p>Pornești din Bușteni și urci prin pădure până la Cabana Mălăiești.</p>",
        );
        expect(parsed.extracted.marcaj).toBe("Cruce roșie");
        expect(parsed.extracted.retea).toBe("Salvamont Prahova");
        expect(parsed.extracted.accesTren).toBe("Gara Bușteni");
    });

    it("strips empty list wrappers when all <li> items were imported metadata", () => {
        const html = "<ul><li>Marcaj turistic: Triunghi roșu</li><li>Diferenta de nivel: 800 m</li></ul>";
        const parsed = parseTrailDescription(html);
        expect(parsed.cleanText).toBe("");
        expect(parsed.cleanHtml).toBe("");
    });

    it("strips Lungime, Altitudine, and Sursă metadata lines from imported OSM trails", () => {
        const html = `
            <p>Lungime: 11.64 km</p>
            <p>Altitudine: 885 m → 2497 m (Vârf: 2497 m)</p>
            <p>Bușteni - Plaiul Fânului - Poiana Coștilei - Cabana Omu</p>
            <p>Sursă: OpenStreetMap (osm:relation:1421322)</p>
        `;
        const parsed = parseTrailDescription(html);
        expect(parsed.cleanText).toBe("Bușteni - Plaiul Fânului - Poiana Coștilei - Cabana Omu");
        expect(parsed.extracted).toEqual({
            lungime: "11.64 km",
            altitudine: "885 m → 2497 m (Vârf: 2497 m)",
            sursa: "OpenStreetMap (osm:relation:1421322)",
        });
    });
});
