from __future__ import annotations

import json
import sys
import tempfile
import unittest
import urllib.error
import urllib.parse
from datetime import datetime, timezone
from pathlib import Path

SCRIPTS_DIR = Path(__file__).resolve().parent
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

FIXTURES_DIR = SCRIPTS_DIR / "fixtures" / "photo_sources"

from mapillary_trailhead_images import (  # noqa: E402
    MAPILLARY_TRAILHEAD_FIELDS,
    fetch_published_trails,
    parse_args,
    process_trailheads,
)
from photo_sources import (  # noqa: E402
    MapillaryClient,
    MapillaryRateLimitError,
    mapillary_bbox,
    parse_mapillary,
    pick_best_mapillary_image,
)


def _load_fixture(name: str) -> dict:
    return json.loads((FIXTURES_DIR / name).read_text(encoding="utf-8"))


class MapillaryTrailheadImagesTest(unittest.TestCase):
    def test_bbox_order_minlon_minlat_maxlon_maxlat(self) -> None:
        bbox = mapillary_bbox(45.4457, 25.4563, 0.0005)
        min_lon, min_lat, max_lon, max_lat = [float(v) for v in bbox.split(",")]
        self.assertAlmostEqual(min_lon, 25.4558)
        self.assertAlmostEqual(min_lat, 45.4452)
        self.assertAlmostEqual(max_lon, 25.4568)
        self.assertAlmostEqual(max_lat, 45.4462)

    def test_picker_50m_cutoff_6y_cutoff_and_ordering(self) -> None:
        items = parse_mapillary(_load_fixture("mapillary_images.json"))
        now = datetime(2026, 11, 26, 12, 0, 0, tzinfo=timezone.utc)
        best = pick_best_mapillary_image(
            items,
            45.44572,
            25.45628,
            max_dist_m=50.0,
            max_age_years=6.0,
            now_utc=now,
        )
        self.assertIsNotNone(best)
        assert best is not None
        # mly_old_pano (>6y) and mly_far_pano (~80m) excluded;
        # mly_pano_best beats mly_nonpano_hq (pano first) and mly_pano_lowq (quality 0.85 > 0.40)
        self.assertEqual(best["image_id"], "mly_pano_best")

        # If only old or far items exist -> None
        only_far_or_old = [c for c in items if c["image_id"] in {"mly_old_pano", "mly_far_pano"}]
        self.assertIsNone(
            pick_best_mapillary_image(only_far_or_old, 45.44572, 25.45628, now_utc=now)
        )

        # Equal pano and quality -> newer captured_at wins; equal captured_at -> closer wins
        tie_items = [
            {
                "image_id": "older",
                "lat": 45.44572,
                "lon": 25.45628,
                "captured_at": 1730000000000,
                "is_pano": True,
                "quality_score": 0.8,
                "creator_username": "u1",
            },
            {
                "image_id": "newer_farther",
                "lat": 45.44585,
                "lon": 25.45628,
                "captured_at": 1740000000000,
                "is_pano": True,
                "quality_score": 0.8,
                "creator_username": "u2",
            },
            {
                "image_id": "newer_closer",
                "lat": 45.44573,
                "lon": 25.45628,
                "captured_at": 1740000000000,
                "is_pano": True,
                "quality_score": 0.8,
                "creator_username": "u3",
            },
        ]
        winner = pick_best_mapillary_image(tie_items, 45.44572, 25.45628, now_utc=now)
        self.assertIsNotNone(winner)
        assert winner is not None
        self.assertEqual(winner["image_id"], "newer_closer")

    def test_client_3x_retry_exhaustion_and_backoff(self) -> None:
        sleeps: list[float] = []
        attempts = 0

        def always_fail(url: str, headers: dict[str, str]) -> dict:
            nonlocal attempts
            attempts += 1
            raise urllib.error.URLError("temporary dns error")

        client = MapillaryClient(
            "TEST_TOKEN",
            http_get=always_fail,
            max_retries=3,
            backoff_base=0.25,
            sleeper=sleeps.append,
        )
        with self.assertRaises(urllib.error.URLError):
            client.fetch_nearby(45.4457, 25.4563)
        self.assertEqual(attempts, 4)  # 1 initial + 3 retries
        self.assertEqual(sleeps, [0.25, 0.5, 1.0])

    def test_process_trailheads_dry_run_tsv_report_and_apply(self) -> None:
        payload = _load_fixture("mapillary_images.json")
        now = datetime(2026, 11, 26, 12, 0, 0, tzinfo=timezone.utc)
        requested_urls: list[str] = []

        def fake_get(url: str, headers: dict[str, str]) -> dict:
            requested_urls.append(url)
            if "45.4452" in url:
                return payload
            return {"data": []}

        client = MapillaryClient("TEST_TOKEN", http_get=fake_get)
        trails = [
            {
                "id": "trail-1",
                "lat": 45.44572,
                "lon": 25.45628,
                "end_lat": 45.50000,
                "end_lon": 25.50000,
            }
        ]
        patches: list[tuple[str, dict]] = []

        with tempfile.TemporaryDirectory() as tmpdir:
            report_path = Path(tmpdir) / "report.tsv"
            results = process_trailheads(
                trails,
                client=client,
                dry_run=True,
                patch_fn=lambda tid, body: patches.append((tid, body)),
                report_path=report_path,
                now_utc=now,
            )
            self.assertEqual(len(patches), 0)
            self.assertEqual(len(results), 1)
            self.assertEqual(results[0]["start_image_id"], "mly_pano_best")
            self.assertEqual(results[0]["end_image_id"], "")
            self.assertIn(
                MAPILLARY_TRAILHEAD_FIELDS,
                urllib.parse.unquote(requested_urls[0]),
            )

            lines = report_path.read_text(encoding="utf-8").splitlines()
            self.assertEqual(lines[0], "trail_id\tstart_image_id\tend_image_id\tstatus")
            self.assertEqual(lines[1], "trail-1\tmly_pano_best\t\tmatched_start_only")

            # Apply mode PATCHes mapillary_start
            process_trailheads(
                trails,
                client=client,
                dry_run=False,
                patch_fn=lambda tid, body: patches.append((tid, body)),
                report_path=report_path,
                now_utc=now,
            )
            self.assertEqual(len(patches), 1)
            tid, body = patches[0]
            self.assertEqual(tid, "trail-1")
            self.assertEqual(
                body["mapillary_start"],
                {
                    "image_id": "mly_pano_best",
                    "lat": 45.4458,
                    "lon": 25.4564,
                    "captured_at": 1730419200000,
                    "is_pano": True,
                    "creator_username": "best_pano_user",
                },
            )
            self.assertNotIn("mapillary_end", body)

    def test_process_trailheads_stops_cleanly_on_429(self) -> None:
        now = datetime(2026, 11, 26, 12, 0, 0, tzinfo=timezone.utc)
        call_count = 0

        def get_with_429(url: str, headers: dict[str, str]) -> dict:
            nonlocal call_count
            call_count += 1
            raise urllib.error.HTTPError(url, 429, "Too Many Requests", {}, None)

        client = MapillaryClient("TEST_TOKEN", http_get=get_with_429)
        trails = [
            {"id": f"t-{i}", "lat": 45.44 + i * 0.01, "lon": 25.45}
            for i in range(12)
        ]

        with tempfile.TemporaryDirectory() as tmpdir:
            report_path = Path(tmpdir) / "rl.tsv"
            results = process_trailheads(
                trails,
                client=client,
                dry_run=True,
                report_path=report_path,
                max_workers=6,
                now_utc=now,
            )
            self.assertTrue(report_path.exists())
            statuses = {r["status"] for r in results}
            self.assertIn("rate_limited", statuses)
            self.assertLessEqual(call_count, 6)

    def test_fetch_published_trails_selects_remote_vs_local_endpoint(self) -> None:
        seen_urls: list[str] = []

        def fake_get(url: str) -> dict:
            seen_urls.append(url)
            return {"items": [{"id": "t1", "name": "Traseu"}], "totalPages": 1}

        remote = fetch_published_trails("https://trasee.skillfy.ro", http_get=fake_get)
        local = fetch_published_trails("http://127.0.0.1:8090", http_get=fake_get)
        self.assertEqual(len(remote), 1)
        self.assertEqual(len(local), 1)
        self.assertTrue(seen_urls[0].startswith("https://trasee.skillfy.ro/api/v1/trail?"))
        self.assertTrue(
            seen_urls[1].startswith("http://127.0.0.1:8090/api/collections/trails/records?")
        )

    def test_parse_args_accepts_dry_run_and_report_tsv_alias(self) -> None:
        args = parse_args(["--dry-run", "--report-tsv", "/tmp/out.tsv", "--limit", "10"])
        self.assertTrue(args.dry_run)
        self.assertFalse(args.apply)
        self.assertEqual(args.report, "/tmp/out.tsv")
        self.assertEqual(args.limit, 10)


if __name__ == "__main__":
    unittest.main()
