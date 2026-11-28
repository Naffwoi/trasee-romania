#!/usr/bin/env python3
"""Extract named Carpathian mountain peaks & passes in Romania into a compact columnar JSON catalog."""

from __future__ import annotations

import argparse
from dataclasses import dataclass
import json
import math
import os
from pathlib import Path
import re
import ssl
import sys
import tempfile
from typing import Any, Iterable
import urllib.parse
import urllib.request


from _geo_io import (
    CARPATHIAN_SEED_SUMMITS,
    haversine_m,
    make_ssl_context as _make_ssl_context,
    write_text_atomic as _write_text_atomic,
)


_SSL_CTX = _make_ssl_context()

RO_LAT_MIN, RO_LAT_MAX = 43.4, 48.5
RO_LON_MIN, RO_LON_MAX = 20.0, 30.0


@dataclass(frozen=True)
class RawPeakNode:
    osm_id: int
    name: str
    lat: float
    lon: float
    ele: float
    kind: str  # "peak" | "pass"
    prominence_override: float | None = None


def parse_osm_elevation_meters(raw: str | None) -> float | None:
    if not raw:
        return None
    cleaned = raw.strip().lower()
    if not cleaned:
        return None
    # Strip thousands spaces ("1 849 m"), convert decimal comma if followed by 1-2 digits, else strip thousands comma.
    compact = re.sub(r"(?<=\d)\s+(?=\d)", "", cleaned)
    if re.search(r",\d{1,2}(?!\d)", compact):
        compact = compact.replace(",", ".")
    else:
        compact = compact.replace(",", "")
    m = re.search(r"[-+]?\d+(?:\.\d+)?", compact)
    if not m:
        return None
    try:
        val = float(m.group(0))
    except ValueError:
        return None
    if not math.isfinite(val) or val < 0.0 or val > 8900.0:
        return None
    return val


def _estimate_prominence_proxy(sorted_nodes: list[RawPeakNode]) -> list[int]:
    """Computes topographic dominance-derived prominence proxy when OSM prominence=* is absent."""
    n = len(sorted_nodes)
    out = [0] * n
    for i, node in enumerate(sorted_nodes):
        if node.prominence_override is not None and node.prominence_override > 0:
            out[i] = int(round(node.prominence_override))
            continue
        if i == 0:
            out[i] = int(round(min(2000.0, max(500.0, node.ele * 0.75))))
            continue
        min_dist_higher_m = float("inf")
        for j in range(i):
            higher = sorted_nodes[j]
            if higher.ele <= node.ele:
                break
            # Quick degree bounding gate before haversine
            if abs(higher.lat - node.lat) * 111320.0 > min_dist_higher_m:
                continue
            d = haversine_m(node.lat, node.lon, higher.lat, higher.lon)
            if d < min_dist_higher_m:
                min_dist_higher_m = d
        if not math.isfinite(min_dist_higher_m):
            out[i] = 800
        else:
            # Map isolation (0.3 km .. 45 km) onto an effective prominence score [25 .. 1200] m
            prom = min(1200.0, max(20.0, (min_dist_higher_m / 1000.0) * 38.0))
            out[i] = int(round(prom))
    return out


def _peak_stem(name: str) -> str:
    tr = str.maketrans("ăâîșțĂÂÎȘȚşţŞŢ", "aaistAAISTstST")
    s = name.translate(tr).lower().strip()
    s = re.sub(r"\([^)]*\)", " ", s)
    s = re.sub(
        r"^(varful|vf\.?|v\.|saua|pasul|curmatura|trecatoarea|muntele|piscul)\s+",
        "",
        s,
    )
    return re.sub(r"[^a-z0-9]+", " ", s).strip()


