#!/usr/bin/env python3
"""Detect missing Romanian trails from skipped OSM relations, marked OSM ways, and Mapillary sequences (MPL-5).

Dry-run by default: writes `candidates.json`, `rejected.json`, and `report.html` into `--out-dir`.
Pass `--apply` to enrich with DEM elevation and publish passing candidates to PocketBase, or
`--unpublish-batch <id>` (dry-run unless `--apply`) to unpublish an imported batch.
"""

from __future__ import annotations

import argparse
from datetime import datetime, timezone
import html
import json
import math
from pathlib import Path
import sys
from typing import Any, Callable, Iterable
import urllib.parse

SCRIPTS_DIR = Path(__file__).resolve().parent
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

try:
    import osmium

    _SimpleHandlerBase: type[Any] = osmium.SimpleHandler
except ImportError:
    osmium = None  # type: ignore[assignment]
    _SimpleHandlerBase = object

from _geo_io import (  # noqa: E402
    fold_diacritics,
    haversine_m,
    pb_auth_with_password,
    pb_json_request,
    write_text_atomic,
)
from dem_elevation import DemTileCache, enrich_segments_with_elevation  # noqa: E402
from extract_romania_osm_trails import (  # noqa: E402
    IGNORED_MEMBER_ROLES,
    MAX_DAY_HIKE_SECONDS,
    MIN_DISTANCE_METERS,
    RO_LAT_MAX,
    RO_LAT_MIN,
    RO_LON_MAX,
    RO_LON_MIN,
    build_gpx_xml,
    downsample_segment,
    keep_main_chain,
    parse_osmc_marking,
    segment_distance,
    stitch_ways,
)
from import_trails_pocketbase import (  # noqa: E402
    build_trail_multipart_fields,
    ensure_curator_account,
    ensure_tags,
    fetch_categories,
    multipart_save_trail,
)
from photo_match import decode_trail_polyline, distance_to_route_m  # noqa: E402
from photo_sources import (  # noqa: E402
    MAPILLARY_NOTICE,
    MapillaryClient,
    MapillaryRateLimitError,
    check_source_key,
)
from unpublish_long_trails import apply_unpublish, open_revert_log  # noqa: E402

CANDIDATE_MIN_DISTANCE_M = 800.0
CANDIDATE_MAX_DISTANCE_M = 30_000.0
MAPILLARY_MIN_IMAGES = 15
MAPILLARY_MIN_SPEED_MPS = 0.3
MAPILLARY_MAX_SPEED_MPS = 2.5
MAPILLARY_OFF_TRAIL_DIST_M = 150.0
MAPILLARY_MIN_OFF_TRAIL_RATIO = 0.60
DUPLICATE_RADIUS_M = 50.0
DUPLICATE_MAX_RATIO = 0.40
MAPILLARY_WAY_SNAP_DIST_M = 40.0
MAPILLARY_WAY_MIN_COVERAGE = 0.70
ALLOWED_HIGHWAY_TYPES = frozenset({"path", "footway", "track"})
BLOCKED_ACCESS_VALUES = frozenset({"private", "no"})
STRICT_PROTECT_CLASSES = frozenset({"1a", "1b"})
MAPILLARY_SEQ_FIELDS = "id,sequence,geometry,computed_geometry,captured_at,is_pano,creator"

# Approximate (min_lat, min_lon, max_lat, max_lon) bounding boxes for major Romanian massifs.
MASSIF_BBOXES: dict[str, tuple[float, float, float, float]] = {
    "Bucegi": (45.28, 25.32, 45.54, 25.60),
    "Făgăraș": (45.50, 24.30, 45.72, 25.15),
    "Piatra Craiului": (45.45, 25.12, 45.60, 25.32),
    "Ciucaș": (45.44, 25.82, 45.60, 26.05),
    "Postăvarul": (45.53, 25.50, 45.63, 25.62),
    "Piatra Mare": (45.51, 25.60, 45.61, 25.72),
    "Retezat": (45.28, 22.70, 45.46, 23.08),
    "Rodna": (47.48, 24.50, 47.68, 25.05),
    "Ceahlău": (46.90, 25.88, 47.04, 26.04),
    "Parâng": (45.26, 23.38, 45.44, 23.80),
    "Iezer-Păpușa": (45.42, 24.86, 45.58, 25.12),
    "Cozia": (45.28, 24.28, 45.38, 24.42),
    "Rarău": (47.40, 25.48, 47.52, 25.68),
    "Apuseni": (46.30, 22.50, 46.85, 23.35),
}


def in_romania_bbox(lat: float, lon: float) -> bool:
    return (
        math.isfinite(lat)
        and math.isfinite(lon)
        and RO_LAT_MIN <= lat <= RO_LAT_MAX
        and RO_LON_MIN <= lon <= RO_LON_MAX
    )


def assign_massif(lat: float, lon: float, fallback: str = "") -> str:
    """Assign a Romanian massif name from coordinates or optional text hint."""
    folded = fold_diacritics(fallback)
    for massif in MASSIF_BBOXES:
        if fold_diacritics(massif) in folded:
            return massif
    for massif, (min_lat, min_lon, max_lat, max_lon) in MASSIF_BBOXES.items():
        if min_lat <= lat <= max_lat and min_lon <= lon <= max_lon:
            return massif
    return fallback.strip() or "România"


def point_in_polygon(
    lat: float,
    lon: float,
    ring: list[tuple[float, float]],
) -> bool:
    """Ray-casting point-in-polygon check; `ring` vertices are `(lon, lat)` tuples."""
    if len(ring) < 3:
        return False
    inside = False
    n = len(ring)
    j = n - 1
    for i in range(n):
        xi, yi = ring[i]
        xj, yj = ring[j]
        if ((yi > lat) != (yj > lat)) and (
            lon < (xj - xi) * (lat - yi) / ((yj - yi) or 1e-12) + xi
        ):
            inside = not inside
        j = i
    return inside


