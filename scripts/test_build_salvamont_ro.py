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

import build_salvamont_ro  # noqa: E402
from build_salvamont_ro import (  # noqa: E402
    E164_RO_RE,
    build_dataset,
    classify_osm_element,
    deduplicate_points,
    haversine_meters,
    normalize_ro_phone,
)

CURATED_PATH = SCRIPTS_DIR / "salvamont_curated_directory.json"
WEB_SALVAMONT_JSON = REPO_ROOT / "web" / "src" / "lib" / "data" / "salvamont_ro.json"
APP_SALVAMONT_JSON = REPO_ROOT / "app" / "assets" / "data" / "salvamont_ro.json"


class BuildSalvamontRoTests(unittest.TestCase):
    def test_normalize_ro_phone_handles_valid_and_rejects_broken_osm_values(self) -> None:
        # Valid national & international formats
        self.assertEqual(normalize_ro_phone("0269 216 477"), "+40269216477")
        self.assertEqual(normalize_ro_phone("+40 728 770 627"), "+40728770627")
        self.assertEqual(normalize_ro_phone("0040-371-493-333"), "+40371493333")
        self.assertEqual(normalize_ro_phone("0741074884; 0SALVAMONT"), "+40741074884")
        # Vanity national dispatch (e.g. Arad 0SALVAMONT)
        self.assertEqual(normalize_ro_phone("0SALVAMONT"), "+40725826668")
        self.assertEqual(normalize_ro_phone("0-SALVAMONT (0725826668)"), "+40725826668")
        # Broken 9-digit OSM typo on way/1242742629 (Salvamont Voineasa) MUST be rejected!
        self.assertIsNone(normalize_ro_phone("072582668"))
        # Generic 112 is NOT a local Salvamont service phone
        self.assertIsNone(normalize_ro_phone("112"))
        self.assertIsNone(normalize_ro_phone(""))
        self.assertIsNone(normalize_ro_phone(None))

    def test_classify_osm_element_excludes_guideposts_routes_and_streets(self) -> None:
        self.assertIsNone(
            classify_osm_element({"tourism": "information", "information": "guidepost", "operator": "Salvamont"})
        )
        self.assertIsNone(
            classify_osm_element({"type": "route", "route": "hiking", "operator": "Salvamont Sibiu"})
        )
        self.assertIsNone(
            classify_osm_element({"highway": "residential", "name": "Strada Salvamont"})
        )
        self.assertEqual(
            classify_osm_element({"emergency": "mountain_rescue", "name": "Baza Salvamont Cota 1400"}),
            ("base", "24_7"),
        )
        self.assertEqual(
            classify_osm_element(
                {"amenity": "shelter", "shelter_type": "basic_hut", "name": "Refugiul Salvamont Mălăiești"}
            ),
            ("refuge", "shelter_unmanned"),
        )

    def test_deduplicate_points_collapses_glavoi_four_overlapping_osm_features(self) -> None:
        raw_glavoi = [
            {
                "osm_type": "node",
                "osm_id": "11292538119",
                "lat": 46.57774,
                "lon": 22.70443,
                "name": "Salvamont Glăvoi",
                "kind": "base",
                "permanence": "24_7",
                "ele": 1085,
                "osm_phone": None,
            },
            {
                "osm_type": "way",
                "osm_id": "301242103",
                "lat": 46.57779,
                "lon": 22.70443,
                "name": "Salvamont Glăvoi",
                "kind": "base",
                "permanence": "24_7",
                "ele": None,
                "osm_phone": None,
            },
            {
                "osm_type": "way",
                "osm_id": "301242104",
                "lat": 46.57773,
                "lon": 22.70451,
                "name": "Refugiul Salvamont - Salvaspeo Glăvoi",
                "kind": "base",
                "permanence": "24_7",
                "ele": None,
                "osm_phone": None,
            },
            {
                "osm_type": "way",
                "osm_id": "1163803257",
                "lat": 46.57784,
                "lon": 22.70457,
                "name": "",
                "kind": "base",
                "permanence": "24_7",
                "ele": None,
                "osm_phone": None,
            },
        ]
        merged = deduplicate_points(raw_glavoi, merge_radius_m=60.0)
        self.assertEqual(len(merged), 1)
        self.assertEqual(len(merged[0]["osmIds"]), 4)
        self.assertEqual(merged[0]["ele"], 1085)

    def test_build_dataset_validates_all_41_services_and_attaches_valid_e164_to_every_point(self) -> None:
        sample_osm = [
            {
                "type": "way",
                "id": 1242742629,
                "lat": 45.40081,
                "lon": 23.69584,
                "tags": {
                    "emergency": "mountain_rescue",
                    "name": "Salvamont Voineasa",
                    "phone": "072582668",  # Real broken 9-digit OSM value
                },
            },
            {
                "type": "node",
                "id": 888888,
                "lat": 46.46419,
                "lon": 22.26335,
                "tags": {
                    "emergency": "mountain_rescue",
                    "name": "Salvamont Arad Moneasa",
                    "phone": "0SALVAMONT",  # Real Arad vanity OSM value
                },
            },
            {
                "type": "tourism_guidepost_noise",
                "id": 999999,
                "lat": 45.41,
                "lon": 25.45,
                "tags": {"tourism": "information", "information": "guidepost", "operator": "Salvamont"},
            },
        ]
        dataset = build_dataset(CURATED_PATH, sample_osm, dem_dir=None)
        self.assertEqual(dataset["version"], 1)
        self.assertEqual(dataset["emergency112"], "112")
        self.assertEqual(dataset["nationalDispatchPhone"], "+40725826668")

        ansmr_services = [
            svc for svc in dataset["services"].values() if svc["level"] in ("county", "local")
        ]
        self.assertEqual(len(ansmr_services), 41)
        self.assertGreaterEqual(len(dataset["services"]), 42)
        self.assertGreaterEqual(len(dataset["points"]), 55)

        for sid, svc in dataset["services"].items():
            self.assertRegex(svc["primaryPhone"], E164_RO_RE, f"Invalid primaryPhone on {sid}")
            for sec in svc["secondaryPhones"]:
                self.assertRegex(sec, E164_RO_RE, f"Invalid secondaryPhone on {sid}")

        voineasa_pts = [p for p in dataset["points"] if "Voineasa" in p["name"]]
        self.assertTrue(len(voineasa_pts) >= 1)
        for pt in dataset["points"]:
            self.assertIn(pt["serviceId"], dataset["services"])
            if pt.get("directBasePhone"):
                self.assertRegex(pt["directBasePhone"], E164_RO_RE)
                self.assertNotEqual(pt["directBasePhone"], "+4072582668")

    def test_generated_web_and_app_bundles_match_and_satisfy_resolver_invariants(self) -> None:
        if not WEB_SALVAMONT_JSON.exists() or not APP_SALVAMONT_JSON.exists():
            self.skipTest("Generated salvamont_ro.json bundles not yet built")
        web_bytes = WEB_SALVAMONT_JSON.read_bytes()
        app_bytes = APP_SALVAMONT_JSON.read_bytes()
        self.assertEqual(web_bytes, app_bytes, "web and app salvamont_ro.json must be byte-identical")

        ds = json.loads(web_bytes.decode("utf-8"))
        self.assertGreaterEqual(len(ds["points"]), 55)

        # Verify Făgăraș Șaua Caprei (45.6005, 24.6285) nearest refuge contains "Fereastra Zmeilor"
        refuges = [p for p in ds["points"] if p["kind"] == "refuge"]
        nearest_refuge = min(
            refuges, key=lambda p: haversine_meters(45.6005, 24.6285, p["lat"], p["lon"])
        )
        self.assertIn("Fereastra Zmeilor", nearest_refuge["name"])

        # Verify Munții Măcin (45.2060, 28.1950) is > 35 km from operational Carpathian bases
        operational = [p for p in ds["points"] if p["kind"] != "refuge"]
        min_macin_m = min(haversine_meters(45.2060, 28.1950, p["lat"], p["lon"]) for p in operational)
        self.assertGreater(min_macin_m, 35_000.0)

        # Verify Păltiniș (45.6530, 23.9332) resolves cleanly to ro-sb-spj without false border split
        paltinis_sorted = sorted(
            operational, key=lambda p: haversine_meters(45.6530, 23.9332, p["lat"], p["lon"])
        )
        self.assertEqual(paltinis_sorted[0]["serviceId"], "ro-sb-spj")
        d1 = haversine_meters(45.6530, 23.9332, paltinis_sorted[0]["lat"], paltinis_sorted[0]["lon"])
        self.assertLess(d1, 150.0)
        for cand in paltinis_sorted[1:]:
            if cand["serviceId"] != "ro-sb-spj":
                d_other = haversine_meters(45.6530, 23.9332, cand["lat"], cand["lon"])
                self.assertGreater(d_other - d1, 3_500.0)
                break

    def test_online_failure_without_seed_curated_exits_nonzero_and_preserves_output(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            tmp_dir = Path(tmp)
            out_web = tmp_dir / "web_salvamont_ro.json"
            out_app = tmp_dir / "app_salvamont_ro.json"
            sentinel_web = b'{"sentinel":"existing-web-salvamont-data"}\n'
            sentinel_app = b'{"sentinel":"existing-app-salvamont-data"}\n'
            out_web.write_bytes(sentinel_web)
            out_app.write_bytes(sentinel_app)

            stderr_buf = io.StringIO()
            with (
                mock.patch.object(
                    build_salvamont_ro,
                    "fetch_online_qlever_osm",
                    side_effect=RuntimeError("simulated QLever and Overpass outage"),
                ) as mock_fetch,
                mock.patch.object(
                    sys,
                    "argv",
                    [
                        "build_salvamont_ro.py",
                        "--online",
                        "--curated",
                        str(CURATED_PATH),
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
                    build_salvamont_ro.main()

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
            out_web = tmp_dir / "web_salvamont_ro.json"
            out_app = tmp_dir / "app_salvamont_ro.json"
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
                        "build_salvamont_ro.py",
                        "--seed-curated",
                        "--curated",
                        str(CURATED_PATH),
                        "--out-web",
                        str(out_web),
                        "--out-app",
                        str(out_app),
                    ],
                ),
                contextlib.redirect_stdout(io.StringIO()),
                contextlib.redirect_stderr(io.StringIO()),
            ):
                build_salvamont_ro.main()

            self.assertEqual(len(replace_calls), 2)
            self.assertEqual(
                [dst.resolve() for _, dst in replace_calls],
                [out_web.resolve(), out_app.resolve()],
            )
            self.assertEqual([p.name for p in tmp_dir.iterdir() if p.name.endswith(".tmp")], [])
            self.assertEqual(out_web.read_bytes(), out_app.read_bytes())
            ds = json.loads(out_web.read_text(encoding="utf-8"))
            self.assertEqual(ds["version"], 1)
            self.assertGreaterEqual(len(ds["services"]), 42)

            sentinel = b'{"sentinel":"preserve-on-replace-error"}\n'
            out_web.write_bytes(sentinel)
            with (
                mock.patch("os.replace", side_effect=OSError("simulated replace failure")),
                mock.patch.object(
                    sys,
                    "argv",
                    [
                        "build_salvamont_ro.py",
                        "--seed-curated",
                        "--curated",
                        str(CURATED_PATH),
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
                    build_salvamont_ro.main()

            self.assertEqual(out_web.read_bytes(), sentinel)
            self.assertEqual([p.name for p in tmp_dir.iterdir() if p.name.endswith(".tmp")], [])

    @staticmethod
    def _make_existing_salvamont_bytes(point_count: int) -> bytes:
        payload = {
            "version": 1,
            "services": {},
            "points": [
                {
                    "id": f"base-{i}",
                    "name": f"Baza Salvamont Test {i}",
                    "kind": "base",
                    "permanence": "24_7",
                    "lat": 45.5 + (i % 10) * 0.02,
                    "lon": 24.5 + (i // 10) * 0.02,
                    "ele": 1200,
                    "massif": "Munții Făgăraș",
                    "countyCode": "SB",
                    "serviceId": "ro-sb-spj",
                    "osmIds": [f"node/{5000 + i}"],
                    "source": "osm+ansmr",
                }
                for i in range(point_count)
            ],
        }
        return (json.dumps(payload, ensure_ascii=False, indent=2) + "\n").encode("utf-8")

    @staticmethod
    def _mock_qlever_urlopen(item_count: int):
        uris = [f"https://www.openstreetmap.org/node/{200000 + i}" for i in range(item_count)]

        def fake_urlopen(req, *args, **kwargs):
            form = urllib.parse.parse_qs(req.data.decode("utf-8"))
            query = form["query"][0]
            if "SELECT DISTINCT ?item" in query:
                if 'emergency "mountain_rescue"' in query:
                    bindings = [{"item": {"value": u}} for u in uris]
                else:
                    bindings = []
            elif "SELECT ?item ?p ?o" in query:
                bindings = []
                for idx, u in enumerate(uris):
                    bindings.append(
                        {
                            "item": {"value": u},
                            "p": {"value": "https://www.openstreetmap.org/wiki/Key:emergency"},
                            "o": {"value": "mountain_rescue"},
                        }
                    )
                    bindings.append(
                        {
                            "item": {"value": u},
                            "p": {"value": "https://www.openstreetmap.org/wiki/Key:name"},
                            "o": {"value": f"Post Salvamont Online {idx}"},
                        }
                    )
            elif "SELECT ?item ?wkt" in query:
                bindings = [
                    {
                        "item": {"value": u},
                        "wkt": {"value": f"POINT({24.5 + (idx // 10) * 0.03:.5f} {45.5 + (idx % 10) * 0.03:.5f})"},
                    }
                    for idx, u in enumerate(uris)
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
            out_web = tmp_dir / "web_salvamont_ro.json"
            out_app = tmp_dir / "app_salvamont_ro.json"
            existing_bytes = self._make_existing_salvamont_bytes(40)
            out_web.write_bytes(existing_bytes)
            out_app.write_bytes(existing_bytes)

            stderr_buf = io.StringIO()
            with (
                mock.patch("urllib.request.urlopen", side_effect=self._mock_qlever_urlopen(0)),
                mock.patch.object(
                    sys,
                    "argv",
                    [
                        "build_salvamont_ro.py",
                        "--online",
                        "--curated",
                        str(CURATED_PATH),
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
                    build_salvamont_ro.main()

            self.assertEqual(cm.exception.code, 1)
            self.assertTrue(stderr_buf.getvalue().strip())
            self.assertEqual(out_web.read_bytes(), existing_bytes)
            self.assertEqual(out_app.read_bytes(), existing_bytes)
            self.assertEqual([p.name for p in tmp_dir.iterdir() if p.name.endswith(".tmp")], [])

    def test_online_below_half_existing_count_exits_nonzero_and_preserves_existing_outputs(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            tmp_dir = Path(tmp)
            out_web = tmp_dir / "web_salvamont_ro.json"
            out_app = tmp_dir / "app_salvamont_ro.json"
            existing_bytes = self._make_existing_salvamont_bytes(40)
            out_web.write_bytes(existing_bytes)
            out_app.write_bytes(existing_bytes)

            stderr_buf = io.StringIO()
            with (
                mock.patch("urllib.request.urlopen", side_effect=self._mock_qlever_urlopen(10)),
                mock.patch.object(
                    sys,
                    "argv",
                    [
                        "build_salvamont_ro.py",
                        "--online",
                        "--curated",
                        str(CURATED_PATH),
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
                    build_salvamont_ro.main()

            self.assertEqual(cm.exception.code, 1)
            self.assertTrue(stderr_buf.getvalue().strip())
            self.assertEqual(out_web.read_bytes(), existing_bytes)
            self.assertEqual(out_app.read_bytes(), existing_bytes)
            self.assertEqual([p.name for p in tmp_dir.iterdir() if p.name.endswith(".tmp")], [])

    def test_online_empty_result_with_no_existing_file_exits_nonzero_without_writing(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            tmp_dir = Path(tmp)
            out_web = tmp_dir / "web_salvamont_ro.json"
            out_app = tmp_dir / "app_salvamont_ro.json"

            stderr_buf = io.StringIO()
            with (
                mock.patch("urllib.request.urlopen", side_effect=self._mock_qlever_urlopen(0)),
                mock.patch.object(
                    sys,
                    "argv",
                    [
                        "build_salvamont_ro.py",
                        "--online",
                        "--curated",
                        str(CURATED_PATH),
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
                    build_salvamont_ro.main()

            self.assertEqual(cm.exception.code, 1)
            self.assertTrue(stderr_buf.getvalue().strip())
            self.assertFalse(out_web.exists())
            self.assertFalse(out_app.exists())

    def test_online_at_least_half_existing_count_and_fresh_nonempty_succeed(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            tmp_dir = Path(tmp)
            out_web = tmp_dir / "web_salvamont_ro.json"
            out_app = tmp_dir / "app_salvamont_ro.json"
            existing_bytes = self._make_existing_salvamont_bytes(40)
            out_web.write_bytes(existing_bytes)
            out_app.write_bytes(existing_bytes)

            with (
                mock.patch("urllib.request.urlopen", side_effect=self._mock_qlever_urlopen(20)),
                mock.patch.object(
                    sys,
                    "argv",
                    [
                        "build_salvamont_ro.py",
                        "--online",
                        "--curated",
                        str(CURATED_PATH),
                        "--out-web",
                        str(out_web),
                        "--out-app",
                        str(out_app),
                    ],
                ),
                contextlib.redirect_stdout(io.StringIO()),
                contextlib.redirect_stderr(io.StringIO()),
            ):
                build_salvamont_ro.main()

            self.assertEqual(out_web.read_bytes(), out_app.read_bytes())
            ds = json.loads(out_web.read_text(encoding="utf-8"))
            self.assertGreaterEqual(len(ds["points"]), 55)

            fresh_web = tmp_dir / "fresh_web.json"
            fresh_app = tmp_dir / "fresh_app.json"
            with (
                mock.patch("urllib.request.urlopen", side_effect=self._mock_qlever_urlopen(3)),
                mock.patch.object(
                    sys,
                    "argv",
                    [
                        "build_salvamont_ro.py",
                        "--online",
                        "--curated",
                        str(CURATED_PATH),
                        "--out-web",
                        str(fresh_web),
                        "--out-app",
                        str(fresh_app),
                    ],
                ),
                contextlib.redirect_stdout(io.StringIO()),
                contextlib.redirect_stderr(io.StringIO()),
            ):
                build_salvamont_ro.main()

            fresh_ds = json.loads(fresh_web.read_text(encoding="utf-8"))
            self.assertGreaterEqual(len(fresh_ds["points"]), 55)

    def test_explicit_seed_curated_still_overwrites_when_requested_offline(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            tmp_dir = Path(tmp)
            out_web = tmp_dir / "web_salvamont_ro.json"
            out_app = tmp_dir / "app_salvamont_ro.json"
            existing_bytes = self._make_existing_salvamont_bytes(40)
            out_web.write_bytes(existing_bytes)
            out_app.write_bytes(existing_bytes)

            with (
                mock.patch.object(
                    sys,
                    "argv",
                    [
                        "build_salvamont_ro.py",
                        "--seed-curated",
                        "--curated",
                        str(CURATED_PATH),
                        "--out-web",
                        str(out_web),
                        "--out-app",
                        str(out_app),
                    ],
                ),
                contextlib.redirect_stdout(io.StringIO()),
                contextlib.redirect_stderr(io.StringIO()),
            ):
                build_salvamont_ro.main()

            ds = json.loads(out_web.read_text(encoding="utf-8"))
            self.assertGreaterEqual(len(ds["points"]), 55)
            self.assertEqual(out_web.read_bytes(), out_app.read_bytes())

    def test_online_failure_with_seed_curated_refuses_to_overwrite_existing_data(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            tmp_dir = Path(tmp)
            out_web = tmp_dir / "web_salvamont_ro.json"
            out_app = tmp_dir / "app_salvamont_ro.json"
            existing_web = self._make_existing_salvamont_bytes(85)
            existing_app = self._make_existing_salvamont_bytes(85)
            out_web.write_bytes(existing_web)
            out_app.write_bytes(existing_app)

            for simulated_exc in (
                urllib.error.URLError("simulated QLever/Overpass network outage"),
                TimeoutError("simulated QLever/Overpass timeout"),
                RuntimeError("simulated QLever and Overpass outage"),
            ):
                stderr_buf = io.StringIO()
                with (
                    mock.patch.object(
                        build_salvamont_ro,
                        "fetch_online_qlever_osm",
                        side_effect=simulated_exc,
                    ) as mock_fetch,
                    mock.patch.object(
                        sys,
                        "argv",
                        [
                            "build_salvamont_ro.py",
                            "--online",
                            "--seed-curated",
                            "--curated",
                            str(CURATED_PATH),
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
                        build_salvamont_ro.main()

                self.assertEqual(cm.exception.code, 1)
                mock_fetch.assert_called_once()
                self.assertIn("Error", stderr_buf.getvalue())
                self.assertEqual(out_web.read_bytes(), existing_web)
                self.assertEqual(out_app.read_bytes(), existing_app)
                self.assertEqual([p.name for p in tmp_dir.iterdir() if p.name.endswith(".tmp")], [])

            missing_web = tmp_dir / "missing_web_salvamont_ro.json"
            stderr_buf = io.StringIO()
            with (
                mock.patch.object(
                    build_salvamont_ro,
                    "fetch_online_qlever_osm",
                    side_effect=urllib.error.URLError("simulated outage"),
                ),
                mock.patch.object(
                    sys,
                    "argv",
                    [
                        "build_salvamont_ro.py",
                        "--online",
                        "--seed-curated",
                        "--curated",
                        str(CURATED_PATH),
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
                    build_salvamont_ro.main()

            self.assertEqual(cm.exception.code, 1)
            self.assertTrue(stderr_buf.getvalue().strip())
            self.assertFalse(missing_web.exists())
            self.assertEqual(out_app.read_bytes(), existing_app)

    def test_online_failure_with_seed_curated_falls_back_when_output_missing_empty_or_corrupt(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            tmp_dir = Path(tmp)

            for case_name, initial_bytes in (
                ("missing", None),
                ("empty_file", b""),
                ("corrupt_json", b"{not-valid-json"),
                ("zero_rows", b'{"version":1,"services":{},"points":[]}\n'),
            ):
                out_web = tmp_dir / f"{case_name}_web.json"
                out_app = tmp_dir / f"{case_name}_app.json"
                if initial_bytes is not None:
                    out_web.write_bytes(initial_bytes)
                    out_app.write_bytes(initial_bytes)

                with (
                    mock.patch.object(
                        build_salvamont_ro,
                        "fetch_online_qlever_osm",
                        side_effect=urllib.error.URLError("simulated offline build"),
                    ),
                    mock.patch.object(
                        sys,
                        "argv",
                        [
                            "build_salvamont_ro.py",
                            "--online",
                            "--seed-curated",
                            "--curated",
                            str(CURATED_PATH),
                            "--out-web",
                            str(out_web),
                            "--out-app",
                            str(out_app),
                        ],
                    ),
                    contextlib.redirect_stdout(io.StringIO()),
                    contextlib.redirect_stderr(io.StringIO()),
                ):
                    build_salvamont_ro.main()

                ds = json.loads(out_web.read_text(encoding="utf-8"))
                self.assertGreaterEqual(len(ds["points"]), 55, case_name)
                self.assertEqual(out_web.read_bytes(), out_app.read_bytes(), case_name)

    def test_missing_pbf_with_seed_curated_refuses_to_overwrite_existing_data(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            tmp_dir = Path(tmp)
            missing_pbf = tmp_dir / "missing-romania-latest.osm.pbf"
            out_web = tmp_dir / "web_salvamont_ro.json"
            out_app = tmp_dir / "app_salvamont_ro.json"
            existing_web = self._make_existing_salvamont_bytes(85)
            existing_app = self._make_existing_salvamont_bytes(85)
            out_web.write_bytes(existing_web)
            out_app.write_bytes(existing_app)

            stderr_buf = io.StringIO()
            with (
                mock.patch.object(
                    sys,
                    "argv",
                    [
                        "build_salvamont_ro.py",
                        "--pbf",
                        str(missing_pbf),
                        "--seed-curated",
                        "--curated",
                        str(CURATED_PATH),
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
                    build_salvamont_ro.main()

            self.assertEqual(cm.exception.code, 1)
            self.assertIn("Error", stderr_buf.getvalue())
            self.assertEqual(out_web.read_bytes(), existing_web)
            self.assertEqual(out_app.read_bytes(), existing_app)
            self.assertEqual([p.name for p in tmp_dir.iterdir() if p.name.endswith(".tmp")], [])

            missing_web = tmp_dir / "missing_web_salvamont_ro.json"
            stderr_buf = io.StringIO()
            with (
                mock.patch.object(
                    sys,
                    "argv",
                    [
                        "build_salvamont_ro.py",
                        "--pbf",
                        str(missing_pbf),
                        "--seed-curated",
                        "--curated",
                        str(CURATED_PATH),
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
                    build_salvamont_ro.main()

            self.assertEqual(cm.exception.code, 1)
            self.assertIn("Error", stderr_buf.getvalue())
            self.assertFalse(missing_web.exists())
            self.assertEqual(out_app.read_bytes(), existing_app)

    def test_missing_pbf_with_seed_curated_falls_back_when_output_missing_empty_or_corrupt(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            tmp_dir = Path(tmp)
            missing_pbf = tmp_dir / "missing-romania-latest.osm.pbf"

            for case_name, initial_bytes in (
                ("missing", None),
                ("empty_file", b""),
                ("corrupt_json", b"{not-valid-json"),
                ("zero_rows", b'{"version":1,"services":{},"points":[]}\n'),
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
                            "build_salvamont_ro.py",
                            "--pbf",
                            str(missing_pbf),
                            "--seed-curated",
                            "--curated",
                            str(CURATED_PATH),
                            "--out-web",
                            str(out_web),
                            "--out-app",
                            str(out_app),
                        ],
                    ),
                    contextlib.redirect_stdout(io.StringIO()),
                    contextlib.redirect_stderr(stderr_buf),
                ):
                    build_salvamont_ro.main()

                self.assertIn("Warning", stderr_buf.getvalue(), case_name)
                ds = json.loads(out_web.read_text(encoding="utf-8"))
                self.assertGreaterEqual(len(ds["points"]), 55, case_name)
                self.assertEqual(out_web.read_bytes(), out_app.read_bytes(), case_name)

    def test_missing_pbf_with_seed_curated_allows_re_emitting_over_existing_seed_output(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            tmp_dir = Path(tmp)
            missing_pbf = tmp_dir / "missing-romania-latest.osm.pbf"
            out_web = tmp_dir / "web_salvamont_ro.json"
            out_app = tmp_dir / "app_salvamont_ro.json"

            with (
                mock.patch.object(
                    sys,
                    "argv",
                    [
                        "build_salvamont_ro.py",
                        "--seed-curated",
                        "--curated",
                        str(CURATED_PATH),
                        "--out-web",
                        str(out_web),
                        "--out-app",
                        str(out_app),
                    ],
                ),
                contextlib.redirect_stdout(io.StringIO()),
                contextlib.redirect_stderr(io.StringIO()),
            ):
                build_salvamont_ro.main()

            seed_web = json.loads(out_web.read_text(encoding="utf-8"))
            seed_app = json.loads(out_app.read_text(encoding="utf-8"))
            seed_count = len(seed_web["points"])
            self.assertGreater(seed_count, 0)
            self.assertEqual(len(seed_app["points"]), seed_count)

            stderr_buf = io.StringIO()
            with (
                mock.patch.object(
                    sys,
                    "argv",
                    [
                        "build_salvamont_ro.py",
                        "--pbf",
                        str(missing_pbf),
                        "--seed-curated",
                        "--curated",
                        str(CURATED_PATH),
                        "--out-web",
                        str(out_web),
                        "--out-app",
                        str(out_app),
                    ],
                ),
                contextlib.redirect_stdout(io.StringIO()),
                contextlib.redirect_stderr(stderr_buf),
            ):
                build_salvamont_ro.main()

            self.assertIn("Warning", stderr_buf.getvalue())
            re_web = json.loads(out_web.read_text(encoding="utf-8"))
            re_app = json.loads(out_app.read_text(encoding="utf-8"))
            self.assertEqual(len(re_web["points"]), seed_count)
            self.assertEqual(len(re_app["points"]), seed_count)


if __name__ == "__main__":
    unittest.main()
