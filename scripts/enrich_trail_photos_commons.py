#!/usr/bin/env python3
"""Enrich PocketBase trails that lack real photos using Wikimedia Commons.

Uses Wikimedia Commons geosearch (strictly constrained inside Romania's
bounding box) and free-license validation (CC0, CC BY, CC BY-SA, Public domain)
plus an optional fast-path mapping to the curated local Carpathian dataset in
data/location_photos/manifest.json. Uploading real images to `trails.photos`
causes PocketBase's routeimage hook (`DropPlaceholder`) to remove the grey
placeholder SVG automatically.
"""

from __future__ import annotations

import argparse
import csv
from datetime import datetime, timezone
import html
import http.client
import io
import json
import math
import os
import re
import ssl
import subprocess
import sys
import time
import unicodedata
import urllib.error
import urllib.parse
import urllib.request
import uuid
from pathlib import Path
from typing import Any, Callable, Iterable

try:
    from _geo_io import (
        fold_diacritics,
        haversine_m as _distance_m,
        make_ssl_context as _make_ssl_context,
        pb_auth_with_password,
        pb_build_multipart_body,
        pb_multipart_request,
        write_text_atomic,
    )
except ImportError:
    from scripts._geo_io import (
        fold_diacritics,
        haversine_m as _distance_m,
        make_ssl_context as _make_ssl_context,
        pb_auth_with_password,
        pb_build_multipart_body,
        pb_multipart_request,
        write_text_atomic,
    )

_SSL_CONTEXT = _make_ssl_context()

COMMONS_API = "https://commons.wikimedia.org/w/api.php"
OPENVERSE_API = "https://api.openverse.org/v1/images/"
USER_AGENT = "HiikoRomaniaTrailEnricher/1.0 (https://trasee.skillfy.ro)"
OPENVERSE_USER_AGENT = "trail-photo-enricher/1.0"

PERMISSIONS = {"cc", "public-domain", "written-permission", "own", "unknown"}
MAX_OPENVERSE_IMAGE_PX = 2000
MAX_OPENVERSE_BYTES = 8 * 1024 * 1024
OSM_RELATION_RE = re.compile(r"osm:relation:(\d+)")
_HTML_TAG_RE = re.compile(r"<[^>]+>")
_WORD_4PLUS_RE = re.compile(r"[a-z]{4,}")
_LAST_OPENVERSE_CALL = 0.0

RO_LAT_MIN = 43.6
RO_LAT_MAX = 48.3
RO_LON_MIN = 20.2
RO_LON_MAX = 29.7

FREE_LICENSE_MARKERS = ("cc0", "cc-by", "cc by", "public domain", "pd")
EXCLUDED_TITLE_TOKENS = (
    ".svg",
    "coat of arms",
    "stema",
    "flag",
    "map",
    "harta",
    "location map",
    "locator",
    "diagram",
    "logo",
    "iss0",
    "view of earth",
    "landsat",
    "sentinel",
    "election",
    "official results",
    "referendum",
    "alegeri",
    "infographic",
    "alb-negru",
    "alb negru",
    "monochrome",
    "sepia",
    "black and white",
    "warning sign",
    "traffic sign",
    "trail map",
    "indicator",
    "indicatoare",
    "fingerpost",
    "conferinta de presa",
    "rockstadt",
    "hotelalpin",
    "paduraru adrian",
)

try:
    import photo_match
    import photo_sources
except ImportError:
    from scripts import photo_match
    from scripts import photo_sources

CARPATHIAN_KEYWORDS: list[tuple[tuple[str, ...], str]] = [
    (("tamina",), "cascada_tamina"),
    (("7 scari", "sapte scari"), "canionul_7_scari"),
    (("piatra mare", "dambu morii", "timisu", "familiar"), "varful_piatra_mare"),
    (("predeal", "clabucet", "fetifoiu", "sipote", "susai", "garbova"), "predeal_clabucet"),
    (("postavaru", "poiana brasov", "tampa", "rasnov", "cristian"), "postavarul"),
    (("ciucas", "bratocea", "muntele rosu", "cheia", "tigailor"), "varful_ciucas"),
    (("piatra craiului", "zarnesti", "prapastiile", "curmatura", "ascutit", "magura"), "piatra_craiului"),
    (("omu", "caraiman", "babele", "diham", "malaiesti"), "cabana_carpati"),
]


def is_in_romania_bbox(lat: float, lon: float) -> bool:
    return (
        math.isfinite(lat)
        and math.isfinite(lon)
        and RO_LAT_MIN <= lat <= RO_LAT_MAX
        and RO_LON_MIN <= lon <= RO_LON_MAX
    )


def is_placeholder_photo(name: str | None) -> bool:
    if not name:
        return True
    cleaned = name.strip()
    return not cleaned or "wanderer_route_placeholder" in cleaned


def is_acceptable_commons_title(title: str) -> bool:
    lower = title.strip().lower()
    if not any(lower.endswith(ext) for ext in (".jpg", ".jpeg", ".png", ".webp")):
        return False
    return not any(tok in lower for tok in EXCLUDED_TITLE_TOKENS)


def is_free_license(license_short_name: str | None) -> bool:
    if not license_short_name:
        return False
    lower = license_short_name.strip().lower()
    if "nc" in lower or "nd" in lower or "fair use" in lower or "copyrighted" in lower:
        return False
    return any(marker in lower for marker in FREE_LICENSE_MARKERS)


# Where each curated photo was taken (same centroids the app uses in
# app/lib/util/trail/curated_carpathian_photos.dart).
CURATED_CENTROIDS: dict[str, tuple[float, float]] = {
    "cascada_tamina": (45.548, 25.643),
    "canionul_7_scari": (45.565, 25.644),
    "varful_piatra_mare": (45.554, 25.647),
    "predeal_clabucet": (45.505, 25.578),
    "postavarul": (45.569, 25.569),
    "varful_ciucas": (45.522, 25.926),
    "piatra_craiului": (45.528, 25.217),
    "cabana_carpati": (45.446, 25.456),
}
CURATED_MAX_DISTANCE_M = 10000.0


def match_curated_slug(
    name: str,
    location: str = "",
    lat: float | None = None,
    lon: float | None = None,
) -> str | None:
    """Curated photo for a trail: a keyword must appear as a whole word, and
    when the trail position is known it must lie within 10 km of the photo."""
    haystack = fold_diacritics(f"{name} {location}")
    for keywords, slug in CARPATHIAN_KEYWORDS:
        if not any(re.search(r"(?<![a-z0-9])" + re.escape(k) + r"(?![a-z0-9])", haystack) for k in keywords):
            continue
        centroid = CURATED_CENTROIDS.get(slug)
        if lat is not None and lon is not None and centroid is not None and (lat or lon):
            if _distance_m(lat, lon, centroid[0], centroid[1]) > CURATED_MAX_DISTANCE_M:
                continue
        return slug
    return None


def build_credit(
    filename: str,
    author: str,
    license: str,
    source_name: str,
    source_url: str,
    image: str = "",
    *,
    author_url: str = "",
    license_url: str = "",
    original_url: str = "",
    fetched_at: str = "",
    photo_lat: float | None = None,
    photo_lon: float | None = None,
    dist_m: float | None = None,
    title: str = "",
    destination_key: str = "",
    match: str = "",
    hotlink_required: bool | None = None,
    image_url: str = "",
    notice: str = "",
) -> dict[str, Any]:
    raw_author = html.unescape(str(author or ""))
    clean_author = " ".join(_HTML_TAG_RE.sub("", raw_author).split())
    clean_author = re.sub(r"^(User|Utilizator):", "", clean_author).strip()[:80]
    credit: dict[str, Any] = {
        "file": str(filename),
        "author": clean_author,
        "license": str(license or "").strip(),
        "source_name": str(source_name or "").strip(),
        "source_url": str(source_url or "").strip(),
    }
    clean_image = str(image or "").strip()
    if clean_image:
        credit["image"] = clean_image

    for key, val, limit in (
        ("author_url", author_url, 240),
        ("license_url", license_url, 240),
        ("original_url", original_url, 320),
        ("fetched_at", fetched_at, 40),
        ("destination_key", destination_key, 120),
        ("match", match, 32),
        ("image_url", image_url, 320),
        ("notice", notice, 200),
    ):
        cleaned = str(val or "").strip()
        if cleaned:
            credit[key] = cleaned[:limit]

    clean_title = " ".join(_HTML_TAG_RE.sub("", html.unescape(str(title or ""))).split())
    if clean_title:
        credit["title"] = clean_title[:160]

    if photo_lat is not None and not isinstance(photo_lat, bool) and math.isfinite(float(photo_lat)):
        credit["photo_lat"] = round(float(photo_lat), 6)
    if photo_lon is not None and not isinstance(photo_lon, bool) and math.isfinite(float(photo_lon)):
        credit["photo_lon"] = round(float(photo_lon), 6)
    if dist_m is not None and not isinstance(dist_m, bool) and math.isfinite(float(dist_m)):
        credit["dist_m"] = round(float(dist_m), 1)
    if hotlink_required is not None:
        credit["hotlink_required"] = bool(hotlink_required)

    return credit


def new_photo_filename(
    before: list[str] | None,
    after: list[str] | None,
) -> str | None:
    before_set = set(before or [])
    added = [name for name in (after or []) if name not in before_set]
    return added[-1] if added else None


def plan_manual_entries(
    entries: Iterable[dict[str, Any]],
    existing_credits: Iterable[dict[str, Any]] | None,
) -> list[dict[str, Any]]:
    def _key(item: dict[str, Any]) -> tuple[str, str]:
        return (
            str(item.get("source_url") or "").strip(),
            str(item.get("image") or "").strip(),
        )

    # Stored credits carry no `image`; such a credit blocks its whole page
    # (legacy, avoids duplicate uploads), one with an `image` blocks only that pair.
    seen_keys: set[tuple[str, str]] = set()
    legacy_urls: set[str] = set()
    for c in existing_credits or []:
        if not isinstance(c, dict) or not str(c.get("source_url") or "").strip():
            continue
        if str(c.get("image") or "").strip():
            seen_keys.add(_key(c))
        else:
            legacy_urls.add(_key(c)[0])
    planned: list[dict[str, Any]] = []
    for entry in entries:
        key = _key(entry)
        if key[0] and (key in seen_keys or key[0] in legacy_urls):
            continue
        if key[0]:
            seen_keys.add(key)
        planned.append(entry)
    return planned


def should_retry_credit(trail: dict[str, Any]) -> bool:
    real_photos = [
        p
        for p in (trail.get("photos") or [])
        if isinstance(p, str) and not is_placeholder_photo(p)
    ]
    if not real_photos:
        return False
    raw_credits = trail.get("photo_credits")
    credits = [c for c in raw_credits if isinstance(c, dict)] if isinstance(raw_credits, list) else []
    if not credits:
        return True
    credited_files = {
        str(c.get("file") or "").strip()
        for c in credits
        if str(c.get("file") or "").strip()
    }
    if credited_files:
        return any(p not in credited_files for p in real_photos)
    return len(credits) < len(real_photos)


def parse_manual_manifest(
    lines: Iterable[str],
    allow_unlicensed: bool = False,
) -> tuple[list[dict[str, Any]], list[dict[str, Any]]]:
    entries: list[dict[str, Any]] = []
    skipped: list[dict[str, Any]] = []
    for line_no, raw_line in enumerate(lines, start=1):
        stripped = raw_line.strip()
        if not stripped or stripped.startswith("#"):
            continue
        try:
            item = json.loads(stripped)
        except json.JSONDecodeError as exc:
            raise ValueError(f"Invalid JSON on line {line_no}: {exc}") from exc
        if not isinstance(item, dict):
            raise ValueError(f"Expected JSON object on line {line_no}")
        if not str(item.get("author") or "").strip():
            raise ValueError(f"Missing required field 'author' on line {line_no}")
        if not str(item.get("source_url") or "").strip():
            raise ValueError(f"Missing required field 'source_url' on line {line_no}")
        if not str(item.get("image") or "").strip():
            raise ValueError(f"Missing required field 'image' on line {line_no}")
        if not item.get("trail_id") and item.get("osm_relation") is None:
            raise ValueError(
                f"Missing required target 'trail_id' or 'osm_relation' on line {line_no}"
            )
        perm = str(item.get("permission") or "").strip().lower()
        if perm not in PERMISSIONS:
            raise ValueError(
                f"Invalid 'permission' on line {line_no}: {perm!r} (expected one of {sorted(PERMISSIONS)})"
            )
        normalized = dict(item)
        normalized["permission"] = perm
        if perm == "unknown" and not allow_unlicensed:
            skipped.append(normalized)
        else:
            entries.append(normalized)
    return entries, skipped


