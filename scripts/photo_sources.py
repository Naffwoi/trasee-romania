"""External photo source adapters and shared Mapillary client (Wave P + Wave M).

Pure parameter builders, JSON response parsers, rate limiting, secret checks,
stock place-vs-illustrative classification, and a shared Mapillary Graph API
client using Python stdlib + `_geo_io.make_ssl_context()`.
"""

from __future__ import annotations

from datetime import datetime, timezone
import json
import math
import os
import re
import ssl
import sys
import threading
import time
from typing import Any, Callable, Iterable
import urllib.error
import urllib.parse
import urllib.request

try:
    from _geo_io import fold_diacritics, haversine_m, make_ssl_context
except ImportError:
    from scripts._geo_io import fold_diacritics, haversine_m, make_ssl_context

OPENVERSE_API = "https://api.openverse.org/v1/images/"
OPENVERSE_NOTICE = "Powered by Openverse; not endorsed by Openverse."
MAX_OPENVERSE_IMAGE_PX = 2000
MAX_OPENVERSE_BYTES = 8 * 1024 * 1024

FLICKR_API = "https://api.flickr.com/services/rest/"
FLICKR_NOTICE = (
    "This product uses the Flickr API but is not endorsed or certified by SmugMug, Inc."
)

MAPILLARY_API = "https://graph.mapillary.com/images"
MAPILLARY_NOTICE = "© Mapillary contributors (CC BY-SA 4.0)"
DEFAULT_MAPILLARY_FIELDS = (
    "id,geometry,computed_geometry,captured_at,is_pano,"
    "compass_angle,quality_score,creator,thumb_2048_url,thumb_1024_url"
)

_STOCK_AI_MARKERS: tuple[str, ...] = (
    "ai",
    "ai generated",
    "ai-generated",
    "generated",
    "midjourney",
    "stable diffusion",
    "dall-e",
    "dalle",
    "pd-algorithm",
    "synthetic",
)

_FOREIGN_LOCATION_TERMS: frozenset[str] = frozenset(
    {
        "alps",
        "alpi",
        "alpen",
        "tatra",
        "tatras",
        "tatry",
        "dolomites",
        "dolomiti",
        "pyrenees",
        "andes",
        "himalayas",
        "rockies",
        "caucasus",
        "switzerland",
        "swiss",
        "austria",
        "austrian",
        "italy",
        "italian",
        "slovakia",
        "slovak",
        "poland",
        "polish",
        "netherlands",
        "holland",
        "dutch",
        "france",
        "french",
        "germany",
        "german",
        "spain",
        "spanish",
        "norway",
        "norwegian",
        "scotland",
        "scottish",
        "usa",
        "canada",
        "japan",
        "nepal",
        "bulgaria",
        "greece",
        "croatia",
        "slovenia",
        "tyrol",
        "tirol",
        "bavaria",
        "patagonia",
        "yosemite",
        "hungary",
        "hungarian",
        "budapest",
        "alfoldi",
        "kektura",
        "serbia",
        "derdap",
        "djerdap",
        "ukraine",
        "zakarpattia",
        "south africa",
        "colombia",
        "louvre",
        "paris",
        "malaysia",
        "asia",
        "new jersey",
        "congo",
        "hindi",
        "lleida",
        "gera",
        "belgium",
        "argentina",
        "china",
        "india",
        "america",
    }
)

_AMBIGUOUS_SHORT_PLACE_TOKENS: frozenset[str] = frozenset(
    {
        "simon",
        "buda",
        "buta",
        "lung",
        "mare",
        "lisa",
        "mona",
        "gera",
        "cruce",
        "rosu",
        "alb",
        "negru",
        "mic",
        "nou",
        "vechi",
        "vale",
        "varf",
        "casa",
        "pod",
        "izvor",
    }
)
_LANDMARK_OR_NATURE_HINT_RE = re.compile(
    r"\b(varf\w*|peak|summit|lac\w*|lake|cascad\w*|waterfall|chei\w*|gorge|pester\w*|cave|"
    r"caban\w*|biserica|church|manastir\w*|monastery|cetat\w*|fortress|castel\w*|castle|"
    r"munt\w*|mountain|alpine|ridge|creast\w*)\b"
)

_FALLBACK_STOPWORDS: frozenset[str] = frozenset(
    {
        "varf",
        "varful",
        "vf",
        "valea",
        "vale",
        "lacul",
        "lac",
        "cascada",
        "cheile",
        "chei",
        "cabana",
        "cab",
        "refugiu",
        "refugiul",
        "muntii",
        "muntele",
        "saua",
        "sa",
        "traseu",
        "traseul",
        "poteca",
        "drum",
        "drumul",
        "pasul",
        "pas",
        "curmatura",
        "culmea",
        "creasta",
        "munte",
        "romania",
    }
)

_FALLBACK_DISTANCE_THRESHOLDS_M: dict[str, float] = {
    "peak": 1500.0,
    "saddle": 1500.0,
    "lake": 1500.0,
    "waterfall": 1500.0,
    "valley": 1000.0,
    "gorge": 1000.0,
    "cabin": 300.0,
    "shelter": 300.0,
    "start": 300.0,
    "end": 1500.0,
}

_FALLBACK_RO_LAT_MIN = 43.4
_FALLBACK_RO_LAT_MAX = 48.5
_FALLBACK_RO_LON_MIN = 20.0
_FALLBACK_RO_LON_MAX = 30.0


def _get_photo_match() -> Any | None:
    """Import sibling `photo_match` lazily if available."""
    try:
        import photo_match  # type: ignore[import-not-found]

        return photo_match
    except ImportError:
        try:
            from scripts import photo_match  # type: ignore[import-not-found]

            return photo_match
        except ImportError:
            return None


def _whole_word_present(folded_text: str, folded_phrase: str) -> bool:
    if not folded_text or not folded_phrase:
        return False
    pattern = r"(?<![a-z0-9])" + re.escape(folded_phrase) + r"(?![a-z0-9])"
    return bool(re.search(pattern, folded_text))


