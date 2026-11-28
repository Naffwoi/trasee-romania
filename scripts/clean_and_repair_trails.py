#!/usr/bin/env python3
"""Clean and repair the Hiiko trail catalog (dry-run by default, --apply to PATCH PocketBase).

Actions:
1. Unpublish (public=false) OSM-imported trails that are:
   - outside Romania (Serbia, Hungary, Ukraine, Bulgaria)
   - Via Mariae / Mária-út / Camino pilgrimage segments
   - MTB / Biking category trails (unless --keep-mtb) or non-hiking junk (spas, forest roads)
   - exact duplicates or generic-named duplicates of named trails
   - truncated multi-landmark stubs or unstitchable broken OSM relations
2. Repair broken/teleporting geometries by re-fetching & re-stitching OSM relations with
   DemTileCache SRTM elevations and generating fresh GPX files.
3. Repair missing/flat DEM elevations (gain=0 & loss=0) and backwards "Valley -> Peak"
   monotone-downhill trails.
4. Replace generic marking/code names ('Blue stripe', 'P+', 'hike', 'T1', ...) with real
   Romanian place/peak/settlement + marking names.
5. Replace generic 'România' or polluted road/junction `location` values with the true
   Romanian massif/region inferred from coordinates.
"""

from __future__ import annotations

import argparse
from collections import defaultdict
import csv
from dataclasses import dataclass
from datetime import datetime, timezone
import html
import json
import math
from pathlib import Path
import re
import sys
import time
from typing import Any, Callable, Iterable
import urllib.error
import urllib.parse
import urllib.request

SCRIPTS_DIR = Path(__file__).resolve().parent
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

from _geo_io import fold_diacritics, haversine_m, make_ssl_context, pb_auth_with_password, pb_json_request, write_text_atomic  # noqa: E402
from dem_elevation import DemTileCache, enrich_segments_with_elevation  # noqa: E402
from extract_romania_osm_trails import (  # noqa: E402
    IGNORED_MEMBER_ROLES,
    MAX_DAY_HIKE_SECONDS,
    MAX_SEGMENT_GAP_METERS,
    MIN_DISTANCE_METERS,
    SAC_DIFFICULTY_MAP,
    _orient_route_with_status,
    add_gazetteer_place,
    build_gpx_xml,
    downsample_segment,
    keep_main_chain,
    parse_osmc_marking,
    segment_distance,
    stitch_ways,
)
from import_trails_pocketbase import ensure_curator_account, multipart_save_trail  # noqa: E402
from photo_match import PeakIndex, decode_trail_polyline, load_peaks  # noqa: E402
from romania_geo import (  # noqa: E402
    infer_romania_massif,
    is_foreign_trail,
    is_generic_trail_name,
    is_non_hiking_junk,
    is_pilgrimage_trail,
    is_polluted_location,
    normalize_trail_name,
)

OVERPASS_ENDPOINTS: tuple[str, ...] = (
    "https://overpass.openstreetmap.fr/api/interpreter",
    "https://overpass-api.de/api/interpreter",
    "https://overpass.kumi.systems/api/interpreter",
)
OSM_RELATION_RE = re.compile(r"osm:relation:(\d+)")
GENUINE_SHORT_POI_RE = re.compile(
    r"\b(cascad\w*|pester\w*|belvedere|grot\w*|izbuc\w*|cetat\w*|ruin\w*|troita|"
    r"mohos|educational|tematic|sf\.?\s*\w+|ur[sș]ilor|ialomitei|zapodie|scaunul|"
    r"biserica|manastir\w*|schit\w*|lacul\s+\w+\s*[-–]\s*lacul)\b",
    re.I,
)
ASCENT_TARGET_RE = re.compile(r"\b(vf\.?|varful|muntele|culmea|creasta|saua|cabana|refugiul|piatra)\b", re.I)
VALLEY_START_RE = re.compile(
    r"\b(sat\w*|comun\w*|oras\w*|valea|paraul|r[aâ]ul|gara|halta|dn\d+|dj\d+|dc\d+|complex|statiunea|baile|cheile|cascada)\b",
    re.I,
)
_SSL_CONTEXT = make_ssl_context()


@dataclass
class PolylineMetrics:
    points_latlon: list[tuple[float, float]]
    poly_len_m: float
    max_segment_m: float
    excess_m: float
    ratio: float


def analyze_polyline(polyline_str: str | None, declared_distance_m: float) -> PolylineMetrics:
    """Decode trail encoded polyline and measure segment jumps and length excess."""
    pts = decode_trail_polyline(polyline_str or "")
    if len(pts) < 2:
        return PolylineMetrics(pts, 0.0, 0.0, 0.0, 1.0)
    segs = [haversine_m(pts[i][0], pts[i][1], pts[i + 1][0], pts[i + 1][1]) for i in range(len(pts) - 1)]
    poly_len = sum(segs)
    mx = max(segs)
    decl = max(0.0, float(declared_distance_m or 0.0))
    excess = poly_len - decl
    ratio = (poly_len / decl) if decl > 1.0 else 1.0
    return PolylineMetrics(pts, poly_len, mx, excess, ratio)


def extract_osm_rel_id(description: str | None) -> int | None:
    m = OSM_RELATION_RE.search(description or "")
    return int(m.group(1)) if m else None


def fetch_public_trails_full(base_url: str) -> list[dict[str, Any]]:
    """Fetch all public trails with full fields from API /api/v1/trail or PocketBase."""
    trails: list[dict[str, Any]] = []
    page = 1
    parsed = urllib.parse.urlsplit(base_url)
    is_local_pb = parsed.hostname in ("127.0.0.1", "localhost") or ":8090" in base_url
    endpoint = "/api/collections/trails/records" if is_local_pb else "/api/v1/trail"
    while True:
        url = f"{base_url.rstrip('/')}{endpoint}?perPage=100&page={page}&filter={urllib.parse.quote('public=true')}"
        req = urllib.request.Request(url, headers={"Accept": "application/json", "User-Agent": "hiiko-repair/1.0"})
        with urllib.request.urlopen(req, timeout=30, context=_SSL_CONTEXT) as resp:
            res = json.loads(resp.read().decode("utf-8", errors="replace"))
        items = res.get("items") or []
        trails.extend(items)
        if page >= int(res.get("totalPages") or 1):
            break
        page += 1
    return trails


def parse_overpass_relations(payload: dict[str, Any]) -> dict[int, dict[str, Any]]:
    """Parse Overpass `out body;>;out skel qt;` JSON into rel_id -> {id, tags, way_ids, ways}."""
    nodes: dict[int, tuple[float, float]] = {}
    raw_ways: dict[int, list[int]] = {}
    rels: list[dict[str, Any]] = []
    for el in payload.get("elements") or []:
        etype = el.get("type")
        if etype == "node" and "lat" in el and "lon" in el:
            nodes[int(el["id"])] = (float(el["lon"]), float(el["lat"]))
        elif etype == "way":
            raw_ways[int(el["id"])] = [int(nid) for nid in (el.get("nodes") or [])]
        elif etype == "relation":
            rels.append(el)

    ways_coords: dict[int, list[tuple[float, float]]] = {}
    for wid, nids in raw_ways.items():
        pts = [nodes[nid] for nid in nids if nid in nodes]
        if len(pts) >= 2:
            ways_coords[wid] = pts

    out: dict[int, dict[str, Any]] = {}
    for rel in rels:
        rid = int(rel["id"])
        way_ids: list[int] = []
        for m in rel.get("members") or []:
            if m.get("type") == "way" and m.get("role", "") not in IGNORED_MEMBER_ROLES:
                way_ids.append(int(m["ref"]))
        out[rid] = {
            "id": rid,
            "tags": {str(k): str(v) for k, v in (rel.get("tags") or {}).items()},
            "way_ids": way_ids,
            "ways": {wid: ways_coords[wid] for wid in way_ids if wid in ways_coords},
        }
    return out


