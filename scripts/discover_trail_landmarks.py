#!/usr/bin/env python3
"""Stage 1: Discover concrete Romanian tourist landmarks along every cleaned trail & Via Ferrata.

Builds an indexed Romania landmark gazetteer (4,633 local peaks/passes + cached Overpass
waterfalls, caves, gorges, natural arches, fortresses/castles/ruins, monasteries, alpine huts,
and viewpoints), merges repaired trail names/locations from `cleanup_plan.json`, matches
nearby POIs along each trail route, and writes `/tmp/hiiko_clean_trails_with_landmarks.json` +
`/tmp/hiiko_trail_landmarks_summary.csv`.
"""

from __future__ import annotations

import argparse
from collections import Counter
import csv
import json
import math
from pathlib import Path
import re
import sys
import time
from typing import Any, Callable, Sequence
import urllib.parse
import urllib.request
import xml.etree.ElementTree as ET

SCRIPTS_DIR = Path(__file__).resolve().parent
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

from _geo_io import fold_diacritics, haversine_m, make_ssl_context, write_text_atomic  # noqa: E402
from photo_match import (  # noqa: E402
    PeakIndex,
    decode_trail_polyline,
    extract_trail_objectives,
    load_peaks,
)
from romania_geo import point_in_romania  # noqa: E402

_SSL_CONTEXT = make_ssl_context()
OVERPASS_ENDPOINTS: tuple[str, ...] = (
    "https://overpass.openstreetmap.fr/api/interpreter",
    "https://overpass-api.de/api/interpreter",
    "https://overpass.kumi.systems/api/interpreter",
)
PLACEHOLDER_SUBSTR = "placeholder"

WIKIDATA_SPARQL_ENDPOINT = "https://query.wikidata.org/sparql"

# Fast Wikidata SPARQL queries for Romanian natural & heritage tourist POIs
WIKIDATA_POI_QUERIES: tuple[tuple[str, str], ...] = (
    (
        "wikidata_natural",
        """SELECT DISTINCT ?itemLabel ?coord ?kind WHERE {
          ?item wdt:P17 wd:Q218 ; wdt:P625 ?coord .
          { ?item wdt:P31/wdt:P279* wd:Q34038 . BIND("waterfall" AS ?kind) } UNION
          { ?item wdt:P31/wdt:P279* wd:Q35509 . BIND("cave" AS ?kind) } UNION
          { ?item wdt:P31/wdt:P279* wd:Q150784 . BIND("gorge" AS ?kind) } UNION
          { ?item wdt:P31/wdt:P279* wd:Q23397 . BIND("lake" AS ?kind) } UNION
          { ?item wdt:P31/wdt:P279* wd:Q182676 . BIND("cabin" AS ?kind) } UNION
          { ?item wdt:P31/wdt:P279* wd:Q46169 . BIND("nature_reserve" AS ?kind) }
          SERVICE wikibase:label { bd:serviceParam wikibase:language "ro,en". }
        }""",
    ),
    (
        "wikidata_heritage",
        """SELECT DISTINCT ?itemLabel ?coord ?kind WHERE {
          ?item wdt:P17 wd:Q218 ; wdt:P625 ?coord .
          { ?item wdt:P31/wdt:P279* wd:Q23413 . BIND("landmark" AS ?kind) } UNION
          { ?item wdt:P31/wdt:P279* wd:Q44613 . BIND("landmark" AS ?kind) } UNION
          { ?item wdt:P31/wdt:P279* wd:Q57821 . BIND("landmark" AS ?kind) } UNION
          { ?item wdt:P31/wdt:P279* wd:Q1785071 . BIND("landmark" AS ?kind) }
          SERVICE wikibase:label { bd:serviceParam wikibase:language "ro,en". }
        }""",
    ),
)

