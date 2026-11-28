#!/usr/bin/env python3
from __future__ import annotations

import json
from pathlib import Path
import sys
import tempfile
import unittest

SCRIPTS_DIR = Path(__file__).resolve().parent
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

from discover_trail_landmarks import (  # noqa: E402
    PoiGridIndex,
    _clean_poi_display_name,
    _encode_polyline,
    build_clean_trails_with_landmarks,
    build_or_load_gazetteer,
    discover_landmarks_for_trail,
)
from photo_match import PeakIndex  # noqa: E402


class DiscoverTrailLandmarksTest(unittest.TestCase):
    def test_route_poi_priority_beats_closer_trailhead_cabin(self) -> None:
        # Trail runs from (45.410, 25.520) -> (45.430, 25.500)
        poly = _encode_polyline([(45.410, 25.520), (45.420, 25.510), (45.430, 25.500)])
        grid = PoiGridIndex(
            [
                {"name": "Cabana Start", "kind": "cabin", "priority": 4, "lat": 45.4105, "lon": 25.5202, "source": "osm:node:1"},
                {"name": "Cascada Urlătoarea", "kind": "waterfall", "priority": 1, "lat": 45.4210, "lon": 25.5105, "source": "osm:node:2"},
                {"name": "Vf. Caraiman", "kind": "peak", "priority": 3, "lat": 45.4320, "lon": 25.5010, "source": "romania_peaks_v1"},
            ]
        )
        trail = {"id": "t1", "name": "Bușteni – Platou", "lat": 45.410, "lon": 25.520, "polyline": poly}
        lms = discover_landmarks_for_trail(trail, grid)
        self.assertGreaterEqual(len(lms), 2)
        self.assertEqual(lms[0]["name"], "Cascada Urlătoarea")
        self.assertEqual(lms[0]["priority"], 1)
        self.assertIn("Vf. Caraiman", [x["name"] for x in lms])

    def test_merges_cleanup_plan_and_via_ferrata_routes(self) -> None:
        peaks = PeakIndex([])
        raw_trails = [
            {
                "id": "tr_keep",
                "name": "hike",
                "location": "România",
                "lat": 45.410,
                "lon": 25.520,
                "photos": ["wanderer_route_placeholder_abc.svg"],
                "polyline": _encode_polyline([(45.410, 25.520), (45.420, 25.510)]),
            },
            {
                "id": "tr_drop",
                "name": "Via Mariae M05-44",
                "location": "România",
                "lat": 46.80,
                "lon": 24.05,
                "photos": ["wanderer_route_placeholder_xyz.svg"],
                "polyline": _encode_polyline([(46.80, 24.05), (46.81, 24.06)]),
            },
            {
                "id": "tr_has_photo",
                "name": "Cascada Bulbuci",
                "location": "Munții Apuseni",
                "lat": 46.50,
                "lon": 22.80,
                "photos": ["real_photo_123.jpg"],
                "polyline": "",
            },
        ]
        plan = {
            "unpublish": [{"trail_id": "tr_drop", "reason": "via_mariae_pilgrimage"}],
            "repairs": [
                {
                    "trail_id": "tr_keep",
                    "new_name": "Bușteni – Cascada Urlătoarea",
                    "new_location": "Munții Bucegi",
                    "patch_fields": {"lat": 45.411, "lon": 25.521},
                }
            ],
        }
        vf_records = [
            {
                "slug": "sky_fly_cheile_turzii",
                "name": "Via Ferrata Sky Fly – Cheile Turzii",
                "location": "Munții Trascău (Cheile Turzii)",
                "lat": 46.5658,
                "lon": 23.6764,
                "distance": 468.0,
            }
        ]
        with tempfile.TemporaryDirectory() as tmp:
            combined, stats = build_clean_trails_with_landmarks(
                trails=raw_trails,
                cleanup_plan=plan,
                via_ferrata_records=vf_records,
                via_ferrata_dir=None,
                cache_dir=Path(tmp),
                peaks=peaks,
                skip_overpass=True,
            )
            self.assertEqual(stats["via_ferrata_count"], 1)
            self.assertEqual(stats["cleaned_trails_count"], 1)
            self.assertEqual(stats["total_count"], 2)
            self.assertEqual(combined[0]["id"], "vf_sky_fly_cheile_turzii")
            self.assertTrue(any(x["kind"] == "via_ferrata" for x in combined[0]["landmarks"]))
            self.assertEqual(combined[1]["name"], "Bușteni – Cascada Urlătoarea")
            self.assertEqual(combined[1]["location"], "Munții Bucegi")
            self.assertTrue(any("Urlătoarea" in x["name"] for x in combined[1]["landmarks"]))

    def test_wikidata_gazetteer_filters_qids_and_falls_back_on_overpass_error(self) -> None:
        peaks = PeakIndex([])

        def fake_wd(sparql: str) -> dict:
            return {
                "results": {
                    "bindings": [
                        {
                            "itemLabel": {"value": "Cascada Bigăr"},
                            "coord": {"value": "Point(21.959 45.004)"},
                            "kind": {"value": "waterfall"},
                        },
                        {
                            "itemLabel": {"value": "Q126709879"},
                            "coord": {"value": "Point(23.5 46.5)"},
                            "kind": {"value": "landmark"},
                        },
                    ]
                }
            }

        def failing_overpass(q: str) -> dict:
            raise RuntimeError("502 Bad Gateway")

        with tempfile.TemporaryDirectory() as tmp:
            pois = build_or_load_gazetteer(
                Path(tmp),
                peaks,
                post_fn=failing_overpass,
                wikidata_get_fn=fake_wd,
                skip_overpass=False,
            )
            names = [p["name"] for p in pois]
            self.assertIn("Cascada Bigăr", names)
            self.assertNotIn("Q126709879", names)

    def test_clean_poi_display_name_avoids_vf_varful_double_prefix(self) -> None:
        self.assertEqual(_clean_poi_display_name("Vârful Cindrel", "peak"), "Vârful Cindrel")
        self.assertEqual(_clean_poi_display_name("Vf. Rarău", "peak"), "Vf. Rarău")
        self.assertEqual(_clean_poi_display_name("Țibleș", "peak"), "Vf. Țibleș")


if __name__ == "__main__":
    unittest.main()