def _default_overpass_post(query: str) -> dict[str, Any]:
    encoded = urllib.parse.urlencode({"data": query}).encode("utf-8")
    last_err: Exception | None = None
    for ep in OVERPASS_ENDPOINTS:
        for attempt in range(2):
            try:
                req = urllib.request.Request(
                    ep,
                    data=encoded,
                    headers={"User-Agent": "hiiko-repair/1.0"},
                    method="POST",
                )
                with urllib.request.urlopen(req, timeout=45, context=_SSL_CONTEXT) as resp:
                    return json.loads(resp.read().decode("utf-8", errors="replace"))
            except Exception as exc:  # noqa: BLE001
                last_err = exc
                time.sleep(1.5 * (attempt + 1))
    raise RuntimeError(f"All Overpass endpoints failed: {last_err}")


def fetch_overpass_relations(
    rel_ids: Iterable[int],
    cache_dir: Path,
    *,
    post_fn: Callable[[str], dict[str, Any]] | None = None,
    batch_size: int = 20,
) -> dict[int, dict[str, Any]]:
    """Fetch full Overpass relation structures in batches, caching each rel_id on disk."""
    cache_dir.mkdir(parents=True, exist_ok=True)
    result: dict[int, dict[str, Any]] = {}
    missing: list[int] = []
    for rid in sorted(set(int(x) for x in rel_ids if x)):
        cpath = cache_dir / f"osm_rel_{rid}.json"
        if cpath.exists():
            raw = json.loads(cpath.read_text(encoding="utf-8"))
            raw["ways"] = {int(k): [tuple(p) for p in v] for k, v in (raw.get("ways") or {}).items()}
            result[rid] = raw
        else:
            missing.append(rid)

    if not missing:
        return result

    caller = post_fn or _default_overpass_post
    for idx in range(0, len(missing), batch_size):
        chunk = missing[idx : idx + batch_size]
        id_list = ",".join(str(x) for x in chunk)
        query = f"[out:json][timeout:45];relation(id:{id_list});out body;>;out skel qt;"
        print(f"[Overpass] Fetching relations batch {idx // batch_size + 1} ({len(chunk)} rels)...")
        try:
            payload = caller(query)
            parsed = parse_overpass_relations(payload)
        except Exception as exc:  # noqa: BLE001
            print(f"  ! [overpass-batch-warn] {exc}", file=sys.stderr)
            parsed = {}
        for rid in chunk:
            rec = parsed.get(rid) or {"id": rid, "tags": {}, "way_ids": [], "ways": {}}
            cpath = cache_dir / f"osm_rel_{rid}.json"
            write_text_atomic(cpath, json.dumps(rec, ensure_ascii=False))
            result[rid] = rec
        if idx + batch_size < len(missing):
            time.sleep(0.8)
    return result


def reverse_geocode_nominatim(
    lat: float,
    lon: float,
    cache_dir: Path,
    *,
    get_json_fn: Callable[[str], dict[str, Any]] | None = None,
) -> str:
    """Resolve nearest Romanian settlement/peak/locality via cached Nominatim lookup."""
    cache_dir.mkdir(parents=True, exist_ok=True)
    key = f"nom_{lat:.4f}_{lon:.4f}.json"
    cpath = cache_dir / key
    if cpath.exists():
        data = json.loads(cpath.read_text(encoding="utf-8"))
    else:
        url = (
            "https://nominatim.openstreetmap.org/reverse?format=jsonv2"
            f"&lat={lat:.5f}&lon={lon:.5f}&zoom=14&accept-language=ro"
        )
        try:
            if get_json_fn is not None:
                data = get_json_fn(url)
            else:
                time.sleep(1.05)
                req = urllib.request.Request(
                    url,
                    headers={"User-Agent": "hiiko-repair/1.0 (https://trasee.skillfy.ro)"},
                )
                with urllib.request.urlopen(req, timeout=20, context=_SSL_CONTEXT) as resp:
                    data = json.loads(resp.read().decode("utf-8", errors="replace"))
        except Exception:  # noqa: BLE001
            data = {}
        write_text_atomic(cpath, json.dumps(data, ensure_ascii=False))

    addr = data.get("address") or {}
    for field in ("tourism", "natural", "peak", "hamlet", "village", "town", "city_district", "city", "municipality", "county"):
        val = str(addr.get(field) or "").strip()
        if val and val.lower() not in ("românia", "romania"):
            return val
    name = str(data.get("name") or "").strip()
    if name and name.lower() not in ("românia", "romania"):
        return name
    return ""


def _build_peaks_gazetteer(peaks: PeakIndex) -> dict[str, list[tuple[float, float]]]:
    gaz: dict[str, list[tuple[float, float]]] = {}
    for pk in peaks._entries:
        add_gazetteer_place(gaz, pk.name, pk.lon, pk.lat)
    return gaz


def _extract_marking_from_trail(trail: dict[str, Any], osm_tags: dict[str, str] | None = None) -> str | None:
    if osm_tags and osm_tags.get("osmc:symbol"):
        m_osm = parse_osmc_marking(osm_tags.get("osmc:symbol"))
        if m_osm:
            return m_osm
    desc = str(trail.get("description") or "")
    m = re.search(r"Marcaj turistic:</strong>\s*([^<]+)", desc)
    return m.group(1).strip() if m else None


def resolve_endpoint_label(
    lat: float,
    lon: float,
    peaks: PeakIndex,
    cache_dir: Path,
    *,
    reverse_fn: Callable[[float, float], str] | None = None,
) -> str:
    """Resolve a human-readable Romanian place label for a trail endpoint."""
    best_peak_name = ""
    best_dist = 1500.0
    for pk in peaks.query_cells(lat, lon, radius_m=1500.0):
        d = haversine_m(lat, lon, pk.lat, pk.lon)
        if d < best_dist:
            best_dist = d
            kind = pk.kind or "peak"
            raw_nm = str(pk.name).strip()
            if kind == "peak" and not re.match(r"^(vf|varf|vârf|piatra|munte|colt)", fold_diacritics(raw_nm)):
                best_peak_name = f"Vf. {raw_nm}"
            else:
                best_peak_name = raw_nm
    if best_peak_name:
        return best_peak_name

    place = reverse_fn(lat, lon) if reverse_fn is not None else reverse_geocode_nominatim(lat, lon, cache_dir)
    if place:
        return place
    return infer_romania_massif(lat, lon)


_FALLBACK_COLOR_TOKENS: tuple[tuple[str, str], ...] = (
    ("albastru", "Albastru"),
    ("albastra", "Albastru"),
    ("blue", "Albastru"),
    ("rosu", "Roșu"),
    ("rosie", "Roșu"),
    ("red", "Roșu"),
    ("galben", "Galben"),
    ("galbena", "Galben"),
    ("yellow", "Galben"),
    ("verde", "Verde"),
    ("green", "Verde"),
)