_KIND_DEFAULT_PRIORITY: dict[str, int] = {
    "waterfall": 1,
    "cave": 1,
    "gorge": 1,
    "rock_formation": 1,
    "lake": 1,
    "landmark": 2,
    "nature_reserve": 2,
    "peak": 3,
    "saddle": 3,
    "cabin": 4,
    "viewpoint": 4,
}
OVERPASS_POI_QUERIES: tuple[tuple[str, str], ...] = (
    (
        "natural_wonders",
        '[out:json][timeout:25];('
        'node["waterway"="waterfall"]["name"](43.6,20.2,48.3,29.7);'
        'node["natural"="cave_entrance"]["name"](43.6,20.2,48.3,29.7);'
        'way["natural"="gorge"]["name"](43.6,20.2,48.3,29.7);'
        'node["natural"="arch"]["name"](43.6,20.2,48.3,29.7);'
        ');out center tags;',
    ),
    (
        "heritage_and_monasteries",
        '[out:json][timeout:25];('
        'nwr["historic"~"^(castle|fort|ruins|monastery)$"]["name"](43.6,20.2,48.3,29.7);'
        'nwr["amenity"="monastery"]["name"](43.6,20.2,48.3,29.7);'
        ');out center tags;',
    ),
    (
        "huts_and_viewpoints",
        '[out:json][timeout:25];('
        'node["tourism"="viewpoint"]["name"](43.6,20.2,48.3,29.7);'
        'nwr["tourism"~"^(alpine_hut|wilderness_hut)$"]["name"](43.6,20.2,48.3,29.7);'
        ');out center tags;',
    ),
)


def is_placeholder_photo(filename: str | None) -> bool:
    s = str(filename or "").strip().lower()
    return (not s) or (PLACEHOLDER_SUBSTR in s) or s.endswith(".svg")


def _encode_polyline(pts_latlon: Sequence[tuple[float, float]]) -> str:
    out: list[str] = []
    prev_lat = prev_lon = 0
    for lat, lon in pts_latlon:
        ilat = int(round(lat * 1e5))
        ilon = int(round(lon * 1e5))
        for val in (ilat - prev_lat, ilon - prev_lon):
            v = ~(val << 1) if val < 0 else (val << 1)
            while v >= 0x20:
                out.append(chr((0x20 | (v & 0x1F)) + 63))
                v >>= 5
            out.append(chr(v + 63))
        prev_lat, prev_lon = ilat, ilon
    return "".join(out)


def parse_gpx_points(gpx_path: Path) -> list[tuple[float, float]]:
    """Extract (lat, lon) trackpoints from a GPX 1.1 file."""
    if not gpx_path.exists():
        return []
    root = ET.fromstring(gpx_path.read_text(encoding="utf-8"))
    pts: list[tuple[float, float]] = []
    for elem in root.iter():
        if elem.tag.endswith("trkpt"):
            lat = elem.attrib.get("lat")
            lon = elem.attrib.get("lon")
            if lat is not None and lon is not None:
                pts.append((float(lat), float(lon)))
    return pts


def _parse_wkt_point(wkt: str) -> tuple[float, float] | None:
    m = re.match(r"Point\(\s*([-+]?\d+(?:\.\d+)?)\s+([-+]?\d+(?:\.\d+)?)\s*\)", str(wkt or "").strip())
    if not m:
        return None
    lon, lat = float(m.group(1)), float(m.group(2))
    return lat, lon


def _default_wikidata_get(sparql: str) -> dict[str, Any]:
    url = f"{WIKIDATA_SPARQL_ENDPOINT}?{urllib.parse.urlencode({'query': sparql, 'format': 'json'})}"
    req = urllib.request.Request(
        url,
        headers={
            "User-Agent": "hiiko-landmarks/1.0 (https://trasee.skillfy.ro)",
            "Accept": "application/sparql-results+json",
        },
    )
    with urllib.request.urlopen(req, timeout=30, context=_SSL_CONTEXT) as resp:
        return json.loads(resp.read().decode("utf-8", errors="replace"))


def _default_overpass_post(query: str) -> dict[str, Any]:
    encoded = urllib.parse.urlencode({"data": query}).encode("utf-8")
    last_err: Exception | None = None
    for ep in OVERPASS_ENDPOINTS:
        try:
            req = urllib.request.Request(
                ep,
                data=encoded,
                headers={"User-Agent": "hiiko-landmarks/1.0"},
                method="POST",
            )
            with urllib.request.urlopen(req, timeout=12, context=_SSL_CONTEXT) as resp:
                return json.loads(resp.read().decode("utf-8", errors="replace"))
        except Exception as exc:  # noqa: BLE001
            last_err = exc
            time.sleep(0.5)
    raise RuntimeError(f"Overpass POI query failed: {last_err}")


