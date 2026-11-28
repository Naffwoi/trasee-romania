import { describe, expect, it } from "vitest";
import {
  SUPPORTED_LOCALES,
  defaultLocale,
  normalizeLocale,
  resolveAcceptLanguage,
  resolveNavigatorLocale,
} from "./locales";

describe("locale discovery and device resolution", () => {
  it("registers ro in SUPPORTED_LOCALES with ro as default fallback", () => {
    expect(SUPPORTED_LOCALES).toContain("ro");
    expect(SUPPORTED_LOCALES).toContain("en");
    expect(defaultLocale).toBe("ro");
  });

  it("normalizes regional Romanian tags to ro", () => {
    expect(normalizeLocale("ro")).toBe("ro");
    expect(normalizeLocale("ro-RO")).toBe("ro");
    expect(normalizeLocale("ro_MD")).toBe("ro");
  });

  it("resolves Accept-Language headers using q-weights and fallbacks", () => {
    expect(resolveAcceptLanguage("ro-RO,ro;q=0.9,en-US;q=0.8,en;q=0.7")).toBe("ro");
    expect(resolveAcceptLanguage("uk-UA,ro;q=0.8,en;q=0.7")).toBe("ro");
    expect(resolveAcceptLanguage("ro;q=0.5,de;q=0.9")).toBe("de");
    expect(resolveAcceptLanguage("ro;q=0,en;q=0.8")).toBe("en");
    expect(resolveAcceptLanguage("ja-JP,ko-KR;q=0.8")).toBe("ro");
    expect(resolveAcceptLanguage(null)).toBe("ro");
    expect(resolveAcceptLanguage("")).toBe("ro");
  });

  it("resolves navigator.languages lists in priority order", () => {
    expect(resolveNavigatorLocale(["uk-UA", "ro-RO", "en-US"], "en-US")).toBe("ro");
    expect(resolveNavigatorLocale([], "ro-MD")).toBe("ro");
    expect(resolveNavigatorLocale(undefined, "ja-JP")).toBe("ro");
    expect(resolveNavigatorLocale(undefined, null)).toBe("ro");
  });
});
