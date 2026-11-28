#!/usr/bin/env python3
"""Extract verified Romanian Via Ferrata routes from OSM + authoritative Romanian registry.

Dry-run by default: writes `manifest.jsonl`, `gpx/*.gpx`, `via_ferrata_summary.csv`,
`via_ferrata_report.html`, and `missing_gpx_sites.json` into `--out-dir`.
Strictly filters all OSM elements through `romania_geo.point_in_romania` so foreign
Serbian/Hungarian via ferratas near the border are excluded.
"""

from __future__ import annotations

import argparse
import csv
from dataclasses import dataclass
import html
import json
import math
from pathlib import Path
import re
import sys
import time
from typing import Any, Callable
import urllib.parse
import urllib.request

SCRIPTS_DIR = Path(__file__).resolve().parent
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

from _geo_io import haversine_m, make_ssl_context, write_text_atomic  # noqa: E402
from dem_elevation import DemTileCache, enrich_segments_with_elevation  # noqa: E402
from extract_romania_osm_trails import (  # noqa: E402
    build_gpx_xml,
    downsample_segment,
    segment_distance,
    stitch_ways,
)
from import_trails_pocketbase import (  # noqa: E402
    build_trail_multipart_fields,
    ensure_curator_account,
    ensure_tags,
    fetch_categories,
    fetch_subcategories,
    multipart_save_trail,
)
from romania_geo import infer_romania_massif, point_in_romania  # noqa: E402

_SSL_CONTEXT = make_ssl_context()
OVERPASS_ENDPOINTS: tuple[str, ...] = (
    "https://overpass.openstreetmap.fr/api/interpreter",
    "https://overpass-api.de/api/interpreter",
    "https://overpass.kumi.systems/api/interpreter",
)


@dataclass(frozen=True)
class CuratedViaFerrataSite:
    slug: str
    name: str
    location: str
    grade: str
    lat: float
    lon: float
    length_m: int
    elevation_diff_m: int
    osm_way_ids: tuple[int, ...] = ()
    notes: str = ""
    cluster_radius_m: float = 180.0