def _format_openverse_license(raw_license: str | None, version: str | None = None) -> str:
    lic = str(raw_license or "").strip()
    ver = str(version or "").strip()
    if not lic:
        return ""
    lower = lic.lower()
    if lower == "pdm":
        return "Public Domain"
    if lower == "cc0":
        return f"CC0 {ver}".strip() if ver else "CC0"
    if lower.startswith("cc") or "public domain" in lower:
        if ver and ver not in lic:
            return f"{lic} {ver}"
        return lic
    formatted = f"CC {lic.upper()}"
    if ver:
        formatted = f"{formatted} {ver}"
    return formatted


def openverse_pick(
    results: list[dict[str, Any]],
    trail_name: str = "",
    location: str = "",
) -> dict[str, Any] | None:
    has_context = bool((trail_name or "").strip() or (location or "").strip())
    context_words = set(_WORD_4PLUS_RE.findall(fold_diacritics(f"{trail_name} {location}")))
    for item in results:
        width = int(item.get("width") or 0)
        height = int(item.get("height") or 0)
        if width < 1000:
            continue
        filesize = int(item.get("filesize") or 0)
        if filesize > MAX_OPENVERSE_BYTES:
            continue
        lic = _format_openverse_license(item.get("license"), item.get("license_version"))
        if not is_free_license(lic):
            continue
        title = str(item.get("title") or "")
        if has_context:
            title_words = set(_WORD_4PLUS_RE.findall(fold_diacritics(title)))
            if not (title_words & context_words):
                continue
        full_url = str(item.get("url") or "").strip()
        thumb_url = str(item.get("thumbnail") or "").strip()
        if (
            width <= MAX_OPENVERSE_IMAGE_PX
            and (height == 0 or height <= MAX_OPENVERSE_IMAGE_PX)
            and full_url
        ):
            download_url = full_url
        elif thumb_url:
            download_url = thumb_url
        else:
            continue
        source = str(item.get("source") or "").strip()
        return {
            "title": title,
            "author": str(item.get("creator") or "").strip(),
            "license": lic,
            "source_name": f"Openverse ({source})" if source else "Openverse",
            "source_url": str(item.get("foreign_landing_url") or "").strip(),
            "download_url": download_url,
            "width": width,
            "height": height,
        }
    return None


def _sanitize_url_for_log(url: str) -> str:
    parsed = urllib.parse.urlsplit(url)
    return f"{parsed.scheme}://{parsed.netloc}{parsed.path}"


def http_get_bytes(
    url: str,
    timeout: int = 30,
    user_agent: str = USER_AGENT,
    max_bytes: int | None = None,
    headers: dict[str, str] | None = None,
) -> bytes:
    req_headers = {"User-Agent": user_agent}
    if headers:
        req_headers.update(headers)
    req = urllib.request.Request(url, headers=req_headers)
    safe_url = _sanitize_url_for_log(url)
    try:
        with urllib.request.urlopen(req, timeout=timeout, context=_SSL_CONTEXT) as resp:
            if max_bytes is not None:
                cl_header = resp.headers.get("Content-Length")
                if cl_header and cl_header.isdigit() and int(cl_header) > max_bytes:
                    raise ValueError(f"File at {safe_url} exceeds {max_bytes} bytes")
                data = resp.read(max_bytes + 1)
                if len(data) > max_bytes:
                    raise ValueError(f"File at {safe_url} exceeds {max_bytes} bytes")
                return data
            return resp.read()
    except urllib.error.HTTPError as exc:
        raise RuntimeError(f"HTTP {exc.code} GET {safe_url}") from None
    except (urllib.error.URLError, ssl.SSLError):
        # Fallback to macOS/system curl (--http1.1 avoids CDN H2 stream resets).
        cmd = ["/usr/bin/curl", "-fsSL", "--http1.1", "-A", user_agent, "--max-time", str(timeout)]
        for k, v in (headers or {}).items():
            cmd.extend(["-H", f"{k}: {v}"])
        if max_bytes is not None:
            cmd.extend(["--max-filesize", str(max_bytes)])
        cmd.append(url)
        try:
            result = subprocess.run(
                cmd,
                check=True,
                capture_output=True,
            )
        except subprocess.CalledProcessError as exc:
            raise RuntimeError(
                f"HTTP request failed (curl exit {exc.returncode}) for {safe_url}"
            ) from None
        if max_bytes is not None and len(result.stdout) > max_bytes:
            raise ValueError(f"File at {safe_url} exceeds {max_bytes} bytes")
        return result.stdout


def http_get_json(
    url: str,
    timeout: int = 30,
    user_agent: str = USER_AGENT,
    headers: dict[str, str] | None = None,
) -> dict[str, Any]:
    raw = http_get_bytes(url, timeout=timeout, user_agent=user_agent, headers=headers)
    return json.loads(raw.decode("utf-8"))


def _meta_val(meta: dict[str, Any], key: str) -> str:
    raw = meta.get(key)
    if isinstance(raw, dict):
        return str(raw.get("value") or "")
    return str(raw or "")


def is_ai_commons_metadata(extmetadata: dict[str, Any], title: str = "") -> bool:
    """Return True if Commons extmetadata or title contains PD-algorithm or AI markers."""
    parts = [
        str(title or ""),
        _meta_val(extmetadata, "LicenseShortName"),
        _meta_val(extmetadata, "UsageTerms"),
        _meta_val(extmetadata, "Categories"),
        _meta_val(extmetadata, "ImageDescription"),
    ]
    folded = fold_diacritics(" ".join(parts), normalize_whitespace=True)
    ai_markers = tuple(photo_match.AI_MARKERS) + (
        "generated by ai",
        "ai art",
        "synthetic media",
    )
    return any(marker in folded for marker in ai_markers)


def _extract_href(raw_html: str) -> str:
    m = re.search(r"""href=["']([^"']+)["']""", raw_html or "", flags=re.IGNORECASE)
    if not m:
        return ""
    url = html.unescape(m.group(1).strip())
    if url.startswith("//"):
        return "https:" + url
    return url


def openverse_search_photo(name: str, location: str = "") -> dict[str, Any] | None:
    global _LAST_OPENVERSE_CALL
    query = name.strip()
    if not query:
        return None
    now = time.monotonic()
    elapsed = now - _LAST_OPENVERSE_CALL
    if _LAST_OPENVERSE_CALL > 0.0 and elapsed < 1.0:
        time.sleep(1.0 - elapsed)
    _LAST_OPENVERSE_CALL = time.monotonic()

    params = urllib.parse.urlencode(
        {
            "q": query,
            "license_type": "commercial,modification",
            "page_size": "10",
        }
    )
    url = f"{OPENVERSE_API}?{params}"
    try:
        data = http_get_json(url, timeout=20, user_agent=OPENVERSE_USER_AGENT)
    except Exception as exc:  # noqa: BLE001
        print(f"  ! [openverse] query failed for {query!r}: {exc}", file=sys.stderr)
        return None
    return openverse_pick(data.get("results") or [], trail_name=name, location=location)


def _parse_commons_imageinfo_page(
    page: dict[str, Any],
    *,
    filter_excluded_subject: bool = False,
    extract_coords: bool = False,
) -> dict[str, Any] | None:
    title = page.get("title", "")
    ii_list = page.get("imageinfo") or []
    if not title or not ii_list:
        return None
    ii = ii_list[0]
    width = int(ii.get("width") or 0)
    height = int(ii.get("height") or 0)
    if width < 640 or height < 400 or height > width * 1.4:
        return None
    meta = ii.get("extmetadata") or {}
    if is_ai_commons_metadata(meta, title):
        return None
    lic = _meta_val(meta, "LicenseShortName")
    if not is_free_license(lic):
        return None
    desc = _meta_val(meta, "ImageDescription")
    cats = _meta_val(meta, "Categories")
    if filter_excluded_subject and photo_match.is_excluded_subject(title, f"{desc} {cats}"):
        return None
    download_url = ii.get("thumburl") or ii.get("url")
    if not download_url:
        return None

    lat_val: float | None = None
    lon_val: float | None = None
    if extract_coords:
        coords = page.get("coordinates") or []
        if coords and isinstance(coords[0], dict):
            clat = coords[0].get("lat")
            clon = coords[0].get("lon")
            if clat is not None and clon is not None and is_in_romania_bbox(float(clat), float(clon)):
                lat_val = float(clat)
                lon_val = float(clon)

    raw_ts = str(ii.get("timestamp") or "").strip()
    raw_dto = _meta_val(meta, "DateTimeOriginal")
    raw_dt = _meta_val(meta, "DateTime")
    captured_at = photo_match.extract_captured_at(
        {
            "captured_at": raw_dto or raw_dt or raw_ts,
            "timestamp": raw_ts,
        }
    )
    captured_year = photo_match.extract_captured_year(
        {"captured_at": captured_at, "timestamp": raw_ts}
    )
    assessments = _meta_val(meta, "Assessments")

    raw_artist = _meta_val(meta, "Artist") or _meta_val(meta, "Credit")
    desc_url = str(ii.get("descriptionurl") or "")
    row: dict[str, Any] = {
        "source": "commons",
        "source_name": "Wikimedia Commons",
        "title": title,
        "description": desc,
        "categories": cats,
        "assessments": assessments,
        "author": raw_artist,
        "author_url": _extract_href(raw_artist),
        "license": lic,
        "license_url": _meta_val(meta, "LicenseUrl"),
        "width": width,
        "height": height,
        "timestamp": raw_ts,
        "captured_at": captured_at,
        "captured_year": captured_year,
        "download_url": download_url,
        "original_url": str(ii.get("url") or download_url),
        "thumbnail_url": download_url,
        "description_url": desc_url,
        "source_url": desc_url,
    }
    if extract_coords:
        row["lat"] = lat_val
        row["lon"] = lon_val
    return row


def commons_geosearch_candidates(
    lat: float,
    lon: float,
    radius_m: int = 4000,
    *,
    get_json: Callable[[str], dict[str, Any]] | None = None,
) -> list[dict[str, Any]]:
    if not is_in_romania_bbox(lat, lon):
        return []
    fetch_json = get_json or http_get_json
    params = urllib.parse.urlencode(
        {
            "action": "query",
            "list": "geosearch",
            "gscoord": f"{lat:.5f}|{lon:.5f}",
            "gsradius": str(min(10000, max(500, radius_m))),
            "gsnamespace": "6",
            "gslimit": "40",
            "format": "json",
        }
    )
    geo_res = fetch_json(f"{COMMONS_API}?{params}")
    candidates = [
        item
        for item in geo_res.get("query", {}).get("geosearch", [])
        if is_in_romania_bbox(float(item.get("lat", 0.0)), float(item.get("lon", 0.0)))
        and is_acceptable_commons_title(item.get("title", ""))
    ]
    if not candidates:
        return []

    by_title: dict[str, dict[str, Any]] = {}
    batch_items = candidates[:40]
    for start_idx in range(0, len(batch_items), 20):
        chunk = batch_items[start_idx : start_idx + 20]
        titles = "|".join(item["title"] for item in chunk)
        info_params = urllib.parse.urlencode(
            {
                "action": "query",
                "prop": "imageinfo",
                "titles": titles,
                "iiprop": "timestamp|url|size|mime|extmetadata",
                "iiurlwidth": "1280",
                "format": "json",
            }
        )
        info_res = fetch_json(f"{COMMONS_API}?{info_params}")
        pages = info_res.get("query", {}).get("pages", {}).values()
        for page in pages:
            parsed = _parse_commons_imageinfo_page(page)
            if parsed is not None:
                by_title[parsed["title"]] = parsed

    ordered: list[dict[str, Any]] = []
    for item in candidates:
        matched = by_title.get(item.get("title", ""))
        if matched:
            row = dict(matched)
            row["dist_m"] = item.get("dist")
            row["lat"] = item.get("lat")
            row["lon"] = item.get("lon")
            ordered.append(row)
    return ordered


def commons_geosearch_photo(
    lat: float,
    lon: float,
    radius_m: int = 4000,
    *,
    get_json: Callable[[str], dict[str, Any]] | None = None,
) -> dict[str, Any] | None:
    results = commons_geosearch_candidates(lat, lon, radius_m=radius_m, get_json=get_json)
    return results[0] if results else None