def _extract_color_hint(name: str) -> str | None:
    folded = fold_diacritics(name, normalize_whitespace=True)
    for token, label in _FALLBACK_COLOR_TOKENS:
        if re.search(rf"\b{token}\b", folded):
            return label
    return None


def build_repaired_trail_name(
    trail: dict[str, Any],
    osm_tags: dict[str, str],
    start_latlon: tuple[float, float],
    end_latlon: tuple[float, float],
    peaks: PeakIndex,
    cache_dir: Path,
    *,
    reverse_fn: Callable[[float, float], str] | None = None,
) -> str:
    """Replace generic/code trail names using OSM tags, peaks gazetteer, or Nominatim."""
    marking = _extract_marking_from_trail(trail, osm_tags) or _extract_color_hint(str(trail.get("name") or ""))

    for key in ("name:ro", "official_name"):
        cand = str(osm_tags.get(key) or "").strip()
        if cand and not is_generic_trail_name(cand):
            return normalize_trail_name(cand[:180])

    from_tag = str(osm_tags.get("from") or "").strip()
    to_tag = str(osm_tags.get("to") or "").strip()
    if from_tag and to_tag and not is_generic_trail_name(from_tag) and not is_generic_trail_name(to_tag):
        base = f"{from_tag} – {to_tag}"
        raw_out = f"{base} ({marking})" if marking and marking.lower() not in base.lower() else base
        return normalize_trail_name(raw_out)

    start_lbl = resolve_endpoint_label(start_latlon[0], start_latlon[1], peaks, cache_dir, reverse_fn=reverse_fn)
    end_lbl = resolve_endpoint_label(end_latlon[0], end_latlon[1], peaks, cache_dir, reverse_fn=reverse_fn)

    if fold_diacritics(start_lbl) == fold_diacritics(end_lbl):
        massif = infer_romania_massif(start_latlon[0], start_latlon[1])
        core = start_lbl if fold_diacritics(start_lbl) != fold_diacritics(massif) else f"Circuit {massif}"
        if core == start_lbl and not core.lower().startswith("circuit"):
            core = f"Circuit {start_lbl}"
    else:
        core = f"{start_lbl} – {end_lbl}"

    return normalize_trail_name(f"{core} ({marking})" if marking else core)


def _parse_name_endpoints(name: str) -> tuple[str, str]:
    cleaned = re.sub(r"\([^)]*\)", "", str(name or "")).strip()
    parts = re.split(r"\s+[-–→]\s+|\s+-\s+", cleaned)
    parts = [p.strip() for p in parts if p.strip()]
    if len(parts) >= 2:
        return parts[0], parts[-1]
    return "", ""


def should_flip_downhill_trail(
    name: str,
    osm_tags: dict[str, str],
    start_ele: float,
    end_ele: float,
    segments_lonlat: list[list[tuple[float, float]]],
    gazetteer: dict[str, list[tuple[float, float]]],
) -> bool:
    """Return True when a monotonic-downhill trail (gain==0, loss>0) was stored backwards."""
    if not segments_lonlat:
        return False
    from_tag = str(osm_tags.get("from") or "").strip()
    to_tag = str(osm_tags.get("to") or "").strip()
    if from_tag or to_tag:
        _, status = _orient_route_with_status(
            segments_lonlat,
            from_name=from_tag,
            to_name=to_tag,
            gazetteer=gazetteer,
        )
        if status == "reversed":
            return True

    start_part, end_part = _parse_name_endpoints(name)
    if start_part and end_part and (start_ele - end_ele) >= 80.0:
        s_fold = fold_diacritics(start_part, normalize_whitespace=True)
        e_fold = fold_diacritics(end_part, normalize_whitespace=True)
        dest_is_summit = bool(re.search(r"\b(vf\.?|varful|varf|muntele|creasta)\b", e_fold)) and not bool(
            re.search(r"\b(vf\.?|varful|varf|muntele|creasta)\b", s_fold)
        )
        dest_is_ascent = bool(ASCENT_TARGET_RE.search(e_fold)) and not bool(ASCENT_TARGET_RE.search(s_fold))
        valley_to_high = bool(VALLEY_START_RE.search(s_fold)) and not bool(VALLEY_START_RE.search(e_fold))
        if dest_is_summit or dest_is_ascent or valley_to_high:
            return True
    return False


def _chain_oriented_segments(
    segments: list[list[tuple[float, float]]],
    *,
    max_gap_m: float = 900.0,
    min_share: float = 0.70,
) -> list[list[tuple[float, float]]] | None:
    """Greedily chain disjoint stitched segments nearest-end-to-nearest-end up to max_gap_m."""
    if not segments:
        return None
    if len(segments) == 1:
        return [list(segments[0])]
    remaining = [list(seg) for seg in segments]
    chains: list[list[list[tuple[float, float]]]] = []
    while remaining:
        chain = [remaining.pop(0)]
        grew = True
        while grew:
            grew = False
            tail = chain[-1][-1]
            head = chain[0][0]
            best: tuple[float, str, int] | None = None
            for i, seg in enumerate(remaining):
                opts = (
                    (haversine_m(tail[1], tail[0], seg[0][1], seg[0][0]), "tail_s", i),
                    (haversine_m(tail[1], tail[0], seg[-1][1], seg[-1][0]), "tail_e", i),
                    (haversine_m(head[1], head[0], seg[-1][1], seg[-1][0]), "head_e", i),
                    (haversine_m(head[1], head[0], seg[0][1], seg[0][0]), "head_s", i),
                )
                cand = min(opts, key=lambda item: item[0])
                if cand[0] <= max_gap_m and (best is None or cand[0] < best[0]):
                    best = cand
            if best is not None:
                _, mode, idx = best
                picked = remaining.pop(idx)
                if mode == "tail_s":
                    chain.append(picked)
                elif mode == "tail_e":
                    chain.append(list(reversed(picked)))
                elif mode == "head_e":
                    chain.insert(0, picked)
                else:
                    chain.insert(0, list(reversed(picked)))
                grew = True
        chains.append(chain)

    lengths = [sum(segment_distance(seg) for seg in chain) for chain in chains]
    total_len = sum(lengths)
    if total_len <= 0.0:
        return None
    best_idx = max(range(len(chains)), key=lengths.__getitem__)
    if lengths[best_idx] / total_len < min_share:
        return None
    return chains[best_idx]