def _finite_float(val: Any) -> float | None:
    if val is None or isinstance(val, bool):
        return None
    try:
        num = float(val)
    except (TypeError, ValueError):
        return None
    return num if math.isfinite(num) else None


def _finite_coords(raw_lat: Any, raw_lon: Any) -> tuple[float | None, float | None]:
    lat = _finite_float(raw_lat)
    lon = _finite_float(raw_lon)
    if lat is None or lon is None:
        return None, None
    return lat, lon


def _coerce_nonneg_int(val: Any) -> int:
    if val is None or isinstance(val, bool):
        return 0
    try:
        num = int(float(val))
    except (TypeError, ValueError):
        return 0
    return max(0, num)


def _normalize_captured_fields(
    *raw_values: Any,
) -> tuple[str, int | None]:
    pm = _get_photo_match()
    for raw in raw_values:
        if raw is None or isinstance(raw, bool):
            continue
        if pm is not None and hasattr(pm, "extract_captured_at") and hasattr(pm, "extract_captured_year"):
            iso = pm.extract_captured_at({"captured_at": raw})
            year = pm.extract_captured_year({"captured_at": raw})
            if iso or year is not None:
                return iso, year
        else:
            ts = _parse_captured_ts(raw)
            if ts is not None:
                dt = datetime.fromtimestamp(ts, tz=timezone.utc)
                return dt.strftime("%Y-%m-%dT%H:%M:%SZ"), dt.year
            text = str(raw).strip()
            if text and not text.startswith("0000"):
                m = re.search(r"\b(19\d{2}|20[0-3]\d)\b", text)
                return text, (int(m.group(1)) if m else None)
    return "", None


def _contains_ai_marker(text_or_tags: str | Iterable[str]) -> bool:
    if isinstance(text_or_tags, str):
        joined = fold_diacritics(text_or_tags, normalize_whitespace=True)
    else:
        joined = fold_diacritics(
            " ".join(str(t) for t in text_or_tags), normalize_whitespace=True
        )
    if not joined:
        return False
    return any(_whole_word_present(joined, marker) for marker in _STOCK_AI_MARKERS)


# ---------------------------------------------------------------------------
# Rate limiter, API keys, and Magnific gate
# ---------------------------------------------------------------------------


class SourceRateLimiter:
    """Thread-safe per-source minimum delay enforcer."""

    def __init__(
        self,
        delays: dict[str, float],
        *,
        clock: Callable[[], float] = time.monotonic,
        sleeper: Callable[[float], None] = time.sleep,
    ) -> None:
        self.delays: dict[str, float] = {
            str(k): max(0.0, float(v)) for k, v in delays.items()
        }
        self._clock = clock
        self._sleeper = sleeper
        self._lock = threading.Lock()
        self._last_call: dict[str, float] = {}

    def wait(self, source: str) -> None:
        delay = self.delays.get(source, 0.0)
        if delay <= 0.0:
            return
        with self._lock:
            now = self._clock()
            last = self._last_call.get(source)
            if last is not None:
                elapsed = now - last
                if elapsed < delay:
                    self._sleeper(delay - elapsed)
                    now = self._clock()
            self._last_call[source] = now


def check_source_key(
    source: str,
    env_var: str,
    secret_map: dict[str, str] | None = None,
    err_stream: Any = sys.stderr,
) -> str | None:
    """Return stripped key from secret_map/os.environ or emit a 1-line skip message."""
    raw = (
        secret_map.get(env_var)
        if secret_map is not None
        else os.environ.get(env_var)
    )
    key = str(raw or "").strip()
    if key:
        return key
    if err_stream is not None:
        err_stream.write(f"[skip] {source}: missing {env_var}\n")
    return None


def check_magnific_allowed(confirmed: bool) -> None:
    """Raise RuntimeError unless Magnific commercial licensing has been confirmed."""
    if not confirmed:
        raise RuntimeError(
            "Magnific adapter is disabled until commercial license confirmation is provided."
        )


# ---------------------------------------------------------------------------
# P-3: Openverse adapter
# ---------------------------------------------------------------------------


def openverse_params(query: str, page_size: int = 10) -> dict[str, str]:
    """Build Openverse image search query parameters."""
    clamped_page_size = max(1, min(50, int(page_size)))
    return {
        "q": str(query or "").strip(),
        "license_type": "commercial,modification",
        "page_size": str(clamped_page_size),
    }


def _format_openverse_license(
    raw_license: str | None, version: str | None = None
) -> str:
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


def parse_openverse(payload: dict[str, Any]) -> list[dict[str, Any]]:
    """Parse Openverse search JSON into normalized candidates without guessing coordinates."""
    results = payload.get("results") or []
    candidates: list[dict[str, Any]] = []
    for item in results:
        if not isinstance(item, dict):
            continue
        width = int(item.get("width") or 0)
        height = int(item.get("height") or 0)
        if width < 1000:
            continue
        filesize = int(item.get("filesize") or 0)
        if filesize > MAX_OPENVERSE_BYTES:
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

        lat, lon = _finite_coords(
            item.get("lat") if item.get("lat") is not None else item.get("latitude"),
            item.get("lon") if item.get("lon") is not None else item.get("longitude"),
        )
        raw_tags = item.get("tags") or []
        tags = [
            str(t.get("name") or "") if isinstance(t, dict) else str(t)
            for t in raw_tags
        ]
        tags = [t.strip() for t in tags if t.strip()]
        lic = _format_openverse_license(
            item.get("license"), item.get("license_version")
        )
        src = str(item.get("source") or "").strip()
        captured_at, captured_year = _normalize_captured_fields(
            item.get("captured_at"), item.get("date_taken"), item.get("created_on")
        )
        candidates.append(
            {
                "id": str(item.get("id") or "").strip(),
                "source": "openverse",
                "source_name": f"Openverse ({src})" if src else "Openverse",
                "title": str(item.get("title") or "").strip(),
                "description": str(item.get("description") or "").strip(),
                "tags": tags,
                "author": str(item.get("creator") or "").strip(),
                "author_url": str(item.get("creator_url") or "").strip(),
                "license": lic,
                "license_url": str(item.get("license_url") or "").strip(),
                "source_url": str(item.get("foreign_landing_url") or "").strip(),
                "original_url": download_url,
                "download_url": download_url,
                "thumbnail_url": thumb_url or download_url,
                "width": width,
                "height": height,
                "filesize": filesize,
                "lat": lat,
                "lon": lon,
                "captured_at": captured_at,
                "captured_year": captured_year,
                "notice": OPENVERSE_NOTICE,
                "hotlink_required": False,
            }
        )
    return candidates