def _estimate_duration_s(
    distance_m: float,
    elevation_gain: float = 0.0,
    route_type: str = "hiking",
) -> int:
    if route_type == "mtb":
        hours = (distance_m / 12000.0) + (elevation_gain / 800.0)
    else:
        hours = (distance_m / 4000.0) + (elevation_gain / 600.0)
    return max(60, int(round(hours * 3600.0)))


def _existing_trail_routes(
    existing_trails: Iterable[dict[str, Any]],
) -> list[tuple[tuple[float, float, float, float], list[tuple[float, float]]]]:
    routes: list[tuple[tuple[float, float, float, float], list[tuple[float, float]]]] = []
    for trail in existing_trails:
        pts: list[tuple[float, float]] = []
        raw_pts = trail.get("route_points")
        if isinstance(raw_pts, (list, tuple)) and raw_pts:
            pts = [(float(p[0]), float(p[1])) for p in raw_pts]
        elif trail.get("polyline"):
            pts = decode_trail_polyline(str(trail["polyline"]))
        elif trail.get("lat") is not None and trail.get("lon") is not None:
            pts = [(float(trail["lat"]), float(trail["lon"]))]
        if not pts:
            continue
        lats = [p[0] for p in pts]
        lons = [p[1] for p in pts]
        routes.append(((min(lats), max(lats), min(lons), max(lons)), pts))
    return routes


def _min_distance_to_existing_m(
    lat: float,
    lon: float,
    routes: list[tuple[tuple[float, float, float, float], list[tuple[float, float]]]],
) -> float:
    best = float("inf")
    pad_deg = 0.02  # ~2 km quick bbox prefilter
    for (min_lat, max_lat, min_lon, max_lon), pts in routes:
        if (
            lat < min_lat - pad_deg
            or lat > max_lat + pad_deg
            or lon < min_lon - pad_deg
            or lon > max_lon + pad_deg
        ):
            continue
        d = distance_to_route_m(lat, lon, pts)
        if d < best:
            best = d
    return best


def _off_trail_ratio(
    points_lonlat: list[tuple[float, float]],
    routes: list[tuple[tuple[float, float, float, float], list[tuple[float, float]]]],
    threshold_m: float,
) -> float:
    if not points_lonlat:
        return 0.0
    if not routes:
        return 1.0
    far = sum(
        1
        for lon, lat in points_lonlat
        if _min_distance_to_existing_m(lat, lon, routes) > threshold_m
    )
    return far / len(points_lonlat)


def _within_trail_ratio(
    points_lonlat: list[tuple[float, float]],
    routes: list[tuple[tuple[float, float, float, float], list[tuple[float, float]]]],
    threshold_m: float,
) -> float:
    if not points_lonlat or not routes:
        return 0.0
    near = sum(
        1
        for lon, lat in points_lonlat
        if _min_distance_to_existing_m(lat, lon, routes) <= threshold_m
    )
    return near / len(points_lonlat)


# ---------------------------------------------------------------------------
# Source 1: Skipped / missing OSM route relations
# ---------------------------------------------------------------------------


def _relation_display_name(tags: dict[str, str], marking: str | None) -> str:
    name = (tags.get("name:ro") or tags.get("name") or "").strip()
    if name:
        return name[:180]
    from_tag = (tags.get("from") or "").strip()
    to_tag = (tags.get("to") or "").strip()
    ref_tag = (tags.get("ref") or "").strip()
    if from_tag and to_tag:
        return f"{from_tag} – {to_tag}"[:180]
    if ref_tag and marking:
        return f"Traseu {ref_tag} ({marking})"[:180]
    if ref_tag:
        return f"Traseu {ref_tag}"[:180]
    return ""


def classify_osm_relation(
    rel: dict[str, Any],
    ways: dict[int, list[tuple[float, float]]],
    *,
    elevation_gain: float = 0.0,
) -> str:
    """Classify an OSM route relation into a skip reason or `'valid'`."""
    tags: dict[str, str] = rel.get("tags") or {}
    way_coords = [ways[wid] for wid in (rel.get("way_ids") or []) if wid in ways]
    if not way_coords:
        return "no_ways"

    all_raw = [pt for seg in way_coords for pt in seg]
    if not all_raw or any(not in_romania_bbox(lat, lon) for lon, lat in all_raw):
        return "out_of_bounds"

    raw_segments = stitch_ways(way_coords)
    main_chain = keep_main_chain(raw_segments)
    if main_chain is None:
        return "broken"

    segments_2d = [downsample_segment(seg) for seg in main_chain if len(seg) >= 2]
    if not segments_2d:
        return "broken"

    distance_m = sum(segment_distance(seg) for seg in segments_2d)
    if distance_m < MIN_DISTANCE_METERS:
        return "short"

    marking = parse_osmc_marking(tags.get("osmc:symbol"))
    if not _relation_display_name(tags, marking):
        return "unnamed"

    route_type = str(tags.get("route") or "hiking")
    if _estimate_duration_s(distance_m, elevation_gain, route_type) > MAX_DAY_HIKE_SECONDS:
        return "multi_day"

    return "valid"