def reconstruct_osm_geometry(
    rel_data: dict[str, Any],
    dem: DemTileCache,
    gazetteer: dict[str, list[tuple[float, float]]],
    *,
    force_reverse: bool = False,
) -> tuple[dict[str, Any] | None, str]:
    """Re-stitch ordered/unordered OSM relation ways into a verified clean GPX + metrics."""
    ways = rel_data.get("ways") or {}
    way_ids = rel_data.get("way_ids") or []
    way_coords = [ways[wid] for wid in way_ids if wid in ways]
    if not way_coords:
        return None, "missing_osm_ways"

    stitched = stitch_ways(way_coords)
    main_segs = keep_main_chain(stitched)
    if not main_segs:
        main_segs = _chain_oriented_segments(stitched, max_gap_m=900.0, min_share=0.70)
    if not main_segs:
        return None, "unsalvageable_broken_osm_relation"

    tags = rel_data.get("tags") or {}
    from_tag = str(tags.get("from") or "").strip()
    to_tag = str(tags.get("to") or "").strip()
    oriented, _ = _orient_route_with_status(
        main_segs, from_name=from_tag, to_name=to_tag, gazetteer=gazetteer
    )
    if force_reverse:
        oriented = [list(reversed(seg)) for seg in reversed(oriented)]

    segs_2d = [downsample_segment(seg) for seg in oriented if len(seg) >= 2]
    if not segs_2d:
        return None, "empty_after_downsample"

    dist_m = sum(segment_distance(seg) for seg in segs_2d)
    if dist_m < MIN_DISTANCE_METERS:
        return None, "repaired_too_short"

    # Measure inter-segment gaps (keeping single-way sparse vertices intact while blocking teleport jumps)
    inter_seg_gaps = [
        haversine_m(segs_2d[i][-1][1], segs_2d[i][-1][0], segs_2d[i + 1][0][1], segs_2d[i + 1][0][0])
        for i in range(len(segs_2d) - 1)
    ]
    max_inter_seg_jump_m = max(inter_seg_gaps, default=0.0)
    flat_lonlat = [pt for seg in segs_2d for pt in seg]
    if max_inter_seg_jump_m > 950.0:
        return None, f"residual_jump_{int(max_inter_seg_jump_m)}m"
    max_jump_m = max_inter_seg_jump_m

    # Ensure DEM tiles are cached before sampling
    tiles = {(int(math.floor(lat)), int(math.floor(lon))) for lon, lat in flat_lonlat}
    dem.ensure_tiles(tiles)
    segs_3d, metrics = enrich_segments_with_elevation(segs_2d, dem)

    route_type = tags.get("route", "hiking")
    sac = str(tags.get("sac_scale") or "").strip().lower()
    gain = int(metrics["elevation_gain"])
    loss = int(metrics["elevation_loss"])
    if route_type == "mtb":
        duration_s = max(60, int(round(((dist_m / 12000.0) + (gain / 800.0)) * 3600.0)))
    else:
        duration_s = max(60, int(round(((dist_m / 4000.0) + (gain / 600.0)) * 3600.0)))
    if duration_s > MAX_DAY_HIKE_SECONDS:
        return None, "repaired_exceeds_12h"

    diff = SAC_DIFFICULTY_MAP.get(sac)
    if not diff:
        if gain >= 900 or dist_m >= 18000.0:
            diff = "difficult"
        elif gain >= 250 or dist_m >= 5000.0:
            diff = "moderate"
        else:
            diff = "easy"

    lons = [p[0] for p in flat_lonlat]
    lats = [p[1] for p in flat_lonlat]
    return {
        "segments_3d": segs_3d,
        "segments_2d": segs_2d,
        "distance": round(dist_m, 2),
        "elevation_gain": gain,
        "elevation_loss": loss,
        "min_ele": int(metrics["min_ele"]),
        "max_ele": int(metrics["max_ele"]),
        "start_ele": int(metrics["start_ele"]),
        "end_ele": int(metrics["end_ele"]),
        "duration": duration_s,
        "difficulty": diff,
        "lat": round(segs_2d[0][0][1], 6),
        "lon": round(segs_2d[0][0][0], 6),
        "min_lat": round(min(lats), 6),
        "max_lat": round(max(lats), 6),
        "min_lon": round(min(lons), 6),
        "max_lon": round(max(lons), 6),
        "max_jump_m": round(max_jump_m, 1),
    }, ""


def compute_elevation_from_polyline(
    pts_latlon: list[tuple[float, float]],
    dem: DemTileCache,
    *,
    reverse: bool = False,
) -> dict[str, Any]:
    """Fallback repair using decoded polyline coordinates + SRTM DEM when OSM ways aren't changed."""
    pts_lonlat = [(lon, lat) for lat, lon in (list(reversed(pts_latlon)) if reverse else pts_latlon)]
    tiles = {(int(math.floor(lat)), int(math.floor(lon))) for lon, lat in pts_lonlat}
    dem.ensure_tiles(tiles)
    segs_3d, metrics = enrich_segments_with_elevation([pts_lonlat], dem)
    dist_m = segment_distance(pts_lonlat)
    gain = int(metrics["elevation_gain"])
    duration_s = max(60, int(round(((dist_m / 4000.0) + (gain / 600.0)) * 3600.0)))
    lats = [p[1] for p in pts_lonlat]
    lons = [p[0] for p in pts_lonlat]
    return {
        "segments_3d": segs_3d,
        "segments_2d": [pts_lonlat],
        "distance": round(dist_m, 2),
        "elevation_gain": gain,
        "elevation_loss": int(metrics["elevation_loss"]),
        "min_ele": int(metrics["min_ele"]),
        "max_ele": int(metrics["max_ele"]),
        "start_ele": int(metrics["start_ele"]),
        "end_ele": int(metrics["end_ele"]),
        "duration": duration_s,
        "lat": round(pts_lonlat[0][1], 6),
        "lon": round(pts_lonlat[0][0], 6),
        "min_lat": round(min(lats), 6),
        "max_lat": round(max(lats), 6),
        "min_lon": round(min(lons), 6),
        "max_lon": round(max(lons), 6),
        "max_jump_m": None,
    }


def rebuild_description_html(
    old_desc: str,
    *,
    distance_m: float,
    gain: int,
    loss: int,
    min_ele: int,
    max_ele: int,
    start_ele: int,
    end_ele: int,
) -> str:
    """Update distance & elevation paragraphs in existing HTML description, preserving metadata."""
    out = str(old_desc or "")
    len_p = f"<p><strong>Lungime:</strong> {distance_m / 1000.0:.2f} km</p>"
    alt_p = f"<p><strong>Altitudine:</strong> {start_ele} m → {end_ele} m (Vârf: {max_ele} m)</p>"
    diff_p = f"<p><strong>Diferență de nivel:</strong> +{gain} m / -{loss} m</p>"

    if re.search(r"<p><strong>Lungime:</strong>.*?</p>", out):
        out = re.sub(r"<p><strong>Lungime:</strong>.*?</p>", len_p, out, count=1)
    else:
        out = len_p + "\n" + out

    if max_ele > 0 or gain > 0 or loss > 0:
        if re.search(r"<p><strong>Altitudine:</strong>.*?</p>", out):
            out = re.sub(r"<p><strong>Altitudine:</strong>.*?</p>", alt_p, out, count=1)
        else:
            out = out.replace(len_p, f"{len_p}\n{alt_p}", 1)
        if re.search(r"<p><strong>Diferență de nivel:</strong>.*?</p>", out):
            out = re.sub(r"<p><strong>Diferență de nivel:</strong>.*?</p>", diff_p, out, count=1)
        else:
            out = out.replace(alt_p, f"{alt_p}\n{diff_p}", 1)
    return out


def _is_multi_landmark_stub(name: str, distance_m: float) -> bool:
    if distance_m >= 500.0:
        return False
    if " - " not in name and " – " not in name:
        return False
    folded = fold_diacritics(name, normalize_whitespace=True)
    return not bool(GENUINE_SHORT_POI_RE.search(folded))