# Authoritative registry of Romania's verified via ferrata complexes & routes.
CURATED_ROMANIA_VIA_FERRATAS: tuple[CuratedViaFerrataSite, ...] = (
    CuratedViaFerrataSite(
        slug="casa_zmeului_vadu_crisului",
        name="Via Ferrata Casa Zmeului – Vadu Crișului",
        location="Munții Pădurea Craiului (Bihor)",
        grade="C",
        lat=46.9712,
        lon=22.5134,
        length_m=215,
        elevation_diff_m=150,
        osm_way_ids=(1052230709,),
        notes="Traseu dificil (C) pe peretele calcaros din Defileul Crișului Repede lângă Peștera Vadu Crișului.",
    ),
    CuratedViaFerrataSite(
        slug="peretele_zanelor_vadu_crisului",
        name="Via Ferrata Peretele Zânelor (Mocănița) – Vadu Crișului",
        location="Munții Pădurea Craiului (Bihor)",
        grade="B",
        lat=46.9700,
        lon=22.5147,
        length_m=150,
        elevation_diff_m=110,
        osm_way_ids=(1052230710,),
        notes="Traseu moderat (B) ideal pentru inițiere, cu belvedere spre Defileul Crișului Repede.",
    ),
    CuratedViaFerrataSite(
        slug="grota_cu_hamace_suncuius",
        name="Via Ferrata Grota cu Hamace (Complex Șuncuiuș)",
        location="Munții Pădurea Craiului (Bihor)",
        grade="B/C",
        lat=46.9387,
        lon=22.5465,
        length_m=320,
        elevation_diff_m=130,
        osm_way_ids=(1084053040, 1434963140, 1434963141, 1434963142, 1434963143, 1434963144, 1434963145, 1434963150),
        notes="Complex Cassio Montana în Cheile Mișidului / Șuncuiuș (Grota cu Hamace, Podul Indian, La Pendul).",
        cluster_radius_m=280.0,
    ),
    CuratedViaFerrataSite(
        slug="cheile_cutilor_rosia",
        name="Via Ferrata Cheile Cuților – Roșia",
        location="Munții Pădurea Craiului (Bihor)",
        grade="C",
        lat=46.8334,
        lon=22.3961,
        length_m=220,
        elevation_diff_m=100,
        osm_way_ids=(1173591384,),
        notes="Include traversarea unei peșteri verticale și un pod indian la ~35 m înălțime.",
    ),
    CuratedViaFerrataSite(
        slug="pietrele_negre_vartop",
        name="Via Ferrata Pietrele Negre – Vârtop",
        location="Munții Bihor",
        grade="B",
        lat=46.5171,
        lon=22.6316,
        length_m=200,
        elevation_diff_m=100,
        osm_way_ids=(1173592424, 1173592425),
        notes="Traseu alpin accesibil (B) în zona Vârtop – Arieșeni, amenajat de Salvamont Bihor.",
    ),
    CuratedViaFerrataSite(
        slug="cheile_lazurilor_rosia",
        name="Via Ferrata Cheile Lazurilor",
        location="Munții Pădurea Craiului (Bihor)",
        grade="B",
        lat=46.8067,
        lon=22.4237,
        length_m=350,
        elevation_diff_m=120,
        osm_way_ids=(1561938387,),
        notes="Traversare spectaculoasă deasupra Văii Lazuri, acces din Roșia / Sohodol.",
    ),
    CuratedViaFerrataSite(
        slug="sura_usorilor_cabesti",
        name="Via Ferrata Șura Ușorilor – Valea Dâlbii (Căbești)",
        location="Munții Pădurea Craiului (Bihor)",
        grade="B",
        lat=46.7845,
        lon=22.4112,
        length_m=100,
        elevation_diff_m=60,
        osm_way_ids=(),
        notes="Traseu scurt de inițiere (B) pe Valea Dâlbii lângă Căbești.",
    ),
    CuratedViaFerrataSite(
        slug="cetatea_dezna",
        name="Via Ferrata Cetatea Dezna",
        location="Munții Codru-Moma (Arad)",
        grade="B",
        lat=46.4087,
        lon=22.2531,
        length_m=150,
        elevation_diff_m=90,
        osm_way_ids=(1333032540, 1333032542),
        notes="Urcare pe peretele de sub ruinele Cetății Dezna (grade A/B și B).",
    ),
    CuratedViaFerrataSite(
        slug="sky_fly_cheile_turzii",
        name="Via Ferrata Sky Fly – Grota lui Hili (Cheile Turzii)",
        location="Munții Trascău (Cheile Turzii)",
        grade="C",
        lat=46.5658,
        lon=23.6764,
        length_m=350,
        elevation_diff_m=200,
        osm_way_ids=(1434963136, 1434963138, 1434963139),
        notes="Traseu panoramic cu 200 m diferență de nivel deasupra Cheilor Turzii.",
        cluster_radius_m=350.0,
    ),
    CuratedViaFerrataSite(
        slug="wild_ferenc_lacu_rosu",
        name="Via Ferrata Wild Ferenc – Lacu Roșu (Sughău)",
        location="Munții Hășmaș (Cheile Bicazului)",
        grade="C/D",
        lat=46.7982,
        lon=25.7933,
        length_m=200,
        elevation_diff_m=160,
        osm_way_ids=(1421101644,),
        notes="Traseu aerian cu pod suspendat și vedere panoramică spre Lacu Roșu și Suhardul Mic.",
    ),
    CuratedViaFerrataSite(
        slug="astragalus_cheile_sugaului",
        name="Via Ferrata Astragalus – Cheile Șugăului-Munticelu",
        location="Munții Hășmaș (Neamț / Cheile Bicazului)",
        grade="C/D",
        lat=46.8195,
        lon=25.8475,
        length_m=700,
        elevation_diff_m=285,
        osm_way_ids=(),
        notes="Cea mai lungă rețea de via ferrata din România (5 trasee A–D, principalul 700 m / +285 m; acces cu taxă de administrare).",
    ),
    CuratedViaFerrataSite(
        slug="piatra_soimilor_corbu",
        name="Via Ferrata Piatra Șoimilor – Corbu",
        location="Munții Giurgeu / Hășmaș (Harghita)",
        grade="C/D",
        lat=46.9914,
        lon=25.6835,
        length_m=300,
        elevation_diff_m=180,
        osm_way_ids=(),
        notes="Atenție: Arie protejată (cuibărit șoim călător) — deschis vizitării DOAR între 20 iulie și noiembrie. Include variante B/C, D și E.",
    ),
    CuratedViaFerrataSite(
        slug="soim_calator_cheile_varghisului",
        name="Via Ferrata Șoim Călător (Vándorsólyom) – Cheile Vârghișului",
        location="Munții Perșani / Cheile Vârghișului (Harghita)",
        grade="B/C",
        lat=46.2227,
        lon=25.5435,
        length_m=240,
        elevation_diff_m=110,
        osm_way_ids=(511751220,),
        notes="Amenajat în Cheile Vârghișului lângă peșterile calcaroase; întreținut de Salvamont Vlăhița / Szentegyháza.",
    ),
    CuratedViaFerrataSite(
        slug="white_wolf_baia_de_fier",
        name="Via Ferrata White Wolf – Cheile Galbenului (Baia de Fier)",
        location="Munții Parâng / Cheile Galbenului (Gorj)",
        grade="D",
        lat=45.1929,
        lon=23.7563,
        length_m=400,
        elevation_diff_m=170,
        osm_way_ids=(1062884159, 1091339232),
        notes="Complex major cu peste 20 de trasee (grade A–E) lângă Peștera Muierilor în Cheile Galbenului.",
        cluster_radius_m=350.0,
    ),
    CuratedViaFerrataSite(
        slug="turnul_lui_liman_tomesti",
        name="Via Ferrata Turnul lui Liman – Tomești",
        location="Munții Poiana Ruscă (Timiș)",
        grade="B",
        lat=45.7745,
        lon=22.3412,
        length_m=100,
        elevation_diff_m=55,
        osm_way_ids=(),
        notes="Traseu accesibil (B) în zona Tomești – Luncanii de Jos.",
    ),
    CuratedViaFerrataSite(
        slug="magura_batarci",
        name="Via Ferrata Măgura Bătarci",
        location="Munții Oaș (Satu Mare)",
        grade="B",
        lat=48.0345,
        lon=23.1670,
        length_m=180,
        elevation_diff_m=85,
        osm_way_ids=(),
        notes="Trasee A și B pe versantul Măgurii Bătarci din Țara Oașului.",
    ),
    CuratedViaFerrataSite(
        slug="cheile_rasnoavei",
        name="Via Ferrata Cheile Râșnoavei",
        location="Masivul Postăvaru (Brașov)",
        grade="B/C",
        lat=45.5540,
        lon=25.5125,
        length_m=150,
        elevation_diff_m=80,
        osm_way_ids=(),
        notes="Traseu amenajat în Cheile Râșnoavei, între Râșnov și Predeal.",
    ),
)