def _classify_osm_poi(tags: dict[str, str]) -> tuple[int, str] | None:
    if tags.get("waterway") == "waterfall":
        return 1, "waterfall"
    if tags.get("natural") == "cave_entrance":
        return 1, "cave"
    if tags.get("natural") == "gorge":
        return 1, "gorge"
    if tags.get("natural") == "arch":
        return 1, "rock_formation"
    if tags.get("amenity") == "monastery" or tags.get("historic") == "monastery":
        return 2, "landmark"
    if tags.get("historic") in ("castle", "fort", "ruins"):
        return 2, "landmark"
    if tags.get("tourism") in ("alpine_hut", "wilderness_hut"):
        return 4, "cabin"
    if tags.get("tourism") == "viewpoint":
        return 4, "viewpoint"
    return None


def _clean_poi_display_name(name: str, kind: str) -> str:
    raw = str(name or "").strip()
    folded = fold_diacritics(raw, normalize_whitespace=True)
    if kind == "peak" and not re.match(
        r"^(vf|varf\w*|piatra|munte\w*|colt\w*|omu|babele|caraiman|fereastra|saua)\b",
        folded,
    ):
        return f"Vf. {raw}"
    return raw


def build_or_load_gazetteer(
    cache_dir: Path,
    peaks: PeakIndex,
    *,
    post_fn: Callable[[str], dict[str, Any]] | None = None,
    wikidata_get_fn: Callable[[str], dict[str, Any]] | None = None,
    skip_overpass: bool = False,
) -> list[dict[str, Any]]:
    """Combine local peaks/passes with cached Wikidata + OSM Romania tourist POIs."""
    cache_dir.mkdir(parents=True, exist_ok=True)
    osm_cache = cache_dir / "ro_landmarks_osm.json"

    osm_pois: list[dict[str, Any]] = []
    if osm_cache.exists():
        osm_pois = json.loads(osm_cache.read_text(encoding="utf-8"))
    elif not skip_overpass:
        seen_osm: set[tuple[str, str]] = set()
        wd_caller = wikidata_get_fn or _default_wikidata_get
        for qname, sparql in WIKIDATA_POI_QUERIES:
            print(f"[Landmarks] Querying Wikidata Romania POIs: {qname}...")
            try:
                payload = wd_caller(sparql)
                for row in (payload.get("results") or {}).get("bindings") or []:
                    nm = str((row.get("itemLabel") or {}).get("value") or "").strip()
                    if len(nm) < 3 or re.fullmatch(r"Q\d+", nm):
                        continue
                    pt = _parse_wkt_point((row.get("coord") or {}).get("value") or "")
                    if pt is None:
                        continue
                    flat, flon = pt
                    if not point_in_romania(flat, flon):
                        continue
                    kind = str((row.get("kind") or {}).get("value") or "landmark").strip()
                    prio = _KIND_DEFAULT_PRIORITY.get(kind, 2)
                    key = (fold_diacritics(nm, normalize_whitespace=True), kind)
                    if key in seen_osm:
                        continue
                    seen_osm.add(key)
                    osm_pois.append(
                        {
                            "name": nm,
                            "kind": kind,
                            "priority": prio,
                            "lat": round(flat, 5),
                            "lon": round(flon, 5),
                            "source": "wikidata",
                        }
                    )
            except Exception as exc:  # noqa: BLE001
                print(f"  ! [landmarks-wikidata-warn] {qname}: {exc}", file=sys.stderr)

        caller = post_fn or _default_overpass_post
        for qname, query in OVERPASS_POI_QUERIES:
            print(f"[Landmarks] Querying Overpass Romania POIs: {qname}...")
            try:
                payload = caller(query)
                for el in payload.get("elements") or []:
                    tags = el.get("tags") or {}
                    nm = str(tags.get("name:ro") or tags.get("name") or "").strip()
                    if len(nm) < 3:
                        continue
                    lat = el.get("lat") if el.get("lat") is not None else (el.get("center") or {}).get("lat")
                    lon = el.get("lon") if el.get("lon") is not None else (el.get("center") or {}).get("lon")
                    if lat is None or lon is None:
                        continue
                    flat, flon = float(lat), float(lon)
                    if not point_in_romania(flat, flon):
                        continue
                    classified = _classify_osm_poi(tags)
                    if classified is None:
                        continue
                    prio, kind = classified
                    key = (fold_diacritics(nm, normalize_whitespace=True), kind)
                    if key in seen_osm:
                        continue
                    seen_osm.add(key)
                    osm_pois.append(
                        {
                            "name": nm,
                            "kind": kind,
                            "priority": prio,
                            "lat": round(flat, 5),
                            "lon": round(flon, 5),
                            "source": f"osm:{el.get('type')}:{el.get('id')}",
                        }
                    )
            except Exception as exc:  # noqa: BLE001
                print(f"  ! [landmarks-overpass-warn] {qname}: {exc}", file=sys.stderr)
                if post_fn is None:
                    print("  ! [landmarks-overpass-skip] Overpass unavailable; keeping Wikidata + local peaks.", file=sys.stderr)
                    break
        write_text_atomic(osm_cache, json.dumps(osm_pois, ensure_ascii=False))
        print(f"[Landmarks] Cached {len(osm_pois)} verified Romanian POIs -> {osm_cache}")

    all_pois: list[dict[str, Any]] = list(osm_pois)
    for pk in peaks._entries:
        all_pois.append(
            {
                "name": _clean_poi_display_name(pk.name, pk.kind),
                "kind": "saddle" if pk.kind == "pass" else "peak",
                "priority": 3,
                "lat": round(pk.lat, 5),
                "lon": round(pk.lon, 5),
                "source": "romania_peaks_v1",
            }
        )
    return all_pois