def find_duplicate_trail_ids(
    trails: list[dict[str, Any]],
    metrics_by_id: dict[str, PolylineMetrics],
    exclude_ids: set[str],
) -> dict[str, str]:
    """Identify duplicate trails to unpublish: exact-name extras and generic spatial duplicates."""
    to_unpublish: dict[str, str] = {}
    remaining = [t for t in trails if t["id"] not in exclude_ids]

    def _quality_key(t: dict[str, Any]) -> tuple[int, int, float, int]:
        m = metrics_by_id[t["id"]]
        bad_geom = 1 if (m.excess_m > 1000 or m.max_segment_m > 1500) else 0
        gen = 1 if is_generic_trail_name(t["name"]) else 0
        no_gain = 1 if (t.get("elevation_gain") or 0) == 0 else 0
        return (bad_geom, gen, no_gain, -float(t.get("distance") or 0.0))

    # 1. Exact folded name duplicates
    by_name: dict[str, list[dict[str, Any]]] = defaultdict(list)
    for t in remaining:
        k = fold_diacritics(str(t.get("name") or ""), normalize_whitespace=True)
        by_name[k].append(t)
    for k, group in by_name.items():
        if len(group) > 1:
            group_sorted = sorted(group, key=_quality_key)
            for extra in group_sorted[1:]:
                to_unpublish[extra["id"]] = f"exact_duplicate_of_{group_sorted[0]['id']}"

    # 2. Generic-named trail spatially overlapping an already well-named trail
    active = [t for t in remaining if t["id"] not in to_unpublish]
    for i in range(len(active)):
        ti = active[i]
        mi = metrics_by_id[ti["id"]]
        if len(mi.points_latlon) < 2:
            continue
        di = float(ti.get("distance") or 0.0)
        if di <= 0:
            continue
        for j in range(i + 1, len(active)):
            tj = active[j]
            mj = metrics_by_id[tj["id"]]
            if len(mj.points_latlon) < 2:
                continue
            dj = float(tj.get("distance") or 0.0)
            if dj <= 0 or abs(di - dj) / max(di, dj) > 0.08:
                continue
            s1, e1 = mi.points_latlon[0], mi.points_latlon[-1]
            s2, e2 = mj.points_latlon[0], mj.points_latlon[-1]
            same_ends = (
                (haversine_m(s1[0], s1[1], s2[0], s2[1]) < 200 and haversine_m(e1[0], e1[1], e2[0], e2[1]) < 200)
                or (haversine_m(s1[0], s1[1], e2[0], e2[1]) < 200 and haversine_m(e1[0], e1[1], s2[0], s2[1]) < 200)
            )
            if not same_ends:
                continue
            gen_i = is_generic_trail_name(ti["name"])
            gen_j = is_generic_trail_name(tj["name"])
            if gen_i and not gen_j:
                to_unpublish[ti["id"]] = f"generic_duplicate_of_{tj['id']}"
            elif gen_j and not gen_i:
                to_unpublish[tj["id"]] = f"generic_duplicate_of_{ti['id']}"
    return to_unpublish


