#!/usr/bin/env python3
"""Resolve ToS-compliant Google Place IDs via Places API (New) Text Search (IDs Only).

Cost & ToS guarantees:
- Default mode calls POST /v1/places:searchText with X-Goog-FieldMask: places.id
  ($0 unlimited Text Search IDs Only SKU), geographically locked with
  locationRestriction.rectangle (+/-0.035 deg around primary landmark/trail coords).
- Optional --preview-photos mode calls GET /v1/places/{place_id} for JSON metadata
  (displayName, rating, userRatingCount, googleMapsUri, photo attributions) ONLY.
- NEVER downloads, caches, or persists Google image binaries or media URLs.
"""

from __future__ import annotations

import argparse
from collections import Counter
from dataclasses import dataclass
import http.client
import json
import math
import os
from pathlib import Path
import re
import sys
import time
from typing import Any, Callable
import urllib.error
import urllib.parse
import urllib.request

SCRIPTS_DIR = Path(__file__).resolve().parent
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

from _geo_io import make_ssl_context, write_text_atomic  # noqa: E402

PLACES_API_BASE = "https://places.googleapis.com/v1"
SEARCH_FIELD_MASK = "places.id"
DETAILS_FIELD_MASK = "id,displayName,photos,rating,userRatingCount,googleMapsUri"
DEFAULT_RECT_DELTA_DEG = 0.035
DEFAULT_MAX_PREVIEW_PHOTOS = 6
DEFAULT_CHECKPOINT_EVERY = 50
RETRYABLE_STATUS_CODES = frozenset({429, 500, 502, 503, 504})
_SSL_CONTEXT = make_ssl_context()

_PARENS_RE = re.compile(r"\s*\([^)]*\)")
_WS_RE = re.compile(r"\s+")
_PLACE_ID_RE = re.compile(r"^[A-Za-z0-9_-]{4,256}$")
_TRAIL_MARKER_RE = re.compile(
    r"\b(?:Traseu|Intersecție|Intersectie)\s+(?:BA|BR|BG|CA|CR|CG|TA|TR|TG|PA|PR|PG)\b",
    re.IGNORECASE,
)
_STANDALONE_MARKER_RE = re.compile(r"\b(?:BA|BR|BG|CA|CR|CG|TA|TR|TG|PA|PR|PG)\b")
_VF_DOUBLE_RE = re.compile(r"\bVf\.\s+Vârful\b", re.IGNORECASE)
_VF_PREFIX_RE = re.compile(r"\bVf\.\s*", re.IGNORECASE)
_LEADING_NOISE_RE = re.compile(r"^(?:Acces|Circuit|Belvedere)\s+", re.IGNORECASE)


@dataclass(frozen=True)
class HttpResponse:
    status: int
    body: dict[str, Any]
    retry_after_s: float | None = None


RequesterFn = Callable[[str, str, dict[str, str], dict[str, Any] | None], HttpResponse]
SleepFn = Callable[[float], None]


def _parse_retry_after(raw: str | None) -> float | None:
    if not raw:
        return None
    try:
        val = float(raw.strip())
        return val if math.isfinite(val) and val >= 0 else None
    except ValueError:
        return None


def _default_requester(
    method: str,
    url: str,
    headers: dict[str, str],
    payload: dict[str, Any] | None,
) -> HttpResponse:
    data = json.dumps(payload).encode("utf-8") if payload is not None else None
    req = urllib.request.Request(url, data=data, headers=headers, method=method)
    try:
        with urllib.request.urlopen(req, timeout=15, context=_SSL_CONTEXT) as resp:
            raw = resp.read().decode("utf-8")
            return HttpResponse(status=resp.status, body=json.loads(raw) if raw else {})
    except urllib.error.HTTPError as exc:
        raw = exc.read().decode("utf-8", errors="replace")
        try:
            err_body = json.loads(raw) if raw else {}
        except json.JSONDecodeError:
            err_body = {"error": {"message": raw[:300]}}
        retry_after = _parse_retry_after(exc.headers.get("Retry-After") if exc.headers else None)
        return HttpResponse(status=exc.code, body=err_body, retry_after_s=retry_after)


