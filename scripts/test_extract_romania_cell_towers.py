#!/usr/bin/env python3
from __future__ import annotations

import contextlib
import io
import json
import math
import os
from pathlib import Path
import sys
import tempfile
import unittest
from unittest import mock
import urllib.error
import urllib.parse

SCRIPTS_DIR = Path(__file__).resolve().parent
REPO_ROOT = SCRIPTS_DIR.parent
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

import extract_romania_cell_towers  # noqa: E402
from extract_romania_cell_towers import (  # noqa: E402
    CARRIER_DIGI,
    CARRIER_GENERIC,
    CARRIER_ORANGE,
    CARRIER_TELEKOM,
    CARRIER_VODAFONE,
    SOURCE_OCID,
    SOURCE_OSM,
    classify_osm_landmark,
    classify_osm_telecom_feature,
    deduplicate_towers,
    haversine_meters,
    parse_height_meters,
)

WEB_EMERGENCY_JSON = REPO_ROOT / "web" / "static" / "data" / "romania_emergency_112.json"
APP_EMERGENCY_JSON = REPO_ROOT / "app" / "assets" / "data" / "romania_emergency_112.json"


class TestExtractRomaniaCellTowers(unittest.TestCase):
    def test_parse_height_meters_handles_units_and_bounds(self) -> None:
        self.assertEqual(parse_height_meters("35 m", default_m=22), 35)
        self.assertEqual(parse_height_meters("42.6m", default_m=22), 43)
        self.assertEqual(parse_height_meters("invalid", default_m=28), 28)
        self.assertEqual(parse_height_meters("400", default_m=22), 120)
        self.assertEqual(parse_height_meters("2", default_m=22), 8)

    def test_classify_osm_telecom_accepts_mobile_masts_and_rejects_disused_or_lighting(self) -> None:
        res = classify_osm_telecom_feature({
            "man_made": "communications_tower",
            "operator": "Orange România; Vodafone",
            "height": "48 m",
        })
        self.assertIsNotNone(res)
        assert res is not None
        h, mask = res
        self.assertEqual(h, 48)
        self.assertEqual(mask, CARRIER_ORANGE | CARRIER_VODAFONE)

        mast = classify_osm_telecom_feature({
            "man_made": "mast",
            "tower:type": "communication",
            "operator": "RCS & RDS Digi Mobil",
        })
        self.assertEqual(mast, (22, CARRIER_DIGI))

        telekom = classify_osm_telecom_feature({
            "communication:mobile_phone": "yes",
            "operator": "Telekom Romania Mobile",
        })
        self.assertEqual(telekom, (15, CARRIER_TELEKOM))

        generic = classify_osm_telecom_feature({
            "man_made": "tower",
            "tower:type": "communication",
        })
        self.assertEqual(generic, (28, CARRIER_GENERIC))

        self.assertIsNone(classify_osm_telecom_feature({
            "man_made": "mast",
            "tower:type": "lighting",
        }))
        self.assertIsNone(classify_osm_telecom_feature({
            "disused:man_made": "mast",
            "communication:mobile_phone": "yes",
        }))
        self.assertIsNone(classify_osm_telecom_feature({
            "man_made": "tower",
            "tower:type": "communication",
            "communication:mobile_phone": "no",
        }))

    def test_classify_osm_landmark_extracts_named_peaks_and_saddles(self) -> None:
        self.assertEqual(
            classify_osm_landmark({"natural": "peak", "name": "Vârful Omu", "ele": "2505"}),
            (1, "Vârful Omu", 2505),
        )
        self.assertEqual(
            classify_osm_landmark({"natural": "saddle", "name:ro": "Șaua Caprei", "ele": "2315 m"}),
            (2, "Șaua Caprei", 2315),
        )
        self.assertIsNone(classify_osm_landmark({"natural": "peak"}))

    def test_deduplicate_towers_prefers_osm_over_opencellid_within_350m(self) -> None:
        raw = [
            # (lat, lon, ele_m, height_m, carrier_mask, source_flag)
            (45.44180, 25.48910, 2495, 80, CARRIER_ORANGE, SOURCE_OSM),
            (45.44185, 25.48915, 2495, 22, CARRIER_VODAFONE, SOURCE_OSM),  # <15m away -> merge mask & max height
            (45.44300, 25.49000, 2480, 22, CARRIER_DIGI, SOURCE_OCID),     # ~150m from OSM -> absorbed
        ]
        deduped = deduplicate_towers(raw)
        self.assertEqual(len(deduped), 1)
        lat_e5, lon_e5, ele_m, h_m, mask, src = deduped[0]
        self.assertEqual((lat_e5, lon_e5, ele_m, h_m, src), (4544180, 2548910, 2495, 80, SOURCE_OSM))
        self.assertEqual(mask, CARRIER_ORANGE | CARRIER_VODAFONE | CARRIER_DIGI)

    def test_generated_emergency_112_bundles_match_and_cover_major_carpathian_relays(self) -> None:
        if not WEB_EMERGENCY_JSON.exists() or not APP_EMERGENCY_JSON.exists():
            self.skipTest("romania_emergency_112.json bundles not yet generated")
        web_bytes = WEB_EMERGENCY_JSON.read_bytes()
        app_bytes = APP_EMERGENCY_JSON.read_bytes()
        self.assertEqual(web_bytes, app_bytes, "web and app romania_emergency_112.json must be byte-identical")

        data = json.loads(web_bytes.decode("utf-8"))
        self.assertEqual(data["v"], 1)
        self.assertGreaterEqual(len(data["towers"]), 25)
        self.assertGreaterEqual(len(data["peaks"]), 25)

        for row in data["towers"]:
            self.assertEqual(len(row), 6)
            lat_e5, lon_e5, ele_m, h_m, mask, src = row
            self.assertTrue(4340000 <= lat_e5 <= 4850000)
            self.assertTrue(2000000 <= lon_e5 <= 3000000)
            self.assertTrue(-50 <= ele_m <= 2600)
            self.assertTrue(8 <= h_m <= 120)
            self.assertGreater(mask, 0)
            self.assertIn(src, (SOURCE_OSM, SOURCE_OCID))

        # Verify key Carpathian relays exist within 3 km of summit coordinates
        expected_relays = [
            ("Coștila", 45.42339, 25.48811),
            ("Cozia", 45.32100, 24.33700),
            ("Parâng", 45.38450, 23.47152),
            ("Rarău", 47.45194, 25.57444),
            ("Semenic", 45.18056, 22.05611),
            ("Vlădeasa", 46.75917, 22.79417),
            ("Postăvaru", 45.56861, 25.56750),
            ("Toaca/Ceahlău", 46.97722, 25.94889),
            ("Babele", 45.40812, 25.47450),
            ("Bâlea", 45.60389, 24.61639),
            ("Păltiniș", 45.65290, 23.93311),
            ("Rânca", 45.29462, 23.68387),
            ("Straja", 45.32123, 23.23679),
            ("Gutâi/Igniș", 47.73583, 23.68056),
            ("Heniu", 47.27389, 24.73528),
            ("Harghita-Mădăraș", 46.45611, 25.57667),
        ]
        for label, rlat, rlon in expected_relays:
            min_d = min(
                haversine_meters(rlat, rlon, t[0] / 1e5, t[1] / 1e5)
                for t in data["towers"]
            )
            self.assertLessEqual(min_d, 3_000.0, f"Missing Carpathian telecom relay near {label} (min_d={min_d:.0f}m)")

    def test_online_failure_without_seed_curated_exits_nonzero_and_preserves_output(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            tmp_dir = Path(tmp)
            out_web = tmp_dir / "web_emergency_112.json"
            out_app = tmp_dir / "app_emergency_112.json"
            dem_dir = tmp_dir / "dem"
            sentinel_web = b'{"sentinel":"existing-web-112-towers"}\n'
            sentinel_app = b'{"sentinel":"existing-app-112-towers"}\n'
            out_web.write_bytes(sentinel_web)
            out_app.write_bytes(sentinel_app)

            stderr_buf = io.StringIO()
            with (
                mock.patch.object(
                    extract_romania_cell_towers,
                    "fetch_online_romania_towers_and_landmarks",
                    side_effect=RuntimeError("simulated QLever connection reset"),
                ) as mock_fetch,
                mock.patch.object(
                    sys,
                    "argv",
                    [
                        "extract_romania_cell_towers.py",
                        "--online",
                        "--dem-dir",
                        str(dem_dir),
                        "--out-web",
                        str(out_web),
                        "--out-app",
                        str(out_app),
                    ],
                ),
                contextlib.redirect_stdout(io.StringIO()),
                contextlib.redirect_stderr(stderr_buf),
            ):
                with self.assertRaises(SystemExit) as cm:
                    extract_romania_cell_towers.main()

            self.assertIsNotNone(cm.exception.code)
            self.assertNotEqual(cm.exception.code, 0)
            mock_fetch.assert_called_once()
            self.assertTrue(stderr_buf.getvalue().strip())
            self.assertEqual(out_web.read_bytes(), sentinel_web)
            self.assertEqual(out_app.read_bytes(), sentinel_app)
            self.assertEqual([p.name for p in tmp_dir.iterdir() if p.name.endswith(".tmp")], [])

    def test_seed_curated_succeeds_and_writes_atomically_without_orphan_tmp(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            tmp_dir = Path(tmp)
            out_web = tmp_dir / "web_emergency_112.json"
            out_app = tmp_dir / "app_emergency_112.json"
            replace_calls: list[tuple[Path, Path]] = []
            real_replace = os.replace

            def spy_replace(src: os.PathLike[str] | str, dst: os.PathLike[str] | str) -> None:
                src_p, dst_p = Path(src), Path(dst)
                self.assertTrue(src_p.exists(), "Temp file must exist before os.replace")
                self.assertEqual(src_p.parent.resolve(), tmp_dir.resolve())
                self.assertTrue(src_p.name.endswith(".tmp"))
                replace_calls.append((src_p, dst_p))
                real_replace(src, dst)

            with (
                mock.patch("os.replace", side_effect=spy_replace),
                mock.patch.object(
                    sys,
                    "argv",
                    [
                        "extract_romania_cell_towers.py",
                        "--seed-curated",
                        "--out-web",
                        str(out_web),
                        "--out-app",
                        str(out_app),
                    ],
                ),
                contextlib.redirect_stdout(io.StringIO()),
                contextlib.redirect_stderr(io.StringIO()),
            ):
                extract_romania_cell_towers.main()

            self.assertEqual(len(replace_calls), 2)
            self.assertEqual(
                [dst.resolve() for _, dst in replace_calls],
                [out_web.resolve(), out_app.resolve()],
            )
            self.assertEqual([p.name for p in tmp_dir.iterdir() if p.name.endswith(".tmp")], [])
            self.assertEqual(out_web.read_bytes(), out_app.read_bytes())
            data = json.loads(out_web.read_text(encoding="utf-8"))
            self.assertEqual(data["v"], 1)
            self.assertGreaterEqual(len(data["towers"]), 25)

            sentinel = b'{"sentinel":"preserve-on-replace-error"}\n'
            out_web.write_bytes(sentinel)
            with (
                mock.patch("os.replace", side_effect=OSError("simulated replace failure")),
                mock.patch.object(
                    sys,
                    "argv",
                    [
                        "extract_romania_cell_towers.py",
                        "--seed-curated",
                        "--out-web",
                        str(out_web),
                        "--out-app",
                        str(out_app),
                    ],
                ),
                contextlib.redirect_stdout(io.StringIO()),
                contextlib.redirect_stderr(io.StringIO()),
            ):
                with self.assertRaises(OSError):
                    extract_romania_cell_towers.main()

            self.assertEqual(out_web.read_bytes(), sentinel)
            self.assertEqual([p.name for p in tmp_dir.iterdir() if p.name.endswith(".tmp")], [])

    @staticmethod
    def _make_existing_emergency_bytes(tower_count: int, peak_count: int = 100) -> bytes:
        payload = {
            "v": 1,
            "generatedAt": "2026-11-18T00:00:00Z",
            "attribution": "© OpenStreetMap contributors (ODbL)",
            "towers": [
                [4540000 + (i % 10) * 100, 2540000 + (i // 10) * 100, 1200, 35, 15, 1]
                for i in range(tower_count)
            ],
            "peaks": [
                [4550000 + (i % 10) * 100, 2450000 + (i // 10) * 100, 1800, 1, f"Vf. Existing {i}"]
                for i in range(peak_count)
            ],
        }
        return json.dumps(payload, ensure_ascii=False, separators=(",", ":")).encode("utf-8")

    @staticmethod
    def _mock_qlever_urlopen(tower_count: int, peak_count: int):
        tower_uris = [f"https://www.openstreetmap.org/node/{300000 + i}" for i in range(tower_count)]

        def fake_urlopen(req, *args, **kwargs):
            form = urllib.parse.parse_qs(req.data.decode("utf-8"))
            query = form["query"][0]
            if "SELECT DISTINCT ?item" in query:
                bindings = [{"item": {"value": u}} for u in tower_uris]
            elif "SELECT ?item ?p ?o" in query:
                bindings = []
                for idx, u in enumerate(tower_uris):
                    bindings.append(
                        {
                            "item": {"value": u},
                            "p": {"value": "https://www.openstreetmap.org/wiki/Key:man_made"},
                            "o": {"value": "communications_tower"},
                        }
                    )
                    bindings.append(
                        {
                            "item": {"value": u},
                            "p": {"value": "https://www.openstreetmap.org/wiki/Key:operator"},
                            "o": {"value": "Orange"},
                        }
                    )
            elif "SELECT ?item ?wkt" in query:
                bindings = [
                    {
                        "item": {"value": u},
                        "wkt": {"value": f"POINT({24.5 + (idx // 10) * 0.03:.5f} {45.5 + (idx % 10) * 0.03:.5f})"},
                    }
                    for idx, u in enumerate(tower_uris)
                ]
            elif "SELECT ?item ?nat ?tour" in query:
                bindings = [
                    {
                        "item": {"value": f"https://www.openstreetmap.org/node/{400000 + idx}"},
                        "nat": {"value": "peak"},
                        "name": {"value": f"Vf. Online {idx}"},
                        "ele": {"value": str(1200 + idx)},
                        "wkt": {"value": f"POINT({24.2 + (idx // 10) * 0.03:.5f} {45.2 + (idx % 10) * 0.03:.5f})"},
                    }
                    for idx in range(peak_count)
                ]
            else:
                bindings = []

            body = json.dumps({"results": {"bindings": bindings}}).encode("utf-8")

            class _FakeResp:
                status = 200

                def read(self) -> bytes:
                    return body

                def __enter__(self) -> "_FakeResp":
                    return self

                def __exit__(self, *exc: object) -> None:
                    return None

            return _FakeResp()

        return fake_urlopen

    def test_online_empty_result_exits_nonzero_and_preserves_existing_outputs(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            tmp_dir = Path(tmp)
            out_web = tmp_dir / "web_emergency_112.json"
            out_app = tmp_dir / "app_emergency_112.json"
            dem_dir = tmp_dir / "dem"
            existing_bytes = self._make_existing_emergency_bytes(100, 100)
            out_web.write_bytes(existing_bytes)
            out_app.write_bytes(existing_bytes)

            stderr_buf = io.StringIO()
            with (
                mock.patch("urllib.request.urlopen", side_effect=self._mock_qlever_urlopen(0, 0)),
                mock.patch.object(extract_romania_cell_towers.DemTileCache, "ensure_tiles"),
                mock.patch.object(extract_romania_cell_towers.DemTileCache, "sample", return_value=1200.0),
                mock.patch.object(
                    sys,
                    "argv",
                    [
                        "extract_romania_cell_towers.py",
                        "--online",
                        "--dem-dir",
                        str(dem_dir),
                        "--out-web",
                        str(out_web),
                        "--out-app",
                        str(out_app),
                    ],
                ),
                contextlib.redirect_stdout(io.StringIO()),
                contextlib.redirect_stderr(stderr_buf),
            ):
                with self.assertRaises(SystemExit) as cm:
                    extract_romania_cell_towers.main()

            self.assertEqual(cm.exception.code, 1)
            self.assertTrue(stderr_buf.getvalue().strip())
            self.assertEqual(out_web.read_bytes(), existing_bytes)
            self.assertEqual(out_app.read_bytes(), existing_bytes)
            self.assertEqual([p.name for p in tmp_dir.iterdir() if p.name.endswith(".tmp")], [])

    def test_online_below_half_existing_count_exits_nonzero_and_preserves_existing_outputs(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            tmp_dir = Path(tmp)
            out_web = tmp_dir / "web_emergency_112.json"
            out_app = tmp_dir / "app_emergency_112.json"
            dem_dir = tmp_dir / "dem"
            existing_bytes = self._make_existing_emergency_bytes(100, 100)
            out_web.write_bytes(existing_bytes)
            out_app.write_bytes(existing_bytes)

            stderr_buf = io.StringIO()
            with (
                mock.patch("urllib.request.urlopen", side_effect=self._mock_qlever_urlopen(10, 10)),
                mock.patch.object(extract_romania_cell_towers.DemTileCache, "ensure_tiles"),
                mock.patch.object(extract_romania_cell_towers.DemTileCache, "sample", return_value=1200.0),
                mock.patch.object(
                    sys,
                    "argv",
                    [
                        "extract_romania_cell_towers.py",
                        "--online",
                        "--dem-dir",
                        str(dem_dir),
                        "--out-web",
                        str(out_web),
                        "--out-app",
                        str(out_app),
                    ],
                ),
                contextlib.redirect_stdout(io.StringIO()),
                contextlib.redirect_stderr(stderr_buf),
            ):
                with self.assertRaises(SystemExit) as cm:
                    extract_romania_cell_towers.main()

            self.assertEqual(cm.exception.code, 1)
            self.assertTrue(stderr_buf.getvalue().strip())
            self.assertEqual(out_web.read_bytes(), existing_bytes)
            self.assertEqual(out_app.read_bytes(), existing_bytes)
            self.assertEqual([p.name for p in tmp_dir.iterdir() if p.name.endswith(".tmp")], [])

    def test_online_empty_result_with_no_existing_file_exits_nonzero_without_writing(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            tmp_dir = Path(tmp)
            out_web = tmp_dir / "web_emergency_112.json"
            out_app = tmp_dir / "app_emergency_112.json"
            dem_dir = tmp_dir / "dem"

            stderr_buf = io.StringIO()
            with (
                mock.patch("urllib.request.urlopen", side_effect=self._mock_qlever_urlopen(0, 0)),
                mock.patch.object(extract_romania_cell_towers.DemTileCache, "ensure_tiles"),
                mock.patch.object(extract_romania_cell_towers.DemTileCache, "sample", return_value=1200.0),
                mock.patch.object(
                    sys,
                    "argv",
                    [
                        "extract_romania_cell_towers.py",
                        "--online",
                        "--dem-dir",
                        str(dem_dir),
                        "--out-web",
                        str(out_web),
                        "--out-app",
                        str(out_app),
                    ],
                ),
                contextlib.redirect_stdout(io.StringIO()),
                contextlib.redirect_stderr(stderr_buf),
            ):
                with self.assertRaises(SystemExit) as cm:
                    extract_romania_cell_towers.main()

            self.assertEqual(cm.exception.code, 1)
            self.assertTrue(stderr_buf.getvalue().strip())
            self.assertFalse(out_web.exists())
            self.assertFalse(out_app.exists())

    def test_online_at_least_half_existing_count_and_fresh_nonempty_succeed(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            tmp_dir = Path(tmp)
            out_web = tmp_dir / "web_emergency_112.json"
            out_app = tmp_dir / "app_emergency_112.json"
            dem_dir = tmp_dir / "dem"
            existing_bytes = self._make_existing_emergency_bytes(100, 100)
            out_web.write_bytes(existing_bytes)
            out_app.write_bytes(existing_bytes)

            with (
                mock.patch("urllib.request.urlopen", side_effect=self._mock_qlever_urlopen(50, 50)),
                mock.patch.object(extract_romania_cell_towers.DemTileCache, "ensure_tiles"),
                mock.patch.object(extract_romania_cell_towers.DemTileCache, "sample", return_value=1200.0),
                mock.patch.object(
                    sys,
                    "argv",
                    [
                        "extract_romania_cell_towers.py",
                        "--online",
                        "--dem-dir",
                        str(dem_dir),
                        "--out-web",
                        str(out_web),
                        "--out-app",
                        str(out_app),
                    ],
                ),
                contextlib.redirect_stdout(io.StringIO()),
                contextlib.redirect_stderr(io.StringIO()),
            ):
                extract_romania_cell_towers.main()

            self.assertEqual(out_web.read_bytes(), out_app.read_bytes())
            data = json.loads(out_web.read_text(encoding="utf-8"))
            self.assertGreaterEqual(len(data["towers"]), 50)
            self.assertGreaterEqual(len(data["peaks"]), 50)

            fresh_web = tmp_dir / "fresh_web.json"
            fresh_app = tmp_dir / "fresh_app.json"
            with (
                mock.patch("urllib.request.urlopen", side_effect=self._mock_qlever_urlopen(5, 5)),
                mock.patch.object(extract_romania_cell_towers.DemTileCache, "ensure_tiles"),
                mock.patch.object(extract_romania_cell_towers.DemTileCache, "sample", return_value=1200.0),
                mock.patch.object(
                    sys,
                    "argv",
                    [
                        "extract_romania_cell_towers.py",
                        "--online",
                        "--dem-dir",
                        str(dem_dir),
                        "--out-web",
                        str(fresh_web),
                        "--out-app",
                        str(fresh_app),
                    ],
                ),
                contextlib.redirect_stdout(io.StringIO()),
                contextlib.redirect_stderr(io.StringIO()),
            ):
                extract_romania_cell_towers.main()

            fresh_data = json.loads(fresh_web.read_text(encoding="utf-8"))
            self.assertGreater(len(fresh_data["towers"]), 25)

    def test_explicit_seed_only_still_overwrites_when_requested_offline(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            tmp_dir = Path(tmp)
            out_web = tmp_dir / "web_emergency_112.json"
            out_app = tmp_dir / "app_emergency_112.json"
            existing_bytes = self._make_existing_emergency_bytes(100, 100)
            out_web.write_bytes(existing_bytes)
            out_app.write_bytes(existing_bytes)

            with (
                mock.patch.object(
                    sys,
                    "argv",
                    [
                        "extract_romania_cell_towers.py",
                        "--seed-only",
                        "--out-web",
                        str(out_web),
                        "--out-app",
                        str(out_app),
                    ],
                ),
                contextlib.redirect_stdout(io.StringIO()),
                contextlib.redirect_stderr(io.StringIO()),
            ):
                extract_romania_cell_towers.main()

            data = json.loads(out_web.read_text(encoding="utf-8"))
            self.assertGreaterEqual(len(data["towers"]), 25)
            self.assertEqual(out_web.read_bytes(), out_app.read_bytes())

    def test_online_failure_with_seed_curated_refuses_to_overwrite_existing_data(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            tmp_dir = Path(tmp)
            out_web = tmp_dir / "web_emergency_112.json"
            out_app = tmp_dir / "app_emergency_112.json"
            dem_dir = tmp_dir / "dem"
            existing_web = self._make_existing_emergency_bytes(100, 100)
            existing_app = self._make_existing_emergency_bytes(100, 100)
            out_web.write_bytes(existing_web)
            out_app.write_bytes(existing_app)

            for simulated_exc in (
                urllib.error.URLError("simulated QLever network outage"),
                TimeoutError("simulated QLever timeout"),
                RuntimeError("simulated QLever connection reset"),
            ):
                stderr_buf = io.StringIO()
                with (
                    mock.patch.object(
                        extract_romania_cell_towers,
                        "fetch_online_romania_towers_and_landmarks",
                        side_effect=simulated_exc,
                    ) as mock_fetch,
                    mock.patch.object(
                        sys,
                        "argv",
                        [
                            "extract_romania_cell_towers.py",
                            "--online",
                            "--seed-curated",
                            "--dem-dir",
                            str(dem_dir),
                            "--out-web",
                            str(out_web),
                            "--out-app",
                            str(out_app),
                        ],
                    ),
                    contextlib.redirect_stdout(io.StringIO()),
                    contextlib.redirect_stderr(stderr_buf),
                ):
                    with self.assertRaises(SystemExit) as cm:
                        extract_romania_cell_towers.main()

                self.assertEqual(cm.exception.code, 1)
                mock_fetch.assert_called_once()
                self.assertIn("Error", stderr_buf.getvalue())
                self.assertEqual(out_web.read_bytes(), existing_web)
                self.assertEqual(out_app.read_bytes(), existing_app)
                self.assertEqual([p.name for p in tmp_dir.iterdir() if p.name.endswith(".tmp")], [])

            missing_web = tmp_dir / "missing_web_emergency_112.json"
            stderr_buf = io.StringIO()
            with (
                mock.patch.object(
                    extract_romania_cell_towers,
                    "fetch_online_romania_towers_and_landmarks",
                    side_effect=urllib.error.URLError("simulated outage"),
                ),
                mock.patch.object(
                    sys,
                    "argv",
                    [
                        "extract_romania_cell_towers.py",
                        "--online",
                        "--seed-curated",
                        "--dem-dir",
                        str(dem_dir),
                        "--out-web",
                        str(missing_web),
                        "--out-app",
                        str(out_app),
                    ],
                ),
                contextlib.redirect_stdout(io.StringIO()),
                contextlib.redirect_stderr(stderr_buf),
            ):
                with self.assertRaises(SystemExit) as cm:
                    extract_romania_cell_towers.main()

            self.assertEqual(cm.exception.code, 1)
            self.assertTrue(stderr_buf.getvalue().strip())
            self.assertFalse(missing_web.exists())
            self.assertEqual(out_app.read_bytes(), existing_app)

    def test_online_failure_with_seed_curated_falls_back_when_output_missing_empty_or_corrupt(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            tmp_dir = Path(tmp)
            dem_dir = tmp_dir / "dem"

            for case_name, initial_bytes in (
                ("missing", None),
                ("empty_file", b""),
                ("corrupt_json", b"{not-valid-json"),
                ("zero_rows", b'{"v":1,"towers":[],"peaks":[]}'),
            ):
                out_web = tmp_dir / f"{case_name}_web.json"
                out_app = tmp_dir / f"{case_name}_app.json"
                if initial_bytes is not None:
                    out_web.write_bytes(initial_bytes)
                    out_app.write_bytes(initial_bytes)

                with (
                    mock.patch.object(
                        extract_romania_cell_towers,
                        "fetch_online_romania_towers_and_landmarks",
                        side_effect=urllib.error.URLError("simulated offline build"),
                    ),
                    mock.patch.object(
                        sys,
                        "argv",
                        [
                            "extract_romania_cell_towers.py",
                            "--online",
                            "--seed-curated",
                            "--dem-dir",
                            str(dem_dir),
                            "--out-web",
                            str(out_web),
                            "--out-app",
                            str(out_app),
                        ],
                    ),
                    contextlib.redirect_stdout(io.StringIO()),
                    contextlib.redirect_stderr(io.StringIO()),
                ):
                    extract_romania_cell_towers.main()

                data = json.loads(out_web.read_text(encoding="utf-8"))
                self.assertGreaterEqual(len(data["towers"]), 25, case_name)
                self.assertEqual(out_web.read_bytes(), out_app.read_bytes(), case_name)

    def test_missing_pbf_with_seed_curated_refuses_to_overwrite_existing_data(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            tmp_dir = Path(tmp)
            missing_pbf = tmp_dir / "missing-romania-latest.osm.pbf"
            out_web = tmp_dir / "web_emergency_112.json"
            out_app = tmp_dir / "app_emergency_112.json"
            dem_dir = tmp_dir / "dem"
            existing_web = self._make_existing_emergency_bytes(100, 100)
            existing_app = self._make_existing_emergency_bytes(100, 100)
            out_web.write_bytes(existing_web)
            out_app.write_bytes(existing_app)

            stderr_buf = io.StringIO()
            with (
                mock.patch.object(
                    sys,
                    "argv",
                    [
                        "extract_romania_cell_towers.py",
                        "--pbf",
                        str(missing_pbf),
                        "--seed-curated",
                        "--dem-dir",
                        str(dem_dir),
                        "--out-web",
                        str(out_web),
                        "--out-app",
                        str(out_app),
                    ],
                ),
                contextlib.redirect_stdout(io.StringIO()),
                contextlib.redirect_stderr(stderr_buf),
            ):
                with self.assertRaises(SystemExit) as cm:
                    extract_romania_cell_towers.main()

            self.assertEqual(cm.exception.code, 1)
            self.assertIn("Error", stderr_buf.getvalue())
            self.assertEqual(out_web.read_bytes(), existing_web)
            self.assertEqual(out_app.read_bytes(), existing_app)
            self.assertEqual([p.name for p in tmp_dir.iterdir() if p.name.endswith(".tmp")], [])

            missing_web = tmp_dir / "missing_web_emergency_112.json"
            stderr_buf = io.StringIO()
            with (
                mock.patch.object(
                    sys,
                    "argv",
                    [
                        "extract_romania_cell_towers.py",
                        "--pbf",
                        str(missing_pbf),
                        "--seed-curated",
                        "--dem-dir",
                        str(dem_dir),
                        "--out-web",
                        str(missing_web),
                        "--out-app",
                        str(out_app),
                    ],
                ),
                contextlib.redirect_stdout(io.StringIO()),
                contextlib.redirect_stderr(stderr_buf),
            ):
                with self.assertRaises(SystemExit) as cm:
                    extract_romania_cell_towers.main()

            self.assertEqual(cm.exception.code, 1)
            self.assertIn("Error", stderr_buf.getvalue())
            self.assertFalse(missing_web.exists())
            self.assertEqual(out_app.read_bytes(), existing_app)

            peaks_only_web = tmp_dir / "peaks_only_web.json"
            peaks_only_bytes = self._make_existing_emergency_bytes(0, 50)
            peaks_only_web.write_bytes(peaks_only_bytes)
            stderr_buf = io.StringIO()
            with (
                mock.patch.object(
                    sys,
                    "argv",
                    [
                        "extract_romania_cell_towers.py",
                        "--pbf",
                        str(missing_pbf),
                        "--seed-curated",
                        "--dem-dir",
                        str(dem_dir),
                        "--out-web",
                        str(peaks_only_web),
                    ],
                ),
                contextlib.redirect_stdout(io.StringIO()),
                contextlib.redirect_stderr(stderr_buf),
            ):
                with self.assertRaises(SystemExit) as cm:
                    extract_romania_cell_towers.main()

            self.assertEqual(cm.exception.code, 1)
            self.assertIn("Error", stderr_buf.getvalue())
            self.assertEqual(peaks_only_web.read_bytes(), peaks_only_bytes)

    def test_missing_pbf_with_seed_curated_falls_back_when_output_missing_empty_or_corrupt(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            tmp_dir = Path(tmp)
            missing_pbf = tmp_dir / "missing-romania-latest.osm.pbf"
            dem_dir = tmp_dir / "dem"

            for case_name, initial_bytes in (
                ("missing", None),
                ("empty_file", b""),
                ("corrupt_json", b"{not-valid-json"),
                ("zero_rows", b'{"v":1,"towers":[],"peaks":[]}'),
            ):
                out_web = tmp_dir / f"{case_name}_pbf_web.json"
                out_app = tmp_dir / f"{case_name}_pbf_app.json"
                if initial_bytes is not None:
                    out_web.write_bytes(initial_bytes)
                    out_app.write_bytes(initial_bytes)

                stderr_buf = io.StringIO()
                with (
                    mock.patch.object(
                        sys,
                        "argv",
                        [
                            "extract_romania_cell_towers.py",
                            "--pbf",
                            str(missing_pbf),
                            "--seed-curated",
                            "--dem-dir",
                            str(dem_dir),
                            "--out-web",
                            str(out_web),
                            "--out-app",
                            str(out_app),
                        ],
                    ),
                    contextlib.redirect_stdout(io.StringIO()),
                    contextlib.redirect_stderr(stderr_buf),
                ):
                    extract_romania_cell_towers.main()

                self.assertIn("Warning", stderr_buf.getvalue(), case_name)
                data = json.loads(out_web.read_text(encoding="utf-8"))
                self.assertGreaterEqual(len(data["towers"]), 25, case_name)
                self.assertEqual(out_web.read_bytes(), out_app.read_bytes(), case_name)

    def test_missing_pbf_with_seed_curated_allows_re_emitting_over_existing_seed_output(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            tmp_dir = Path(tmp)
            missing_pbf = tmp_dir / "missing-romania-latest.osm.pbf"
            dem_dir = tmp_dir / "dem"
            out_web = tmp_dir / "web_emergency_112.json"
            out_app = tmp_dir / "app_emergency_112.json"

            with (
                mock.patch.object(
                    sys,
                    "argv",
                    [
                        "extract_romania_cell_towers.py",
                        "--seed-curated",
                        "--dem-dir",
                        str(dem_dir),
                        "--out-web",
                        str(out_web),
                        "--out-app",
                        str(out_app),
                    ],
                ),
                contextlib.redirect_stdout(io.StringIO()),
                contextlib.redirect_stderr(io.StringIO()),
            ):
                extract_romania_cell_towers.main()

            seed_web = json.loads(out_web.read_text(encoding="utf-8"))
            seed_app = json.loads(out_app.read_text(encoding="utf-8"))
            seed_towers = len(seed_web["towers"])
            seed_peaks = len(seed_web["peaks"])
            self.assertGreater(seed_towers, 0)
            self.assertGreater(seed_peaks, 0)
            self.assertEqual(len(seed_app["towers"]), seed_towers)
            self.assertEqual(len(seed_app["peaks"]), seed_peaks)

            stderr_buf = io.StringIO()
            with (
                mock.patch.object(
                    sys,
                    "argv",
                    [
                        "extract_romania_cell_towers.py",
                        "--pbf",
                        str(missing_pbf),
                        "--seed-curated",
                        "--dem-dir",
                        str(dem_dir),
                        "--out-web",
                        str(out_web),
                        "--out-app",
                        str(out_app),
                    ],
                ),
                contextlib.redirect_stdout(io.StringIO()),
                contextlib.redirect_stderr(stderr_buf),
            ):
                extract_romania_cell_towers.main()

            self.assertIn("Warning", stderr_buf.getvalue())
            re_web = json.loads(out_web.read_text(encoding="utf-8"))
            re_app = json.loads(out_app.read_text(encoding="utf-8"))
            self.assertEqual(len(re_web["towers"]), seed_towers)
            self.assertEqual(len(re_web["peaks"]), seed_peaks)
            self.assertEqual(len(re_app["towers"]), seed_towers)
            self.assertEqual(len(re_app["peaks"]), seed_peaks)

    def test_ops19_curated_summit_coordinates_match_peaks_catalog_with_zero_drift(self) -> None:
        import extract_romania_peaks

        peaks_by_stem = {
            extract_romania_peaks._peak_stem(node.name): node
            for node in extract_romania_peaks.curated_carpathian_seed_peaks()
        }
        matched = 0
        for lat_e5, lon_e5, ele_m, kind, name in extract_romania_cell_towers.CURATED_CARPATHIAN_SEED["peaks"]:
            stem = extract_romania_peaks._peak_stem(name)
            canonical = peaks_by_stem.get(stem)
            if canonical is None:
                for k, v in peaks_by_stem.items():
                    if (stem.split()[0] in k or k.split()[0] in stem) and abs(v.ele - ele_m) <= 15:
                        canonical = v
                        break
            if canonical is None:
                continue
            matched += 1
            dist_m = haversine_meters(lat_e5 / 1e5, lon_e5 / 1e5, canonical.lat, canonical.lon)
            self.assertLessEqual(
                dist_m,
                1.0,
                f"OPS-19 drift for {name} vs {canonical.name}: {dist_m:.1f}m",
            )
            self.assertEqual(ele_m, int(round(canonical.ele)), f"Elevation mismatch for {name}")
        self.assertGreaterEqual(matched, 22)

    def test_ops21_pbf_matches_online_threshold_and_extracts_area_huts(self) -> None:
        import types

        class _Tag:
            def __init__(self, k: str, v: str) -> None:
                self.k = k
                self.v = v

        class _Loc:
            def __init__(self, lat: float, lon: float) -> None:
                self.lat = lat
                self.lon = lon

            def valid(self) -> bool:
                return True

        class _Node:
            def __init__(self, lat: float, lon: float, tags: dict[str, str]) -> None:
                self.location = _Loc(lat, lon)
                self.tags = [_Tag(k, v) for k, v in tags.items()]

        class _Area:
            def __init__(self, coords: list[tuple[float, float]], tags: dict[str, str]) -> None:
                self._ring = [types.SimpleNamespace(location=_Loc(lat, lon)) for lat, lon in coords]
                self.tags = [_Tag(k, v) for k, v in tags.items()]

            def from_way(self) -> bool:
                return True

            def outer_rings(self):
                return [self._ring]

        class _FakeSimpleHandler:
            def apply_file(self, _path: str, **_kwargs: object) -> None:
                # 500 m peak -> must be filtered out under shared MIN_LANDMARK_ELEVATION_M (650 m)
                self.node(_Node(45.50, 25.50, {"natural": "peak", "name": "Dealul Jos", "ele": "500"}))
                # 1850 m peak -> kept
                self.node(_Node(45.55, 25.60, {"natural": "peak", "name": "Vârful Înalt", "ele": "1850"}))
                # Area alpine hut (building polygon) at 520 m -> kept with centroid coords
                self.area(
                    _Area(
                        [(45.40, 25.46), (45.40, 25.48), (45.42, 25.48), (45.42, 25.46)],
                        {"tourism": "alpine_hut", "name": "Cabana Poligon", "ele": "520"},
                    )
                )
                # Area telecom tower -> kept
                self.area(
                    _Area(
                        [(45.43, 25.48), (45.43, 25.49), (45.44, 25.49), (45.44, 25.48)],
                        {"man_made": "communications_tower", "operator": "Orange"},
                    )
                )

        fake_osmium = types.SimpleNamespace(SimpleHandler=_FakeSimpleHandler)
        dem = mock.MagicMock()
        dem.sample.return_value = 1400.0

        with mock.patch.dict(sys.modules, {"osmium": fake_osmium}):
            towers, peaks = extract_romania_cell_towers.extract_from_pbf(Path("fake.osm.pbf"), dem)

        self.assertEqual(len(towers), 1)
        peak_names = [row[4] for row in peaks]
        self.assertIn("Vârful Înalt", peak_names)
        self.assertIn("Cabana Poligon", peak_names)
        self.assertNotIn("Dealul Jos", peak_names)
        hut_row = next(row for row in peaks if row[4] == "Cabana Poligon")
        self.assertEqual(hut_row[0], 4541000)
        self.assertEqual(hut_row[1], 2547000)
        self.assertEqual(hut_row[3], 3)

    def test_ops21_online_falls_back_to_overpass_when_qlever_fails(self) -> None:
        overpass_payload = {
            "elements": [
                {
                    "type": "node",
                    "lat": 45.42339,
                    "lon": 25.48811,
                    "tags": {"man_made": "communications_tower", "operator": "Vodafone", "height": "50"},
                },
                {
                    "type": "node",
                    "lat": 45.50,
                    "lon": 25.50,
                    "tags": {"natural": "peak", "name": "Dealul Mic", "ele": "500"},
                },
                {
                    "type": "node",
                    "lat": 45.55,
                    "lon": 25.60,
                    "tags": {"natural": "peak", "name": "Vârful Mare", "ele": "1900"},
                },
                {
                    "type": "way",
                    "center": {"lat": 45.41, "lon": 25.47},
                    "tags": {"tourism": "wilderness_hut", "name": "Refugiul Test", "ele": "600"},
                },
            ]
        }
        calls: list[str] = []

        def fake_urlopen(req, *args, **kwargs):
            calls.append(req.full_url)
            if "qlever.dev" in req.full_url:
                raise urllib.error.URLError("simulated QLever outage")
            body = json.dumps(overpass_payload).encode("utf-8")

            class _FakeResp:
                def read(self) -> bytes:
                    return body

                def __enter__(self) -> "_FakeResp":
                    return self

                def __exit__(self, *exc: object) -> None:
                    return None

            return _FakeResp()

        dem = mock.MagicMock()
        dem.sample.return_value = 2498.0
        stderr_buf = io.StringIO()
        with (
            mock.patch("urllib.request.urlopen", side_effect=fake_urlopen),
            contextlib.redirect_stderr(stderr_buf),
        ):
            towers, peaks = extract_romania_cell_towers.fetch_online_romania_towers_and_landmarks(dem)

        self.assertEqual(len(calls), 2)
        self.assertIn("qlever.dev", calls[0])
        self.assertIn("overpass-api.de", calls[1])
        self.assertIn("falling back to Overpass", stderr_buf.getvalue())
        self.assertEqual(len(towers), 1)
        self.assertEqual(towers[0][3], 50)
        self.assertEqual(towers[0][4], CARRIER_VODAFONE)
        peak_names = [row[4] for row in peaks]
        self.assertEqual(peak_names, ["Vârful Mare", "Refugiul Test"])


if __name__ == "__main__":
    unittest.main()