class PoiGridIndex:
    """0.05-deg grid spatial index for fast route-to-POI lookup."""

    CELL_DEG = 0.05

    def __init__(self, pois: Sequence[dict[str, Any]]) -> None:
        self._cells: dict[tuple[int, int], list[dict[str, Any]]] = {}
        for poi in pois:
            cell = (
                math.floor(float(poi["lat"]) / self.CELL_DEG),
                math.floor(float(poi["lon"]) / self.CELL_DEG),
            )
            self._cells.setdefault(cell, []).append(poi)

    def query(self, lat: float, lon: float, radius_m: float = 1500.0) -> list[dict[str, Any]]:
        dlat = max(1, math.ceil((radius_m / 111_000.0) / self.CELL_DEG))
        cos_lat = max(0.2, math.cos(math.radians(lat)))
        dlon = max(1, math.ceil((radius_m / (111_000.0 * cos_lat)) / self.CELL_DEG))
        base_lat = math.floor(lat / self.CELL_DEG)
        base_lon = math.floor(lon / self.CELL_DEG)
        out: list[dict[str, Any]] = []
        for ci in range(base_lat - dlat, base_lat + dlat + 1):
            for cj in range(base_lon - dlon, base_lon + dlon + 1):
                out.extend(self._cells.get((ci, cj), ()))
        return out