# ---------------------------------------------------------------------------
# P-4S: Stock adapters (Unsplash, Pexels, Pixabay) + classification + pool
# ---------------------------------------------------------------------------


def _distinctive_phrase(name: str) -> str:
    pm = _get_photo_match()
    if pm is not None and hasattr(pm, "distinctive_place_phrase"):
        return str(pm.distinctive_place_phrase(name) or "").strip()
    tokens = re.findall(r"[A-Za-z0-9]+", fold_diacritics(name))
    # Preserve original-cased words where their folded form is not a stopword.
    raw_words = re.findall(r"[^\W_]+", str(name or ""), flags=re.UNICODE)
    kept = [
        w
        for w in raw_words
        if len(fold_diacritics(w)) >= 3 and fold_diacritics(w) not in _FALLBACK_STOPWORDS
    ]
    if kept:
        return " ".join(kept)
    return " ".join(t for t in tokens if t not in _FALLBACK_STOPWORDS)


def _distinctive_tokens(name: str) -> set[str]:
    pm = _get_photo_match()
    if pm is not None and hasattr(pm, "distinctive_tokens"):
        return set(pm.distinctive_tokens(name))
    folded = fold_diacritics(name)
    return {
        tok
        for tok in re.findall(r"[a-z0-9]+", folded)
        if len(tok) >= 3 and tok not in _FALLBACK_STOPWORDS
    }


def stock_queries(dest: dict[str, Any] | str, massif: str) -> list[str]:
    """Build ordered stock search queries from most specific tourist objective to massif fallback."""
    if isinstance(dest, dict):
        objectives = dest.get("objectives") or []
        if objectives and objectives[0].get("priority", 9) <= 2:
            raw_place = str(objectives[0].get("name") or dest.get("name") or "")
        else:
            raw_place = str(dest.get("name") or "")
    else:
        raw_place = str(dest or "")
    place = _distinctive_phrase(raw_place)
    massif_clean = re.sub(
        r"^(mun[țt]ii|muntii)\s+", "", str(massif or "").strip(), flags=re.IGNORECASE
    ).strip()

    queries: list[str] = []
    if place and massif_clean:
        queries.append(f"{place} {massif_clean}")
    if place:
        queries.append(f"{place} Romania")
    if massif_clean:
        queries.append(f"Munții {massif_clean}")
        queries.append(f"{massif_clean} Romania mountains")

    seen: set[str] = set()
    unique: list[str] = []
    for q in queries:
        norm = " ".join(q.split())
        if norm and norm not in seen:
            seen.add(norm)
            unique.append(norm)
    return unique


def _resolve_unsplash_detail_map(
    photo_json: dict[str, Any] | dict[str, dict[str, Any]] | None,
) -> dict[str, dict[str, Any]]:
    if not isinstance(photo_json, dict) or not photo_json:
        return {}
    if isinstance(photo_json.get("id"), str):
        return {photo_json["id"]: photo_json}
    return {
        str(k): v for k, v in photo_json.items() if isinstance(v, dict)
    }


def parse_unsplash(
    search_json: dict[str, Any],
    photo_json: dict[str, Any] | dict[str, dict[str, Any]] | None = None,
) -> list[dict[str, Any]]:
    """Parse Unsplash search results, merging optional GET /photos/{id} location details."""
    detail_map = _resolve_unsplash_detail_map(photo_json)
    results = search_json.get("results") or []
    candidates: list[dict[str, Any]] = []
    for item in results:
        if not isinstance(item, dict):
            continue
        pid = str(item.get("id") or "").strip()
        detail = detail_map.get(pid) if pid else None
        merged = dict(item)
        if detail:
            merged.update({k: v for k, v in detail.items() if v is not None})

        urls = merged.get("urls") or {}
        image_url = str(urls.get("regular") or "").strip()
        if not image_url:
            continue
        links = merged.get("links") or {}
        user = merged.get("user") or {}
        user_links = user.get("links") or {}
        loc = merged.get("location") or {}
        pos = loc.get("position") or {}
        lat, lon = _finite_coords(pos.get("latitude"), pos.get("longitude"))

        raw_tags = merged.get("tags") or []
        tags = [
            str(t.get("title") or "") if isinstance(t, dict) else str(t)
            for t in raw_tags
        ]
        tags = [t.strip() for t in tags if t.strip()]

        desc = str(merged.get("description") or "").strip()
        alt = str(merged.get("alt_description") or "").strip()
        author = str(user.get("name") or user.get("username") or "").strip()
        captured_at, captured_year = _normalize_captured_fields(merged.get("created_at"))

        candidates.append(
            {
                "id": pid,
                "source": "unsplash",
                "source_name": "Unsplash",
                "title": desc or alt,
                "description": desc,
                "alt": alt,
                "tags": tags,
                "location_name": str(loc.get("name") or "").strip(),
                "lat": lat,
                "lon": lon,
                "author": author,
                "author_url": str(user_links.get("html") or "").strip(),
                "source_url": str(links.get("html") or "").strip(),
                "image_url": image_url,
                "original_url": image_url,
                "thumbnail_url": str(urls.get("small") or urls.get("thumb") or image_url).strip(),
                "download_location": str(links.get("download_location") or "").strip(),
                "width": _coerce_nonneg_int(merged.get("width")),
                "height": _coerce_nonneg_int(merged.get("height")),
                "likes": _coerce_nonneg_int(merged.get("likes")),
                "captured_at": captured_at,
                "captured_year": captured_year,
                "hotlink_required": True,
                "license": "Unsplash License",
                "license_url": "https://unsplash.com/license",
                "notice": "",
            }
        )
    return candidates