def plan_catalog_cleanup_and_repairs(
    trails: list[dict[str, Any]],
    *,
    out_dir: Path,
    cache_dir: Path,
    dem_dir: Path,
    peaks: PeakIndex,
    keep_mtb: bool = False,
    fix_locations: bool = True,
    overpass_post_fn: Callable[[str], dict[str, Any]] | None = None,
    reverse_geocode_fn: Callable[[float, float], str] | None = None,
    dem_cache: DemTileCache | None = None,
) -> dict[str, Any]:
    """Analyze every public trail and construct the exact unpublish + repair plan."""
    out_dir.mkdir(parents=True, exist_ok=True)
    gpx_dir = out_dir / "repaired_gpx"
    gpx_dir.mkdir(parents=True, exist_ok=True)
    dem = dem_cache or DemTileCache(dem_dir)
    gazetteer = _build_peaks_gazetteer(peaks)

    metrics_by_id: dict[str, PolylineMetrics] = {
        t["id"]: analyze_polyline(t.get("polyline"), float(t.get("distance") or 0.0))
        for t in trails
    }

    unpublish_map: dict[str, str] = {}
    for t in trails:
        tid = t["id"]
        desc = str(t.get("description") or "")
        if "osm:relation:" not in desc:
            continue
        pts = metrics_by_id[tid].points_latlon or [(float(t.get("lat") or 0.0), float(t.get("lon") or 0.0))]
        is_for, for_reason = is_foreign_trail(t["name"], pts)
        if is_for:
            unpublish_map[tid] = f"outside_romania:{for_reason}"
            continue
        if is_pilgrimage_trail(t["name"]):
            unpublish_map[tid] = "via_mariae_pilgrimage"
            continue
        if not keep_mtb:
            is_nh, nh_reason = is_non_hiking_junk(t["name"], str(t.get("category") or ""))
            if is_nh:
                unpublish_map[tid] = nh_reason
                continue

    # Detect exact & generic spatial duplicates among remaining trails
    dup_map = find_duplicate_trail_ids(trails, metrics_by_id, set(unpublish_map))
    unpublish_map.update(dup_map)

    # Identify all kept OSM trails needing Overpass inspection (broken geometry, zero gain, generic name, tiny stub)
    need_overpass_rels: dict[str, int] = {}
    broken_ids: set[str] = set()
    zero_gain_ids: set[str] = set()
    generic_ids: set[str] = set()
    stub_ids: set[str] = set()

    for t in trails:
        tid = t["id"]
        if tid in unpublish_map or "osm:relation:" not in str(t.get("description") or ""):
            continue
        m = metrics_by_id[tid]
        decl = float(t.get("distance") or 0.0)
        needs_rel = False
        if m.excess_m > 500.0 or (m.max_segment_m > 1200.0 and m.ratio > 1.10) or m.max_segment_m > 2000.0:
            broken_ids.add(tid)
            needs_rel = True
        if _is_multi_landmark_stub(t["name"], decl):
            stub_ids.add(tid)
            needs_rel = True
        if (t.get("elevation_gain") or 0) == 0:
            zero_gain_ids.add(tid)
            needs_rel = True
        if is_generic_trail_name(t["name"]):
            generic_ids.add(tid)
            needs_rel = True
        if needs_rel:
            rid = extract_osm_rel_id(t.get("description"))
            if rid is not None:
                need_overpass_rels[tid] = rid

    osm_rels = fetch_overpass_relations(
        need_overpass_rels.values(),
        cache_dir=cache_dir,
        post_fn=overpass_post_fn,
    )

    repairs: list[dict[str, Any]] = []
    unpublish_rows: list[dict[str, Any]] = []

    for t in trails:
        tid = t["id"]
        if tid in unpublish_map:
            unpublish_rows.append(
                {
                    "trail_id": tid,
                    "name": t["name"],
                    "reason": unpublish_map[tid],
                    "distance_km": round(float(t.get("distance") or 0.0) / 1000.0, 2),
                    "lat": t.get("lat"),
                    "lon": t.get("lon"),
                    "osm_rel_id": extract_osm_rel_id(t.get("description")),
                }
            )
            continue

        if "osm:relation:" not in str(t.get("description") or ""):
            continue

        m = metrics_by_id[tid]
        rid = need_overpass_rels.get(tid) or extract_osm_rel_id(t.get("description"))
        rel_data = osm_rels.get(rid) if rid else None
        osm_tags = (rel_data or {}).get("tags") or {}

        actions: list[str] = []
        repaired_geo: dict[str, Any] | None = None
        new_gpx_path: Path | None = None

        # Geometry repair (or stub salvation check)
        if tid in broken_ids or tid in stub_ids:
            if rel_data and rel_data.get("ways"):
                rebuilt, err = reconstruct_osm_geometry(rel_data, dem, gazetteer)
                if rebuilt is not None:
                    repaired_geo = rebuilt
                    actions.append("repaired_geometry")
                    if tid in stub_ids and rebuilt["distance"] < 500.0:
                        unpublish_map[tid] = "unsalvageable_short_stub"
                        unpublish_rows.append(
                            {
                                "trail_id": tid,
                                "name": t["name"],
                                "reason": "unsalvageable_short_stub",
                                "distance_km": round(rebuilt["distance"] / 1000.0, 2),
                                "lat": t.get("lat"),
                                "lon": t.get("lon"),
                                "osm_rel_id": rid,
                            }
                        )
                        continue
                else:
                    unpublish_map[tid] = err or "unsalvageable_broken_osm_relation"
                    unpublish_rows.append(
                        {
                            "trail_id": tid,
                            "name": t["name"],
                            "reason": unpublish_map[tid],
                            "distance_km": round(float(t.get("distance") or 0.0) / 1000.0, 2),
                            "lat": t.get("lat"),
                            "lon": t.get("lon"),
                            "osm_rel_id": rid,
                        }
                    )
                    continue
            elif tid in stub_ids:
                unpublish_map[tid] = "unsalvageable_short_stub_no_osm"
                unpublish_rows.append(
                    {
                        "trail_id": tid,
                        "name": t["name"],
                        "reason": "unsalvageable_short_stub_no_osm",
                        "distance_km": round(float(t.get("distance") or 0.0) / 1000.0, 2),
                        "lat": t.get("lat"),
                        "lon": t.get("lon"),
                        "osm_rel_id": rid,
                    }
                )
                continue

        # Elevation repair (missing gain or backwards Valley->Peak downhill trail)
        if tid in zero_gain_ids and tid not in unpublish_map:
            old_gain = int(t.get("elevation_gain") or 0)
            old_loss = int(t.get("elevation_loss") or 0)
            if repaired_geo is not None:
                need_flip = (
                    repaired_geo["elevation_gain"] == 0
                    and repaired_geo["elevation_loss"] > 0
                    and should_flip_downhill_trail(
                        t["name"],
                        osm_tags,
                        repaired_geo["start_ele"],
                        repaired_geo["end_ele"],
                        repaired_geo["segments_2d"],
                        gazetteer,
                    )
                )
                if need_flip and rel_data:
                    flipped, ferr = reconstruct_osm_geometry(rel_data, dem, gazetteer, force_reverse=True)
                    if flipped is not None:
                        repaired_geo = flipped
                        actions.append("flipped_backwards_elevation")
                elif repaired_geo["elevation_gain"] > 0:
                    actions.append("recomputed_dem_elevation")
            elif rel_data and rel_data.get("ways"):
                rebuilt, err = reconstruct_osm_geometry(rel_data, dem, gazetteer)
                if rebuilt is not None:
                    need_flip = (
                        rebuilt["elevation_gain"] == 0
                        and rebuilt["elevation_loss"] > 0
                        and should_flip_downhill_trail(
                            t["name"],
                            osm_tags,
                            rebuilt["start_ele"],
                            rebuilt["end_ele"],
                            rebuilt["segments_2d"],
                            gazetteer,
                        )
                    )
                    if need_flip:
                        flipped, _ = reconstruct_osm_geometry(rel_data, dem, gazetteer, force_reverse=True)
                        if flipped is not None:
                            rebuilt = flipped
                            actions.append("flipped_backwards_elevation")
                    elif rebuilt["elevation_gain"] > 0 or old_loss == 0:
                        actions.append("recomputed_dem_elevation")
                    repaired_geo = rebuilt
            if repaired_geo is None and m.points_latlon:
                computed = compute_elevation_from_polyline(m.points_latlon, dem, reverse=False)
                need_flip = should_flip_downhill_trail(
                    t["name"],
                    osm_tags,
                    computed["start_ele"],
                    computed["end_ele"],
                    computed["segments_2d"],
                    gazetteer,
                )
                if need_flip:
                    computed = compute_elevation_from_polyline(m.points_latlon, dem, reverse=True)
                    actions.append("flipped_backwards_elevation")
                    repaired_geo = computed
                elif computed["elevation_gain"] > old_gain or old_loss == 0:
                    actions.append("recomputed_dem_elevation")
                    repaired_geo = computed

        # Name repair for generic marking/code names, plus universal title normalization
        new_name = str(t["name"])
        if tid in generic_ids:
            eff_lat = repaired_geo["lat"] if repaired_geo else float(t.get("lat") or 0.0)
            eff_lon = repaired_geo["lon"] if repaired_geo else float(t.get("lon") or 0.0)
            eff_pts = (
                [(p[1], p[0]) for seg in repaired_geo["segments_2d"] for p in seg]
                if repaired_geo
                else m.points_latlon
            )
            end_latlon = eff_pts[-1] if eff_pts else (eff_lat, eff_lon)
            cand_name = build_repaired_trail_name(
                t,
                osm_tags,
                (eff_lat, eff_lon),
                end_latlon,
                peaks,
                cache_dir,
                reverse_fn=reverse_geocode_fn,
            )
            if cand_name and cand_name != new_name:
                new_name = cand_name
                actions.append("repaired_name")
        else:
            norm_name = normalize_trail_name(new_name)
            if norm_name and norm_name != new_name:
                new_name = norm_name
                actions.append("normalized_name")

        # Location repair
        new_loc = str(t.get("location") or "")
        if fix_locations and is_polluted_location(new_loc):
            eff_lat = repaired_geo["lat"] if repaired_geo else float(t.get("lat") or 0.0)
            eff_lon = repaired_geo["lon"] if repaired_geo else float(t.get("lon") or 0.0)
            inferred = infer_romania_massif(eff_lat, eff_lon)
            if inferred and inferred != new_loc:
                new_loc = inferred
                actions.append("repaired_location")

        if not actions:
            continue

        new_desc = str(t.get("description") or "")
        if repaired_geo is not None:
            new_desc = rebuild_description_html(
                new_desc,
                distance_m=repaired_geo["distance"],
                gain=repaired_geo["elevation_gain"],
                loss=repaired_geo["elevation_loss"],
                min_ele=repaired_geo["min_ele"],
                max_ele=repaired_geo["max_ele"],
                start_ele=repaired_geo["start_ele"],
                end_ele=repaired_geo["end_ele"],
            )
            marking = _extract_marking_from_trail(t, osm_tags)
            plain_desc = (
                f"{marking + ' | ' if marking else ''}{repaired_geo['distance'] / 1000.0:.2f} km | "
                f"+{repaired_geo['elevation_gain']}m / -{repaired_geo['elevation_loss']}m | osm:relation:{rid}"
            )
            gpx_xml = build_gpx_xml(new_name, plain_desc, repaired_geo["segments_3d"])
            new_gpx_path = gpx_dir / f"{tid}_{rid or 'poly'}.gpx"
            write_text_atomic(new_gpx_path, gpx_xml)

        repair_rec: dict[str, Any] = {
            "trail_id": tid,
            "osm_rel_id": rid,
            "actions": actions,
            "old_name": t["name"],
            "new_name": new_name,
            "old_location": t.get("location") or "",
            "new_location": new_loc,
            "old_distance_km": round(float(t.get("distance") or 0.0) / 1000.0, 2),
            "new_distance_km": round((repaired_geo["distance"] if repaired_geo else float(t.get("distance") or 0.0)) / 1000.0, 2),
            "old_gain": int(t.get("elevation_gain") or 0),
            "new_gain": int(repaired_geo["elevation_gain"] if repaired_geo else (t.get("elevation_gain") or 0)),
            "old_loss": int(t.get("elevation_loss") or 0),
            "new_loss": int(repaired_geo["elevation_loss"] if repaired_geo else (t.get("elevation_loss") or 0)),
            "old_max_jump_m": round(m.max_segment_m, 1),
            "new_max_jump_m": repaired_geo["max_jump_m"] if repaired_geo else round(m.max_segment_m, 1),
            "gpx_file": str(new_gpx_path) if new_gpx_path else "",
            "patch_fields": {
                "name": new_name,
                "location": new_loc,
                **(
                    {
                        "description": new_desc,
                        "distance": repaired_geo["distance"],
                        "elevation_gain": repaired_geo["elevation_gain"],
                        "elevation_loss": repaired_geo["elevation_loss"],
                        "duration": repaired_geo["duration"],
                        "difficulty": repaired_geo.get("difficulty") or t.get("difficulty") or "moderate",
                        "lat": repaired_geo["lat"],
                        "lon": repaired_geo["lon"],
                        "min_lat": repaired_geo["min_lat"],
                        "max_lat": repaired_geo["max_lat"],
                        "min_lon": repaired_geo["min_lon"],
                        "max_lon": repaired_geo["max_lon"],
                    }
                    if repaired_geo
                    else {}
                ),
            },
        }
        repairs.append(repair_rec)

    # Guard against any rare post-normalization exact name collisions among kept trails
    rep_by_id: dict[str, dict[str, Any]] = {r["trail_id"]: r for r in repairs}
    kept_trails = [t for t in trails if t["id"] not in unpublish_map and "osm:relation:" in str(t.get("description") or "")]
    by_final_name: dict[str, list[dict[str, Any]]] = defaultdict(list)
    for t in kept_trails:
        final_nm = rep_by_id[t["id"]]["new_name"] if t["id"] in rep_by_id else t["name"]
        by_final_name[final_nm].append(t)
    for final_nm, group in by_final_name.items():
        if len(group) <= 1:
            continue
        for t in group:
            dist_km = round((rep_by_id[t["id"]]["new_distance_km"] if t["id"] in rep_by_id else float(t.get("distance") or 0.0) / 1000.0), 1)
            disambig = f"{final_nm} ({dist_km} km)"
            if t["id"] in rep_by_id:
                rep = rep_by_id[t["id"]]
                rep["new_name"] = disambig
                rep["patch_fields"]["name"] = disambig
            else:
                repairs.append(
                    {
                        "trail_id": t["id"],
                        "osm_rel_id": extract_osm_rel_id(t.get("description")),
                        "actions": ["disambiguated_name"],
                        "old_name": t["name"],
                        "new_name": disambig,
                        "old_location": t.get("location") or "",
                        "new_location": t.get("location") or "",
                        "old_distance_km": dist_km,
                        "new_distance_km": dist_km,
                        "old_gain": int(t.get("elevation_gain") or 0),
                        "new_gain": int(t.get("elevation_gain") or 0),
                        "old_loss": int(t.get("elevation_loss") or 0),
                        "new_loss": int(t.get("elevation_loss") or 0),
                        "old_max_jump_m": 0.0,
                        "new_max_jump_m": 0.0,
                        "gpx_file": "",
                        "patch_fields": {"name": disambig, "location": t.get("location") or ""},
                    }
                )

    plan = {
        "generated_at": datetime.now(timezone.utc).isoformat(),
        "total_trails_scanned": len(trails),
        "unpublish_count": len(unpublish_rows),
        "repair_count": len(repairs),
        "kept_clean_count": len(trails) - len(unpublish_rows),
        "unpublish": unpublish_rows,
        "repairs": repairs,
    }
    _write_outputs(out_dir, plan)
    return plan