def discover_landmarks_for_trail(
    trail: dict[str, Any],
    poi_grid: PoiGridIndex,
    *,
    max_landmarks: int = 5,
    route_radius_m: float = 600.0,
    dest_radius_m: float = 1500.0,
) -> list[dict[str, Any]]:
    """Combine title-extracted objectives with spatial POIs along the route polyline."""
    title_objs = extract_trail_objectives(trail)
    merged: dict[str, dict[str, Any]] = {}
    for obj in title_objs:
        key = fold_diacritics(obj["name"], normalize_whitespace=True)
        if not key or len(key) < 3:
            continue
        merged[key] = {
            "name": obj["name"],
            "kind": obj["kind"],
            "priority": int(obj["priority"]),
            "lat": obj.get("lat"),
            "lon": obj.get("lon"),
            "dist_m": 0.0,
            "source": "title",
        }

    pts = decode_trail_polyline(trail.get("polyline") or "")
    if not pts and trail.get("lat") and trail.get("lon"):
        pts = [(float(trail["lat"]), float(trail["lon"]))]

    if pts:
        # Sample up to 40 evenly spaced vertices along the route
        if len(pts) > 40:
            idxs = sorted({int(round(i * (len(pts) - 1) / 39)) for i in range(40)})
            sample_pts = [pts[i] for i in idxs]
        else:
            sample_pts = pts
        dest_pt = pts[-1]

        # Collect nearest distance from any sampled route point to candidate POIs
        poi_best: dict[tuple[str, str], tuple[float, dict[str, Any]]] = {}
        seen_cells: set[tuple[int, int]] = set()
        nearby_candidates: list[dict[str, Any]] = []
        for slat, slon in sample_pts:
            c = (math.floor(slat / poi_grid.CELL_DEG), math.floor(slon / poi_grid.CELL_DEG))
            if c in seen_cells:
                continue
            seen_cells.add(c)
            nearby_candidates.extend(poi_grid.query(slat, slon, radius_m=dest_radius_m))

        for poi in nearby_candidates:
            plat, plon = float(poi["lat"]), float(poi["lon"])
            d_route = min(haversine_m(slat, slon, plat, plon) for slat, slon in sample_pts)
            d_dest = haversine_m(dest_pt[0], dest_pt[1], plat, plon)
            prio = int(poi["priority"])
            allowed = (d_route <= route_radius_m) or (prio <= 3 and d_dest <= dest_radius_m)
            if not allowed:
                continue
            key_str = fold_diacritics(poi["name"], normalize_whitespace=True)
            k = (key_str, poi["kind"])
            best_d = min(d_route, d_dest)
            if k not in poi_best or best_d < poi_best[k][0]:
                poi_best[k] = (best_d, poi)

        for best_d, poi in poi_best.values():
            key_str = fold_diacritics(poi["name"], normalize_whitespace=True)
            entry = {
                "name": poi["name"],
                "kind": poi["kind"],
                "priority": int(poi["priority"]),
                "lat": float(poi["lat"]),
                "lon": float(poi["lon"]),
                "dist_m": round(best_d, 1),
                "source": poi["source"],
            }
            if key_str not in merged:
                merged[key_str] = entry
            elif merged[key_str].get("lat") is None:
                # Enrich title match with exact POI coordinates!
                merged[key_str]["lat"] = entry["lat"]
                merged[key_str]["lon"] = entry["lon"]
                merged[key_str]["dist_m"] = entry["dist_m"]
                merged[key_str]["source"] = f"title+{entry['source']}"

    ranked = sorted(
        merged.values(),
        key=lambda item: (int(item["priority"]), float(item.get("dist_m") or 0.0), item["name"]),
    )
    return ranked[:max_landmarks]


def build_clean_trails_with_landmarks(
    *,
    trails: list[dict[str, Any]],
    cleanup_plan: dict[str, Any] | None,
    via_ferrata_records: list[dict[str, Any]],
    via_ferrata_dir: Path | None,
    cache_dir: Path,
    peaks: PeakIndex,
    overpass_post_fn: Callable[[str], dict[str, Any]] | None = None,
    skip_overpass: bool = False,
) -> tuple[list[dict[str, Any]], dict[str, Any]]:
    """Assemble the 1,305 photo-eligible trails (11 VF + 1,294 cleaned) with landmarks."""
    unpub_ids = {str(r["trail_id"]) for r in (cleanup_plan or {}).get("unpublish", [])}
    repairs_by_id = {str(r["trail_id"]): r for r in (cleanup_plan or {}).get("repairs", [])}

    all_pois = build_or_load_gazetteer(
        cache_dir=cache_dir,
        peaks=peaks,
        post_fn=overpass_post_fn,
        skip_overpass=skip_overpass,
    )
    poi_grid = PoiGridIndex(all_pois)

    vf_prepared: list[dict[str, Any]] = []
    for rec in via_ferrata_records:
        vf_item = dict(rec)
        vf_item["id"] = str(vf_item.get("id") or f"vf_{vf_item['slug']}")
        vf_item["photos"] = []
        vf_item["public"] = True
        if not vf_item.get("polyline") and via_ferrata_dir and vf_item.get("gpx_rel_path"):
            pts = parse_gpx_points(via_ferrata_dir / vf_item["gpx_rel_path"])
            if pts:
                vf_item["polyline"] = _encode_polyline(pts)
        vf_item["landmarks"] = discover_landmarks_for_trail(vf_item, poi_grid)
        vf_prepared.append(vf_item)

    cleaned_needing: list[dict[str, Any]] = []
    for t in trails:
        tid = str(t["id"])
        if tid in unpub_ids:
            continue
        photos = t.get("photos") or []
        if not all(is_placeholder_photo(p) for p in photos):
            continue
        merged = dict(t)
        if tid in repairs_by_id:
            rep = repairs_by_id[tid]
            merged["name"] = rep.get("new_name") or merged["name"]
            merged["location"] = rep.get("new_location") or merged.get("location") or ""
            pf = rep.get("patch_fields") or {}
            for k in ("lat", "lon", "distance", "elevation_gain", "elevation_loss"):
                if k in pf and pf[k] is not None:
                    merged[k] = pf[k]
        merged["landmarks"] = discover_landmarks_for_trail(merged, poi_grid)
        cleaned_needing.append(merged)

    combined = vf_prepared + cleaned_needing
    prio_counts = Counter()
    with_landmarks = 0
    for tr in combined:
        lms = tr.get("landmarks") or []
        if lms:
            with_landmarks += 1
            prio_counts[int(lms[0]["priority"])] += 1
        else:
            prio_counts[0] += 1

    stats = {
        "via_ferrata_count": len(vf_prepared),
        "cleaned_trails_count": len(cleaned_needing),
        "total_count": len(combined),
        "with_landmarks": with_landmarks,
        "without_landmarks_massif_only": len(combined) - with_landmarks,
        "primary_priority_counts": dict(sorted(prio_counts.items())),
        "gazetteer_size": len(all_pois),
    }
    return combined, stats