def parse_pexels(payload: dict[str, Any]) -> list[dict[str, Any]]:
    """Parse Pexels search JSON into normalized candidates (no coordinates)."""
    photos = payload.get("photos") or []
    candidates: list[dict[str, Any]] = []
    for item in photos:
        if not isinstance(item, dict):
            continue
        src = item.get("src") or {}
        original_url = str(src.get("large2x") or "").strip()
        if not original_url:
            continue
        alt = str(item.get("alt") or "").strip()
        candidates.append(
            {
                "id": str(item.get("id") or "").strip(),
                "source": "pexels",
                "source_name": "Pexels",
                "title": alt,
                "alt": alt,
                "description": "",
                "tags": [],
                "lat": None,
                "lon": None,
                "author": str(item.get("photographer") or "").strip(),
                "author_url": str(item.get("photographer_url") or "").strip(),
                "source_url": str(item.get("url") or "").strip(),
                "original_url": original_url,
                "thumbnail_url": str(
                    src.get("medium") or src.get("small") or original_url
                ).strip(),
                "width": int(item.get("width") or 0),
                "height": int(item.get("height") or 0),
                "captured_at": "",
                "captured_year": None,
                "hotlink_required": False,
                "license": "Pexels License",
                "license_url": "https://www.pexels.com/license/",
                "notice": "",
            }
        )
    return candidates


def parse_pixabay(payload: dict[str, Any]) -> list[dict[str, Any]]:
    """Parse Pixabay search JSON, dropping any items tagged with AI markers."""
    hits = payload.get("hits") or []
    candidates: list[dict[str, Any]] = []
    for item in hits:
        if not isinstance(item, dict):
            continue
        tags_raw = str(item.get("tags") or "").strip()
        tags = [t.strip() for t in tags_raw.split(",") if t.strip()]
        if _contains_ai_marker(tags) or bool(item.get("is_ai") or item.get("ai_generated")):
            continue
        original_url = str(item.get("largeImageURL") or "").strip()
        if not original_url:
            continue
        user = str(item.get("user") or "").strip()
        user_id = item.get("user_id")
        author_url = (
            f"https://pixabay.com/users/{user}-{user_id}/"
            if user and user_id is not None
            else ""
        )
        candidates.append(
            {
                "id": str(item.get("id") or "").strip(),
                "source": "pixabay",
                "source_name": "Pixabay",
                "title": tags_raw,
                "description": "",
                "tags": tags,
                "lat": None,
                "lon": None,
                "author": user,
                "author_url": author_url,
                "source_url": str(item.get("pageURL") or "").strip(),
                "original_url": original_url,
                "thumbnail_url": str(
                    item.get("webformatURL") or item.get("previewURL") or original_url
                ).strip(),
                "width": int(item.get("imageWidth") or 0),
                "height": int(item.get("imageHeight") or 0),
                "likes": _coerce_nonneg_int(item.get("likes")),
                "downloads": _coerce_nonneg_int(item.get("downloads")),
                "views": _coerce_nonneg_int(item.get("views")),
                "captured_at": "",
                "captured_year": None,
                "hotlink_required": False,
                "license": "Pixabay Content License",
                "license_url": "https://pixabay.com/service/license-summary/",
                "notice": "",
            }
        )
    return candidates


def _candidate_text(candidate: dict[str, Any]) -> str:
    tags = candidate.get("tags") or []
    tags_str = " ".join(str(t) for t in tags) if isinstance(tags, (list, tuple, set)) else str(tags)
    parts = [
        str(candidate.get("title") or ""),
        str(candidate.get("description") or ""),
        str(candidate.get("alt") or ""),
        str(candidate.get("location_name") or ""),
        tags_str,
    ]
    return " ".join(p for p in parts if p).strip()


def _has_massif_context(folded_text: str, massif: str) -> bool:
    massif_clean = re.sub(
        r"^(mun[țt]ii|muntii)\s+", "", str(massif or "").strip(), flags=re.IGNORECASE
    ).strip()
    if not massif_clean:
        return False
    folded_massif = fold_diacritics(massif_clean, normalize_whitespace=True)
    if _whole_word_present(folded_text, folded_massif):
        return True
    tokens = _distinctive_tokens(massif_clean)
    return bool(tokens) and all(_whole_word_present(folded_text, tok) for tok in tokens)


def _has_distinctive_place_match(
    text: str, dest_name: str, trail_name: str = ""
) -> bool:
    pm = _get_photo_match()
    if pm is not None and hasattr(pm, "has_distinctive_name_match"):
        return bool(pm.has_distinctive_name_match(text, dest_name, trail_name))
    folded_text = fold_diacritics(text, normalize_whitespace=True)
    target_tokens = _distinctive_tokens(dest_name) | _distinctive_tokens(trail_name)
    if not target_tokens:
        return False
    return any(_whole_word_present(folded_text, tok) for tok in target_tokens)


