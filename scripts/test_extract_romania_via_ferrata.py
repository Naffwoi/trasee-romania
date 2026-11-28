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

from extract_romania_via_ferrata import (  # noqa: E402
    build_via_ferrata_bundle,
    grade_to_difficulty,
    parse_via_ferrata_grade,
)
from import_trails_pocketbase import build_trail_multipart_fields  # noqa: E402


class ExtractRomaniaViaFerrataTest(unittest.TestCase):
    def test_build_trail_multipart_fields_includes_optional_subcategory(self) -> None:
        base_rec = {
            "name": "Via Ferrata Casa Zmeului",
            "description": "<p>Test</p>",
            "location": "Munții Pădurea Craiului",
            "distance": 215,
            "duration": 2400,
            "difficulty": "difficult",
            "lat": 46.9712,
            "lon": 22.5134,
            "min_lat": 46.971,
            "max_lat": 46.972,
            "min_lon": 22.513,
            "max_lon": 22.514,
            "tags": ["România", "Via Ferrata"],
        }
        with_sub = build_trail_multipart_fields(
            base_rec,
            actor_id="act1",
            cat_id="cat_hike",
            tag_map={"România": "t1", "Via Ferrata": "t2"},
            subcat_id="sub_vf_123",
        )
        self.assertIn(("subcategory", "sub_vf_123"), with_sub)

        without_sub = build_trail_multipart_fields(
            base_rec,
            actor_id="act1",
            cat_id="cat_hike",
            tag_map={},
        )
        self.assertFalse(any(k == "subcategory" for k, _ in without_sub))
    def test_grade_and_difficulty_mapping(self) -> None:
        self.assertEqual(parse_via_ferrata_grade({"via_ferrata_scale": "2"}), "B")
        self.assertEqual(parse_via_ferrata_grade({"via_ferrata_scale": "3+"}), "C/D")
        self.assertEqual(grade_to_difficulty("B"), "moderate")
        self.assertEqual(grade_to_difficulty("C"), "difficult")
        self.assertEqual(grade_to_difficulty("D"), "difficult")

    def test_excludes_foreign_serbia_hungary_and_builds_romanian_gpx(self) -> None:
        elements = [
            # Serbia Gornjak (MUST be excluded)
            {
                "type": "way",
                "id": 848385080,
                "tags": {"highway": "via_ferrata", "name": "Горњак", "via_ferrata_scale": "2+"},
                "geometry": [{"lat": 44.2750, "lon": 21.5257}, {"lat": 44.2760, "lon": 21.5262}],
            },
            # Hungary Tarkany (MUST be excluded)
            {
                "type": "way",
                "id": 1184322568,
                "tags": {"highway": "via_ferrata", "name": "Via ferrata vége", "via_ferrata_scale": "3"},
                "geometry": [{"lat": 47.9830, "lon": 20.4397}, {"lat": 47.9835, "lon": 20.4402}],
            },
            # Romania Casa Zmeului (Bihor)
            {
                "type": "way",
                "id": 1052230709,
                "tags": {"highway": "via_ferrata", "name": "Casa Zmeului", "via_ferrata_scale": "3"},
                "geometry": [{"lat": 46.9712, "lon": 22.5134}, {"lat": 46.9720, "lon": 22.5141}],
            },
            # Romania Sky Fly (multi-way stitch)
            {
                "type": "way",
                "id": 1434963136,
                "tags": {"highway": "via_ferrata", "name": "Sky Fly", "via_ferrata_scale": "3"},
                "geometry": [{"lat": 46.5658, "lon": 23.6764}, {"lat": 46.5662, "lon": 23.6751}],
            },
            {
                "type": "way",
                "id": 1434963139,
                "tags": {"highway": "via_ferrata", "name": "Sky Fly", "via_ferrata_scale": "3"},
                "geometry": [{"lat": 46.5662, "lon": 23.6751}, {"lat": 46.5668, "lon": 23.6745}],
            },
        ]
        dem = MagicMock()
        dem.sample.side_effect = lambda lat, lon: 350.0 + (lat - 46.5) * 4000.0

        with tempfile.TemporaryDirectory() as tmp:
            tmp_path = Path(tmp)
            osm_dump = tmp_path / "osm.json"
            import json
            osm_dump.write_text(json.dumps(elements), encoding="utf-8")

            res = build_via_ferrata_bundle(
                out_dir=tmp_path / "out",
                cache_dir=tmp_path / "cache",
                dem_dir=tmp_path / "dem",
                osm_json_path=osm_dump,
                dem_cache=dem,
                probe_missing=False,
            )
            self.assertEqual(res["extracted_count"], 2)
            names = [r["name"] for r in res["records"]]
            self.assertTrue(any("Casa Zmeului" in n for n in names))
            self.assertTrue(any("Sky Fly" in n for n in names))
            self.assertFalse(any("Горњак" in n or "vége" in n for n in names))
            for r in res["records"]:
                gpx = (tmp_path / "out" / r["gpx_rel_path"]).read_text(encoding="utf-8")
                self.assertIn("<trkpt", gpx)
                self.assertIn("<ele>", gpx)


if __name__ == "__main__":
    unittest.main()