def write_landmark_outputs(
    trails_with_landmarks: list[dict[str, Any]],
    out_json: Path,
    out_csv: Path,
) -> None:
    write_text_atomic(out_json, json.dumps(trails_with_landmarks, ensure_ascii=False))
    with out_csv.open("w", encoding="utf-8", newline="") as f:
        w = csv.DictWriter(
            f,
            fieldnames=["trail_id", "trail_name", "massif", "landmark_count", "primary_landmark", "all_landmarks"],
        )
        w.writeheader()
        for tr in trails_with_landmarks:
            lms = tr.get("landmarks") or []
            prim = f"{lms[0]['name']} (P{lms[0]['priority']} {lms[0]['kind']})" if lms else ""
            all_s = " | ".join(f"{x['name']} [P{x['priority']}:{x['kind']}]" for x in lms)
            w.writerow(
                {
                    "trail_id": tr["id"],
                    "trail_name": tr["name"],
                    "massif": tr.get("location") or "",
                    "landmark_count": len(lms),
                    "primary_landmark": prim,
                    "all_landmarks": all_s,
                }
            )


def parse_args(argv: list[str] | None = None) -> argparse.Namespace:
    p = argparse.ArgumentParser(description="Stage 1: Discover tourist landmarks along cleaned trails & via ferratas.")
    p.add_argument("--trails-json", default="/tmp/hiiko_trails_snapshot.json")
    p.add_argument("--cleanup-plan", default="/tmp/hiiko_repair_bundle/cleanup_plan.json")
    p.add_argument("--via-ferrata-manifest", default="/tmp/hiiko_via_ferrata_bundle/manifest.jsonl")
    p.add_argument("--peaks-file", default="")
    p.add_argument("--cache-dir", default="/tmp/hiiko_repair_cache")
    p.add_argument("--out-json", default="/tmp/hiiko_clean_trails_with_landmarks.json")
    p.add_argument("--out-csv", default="/tmp/hiiko_trail_landmarks_summary.csv")
    p.add_argument("--skip-overpass", action="store_true")
    return p.parse_args(argv)


def main() -> None:
    args = parse_args()
    trails = json.loads(Path(args.trails_json).read_text(encoding="utf-8"))
    plan = json.loads(Path(args.cleanup_plan).read_text(encoding="utf-8")) if Path(args.cleanup_plan).exists() else None
    vf_path = Path(args.via_ferrata_manifest)
    vf_records = (
        [json.loads(line) for line in vf_path.read_text(encoding="utf-8").splitlines() if line.strip()]
        if vf_path.exists()
        else []
    )
    peaks = load_peaks(args.peaks_file or None)

    combined, stats = build_clean_trails_with_landmarks(
        trails=trails,
        cleanup_plan=plan,
        via_ferrata_records=vf_records,
        via_ferrata_dir=vf_path.parent if vf_path.exists() else None,
        cache_dir=Path(args.cache_dir),
        peaks=peaks,
        skip_overpass=bool(args.skip_overpass),
    )
    write_landmark_outputs(combined, Path(args.out_json), Path(args.out_csv))
    print(f"[Done] {json.dumps(stats, ensure_ascii=False)}")
    print(f"[Outputs] JSON={args.out_json} | CSV={args.out_csv}")


if __name__ == "__main__":
    main()