def parse_via_ferrata_grade(tags: dict[str, str], fallback_grade: str = "B") -> str:
    """Convert OSM via_ferrata_scale (0..6 or Hüsler A..E) into readable grade letter."""
    raw = str(tags.get("via_ferrata_scale") or "").strip().upper()
    num_map = {
        "0": "A",
        "1": "A",
        "1+": "A/B",
        "2": "B",
        "2+": "B/C",
        "3": "C",
        "3+": "C/D",
        "4": "D",
        "4+": "D/E",
        "5": "E",
        "6": "E/F",
    }
    if raw in num_map:
        return num_map[raw]
    if raw and re.match(r"^[A-F](/[A-F])?(\+|-)?$", raw):
        return raw
    return fallback_grade


def grade_to_difficulty(grade: str) -> str:
    g = grade.upper()
    if any(ch in g for ch in ("C", "D", "E", "F")):
        return "difficult"
    if "B" in g:
        return "moderate"
    return "easy"


def _overpass_post(query: str) -> dict[str, Any]:
    data = urllib.parse.urlencode({"data": query}).encode("utf-8")
    last_err: Exception | None = None
    for ep in OVERPASS_ENDPOINTS:
        for attempt in range(2):
            try:
                req = urllib.request.Request(ep, data=data, headers={"User-Agent": "hiiko-vf/1.0"})
                with urllib.request.urlopen(req, timeout=35, context=_SSL_CONTEXT) as resp:
                    return json.loads(resp.read().decode("utf-8", errors="replace"))
            except Exception as exc:  # noqa: BLE001
                last_err = exc
                time.sleep(1.5 * (attempt + 1))
    raise RuntimeError(f"Overpass via ferrata fetch failed: {last_err}")


