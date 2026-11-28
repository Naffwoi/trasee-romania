import { describe, expect, it } from "vitest";
import { errorJson } from "./api_error_envelope";

describe("errorJson", () => {
  it("builds standard envelope with object details and legacy detail", async () => {
    const res = errorJson(409, "conflict", "Trail changed", {
      details: { server: { id: "t1" } },
    });
    expect(res.status).toBe(409);
    const body = await res.json();
    expect(body).toEqual({
      code: "conflict",
      message: "Trail changed",
      details: { server: { id: "t1" } },
      detail: { server: { id: "t1" } },
    });
  });

  it("wraps array details as details.issues while keeping legacy detail array", async () => {
    const issues = [{ path: ["name"], message: "Required" }];
    const res = errorJson(400, "bad_request", "invalid_params", {
      details: issues,
    });
    expect(res.status).toBe(400);
    const body = await res.json();
    expect(body).toEqual({
      code: "bad_request",
      message: "invalid_params",
      details: { issues },
      detail: issues,
    });
  });

  it("sets Retry-After header and retryAfterSec on 429", async () => {
    const res = errorJson(429, "rate_limited", "Slow down", {
      retryAfterSec: 12,
    });
    expect(res.status).toBe(429);
    expect(res.headers.get("Retry-After")).toBe("12");
    const body = await res.json();
    expect(body).toEqual({
      code: "rate_limited",
      message: "Slow down",
      retryAfterSec: 12,
    });
  });

  it("preserves custom headers and omits undefined details", async () => {
    const res = errorJson(401, "unauthorized", "invalid_token", {
      headers: { "WWW-Authenticate": 'Bearer error="invalid_token"' },
    });
    expect(res.status).toBe(401);
    expect(res.headers.get("WWW-Authenticate")).toBe(
      'Bearer error="invalid_token"',
    );
    const body = await res.json();
    expect(body).toEqual({
      code: "unauthorized",
      message: "invalid_token",
    });
    expect("details" in body).toBe(false);
    expect("detail" in body).toBe(false);
  });
});