def _request_with_retry(
    req_fn: RequesterFn,
    method: str,
    url: str,
    headers: dict[str, str],
    payload: dict[str, Any] | None,
    *,
    max_retries: int = 4,
    backoff_base_s: float = 1.0,
    sleep_fn: SleepFn = time.sleep,
) -> HttpResponse:
    """Execute HTTP request with exponential backoff on 429/5xx and transient network errors."""
    last_exc: Exception | None = None
    for attempt in range(max_retries + 1):
        try:
            resp = req_fn(method, url, headers, payload)
        except (urllib.error.URLError, TimeoutError, http.client.HTTPException, OSError) as exc:
            last_exc = exc
            if attempt >= max_retries:
                raise
            sleep_fn(backoff_base_s * (2**attempt))
            continue

        if resp.status in RETRYABLE_STATUS_CODES and attempt < max_retries:
            delay = resp.retry_after_s if resp.retry_after_s is not None else backoff_base_s * (2**attempt)
            sleep_fn(min(30.0, max(0.0, delay)))
            continue
        return resp
    if last_exc is not None:
        raise last_exc
    raise RuntimeError("unreachable retry state")


def _is_finite_coord(lat: Any, lon: Any) -> bool:
    try:
        la = float(lat)
        lo = float(lon)
    except (TypeError, ValueError):
        return False
    return math.isfinite(la) and math.isfinite(lo) and -90.0 <= la <= 90.0 and -180.0 <= lo <= 180.0 and not (la == 0.0 and lo == 0.0)


def extract_search_center(trail: dict[str, Any]) -> tuple[float, float] | None:
    """Pick geographic anchor for locationRestriction: primary landmark coords, else trail coords."""
    landmarks = trail.get("landmarks") or []
    sorted_lms = sorted(
        (lm for lm in landmarks if isinstance(lm, dict)),
        key=lambda lm: (int(lm.get("priority", 99)), float(lm.get("dist_m", 0.0) or 0.0)),
    )
    if sorted_lms and _is_finite_coord(sorted_lms[0].get("lat"), sorted_lms[0].get("lon")):
        return float(sorted_lms[0]["lat"]), float(sorted_lms[0]["lon"])

    if _is_finite_coord(trail.get("lat"), trail.get("lon")):
        return float(trail["lat"]), float(trail["lon"])

    for lm in sorted_lms:
        if _is_finite_coord(lm.get("lat"), lm.get("lon")):
            return float(lm["lat"]), float(lm["lon"])

    if (
        _is_finite_coord(trail.get("min_lat"), trail.get("min_lon"))
        and _is_finite_coord(trail.get("max_lat"), trail.get("max_lon"))
    ):
        return (
            (float(trail["min_lat"]) + float(trail["max_lat"])) / 2.0,
            (float(trail["min_lon"]) + float(trail["max_lon"])) / 2.0,
        )
    return None


def build_location_rectangle(
    lat: float,
    lon: float,
    delta_deg: float = DEFAULT_RECT_DELTA_DEG,
) -> dict[str, dict[str, float]]:
    """Build Places API (New) locationRestriction.rectangle (~3.8km half-width at 0.035 deg)."""
    d = max(0.001, float(delta_deg))
    return {
        "low": {
            "latitude": round(max(-90.0, lat - d), 6),
            "longitude": round(max(-180.0, lon - d), 6),
        },
        "high": {
            "latitude": round(min(90.0, lat + d), 6),
            "longitude": round(min(180.0, lon + d), 6),
        },
    }


def _clean_query_text(text: str) -> str:
    cleaned = _PARENS_RE.sub("", text or "")
    cleaned = _TRAIL_MARKER_RE.sub("", cleaned)
    cleaned = _STANDALONE_MARKER_RE.sub("", cleaned)
    cleaned = _VF_DOUBLE_RE.sub("Vârful", cleaned)
    cleaned = _VF_PREFIX_RE.sub("Vârful ", cleaned)
    cleaned = cleaned.replace("–", " ").replace("—", " ")
    cleaned = _WS_RE.sub(" ", cleaned).strip(" -–—,")
    cleaned = _LEADING_NOISE_RE.sub("", cleaned)
    return _WS_RE.sub(" ", cleaned).strip(" -–—,")


def _clean_landmark_name(name: str) -> str:
    cleaned = _VF_DOUBLE_RE.sub("Vârful", name or "")
    cleaned = _VF_PREFIX_RE.sub("Vârful ", cleaned)
    cleaned = _LEADING_NOISE_RE.sub("", cleaned)
    return _WS_RE.sub(" ", cleaned).strip()