def load_or_fetch_osm_via_ferratas(
    cache_dir: Path,
    *,
    osm_json_path: Path | None = None,
    post_fn: Callable[[str], dict[str, Any]] | None = None,
) -> list[dict[str, Any]]:
    """Load Romania via ferrata elements from OSM (cached JSON or live Overpass)."""
    if osm_json_path and osm_json_path.exists():
        raw = json.loads(osm_json_path.read_text(encoding="utf-8"))
        elems = raw if isinstance(raw, list) else raw.get("elements", [])
    else:
        cache_dir.mkdir(parents=True, exist_ok=True)
        cache_file = cache_dir / "osm_ro_via_ferrata.json"
        if cache_file.exists():
            elems = json.loads(cache_file.read_text(encoding="utf-8"))
        else:
            query = (
                '[out:json][timeout:30];('
                'way["highway"="via_ferrata"](43.6,20.2,48.3,29.7);'
                'relation["route"="via_ferrata"](43.6,20.2,48.3,29.7);'
                'way["via_ferrata_scale"](43.6,20.2,48.3,29.7);'
                ');out body geom;'
            )
            payload = (post_fn or _overpass_post)(query)
            elems = payload.get("elements") or []
            write_text_atomic(cache_file, json.dumps(elems, ensure_ascii=False))

    # Filter strictly inside Romania border polygon
    ro_elems: list[dict[str, Any]] = []
    for el in elems:
        geom = el.get("geometry") or []
        if not geom:
            continue
        lat = float(geom[0]["lat"])
        lon = float(geom[0]["lon"])
        if point_in_romania(lat, lon):
            ro_elems.append(el)
    return ro_elems


def probe_missing_sites_overpass(
    missing_sites: list[CuratedViaFerrataSite],
    cache_dir: Path,
    *,
    post_fn: Callable[[str], dict[str, Any]] | None = None,
) -> dict[str, list[dict[str, Any]]]:
    """Query small 1.2 km bboxes around curated sites lacking `highway=via_ferrata` ways."""
    cache_dir.mkdir(parents=True, exist_ok=True)
    cache_file = cache_dir / "osm_vf_site_probes.json"
    if cache_file.exists():
        return json.loads(cache_file.read_text(encoding="utf-8"))

    caller = post_fn or _overpass_post
    found: dict[str, list[dict[str, Any]]] = {}
    for site in missing_sites:
        s_lat, n_lat = site.lat - 0.011, site.lat + 0.011
        w_lon, e_lon = site.lon - 0.015, site.lon + 0.015
        q = (
            f'[out:json][timeout:20];('
            f'way["highway"~"via_ferrata|climbing|path"]["name"~"ferrata|astragalus|soimilor|liman|rasnoav|usorilor",i]({s_lat:.4f},{w_lon:.4f},{n_lat:.4f},{e_lon:.4f});'
            f'node["sport"~"climbing|via_ferrata"]({s_lat:.4f},{w_lon:.4f},{n_lat:.4f},{e_lon:.4f});'
            f');out body geom;'
        )
        try:
            res = caller(q)
            elems = res.get("elements") or []
            ways = [el for el in elems if el.get("type") == "way" and el.get("geometry")]
            if ways:
                found[site.slug] = ways
        except Exception:  # noqa: BLE001
            pass
    write_text_atomic(cache_file, json.dumps(found, ensure_ascii=False))
    return found