def _write_outputs(out_dir: Path, plan: dict[str, Any]) -> None:
    write_text_atomic(out_dir / "cleanup_plan.json", json.dumps(plan, ensure_ascii=False, indent=2))

    unpub_csv = out_dir / "unpublish_list.csv"
    with unpub_csv.open("w", encoding="utf-8", newline="") as f:
        w = csv.DictWriter(f, fieldnames=["trail_id", "name", "reason", "distance_km", "lat", "lon", "osm_rel_id"])
        w.writeheader()
        for row in plan["unpublish"]:
            w.writerow(row)

    rep_csv = out_dir / "repair_list.csv"
    with rep_csv.open("w", encoding="utf-8", newline="") as f:
        cols = [
            "trail_id",
            "osm_rel_id",
            "actions",
            "old_name",
            "new_name",
            "old_location",
            "new_location",
            "old_distance_km",
            "new_distance_km",
            "old_gain",
            "new_gain",
            "old_max_jump_m",
            "new_max_jump_m",
            "gpx_file",
        ]
        w = csv.DictWriter(f, fieldnames=cols)
        w.writeheader()
        for row in plan["repairs"]:
            flat = {c: row.get(c, "") for c in cols}
            flat["actions"] = ",".join(row.get("actions") or [])
            w.writerow(flat)

    # Render HTML review summary
    unpub_reasons: dict[str, int] = defaultdict(int)
    for r in plan["unpublish"]:
        unpub_reasons[str(r["reason"]).split(":")[0]] += 1
    rep_actions: dict[str, int] = defaultdict(int)
    for r in plan["repairs"]:
        for a in r["actions"]:
            rep_actions[a] += 1

    unpub_rows_html = "\n".join(
        f"<tr><td><code>{html.escape(str(r['trail_id']))}</code></td>"
        f"<td>{html.escape(str(r['name']))}</td>"
        f"<td>{html.escape(str(r['reason']))}</td>"
        f"<td>{r['distance_km']} km</td></tr>"
        for r in plan["unpublish"]
    )
    rep_rows_html = "\n".join(
        f"<tr><td><code>{html.escape(str(r['trail_id']))}</code></td>"
        f"<td>{html.escape(', '.join(r['actions']))}</td>"
        f"<td>{html.escape(str(r['old_name']))} &rarr; <b>{html.escape(str(r['new_name']))}</b></td>"
        f"<td>{html.escape(str(r['old_location']))} &rarr; {html.escape(str(r['new_location']))}</td>"
        f"<td>{r['old_distance_km']} &rarr; {r['new_distance_km']} km | +{r['old_gain']} &rarr; +{r['new_gain']} m | jump {r['old_max_jump_m']} &rarr; {r['new_max_jump_m']} m</td></tr>"
        for r in plan["repairs"]
        if any(a != "repaired_location" for a in r["actions"])
    )
    html_doc = f"""<!doctype html>
<html lang="ro"><head><meta charset="utf-8"><title>Hiiko Trail Cleanup & Repair Report</title>
<style>body{{font-family:system-ui,sans-serif;max-width:1280px;margin:24px auto;padding:0 16px}}
table{{border-collapse:collapse;width:100%;margin:16px 0}}th,td{{border:1px solid #ddd;padding:6px 8px;text-align:left;font-size:13px}}
th{{background:#f4f4f6}}.stats{{display:flex;gap:16px;flex-wrap:wrap}}.card{{background:#f8f9fa;border:1px solid #e2e4e8;border-radius:8px;padding:12px 16px}}</style></head>
<body>
<h1>Hiiko Trail Cleanup &amp; Repair Plan</h1>
<div class="stats">
  <div class="card"><b>Scanned</b><br>{plan['total_trails_scanned']}</div>
  <div class="card"><b>Unpublish (public=false)</b><br>{plan['unpublish_count']}<br><small>{html.escape(json.dumps(dict(unpub_reasons)))}</small></div>
  <div class="card"><b>Repairs</b><br>{plan['repair_count']}<br><small>{html.escape(json.dumps(dict(rep_actions)))}</small></div>
  <div class="card"><b>Kept Clean Catalog</b><br>{plan['kept_clean_count']}</div>
</div>
<h2>Repairs (Geometry / Elevation / Name; location-only rows omitted from table, see repair_list.csv)</h2>
<table><tr><th>ID</th><th>Actions</th><th>Name</th><th>Location</th><th>Metrics</th></tr>{rep_rows_html}</table>
<h2>Unpublish List ({plan['unpublish_count']})</h2>
<table><tr><th>ID</th><th>Name</th><th>Reason</th><th>Distance</th></tr>{unpub_rows_html}</table>
</body></html>"""
    write_text_atomic(out_dir / "report.html", html_doc)