def build_columnar_catalog(nodes: Iterable[RawPeakNode], min_ele_m: float = 400.0) -> dict[str, Any]:
    filtered: list[RawPeakNode] = []
    seen_grid: set[tuple[str, int, int]] = set()
    spatial_buckets: dict[tuple[int, int], list[RawPeakNode]] = {}
    stem_buckets: dict[str, list[RawPeakNode]] = {}

    candidates = [
        p
        for p in nodes
        if p.name.strip()
        and p.ele >= min_ele_m
        and RO_LAT_MIN <= p.lat <= RO_LAT_MAX
        and RO_LON_MIN <= p.lon <= RO_LON_MAX
    ]
    # Prefer curated/prominence-annotated entries first when deduplicating, then descending elevation
    candidates.sort(key=lambda p: (0 if (1000 <= p.osm_id <= 9999) else 1, -p.ele, p.osm_id))
    for p in candidates:
        norm_name = " ".join(p.name.split())
        if len(norm_name) > 64:
            norm_name = norm_name[:61].rstrip() + "..."
        kind_norm = "pass" if p.kind == "pass" else "peak"
        dedup_key = (norm_name.lower(), int(round(p.lat * 200)), int(round(p.lon * 200)))
        if dedup_key in seen_grid:
            continue

        bi, bj = int(math.floor(p.lat * 200)), int(math.floor(p.lon * 200))
        near_dup = False
        for di in (-1, 0, 1):
            for dj in (-1, 0, 1):
                for ex in spatial_buckets.get((bi + di, bj + dj), ()):
                    if ex.kind == kind_norm and haversine_m(p.lat, p.lon, ex.lat, ex.lon) <= 140.0:
                        near_dup = True
                        break
                if near_dup:
                    break
            if near_dup:
                break
        if near_dup:
            continue

        stem = _peak_stem(norm_name)
        if stem:
            for ex in stem_buckets.get(stem, ()):
                if ex.kind == kind_norm and haversine_m(p.lat, p.lon, ex.lat, ex.lon) <= 1500.0:
                    near_dup = True
                    break
        if near_dup:
            continue

        seen_grid.add(dedup_key)
        clean_node = RawPeakNode(
            osm_id=p.osm_id,
            name=norm_name,
            lat=round(p.lat, 5),
            lon=round(p.lon, 5),
            ele=p.ele,
            kind=kind_norm,
            prominence_override=p.prominence_override,
        )
        filtered.append(clean_node)
        spatial_buckets.setdefault((bi, bj), []).append(clean_node)
        if stem:
            stem_buckets.setdefault(stem, []).append(clean_node)

    filtered.sort(key=lambda p: (-p.ele, p.osm_id))
    prominences = _estimate_prominence_proxy(filtered)
    return {
        "version": 1,
        "count": len(filtered),
        "ids": [p.osm_id for p in filtered],
        "names": [p.name for p in filtered],
        "lats": [p.lat for p in filtered],
        "lons": [p.lon for p in filtered],
        "eles": [int(round(p.ele)) for p in filtered],
        "prominences": prominences,
        "kinds": [p.kind for p in filtered],
    }


def curated_carpathian_seed_peaks() -> list[RawPeakNode]:
    """Verified reference summits & passes across major Romanian Carpathian massifs."""
    return [RawPeakNode(*r) for r in CARPATHIAN_SEED_SUMMITS]