def classify_stock_candidate(
    candidate: dict[str, Any],
    dest: dict[str, Any],
    massif: str,
    trail_name: str = "",
) -> tuple[str, str]:
    """Classify a stock photo candidate as ('place'|'illustrative'|'reject', reason)."""
    pm = _get_photo_match()
    raw_text = _candidate_text(candidate)
    folded_text = fold_diacritics(raw_text, normalize_whitespace=True)

    if pm is not None and hasattr(pm, "is_ai_candidate") and pm.is_ai_candidate(candidate):
        return "reject", "ai_generated"
    if _contains_ai_marker(raw_text):
        return "reject", "ai_generated"

    title_str = str(candidate.get("title") or "")
    if pm is not None and hasattr(pm, "has_excluded_title_token") and pm.has_excluded_title_token(title_str):
        return "reject", "excluded_title"

    if pm is not None and hasattr(pm, "is_excluded_subject") and pm.is_excluded_subject(raw_text):
        return "reject", "excluded_subject"

    if any(_whole_word_present(folded_text, term) for term in _FOREIGN_LOCATION_TERMS):
        return "reject", "foreign_location"

    lat, lon = _finite_coords(candidate.get("lat"), candidate.get("lon"))
    has_coords = lat is not None and lon is not None
    if has_coords:
        assert lat is not None and lon is not None
        lat_min = getattr(pm, "RO_LAT_MIN", _FALLBACK_RO_LAT_MIN)
        lat_max = getattr(pm, "RO_LAT_MAX", _FALLBACK_RO_LAT_MAX)
        lon_min = getattr(pm, "RO_LON_MIN", _FALLBACK_RO_LON_MIN)
        lon_max = getattr(pm, "RO_LON_MAX", _FALLBACK_RO_LON_MAX)
        if not (lat_min <= lat <= lat_max and lon_min <= lon <= lon_max):
            return "reject", "outside_romania"

        thresholds = getattr(pm, "DISTANCE_THRESHOLDS_M", _FALLBACK_DISTANCE_THRESHOLDS_M)
        kind = str(dest.get("kind") or "end")
        threshold = float(thresholds.get(kind, 1500.0))
        route_pts = dest.get("route_points") or []
        if kind in ("valley", "gorge") and route_pts and pm is not None and hasattr(pm, "distance_to_route_m"):
            dist_m = float(pm.distance_to_route_m(lat, lon, route_pts))
        else:
            dest_lat = _finite_float(dest.get("lat"))
            dest_lon = _finite_float(dest.get("lon"))
            if dest_lat is not None and dest_lon is not None:
                dist_m = haversine_m(lat, lon, dest_lat, dest_lon)
            else:
                dist_m = math.inf
        if dist_m <= threshold:
            return "place", "within_distance"
        if dist_m > 30_000.0:
            return "reject", "too_far"

    dest_name = str(dest.get("name") or "")
    folded_trail_ctx = fold_diacritics(f"{dest_name} {trail_name}", normalize_whitespace=True)

    # Reject Transfăgărășan highway/car shots and off-target road templates
    if _whole_word_present(folded_text, "transfagarasan"):
        if (
            any(
                _whole_word_present(folded_text, road_tok)
                for road_tok in ("road", "asphalt", "car", "cars", "camper", "traffic", "highway", "drive")
            )
            or not any(
                _whole_word_present(folded_trail_ctx, ok_tok)
                for ok_tok in ("transfagarasan", "balea", "capra")
            )
        ):
            return "reject", "excluded_subject"

    if pm is not None:
        palace_trail_re = getattr(pm, "_PALACE_TRAIL_RE", None)
        palace_cand_re = getattr(pm, "_PALACE_CANDIDATE_RE", None)
        if (
            palace_trail_re is not None
            and palace_cand_re is not None
            and not palace_trail_re.search(folded_trail_ctx)
            and palace_cand_re.search(folded_text)
        ):
            return "reject", "wrong_landmark"

        folded_massif_str = fold_diacritics(str(massif or ""), normalize_whitespace=True)
        if "pietrele doamnei" in folded_text:
            if "pietrele doamnei" not in folded_trail_ctx and "rarau" not in f"{folded_trail_ctx} {folded_massif_str}":
                return "reject", "wrong_landmark"
        settlement_re = getattr(pm, "_SETTLEMENT_CONFLICT_RE", None)
        if settlement_re is not None:
            s_hit = settlement_re.search(folded_text)
            if s_hit and s_hit.group(1) not in f"{folded_trail_ctx} {folded_massif_str}":
                return "reject", "wrong_landmark"
        if re.search(r"\bsarmi[sz]egetusa\b", folded_text) and "regia" in folded_text:
            full_ctx = f"{folded_trail_ctx} {folded_massif_str}"
            if "regia" not in full_ctx and "sureanu" not in full_ctx:
                return "reject", "wrong_landmark"
        if re.search(r"\bdetunat\w*\b", folded_text):
            full_ctx = f"{folded_trail_ctx} {folded_massif_str}"
            if not any(tok in full_ctx for tok in ("detunat", "metaliferi", "apuseni", "bucium", "rosia montana")):
                return "reject", "wrong_landmark"

        effective_massif = str(massif or "").strip()
        if not effective_massif and hasattr(pm, "_infer_massif_from_coords"):
            effective_massif = pm._infer_massif_from_coords(dest.get("lat"), dest.get("lon"))
        if effective_massif and hasattr(pm, "is_wrong_massif"):
            if pm.is_wrong_massif(
                title_str,
                raw_text,
                effective_massif,
                dest_name,
                trail_name,
                has_coords=has_coords,
            ):
                return "reject", "wrong_massif"
        if not has_coords and hasattr(pm, "_detect_massif_groups"):
            cand_groups = pm._detect_massif_groups(raw_text)
            trail_ctx_groups = pm._detect_massif_groups(f"{effective_massif} {dest_name} {trail_name}")
            if cand_groups and not (cand_groups & trail_ctx_groups):
                return "reject", "wrong_massif"

    has_massif = _has_massif_context(folded_text, massif)
    has_romania = _whole_word_present(folded_text, "romania")
    has_context = has_massif or has_romania

    if not has_coords and has_context and _has_distinctive_place_match(raw_text, dest_name, trail_name):
        text_tokens = set(re.findall(r"[a-z0-9]+", folded_text))
        target_tokens = _distinctive_tokens(dest_name) | _distinctive_tokens(trail_name)
        matched_tokens = text_tokens & target_tokens
        if matched_tokens and all(tok in _AMBIGUOUS_SHORT_PLACE_TOKENS for tok in matched_tokens):
            if not (has_massif and _LANDMARK_OR_NATURE_HINT_RE.search(folded_text)):
                if has_massif:
                    return "illustrative", "ambiguous_token_massif"
                return "illustrative", "ambiguous_token_romania"
        return "place", "name_and_context_match"

    if has_massif:
        return "illustrative", "massif_match"
    if has_romania:
        return "illustrative", "romania_match"
    return "reject", "missing_context"


