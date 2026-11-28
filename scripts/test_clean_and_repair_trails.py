#!/usr/bin/env python3
from __future__ import annotations

from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import MagicMock

SCRIPTS_DIR = Path(__file__).resolve().parent
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

from clean_and_repair_trails import (  # noqa: E402
    build_repaired_trail_name,
    find_duplicate_trail_ids,
    parse_overpass_relations,
    plan_catalog_cleanup_and_repairs,
    reconstruct_osm_geometry,
    should_flip_downhill_trail,
)
from photo_match import PeakIndex  # noqa: E402


def _encode_polyline(pts: list[tuple[float, float]]) -> str:
    out: list[str] = []
    prev_lat = prev_lon = 0
    for lat, lon in pts:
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


class CleanAndRepairTrailsTest(unittest.TestCase):
    def test_reconstruct_osm_geometry_fixes_out_of_order_ways_and_drops_far_fragment(self) -> None:
        # Way 1 and Way 2 form a continuous 1.8km trail in Bucegi, passed out-of-order and reversed;
        # Way 3 is a 100m stray fragment 8 km away causing a teleport jump if kept.
        rel_data = {
            "id": 777001,
            "tags": {"route": "hiking", "name": "Bușteni - Poiana Izvoarelor", "from": "Bușteni", "to": "Poiana Izvoarelor"},
            "way_ids": [1, 3, 2],
            "ways": {
                1: [(25.5200, 45.4100), (25.5120, 45.4140)],
                2: [(25.5040, 45.4180), (25.5120, 45.4140)],  # reversed end meets way 1 end
                3: [(25.6200, 45.4800), (25.6210, 45.4805)],  # stray fragment >8km away
            },
        }
        dem = MagicMock()
        dem.sample.side_effect = lambda lat, lon: 900.0 + (lat - 45.4100) * 50000.0
        rebuilt, err = reconstruct_osm_geometry(rel_data, dem, gazetteer={"busteni": [(25.5200, 45.4100)]})
        self.assertEqual(err, "")
        self.assertIsNotNone(rebuilt)
        assert rebuilt is not None
        self.assertLess(rebuilt["max_jump_m"], 300.0)
        self.assertGreater(rebuilt["elevation_gain"], 100)
        self.assertAlmostEqual(rebuilt["lat"], 45.4100, places=3)

    def test_reconstruct_osm_geometry_chains_reversed_segments_across_600m_gap(self) -> None:
        # Two 1.5km segments separated by a ~550m road crossing, with segment 2 drawn backwards
        # so naive concatenation would create a 2km teleport jump instead of a 550m crossing.
        rel_data = {
            "id": 777002,
            "tags": {"route": "hiking", "name": "Sinaia - Padina"},
            "way_ids": [10, 20],
            "ways": {
                10: [(25.5000, 45.3500), (25.5000, 45.3650)],
                20: [(25.5000, 45.3850), (25.5000, 45.3700)],  # reversed end meets 45.3650 (~556m)
            },
        }
        dem = MagicMock()
        dem.sample.return_value = 1300.0
        rebuilt, err = reconstruct_osm_geometry(rel_data, dem, gazetteer={})
        self.assertEqual(err, "")
        self.assertIsNotNone(rebuilt)
        assert rebuilt is not None
        self.assertLess(rebuilt["max_jump_m"], 650.0)
        self.assertAlmostEqual(rebuilt["segments_2d"][1][-1][1], 45.3850, places=3)

    def test_should_flip_downhill_trail_conservative(self) -> None:
        # "Șaua Ciobanilor - Vârful Oușoru" stored going downhill (start_ele=1600 > end_ele=1200) -> flip!
        self.assertTrue(
            should_flip_downhill_trail(
                "Șaua Ciobanilor - Vârful Oușoru",
                {},
                1600.0,
                1200.0,
                [[(25.25, 47.38), (25.26, 47.39)]],
                gazetteer={},
            )
        )
        # Genuine downhill connector "Vf. Vărețului - Mănăstirea Turnu Roșu" -> do NOT flip!
        self.assertFalse(
            should_flip_downhill_trail(
                "Vf. Vărețului - Mănăstirea Turnu Roșu",
                {},
                1400.0,
                500.0,
                [[(24.30, 45.60), (24.31, 45.62)]],
                gazetteer={},
            )
        )

    def test_plan_unpublishes_foreign_via_mariae_mtb_duplicates_and_repairs_generic_name(self) -> None:
        peaks = PeakIndex([{"name": "Oușoru", "lat": 47.388, "lon": 25.262, "ele": 1639, "kind": "peak"}])
        dem = MagicMock()
        dem.sample.side_effect = lambda lat, lon: 950.0 + (lat - 45.40) * 10000.0

        # Valid Bucegi geometry (~1.5km) for generic name + zero elevation repair
        pts_bucegi = [(45.410, 25.520), (45.416, 25.512), (45.422, 25.504)]
        poly_bucegi = _encode_polyline(pts_bucegi)
        # Stub "Lacul Bucura - Cabana Buta" 414m
        pts_stub = [(45.320, 22.900), (45.323, 22.902)]
        poly_stub = _encode_polyline(pts_stub)

        trails = [
            {
                "id": "tr_serbia",
                "name": "Голубачка тврђава",
                "description": "<p>Sursă: OpenStreetMap (osm:relation:1001)</p>",
                "distance": 15000.0,
                "elevation_gain": 300,
                "elevation_loss": 300,
                "category": "8on9nq70reuefp6",
                "location": "România",
                "lat": 44.654,
                "lon": 21.668,
                "polyline": _encode_polyline([(44.654, 21.668), (44.635, 21.655)]),
            },
            {
                "id": "tr_mari",
                "name": "Via Mariae M05-44 Mociu - Pogăceaua",
                "description": "<p>Sursă: OpenStreetMap (osm:relation:1002)</p>",
                "distance": 8900.0,
                "elevation_gain": 120,
                "elevation_loss": 100,
                "category": "8on9nq70reuefp6",
                "location": "România",
                "lat": 46.80,
                "lon": 24.05,
                "polyline": _encode_polyline([(46.80, 24.05), (46.84, 24.12)]),
            },
            {
                "id": "tr_mtb",
                "name": "Medias Bike Marathon 30km",
                "description": "<p>Sursă: OpenStreetMap (osm:relation:1003)</p>",
                "distance": 29500.0,
                "elevation_gain": 700,
                "elevation_loss": 700,
                "category": "l96fibtf3sicyz2",
                "location": "România",
                "lat": 46.16,
                "lon": 24.35,
                "polyline": _encode_polyline([(46.16, 24.35), (46.20, 24.40)]),
            },
            {
                "id": "tr_stub",
                "name": "Lacul Bucura - Cabana Buta",
                "description": "<p>Sursă: OpenStreetMap (osm:relation:1004)</p>",
                "distance": 414.0,
                "elevation_gain": 5,
                "elevation_loss": 32,
                "category": "8on9nq70reuefp6",
                "location": "România",
                "lat": 45.320,
                "lon": 22.900,
                "polyline": poly_stub,
            },
            {
                "id": "tr_gen",
                "name": "Blue stripe",
                "description": "<p><strong>Marcaj turistic:</strong> Bandă Albastră</p><p>Sursă: OpenStreetMap (osm:relation:1005)</p>",
                "distance": 1800.0,
                "elevation_gain": 0,
                "elevation_loss": 0,
                "category": "8on9nq70reuefp6",
                "location": "România",
                "lat": 45.410,
                "lon": 25.520,
                "polyline": poly_bucegi,
            },
        ]

        def fake_overpass(query: str) -> dict:
            # Return short stub for 1004 and clean multi-way for 1005
            return {
                "elements": [
                    {"type": "node", "id": 1, "lat": 45.320, "lon": 22.900},
                    {"type": "node", "id": 2, "lat": 45.323, "lon": 22.902},
                    {"type": "way", "id": 11, "nodes": [1, 2]},
                    {"type": "relation", "id": 1004, "tags": {"route": "hiking"}, "members": [{"type": "way", "ref": 11, "role": ""}]},
                    {"type": "node", "id": 3, "lat": 45.410, "lon": 25.520},
                    {"type": "node", "id": 4, "lat": 45.416, "lon": 25.512},
                    {"type": "node", "id": 5, "lat": 45.422, "lon": 25.504},
                    {"type": "way", "id": 12, "nodes": [3, 4, 5]},
                    {
                        "type": "relation",
                        "id": 1005,
                        "tags": {"route": "hiking", "from": "Bușteni", "to": "Poiana Izvoarelor", "osmc:symbol": "blue:white:blue_stripe"},
                        "members": [{"type": "way", "ref": 12, "role": ""}],
                    },
                ]
            }

        with tempfile.TemporaryDirectory() as tmp:
            tmp_path = Path(tmp)
            plan = plan_catalog_cleanup_and_repairs(
                trails,
                out_dir=tmp_path / "out",
                cache_dir=tmp_path / "cache",
                dem_dir=tmp_path / "dem",
                peaks=peaks,
                overpass_post_fn=fake_overpass,
                reverse_geocode_fn=lambda lat, lon: "Bușteni",
                dem_cache=dem,
            )
            unpub_ids = {r["trail_id"]: r["reason"] for r in plan["unpublish"]}
            self.assertIn("tr_serbia", unpub_ids)
            self.assertIn("tr_mari", unpub_ids)
            self.assertIn("tr_mtb", unpub_ids)
            self.assertIn("tr_stub", unpub_ids)
            self.assertNotIn("tr_gen", unpub_ids)

            rep_map = {r["trail_id"]: r for r in plan["repairs"]}
            self.assertIn("tr_gen", rep_map)
            rep_gen = rep_map["tr_gen"]
            self.assertEqual(rep_gen["new_name"], "Bușteni – Poiana Izvoarelor (Bandă Albastră)")
            self.assertEqual(rep_gen["new_location"], "Munții Bucegi")
            self.assertGreater(rep_gen["new_gain"], 50)
            self.assertTrue(Path(rep_gen["gpx_file"]).exists())

    def test_disambiguates_same_endpoint_generic_names_and_normalizes_named_trails(self) -> None:
        peaks = PeakIndex([])
        dem = MagicMock()
        dem.sample.return_value = 400.0
        poly = _encode_polyline([(45.887, 21.515), (45.900, 21.530)])
        poly_named = _encode_polyline([(45.60, 24.60), (45.61, 24.62)])
        trails = [
            {
                "id": "tr_a",
                "name": "Traseu Albastru",
                "description": "<p>Sursă: OpenStreetMap (osm:relation:2001)</p>",
                "distance": 1000.0,
                "elevation_gain": 20,
                "elevation_loss": 10,
                "category": "8on9nq70reuefp6",
                "location": "Munții Poiana Ruscă",
                "lat": 45.887,
                "lon": 21.515,
                "polyline": poly,
            },
            {
                "id": "tr_r",
                "name": "Traseu Rosu",
                "description": "<p>Sursă: OpenStreetMap (osm:relation:2002)</p>",
                "distance": 2900.0,
                "elevation_gain": 60,
                "elevation_loss": 30,
                "category": "8on9nq70reuefp6",
                "location": "Munții Poiana Ruscă",
                "lat": 45.887,
                "lon": 21.515,
                "polyline": poly,
            },
            {
                "id": "tr_fmt",
                "name": "V. Sâmbetei - L. Bâlea (red dot)",
                "description": "<p>Sursă: OpenStreetMap (osm:relation:2003)</p>",
                "distance": 4500.0,
                "elevation_gain": 350,
                "elevation_loss": 100,
                "category": "8on9nq70reuefp6",
                "location": "Munții Făgăraș",
                "lat": 45.60,
                "lon": 24.60,
                "polyline": poly_named,
            },
        ]

        def fake_overpass(q: str) -> dict:
            return {"elements": []}

        with tempfile.TemporaryDirectory() as tmp:
            tmp_path = Path(tmp)
            plan = plan_catalog_cleanup_and_repairs(
                trails,
                out_dir=tmp_path / "out",
                cache_dir=tmp_path / "cache",
                dem_dir=tmp_path / "dem",
                peaks=peaks,
                overpass_post_fn=fake_overpass,
                reverse_geocode_fn=lambda lat, lon: "Herneacova" if lat < 45.89 else "Nadăș",
                dem_cache=dem,
            )
            rep_map = {r["trail_id"]: r for r in plan["repairs"]}
            self.assertNotEqual(rep_map["tr_a"]["new_name"], rep_map["tr_r"]["new_name"])
            self.assertIn("Albastru", rep_map["tr_a"]["new_name"])
            self.assertIn("Roșu", rep_map["tr_r"]["new_name"])
            self.assertEqual(rep_map["tr_fmt"]["new_name"], "Valea Sâmbetei – Lacul Bâlea (Punct Roșu)")
            self.assertIn("normalized_name", rep_map["tr_fmt"]["actions"])


if __name__ == "__main__":
    unittest.main()
