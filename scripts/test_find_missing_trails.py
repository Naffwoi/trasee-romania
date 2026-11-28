#!/usr/bin/env python3
"""Offline unit tests for scripts/find_missing_trails.py (MPL-5)."""

from __future__ import annotations

import io
import json
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import MagicMock

SCRIPTS_DIR = Path(__file__).resolve().parent
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

import find_missing_trails as fmt  # noqa: E402
from photo_sources import MapillaryClient  # noqa: E402


def _make_line_lonlat(
    start_lon: float,
    start_lat: float,
    n_pts: int,
    dlon: float = 0.001,
    dlat: float = 0.0,
) -> list[tuple[float, float]]:
    return [(start_lon + i * dlon, start_lat + i * dlat) for i in range(n_pts)]


class FindMissingTrailsTest(unittest.TestCase):
    def test_classify_osm_relation_skip_reasons(self) -> None:
        ways = {
            1: _make_line_lonlat(25.45, 45.44, 15, dlon=0.0015),  # ~1.6 km
            2: _make_line_lonlat(25.45, 45.44, 3, dlon=0.0005),   # ~80 m (short)
            3: _make_line_lonlat(25.60, 45.44, 10, dlon=0.001),   # disconnected
            4: _make_line_lonlat(10.0, 46.5, 10, dlon=0.001),     # outside Romania
            5: _make_line_lonlat(24.0, 45.5, 400, dlon=0.002),    # >60 km (multi_day)
        }

        self.assertEqual(
            fmt.classify_osm_relation({"id": 10, "tags": {"name": "X"}, "way_ids": [999]}, ways),
            "no_ways",
        )
        self.assertEqual(
            fmt.classify_osm_relation({"id": 11, "tags": {"name": "Outside"}, "way_ids": [4]}, ways),
            "out_of_bounds",
        )
        self.assertEqual(
            fmt.classify_osm_relation({"id": 12, "tags": {"name": "Broken"}, "way_ids": [1, 3]}, ways),
            "broken",
        )
        self.assertEqual(
            fmt.classify_osm_relation({"id": 13, "tags": {"name": "Short"}, "way_ids": [2]}, ways),
            "short",
        )
        self.assertEqual(
            fmt.classify_osm_relation({"id": 14, "tags": {}, "way_ids": [1]}, ways),
            "unnamed",
        )
        self.assertEqual(
            fmt.classify_osm_relation({"id": 15, "tags": {"name": "Long"}, "way_ids": [5]}, ways),
            "multi_day",
        )
        self.assertEqual(
            fmt.classify_osm_relation(
                {"id": 16, "tags": {"name": "Bușteni – Omu", "osmc:symbol": "red:white:red_stripe"}, "way_ids": [1]},
                ways,
            ),
            "valid",
        )

    def test_marked_osm_way_filters_length_and_150m_distance(self) -> None:
        existing_trails = [
            {
                "id": "ex1",
                "route_points": [(45.4400, 25.4500 + i * 0.001) for i in range(20)],
            }
        ]
        ways_outside_relations = [
            # Too short (<800m)
            {
                "id": 201,
                "tags": {"highway": "path", "osmc:symbol": "blue:white:blue_stripe"},
                "coords": _make_line_lonlat(25.4500, 45.4600, 5, dlon=0.001),
            },
            # Within 150m of existing trail (~55m north) -> rejected
            {
                "id": 202,
                "tags": {"highway": "path", "marked_trail": "yes"},
                "coords": _make_line_lonlat(25.4500, 45.4405, 20, dlon=0.001),
            },
            # >800m and >150m away (~550m north) -> accepted candidate
            {
                "id": 203,
                "tags": {"highway": "path", "trail_visibility": "good", "name": "Poteca Nouă"},
                "coords": _make_line_lonlat(25.4500, 45.4450, 20, dlon=0.001),
            },
        ]

        cands, rejected = fmt.find_marked_way_candidates(
            ways_outside_relations, existing_trails
        )
        self.assertEqual([c["way_id"] for c in cands], [203])
        self.assertEqual(cands[0]["source"], "osm_way")
        self.assertEqual(cands[0]["category"], "Nemarcat")
        self.assertGreaterEqual(len(rejected), 2)

    def test_mapillary_sequence_speed_count_distance_and_grid_scan(self) -> None:
        existing_trails = [
            {
                "id": "ex1",
                "route_points": [(45.4400, 25.4500 + i * 0.001) for i in range(20)],
            }
        ]

        def _seq_images(seq_id: str, start_lon: float, start_lat: float, count: int, step_m_deg: float, dt_ms: int) -> list[dict]:
            t0 = 1700000000000
            rows = []
            for i in range(count):
                rows.append(
                    {
                        "id": f"{seq_id}_{i}",
                        "sequence": seq_id,
                        "computed_geometry": {
                            "type": "Point",
                            "coordinates": [start_lon + i * step_m_deg, start_lat],
                        },
                        "captured_at": t0 + i * dt_ms,
                        "creator": {"username": "hiker1"},
                    }
                )
            return rows

        # 16 images, ~1.2 km, 1.0 m/s (~80s between 80m steps) -> valid walking sequence
        walking_seq = _seq_images("seq_walk", 25.450, 45.450, 16, 0.001, 80_000)
        # Car speed (~15 m/s, 5s between 78m steps) -> rejected speed
        driving_seq = _seq_images("seq_car", 25.450, 45.460, 16, 0.001, 5_000)
        # Too slow (~0.1 m/s) -> rejected speed
        slow_seq = _seq_images("seq_slow", 25.450, 45.470, 16, 0.001, 800_000)
        # Too few images (10 < 15) -> rejected
        short_cnt_seq = _seq_images("seq_few", 25.450, 45.480, 10, 0.002, 100_000)
        # Near existing trail (<=150m) -> rejected
        near_seq = _seq_images("seq_near", 25.450, 45.4403, 16, 0.001, 80_000)

        payload = {
            "data": walking_seq + driving_seq + slow_seq + short_cnt_seq + near_seq
        }
        seen_urls: list[str] = []

        def fake_get(url: str, headers: dict[str, str]) -> dict:
            seen_urls.append(url)
            return payload

        client = MapillaryClient("FAKE_TOKEN", http_get=fake_get, max_retries=0)
        seqs = fmt.scan_mapillary_sequences(
            client,
            bbox=(45.44, 25.44, 45.49, 25.48),
            existing_trails=existing_trails,
            cell_deg=0.04,
        )
        self.assertGreaterEqual(len(seen_urls), 1)
        self.assertIn("limit=2000", seen_urls[0])
        self.assertEqual([s["sequence_id"] for s in seqs], ["seq_walk"])
        self.assertEqual(seqs[0]["subtitle"], "Nemarcat, după o filmare Mapillary")
        self.assertEqual(seqs[0]["source"], "mapillary_sequence")
        self.assertEqual(seqs[0]["category"], "Nemarcat")

    def test_validate_candidate_40pct_50m_protect_class_1a_1b_and_way_snapping(self) -> None:
        existing_trails = [
            {
                "id": "ex1",
                "route_points": [(45.4400, 25.4500 + i * 0.001) for i in range(20)],
            }
        ]
        strict_zones = [
            {
                "name": "Rezervație Științifică",
                "protect_class": "1a",
                # Polygon covering lat 45.48..45.50, lon 25.45..25.50
                "ring": [
                    (25.45, 45.48),
                    (25.50, 45.48),
                    (25.50, 45.50),
                    (25.45, 45.50),
                    (25.45, 45.48),
                ],
            }
        ]

        # 1) >40% of points within 50m of existing trail -> duplicate_existing
        dup_cand = {
            "id": "c_dup",
            "source": "osm_way",
            "name": "Duplicate",
            "points": _make_line_lonlat(25.4500, 45.4402, 20, dlon=0.001),
            "duration": 1800,
        }
        ok, reason, _ = fmt.validate_candidate(
            dup_cand, existing_trails=existing_trails, protected_zones=strict_zones
        )
        self.assertFalse(ok)
        self.assertEqual(reason, "duplicate_existing")

        # 2) Inside protect_class 1a/1b -> strict_protected_zone
        prot_cand = {
            "id": "c_prot",
            "source": "osm_way",
            "name": "Protected",
            "points": _make_line_lonlat(25.4550, 45.4900, 20, dlon=0.001),
            "duration": 1800,
        }
        ok, reason, _ = fmt.validate_candidate(
            prot_cand, existing_trails=existing_trails, protected_zones=strict_zones
        )
        self.assertFalse(ok)
        self.assertEqual(reason, "strict_protected_zone")

        # 3) Mapillary sequence snapping to OSM path vs access=private rejection
        path_way = {
            "id": 901,
            "tags": {"highway": "path"},
            "coords": _make_line_lonlat(25.4500, 45.4550, 20, dlon=0.001),
        }
        private_way = {
            "id": 902,
            "tags": {"highway": "track", "access": "private"},
            "coords": _make_line_lonlat(25.4500, 45.4650, 20, dlon=0.001),
        }

        mly_ok = {
            "id": "m_ok",
            "source": "mapillary_sequence",
            "name": "Mapillary Path",
            "points": _make_line_lonlat(25.4500, 45.45505, 20, dlon=0.001),
            "duration": 1200,
        }
        ok, reason, snapped = fmt.validate_candidate(
            mly_ok,
            existing_trails=existing_trails,
            protected_zones=strict_zones,
            osm_ways=[path_way, private_way],
        )
        self.assertTrue(ok, msg=reason)
        self.assertEqual(snapped["points"], path_way["coords"])

        mly_priv = {
            "id": "m_priv",
            "source": "mapillary_sequence",
            "name": "Private Track",
            "points": _make_line_lonlat(25.4500, 45.46505, 20, dlon=0.001),
            "duration": 1200,
        }
        ok, reason, _ = fmt.validate_candidate(
            mly_priv,
            existing_trails=existing_trails,
            protected_zones=strict_zones,
            osm_ways=[path_way, private_way],
        )
        self.assertFalse(ok)
        self.assertEqual(reason, "no_public_osm_way")

    def test_dry_run_outputs_and_unpublish_batch(self) -> None:
        passed = [
            {
                "id": "osm_way_203",
                "source": "osm_way",
                "name": "Poteca Nouă",
                "massif": "Bucegi",
                "category": "Nemarcat",
                "distance": 1500.0,
                "duration": 1500,
                "points": _make_line_lonlat(25.45, 45.445, 20, dlon=0.001),
            }
        ]
        rejected = [
            {
                "id": "m_priv",
                "source": "mapillary_sequence",
                "name": "Private Track",
                "massif": "Bucegi",
                "reason": "no_public_osm_way",
            }
        ]
        skip_summary = {"Bucegi": {"short": 2, "multi_day": 1}}

        with tempfile.TemporaryDirectory() as tmpdir:
            out_dir = Path(tmpdir)
            fmt.write_dry_run_outputs(
                out_dir,
                candidates=passed,
                rejected=rejected,
                skip_counts_by_massif=skip_summary,
            )
            cands_json = json.loads((out_dir / "candidates.json").read_text(encoding="utf-8"))
            rej_json = json.loads((out_dir / "rejected.json").read_text(encoding="utf-8"))
            report_html = (out_dir / "report.html").read_text(encoding="utf-8")

            self.assertEqual(len(cands_json), 1)
            self.assertEqual(rej_json[0]["reason"], "no_public_osm_way")
            self.assertIn("<svg", report_html)
            self.assertIn("Bucegi", report_html)
            self.assertIn("osm_way", report_html)

            # --unpublish-batch dry-run vs apply
            rows = [
                {"id": "tr1", "name": "T1", "import_batch": "2026-11-26_osm_way", "public": True},
                {"id": "tr2", "name": "T2", "import_batch": "other_batch", "public": True},
                {"id": "tr3", "name": "T3", "import_batch": "2026-11-26_osm_way", "public": False},
            ]
            patched: list[str] = []
            dry_targets = fmt.unpublish_batch(
                rows,
                batch_id="2026-11-26_osm_way",
                apply=False,
                patch_fn=lambda tid: patched.append(tid),
                log_dir=out_dir,
            )
            self.assertEqual([r["id"] for r in dry_targets], ["tr1"])
            self.assertEqual(patched, [])

            apply_targets = fmt.unpublish_batch(
                rows,
                batch_id="2026-11-26_osm_way",
                apply=True,
                patch_fn=lambda tid: patched.append(tid),
                log_dir=out_dir,
            )
            self.assertEqual([r["id"] for r in apply_targets], ["tr1"])
            self.assertEqual(patched, ["tr1"])
            revert_logs = list(out_dir.glob("unpublished_*.txt"))
            self.assertEqual(len(revert_logs), 1)
            self.assertIn("tr1", revert_logs[0].read_text(encoding="utf-8"))


if __name__ == "__main__":
    unittest.main()