class IllustrativePool:
    """Bounded per-massif pool that rotates up to `max_per_massif` illustrative photos."""

    def __init__(self, max_per_massif: int = 6) -> None:
        self.max_per_massif = max(1, int(max_per_massif))
        self._pools: dict[str, list[dict[str, Any]]] = {}
        self._seen: dict[str, set[str]] = {}
        self._cursors: dict[str, int] = {}

    @staticmethod
    def _massif_key(massif: str) -> str:
        cleaned = re.sub(
            r"^(mun[țt]ii|muntii)\s+", "", str(massif or "").strip(), flags=re.IGNORECASE
        )
        return fold_diacritics(cleaned, normalize_whitespace=True)

    @staticmethod
    def _item_key(candidate: dict[str, Any]) -> str:
        return "|".join(
            [
                str(candidate.get("source") or ""),
                str(candidate.get("id") or ""),
                str(candidate.get("original_url") or candidate.get("image_url") or ""),
            ]
        )

    def add(self, massif: str, candidate: dict[str, Any]) -> bool:
        mkey = self._massif_key(massif)
        if not mkey:
            return False
        bucket = self._pools.setdefault(mkey, [])
        seen = self._seen.setdefault(mkey, set())
        ikey = self._item_key(candidate)
        if len(bucket) >= self.max_per_massif or ikey in seen:
            return False
        seen.add(ikey)
        bucket.append(candidate)
        return True

    def next_for(self, massif: str) -> dict[str, Any] | None:
        mkey = self._massif_key(massif)
        bucket = self._pools.get(mkey) or []
        if not bucket:
            return None
        idx = self._cursors.get(mkey, 0) % len(bucket)
        self._cursors[mkey] = idx + 1
        return bucket[idx]


# ---------------------------------------------------------------------------
# P-4: Flickr adapter
# ---------------------------------------------------------------------------


def flickr_search_params(
    lat: float | None = None,
    lon: float | None = None,
    radius_km: float = 1.5,
    *,
    api_key: str = "",
    min_taken_date: str = "2005-01-01",
    accuracy: int = 12,
    license_ids: list[str] | None = None,
    per_page: int = 50,
    sort: str = "interestingness-desc",
    text: str = "",
    bbox: str = "",
) -> dict[str, str]:
    """Build parameters for `flickr.photos.search`."""
    params: dict[str, str] = {
        "method": "flickr.photos.search",
        "format": "json",
        "nojsoncallback": "1",
        "has_geo": "1",
        "min_taken_date": (min_taken_date or "2005-01-01").strip() or "2005-01-01",
        "extras": "geo,license,owner_name,url_l,url_o,date_taken,date_upload,views,count_faves,tags",
        "content_type": "1",
        "safe_search": "1",
        "sort": (sort or "interestingness-desc").strip(),
        "per_page": str(max(1, min(50, int(per_page)))),
    }
    if lat is not None and lon is not None:
        params["lat"] = f"{lat:.6f}"
        params["lon"] = f"{lon:.6f}"
        params["radius"] = f"{float(radius_km):g}"
        params["radius_units"] = "km"
        params["accuracy"] = str(max(12, int(accuracy)))
    if bbox.strip():
        params["bbox"] = bbox.strip()
    if text.strip():
        params["text"] = text.strip()
    if api_key:
        params["api_key"] = api_key
    if license_ids:
        params["license"] = ",".join(str(lid) for lid in license_ids)
    return params


def parse_flickr_licenses(payload: dict[str, Any]) -> dict[str, dict[str, str]]:
    """Parse `flickr.photos.licenses.getInfo` into `{id: {"name": ..., "url": ...}}`."""
    licenses_node = payload.get("licenses") or {}
    items = licenses_node.get("license") or []
    out: dict[str, dict[str, str]] = {}
    for item in items:
        if not isinstance(item, dict):
            continue
        lid = str(item.get("id") or "").strip()
        if not lid:
            continue
        out[lid] = {
            "name": str(item.get("name") or "").strip(),
            "url": str(item.get("url") or "").strip(),
        }
    return out


def _normalize_flickr_license(name: str, url: str) -> str:
    lower_name = name.strip().lower()
    lower_url = url.strip().lower()
    # Reject markers stay explicit so is_allowed_license rejects them reliably.
    if (
        "noncommercial" in lower_name
        or "noderiv" in lower_name
        or "/by-nc" in lower_url
        or "/by-nd" in lower_url
    ):
        return name.strip()
    if "publicdomain/zero/" in lower_url or "cc0" in lower_name:
        m = re.search(r"/zero/([0-9.]+)/", lower_url)
        return f"CC0 {m.group(1)}" if m else "CC0"
    if "publicdomain/mark/" in lower_url or "public domain" in lower_name:
        return "Public Domain"
    if "/licenses/by-sa/" in lower_url:
        m = re.search(r"/by-sa/([0-9.]+)/", lower_url)
        return f"CC BY-SA {m.group(1)}" if m else "CC BY-SA"
    if "/licenses/by/" in lower_url:
        m = re.search(r"/by/([0-9.]+)/", lower_url)
        return f"CC BY {m.group(1)}" if m else "CC BY"
    return name.strip()


def allowed_flickr_license_ids(license_map: dict[str, dict[str, str]]) -> list[str]:
    """Resolve allowed Flickr license IDs at runtime via `photo_match.is_allowed_license`."""
    pm = _get_photo_match()
    allowed: list[str] = []
    for lid, info in license_map.items():
        canonical = _normalize_flickr_license(
            str(info.get("name") or ""), str(info.get("url") or "")
        )
        if pm is not None and hasattr(pm, "is_allowed_license"):
            ok = bool(pm.is_allowed_license(canonical))
        else:
            lower = canonical.lower()
            has_nc_nd = bool(re.search(r"(?<![a-z])(nc|nd)(?![a-z])", lower))
            ok = not has_nc_nd and any(
                m in lower for m in ("cc0", "public domain", "cc by-sa", "cc by")
            )
        if ok:
            allowed.append(str(lid))
    return allowed