def commons_search_objective_candidates(
    objective_name: str,
    *,
    location: str = "",
    get_json: Callable[[str], dict[str, Any]] | None = None,
) -> list[dict[str, Any]]:
    """Search Wikimedia Commons File namespace for a named tourist objective in Romania."""
    queries = photo_match.landmark_search_queries(objective_name, location)
    if not queries:
        return []
    fetch_json = get_json or http_get_json

    collected: list[dict[str, Any]] = []
    seen_titles: set[str] = set()

    def _run_commons_srsearch(srsearch: str) -> None:
        search_params = urllib.parse.urlencode(
            {
                "action": "query",
                "list": "search",
                "srnamespace": "6",
                "srsearch": srsearch,
                "srlimit": "8",
                "format": "json",
            }
        )
        search_res = fetch_json(f"{COMMONS_API}?{search_params}")
        hits = [
            item.get("title", "")
            for item in search_res.get("query", {}).get("search", [])
            if is_acceptable_commons_title(item.get("title", ""))
            and item.get("title", "") not in seen_titles
        ]
        if not hits:
            return
        info_params = urllib.parse.urlencode(
            {
                "action": "query",
                "prop": "imageinfo|coordinates",
                "titles": "|".join(hits[:8]),
                "iiprop": "timestamp|url|size|mime|extmetadata",
                "iiurlwidth": "1280",
                "format": "json",
            }
        )
        info_res = fetch_json(f"{COMMONS_API}?{info_params}")
        pages = info_res.get("query", {}).get("pages", {}).values()
        by_title: dict[str, dict[str, Any]] = {}
        for page in pages:
            parsed = _parse_commons_imageinfo_page(
                page, filter_excluded_subject=True, extract_coords=True
            )
            if parsed is not None:
                by_title[parsed["title"]] = parsed
        for t in hits:
            if t in by_title and t not in seen_titles:
                cand = by_title[t]
                has_coords = cand.get("lat") is not None and cand.get("lon") is not None
                if not has_coords and not _has_romania_or_massif_context(
                    cand, location, objective_name
                ):
                    continue
                seen_titles.add(t)
                collected.append(cand)

    _unambiguous_prefix_re = re.compile(
        r"^(cheile|cascada|pe[șs]tera|pestera|cetatea|m[ăa]n[ăa]stirea|manastirea|lacul)\s+\S+",
        re.I,
    )

    for q_text in queries[:5]:
        folded_q = fold_diacritics(q_text)
        srsearch = (
            f'"{q_text}" filetype:bitmap'
            if "romania" in folded_q
            else f'"{q_text}" Romania filetype:bitmap'
        )
        _run_commons_srsearch(srsearch)
        has_non_panoramio = any(not photo_match.is_panoramio_candidate(c) for c in collected)
        # If the "Romania"-constrained query yielded no non-Panoramio hits and the term is
        # an unambiguous Hungarian/Romanian landform name (e.g. Vargyas-szoros, Varghis Gorge),
        # retry without requiring the English word "Romania" (Hungarian/Erdély captions omit it).
        if not has_non_panoramio and "romania" not in folded_q and (
            "-" in q_text
            or "gorge" in folded_q
            or "torja" in folded_q
            or _unambiguous_prefix_re.match(q_text)
        ):
            _run_commons_srsearch(f'"{q_text}" filetype:bitmap')
            has_non_panoramio = any(not photo_match.is_panoramio_candidate(c) for c in collected)

        if has_non_panoramio and any(
            c.get("lat") is not None and c.get("lon") is not None for c in collected
        ):
            break
        if has_non_panoramio and len(collected) >= 3:
            break

    return collected


def load_curated_manifest(manifest_path: Path) -> dict[str, dict[str, Any]]:
    if not manifest_path.exists():
        return {}
    raw = json.loads(manifest_path.read_text(encoding="utf-8"))
    out: dict[str, dict[str, Any]] = {}
    for entry in raw:
        slug = entry.get("slug")
        if slug:
            out[slug] = entry
    return out


def fetch_public_trails(base_url: str) -> list[dict[str, Any]]:
    trails: list[dict[str, Any]] = []
    page = 1
    parsed = urllib.parse.urlsplit(base_url)
    is_local_pb = parsed.hostname in ("127.0.0.1", "localhost") or ":8090" in base_url
    endpoint = "/api/collections/trails/records" if is_local_pb else "/api/v1/trail"
    while True:
        url = (
            f"{base_url.rstrip('/')}{endpoint}"
            f"?perPage=100&page={page}&filter={urllib.parse.quote('public = true')}"
            f"&fields=id,name,location,description,lat,lon,polyline,photos,photo_credits"
        )
        res = http_get_json(url)
        items = res.get("items") or []
        trails.extend(items)
        if page >= int(res.get("totalPages") or 1):
            break
        page += 1
    return trails


def extract_osm_relation_id(description: str | None) -> int | None:
    m = OSM_RELATION_RE.search(description or "")
    return int(m.group(1)) if m else None


def patch_trail_photo_credits(
    base_url: str,
    token: str,
    trail_id: str,
    photo_credits: list[dict[str, Any]],
) -> dict[str, Any]:
    url = f"{base_url.rstrip('/')}/api/collections/trails/records/{trail_id}"
    payload = json.dumps({"photo_credits": photo_credits}).encode("utf-8")
    req = urllib.request.Request(
        url,
        data=payload,
        headers={
            "Authorization": token,
            "Content-Type": "application/json",
            "Accept": "application/json",
        },
        method="PATCH",
    )
    try:
        with urllib.request.urlopen(req, timeout=30, context=_SSL_CONTEXT) as resp:
            raw = resp.read().decode("utf-8", errors="replace")
            return json.loads(raw) if raw else {}
    except urllib.error.HTTPError as exc:
        err_body = exc.read().decode("utf-8", errors="replace")
        raise RuntimeError(f"HTTP {exc.code} PATCH {url}: {err_body}") from exc


def load_image_bytes(image_ref: str, base_dir: Path) -> bytes:
    if image_ref.startswith(("http://", "https://")):
        return http_get_bytes(image_ref)
    img_path = Path(image_ref)
    if not img_path.is_absolute():
        img_path = base_dir / img_path
    return img_path.read_bytes()


def _safe_filename(prefix: str, raw_name: str, fallback_ext: str = ".jpg") -> str:
    cleaned = re.sub(r"[^a-zA-Z0-9._-]+", "_", raw_name)
    if "." not in cleaned:
        cleaned += fallback_ext
    return f"{prefix}_{cleaned}"[:80]


def authenticate_pocketbase(
    base_url: str,
    email: str,
    password: str,
) -> str:
    data = pb_auth_with_password(base_url, email, password, timeout=30)
    return str(data["token"])


def build_photo_upload_body(
    filename: str,
    photo_bytes: bytes,
    boundary: str,
) -> bytes:
    return pb_build_multipart_body(
        boundary,
        files=[("photos+", filename, photo_bytes, "image/jpeg")],
    )


def upload_trail_photo_pocketbase(
    base_url: str,
    token: str,
    trail_id: str,
    filename: str,
    photo_bytes: bytes,
) -> dict[str, Any]:
    return pb_multipart_request(
        base_url,
        "PATCH",
        f"/api/collections/trails/records/{trail_id}",
        token,
        files=[("photos+", filename, photo_bytes, "image/jpeg")],
        boundary_prefix="----HiikoPhotoBoundary",
        timeout=60,
    )


_RATE_LIMITER = photo_sources.SourceRateLimiter(
    {
        "commons": 0.2,
        "openverse": 1.0,
        "flickr": 0.5,
        "mapillary": 0.2,
        "unsplash": 0.5,
        "pexels": 0.5,
        "pixabay": 0.65,
    }
)


def parse_args(argv: list[str] | None = None) -> argparse.Namespace:
    repo_root = Path(__file__).resolve().parent.parent
    default_manifest = repo_root / "data" / "location_photos" / "manifest.json"
    default_manifest_extra = repo_root / "data" / "trail_photos" / "manifest.jsonl"
    parser = argparse.ArgumentParser(
        description="Enrich PocketBase trails with photography and stored photo credits."
    )
    parser.add_argument(
        "--base-url",
        default="https://trasee.skillfy.ro",
        help="Target hiiko/PocketBase base URL",
    )
    parser.add_argument(
        "--trails-json",
        default="",
        help="Optional local JSON list of trails (with pre-discovered landmarks) instead of fetching --base-url",
    )
    parser.add_argument(
        "--manifest",
        default=str(default_manifest),
        help="Path to local curated location_photos/manifest.json",
    )
    parser.add_argument(
        "--manifest-extra",
        default=str(default_manifest_extra),
        help="Path to manual per-trail JSONL photo manifest (default: data/trail_photos/manifest.jsonl)",
    )
    parser.add_argument(
        "--allow-unlicensed",
        action="store_true",
        help="Allow uploading manual manifest entries with permission='unknown'",
    )
    parser.add_argument(
        "--radius-m",
        type=int,
        default=4000,
        help="Wikimedia Commons geosearch radius in meters (default: 4000)",
    )
    parser.add_argument(
        "--skip-openverse",
        action="store_true",
        help="Disable Openverse search even if --enable-openverse is passed",
    )
    parser.add_argument(
        "--enable-unsplash",
        action="store_true",
        help="Enable Unsplash stock search for review proposals",
    )
    parser.add_argument(
        "--enable-pexels",
        action="store_true",
        help="Enable Pexels stock search for review proposals",
    )
    parser.add_argument(
        "--enable-pixabay",
        action="store_true",
        help="Enable Pixabay stock search for review proposals",
    )
    parser.add_argument(
        "--enable-magnific",
        action="store_true",
        help="Enable Magnific adapter (requires --magnific-license-confirmed)",
    )
    parser.add_argument(
        "--magnific-license-confirmed",
        action="store_true",
        help="Confirm Magnific commercial license approval",
    )
    parser.add_argument(
        "--enable-flickr",
        action="store_true",
        help="Enable Flickr geosearch adapter",
    )
    parser.add_argument(
        "--flickr-storage-approved",
        action="store_true",
        help="Allow permanent upload of approved Flickr CC photos (else dry-run only)",
    )
    parser.add_argument(
        "--enable-mapillary",
        action="store_true",
        help="Enable Mapillary adapter for cabin/shelter/start destinations",
    )
    parser.add_argument(
        "--mapillary-approved",
        action="store_true",
        help="Allow Mapillary uploads (else dry-run only)",
    )
    parser.add_argument(
        "--enable-openverse",
        action="store_true",
        help="Enable Openverse search (off by default)",
    )
    parser.add_argument(
        "--review-html",
        default="",
        help="Write local self-contained HTML review page to this path",
    )
    parser.add_argument(
        "--review-out",
        default="",
        help="Write CSV of review candidates to this path",
    )
    parser.add_argument(
        "--approve-from",
        default="",
        help="Load owner-approved picks from picks.json or review CSV",
    )
    parser.add_argument(
        "--used-photos-from",
        default="",
        help="Optional JSON/CSV file of previously approved photos to avoid reusing across waves",
    )
    parser.add_argument(
        "--no-destination-cache",
        action="store_true",
        help="Disable sharing one matched photo across trails that share a destination key",
    )
    parser.add_argument(
        "--peaks-file",
        default="",
        help="Optional path to romania_peaks_v1.json override",
    )
    parser.add_argument(
        "--limit",
        type=int,
        default=0,
        help="Max trails to process (0 = all matching public trails)",
    )
    parser.add_argument(
        "--dry-run",
        action="store_true",
        help="Resolve and print photo matches without modifying PocketBase",
    )
    parser.add_argument(
        "--email",
        default="trasee@skillfy.ro",
        help="PocketBase curator account email for authenticated PATCH",
    )
    parser.add_argument(
        "--password",
        default=os.environ.get("HIIKO_CURATOR_PASSWORD", ""),
        help="Curator password (or set HIIKO_CURATOR_PASSWORD / --secret-file)",
    )
    parser.add_argument(
        "--secret-file",
        default="",
        help="Optional path to file containing curator password",
    )
    return parser.parse_args(argv)


def resolve_enabled_sources(
    opts: Any,
    *,
    secret_map: dict[str, str] | None = None,
    err_stream: Any = sys.stderr,
) -> dict[str, Any]:
    """Validate source flags and check API keys without raising on missing keys."""
    if getattr(opts, "enable_magnific", False):
        photo_sources.check_magnific_allowed(
            bool(getattr(opts, "magnific_license_confirmed", False))
        )

    key_env_map = (
        ("unsplash", "enable_unsplash", "UNSPLASH_ACCESS_KEY"),
        ("pexels", "enable_pexels", "PEXELS_API_KEY"),
        ("pixabay", "enable_pixabay", "PIXABAY_API_KEY"),
        ("magnific", "enable_magnific", "MAGNIFIC_API_KEY"),
        ("flickr", "enable_flickr", "FLICKR_API_KEY"),
        ("mapillary", "enable_mapillary", "MAPILLARY_TOKEN"),
    )
    resolved: dict[str, Any] = {}
    for source, flag_name, env_var in key_env_map:
        if getattr(opts, flag_name, False):
            resolved[source] = photo_sources.check_source_key(
                source, env_var, secret_map=secret_map, err_stream=err_stream
            )
        else:
            resolved[source] = None

    resolved["openverse"] = bool(getattr(opts, "enable_openverse", False)) and not bool(
        getattr(opts, "skip_openverse", False)
    )
    return resolved


def new_run_stats() -> dict[str, Any]:
    return {
        "trails_processed": 0,
        "accepted_by_source": {},
        "review": 0,
        "rejected_by_reason": {},
        "shared_reuses": 0,
        "api_calls_by_source": {},
    }