def analyze_osm_relations(
    relations: Iterable[dict[str, Any]],
    ways: dict[int, list[tuple[float, float]]],
    existing_rel_ids: set[int] | None = None,
) -> tuple[list[dict[str, Any]], list[dict[str, Any]], dict[str, dict[str, int]]]:
    """Classify all OSM route relations, recording skip reasons per massif."""
    existing = existing_rel_ids or set()
    candidates: list[dict[str, Any]] = []
    rejected: list[dict[str, Any]] = []
    skip_counts_by_massif: dict[str, dict[str, int]] = {}

    for rel in relations:
        rel_id = int(rel["id"])
        tags: dict[str, str] = rel.get("tags") or {}
        way_coords = [ways[wid] for wid in (rel.get("way_ids") or []) if wid in ways]
        sample_pt = way_coords[0][0] if way_coords and way_coords[0] else None
        massif = (
            assign_massif(sample_pt[1], sample_pt[0], tags.get("name") or "")
            if sample_pt
            else "România"
        )
        reason = classify_osm_relation(rel, ways)
        if reason != "valid":
            bucket = skip_counts_by_massif.setdefault(massif, {})
            bucket[reason] = bucket.get(reason, 0) + 1
            rejected.append(
                {
                    "id": f"osm_relation_{rel_id}",
                    "rel_id": rel_id,
                    "source": "osm_relation",
                    "name": tags.get("name:ro") or tags.get("name") or f"Relation {rel_id}",
                    "massif": massif,
                    "reason": reason,
                }
            )
            continue

        if rel_id in existing:
            continue

        stitched = keep_main_chain(stitch_ways(way_coords)) or []
        flat_pts = [pt for seg in stitched for pt in downsample_segment(seg)]
        distance_m = segment_distance(flat_pts)
        marking = parse_osmc_marking(tags.get("osmc:symbol"))
        name = _relation_display_name(tags, marking)
        route_type = str(tags.get("route") or "hiking")
        category = "Biking" if route_type == "mtb" else ("Hiking" if marking else "Nemarcat")
        candidates.append(
            {
                "id": f"osm_relation_{rel_id}",
                "rel_id": rel_id,
                "source": "osm_relation",
                "name": name,
                "massif": massif,
                "marking": marking,
                "category": category,
                "route_type": route_type,
                "distance": round(distance_m, 2),
                "duration": _estimate_duration_s(distance_m, 0.0, route_type),
                "points": flat_pts,
                "tags": tags,
                "attribution": "Sursă: OpenStreetMap contributors",
            }
        )

    return candidates, rejected, skip_counts_by_massif


# ---------------------------------------------------------------------------
# Source 2: Marked OSM ways outside route relations
# ---------------------------------------------------------------------------


def is_marked_osm_way(tags: dict[str, str]) -> bool:
    if tags.get("osmc:symbol"):
        return True
    mt = str(tags.get("marked_trail") or "").strip().lower()
    if mt and mt not in ("no", "false", "0"):
        return True
    tv = str(tags.get("trail_visibility") or "").strip().lower()
    if tv and tv not in ("no", "none", "bad"):
        return True
    return False