def build_text_queries(trail: dict[str, Any]) -> list[tuple[str, str]]:
    """Build ordered (tier, textQuery) candidates for a trail."""
    candidates: list[tuple[str, str]] = []
    seen: set[str] = set()

    def add(tier: str, q: str) -> None:
        norm = _WS_RE.sub(" ", (q or "").strip())
        if len(norm) < 3:
            return
        key = norm.casefold()
        if key in seen:
            return
        seen.add(key)
        candidates.append((tier, norm))

    trail_name = str(trail.get("name") or "").strip()
    add("trail_name", trail_name)
    add("simplified_name", _clean_query_text(trail_name))

    locality = ""
    if "–" in trail_name:
        locality = _clean_query_text(trail_name.split("–", 1)[1])

    landmarks = sorted(
        (lm for lm in (trail.get("landmarks") or []) if isinstance(lm, dict)),
        key=lambda lm: (int(lm.get("priority", 99)), float(lm.get("dist_m", 0.0) or 0.0)),
    )
    for idx, lm in enumerate(landmarks):
        raw_lm = str(lm.get("name") or "").strip()
        if not raw_lm:
            continue
        lm_name = _clean_landmark_name(raw_lm)
        tier = "primary_landmark" if idx == 0 else "nearby_landmark"
        if locality and locality.casefold() not in lm_name.casefold() and idx == 0:
            add(tier, f"{lm_name} {locality}")
        add(tier, lm_name)
        if len(candidates) >= 5:
            break

    if len(candidates) < 6:
        loc = _clean_query_text(str(trail.get("location") or ""))
        if loc:
            add("trail_location", loc)

    return candidates[:6]


def search_place_id(
    query: str,
    center: tuple[float, float],
    api_key: str,
    *,
    base_url: str = PLACES_API_BASE,
    delta_deg: float = DEFAULT_RECT_DELTA_DEG,
    requester: RequesterFn | None = None,
    max_retries: int = 4,
    backoff_base_s: float = 1.0,
    sleep_fn: SleepFn = time.sleep,
) -> str | None:
    """Call POST /v1/places:searchText with X-Goog-FieldMask: places.id ($0 unlimited SKU)."""
    req_fn = requester or _default_requester
    url = f"{base_url.rstrip('/')}/places:searchText"
    headers = {
        "Content-Type": "application/json",
        "Accept": "application/json",
        "X-Goog-Api-Key": api_key,
        "X-Goog-FieldMask": SEARCH_FIELD_MASK,
    }
    payload = {
        "textQuery": query,
        "locationRestriction": {
            "rectangle": build_location_rectangle(center[0], center[1], delta_deg),
        },
        "maxResultCount": 5,
    }
    resp = _request_with_retry(
        req_fn,
        "POST",
        url,
        headers,
        payload,
        max_retries=max_retries,
        backoff_base_s=backoff_base_s,
        sleep_fn=sleep_fn,
    )
    if resp.status != 200:
        err_msg = (resp.body.get("error") or {}).get("message") or f"HTTP {resp.status}"
        raise RuntimeError(f"searchText failed ({resp.status}): {err_msg}")
    places = resp.body.get("places") or []
    for place in places:
        if not isinstance(place, dict):
            continue
        pid = str(place.get("id") or "").strip()
        if _PLACE_ID_RE.match(pid):
            return pid
    return None


def fetch_place_preview(
    place_id: str,
    api_key: str,
    *,
    base_url: str = PLACES_API_BASE,
    max_photos: int = DEFAULT_MAX_PREVIEW_PHOTOS,
    requester: RequesterFn | None = None,
    max_retries: int = 4,
    backoff_base_s: float = 1.0,
    sleep_fn: SleepFn = time.sleep,
) -> dict[str, Any]:
    """Call GET /v1/places/{place_id} for metadata JSON ONLY (no image downloads)."""
    if not _PLACE_ID_RE.match(place_id):
        raise ValueError(f"Invalid place_id: {place_id!r}")
    req_fn = requester or _default_requester
    url = f"{base_url.rstrip('/')}/places/{urllib.parse.quote(place_id, safe='')}"
    headers = {
        "Accept": "application/json",
        "X-Goog-Api-Key": api_key,
        "X-Goog-FieldMask": DETAILS_FIELD_MASK,
    }
    resp = _request_with_retry(
        req_fn,
        "GET",
        url,
        headers,
        None,
        max_retries=max_retries,
        backoff_base_s=backoff_base_s,
        sleep_fn=sleep_fn,
    )
    if resp.status != 200:
        err_msg = (resp.body.get("error") or {}).get("message") or f"HTTP {resp.status}"
        raise RuntimeError(f"place details failed ({resp.status}): {err_msg}")

    body = resp.body
    raw_photos = body.get("photos") or []
    photos_out: list[dict[str, Any]] = []
    for item in raw_photos[:max_photos]:
        if not isinstance(item, dict):
            continue
        attrs = item.get("authorAttributions") or []
        first_attr = attrs[0] if attrs and isinstance(attrs[0], dict) else {}
        photos_out.append(
            {
                "name": item.get("name"),
                "widthPx": item.get("widthPx"),
                "heightPx": item.get("heightPx"),
                "authorName": first_attr.get("displayName"),
                "authorUri": first_attr.get("uri"),
                "googleMapsUri": item.get("googleMapsUri") or body.get("googleMapsUri"),
            }
        )

    display_name = body.get("displayName")
    if isinstance(display_name, dict):
        display_text = display_name.get("text")
    else:
        display_text = display_name

    return {
        "id": body.get("id") or place_id,
        "displayName": display_text,
        "rating": body.get("rating"),
        "userRatingCount": body.get("userRatingCount"),
        "googleMapsUri": body.get("googleMapsUri"),
        "totalPhotosReturned": len(raw_photos),
        "photos": photos_out,
    }