def _bump_counter(bucket: dict[str, int], key: str, delta: int = 1) -> None:
    bucket[key] = bucket.get(key, 0) + delta


def _utc_now_iso(now_utc: datetime | None = None) -> str:
    dt = now_utc or datetime.now(timezone.utc)
    if dt.tzinfo is None:
        dt = dt.replace(tzinfo=timezone.utc)
    return dt.strftime("%Y-%m-%dT%H:%M:%SZ")


def _infer_massif(trail: dict[str, Any], dest: dict[str, Any]) -> str:
    return str(trail.get("massif") or trail.get("location") or dest.get("name") or "").strip()


def _live_flickr_licenses(api_key: str) -> dict[str, dict[str, str]]:
    _RATE_LIMITER.wait("flickr")
    qs = urllib.parse.urlencode(
        {
            "method": "flickr.photos.licenses.getInfo",
            "api_key": api_key,
            "format": "json",
            "nojsoncallback": "1",
        }
    )
    payload = http_get_json(f"{photo_sources.FLICKR_API}?{qs}")
    return photo_sources.parse_flickr_licenses(payload)


def _live_flickr_search(
    lat: float,
    lon: float,
    api_key: str,
    license_map: dict[str, dict[str, str]],
) -> list[dict[str, Any]]:
    _RATE_LIMITER.wait("flickr")
    allowed_ids = photo_sources.allowed_flickr_license_ids(license_map)
    params = photo_sources.flickr_search_params(
        lat,
        lon,
        radius_km=2.5,
        api_key=api_key,
        license_ids=allowed_ids or None,
        sort="interestingness-desc",
    )
    qs = urllib.parse.urlencode(params)
    payload = http_get_json(f"{photo_sources.FLICKR_API}?{qs}")
    return photo_sources.parse_flickr(payload, license_map)


def _live_flickr_text_search(
    query: str,
    api_key: str,
    license_map: dict[str, dict[str, str]],
) -> list[dict[str, Any]]:
    cleaned = " ".join(str(query or "").split()).strip()
    if not cleaned:
        return []
    _RATE_LIMITER.wait("flickr")
    allowed_ids = photo_sources.allowed_flickr_license_ids(license_map)
    params = photo_sources.flickr_search_params(
        None,
        None,
        api_key=api_key,
        license_ids=allowed_ids or None,
        sort="interestingness-desc",
        text=cleaned,
        bbox=f"{RO_LON_MIN},{RO_LAT_MIN},{RO_LON_MAX},{RO_LAT_MAX}",
    )
    qs = urllib.parse.urlencode(params)
    payload = http_get_json(f"{photo_sources.FLICKR_API}?{qs}")
    return photo_sources.parse_flickr(payload, license_map)


def _live_mapillary_search(
    lat: float,
    lon: float,
    token: str,
    client: photo_sources.MapillaryClient | None = None,
) -> list[dict[str, Any]]:
    mly = client or photo_sources.MapillaryClient(token, rate_limiter=_RATE_LIMITER)
    params = photo_sources.mapillary_params(lat, lon, radius_m=50.0)
    return mly.fetch_images_in_bbox(
        params["bbox"], fields=params["fields"], limit=int(params["limit"])
    )


def _live_openverse_search(query: str) -> list[dict[str, Any]]:
    if not query.strip():
        return []
    _RATE_LIMITER.wait("openverse")
    qs = urllib.parse.urlencode(photo_sources.openverse_params(query, page_size=10))
    payload = http_get_json(
        f"{photo_sources.OPENVERSE_API}?{qs}",
        timeout=20,
        user_agent=OPENVERSE_USER_AGENT,
    )
    return photo_sources.parse_openverse(payload)


def _truncate_pixabay_query(query: str, max_len: int = 100) -> str:
    """Normalize whitespace and cap Pixabay `q` parameter at 100 chars on a word boundary."""
    cleaned = " ".join(str(query or "").split())
    if len(cleaned) <= max_len:
        return cleaned
    cut = cleaned[:max_len].rstrip()
    if " " in cut:
        head = cut.rsplit(" ", 1)[0].rstrip()
        if head:
            return head
    return cut


def _live_stock_search(
    source: str,
    query: str,
    api_key: str,
) -> list[dict[str, Any]]:
    _RATE_LIMITER.wait(source)
    if source == "unsplash":
        qs = urllib.parse.urlencode({"query": query, "per_page": "6", "orientation": "landscape"})
        payload = http_get_json(
            f"https://api.unsplash.com/search/photos?{qs}",
            headers={"Authorization": f"Client-ID {api_key}", "Accept-Version": "v1"},
        )
        return photo_sources.parse_unsplash(payload)
    if source == "pexels":
        qs = urllib.parse.urlencode({"query": query, "per_page": "6", "orientation": "landscape"})
        payload = http_get_json(
            f"https://api.pexels.com/v1/search?{qs}",
            headers={"Authorization": api_key},
        )
        return photo_sources.parse_pexels(payload)
    if source == "pixabay":
        qs = urllib.parse.urlencode(
            {
                "key": api_key,
                "q": _truncate_pixabay_query(query),
                "image_type": "photo",
                "orientation": "horizontal",
                "order": "popular",
                "safesearch": "true",
                "per_page": "6",
            }
        )
        payload = http_get_json(f"https://pixabay.com/api/?{qs}")
        return photo_sources.parse_pixabay(payload)
    return []


def _trigger_unsplash_download_http(download_location: str, api_key: str = "") -> None:
    if not download_location:
        return
    headers = {"Accept-Version": "v1"}
    if api_key:
        headers["Authorization"] = f"Client-ID {api_key}"
    http_get_bytes(download_location, timeout=15, headers=headers)


def _candidate_dedup_key(cand: dict[str, Any]) -> str:
    url = str(cand.get("original_url") or cand.get("download_url") or "").strip()
    title = str(cand.get("title") or "").strip()
    return title or url


def _photo_key_variants(cand: dict[str, Any]) -> set[str]:
    """Return raw and normalized dedup keys (title, underscore/space, URL) for cross-wave lookup."""
    variants: set[str] = set()
    primary = _candidate_dedup_key(cand)
    if primary:
        variants.add(primary)
    title = str(cand.get("title") or "").strip()
    if title:
        spaced = " ".join(title.replace("_", " ").split())
        underscored = "_".join(spaced.split())
        variants.update({title, spaced, underscored, spaced.lower()})
    for field in ("url", "original_url", "download_url", "source_url"):
        val = str(cand.get(field) or "").strip()
        if val:
            variants.add(val)
    return variants


def _is_photo_used(cand: dict[str, Any], used_photo_keys: set[str] | None) -> bool:
    if not used_photo_keys:
        return False
    return bool(_photo_key_variants(cand) & used_photo_keys)


def _record_review_row(
    review_items: list[dict[str, Any]] | None,
    *,
    trail: dict[str, Any],
    dest: dict[str, Any],
    dkey: str,
    cand: dict[str, Any],
    decision: Any,
    status: str = "review",
) -> None:
    if review_items is None:
        return
    captured_at = photo_match.extract_captured_at(cand)
    captured_year = photo_match.extract_captured_year(cand)
    review_items.append(
        {
            "trail_id": str(trail.get("id") or ""),
            "trail_name": str(trail.get("name") or ""),
            "destination": str(dest.get("name") or ""),
            "destination_key": dkey,
            "source": str(cand.get("source") or cand.get("source_name") or ""),
            "source_name": str(cand.get("source_name") or cand.get("source") or ""),
            "title": str(cand.get("title") or ""),
            "distance": round(float(decision.dist_m), 1) if decision.dist_m is not None else "",
            "captured_at": captured_at,
            "captured_year": captured_year if captured_year is not None else "",
            "assessments": str(cand.get("assessments") or ""),
            "likes": cand.get("likes") or cand.get("count_faves") or "",
            "views": cand.get("views") or "",
            "license": str(cand.get("license") or ""),
            "license_url": str(cand.get("license_url") or ""),
            "author": str(cand.get("author") or ""),
            "author_url": str(cand.get("author_url") or ""),
            "source_url": str(cand.get("source_url") or ""),
            "thumbnail_url": str(cand.get("thumbnail_url") or cand.get("original_url") or cand.get("download_url") or ""),
            "original_url": str(cand.get("original_url") or cand.get("download_url") or ""),
            "image_url": str(cand.get("image_url") or ""),
            "download_location": str(cand.get("download_location") or ""),
            "hotlink_required": bool(cand.get("hotlink_required")),
            "photo_lat": cand.get("lat"),
            "photo_lon": cand.get("lon"),
            "notice": str(cand.get("notice") or ""),
            "match": str(cand.get("match") or "place"),
            "reason": str(decision.reason),
            "status": status,
        }
    )


def _eval_candidates(
    candidates: Iterable[dict[str, Any]],
    dest: dict[str, Any],
    trail: dict[str, Any],
    dkey: str,
    *,
    stats: dict[str, Any] | None,
    review_items: list[dict[str, Any]] | None,
    allow_auto_accept: bool = True,
    used_photo_keys: set[str] | None = None,
) -> tuple[dict[str, Any], Any] | None:
    trail_name = str(trail.get("name") or "")
    objectives = dest.get("objectives") or photo_match.extract_trail_objectives(trail)
    best_accept: tuple[tuple[int, float], dict[str, Any], Any] | None = None

    for cand in candidates:
        if _is_photo_used(cand, used_photo_keys):
            if stats is not None:
                _bump_counter(stats["rejected_by_reason"], "duplicate_used_photo")
            continue
        decision = photo_match.accept(cand, dest, trail_name)
        if decision.decision == "accept" and allow_auto_accept:
            tier, sub_score = photo_match.score_candidate_for_objective(
                cand, decision.dist_m, dest, trail_name, objectives
            )
            score = (tier, sub_score)
            if best_accept is None or score > best_accept[0]:
                best_accept = (score, cand, decision)
            continue
        if decision.decision == "accept" and not allow_auto_accept:
            decision = photo_match.MatchDecision("review", decision.reason, decision.dist_m)
        if decision.decision == "review":
            if stats is not None:
                stats["review"] += 1
            _record_review_row(
                review_items,
                trail=trail,
                dest=dest,
                dkey=dkey,
                cand=cand,
                decision=decision,
            )
        elif stats is not None:
            _bump_counter(stats["rejected_by_reason"], decision.reason)

    if best_accept is not None:
        return best_accept[1], best_accept[2]
    return None


def _build_credit_extra(
    cand: dict[str, Any],
    *,
    dkey: str,
    match_kind: str,
    dist_m: float | None,
    fetched_at: str,
) -> dict[str, Any]:
    return {
        "author_url": str(cand.get("author_url") or ""),
        "license_url": str(cand.get("license_url") or ""),
        "original_url": str(cand.get("original_url") or cand.get("download_url") or ""),
        "fetched_at": fetched_at,
        "photo_lat": cand.get("lat"),
        "photo_lon": cand.get("lon"),
        "dist_m": dist_m if dist_m is not None else cand.get("dist_m"),
        "title": str(cand.get("title") or ""),
        "destination_key": dkey,
        "match": match_kind,
        "hotlink_required": bool(cand.get("hotlink_required")),
        "image_url": str(cand.get("image_url") or ""),
        "notice": str(cand.get("notice") or ""),
    }