def build_via_ferrata_bundle(
    *,
    out_dir: Path,
    cache_dir: Path,
    dem_dir: Path,
    osm_json_path: Path | None = None,
    post_fn: Callable[[str], dict[str, Any]] | None = None,
    dem_cache: DemTileCache | None = None,
    probe_missing: bool = True,
) -> dict[str, Any]:
    """Build manifest.jsonl + GPX files + HTML/CSV summary for Romanian via ferratas."""
    out_dir.mkdir(parents=True, exist_ok=True)
    gpx_dir = out_dir / "gpx"
    gpx_dir.mkdir(parents=True, exist_ok=True)
    dem = dem_cache or DemTileCache(dem_dir)

    ro_elems = load_or_fetch_osm_via_ferratas(
        cache_dir=cache_dir,
        osm_json_path=osm_json_path,
        post_fn=post_fn,
    )
    ways_by_id: dict[int, dict[str, Any]] = {
        int(el["id"]): el for el in ro_elems if el.get("type") == "way" and el.get("geometry")
    }

    # Pre-probe missing curated sites to see if OSM has named climbing/approach paths
    initial_missing = [s for s in CURATED_ROMANIA_VIA_FERRATAS if not any(wid in ways_by_id for wid in s.osm_way_ids)]
    probed: dict[str, list[dict[str, Any]]] = {}
    if probe_missing and initial_missing:
        probed = probe_missing_sites_overpass(initial_missing, cache_dir, post_fn=post_fn)
        for slug, pways in probed.items():
            for w in pways:
                ways_by_id[int(w["id"])] = w

    used_way_ids: set[int] = set()
    records: list[dict[str, Any]] = []
    missing_sites_out: list[dict[str, Any]] = []

    def _build_record_for_ways(
        *,
        slug: str,
        rel_id: int,
        name: str,
        location: str,
        grade: str,
        notes: str,
        matched_ways: list[dict[str, Any]],
        fallback_len_m: int = 0,
    ) -> dict[str, Any] | None:
        way_coords = [
            [(float(pt["lon"]), float(pt["lat"])) for pt in w.get("geometry", [])]
            for w in matched_ways
        ]
        way_coords = [wc for wc in way_coords if len(wc) >= 2]
        if not way_coords:
            return None

        stitched = stitch_ways(way_coords)
        segs_2d = [downsample_segment(seg, min_step_m=3.0) for seg in stitched if len(seg) >= 2]
        if not segs_2d:
            return None

        flat_pts = [pt for seg in segs_2d for pt in seg]
        dem.ensure_tiles({(int(math.floor(lat)), int(math.floor(lon))) for lon, lat in flat_pts})
        segs_3d, metrics = enrich_segments_with_elevation(segs_2d, dem, threshold_z_m=2.0)

        dist_m = max(sum(segment_distance(seg) for seg in segs_2d), float(fallback_len_m or 0))
        gain = int(metrics["elevation_gain"])
        loss = int(metrics["elevation_loss"])
        min_ele = int(metrics["min_ele"])
        max_ele = int(metrics["max_ele"])
        start_ele = int(metrics["start_ele"])
        end_ele = int(metrics["end_ele"])

        # Via ferrata climbing pace (~400m/h horizontal + 180m/h vertical + 25 min gear/approach)
        duration_s = max(1200, int(round(((dist_m / 400.0) + (gain / 180.0)) * 3600.0 + 1500)))
        diff = grade_to_difficulty(grade)
        lats = [p[1] for p in flat_pts]
        lons = [p[0] for p in flat_pts]
        start_lon, start_lat = segs_2d[0][0]

        way_refs = ", ".join(f"osm:way:{w['id']}" for w in matched_ways)
        desc_parts = [
            f"<p><strong>Tip traseu:</strong> Via Ferrata (Grad {html.escape(grade)})</p>",
            f"<p><strong>Lungime traseu echipat:</strong> {dist_m / 1000.0:.2f} km ({int(round(dist_m))} m)</p>",
        ]
        if max_ele > 0 or gain > 0:
            desc_parts.append(f"<p><strong>Altitudine:</strong> {start_ele} m → {end_ele} m (Vârf: {max_ele} m)</p>")
            desc_parts.append(f"<p><strong>Diferență de nivel:</strong> +{gain} m / -{loss} m</p>")
        if notes:
            desc_parts.append(f"<p>{html.escape(notes)}</p>")
        desc_parts.append(
            "<p><strong>Echipament obligatoriu:</strong> cască de alpinism, ham și lonjă de via ferrata "
            "omologată cu absorber de șoc (EN 958), mănuși.</p>"
        )
        desc_parts.append(f"<p><small>Sursă: OpenStreetMap ({html.escape(way_refs)} | osm:relation:{rel_id})</small></p>")
        desc_html = "\n".join(desc_parts)

        plain_desc = f"Via Ferrata Grad {grade} | {int(round(dist_m))} m | +{gain}m | {way_refs}"
        gpx_xml = build_gpx_xml(name, plain_desc, segs_3d)
        gpx_rel = f"gpx/vf_{slug}.gpx"
        write_text_atomic(out_dir / gpx_rel, gpx_xml)

        return {
            "rel_id": rel_id,
            "slug": slug,
            "name": name,
            "description": desc_html,
            "location": location,
            "grade": grade,
            "distance": round(dist_m, 2),
            "elevation_gain": gain,
            "elevation_loss": loss,
            "min_ele": min_ele,
            "max_ele": max_ele,
            "duration": duration_s,
            "difficulty": diff,
            "category": "Hiking",
            "subcategory": "Via Ferrata",
            "tags": ["România", "Via Ferrata", f"Grad {grade}", location],
            "lat": round(start_lat, 6),
            "lon": round(start_lon, 6),
            "min_lat": round(min(lats), 6),
            "max_lat": round(max(lats), 6),
            "min_lon": round(min(lons), 6),
            "max_lon": round(max(lons), 6),
            "train_accessible": False,
            "rail_station_name": "",
            "rail_station_distance_m": 0,
            "rail_station_lat": 0.0,
            "rail_station_lon": 0.0,
            "is_water_gorge": "cheile" in name.lower(),
            "osm_way_ids": [int(w["id"]) for w in matched_ways],
            "gpx_rel_path": gpx_rel,
        }

    # 1. Process curated via ferrata sites
    for site in CURATED_ROMANIA_VIA_FERRATAS:
        matched: list[dict[str, Any]] = [ways_by_id[wid] for wid in site.osm_way_ids if wid in ways_by_id]
        if not matched and site.slug in probed:
            matched = probed[site.slug]
        if not matched:
            # Radius search in ro_elems
            for wid, w in ways_by_id.items():
                if wid in used_way_ids:
                    continue
                pt = w["geometry"][0]
                if haversine_m(site.lat, site.lon, float(pt["lat"]), float(pt["lon"])) <= site.cluster_radius_m:
                    matched.append(w)

        if matched:
            for w in matched:
                used_way_ids.add(int(w["id"]))
            # Deterministic synthetic negative/offset relation key? Use primary OSM way id so idempotency works!
            primary_wid = int(matched[0]["id"])
            rec = _build_record_for_ways(
                slug=site.slug,
                rel_id=primary_wid,
                name=site.name,
                location=site.location,
                grade=site.grade,
                notes=site.notes,
                matched_ways=matched,
                fallback_len_m=site.length_m,
            )
            if rec:
                records.append(rec)
                continue

        missing_sites_out.append(
            {
                "slug": site.slug,
                "name": site.name,
                "location": site.location,
                "grade": site.grade,
                "lat": site.lat,
                "lon": site.lon,
                "length_m": site.length_m,
                "elevation_diff_m": site.elevation_diff_m,
                "notes": site.notes,
                "reason": "no_osm_way_geometry_yet",
            }
        )

    # 2. Include any remaining named Romanian via_ferrata ways not in curated list (skipping unverified scale=0 scraps)
    for wid, w in sorted(ways_by_id.items()):
        if wid in used_way_ids:
            continue
        tags = w.get("tags") or {}
        if str(tags.get("highway") or "") != "via_ferrata":
            continue
        if str(tags.get("via_ferrata_scale") or "") == "0" and not tags.get("name"):
            continue
        pt = w["geometry"][0]
        w_name = str(tags.get("name") or tags.get("name:ro") or f"Via Ferrata ({infer_romania_massif(float(pt['lat']), float(pt['lon']))})").strip()
        if not w_name.lower().startswith("via ferrata"):
            w_name = f"Via Ferrata {w_name}"
        grade = parse_via_ferrata_grade(tags, fallback_grade="B")
        loc = infer_romania_massif(float(pt["lat"]), float(pt["lon"]))
        rec = _build_record_for_ways(
            slug=f"osm_{wid}",
            rel_id=wid,
            name=w_name,
            location=loc,
            grade=grade,
            notes="",
            matched_ways=[w],
        )
        if rec:
            records.append(rec)

    # Write manifest.jsonl, missing_gpx_sites.json, CSV, and HTML report
    write_text_atomic(
        out_dir / "manifest.jsonl",
        "\n".join(json.dumps(r, ensure_ascii=False) for r in records) + ("\n" if records else ""),
    )
    write_text_atomic(
        out_dir / "missing_gpx_sites.json",
        json.dumps(missing_sites_out, ensure_ascii=False, indent=2),
    )

    with (out_dir / "via_ferrata_summary.csv").open("w", encoding="utf-8", newline="") as f:
        cols = ["slug", "name", "location", "grade", "difficulty", "distance", "elevation_gain", "lat", "lon", "osm_way_ids", "gpx_rel_path"]
        w = csv.DictWriter(f, fieldnames=cols)
        w.writeheader()
        for r in records:
            w.writerow({c: r.get(c, "") for c in cols})

    rows_html = "\n".join(
        f"<tr><td>{html.escape(r['name'])}</td><td>{html.escape(r['location'])}</td>"
        f"<td><b>{html.escape(r['grade'])}</b> ({html.escape(r['difficulty'])})</td>"
        f"<td>{int(round(r['distance']))} m</td><td>+{r['elevation_gain']} m</td>"
        f"<td><code>{r['osm_way_ids']}</code></td></tr>"
        for r in records
    )
    miss_html = "\n".join(
        f"<tr><td>{html.escape(m['name'])}</td><td>{html.escape(m['location'])}</td>"
        f"<td>{html.escape(m['grade'])}</td><td>{m['lat']:.4f}, {m['lon']:.4f}</td>"
        f"<td>{html.escape(m['notes'])}</td></tr>"
        for m in missing_sites_out
    )
    html_doc = f"""<!doctype html>
<html lang="ro"><head><meta charset="utf-8"><title>Romania Via Ferrata Extraction Report</title>
<style>body{{font-family:system-ui,sans-serif;max-width:1200px;margin:24px auto;padding:0 16px}}
table{{border-collapse:collapse;width:100%;margin:16px 0}}th,td{{border:1px solid #ddd;padding:6px 8px;text-align:left;font-size:13px}}
th{{background:#f4f4f6}}</style></head>
<body>
<h1>Romania Via Ferrata Routes ({len(records)} with OSM GPX, {len(missing_sites_out)} needing GPX capture)</h1>
<table><tr><th>Route</th><th>Location</th><th>Grade</th><th>Length</th><th>Gain</th><th>OSM Ways</th></tr>{rows_html}</table>
<h2>Verified Sites Missing OSM Way Geometry ({len(missing_sites_out)})</h2>
<table><tr><th>Site</th><th>Location</th><th>Grade</th><th>Coords</th><th>Notes</th></tr>{miss_html}</table>
</body></html>"""
    write_text_atomic(out_dir / "via_ferrata_report.html", html_doc)

    return {
        "extracted_count": len(records),
        "missing_gpx_count": len(missing_sites_out),
        "records": records,
        "missing_sites": missing_sites_out,
        "out_dir": str(out_dir),
    }