def fetch_online_qlever_peaks(dem_dir: Path | None) -> list[RawPeakNode]:
    """Fetch real Romania OSM `natural=peak` and `natural=saddle` (`mountain_pass=yes`) via QLever SPARQL."""
    endpoint = "https://qlever.dev/api/osm-planet"
    query = (
        "PREFIX osmkey: <https://www.openstreetmap.org/wiki/Key:>\n"
        "PREFIX osmrel: <https://www.openstreetmap.org/relation/>\n"
        "PREFIX ogc: <http://www.opengis.net/rdf#>\n"
        "PREFIX geo: <http://www.opengis.net/ont/geosparql#>\n"
        "SELECT ?item ?nat ?mp ?name ?namero ?ele ?prom ?wkt WHERE {\n"
        "  {\n"
        '    ?item osmkey:natural ?nat . FILTER(?nat IN ("peak", "saddle"))\n'
        "    ?item osmkey:name ?name . ?item ogc:sfIntersects osmrel:90689 .\n"
        "  } UNION {\n"
        '    ?item osmkey:mountain_pass "yes" . BIND("yes" AS ?mp)\n'
        "    ?item osmkey:name ?name . ?item ogc:sfIntersects osmrel:90689 .\n"
        "  }\n"
        "  OPTIONAL { ?item osmkey:name:ro ?namero . }\n"
        "  OPTIONAL { ?item osmkey:ele ?ele . }\n"
        "  OPTIONAL { ?item osmkey:prominence ?prom . }\n"
        "  ?item geo:hasGeometry/geo:asWKT ?wkt .\n"
        "}"
    )
    req = urllib.request.Request(
        endpoint,
        data=urllib.parse.urlencode({"query": query}).encode("utf-8"),
        headers={
            "Accept": "application/sparql-results+json",
            "User-Agent": "HiikoRO-PeaksBuilder/1.0",
        },
    )
    with urllib.request.urlopen(req, timeout=45, context=_SSL_CTX) as resp:
        data = json.loads(resp.read().decode("utf-8"))

    dem = None
    if dem_dir is not None:
        from dem_elevation import DemTileCache

        dem = DemTileCache(dem_dir)

    pending: list[tuple[int, str, float, float, float | None, str, float | None]] = []
    missing_tiles: set[tuple[int, int]] = set()
    seen_ids: set[int] = set()

    for b in data["results"]["bindings"]:
        uri = b["item"]["value"]
        try:
            osm_id = int(uri.rsplit("/", 1)[-1])
        except ValueError:
            continue
        if osm_id in seen_ids:
            continue
        pts = re.findall(r"(-?\d+\.\d+)\s+(-?\d+\.\d+)", b["wkt"]["value"])
        if not pts:
            continue
        lon = sum(float(x) for x, _ in pts) / len(pts)
        lat = sum(float(y) for _, y in pts) / len(pts)
        if not (RO_LAT_MIN <= lat <= RO_LAT_MAX and RO_LON_MIN <= lon <= RO_LON_MAX):
            continue
        seen_ids.add(osm_id)

        name = (b["namero"]["value"] if "namero" in b else b["name"]["value"]).strip()
        nat = b["nat"]["value"] if "nat" in b else ""
        is_pass = ("mp" in b) or (nat == "saddle")
        kind = "pass" if is_pass and nat != "peak" else "peak"
        ele = parse_osm_elevation_meters(b["ele"]["value"]) if "ele" in b else None
        prom = parse_osm_elevation_meters(b["prom"]["value"]) if "prom" in b else None
        if ele is None:
            missing_tiles.add((int(math.floor(lat)), int(math.floor(lon))))
        pending.append((osm_id, name, lat, lon, ele, kind, prom))

    if dem is not None and missing_tiles:
        dem.ensure_tiles(missing_tiles)

    out: list[RawPeakNode] = []
    for osm_id, name, lat, lon, ele, kind, prom in pending:
        final_ele = ele
        if final_ele is None and dem is not None:
            final_ele = dem.sample(lat, lon)
        if final_ele is None:
            continue
        out.append(
            RawPeakNode(
                osm_id=osm_id,
                name=name,
                lat=lat,
                lon=lon,
                ele=final_ele,
                kind=kind,
                prominence_override=prom,
            )
        )
    return out


def extract_from_pbf(pbf_path: Path, dem_dir: Path | None) -> list[RawPeakNode]:
    import osmium
    from dem_elevation import DemTileCache

    dem = DemTileCache(dem_dir) if dem_dir is not None else None
    extracted: list[RawPeakNode] = []

    class PeakHandler(osmium.SimpleHandler):
        def node(self, n: osmium.osm.Node) -> None:
            if not n.location.valid():
                return
            tags = n.tags
            nat = tags.get("natural")
            is_pass = tags.get("mountain_pass") == "yes" or nat == "saddle"
            if nat != "peak" and not is_pass:
                return
            name = tags.get("name:ro") or tags.get("name")
            if not name:
                return
            lat = n.location.lat
            lon = n.location.lon
            if not (RO_LAT_MIN <= lat <= RO_LAT_MAX and RO_LON_MIN <= lon <= RO_LON_MAX):
                return
            ele = parse_osm_elevation_meters(tags.get("ele"))
            if ele is None and dem is not None:
                ele = dem.sample(lat, lon)
            if ele is None:
                return
            prom = parse_osm_elevation_meters(tags.get("prominence"))
            extracted.append(
                RawPeakNode(
                    osm_id=int(n.id),
                    name=name,
                    lat=lat,
                    lon=lon,
                    ele=ele,
                    kind="pass" if is_pass and nat != "peak" else "peak",
                    prominence_override=prom,
                )
            )

    PeakHandler().apply_file(str(pbf_path), locations=True)
    return extracted


def _catalog_count(data: dict[str, Any]) -> int:
    if isinstance(data.get("count"), int):
        return data["count"]
    if isinstance(data.get("ids"), list):
        return len(data["ids"])
    if isinstance(data.get("names"), list):
        return len(data["names"])
    return 0


def _read_existing_peak_count(paths: Iterable[Path]) -> int:
    max_count = 0
    for path in paths:
        if not path.exists():
            continue
        try:
            data = json.loads(path.read_text(encoding="utf-8"))
        except (OSError, ValueError):
            continue
        if not isinstance(data, dict):
            continue
        max_count = max(max_count, _catalog_count(data))
    return max_count