def _collect_stock_proposals(
    *,
    trail: dict[str, Any],
    dest: dict[str, Any],
    dkey: str,
    massif: str,
    opts: Any,
    enabled_sources: dict[str, Any],
    stock_search_fn: Callable[[str, str], list[dict[str, Any]]] | None,
    stock_review_groups: dict[str, dict[str, Any]] | None,
    stats: dict[str, Any] | None,
    query_cache: dict[tuple[str, str], list[dict[str, Any]]] | None = None,
    used_photo_keys: set[str] | None = None,
) -> None:
    if stock_review_groups is None:
        return
    stock_sources = [
        s
        for s in ("unsplash", "pexels", "pixabay", "magnific")
        if getattr(opts, f"enable_{s}", False)
        and (bool(enabled_sources.get(s)) if s in enabled_sources else stock_search_fn is not None)
    ]
    if not stock_sources:
        return
    if dkey in stock_review_groups and stock_review_groups[dkey].get("candidates"):
        return

    queries = photo_sources.stock_queries(dest, massif)
    bucket: list[dict[str, Any]] = []
    seen_urls: set[str] = set()
    trail_name = str(trail.get("name") or "")

    for source in stock_sources:
        if len(bucket) >= 6:
            break
        for query in queries[:2]:
            if len(bucket) >= 6:
                break
            if stock_search_fn is None and not enabled_sources.get(source):
                break
            cache_key = (source, query)
            if stock_search_fn is None and query_cache is not None and cache_key in query_cache:
                items = query_cache[cache_key]
            else:
                if stats is not None:
                    _bump_counter(stats["api_calls_by_source"], source)
                try:
                    if stock_search_fn is not None:
                        items = stock_search_fn(source, query)
                    else:
                        items = _live_stock_search(source, query, str(enabled_sources[source]))
                        if query_cache is not None:
                            query_cache[cache_key] = items
                except Exception as exc:  # noqa: BLE001
                    err_msg = str(exc)
                    print(f"  ! [{source}-skip] {trail.get('id') or '?'}: {err_msg}", file=sys.stderr)
                    if "HTTP 403" in err_msg or "HTTP 429" in err_msg:
                        enabled_sources[source] = None
                        print(f"  ! [{source}-paused] Rate limit reached; disabling {source} for remainder of run.", file=sys.stderr)
                    break
            for cand in items:
                classification, reason = photo_sources.classify_stock_candidate(
                    cand, dest, massif, trail_name
                )
                if classification == "reject":
                    if stats is not None:
                        _bump_counter(stats["rejected_by_reason"], reason)
                    continue
                if reason not in (
                    "within_distance",
                    "name_and_context_match",
                    "massif_match",
                    "ambiguous_token_massif",
                ):
                    if stats is not None:
                        _bump_counter(stats["rejected_by_reason"], "missing_massif_or_landmark")
                    continue
                uniq = str(
                    cand.get("image_url")
                    or cand.get("original_url")
                    or cand.get("source_url")
                    or ""
                )
                stock_dedup = f"{source}:{cand.get('id') or uniq}"
                if used_photo_keys is not None and stock_dedup in used_photo_keys and classification != "place":
                    continue
                if uniq and uniq in seen_urls:
                    continue
                if uniq:
                    seen_urls.add(uniq)
                enriched = dict(cand)
                enriched["match"] = classification
                enriched["destination_key"] = dkey
                enriched["massif"] = massif
                bucket.append(enriched)

    bucket.sort(
        key=lambda c: (
            1 if c.get("match") == "place" else 0,
            photo_match.score_candidate_for_objective(c, None, dest, trail_name),
        ),
        reverse=True,
    )
    picked_stock = bucket[:6]
    if used_photo_keys is not None:
        for s_cand in picked_stock:
            if s_cand.get("match") != "place":
                s_dedup = f"{s_cand.get('source') or ''}:{s_cand.get('id') or s_cand.get('original_url') or ''}"
                if s_dedup:
                    used_photo_keys.add(s_dedup)
    stock_review_groups[dkey] = {
        "destination_key": dkey,
        "destination_name": str(dest.get("name") or trail_name),
        "trail_id": str(trail.get("id") or ""),
        "trail_name": trail_name,
        "massif": massif,
        "candidates": picked_stock,
    }


def _apply_match(
    *,
    trail: dict[str, Any],
    opts: Any,
    token: str | None,
    match_record: dict[str, Any],
    upload: Callable[..., None],
    counters: dict[str, int],
    stats: dict[str, Any] | None,
    patch_credits_fn: Callable[[dict[str, Any], list[dict[str, Any]]], Any] | None,
    trigger_download_fn: Callable[[str], Any] | None,
    download_fn: Callable[[str], bytes] | None,
    unsplash_key: str = "",
    from_cache: bool = False,
) -> None:
    tid = str(trail["id"])
    name = str(trail.get("name") or "")
    source_key = match_record["source_key"]
    match_info = match_record["match_info"]
    credit_extra = dict(match_record["credit_extra"])
    filename = match_record["filename"]
    is_unsplash = bool(credit_extra.get("hotlink_required") and credit_extra.get("image_url"))
    storage_blocked = (
        (source_key == "flickr" and not getattr(opts, "flickr_storage_approved", False))
        or (source_key == "mapillary" and not getattr(opts, "mapillary_approved", False))
    )

    counters["matched"] = counters.get("matched", 0) + 1
    if stats is not None:
        _bump_counter(stats["accepted_by_source"], source_key)

    if opts.dry_run or storage_blocked:
        mode = "dry-run-forced" if storage_blocked and not opts.dry_run else "dry-run"
        print(
            f"{tid} | {name} | {match_info['source_name']} | "
            f"{match_info['author']} | {match_info['license']} | {match_info['source_url']} [{mode}]"
        )
        return

    if is_unsplash:
        dl_loc = str(match_record.get("download_location") or "")
        if not from_cache and dl_loc and not match_record.get("download_triggered"):
            if trigger_download_fn is not None:
                trigger_download_fn(dl_loc)
            else:
                _trigger_unsplash_download_http(dl_loc, unsplash_key)
            match_record["download_triggered"] = True
        credit = build_credit(
            filename="",
            author=match_info["author"],
            license=match_info["license"],
            source_name=match_info["source_name"],
            source_url=match_info["source_url"],
            **credit_extra,
        )
        existing_credits = list(trail.get("photo_credits") or [])
        updated_credits = existing_credits + [credit]
        if patch_credits_fn is not None:
            patch_credits_fn(trail, updated_credits)
            trail["photo_credits"] = updated_credits
        elif token:
            patch_trail_photo_credits(opts.base_url, token, tid, updated_credits)
            trail["photo_credits"] = updated_credits
        return

    if match_record.get("photo_bytes") is None:
        local_file = match_record.get("local_file")
        dl_url = match_record.get("download_url")
        if local_file:
            match_record["photo_bytes"] = Path(local_file).read_bytes()
        elif dl_url:
            if download_fn is not None:
                match_record["photo_bytes"] = download_fn(dl_url)
            else:
                match_record["photo_bytes"] = http_get_bytes(dl_url)

    photo_bytes = match_record.get("photo_bytes")
    if token and photo_bytes:
        print(
            f"  + [match] {tid} | {name} -> {match_info['source_name']} "
            f"({match_info['license']})"
        )
        try:
            upload(
                trail,
                filename=filename,
                photo_bytes=photo_bytes,
                author=match_info["author"],
                license_label=match_info["license"],
                source_name=match_info["source_name"],
                source_url=match_info["source_url"],
                credit_extra=credit_extra,
            )
        except TypeError:
            upload(
                trail,
                filename=filename,
                photo_bytes=photo_bytes,
                author=match_info["author"],
                license_label=match_info["license"],
                source_name=match_info["source_name"],
                source_url=match_info["source_url"],
            )


_ROMANIA_CONTEXT_RE = re.compile(
    r"\b(romania|romaniai|carpat\w*|transilvan\w*|transylvan\w*|erdely\w*|bucegi|fagaras\w*|retezat|ceahlau|piatra craiului|"
    r"apuseni|maramures|bucovina|banat|oltenia|moldova|dobrogea|bihor|brasov|sibiu|cluj|"
    r"suceava|neamt|harghita|hargita|covasna|kovaszna|hunedoara|gorj|valcea|arges|prahova|dambovita|caras|"
    r"mehedinti|alba|mures|bistrita|bacau|vrancea|buzau|arad|satumare|satu mare|"
    r"torja|balvanyos|baraolt|bodoc)\b",
    re.I,
)
_RO_DIACRITICS_RE = re.compile(r"[ăâîșțĂÂÎȘȚ]")
_RO_LANDMARK_DEF_RE = re.compile(
    r"\b(lacul|varful|cheile|pestera|manastirea|biserica|cetatea|cabana|saua|curmatura|muntele|culmea)\b",
    re.I,
)


def _has_romania_or_massif_context(
    cand: dict[str, Any],
    massif: str,
    objective_name: str = "",
) -> bool:
    tags = cand.get("tags") or []
    tags_str = " ".join(str(t) for t in tags) if isinstance(tags, (list, tuple, set)) else str(tags)
    raw_combined = " ".join(
        str(x or "")
        for x in (
            cand.get("title"),
            cand.get("description"),
            cand.get("source_url"),
            tags_str,
        )
    )
    folded = fold_diacritics(raw_combined, normalize_whitespace=True)
    if _ROMANIA_CONTEXT_RE.search(folded):
        return True
    if massif:
        massif_tokens = photo_match.distinctive_tokens(massif)
        if massif_tokens and all(
            re.search(r"(?<![a-z0-9])" + re.escape(tok) + r"(?![a-z0-9])", folded)
            for tok in massif_tokens
        ):
            return True
    # Romanian-labeled objective match (e.g. "Lacul Bâlea", "Peștera Urșilor", "Vârful Omu")
    if objective_name and (
        _RO_DIACRITICS_RE.search(raw_combined) or _RO_LANDMARK_DEF_RE.search(folded)
    ):
        obj_tokens = photo_match.distinctive_tokens(objective_name)
        if obj_tokens and all(
            re.search(r"(?<![a-z0-9])" + re.escape(tok) + r"(?![a-z0-9])", folded)
            for tok in obj_tokens
        ):
            return True
    return False