def parse_flickr(
    payload: dict[str, Any],
    license_map: dict[str, dict[str, str]],
) -> list[dict[str, Any]]:
    """Parse `flickr.photos.search` JSON into normalized candidates."""
    photos = (payload.get("photos") or {}).get("photo") or []
    candidates: list[dict[str, Any]] = []
    for item in photos:
        if not isinstance(item, dict):
            continue
        original_url = str(item.get("url_l") or item.get("url_o") or "").strip()
        if not original_url:
            continue
        lat, lon = _finite_coords(item.get("latitude"), item.get("longitude"))
        if lat == 0.0 and lon == 0.0:
            lat, lon = None, None

        lid = str(item.get("license") or "").strip()
        lic_info = license_map.get(lid) or {}
        lic_name = _normalize_flickr_license(
            str(lic_info.get("name") or ""), str(lic_info.get("url") or "")
        )
        lic_url = str(lic_info.get("url") or "").strip()
        owner = str(item.get("owner") or "").strip()
        pid = str(item.get("id") or "").strip()
        tags_raw = str(item.get("tags") or "").strip()
        date_taken = str(item.get("datetaken") or "").strip()
        if date_taken.startswith("0000"):
            date_taken = ""
        date_upload = str(item.get("dateupload") or "").strip()
        captured_at, captured_year = _normalize_captured_fields(date_taken, date_upload)
        views = _coerce_nonneg_int(item.get("views"))
        count_faves = _coerce_nonneg_int(item.get("count_faves"))
        use_l = bool(item.get("url_l"))
        width = _coerce_nonneg_int(item.get("width_l") if use_l else item.get("width_o"))
        height = _coerce_nonneg_int(item.get("height_l") if use_l else item.get("height_o"))

        candidates.append(
            {
                "id": pid,
                "source": "flickr",
                "source_name": "Flickr",
                "title": str(item.get("title") or "").strip(),
                "description": "",
                "tags": tags_raw.split() if tags_raw else [],
                "lat": lat,
                "lon": lon,
                "author": str(item.get("ownername") or "").strip(),
                "author_url": f"https://www.flickr.com/people/{owner}/" if owner else "",
                "source_url": (
                    f"https://www.flickr.com/photos/{owner}/{pid}/"
                    if owner and pid
                    else ""
                ),
                "original_url": original_url,
                "license": lic_name,
                "license_url": lic_url,
                "date_taken": date_taken,
                "date_upload": date_upload,
                "captured_at": captured_at,
                "captured_year": captured_year,
                "views": views,
                "count_faves": count_faves,
                "likes": count_faves,
                "width": width,
                "height": height,
                "notice": FLICKR_NOTICE,
                "hotlink_required": False,
            }
        )
    return candidates


# ---------------------------------------------------------------------------
# P-5 + MPL-1: Shared Mapillary client, parsers, and picker
# ---------------------------------------------------------------------------


class MapillaryRateLimitError(RuntimeError):
    """Raised immediately on HTTP 429 from Mapillary Graph API."""


def mapillary_bbox(lat: float, lon: float, half_deg: float = 0.0005) -> str:
    """Return Mapillary bbox string in strict `minLon,minLat,maxLon,maxLat` order."""
    return (
        f"{lon - half_deg:.6f},{lat - half_deg:.6f},"
        f"{lon + half_deg:.6f},{lat + half_deg:.6f}"
    )


def mapillary_params(
    lat: float,
    lon: float,
    radius_m: float = 50.0,
    fields: str = DEFAULT_MAPILLARY_FIELDS,
    limit: int = 20,
) -> dict[str, str]:
    """Build Mapillary Graph API query parameters clamped to <= 50 m radius."""
    clamped_m = min(50.0, max(1.0, float(radius_m)))
    lat_half = clamped_m / 111_320.0
    cos_lat = max(0.1, math.cos(math.radians(lat)))
    lon_half = clamped_m / (111_320.0 * cos_lat)
    bbox = (
        f"{lon - lon_half:.6f},{lat - lat_half:.6f},"
        f"{lon + lon_half:.6f},{lat + lat_half:.6f}"
    )
    return {
        "bbox": bbox,
        "fields": fields,
        "limit": str(max(1, int(limit))),
    }


def _extract_mapillary_coords(item: dict[str, Any]) -> tuple[float | None, float | None]:
    geom = item.get("computed_geometry") or item.get("geometry") or {}
    coords = geom.get("coordinates") if isinstance(geom, dict) else None
    if not isinstance(coords, (list, tuple)) or len(coords) < 2:
        return None, None
    # GeoJSON Point coordinates are [lon, lat]
    lon = _finite_float(coords[0])
    lat = _finite_float(coords[1])
    if lat is None or lon is None:
        return None, None
    return lat, lon


def parse_mapillary(payload: dict[str, Any]) -> list[dict[str, Any]]:
    """Parse Mapillary Graph API `data` list into normalized candidates."""
    rows = payload.get("data") or []
    candidates: list[dict[str, Any]] = []
    for item in rows:
        if not isinstance(item, dict):
            continue
        image_id = str(item.get("id") or "").strip()
        if not image_id:
            continue
        lat, lon = _extract_mapillary_coords(item)
        creator = item.get("creator") or {}
        username = (
            str(creator.get("username") or "").strip()
            if isinstance(creator, dict)
            else ""
        )
        license_str = str(item.get("license") or "").strip() or "CC BY-SA 4.0"
        original_url = str(
            item.get("thumb_2048_url") or item.get("thumb_1024_url") or ""
        ).strip()
        quality_raw = _finite_float(item.get("quality_score"))
        compass_raw = _finite_float(item.get("compass_angle"))
        _, captured_year = _normalize_captured_fields(item.get("captured_at"))
        candidates.append(
            {
                "id": image_id,
                "image_id": image_id,
                "source": "mapillary",
                "source_name": "Mapillary",
                "title": f"Mapillary {image_id}",
                "lat": lat,
                "lon": lon,
                "author": username,
                "creator_username": username,
                "license": license_str,
                "license_url": "https://creativecommons.org/licenses/by-sa/4.0/",
                "source_url": f"https://www.mapillary.com/app/?pKey={image_id}",
                "original_url": original_url,
                "captured_at": item.get("captured_at"),
                "captured_year": captured_year,
                "is_pano": bool(item.get("is_pano")),
                "compass_angle": compass_raw,
                "quality_score": quality_raw,
                "notice": MAPILLARY_NOTICE,
                "hotlink_required": False,
            }
        )
    return candidates