def find_marked_way_candidates(
    ways: Iterable[dict[str, Any]],
    existing_trails: Iterable[dict[str, Any]],
    *,
    min_distance_m: float = CANDIDATE_MIN_DISTANCE_M,
    off_trail_m: float = MAPILLARY_OFF_TRAIL_DIST_M,
) -> tuple[list[dict[str, Any]], list[dict[str, Any]]]:
    """Find marked OSM ways outside any route relation (>800m, >150m from existing trails)."""
    routes = _existing_trail_routes(existing_trails)
    candidates: list[dict[str, Any]] = []
    rejected: list[dict[str, Any]] = []

    for way in ways:
        wid = int(way["id"])
        tags: dict[str, str] = way.get("tags") or {}
        if not is_marked_osm_way(tags):
            continue
        coords = [(float(p[0]), float(p[1])) for p in (way.get("coords") or [])]
        if len(coords) < 2:
            continue

        mid = coords[len(coords) // 2]
        massif = assign_massif(mid[1], mid[0], tags.get("name") or "")
        marking = parse_osmc_marking(tags.get("osmc:symbol"))
        name = (tags.get("name:ro") or tags.get("name") or "").strip() or (
            f"Potecă marcată ({marking})" if marking else f"Potecă OSM {wid}"
        )
        dist_m = segment_distance(coords)
        if dist_m <= min_distance_m:
            rejected.append(
                {
                    "id": f"osm_way_{wid}",
                    "way_id": wid,
                    "source": "osm_way",
                    "name": name,
                    "massif": massif,
                    "distance": round(dist_m, 2),
                    "reason": "too_short",
                }
            )
            continue

        off_ratio = _off_trail_ratio(coords, routes, off_trail_m)
        if off_ratio <= 0.60:
            rejected.append(
                {
                    "id": f"osm_way_{wid}",
                    "way_id": wid,
                    "source": "osm_way",
                    "name": name,
                    "massif": massif,
                    "distance": round(dist_m, 2),
                    "reason": "near_existing_trail",
                }
            )
            continue

        category = "Hiking" if marking else "Nemarcat"
        candidates.append(
            {
                "id": f"osm_way_{wid}",
                "way_id": wid,
                "source": "osm_way",
                "name": name,
                "massif": massif,
                "marking": marking,
                "category": category,
                "distance": round(dist_m, 2),
                "duration": _estimate_duration_s(dist_m, 0.0, "hiking"),
                "points": coords,
                "tags": tags,
                "attribution": "Sursă: OpenStreetMap contributors",
            }
        )
    return candidates, rejected


# ---------------------------------------------------------------------------
# Source 3: Mapillary walking sequences
# ---------------------------------------------------------------------------


def _parse_ts_seconds(raw: Any) -> float | None:
    if raw is None or isinstance(raw, bool):
        return None
    if isinstance(raw, (int, float)):
        val = float(raw)
        if not math.isfinite(val) or val <= 0:
            return None
        return val / 1000.0 if val > 1e11 else val
    text = str(raw).strip()
    if not text:
        return None
    if text.isdigit():
        return _parse_ts_seconds(int(text))
    try:
        dt = datetime.fromisoformat(text.replace("Z", "+00:00"))
        if dt.tzinfo is None:
            dt = dt.replace(tzinfo=timezone.utc)
        return dt.timestamp()
    except ValueError:
        return None


def _extract_sequence_rows(payload_or_rows: Any) -> list[dict[str, Any]]:
    if isinstance(payload_or_rows, dict):
        return list(payload_or_rows.get("data") or [])
    if isinstance(payload_or_rows, list):
        return list(payload_or_rows)
    return []


def _point_from_mly_item(item: dict[str, Any]) -> tuple[float, float] | None:
    geom = item.get("computed_geometry") or item.get("geometry") or {}
    coords = geom.get("coordinates") if isinstance(geom, dict) else None
    if isinstance(coords, (list, tuple)) and len(coords) >= 2:
        return float(coords[0]), float(coords[1])  # (lon, lat)
    if item.get("lon") is not None and item.get("lat") is not None:
        return float(item["lon"]), float(item["lat"])
    return None


def filter_mapillary_sequences(
    images: Iterable[dict[str, Any]],
    existing_trails: Iterable[dict[str, Any]],
    *,
    massif_hint: str = "",
) -> list[dict[str, Any]]:
    """Group Mapillary images into walking-pace off-trail sequence candidates."""
    routes = _existing_trail_routes(existing_trails)
    by_seq: dict[str, list[tuple[float, float, float, str]]] = {}

    for item in images:
        seq_id = str(item.get("sequence") or item.get("sequence_id") or "").strip()
        if not seq_id:
            continue
        pt = _point_from_mly_item(item)
        ts = _parse_ts_seconds(item.get("captured_at"))
        if pt is None or ts is None:
            continue
        creator = item.get("creator")
        username = (
            str(creator.get("username") or "").strip()
            if isinstance(creator, dict)
            else str(item.get("creator_username") or "")
        )
        by_seq.setdefault(seq_id, []).append((ts, pt[0], pt[1], username))

    results: list[dict[str, Any]] = []
    for seq_id, rows in by_seq.items():
        if len(rows) < MAPILLARY_MIN_IMAGES:
            continue
        rows.sort(key=lambda r: r[0])
        pts = [(r[1], r[2]) for r in rows]
        dist_m = segment_distance(pts)
        if dist_m <= CANDIDATE_MIN_DISTANCE_M:
            continue
        elapsed_s = rows[-1][0] - rows[0][0]
        if elapsed_s <= 0:
            continue
        speed_mps = dist_m / elapsed_s
        if not (MAPILLARY_MIN_SPEED_MPS <= speed_mps <= MAPILLARY_MAX_SPEED_MPS):
            continue
        if _off_trail_ratio(pts, routes, MAPILLARY_OFF_TRAIL_DIST_M) <= MAPILLARY_MIN_OFF_TRAIL_RATIO:
            continue

        mid = pts[len(pts) // 2]
        massif = assign_massif(mid[1], mid[0], massif_hint)
        creator_name = next((r[3] for r in rows if r[3]), "")
        results.append(
            {
                "id": f"mapillary_{seq_id}",
                "sequence_id": seq_id,
                "source": "mapillary_sequence",
                "name": f"Potecă {massif} (Mapillary {seq_id[:8]})",
                "subtitle": "Nemarcat, după o filmare Mapillary",
                "massif": massif,
                "category": "Nemarcat",
                "distance": round(dist_m, 2),
                "duration": _estimate_duration_s(dist_m, 0.0, "hiking"),
                "speed_mps": round(speed_mps, 3),
                "image_count": len(rows),
                "creator_username": creator_name,
                "points": pts,
                "attribution": MAPILLARY_NOTICE,
            }
        )
    return results


def scan_mapillary_sequences(
    client: MapillaryClient,
    *,
    bbox: tuple[float, float, float, float],
    existing_trails: Iterable[dict[str, Any]],
    cell_deg: float = 0.04,
    limit: int = 2000,
    massif_hint: str = "",
) -> list[dict[str, Any]]:
    """Scan a massif bbox `(min_lat, min_lon, max_lat, max_lon)` in `0.04°` cells with `limit=2000`."""
    min_lat, min_lon, max_lat, max_lon = bbox
    collected: dict[str, dict[str, Any]] = {}

    lat = min_lat
    while lat < max_lat - 1e-9:
        next_lat = min(max_lat, lat + cell_deg)
        lon = min_lon
        while lon < max_lon - 1e-9:
            next_lon = min(max_lon, lon + cell_deg)
            bbox_str = f"{lon:.6f},{lat:.6f},{next_lon:.6f},{next_lat:.6f}"
            qs = urllib.parse.urlencode(
                {"bbox": bbox_str, "fields": MAPILLARY_SEQ_FIELDS, "limit": str(limit)}
            )
            payload = client._get_json(f"https://graph.mapillary.com/images?{qs}")
            for item in _extract_sequence_rows(payload):
                iid = str(item.get("id") or "")
                if iid:
                    collected[iid] = item
            lon = next_lon
        lat = next_lat

    return filter_mapillary_sequences(
        collected.values(), existing_trails, massif_hint=massif_hint
    )


# ---------------------------------------------------------------------------
# Automatic validation checks (all sources + Mapillary OSM snapping)
# ---------------------------------------------------------------------------


def _snap_mapillary_to_osm_ways(
    points_lonlat: list[tuple[float, float]],
    osm_ways: Iterable[dict[str, Any]],
) -> tuple[bool, list[tuple[float, float]] | None]:
    public_ways: list[dict[str, Any]] = []
    for way in osm_ways:
        tags = way.get("tags") or {}
        if str(tags.get("highway") or "").strip().lower() not in ALLOWED_HIGHWAY_TYPES:
            continue
        if str(tags.get("access") or "").strip().lower() in BLOCKED_ACCESS_VALUES:
            continue
        coords = [(float(p[0]), float(p[1])) for p in (way.get("coords") or [])]
        if len(coords) >= 2:
            public_ways.append(
                {
                    "id": way.get("id"),
                    "coords": coords,
                    "route_latlon": [(c[1], c[0]) for c in coords],
                }
            )

    if not public_ways or len(points_lonlat) < 2:
        return False, None

    total_len = 0.0
    matched_len = 0.0
    by_way_len: dict[int, float] = {}

    for idx in range(len(points_lonlat) - 1):
        p1 = points_lonlat[idx]
        p2 = points_lonlat[idx + 1]
        seg_len = haversine_m(p1[1], p1[0], p2[1], p2[0])
        if seg_len <= 0:
            continue
        total_len += seg_len
        mid_lat = 0.5 * (p1[1] + p2[1])
        mid_lon = 0.5 * (p1[0] + p2[0])
        best_way_idx: int | None = None
        best_dist = MAPILLARY_WAY_SNAP_DIST_M + 1.0
        for w_idx, w in enumerate(public_ways):
            d = distance_to_route_m(mid_lat, mid_lon, w["route_latlon"])
            if d < best_dist:
                best_dist = d
                best_way_idx = w_idx
        if best_way_idx is not None and best_dist <= MAPILLARY_WAY_SNAP_DIST_M:
            matched_len += seg_len
            by_way_len[best_way_idx] = by_way_len.get(best_way_idx, 0.0) + seg_len

    if total_len <= 0 or (matched_len / total_len) < MAPILLARY_WAY_MIN_COVERAGE:
        return False, None

    matched_way_indices = sorted(by_way_len, key=by_way_len.__getitem__, reverse=True)
    if len(matched_way_indices) == 1:
        return True, list(public_ways[matched_way_indices[0]]["coords"])
    stitched = stitch_ways([public_ways[i]["coords"] for i in matched_way_indices])
    main = keep_main_chain(stitched)
    if not main:
        return True, list(public_ways[matched_way_indices[0]]["coords"])
    return True, [pt for seg in main for pt in seg]


def validate_candidate(
    candidate: dict[str, Any],
    *,
    existing_trails: Iterable[dict[str, Any]],
    protected_zones: Iterable[dict[str, Any]] = (),
    osm_ways: Iterable[dict[str, Any]] = (),
) -> tuple[bool, str, dict[str, Any] | None]:
    """Run all automatic publication checks on a candidate trail."""
    pts = [(float(p[0]), float(p[1])) for p in (candidate.get("points") or [])]
    if len(pts) < 2:
        return False, "no_geometry", None

    if any(not in_romania_bbox(lat, lon) for lon, lat in pts):
        return False, "out_of_bounds", None

    dist_m = segment_distance(pts)
    if dist_m < CANDIDATE_MIN_DISTANCE_M:
        return False, "too_short", None
    if dist_m > CANDIDATE_MAX_DISTANCE_M:
        return False, "too_long", None

    duration_s = int(candidate.get("duration") or _estimate_duration_s(dist_m))
    if duration_s > MAX_DAY_HIKE_SECONDS:
        return False, "multi_day", None

    routes = _existing_trail_routes(existing_trails)
    if _within_trail_ratio(pts, routes, DUPLICATE_RADIUS_M) >= DUPLICATE_MAX_RATIO:
        return False, "duplicate_existing", None

    strict_rings = [
        z["ring"]
        for z in protected_zones
        if str(z.get("protect_class") or "").strip().lower() in STRICT_PROTECT_CLASSES
        and z.get("ring")
    ]
    for lon, lat in pts:
        if any(point_in_polygon(lat, lon, ring) for ring in strict_rings):
            return False, "strict_protected_zone", None

    updated = dict(candidate)
    if candidate.get("source") == "mapillary_sequence":
        snapped_ok, snapped_pts = _snap_mapillary_to_osm_ways(pts, osm_ways)
        if not snapped_ok or not snapped_pts:
            return False, "no_public_osm_way", None
        updated["points"] = snapped_pts
        updated["distance"] = round(segment_distance(snapped_pts), 2)
        updated["duration"] = _estimate_duration_s(updated["distance"])

    return True, "ok", updated


# ---------------------------------------------------------------------------
# Dry-run outputs: candidates.json, rejected.json, report.html (with inline SVG)
# ---------------------------------------------------------------------------


def _render_svg_map(candidates: list[dict[str, Any]]) -> str:
    width, height = 760, 480
    pad = 24
    span_lon = RO_LON_MAX - RO_LON_MIN
    span_lat = RO_LAT_MAX - RO_LAT_MIN

    def _proj(lon: float, lat: float) -> tuple[float, float]:
        x = pad + ((lon - RO_LON_MIN) / span_lon) * (width - 2 * pad)
        y = height - pad - ((lat - RO_LAT_MIN) / span_lat) * (height - 2 * pad)
        return round(x, 1), round(y, 1)

    color_map = {
        "osm_relation": "#16a34a",
        "osm_way": "#2563eb",
        "mapillary_sequence": "#d97706",
    }
    polylines: list[str] = []
    for c in candidates:
        pts = c.get("points") or []
        if len(pts) < 2:
            continue
        coords_attr = " ".join(f"{x},{y}" for x, y in (_proj(p[0], p[1]) for p in pts))
        color = color_map.get(str(c.get("source") or ""), "#374151")
        label = html.escape(str(c.get("name") or c.get("id") or ""))
        polylines.append(
            f'<polyline fill="none" stroke="{color}" stroke-width="2" '
            f'points="{coords_attr}"><title>{label}</title></polyline>'
        )

    return (
        f'<svg viewBox="0 0 {width} {height}" width="{width}" height="{height}" '
        f'style="border:1px solid #d1d5db;background:#f8fafc;border-radius:8px">'
        f'<rect x="{pad}" y="{pad}" width="{width - 2 * pad}" height="{height - 2 * pad}" '
        f'fill="none" stroke="#cbd5e1" stroke-dasharray="4 4" />'
        f'{"".join(polylines)}'
        f"</svg>"
    )


def write_dry_run_outputs(
    out_dir: Path | str,
    *,
    candidates: list[dict[str, Any]],
    rejected: list[dict[str, Any]],
    skip_counts_by_massif: dict[str, dict[str, int]] | None = None,
) -> Path:
    """Write `candidates.json`, `rejected.json`, and `report.html` into `out_dir`."""
    target_dir = Path(out_dir)
    target_dir.mkdir(parents=True, exist_ok=True)
    write_text_atomic(
        target_dir / "candidates.json",
        json.dumps(candidates, ensure_ascii=False, indent=2),
    )
    write_text_atomic(
        target_dir / "rejected.json",
        json.dumps(rejected, ensure_ascii=False, indent=2),
    )

    by_source: dict[str, int] = {}
    by_massif: dict[str, int] = {}
    for c in candidates:
        src = str(c.get("source") or "unknown")
        by_source[src] = by_source.get(src, 0) + 1
        msf = str(c.get("massif") or "România")
        by_massif[msf] = by_massif.get(msf, 0) + 1

    src_rows = "".join(
        f"<tr><td>{html.escape(k)}</td><td>{v}</td></tr>"
        for k, v in sorted(by_source.items())
    )
    massif_rows = "".join(
        f"<tr><td>{html.escape(k)}</td><td>{v}</td></tr>"
        for k, v in sorted(by_massif.items())
    )
    skip_rows = "".join(
        f"<tr><td>{html.escape(m)}</td><td>{html.escape(json.dumps(counts, ensure_ascii=False))}</td></tr>"
        for m, counts in sorted((skip_counts_by_massif or {}).items())
    )

    report_html = f"""<!DOCTYPE html>
<html lang="ro">
<head><meta charset="utf-8"><title>hiiko — Missing Trails Dry-Run Report</title>
<style>
body {{ font-family: system-ui, sans-serif; margin: 24px; color: #1f2937; }}
table {{ border-collapse: collapse; margin: 12px 0 24px; }}
th, td {{ border: 1px solid #d1d5db; padding: 6px 10px; text-align: left; }}
</style></head>
<body>
<h1>hiiko — Missing Trails Dry-Run Report</h1>
<p>Passing candidates: <strong>{len(candidates)}</strong> | Rejected: <strong>{len(rejected)}</strong></p>
<h2>Candidates by source</h2>
<table><tr><th>Source</th><th>Count</th></tr>{src_rows}</table>
<h2>Candidates by massif</h2>
<table><tr><th>Massif</th><th>Count</th></tr>{massif_rows}</table>
<h2>Skipped OSM relations by massif</h2>
<table><tr><th>Massif</th><th>Skip counts</th></tr>{skip_rows}</table>
<h2>Candidate map (Romania bbox)</h2>
{_render_svg_map(candidates)}
</body></html>
"""
    report_path = target_dir / "report.html"
    write_text_atomic(report_path, report_html)
    return report_path


# ---------------------------------------------------------------------------
# PocketBase apply + batch unpublish
# ---------------------------------------------------------------------------


def unpublish_batch(
    rows: Iterable[dict[str, Any]],
    *,
    batch_id: str,
    apply: bool,
    patch_fn: Callable[[str], Any] | None = None,
    log_dir: Path | str = ".",
    now_utc: datetime | None = None,
) -> list[dict[str, Any]]:
    """List (dry-run) or unpublish (`--apply`) trails belonging to `import_batch == batch_id`."""
    targets = [
        row
        for row in rows
        if row.get("public") is True and str(row.get("import_batch") or "") == batch_id
    ]
    if not apply:
        for row in targets:
            print(f"{row['id']} | {row.get('name', '')} | {batch_id}")
        print(f"[Dry-run] {len(targets)} trails match import_batch={batch_id!r} (pass --apply to unpublish).")
        return targets

    if patch_fn is None:
        raise ValueError("patch_fn is required when apply=True")
    now = now_utc or datetime.now(timezone.utc)
    log_handle = open_revert_log(Path(log_dir), now)
    with log_handle as log:
        apply_unpublish(targets, patch_fn, log)
    print(f"[Applied] Unpublished {len(targets)} trails from batch {batch_id!r}; log={log_handle.name}")
    return targets


def publish_candidates(
    candidates: Iterable[dict[str, Any]],
    *,
    pb_url: str,
    token: str,
    actor_id: str,
    dem_dir: Path,
    import_batch: str = "",
) -> int:
    """Enrich candidates with DEM elevation and publish them to PocketBase."""
    cand_list = list(candidates)
    if not cand_list:
        return 0
    dem = DemTileCache(dem_dir)
    tiles: set[tuple[int, int]] = {
        (int(math.floor(lat)), int(math.floor(lon)))
        for c in cand_list
        for lon, lat in (c.get("points") or [])
    }
    dem.ensure_tiles(tiles)

    categories = fetch_categories(pb_url, token)
    tag_map = ensure_tags(pb_url, token, {"România"})
    date_prefix = datetime.now(timezone.utc).strftime("%Y-%m-%d")
    published = 0

    for c in cand_list:
        pts = [(float(p[0]), float(p[1])) for p in c["points"]]
        segments, ele = enrich_segments_with_elevation([pts], dem)
        dist_m = segment_distance(pts)
        src = str(c["source"])
        batch_val = import_batch or f"{date_prefix}_{src}"
        cat_name = str(c.get("category") or "Nemarcat")
        cat_id = categories.get(cat_name) or categories.get("Hiking") or ""
        desc_parts = [f"<p>{html.escape(str(c.get('subtitle') or c['name']))}</p>"]
        if c.get("attribution"):
            desc_parts.append(f"<p><small>{html.escape(str(c['attribution']))}</small></p>")
        if src == "osm_relation" and c.get("rel_id"):
            desc_parts.append(f"<p><small>osm:relation:{c['rel_id']}</small></p>")

        lats = [p[1] for p in pts]
        lons = [p[0] for p in pts]
        rec = {
            "name": c["name"],
            "description": "\n".join(desc_parts),
            "location": c.get("massif") or "România",
            "distance": round(dist_m, 2),
            "elevation_gain": int(ele["elevation_gain"]),
            "elevation_loss": int(ele["elevation_loss"]),
            "duration": int(c.get("duration") or _estimate_duration_s(dist_m, ele["elevation_gain"])),
            "difficulty": "moderate" if dist_m >= 5000 else "easy",
            "category": cat_name,
            "tags": ["România"],
            "lat": round(pts[0][1], 6),
            "lon": round(pts[0][0], 6),
            "min_lat": round(min(lats), 6),
            "max_lat": round(max(lats), 6),
            "min_lon": round(min(lons), 6),
            "max_lon": round(max(lons), 6),
        }
        fields = build_trail_multipart_fields(
            rec, actor_id=actor_id, cat_id=cat_id, tag_map=tag_map
        )
        fields.append(("source", src))
        fields.append(("import_batch", batch_val))
        gpx_xml = build_gpx_xml(c["name"], f"{src} | {batch_val}", segments)
        multipart_save_trail(
            pb_url,
            token,
            fields,
            f"{c['id']}.gpx",
            gpx_xml.encode("utf-8"),
        )
        published += 1
    return published


# ---------------------------------------------------------------------------
# OSM PBF collectors + CLI
# ---------------------------------------------------------------------------


class _PbfPass1(_SimpleHandlerBase):
    def __init__(self) -> None:
        super().__init__()
        self.relations: list[dict[str, Any]] = []
        self.relation_way_ids: set[int] = set()
        self.strict_protected_rel_ways: list[tuple[str, list[int]]] = []

    def relation(self, r: Any) -> None:
        tags = {t.k: t.v for t in r.tags}
        if tags.get("type") == "route" and tags.get("route") in ("hiking", "foot", "mtb"):
            wids = [
                int(m.ref)
                for m in r.members
                if m.type == "w" and m.role not in IGNORED_MEMBER_ROLES
            ]
            if wids:
                self.relations.append({"id": int(r.id), "tags": tags, "way_ids": wids})
                self.relation_way_ids.update(wids)
        elif (
            tags.get("boundary") == "protected_area"
            and str(tags.get("protect_class") or "").strip().lower() in STRICT_PROTECT_CLASSES
        ):
            wids = [int(m.ref) for m in r.members if m.type == "w"]
            if wids:
                self.strict_protected_rel_ways.append(
                    (str(tags.get("protect_class") or "").strip().lower(), wids)
                )


class _PbfPass2(_SimpleHandlerBase):
    def __init__(self, needed_ways: set[int]) -> None:
        super().__init__()
        self.needed_ways = needed_ways
        self.ways_by_id: dict[int, list[tuple[float, float]]] = {}
        self.marked_ways: list[dict[str, Any]] = []
        self.path_ways: list[dict[str, Any]] = []
        self.protected_zones: list[dict[str, Any]] = []

    def way(self, w: Any) -> None:
        wid = int(w.id)
        tags = {t.k: t.v for t in w.tags} if w.tags else {}
        is_marked = wid not in self.needed_ways and is_marked_osm_way(tags)
        is_path = str(tags.get("highway") or "").strip().lower() in ALLOWED_HIGHWAY_TYPES
        is_prot = (
            tags.get("boundary") == "protected_area"
            and str(tags.get("protect_class") or "").strip().lower() in STRICT_PROTECT_CLASSES
        )
        if wid not in self.needed_ways and not is_marked and not is_path and not is_prot:
            return
        coords = [
            (float(n.lon), float(n.lat))
            for n in w.nodes
            if n.location.valid() and in_romania_bbox(n.lat, n.lon)
        ]
        if len(coords) < 2:
            return
        if wid in self.needed_ways:
            self.ways_by_id[wid] = coords
        if is_marked:
            self.marked_ways.append({"id": wid, "tags": tags, "coords": coords})
        if is_path:
            self.path_ways.append({"id": wid, "tags": tags, "coords": coords})
        if is_prot and len(coords) >= 3:
            self.protected_zones.append(
                {
                    "protect_class": str(tags.get("protect_class") or "").strip().lower(),
                    "ring": coords,
                }
            )


def parse_args(argv: list[str] | None = None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Find missing Romanian trails from OSM and Mapillary."
    )
    parser.add_argument("--dry-run", action="store_true", help="Dry-run mode (default)")
    parser.add_argument("--apply", action="store_true", help="Publish passing candidates / apply unpublish")
    parser.add_argument("--unpublish-batch", default="", help="Unpublish trails matching import_batch")
    parser.add_argument("--pbf", default="", help="Path to romania-latest.osm.pbf")
    parser.add_argument("--existing-trails", default="", help="JSON file of existing trails")
    parser.add_argument("--out-dir", default="out/missing_trails", help="Dry-run output directory")
    parser.add_argument("--dem-dir", default="out/dem", help="DEM .hgt cache directory")
    parser.add_argument("--pb-url", default="http://127.0.0.1:8090", help="PocketBase URL")
    parser.add_argument("--secret-file", default="", help="Curator secret file")
    parser.add_argument("--massif", default="", help="Filter Mapillary scan to one massif")
    parser.add_argument("--enable-mapillary", action="store_true", help="Scan Mapillary sequences")
    parser.add_argument("--import-batch", default="", help="Override import_batch value on --apply")
    return parser.parse_args(argv)


def main() -> None:
    args = parse_args()

    if args.unpublish_batch:
        if not args.secret_file:
            raise RuntimeError("--unpublish-batch requires --secret-file")
        secret = Path(args.secret_file).read_text(encoding="utf-8").strip()
        auth = pb_auth_with_password(args.pb_url, "trasee@skillfy.ro", secret)
        token = str(auth["token"])
        rows: list[dict[str, Any]] = []
        page = 1
        fq = urllib.parse.quote(f'import_batch="{args.unpublish_batch}"&&public=true')
        while True:
            res = pb_json_request(
                args.pb_url,
                "GET",
                f"/api/collections/trails/records?perPage=500&page={page}&filter={fq}&fields=id,name,import_batch,public",
                token=token,
            )
            rows.extend(res.get("items") or [])
            if page >= int(res.get("totalPages") or 1):
                break
            page += 1
        unpublish_batch(
            rows,
            batch_id=args.unpublish_batch,
            apply=args.apply,
            patch_fn=lambda tid: pb_json_request(
                args.pb_url,
                "PATCH",
                f"/api/collections/trails/records/{tid}",
                {"public": False},
                token=token,
            ),
        )
        return

    existing_trails: list[dict[str, Any]] = []
    if args.existing_trails:
        raw_ex = json.loads(Path(args.existing_trails).read_text(encoding="utf-8"))
        existing_trails = raw_ex.get("items", raw_ex) if isinstance(raw_ex, dict) else list(raw_ex)

    raw_candidates: list[dict[str, Any]] = []
    rejected: list[dict[str, Any]] = []
    skip_counts: dict[str, dict[str, int]] = {}
    protected_zones: list[dict[str, Any]] = []
    path_ways: list[dict[str, Any]] = []

    if args.pbf:
        if osmium is None:
            raise RuntimeError("pyosmium ('osmium') is required to read --pbf")
        p1 = _PbfPass1()
        p1.apply_file(args.pbf)
        needed = set(p1.relation_way_ids)
        for _, wids in p1.strict_protected_rel_ways:
            needed.update(wids)
        p2 = _PbfPass2(needed)
        p2.apply_file(args.pbf, locations=True, idx="flex_mem")

        rel_cands, rel_rej, skip_counts = analyze_osm_relations(p1.relations, p2.ways_by_id)
        way_cands, way_rej = find_marked_way_candidates(p2.marked_ways, existing_trails)
        raw_candidates.extend(rel_cands)
        raw_candidates.extend(way_cands)
        rejected.extend(rel_rej)
        rejected.extend(way_rej)
        protected_zones = list(p2.protected_zones)
        for pclass, wids in p1.strict_protected_rel_ways:
            rel_ways = [p2.ways_by_id[wid] for wid in wids if wid in p2.ways_by_id]
            for ring in stitch_ways(rel_ways):
                if len(ring) >= 3:
                    protected_zones.append({"protect_class": pclass, "ring": ring})
        path_ways = p2.path_ways

    if args.enable_mapillary:
        mly_token = check_source_key("mapillary", "MAPILLARY_TOKEN")
        if mly_token:
            client = MapillaryClient(mly_token)
            targets = (
                {args.massif: MASSIF_BBOXES[args.massif]}
                if args.massif and args.massif in MASSIF_BBOXES
                else MASSIF_BBOXES
            )
            for massif_name, bbox in targets.items():
                try:
                    raw_candidates.extend(
                        scan_mapillary_sequences(
                            client,
                            bbox=bbox,
                            existing_trails=existing_trails,
                            massif_hint=massif_name,
                        )
                    )
                except MapillaryRateLimitError:
                    print("[Mapillary] Stopped scan on HTTP 429 rate limit.", file=sys.stderr)
                    break

    passed: list[dict[str, Any]] = []
    for cand in raw_candidates:
        ok, reason, checked = validate_candidate(
            cand,
            existing_trails=existing_trails,
            protected_zones=protected_zones,
            osm_ways=path_ways,
        )
        if ok and checked is not None:
            passed.append(checked)
        else:
            rejected.append({**cand, "reason": reason})

    out_dir = Path(args.out_dir)
    report_path = write_dry_run_outputs(
        out_dir,
        candidates=passed,
        rejected=rejected,
        skip_counts_by_massif=skip_counts,
    )
    print(f"[Dry-run] Passing={len(passed)} Rejected={len(rejected)} Report={report_path}")

    if args.apply:
        if not args.secret_file:
            raise RuntimeError("--apply requires --secret-file")
        token, _, actor_id = ensure_curator_account(args.pb_url, Path(args.secret_file))
        published = publish_candidates(
            passed,
            pb_url=args.pb_url,
            token=token,
            actor_id=actor_id,
            dem_dir=Path(args.dem_dir),
            import_batch=args.import_batch,
        )
        print(f"[Applied] Published {published} trails to {args.pb_url}")


if __name__ == "__main__":
    main()