def process_trail(
    trail: dict[str, Any],
    *,
    opts: Any,
    curated: dict[str, dict[str, Any]],
    token: str | None,
    upload: Callable[..., None],
    counters: dict[str, int],
    peaks: Any = None,
    approved_picks: dict[str, dict[str, Any]] | None = None,
    illustrative_pool: photo_sources.IllustrativePool | None = None,
    destination_cache: dict[str, dict[str, Any]] | None = None,
    enabled_sources: dict[str, Any] | None = None,
    flickr_licenses: dict[str, dict[str, str]] | None = None,
    review_items: list[dict[str, Any]] | None = None,
    stock_review_groups: dict[str, dict[str, Any]] | None = None,
    stats: dict[str, Any] | None = None,
    commons_search_fn: Callable[[float, float, int], list[dict[str, Any]]] | None = None,
    commons_objective_search_fn: Callable[[str], list[dict[str, Any]]] | None = None,
    flickr_search_fn: Callable[[float, float], list[dict[str, Any]]] | None = None,
    mapillary_search_fn: Callable[[float, float], list[dict[str, Any]]] | None = None,
    openverse_search_fn: Callable[[str], list[dict[str, Any]]] | None = None,
    stock_search_fn: Callable[[str, str], list[dict[str, Any]]] | None = None,
    download_fn: Callable[[str], bytes] | None = None,
    trigger_download_fn: Callable[[str], Any] | None = None,
    patch_credits_fn: Callable[[dict[str, Any], list[dict[str, Any]]], Any] | None = None,
    now_utc: datetime | None = None,
    query_cache: dict[tuple[str, str], list[dict[str, Any]]] | None = None,
    used_photo_keys: set[str] | None = None,
) -> None:
    """Resolve and (unless dry-run) upload or hotlink-credit a photo for one trail."""
    tid = str(trail["id"])
    name = str(trail.get("name") or "")
    location = str(trail.get("location") or "")
    lat = float(trail.get("lat") or 0.0)
    lon = float(trail.get("lon") or 0.0)
    sources_map = enabled_sources or {}

    if stats is not None:
        stats["trails_processed"] += 1

    dest = photo_match.destination_for(trail, peaks)
    dkey = photo_match.destination_key(dest)
    massif = _infer_massif(trail, dest)
    dest["massif"] = massif
    fetched_at = _utc_now_iso(now_utc)

    if destination_cache is not None and dkey in destination_cache:
        counters["shared_reuses"] = counters.get("shared_reuses", 0) + 1
        if stats is not None:
            stats["shared_reuses"] += 1
        _apply_match(
            trail=trail,
            opts=opts,
            token=token,
            match_record=destination_cache[dkey],
            upload=upload,
            counters=counters,
            stats=stats,
            patch_credits_fn=patch_credits_fn,
            trigger_download_fn=trigger_download_fn,
            download_fn=download_fn,
            unsplash_key=str(sources_map.get("unsplash") or ""),
            from_cache=True,
        )
        return

    match_record: dict[str, Any] | None = None

    # (a) Approved 'place' stock picks (from --approve-from)
    if approved_picks:
        pick = approved_picks.get(tid) or approved_picks.get(dkey)
        if pick and str(pick.get("match") or "place") == "place":
            src = str(pick.get("source") or pick.get("source_name") or "stock").lower()
            dl_url = str(pick.get("original_url") or pick.get("download_url") or "")
            match_record = {
                "source_key": src,
                "filename": _safe_filename(tid, f"{src}_{pick.get('id') or 'pick'}.jpg"),
                "download_url": dl_url,
                "download_location": str(pick.get("download_location") or ""),
                "match_info": {
                    "source_name": str(pick.get("source_name") or src.title()),
                    "author": str(pick.get("author") or ""),
                    "license": str(pick.get("license") or ""),
                    "source_url": str(pick.get("source_url") or ""),
                },
                "credit_extra": _build_credit_extra(
                    pick,
                    dkey=dkey,
                    match_kind="place",
                    dist_m=pick.get("dist_m"),
                    fetched_at=fetched_at,
                ),
            }

    # (c) Commons objective title search + geosearch around landmark / destination / start
    all_objs = photo_match.extract_trail_objectives(trail)
    primary_obj = photo_match.primary_objective_for(trail, dest)
    obj_targets = [o for o in all_objs if o.get("priority", 9) <= 3][:3]
    if not obj_targets and primary_obj and primary_obj.get("priority", 9) <= 3:
        obj_targets = [primary_obj]

    def _is_weak_match(cand: dict[str, Any], dec: Any) -> bool:
        year = photo_match.extract_captured_year(cand)
        tier, _ = photo_match.score_candidate_for_objective(
            cand, dec.dist_m, dest, name, all_objs
        )
        return photo_match.is_panoramio_candidate(cand) or (year is not None and year < 2018) or tier <= 1

    commons_picked: tuple[dict[str, Any], Any] | None = None
    if match_record is None:
        all_commons_cands: list[dict[str, Any]] = []
        seen_commons_titles: set[str] = set()

        def _add_commons_cands(rows: Iterable[dict[str, Any]]) -> None:
            for row in rows:
                ctitle = str(row.get("title") or "")
                if ctitle and ctitle in seen_commons_titles:
                    continue
                if ctitle:
                    seen_commons_titles.add(ctitle)
                all_commons_cands.append(row)

        for obj in obj_targets:
            obj_name = str(obj["name"])
            cache_key = ("commons_obj", obj_name)
            if commons_objective_search_fn is None and query_cache is not None and cache_key in query_cache:
                _add_commons_cands(query_cache[cache_key])
                continue
            if stats is not None:
                _bump_counter(stats["api_calls_by_source"], "commons")
            try:
                if commons_objective_search_fn is not None:
                    obj_cands = commons_objective_search_fn(obj_name)
                elif commons_search_fn is None:
                    _RATE_LIMITER.wait("commons")
                    obj_cands = commons_search_objective_candidates(obj_name, location=location)
                    if query_cache is not None:
                        query_cache[cache_key] = obj_cands
                else:
                    obj_cands = []
                _add_commons_cands(obj_cands)
            except Exception as exc:  # noqa: BLE001
                print(f"  ! [commons-obj-skip] {tid}: {exc}", file=sys.stderr)

        search_points: list[tuple[float, float]] = []
        dlat, dlon = float(dest.get("lat") or 0.0), float(dest.get("lon") or 0.0)
        if trail.get("landmarks") and primary_obj and primary_obj.get("lat") is not None and primary_obj.get("lon") is not None:
            olat, olon = float(primary_obj["lat"]), float(primary_obj["lon"])
            if is_in_romania_bbox(olat, olon) and (
                not is_in_romania_bbox(dlat, dlon) or _distance_m(olat, olon, dlat, dlon) > 400.0
            ):
                search_points.append((olat, olon))
        if is_in_romania_bbox(dlat, dlon):
            search_points.append((dlat, dlon))
        if is_in_romania_bbox(lat, lon) and (
            not search_points or _distance_m(dlat, dlon, lat, lon) > 50.0
        ):
            search_points.append((lat, lon))

        picked: tuple[dict[str, Any], Any] | None = None
        for idx, (slat, slon) in enumerate(search_points):
            if stats is not None:
                _bump_counter(stats["api_calls_by_source"], "commons")
            if commons_search_fn is not None:
                cands = commons_search_fn(slat, slon, opts.radius_m)
            else:
                _RATE_LIMITER.wait("commons")
                cands = commons_geosearch_candidates(slat, slon, radius_m=opts.radius_m)
            prev_len = len(all_commons_cands)
            _add_commons_cands(cands)
            batch = all_commons_cands if idx == 0 else all_commons_cands[prev_len:]
            cand_picked = _eval_candidates(
                batch,
                dest,
                trail,
                dkey,
                stats=stats,
                review_items=review_items,
                used_photo_keys=used_photo_keys,
            )
            if cand_picked is not None:
                if picked is None:
                    picked = cand_picked
                else:
                    s_new = photo_match.score_candidate_for_objective(
                        cand_picked[0], cand_picked[1].dist_m, dest, name, all_objs
                    )
                    s_old = photo_match.score_candidate_for_objective(
                        picked[0], picked[1].dist_m, dest, name, all_objs
                    )
                    if s_new > s_old:
                        picked = cand_picked
                if not _is_weak_match(picked[0], picked[1]):
                    break
        if picked is None and all_commons_cands and not search_points:
            picked = _eval_candidates(
                all_commons_cands,
                dest,
                trail,
                dkey,
                stats=stats,
                review_items=review_items,
                used_photo_keys=used_photo_keys,
            )
        commons_picked = picked
        if picked is not None:
            cand, decision = picked
            match_record = {
                "source_key": "commons",
                "filename": _safe_filename(tid, str(cand.get("title") or "commons").replace("File:", "")),
                "download_url": str(cand.get("download_url") or cand.get("original_url") or ""),
                "match_info": {
                    "source_name": "Wikimedia Commons",
                    "author": str(cand.get("author") or ""),
                    "license": str(cand.get("license") or ""),
                    "source_url": str(cand.get("description_url") or cand.get("source_url") or ""),
                },
                "credit_extra": _build_credit_extra(
                    cand,
                    dkey=dkey,
                    match_kind="place",
                    dist_m=decision.dist_m,
                    fetched_at=fetched_at,
                ),
                "_cand": cand,
                "_decision": decision,
            }

    # (d) Flickr (if enabled): also run when Commons only found a weak/old Panoramio match (dry-run or flickr-approved)
    flickr_key = sources_map.get("flickr")
    flickr_can_upgrade = (
        commons_picked is not None
        and _is_weak_match(commons_picked[0], commons_picked[1])
        and (getattr(opts, "dry_run", False) or getattr(opts, "flickr_storage_approved", False))
    )
    if (
        (match_record is None or flickr_can_upgrade)
        and getattr(opts, "enable_flickr", False)
        and (flickr_search_fn is not None or flickr_key)
    ):
        dlat, dlon = float(dest.get("lat") or 0.0), float(dest.get("lon") or 0.0)
        if is_in_romania_bbox(dlat, dlon):
            if stats is not None:
                _bump_counter(stats["api_calls_by_source"], "flickr")
            fcands: list[dict[str, Any]] = []
            try:
                if flickr_search_fn is not None:
                    fcands = flickr_search_fn(dlat, dlon)
                else:
                    lmap = flickr_licenses if flickr_licenses is not None else _live_flickr_licenses(str(flickr_key))
                    fcands = _live_flickr_search(dlat, dlon, str(flickr_key), lmap)
            except Exception as exc:  # noqa: BLE001
                print(f"  ! [flickr-skip] {tid}: {exc}", file=sys.stderr)
                if "HTTP 429" in str(exc):
                    sources_map["flickr"] = None
            picked = _eval_candidates(
                fcands,
                dest,
                trail,
                dkey,
                stats=stats,
                review_items=review_items,
                used_photo_keys=used_photo_keys,
            )
            if picked is None and flickr_search_fn is None and sources_map.get("flickr") and primary_obj:
                q_variants = photo_match.landmark_search_queries(str(primary_obj.get("name") or ""), location)
                if q_variants:
                    try:
                        if stats is not None:
                            _bump_counter(stats["api_calls_by_source"], "flickr")
                        lmap = flickr_licenses if flickr_licenses is not None else _live_flickr_licenses(str(flickr_key))
                        ftext_cands = _live_flickr_text_search(q_variants[0], str(flickr_key), lmap)
                        picked = _eval_candidates(
                            ftext_cands,
                            dest,
                            trail,
                            dkey,
                            stats=stats,
                            review_items=review_items,
                            used_photo_keys=used_photo_keys,
                        )
                    except Exception as exc:  # noqa: BLE001
                        print(f"  ! [flickr-text-skip] {tid}: {exc}", file=sys.stderr)
            if picked is not None:
                use_flickr = match_record is None
                if not use_flickr and commons_picked is not None:
                    s_flickr = photo_match.score_candidate_for_objective(
                        picked[0], picked[1].dist_m, dest, name, all_objs
                    )
                    s_commons = photo_match.score_candidate_for_objective(
                        commons_picked[0], commons_picked[1].dist_m, dest, name, all_objs
                    )
                    use_flickr = s_flickr > s_commons
                if use_flickr:
                    cand, decision = picked
                    match_record = {
                        "source_key": "flickr",
                        "filename": _safe_filename(tid, f"flickr_{cand.get('id') or 'photo'}.jpg"),
                        "download_url": str(cand.get("original_url") or ""),
                        "match_info": {
                            "source_name": "Flickr",
                            "author": str(cand.get("author") or ""),
                            "license": str(cand.get("license") or ""),
                            "source_url": str(cand.get("source_url") or ""),
                        },
                        "credit_extra": _build_credit_extra(
                            cand,
                            dkey=dkey,
                            match_kind="place",
                            dist_m=decision.dist_m,
                            fetched_at=fetched_at,
                        ),
                        "_cand": cand,
                    }

    # (e) Mapillary (if enabled and destination kind in cabin, shelter, start)
    mly_token = sources_map.get("mapillary")
    if (
        match_record is None
        and getattr(opts, "enable_mapillary", False)
        and dest.get("kind") in ("cabin", "shelter", "start")
        and (mapillary_search_fn is not None or mly_token)
    ):
        dlat, dlon = float(dest.get("lat") or 0.0), float(dest.get("lon") or 0.0)
        if is_in_romania_bbox(dlat, dlon):
            if stats is not None:
                _bump_counter(stats["api_calls_by_source"], "mapillary")
            mcands: list[dict[str, Any]] = []
            try:
                if mapillary_search_fn is not None:
                    mcands = mapillary_search_fn(dlat, dlon)
                else:
                    mcands = _live_mapillary_search(dlat, dlon, str(mly_token))
            except Exception as exc:  # noqa: BLE001
                print(f"  ! [mapillary-skip] {tid}: {exc}", file=sys.stderr)
                if isinstance(exc, photo_sources.MapillaryRateLimitError) or "429" in str(exc):
                    sources_map["mapillary"] = None
            picked = _eval_candidates(
                mcands, dest, trail, dkey, stats=stats, review_items=review_items
            )
            if picked is not None:
                cand, decision = picked
                match_record = {
                    "source_key": "mapillary",
                    "filename": _safe_filename(tid, f"mapillary_{cand.get('id') or 'img'}.jpg"),
                    "download_url": str(cand.get("original_url") or ""),
                    "match_info": {
                        "source_name": "Mapillary",
                        "author": str(cand.get("author") or ""),
                        "license": str(cand.get("license") or "CC BY-SA 4.0"),
                        "source_url": str(cand.get("source_url") or ""),
                    },
                    "credit_extra": _build_credit_extra(
                        cand,
                        dkey=dkey,
                        match_kind="place",
                        dist_m=decision.dist_m,
                        fetched_at=fetched_at,
                    ),
                }

    # (e2) Curated local manifest fallback (only if Commons/Flickr/Mapillary found no specific match)
    if match_record is None:
        slug = match_curated_slug(name, location, lat=lat, lon=lon)
        local_entry = curated.get(slug) if slug else None
        if local_entry and Path(local_entry["file"]).exists():
            match_record = {
                "source_key": "curated",
                "filename": f"{slug}_{tid}.jpg",
                "local_file": local_entry["file"],
                "match_info": {
                    "source_name": "Wikimedia Commons",
                    "author": local_entry.get("author") or "",
                    "license": local_entry.get("license") or "",
                    "source_url": local_entry.get("sourceUrl") or "",
                },
                "credit_extra": _build_credit_extra(
                    {}, dkey=dkey, match_kind="place", dist_m=None, fetched_at=fetched_at
                ),
            }

    # (f) Openverse (if enabled; no coords -> review only, never auto-accept)
    openverse_on = bool(getattr(opts, "enable_openverse", False)) and not bool(
        getattr(opts, "skip_openverse", False)
    )
    if match_record is None and openverse_on:
        if primary_obj and primary_obj.get("name"):
            ov_base = str(primary_obj["name"])
        else:
            ov_base = photo_match.distinctive_place_phrase(str(dest.get("name") or name)) or name
        ov_variants = photo_match.landmark_search_queries(ov_base, location) or [ov_base]
        ov_cands: list[dict[str, Any]] = []
        for ov_cand_base in ov_variants[:2]:
            ov_query = (
                ov_cand_base
                if "romania" in fold_diacritics(ov_cand_base)
                else f"{ov_cand_base} Romania"
            )
            ov_cache_key = ("openverse", ov_query)
            if openverse_search_fn is None and query_cache is not None and ov_cache_key in query_cache:
                batch_ov = query_cache[ov_cache_key]
            else:
                if stats is not None:
                    _bump_counter(stats["api_calls_by_source"], "openverse")
                try:
                    if openverse_search_fn is not None:
                        batch_ov = openverse_search_fn(ov_query)
                    else:
                        batch_ov = _live_openverse_search(ov_query)
                        if query_cache is not None:
                            query_cache[ov_cache_key] = batch_ov
                except Exception as exc:  # noqa: BLE001
                    print(f"  ! [openverse-skip] {tid}: {exc}", file=sys.stderr)
                    batch_ov = []
            if batch_ov:
                ov_cands.extend(batch_ov)
                break
        filtered_ov: list[dict[str, Any]] = []
        ov_obj_name = str((primary_obj or {}).get("name") or dest.get("name") or "")
        for oc in ov_cands:
            has_coords = oc.get("lat") is not None and oc.get("lon") is not None
            if not has_coords and not _has_romania_or_massif_context(oc, massif, ov_obj_name):
                if stats is not None:
                    _bump_counter(stats["rejected_by_reason"], "missing_context")
                continue
            filtered_ov.append(oc)
        picked = _eval_candidates(
            filtered_ov, dest, trail, dkey, stats=stats, review_items=review_items
        )
        if picked is not None:
            cand, decision = picked
            raw_ov_name = Path(
                urllib.parse.urlsplit(str(cand.get("download_url") or "")).path
            ).name or "openverse.jpg"
            match_record = {
                "source_key": "openverse",
                "filename": _safe_filename(tid, raw_ov_name),
                "download_url": str(cand.get("download_url") or cand.get("original_url") or ""),
                "match_info": {
                    "source_name": str(cand.get("source_name") or "Openverse"),
                    "author": str(cand.get("author") or ""),
                    "license": str(cand.get("license") or ""),
                    "source_url": str(cand.get("source_url") or ""),
                },
                "credit_extra": _build_credit_extra(
                    cand,
                    dkey=dkey,
                    match_kind="place",
                    dist_m=decision.dist_m,
                    fetched_at=fetched_at,
                ),
            }

    # Collect stock proposals for --review-html if stock sources are enabled and not yet approved
    if match_record is None:
        _collect_stock_proposals(
            trail=trail,
            dest=dest,
            dkey=dkey,
            massif=massif,
            opts=opts,
            enabled_sources=sources_map,
            stock_search_fn=stock_search_fn,
            stock_review_groups=stock_review_groups,
            stats=stats,
            query_cache=query_cache,
            used_photo_keys=used_photo_keys,
        )

    # (g) Approved 'illustrative' stock photo for massif (max 6 per massif rotated)
    if match_record is None and illustrative_pool is not None:
        ill = illustrative_pool.next_for(massif)
        if ill is not None:
            src = str(ill.get("source") or ill.get("source_name") or "stock").lower()
            match_record = {
                "source_key": src,
                "filename": _safe_filename(tid, f"{src}_{ill.get('id') or 'ill'}.jpg"),
                "download_url": str(ill.get("original_url") or ill.get("download_url") or ""),
                "download_location": str(ill.get("download_location") or ""),
                "match_info": {
                    "source_name": str(ill.get("source_name") or src.title()),
                    "author": str(ill.get("author") or ""),
                    "license": str(ill.get("license") or ""),
                    "source_url": str(ill.get("source_url") or ""),
                },
                "credit_extra": _build_credit_extra(
                    ill,
                    dkey=dkey,
                    match_kind="illustrative",
                    dist_m=None,
                    fetched_at=fetched_at,
                ),
            }

    if match_record is None:
        print(f"  - [skip] {tid} | {name} ({lat:.4f}, {lon:.4f})")
        return

    if used_photo_keys is not None and isinstance(match_record.get("_cand"), dict):
        ukey = _candidate_dedup_key(match_record["_cand"])
        if ukey:
            used_photo_keys.add(ukey)

    if destination_cache is not None and match_record["credit_extra"].get("match") != "illustrative":
        destination_cache[dkey] = match_record

    _apply_match(
        trail=trail,
        opts=opts,
        token=token,
        match_record=match_record,
        upload=upload,
        counters=counters,
        stats=stats,
        patch_credits_fn=patch_credits_fn,
        trigger_download_fn=trigger_download_fn,
        download_fn=download_fn,
        unsplash_key=str(sources_map.get("unsplash") or ""),
        from_cache=False,
    )