def _parse_captured_ts(raw: Any) -> float | None:
    if raw is None or isinstance(raw, bool):
        return None
    if isinstance(raw, (int, float)):
        val = float(raw)
        if not math.isfinite(val) or val <= 0:
            return None
        # Mapillary returns epoch milliseconds (~1.7e12)
        return val / 1000.0 if val > 1e11 else val
    text = str(raw).strip()
    if not text:
        return None
    if text.isdigit():
        return _parse_captured_ts(int(text))
    try:
        dt = datetime.fromisoformat(text.replace("Z", "+00:00"))
        if dt.tzinfo is None:
            dt = dt.replace(tzinfo=timezone.utc)
        return dt.timestamp()
    except ValueError:
        return None


def pick_best_mapillary_image(
    candidates: Iterable[dict[str, Any]],
    target_lat: float,
    target_lon: float,
    *,
    max_dist_m: float = 50.0,
    max_age_years: float = 6.0,
    now_utc: datetime | None = None,
) -> dict[str, Any] | None:
    """Pick the best Mapillary image within `max_dist_m` and `max_age_years`.

    Ranking: panoramas first -> highest `quality_score` -> newest `captured_at` -> closest.
    """
    now_dt = now_utc or datetime.now(timezone.utc)
    if now_dt.tzinfo is None:
        now_dt = now_dt.replace(tzinfo=timezone.utc)
    now_ts = now_dt.timestamp()
    max_age_sec = float(max_age_years) * 365.25 * 86400.0

    best_item: dict[str, Any] | None = None
    best_key: tuple[int, float, float, float] | None = None

    for item in candidates:
        lat = _finite_float(item.get("lat"))
        lon = _finite_float(item.get("lon"))
        if lat is None or lon is None:
            lat, lon = _extract_mapillary_coords(item)
        if lat is None or lon is None:
            continue
        dist_m = haversine_m(target_lat, target_lon, lat, lon)
        if dist_m > max_dist_m:
            continue
        captured_ts = _parse_captured_ts(item.get("captured_at"))
        if captured_ts is None or (now_ts - captured_ts) > max_age_sec:
            continue

        quality = _finite_float(item.get("quality_score"))
        key = (
            1 if item.get("is_pano") else 0,
            quality if quality is not None else -1.0,
            captured_ts,
            -dist_m,
        )
        if best_key is None or key > best_key:
            best_key = key
            best_item = item

    return best_item


class MapillaryClient:
    """Shared Mapillary Graph API client with OAuth header, SSL context, and retry/429 handling."""

    def __init__(
        self,
        token: str,
        *,
        rate_limiter: SourceRateLimiter | None = None,
        http_get: Callable[[str, dict[str, str]], Any] | None = None,
        ssl_context: ssl.SSLContext | None = None,
        timeout: int = 20,
        max_retries: int = 3,
        backoff_base: float = 0.5,
        sleeper: Callable[[float], None] = time.sleep,
    ) -> None:
        self.token = str(token or "").strip()
        self.rate_limiter = rate_limiter
        self._http_get = http_get
        self._ssl_context = ssl_context or make_ssl_context()
        self.timeout = timeout
        self.max_retries = max(0, int(max_retries))
        self.backoff_base = max(0.0, float(backoff_base))
        self._sleeper = sleeper

    def _default_http_get(self, url: str, headers: dict[str, str]) -> dict[str, Any]:
        req = urllib.request.Request(url, headers=headers, method="GET")
        with urllib.request.urlopen(
            req, timeout=self.timeout, context=self._ssl_context
        ) as resp:
            raw = resp.read().decode("utf-8")
            return json.loads(raw) if raw else {}

    def _get_json(self, url: str) -> dict[str, Any]:
        headers = {
            "Authorization": f"OAuth {self.token}",
            "Accept": "application/json",
        }
        getter = self._http_get or self._default_http_get

        for attempt in range(self.max_retries + 1):
            if self.rate_limiter is not None:
                self.rate_limiter.wait("mapillary")
            try:
                res = getter(url, headers)
                if isinstance(res, dict):
                    return res
                if isinstance(res, bytes):
                    return json.loads(res.decode("utf-8"))
                if isinstance(res, str):
                    return json.loads(res)
                raise TypeError(f"Unexpected response type from http_get: {type(res).__name__}")
            except urllib.error.HTTPError as exc:
                if exc.code == 429:
                    raise MapillaryRateLimitError("Mapillary rate limit (HTTP 429)") from exc
                if 500 <= exc.code < 600 and attempt < self.max_retries:
                    self._sleeper(self.backoff_base * (2**attempt))
                    continue
                raise
            except (urllib.error.URLError, TimeoutError, OSError):
                if attempt < self.max_retries:
                    self._sleeper(self.backoff_base * (2**attempt))
                    continue
                raise
        raise RuntimeError("Mapillary request exhausted retries unexpectedly")

    def fetch_images_in_bbox(
        self,
        bbox_str: str,
        fields: str = DEFAULT_MAPILLARY_FIELDS,
        limit: int = 20,
    ) -> list[dict[str, Any]]:
        """Query Mapillary images inside a `minLon,minLat,maxLon,maxLat` bbox."""
        qs = urllib.parse.urlencode(
            {
                "bbox": bbox_str,
                "fields": fields,
                "limit": str(max(1, int(limit))),
            }
        )
        payload = self._get_json(f"{MAPILLARY_API}?{qs}")
        return parse_mapillary(payload)

    def fetch_nearby(
        self,
        lat: float,
        lon: float,
        half_deg: float = 0.0005,
        fields: str = DEFAULT_MAPILLARY_FIELDS,
        limit: int = 20,
    ) -> list[dict[str, Any]]:
        """Query Mapillary images in a ±`half_deg` box around `(lat, lon)`."""
        bbox = mapillary_bbox(lat, lon, half_deg=half_deg)
        return self.fetch_images_in_bbox(bbox, fields=fields, limit=limit)