def apply_via_ferrata_bundle(out_dir: Path, pb_url: str, secret_file: Path) -> dict[str, int]:
    """Upload manifest.jsonl via ferrata records to PocketBase (idempotent by osm_way_id/rel_id)."""
    token, _, actor_id = ensure_curator_account(pb_url, secret_file)
    categories = fetch_categories(pb_url, token)
    subcategories = fetch_subcategories(pb_url, token)
    lines = [json.loads(line) for line in (out_dir / "manifest.jsonl").read_text(encoding="utf-8").splitlines() if line.strip()]
    all_tags = {t for rec in lines for t in rec.get("tags", [])}
    tag_map = ensure_tags(pb_url, token, all_tags)
    stats = {"imported": 0, "failed": 0}
    for rec in lines:
        cat_id = categories.get(rec.get("category", "Hiking")) or categories.get("Hiking", "")
        subcat_id = subcategories.get(rec.get("subcategory", "Via Ferrata")) or subcategories.get("Alpine", "")
        fields = build_trail_multipart_fields(
            rec,
            actor_id=actor_id,
            cat_id=cat_id,
            tag_map=tag_map,
            subcat_id=subcat_id,
        )
        gpx_bytes = (out_dir / rec["gpx_rel_path"]).read_bytes()
        try:
            multipart_save_trail(pb_url, token, fields, Path(rec["gpx_rel_path"]).name, gpx_bytes)
            stats["imported"] += 1
        except Exception as exc:  # noqa: BLE001
            print(f"  ! [vf-import-fail] {rec['slug']}: {exc}", file=sys.stderr)
            stats["failed"] += 1
    return stats