def run_all(
    trails: Iterable[dict[str, Any]],
    process: Callable[[dict[str, Any]], None],
    credits_missing_ids: list[str],
) -> tuple[list[str], list[str]]:
    """Run `process` per trail; a failure is reported and never aborts the run.

    Returns (credits-missing ids, failed ids).
    """
    failed: list[str] = []
    for trail in trails:
        try:
            process(trail)
        except Exception as exc:  # noqa: BLE001
            tid = str(trail.get("id") or "?")
            print(f"  ! [trail-failed] {tid}: {exc}", file=sys.stderr)
            failed.append(tid)
    return list(credits_missing_ids), failed


def render_review_html(
    stock_review_groups: dict[str, dict[str, Any]],
    review_items: list[dict[str, Any]] | None = None,
) -> str:
    """Render a self-contained local HTML review page that exports `picks.json`."""
    groups_by_key: dict[str, dict[str, Any]] = {}
    for dkey, grp in stock_review_groups.items():
        groups_by_key[dkey] = {
            "destination_key": dkey,
            "destination_name": str(grp.get("destination_name") or dkey),
            "trail_id": str(grp.get("trail_id") or ""),
            "trail_name": str(grp.get("trail_name") or ""),
            "massif": str(grp.get("massif") or ""),
            "stock": list(grp.get("candidates") or [])[:6],
            "review": [],
        }

    for item in review_items or []:
        dkey = str(item.get("destination_key") or f"trail:{item.get('trail_id') or ''}")
        grp = groups_by_key.setdefault(
            dkey,
            {
                "destination_key": dkey,
                "destination_name": str(item.get("destination") or item.get("trail_name") or dkey),
                "trail_id": str(item.get("trail_id") or ""),
                "trail_name": str(item.get("trail_name") or ""),
                "massif": str(item.get("massif") or ""),
                "stock": [],
                "review": [],
            },
        )
        grp["review"].append(dict(item))

    embedded_groups: list[dict[str, Any]] = []
    sections_html: list[str] = []

    for g_idx, grp in enumerate(groups_by_key.values()):
        dkey = grp["destination_key"]
        all_cands = list(grp["stock"])[:6] + list(grp["review"])
        embedded_groups.append({"destination_key": dkey, "candidates": all_cands})

        cards_html: list[str] = []
        for c_idx, cand in enumerate(all_cands):
            badge = str(cand.get("match") or cand.get("status") or "review")
            src_name = html.escape(str(cand.get("source_name") or cand.get("source") or ""))
            lic = html.escape(str(cand.get("license") or ""))
            author = html.escape(str(cand.get("author") or ""))
            title = html.escape(str(cand.get("title") or ""))
            thumb = html.escape(
                str(
                    cand.get("thumbnail_url")
                    or cand.get("image_url")
                    or cand.get("original_url")
                    or ""
                )
            )
            src_url = html.escape(str(cand.get("source_url") or ""))
            cap_year = photo_match.extract_captured_year(cand)
            cap_at = photo_match.extract_captured_at(cand)
            date_label = str(cap_year) if cap_year else (cap_at[:10] if cap_at else "")
            pop_bits: list[str] = []
            if cand.get("assessments"):
                pop_bits.append(str(cand["assessments"]))
            likes_val = photo_match._coerce_nonneg_int(cand.get("likes") or cand.get("count_faves"))
            if likes_val > 0:
                pop_bits.append(f"★ {likes_val}")
            views_val = photo_match._coerce_nonneg_int(cand.get("views"))
            if views_val > 0:
                pop_bits.append(f"{views_val} views")
            extra_meta = " · ".join(
                bit for bit in ([date_label] if date_label else []) + pop_bits if bit
            )
            extra_html = f" · <small>{html.escape(extra_meta)}</small>" if extra_meta else ""
            cards_html.append(
                f'<label class="card">'
                f'<input type="radio" name="dest_{g_idx}" value="{c_idx}">'
                f'<img src="{thumb}" alt="{title}" loading="lazy">'
                f'<div class="meta">'
                f'<span class="badge badge-{html.escape(badge)}">{html.escape(badge)}</span> '
                f'<strong>{src_name}</strong> · {lic}{extra_html}<br>'
                f'<span>{title}</span><br>'
                f'<small>Autor: {author}</small> '
                f'<a href="{src_url}" target="_blank" rel="noopener">Sursă</a>'
                f"</div></label>"
            )

        dest_title = html.escape(str(grp["destination_name"]))
        trail_title = html.escape(str(grp["trail_name"]))
        sections_html.append(
            f'<section class="dest" data-gidx="{g_idx}">'
            f"<h2>{dest_title} <small>({html.escape(dkey)} · {trail_title})</small></h2>"
            f'<div class="grid">{"".join(cards_html)}</div>'
            f"</section>"
        )

    payload_json = json.dumps(embedded_groups, ensure_ascii=False).replace("</", "<\\/")
    return f"""<!DOCTYPE html>
<html lang="ro">
<head>
<meta charset="utf-8">
<title>hiiko — Photo Review</title>
<style>
body {{ font-family: system-ui, sans-serif; margin: 24px; background: #fafaf7; color: #1f2937; }}
header {{ display: flex; justify-content: space-between; align-items: center; position: sticky; top: 0; background: #fafaf7; padding: 12px 0; border-bottom: 1px solid #e5e7eb; }}
button {{ background: #2f5d50; color: #fff; border: 0; padding: 10px 16px; border-radius: 8px; cursor: pointer; font-weight: 600; }}
.dest {{ margin: 24px 0; }}
.grid {{ display: grid; grid-template-columns: repeat(auto-fill, minmax(260px, 1fr)); gap: 14px; }}
.card {{ display: block; border: 1px solid #d1d5db; border-radius: 10px; padding: 10px; background: #fff; cursor: pointer; }}
.card img {{ width: 100%; height: 170px; object-fit: cover; border-radius: 6px; margin-top: 6px; }}
.badge {{ display: inline-block; padding: 2px 7px; border-radius: 999px; font-size: 12px; font-weight: 600; background: #e5e7eb; }}
.badge-place {{ background: #d1fae5; color: #065f46; }}
.badge-illustrative {{ background: #fef3c7; color: #92400e; }}
.badge-review {{ background: #dbeafe; color: #1e40af; }}
</style>
</head>
<body>
<header>
  <h1>hiiko — Photo Review ({len(embedded_groups)} destinations)</h1>
  <button id="export-btn" type="button">Download picks.json</button>
</header>
{"".join(sections_html)}
<script id="review-data" type="application/json">{payload_json}</script>
<script>
document.getElementById("export-btn").addEventListener("click", function() {{
  var groups = JSON.parse(document.getElementById("review-data").textContent);
  var picks = {{}};
  groups.forEach(function(g, idx) {{
    var checked = document.querySelector('input[name="dest_' + idx + '"]:checked');
    if (checked) {{
      var c = g.candidates[parseInt(checked.value, 10)];
      if (c) picks[g.destination_key] = c;
    }}
  }});
  var blob = new Blob([JSON.stringify(picks, null, 2)], {{type: "application/json"}});
  var a = document.createElement("a");
  a.href = URL.createObjectURL(blob);
  a.download = "picks.json";
  a.click();
}});
</script>
</body>
</html>
"""


REVIEW_CSV_COLUMNS = (
    "trail_id",
    "trail_name",
    "destination",
    "source",
    "title",
    "distance",
    "captured_year",
    "captured_at",
    "assessments",
    "likes",
    "views",
    "license",
    "source_url",
    "thumbnail_url",
    "status",
    "match",
    "destination_key",
    "author",
    "author_url",
    "license_url",
    "original_url",
    "image_url",
    "download_location",
    "hotlink_required",
    "notice",
)


def write_review_csv(out_path: Path | str, review_items: Iterable[dict[str, Any]]) -> Path:
    """Write review candidates CSV atomically."""
    target = Path(out_path)
    buf = io.StringIO()
    writer = csv.DictWriter(buf, fieldnames=list(REVIEW_CSV_COLUMNS), extrasaction="ignore")
    writer.writeheader()
    for row in review_items:
        writer.writerow({col: row.get(col, "") for col in REVIEW_CSV_COLUMNS})
    write_text_atomic(target, buf.getvalue())
    return target


def _register_approved_pick(
    pick: dict[str, Any],
    *,
    key_hint: str,
    place_picks: dict[str, dict[str, Any]],
    illustrative_pool: photo_sources.IllustrativePool,
) -> None:
    match_kind = str(pick.get("match") or "place").strip().lower()
    if match_kind == "illustrative":
        massif = str(pick.get("massif") or pick.get("destination") or "Romania").strip()
        illustrative_pool.add(massif, pick)
        return
    for key in (
        key_hint,
        str(pick.get("destination_key") or "").strip(),
        str(pick.get("trail_id") or "").strip(),
    ):
        if key:
            place_picks[key] = pick