def _is_via_ferrata_trail(trail: dict[str, Any]) -> bool:
    sub = str(trail.get("subcategory") or "").lower()
    name = str(trail.get("name") or "").lower()
    return "ferrata" in sub or "ferrata" in name


def _build_report(results: list[dict[str, Any]], preview_photos: bool) -> dict[str, Any]:
    matched_count = sum(1 for r in results if r.get("google_place_id"))
    error_count = sum(1 for r in results if r.get("error"))
    tier_counts = Counter(r["match_tier"] for r in results if r.get("match_tier"))
    preview_photo_total = sum(
        int((r.get("preview") or {}).get("totalPhotosReturned") or 0) for r in results
    )
    details_calls = sum(1 for r in results if r.get("preview") or r.get("preview_error"))
    return {
        "total_processed": len(results),
        "matched_count": matched_count,
        "unmatched_count": len(results) - matched_count,
        "error_count": error_count,
        "tier_counts": dict(sorted(tier_counts.items())),
        "preview_photos_mode": preview_photos,
        "details_calls_count": details_calls,
        "images_downloaded": 0,
        "total_photos_returned": preview_photo_total,
        "results": results,
    }


def resolve_trails(
    trails: list[dict[str, Any]],
    api_key: str,
    *,
    limit: int | None = None,
    only_via_ferrata: bool = False,
    preview_photos: bool = False,
    delta_deg: float = DEFAULT_RECT_DELTA_DEG,
    sleep_ms: int = 0,
    base_url: str = PLACES_API_BASE,
    requester: RequesterFn | None = None,
    max_retries: int = 4,
    backoff_base_s: float = 1.0,
    sleep_fn: SleepFn = time.sleep,
    out_path: Path | None = None,
    resume: bool = False,
    checkpoint_every: int = DEFAULT_CHECKPOINT_EVERY,
) -> dict[str, Any]:
    """Resolve Google Place IDs (and optional JSON-only photo metadata previews) for trails."""
    selected = [t for t in trails if (not only_via_ferrata or _is_via_ferrata_trail(t))]
    if limit is not None and limit >= 0:
        selected = selected[:limit]

    existing_by_id: dict[str, dict[str, Any]] = {}
    if resume and out_path is not None and out_path.exists():
        prior = json.loads(out_path.read_text(encoding="utf-8"))
        for item in prior.get("results") or []:
            if not isinstance(item, dict):
                continue
            tid = item.get("trail_id")
            if tid and item.get("error") is None:
                if not preview_photos or item.get("google_place_id") is None or item.get("preview"):
                    existing_by_id[str(tid)] = item

    results: list[dict[str, Any]] = []
    newly_processed = 0

    for idx, trail in enumerate(selected):
        trail_id = str(trail.get("id") or trail.get("slug") or f"idx_{idx}")
        if trail_id in existing_by_id:
            results.append(existing_by_id[trail_id])
            continue

        trail_name = trail.get("name") or ""
        center = extract_search_center(trail)

        entry: dict[str, Any] = {
            "trail_id": trail_id,
            "name": trail_name,
            "subcategory": trail.get("subcategory"),
            "location": trail.get("location"),
            "search_center": {"lat": center[0], "lon": center[1]} if center else None,
            "google_place_id": None,
            "matched_query": None,
            "match_tier": None,
            "error": None,
        }

        if center is None:
            entry["error"] = "missing_coordinates"
        else:
            queries = build_text_queries(trail)
            for tier, query in queries:
                try:
                    pid = search_place_id(
                        query,
                        center,
                        api_key,
                        base_url=base_url,
                        delta_deg=delta_deg,
                        requester=requester,
                        max_retries=max_retries,
                        backoff_base_s=backoff_base_s,
                        sleep_fn=sleep_fn,
                    )
                except Exception as exc:  # noqa: BLE001
                    entry["error"] = str(exc)
                    break
                if pid:
                    entry["google_place_id"] = pid
                    entry["matched_query"] = query
                    entry["match_tier"] = tier
                    break
                if sleep_ms > 0:
                    sleep_fn(sleep_ms / 1000.0)

            if preview_photos and entry["google_place_id"]:
                try:
                    entry["preview"] = fetch_place_preview(
                        entry["google_place_id"],
                        api_key,
                        base_url=base_url,
                        requester=requester,
                        max_retries=max_retries,
                        backoff_base_s=backoff_base_s,
                        sleep_fn=sleep_fn,
                    )
                except Exception as exc:  # noqa: BLE001
                    entry["preview_error"] = str(exc)

        results.append(entry)
        newly_processed += 1

        if out_path is not None and checkpoint_every > 0 and newly_processed % checkpoint_every == 0:
            checkpoint_report = _build_report(results, preview_photos)
            write_text_atomic(out_path, json.dumps(checkpoint_report, ensure_ascii=False, indent=2) + "\n")

        if sleep_ms > 0:
            sleep_fn(sleep_ms / 1000.0)

    report = _build_report(results, preview_photos)
    if out_path is not None:
        write_text_atomic(out_path, json.dumps(report, ensure_ascii=False, indent=2) + "\n")
    return report


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description="Resolve Google Place IDs for trails via Places API (New) Text Search (IDs Only)."
    )
    parser.add_argument("--trails-json", required=True, help="Path to trails JSON file.")
    parser.add_argument("--limit", type=int, default=None, help="Max trails to process.")
    parser.add_argument("--only-via-ferrata", action="store_true", help="Process only Via Ferrata trails.")
    parser.add_argument(
        "--preview-photos",
        action="store_true",
        help="Also fetch Place Details photo/rating metadata JSON (never downloads image binaries).",
    )
    parser.add_argument(
        "--delta-deg",
        type=float,
        default=DEFAULT_RECT_DELTA_DEG,
        help="Half-width in degrees for locationRestriction.rectangle (default: 0.035).",
    )
    parser.add_argument("--sleep-ms", type=int, default=20, help="Polite pause between requests in ms.")
    parser.add_argument("--max-retries", type=int, default=4, help="Max retries on HTTP 429/5xx.")
    parser.add_argument(
        "--checkpoint-every",
        type=int,
        default=DEFAULT_CHECKPOINT_EVERY,
        help="Persist incremental checkpoint to --out every N newly processed trails.",
    )
    parser.add_argument(
        "--resume",
        action="store_true",
        help="Resume from existing --out file, skipping trails already processed without errors.",
    )
    parser.add_argument("--out", default="", help="Optional output JSON path.")
    args = parser.parse_args(argv)

    api_key = os.environ.get("GOOGLE_PLACES_API_KEY", "").strip()
    if not api_key:
        print("ERROR: GOOGLE_PLACES_API_KEY environment variable is not set.", file=sys.stderr)
        return 2

    raw = json.loads(Path(args.trails_json).read_text(encoding="utf-8"))
    if isinstance(raw, dict):
        trails = raw.get("trails") or raw.get("items") or []
    elif isinstance(raw, list):
        trails = raw
    else:
        print("ERROR: Expected JSON list or object with 'trails'/'items'.", file=sys.stderr)
        return 2

    out_path = Path(args.out) if args.out else None
    report = resolve_trails(
        trails,
        api_key,
        limit=args.limit,
        only_via_ferrata=args.only_via_ferrata,
        preview_photos=args.preview_photos,
        delta_deg=args.delta_deg,
        sleep_ms=args.sleep_ms,
        max_retries=args.max_retries,
        out_path=out_path,
        resume=args.resume,
        checkpoint_every=args.checkpoint_every,
    )

    print(
        f"Resolved {report['matched_count']}/{report['total_processed']} trails "
        f"(unmatched={report['unmatched_count']}, errors={report['error_count']}, "
        f"details_calls={report['details_calls_count']}, images_downloaded=0)."
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