def parse_args(argv: list[str] | None = None) -> argparse.Namespace:
    p = argparse.ArgumentParser(description="Extract Romanian via ferrata routes from OSM.")
    p.add_argument("--out-dir", default="/tmp/hiiko_via_ferrata_bundle", help="Output directory")
    p.add_argument("--cache-dir", default="/tmp/hiiko_repair_cache", help="Cache directory")
    p.add_argument("--dem-dir", default="/tmp/hiiko_dem_cache", help="SRTM .hgt tile cache")
    p.add_argument("--osm-json", default="", help="Optional local Overpass JSON dump")
    p.add_argument("--no-probe-missing", action="store_true", help="Skip live Overpass probe for missing curated sites")
    p.add_argument("--apply", action="store_true", help="Import bundle to PocketBase")
    p.add_argument("--pb-url", default="http://127.0.0.1:8090", help="PocketBase URL for --apply")
    p.add_argument("--secret-file", default="/var/www/maps.skillfy.ro/.curator_secret", help="Curator secret for --apply")
    return p.parse_args(argv)


def main() -> None:
    args = parse_args()
    res = build_via_ferrata_bundle(
        out_dir=Path(args.out_dir),
        cache_dir=Path(args.cache_dir),
        dem_dir=Path(args.dem_dir),
        osm_json_path=Path(args.osm_json) if args.osm_json else None,
        probe_missing=not bool(args.no_probe_missing),
    )
    print(
        f"[ViaFerrata] Extracted={res['extracted_count']} routes with GPX; "
        f"MissingOSM={res['missing_gpx_count']} sites -> {args.out_dir}"
    )
    if args.apply:
        stats = apply_via_ferrata_bundle(Path(args.out_dir), args.pb_url, Path(args.secret_file))
        print(f"[Applied] {stats}")
    else:
        print("[Dry-run] No database writes performed.")


if __name__ == "__main__":
    main()