def apply_plan_to_pocketbase(
    plan: dict[str, Any],
    *,
    pb_url: str,
    token: str,
    revert_dir: Path,
) -> dict[str, int]:
    """Execute unpublishes & repairs against PocketBase, recording an atomic revert log first."""
    stamp = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%SZ")
    revert_path = revert_dir / f"cleanup_revert_{stamp}.json"
    snapshot_records: list[dict[str, Any]] = []
    stats = {"unpublished": 0, "repaired_gpx": 0, "repaired_meta": 0, "failed": 0}

    for row in plan["unpublish"]:
        tid = str(row["trail_id"])
        try:
            orig = pb_json_request(pb_url, "GET", f"/api/collections/trails/records/{tid}?fields=id,public,name", token=token)
            snapshot_records.append({"trail_id": tid, "op": "unpublish", "orig": orig})
            pb_json_request(pb_url, "PATCH", f"/api/collections/trails/records/{tid}", {"public": False}, token=token)
            stats["unpublished"] += 1
        except Exception as exc:  # noqa: BLE001
            print(f"  ! [unpublish-fail] {tid}: {exc}", file=sys.stderr)
            stats["failed"] += 1

    for rep in plan["repairs"]:
        tid = str(rep["trail_id"])
        fields = dict(rep.get("patch_fields") or {})
        gpx_file = str(rep.get("gpx_file") or "")
        try:
            orig = pb_json_request(
                pb_url,
                "GET",
                f"/api/collections/trails/records/{tid}?fields=id,name,location,distance,elevation_gain,elevation_loss,duration,difficulty,lat,lon,description",
                token=token,
            )
            snapshot_records.append({"trail_id": tid, "op": "repair", "orig": orig})
            if gpx_file and Path(gpx_file).exists():
                multipart_fields = [(k, str(v)) for k, v in fields.items()]
                multipart_save_trail(
                    pb_url,
                    token,
                    multipart_fields,
                    Path(gpx_file).name,
                    Path(gpx_file).read_bytes(),
                    record_id=tid,
                )
                stats["repaired_gpx"] += 1
            else:
                pb_json_request(pb_url, "PATCH", f"/api/collections/trails/records/{tid}", fields, token=token)
                stats["repaired_meta"] += 1
        except Exception as exc:  # noqa: BLE001
            print(f"  ! [repair-fail] {tid}: {exc}", file=sys.stderr)
            stats["failed"] += 1

    write_text_atomic(revert_path, json.dumps({"reverts": snapshot_records}, ensure_ascii=False, indent=2))
    print(f"[RevertLog] Wrote {revert_path} ({len(snapshot_records)} records)")
    return stats


def parse_args(argv: list[str] | None = None) -> argparse.Namespace:
    p = argparse.ArgumentParser(description="Clean and repair Hiiko trail catalog.")
    p.add_argument("--base-url", default="https://trasee.skillfy.ro", help="Public API base URL")
    p.add_argument("--trails-json", default="", help="Optional cached public trails JSON snapshot")
    p.add_argument("--peaks-file", default="", help="Optional path to romania_peaks_v1.json")
    p.add_argument("--out-dir", default="/tmp/hiiko_repair_bundle", help="Output bundle directory")
    p.add_argument("--cache-dir", default="/tmp/hiiko_repair_cache", help="Cache directory for Overpass/Nominatim")
    p.add_argument("--dem-dir", default="/tmp/hiiko_dem_cache", help="SRTM .hgt DEM tile cache directory")
    p.add_argument("--keep-mtb", action="store_true", help="Do not unpublish MTB/biking category trails")
    p.add_argument("--no-fix-locations", action="store_true", help="Skip mass-updating generic 'România' locations")
    p.add_argument("--apply", action="store_true", help="Actually PATCH PocketBase (requires --pb-url & --secret-file)")
    p.add_argument("--pb-url", default="http://127.0.0.1:8090", help="PocketBase URL for --apply")
    p.add_argument("--secret-file", default="/var/www/maps.skillfy.ro/.curator_secret", help="Curator secret file for --apply")
    return p.parse_args(argv)


def main() -> None:
    args = parse_args()
    if args.trails_json and Path(args.trails_json).exists():
        trails = json.loads(Path(args.trails_json).read_text(encoding="utf-8"))
        print(f"[Load] Loaded {len(trails)} trails from {args.trails_json}")
    else:
        trails = fetch_public_trails_full(args.base_url)
        print(f"[Fetch] Fetched {len(trails)} public trails from {args.base_url}")

    peaks = load_peaks(args.peaks_file or None)
    plan = plan_catalog_cleanup_and_repairs(
        trails,
        out_dir=Path(args.out_dir),
        cache_dir=Path(args.cache_dir),
        dem_dir=Path(args.dem_dir),
        peaks=peaks,
        keep_mtb=bool(args.keep_mtb),
        fix_locations=not bool(args.no_fix_locations),
    )
    print(
        f"[Plan] Scanned={plan['total_trails_scanned']} Unpublish={plan['unpublish_count']} "
        f"Repairs={plan['repair_count']} KeptClean={plan['kept_clean_count']} | Output={args.out_dir}"
    )
    if args.apply:
        token, _, _ = ensure_curator_account(args.pb_url, Path(args.secret_file))
        stats = apply_plan_to_pocketbase(plan, pb_url=args.pb_url, token=token, revert_dir=Path(args.out_dir))
        print(f"[Applied] {stats}")
    else:
        print("[Dry-run] No database writes performed. Inspect report.html, unpublish_list.csv, repair_list.csv.")


if __name__ == "__main__":
    main()
