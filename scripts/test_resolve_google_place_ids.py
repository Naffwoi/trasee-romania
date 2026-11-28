#!/usr/bin/env python3
"""Unit tests for scripts/resolve_google_place_ids.py."""

from __future__ import annotations

import json
import os
from pathlib import Path
import sys
import tempfile
import unittest

SCRIPTS_DIR = Path(__file__).resolve().parent
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

from resolve_google_place_ids import (  # noqa: E402
    DETAILS_FIELD_MASK,
    SEARCH_FIELD_MASK,
    HttpResponse,
    build_location_rectangle,
    build_text_queries,
    extract_search_center,
    main,
    resolve_trails,
)


class ResolveGooglePlaceIDsTests(unittest.TestCase):
    def test_extract_search_center_prefers_primary_landmark_then_trail_coords(self) -> None:
        trail_with_lm = {
            "lat": 46.971,
            "lon": 22.513,
            "landmarks": [
                {"name": "Via Ferrata Casa Zmeului", "priority": 1, "lat": None, "lon": None},
                {"name": "Peștera de la Vadu Crișului", "priority": 1, "lat": 46.9625, "lon": 22.51111},
            ],
        }
        self.assertEqual(extract_search_center(trail_with_lm), (46.971, 22.513))

        trail_with_geo_primary = {
            "lat": 46.0,
            "lon": 22.0,
            "landmarks": [
                {"name": "Peștera Muierilor", "priority": 1, "lat": 45.19194, "lon": 23.75694},
            ],
        }
        self.assertEqual(extract_search_center(trail_with_geo_primary), (45.19194, 23.75694))

    def test_location_rectangle_bounds(self) -> None:
        rect = build_location_rectangle(46.971187, 22.513392, 0.035)
        self.assertAlmostEqual(rect["low"]["latitude"], 46.936187, places=6)
        self.assertAlmostEqual(rect["high"]["latitude"], 47.006187, places=6)
        self.assertAlmostEqual(rect["low"]["longitude"], 22.478392, places=6)
        self.assertAlmostEqual(rect["high"]["longitude"], 22.548392, places=6)

    def test_build_text_queries_cleans_markers_vf_and_includes_location_fallback(self) -> None:
        trail = {
            "name": "Circuit Vf. Rențea (Bandă Albastră)",
            "location": "Masivul Piatra Mare",
            "landmarks": [
                {"name": "Vf. Vârful Cindrel", "priority": 3, "dist_m": 100.0},
                {"name": "Acces Iezerul Mare", "priority": 1, "dist_m": 50.0},
            ],
        }
        queries = build_text_queries(trail)
        texts = [q for _, q in queries]
        self.assertEqual(texts[0], "Circuit Vf. Rențea (Bandă Albastră)")
        self.assertIn("Vârful Rențea", texts)
        self.assertIn("Iezerul Mare", texts)
        self.assertIn("Vârful Cindrel", texts)
        self.assertIn("Masivul Piatra Mare", texts)
        self.assertEqual(len(texts), len({t.casefold() for t in texts}))

    def test_resolve_trails_uses_ids_only_mask_and_never_downloads_media(self) -> None:
        calls: list[tuple[str, str, dict[str, str], dict | None]] = []

        def fake_requester(method: str, url: str, headers: dict[str, str], payload: dict | None) -> HttpResponse:
            calls.append((method, url, headers, payload))
            if url.endswith("/places:searchText"):
                self.assertEqual(headers["X-Goog-FieldMask"], SEARCH_FIELD_MASK)
                self.assertEqual(headers["X-Goog-Api-Key"], "test-api-key")
                self.assertIn("locationRestriction", payload or {})
                if "Casa Zmeului" in (payload or {}).get("textQuery", ""):
                    return HttpResponse(200, {"places": [{"id": "ChIJ_CasaZmeului_01"}]})
                return HttpResponse(200, {"places": []})
            if "/places/ChIJ_CasaZmeului_01" in url:
                self.assertFalse(url.endswith("/media"))
                self.assertEqual(headers["X-Goog-FieldMask"], DETAILS_FIELD_MASK)
                return HttpResponse(
                    200,
                    {
                        "id": "ChIJ_CasaZmeului_01",
                        "displayName": {"text": "Via Ferrata Casa Zmeului"},
                        "rating": 4.9,
                        "userRatingCount": 120,
                        "googleMapsUri": "https://maps.google.com/?cid=101",
                        "photos": [
                            {
                                "name": "places/ChIJ_CasaZmeului_01/photos/p1",
                                "widthPx": 1600,
                                "heightPx": 1200,
                                "authorAttributions": [
                                    {"displayName": "Ana", "uri": "//maps.google.com/contrib/1"}
                                ],
                            }
                        ],
                    },
                )
            raise AssertionError(f"Unexpected URL called: {url}")

        trails = [
            {
                "id": "vf_1",
                "name": "Via Ferrata Casa Zmeului – Vadu Crișului",
                "subcategory": "Via Ferrata",
                "lat": 46.971187,
                "lon": 22.513392,
                "landmarks": [],
            },
            {
                "id": "vf_2",
                "name": "Unknown Place",
                "subcategory": "Via Ferrata",
                "lat": 46.5,
                "lon": 22.5,
                "landmarks": [],
            },
        ]

        default_report = resolve_trails(trails, "test-api-key", preview_photos=False, requester=fake_requester)
        self.assertEqual(default_report["matched_count"], 1)
        self.assertEqual(default_report["unmatched_count"], 1)
        self.assertEqual(default_report["details_calls_count"], 0)
        self.assertEqual(default_report["images_downloaded"], 0)
        self.assertTrue(all(url.endswith("/places:searchText") for _, url, _, _ in calls))

        calls.clear()
        preview_report = resolve_trails(trails, "test-api-key", preview_photos=True, requester=fake_requester)
        self.assertEqual(preview_report["matched_count"], 1)
        self.assertEqual(preview_report["details_calls_count"], 1)
        self.assertEqual(preview_report["images_downloaded"], 0)
        self.assertEqual(preview_report["total_photos_returned"], 1)
        self.assertEqual(preview_report["results"][0]["preview"]["rating"], 4.9)
        self.assertEqual(preview_report["results"][0]["preview"]["photos"][0]["authorName"], "Ana")
        self.assertFalse(any("/media" in url for _, url, _, _ in calls))

    def test_retry_backoff_on_429_and_5xx_succeeds(self) -> None:
        attempts = {"count": 0}
        sleeps: list[float] = []

        def flaky_requester(method: str, url: str, headers: dict[str, str], payload: dict | None) -> HttpResponse:
            attempts["count"] += 1
            if attempts["count"] == 1:
                return HttpResponse(429, {"error": {"message": "rate limited"}}, retry_after_s=1.5)
            if attempts["count"] == 2:
                return HttpResponse(503, {"error": {"message": "service unavailable"}})
            return HttpResponse(200, {"places": [{"id": "ChIJ_Recovered_01"}]})

        trails = [{"id": "t1", "name": "Cabana Omu", "lat": 45.4457, "lon": 25.4563, "landmarks": []}]
        report = resolve_trails(
            trails,
            "test-api-key",
            requester=flaky_requester,
            max_retries=3,
            backoff_base_s=0.5,
            sleep_fn=sleeps.append,
        )
        self.assertEqual(attempts["count"], 3)
        self.assertEqual(sleeps, [1.5, 1.0])
        self.assertEqual(report["matched_count"], 1)
        self.assertEqual(report["results"][0]["google_place_id"], "ChIJ_Recovered_01")

    def test_checkpoint_and_resume_skips_completed_and_retries_errors(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            out_path = Path(tmp) / "places_out.json"
            # Seed partial checkpoint with t1 done and t2 errored.
            prior = {
                "results": [
                    {
                        "trail_id": "t1",
                        "name": "Trail 1",
                        "google_place_id": "ChIJ_Cached_1",
                        "matched_query": "Trail 1",
                        "match_tier": "trail_name",
                        "error": None,
                    },
                    {
                        "trail_id": "t2",
                        "name": "Trail 2",
                        "google_place_id": None,
                        "matched_query": None,
                        "match_tier": None,
                        "error": "searchText failed (503): temp",
                    },
                ]
            }
            out_path.write_text(json.dumps(prior), encoding="utf-8")

            called_queries: list[str] = []

            def fake_requester(method: str, url: str, headers: dict[str, str], payload: dict | None) -> HttpResponse:
                q = (payload or {}).get("textQuery", "")
                called_queries.append(q)
                if q == "Trail 2":
                    return HttpResponse(200, {"places": [{"id": "ChIJ_Resumed_2"}]})
                if q == "Trail 3":
                    return HttpResponse(200, {"places": [{"id": "ChIJ_New_3"}]})
                return HttpResponse(200, {"places": []})

            trails = [
                {"id": "t1", "name": "Trail 1", "lat": 45.1, "lon": 25.1, "landmarks": []},
                {"id": "t2", "name": "Trail 2", "lat": 45.2, "lon": 25.2, "landmarks": []},
                {"id": "t3", "name": "Trail 3", "lat": 45.3, "lon": 25.3, "landmarks": []},
            ]

            report = resolve_trails(
                trails,
                "test-api-key",
                requester=fake_requester,
                out_path=out_path,
                resume=True,
                checkpoint_every=1,
            )

            self.assertNotIn("Trail 1", called_queries)
            self.assertEqual(called_queries, ["Trail 2", "Trail 3"])
            self.assertEqual(report["total_processed"], 3)
            self.assertEqual(report["matched_count"], 3)
            self.assertEqual([r["google_place_id"] for r in report["results"]], ["ChIJ_Cached_1", "ChIJ_Resumed_2", "ChIJ_New_3"])
            saved = json.loads(out_path.read_text(encoding="utf-8"))
            self.assertEqual(saved["matched_count"], 3)

    def test_cli_missing_key_exits_nonzero_and_writes_nothing(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            trails_path = Path(tmp) / "trails.json"
            trails_path.write_text(json.dumps([]), encoding="utf-8")
            old = os.environ.pop("GOOGLE_PLACES_API_KEY", None)
            try:
                rc = main(["--trails-json", str(trails_path)])
            finally:
                if old is not None:
                    os.environ["GOOGLE_PLACES_API_KEY"] = old
            self.assertEqual(rc, 2)


if __name__ == "__main__":
    unittest.main()