def _validate_online_peak_count(fetched_count: int, out_paths: Iterable[Path]) -> None:
    if fetched_count == 0:
        print(
            "[peaks] Error: online OSM query returned 0 peaks; refusing to overwrite existing data.",
            file=sys.stderr,
        )
        raise SystemExit(1)
    existing_count = _read_existing_peak_count(out_paths)
    if existing_count > 0 and fetched_count * 2 < existing_count:
        print(
            f"[peaks] Error: online OSM query returned {fetched_count} peaks, which is below 50% "
            f"of existing output ({existing_count}); refusing to overwrite existing data.",
            file=sys.stderr,
        )
        raise SystemExit(1)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--pbf", type=Path, help="Path to romania-latest.osm.pbf")
    parser.add_argument("--online", action="store_true", help="Fetch real Romania OSM peaks & saddles via QLever")
    parser.add_argument("--dem-dir", type=Path, default=None, help="Optional SRTM .hgt cache directory")
    parser.add_argument("--min-ele", type=float, default=600.0, help="Minimum summit/pass elevation in meters")
    parser.add_argument("--seed-curated", action="store_true", help="Emit curated Carpathian seed catalog")
    parser.add_argument(
        "--out",
        type=Path,
        action="append",
        required=True,
        help="Output JSON file path(s)",
    )
    args = parser.parse_args()

    nodes = curated_carpathian_seed_peaks()
    pbf_loaded = False
    pbf_seed_fallback = False
    online_loaded = False
    if args.pbf:
        if not args.pbf.exists():
            if not args.seed_curated:
                print(f"[peaks] Error: PBF file not found: {args.pbf}", file=sys.stderr)
                raise SystemExit(1)
            pbf_seed_fallback = True
        else:
            pbf_nodes = extract_from_pbf(args.pbf, args.dem_dir)
            nodes = nodes + pbf_nodes
            pbf_loaded = True
    elif args.online:
        try:
            online_nodes = fetch_online_qlever_peaks(args.dem_dir)
        except Exception as exc:  # noqa: BLE001
            if not args.seed_curated:
                print(
                    f"[peaks] Error: online OSM query failed ({exc}). Pass --seed-curated to emit curated seed catalog.",
                    file=sys.stderr,
                )
                raise SystemExit(1) from exc
            existing_count = _read_existing_peak_count(args.out)
            if existing_count > 0:
                print(
                    f"[peaks] Error: online OSM query failed ({exc}); refusing to overwrite existing data "
                    f"({existing_count} peaks) with curated seed catalog.",
                    file=sys.stderr,
                )
                raise SystemExit(1) from exc
            print(
                f"[peaks] Warning: online OSM query failed ({exc}); using curated Carpathian catalog.",
                file=sys.stderr,
            )
        else:
            _validate_online_peak_count(len(online_nodes), args.out)
            print(f"[peaks] Fetched {len(online_nodes)} Romania OSM peaks & saddles online.")
            nodes = nodes + online_nodes
            online_loaded = True
    elif not args.seed_curated:
        print("[peaks] Error: pass an existing --pbf, --online, or --seed-curated.", file=sys.stderr)
        raise SystemExit(1)

    min_ele = 400.0 if (args.seed_curated and not online_loaded and not pbf_loaded) else args.min_ele
    catalog = build_columnar_catalog(nodes, min_ele_m=min_ele)
    if pbf_seed_fallback:
        existing_count = _read_existing_peak_count(args.out)
        seed_count = _catalog_count(catalog)
        if existing_count > seed_count:
            print(
                f"[peaks] Error: PBF file not found ({args.pbf}); refusing to overwrite existing data "
                f"({existing_count} peaks) with curated seed catalog ({seed_count} peaks).",
                file=sys.stderr,
            )
            raise SystemExit(1)
        print(
            f"[peaks] Warning: PBF file not found ({args.pbf}); using curated Carpathian catalog.",
            file=sys.stderr,
        )
    payload = json.dumps(catalog, ensure_ascii=False, separators=(",", ":"))
    for out_path in args.out:
        _write_text_atomic(out_path, payload)
        print(f"[peaks] Wrote {catalog['count']} entries ({len(payload.encode('utf-8'))} bytes) -> {out_path}")


if __name__ == "__main__":
    main()