def load_approved_picks(
    path: Path | str,
) -> tuple[dict[str, dict[str, Any]], photo_sources.IllustrativePool]:
    """Load owner-approved picks from `picks.json` or a review CSV (`status == ok`)."""
    target = Path(path)
    place_picks: dict[str, dict[str, Any]] = {}
    illustrative_pool = photo_sources.IllustrativePool(max_per_massif=6)

    if target.suffix.lower() == ".json":
        raw = json.loads(target.read_text(encoding="utf-8"))
        if isinstance(raw, dict) and isinstance(raw.get("picks"), dict):
            raw = raw["picks"]
        if isinstance(raw, dict):
            for key, pick in raw.items():
                if isinstance(pick, dict):
                    _register_approved_pick(
                        pick,
                        key_hint=str(key),
                        place_picks=place_picks,
                        illustrative_pool=illustrative_pool,
                    )
        elif isinstance(raw, list):
            for pick in raw:
                if isinstance(pick, dict):
                    _register_approved_pick(
                        pick,
                        key_hint="",
                        place_picks=place_picks,
                        illustrative_pool=illustrative_pool,
                    )
        return place_picks, illustrative_pool

    with target.open("r", encoding="utf-8", newline="") as fh:
        for row in csv.DictReader(fh):
            if str(row.get("status") or "").strip().lower() != "ok":
                continue
            normalized = dict(row)
            hotlink_raw = str(row.get("hotlink_required") or "").strip().lower()
            normalized["hotlink_required"] = hotlink_raw in ("1", "true", "yes")
            if not normalized.get("original_url"):
                normalized["original_url"] = str(row.get("thumbnail_url") or "")
            _register_approved_pick(
                normalized,
                key_hint="",
                place_picks=place_picks,
                illustrative_pool=illustrative_pool,
            )
    return place_picks, illustrative_pool


def load_used_photo_keys(path: Path | str) -> set[str]:
    """Load title/URL dedup keys from curated_approved.json, picks.json, or a review CSV."""
    target = Path(path)
    keys: set[str] = set()
    if not target.exists():
        return keys
    if target.suffix.lower() == ".json":
        raw = json.loads(target.read_text(encoding="utf-8"))
        if isinstance(raw, dict):
            if isinstance(raw.get("picks"), dict):
                items: Iterable[Any] = raw["picks"].values()
            else:
                items = raw.values()
        elif isinstance(raw, list):
            items = raw
        else:
            items = []
        for item in items:
            if isinstance(item, dict):
                keys.update(_photo_key_variants(item))
        return keys
    with target.open("r", encoding="utf-8", newline="") as fh:
        for row in csv.DictReader(fh):
            status = str(row.get("status") or "").strip().lower()
            if status in ("ok", "matched", "approved"):
                keys.update(_photo_key_variants(row))
    return keys


def format_dry_run_summary(stats: dict[str, Any]) -> str:
    """Format end-of-run summary for dry-run and live enrichment runs."""
    def _fmt_map(data: dict[str, int]) -> str:
        if not data:
            return "none"
        return ", ".join(f"{k}: {v}" for k, v in sorted(data.items()))

    lines = [
        f"Trails processed: {int(stats.get('trails_processed', 0))}",
        f"Accepted by source: {_fmt_map(stats.get('accepted_by_source') or {})}",
        f"Review: {int(stats.get('review', 0))}",
        f"Rejected by reason: {_fmt_map(stats.get('rejected_by_reason') or {})}",
        f"Shared reuses: {int(stats.get('shared_reuses', 0))}",
        f"API calls by source: {_fmt_map(stats.get('api_calls_by_source') or {})}",
    ]
    return "\n".join(lines)


def main() -> None:
    args = parse_args()
    try:
        enabled_sources = resolve_enabled_sources(args)
    except RuntimeError as exc:
        print(f"[Error] {exc}", file=sys.stderr)
        sys.exit(2)

    curated = load_curated_manifest(Path(args.manifest))
    peaks = photo_match.load_peaks(args.peaks_file or None)
    if args.trails_json and Path(args.trails_json).exists():
        all_trails = json.loads(Path(args.trails_json).read_text(encoding="utf-8"))
        print(f"[Load] Loaded {len(all_trails)} trails from {args.trails_json}")
    else:
        all_trails = fetch_public_trails(args.base_url)
    by_id: dict[str, dict[str, Any]] = {t["id"]: t for t in all_trails if t.get("id")}
    by_osm_rel: dict[int, dict[str, Any]] = {}
    for t in all_trails:
        rel_id = extract_osm_relation_id(t.get("description"))
        if rel_id is not None:
            by_osm_rel[rel_id] = t

    token: str | None = None
    if not args.dry_run:
        password = args.password
        if not password and args.secret_file:
            password = Path(args.secret_file).read_text(encoding="utf-8").strip()
        if not password:
            raise RuntimeError(
                "Missing credentials for upload mode. Pass --secret-file, --password, or use --dry-run."
            )
        token = authenticate_pocketbase(args.base_url, args.email, password)

    trails_needing: list[dict[str, Any]] = []
    counters: dict[str, int] = {"matched": 0, "shared_reuses": 0}
    stats = new_run_stats()
    destination_cache: dict[str, dict[str, Any]] | None = {}
    if args.no_destination_cache or args.used_photos_from:
        destination_cache = None
    review_items: list[dict[str, Any]] = []
    stock_review_groups: dict[str, dict[str, Any]] = {}
    approved_picks: dict[str, dict[str, Any]] = {}
    illustrative_pool = photo_sources.IllustrativePool(max_per_massif=6)
    used_photo_keys: set[str] = set()
    if args.approve_from:
        approved_picks, illustrative_pool = load_approved_picks(args.approve_from)
        used_photo_keys.update(load_used_photo_keys(args.approve_from))
    if args.used_photos_from:
        used_photo_keys.update(load_used_photo_keys(args.used_photos_from))
    flickr_licenses: dict[str, dict[str, str]] | None = None
    if enabled_sources.get("flickr"):
        flickr_licenses = _live_flickr_licenses(str(enabled_sources["flickr"]))

    failed_ids: list[str] = []
    uploaded_count = 0
    manual_enriched_ids: set[str] = set()
    credits_missing_ids: list[str] = []

    def _upload_and_record_credit(
        trail: dict[str, Any],
        filename: str,
        photo_bytes: bytes,
        author: str,
        license_label: str,
        source_name: str,
        source_url: str,
        image: str = "",
        credit_extra: dict[str, Any] | None = None,
    ) -> None:
        nonlocal uploaded_count
        assert token is not None
        before_photos = list(trail.get("photos") or [])
        record = upload_trail_photo_pocketbase(
            args.base_url,
            token,
            trail["id"],
            filename,
            photo_bytes,
        )
        uploaded_count += 1
        after_photos = list(record.get("photos") or [])
        stored = new_photo_filename(before=before_photos, after=after_photos)
        trail["photos"] = after_photos
        if stored:
            raw_existing = record.get("photo_credits")
            if not isinstance(raw_existing, list):
                raw_existing = trail.get("photo_credits")
            existing_credits = list(raw_existing) if isinstance(raw_existing, list) else []
            credit = build_credit(
                filename=stored,
                author=author,
                license=license_label,
                source_name=source_name,
                source_url=source_url,
                image=image,
                **(credit_extra or {}),
            )
            updated_credits = existing_credits + [credit]
            try:
                patch_trail_photo_credits(args.base_url, token, trail["id"], updated_credits)
                trail["photo_credits"] = updated_credits
            except Exception as exc:  # noqa: BLE001
                if should_retry_credit(trail):
                    try:
                        patch_trail_photo_credits(
                            args.base_url, token, trail["id"], updated_credits
                        )
                        trail["photo_credits"] = updated_credits
                        return
                    except Exception as retry_exc:  # noqa: BLE001
                        exc = retry_exc
                print(
                    f"  ! [credit-failed] {trail['id']}: {exc}",
                    file=sys.stderr,
                )
                if trail["id"] not in credits_missing_ids:
                    credits_missing_ids.append(trail["id"])

    try:
        # Pass 1: manual manifest entries (processed first, even for trails that already have photos).
        manifest_extra_path = Path(args.manifest_extra)
        if manifest_extra_path.exists():
            raw_lines = manifest_extra_path.read_text(encoding="utf-8").splitlines()
            manual_entries, skipped_manual = parse_manual_manifest(
                raw_lines, allow_unlicensed=args.allow_unlicensed
            )
            if skipped_manual:
                print(
                    f"[Manual] Skipped {len(skipped_manual)} entries with permission='unknown' "
                    "(pass --allow-unlicensed to include them)."
                )
            entries_by_trail: list[tuple[dict[str, Any], list[dict[str, Any]]]] = []
            trail_entry_map: dict[str, list[dict[str, Any]]] = {}
            for entry in manual_entries:
                trail: dict[str, Any] | None = None
                if entry.get("trail_id"):
                    trail = by_id.get(str(entry["trail_id"]))
                elif entry.get("osm_relation") is not None:
                    trail = by_osm_rel.get(int(entry["osm_relation"]))
                if trail is None:
                    print(
                        f"  - [manual-skip] target not found: trail_id={entry.get('trail_id')} "
                        f"osm_relation={entry.get('osm_relation')}"
                    )
                    continue
                tid = trail["id"]
                if tid not in trail_entry_map:
                    trail_entry_map[tid] = []
                    entries_by_trail.append((trail, trail_entry_map[tid]))
                trail_entry_map[tid].append(entry)

            for trail, raw_trail_entries in entries_by_trail:
                try:
                    tid = trail["id"]
                    manual_enriched_ids.add(tid)
                    planned_entries = plan_manual_entries(
                        raw_trail_entries, trail.get("photo_credits")
                    )
                    for entry in planned_entries:
                        name = trail.get("name") or ""
                        source_name = str(entry.get("source_name") or "Manual")
                        author = str(entry["author"])
                        lic_label = str(entry.get("license") or entry["permission"])
                        source_url = str(entry["source_url"])
                        image_ref = str(entry["image"])

                        counters["matched"] += 1
                        if args.dry_run:
                            print(f"{tid} | {name} | {source_name} | {author} | {lic_label} | {source_url}")
                        else:
                            photo_bytes = load_image_bytes(image_ref, manifest_extra_path.parent)
                            raw_name = Path(urllib.parse.urlsplit(image_ref).path).name or "manual.jpg"
                            filename = _safe_filename(tid, raw_name)
                            _upload_and_record_credit(
                                trail,
                                filename=filename,
                                photo_bytes=photo_bytes,
                                author=author,
                                license_label=lic_label,
                                source_name=source_name,
                                source_url=source_url,
                                image=image_ref,
                            )
                except Exception as exc:  # noqa: BLE001
                    print(f"  ! [trail-failed] {trail['id']}: {exc}", file=sys.stderr)
                    if trail["id"] not in failed_ids:
                        failed_ids.append(trail["id"])

        # Pass 2: public trails still lacking real photos.
        trails_needing = [
            t
            for t in all_trails
            if t["id"] not in manual_enriched_ids
            and all(is_placeholder_photo(p) for p in (t.get("photos") or []))
        ]
        if args.limit > 0:
            trails_needing = trails_needing[: args.limit]

        print(
            f"[Scan] Found {len(trails_needing)} public trails without real photos on {args.base_url}"
        )

        query_cache: dict[tuple[str, str], list[dict[str, Any]]] = {}
        _, pass2_failed = run_all(
            trails_needing,
            lambda t: process_trail(
                t,
                opts=args,
                curated=curated,
                token=token,
                upload=_upload_and_record_credit,
                counters=counters,
                peaks=peaks,
                approved_picks=approved_picks,
                illustrative_pool=illustrative_pool,
                destination_cache=destination_cache,
                enabled_sources=enabled_sources,
                flickr_licenses=flickr_licenses,
                review_items=review_items,
                stock_review_groups=stock_review_groups,
                stats=stats,
                query_cache=query_cache,
                used_photo_keys=used_photo_keys,
            ),
            credits_missing_ids,
        )
        failed_ids.extend(i for i in pass2_failed if i not in failed_ids)
    finally:
        if credits_missing_ids:
            print(f"credits missing: {', '.join(credits_missing_ids)}")
        if failed_ids:
            print(f"failed: {', '.join(failed_ids)}")

    if args.review_html:
        write_text_atomic(
            Path(args.review_html),
            render_review_html(stock_review_groups, review_items),
        )
        print(f"[Review HTML] Wrote {args.review_html}")
    if args.review_out:
        write_review_csv(args.review_out, review_items)
        print(f"[Review CSV] Wrote {len(review_items)} rows to {args.review_out}")

    print(format_dry_run_summary(stats))
    print(
        f"[Done] Processed={len(trails_needing) + len(manual_enriched_ids)} "
        f"Matched={counters['matched']} Uploaded={uploaded_count} "
        f"SharedReuses={counters['shared_reuses']}"
    )


if __name__ == "__main__":
    main()
