#!/usr/bin/env python3
from __future__ import annotations

import contextlib
import io
import json
import os
from pathlib import Path
import sys
import tempfile
import unittest
from unittest import mock
import urllib.error

SCRIPTS_DIR = Path(__file__).resolve().parent
REPO_ROOT = SCRIPTS_DIR.parent
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

import extract_romania_peaks  # noqa: E402
from extract_romania_peaks import (  # noqa: E402
    RawPeakNode,
    build_columnar_catalog,
    curated_carpathian_seed_peaks,
    parse_osm_elevation_meters,
)

WEB_PEAKS_JSON = REPO_ROOT / "web" / "static" / "data" / "romania_peaks_v1.json"
APP_PEAKS_JSON = REPO_ROOT / "app" / "assets" / "data" / "romania_peaks_v1.json"


class ExtractRomaniaPeaksTest(unittest.TestCase):
    def test_parse_osm_elevation_handles_units_commas_and_invalid_strings(self) -> None:
        self.assertAlmostEqual(parse_osm_elevation_meters("2544") or 0.0, 2544.0)
        self.assertAlmostEqual(parse_osm_elevation_meters("2,505.4 m") or 0.0, 2505.4)
        self.assertAlmostEqual(parse_osm_elevation_meters("1 849 m n.m.") or 0.0, 1849.0)
        self.assertIsNone(parse_osm_elevation_meters(""))
        self.assertIsNone(parse_osm_elevation_meters("unknown"))
        self.assertIsNone(parse_osm_elevation_meters("-500"))
        self.assertIsNone(parse_osm_elevation_meters("9200"))

    def test_build_columnar_catalog_filters_low_hills_deduplicates_and_computes_prominence(self) -> None:
        raw = [
            RawPeakNode(osm_id=1, name="Vârful Moldoveanu", lat=45.5995, lon=24.7362, ele=2544.0, kind="peak"),
            RawPeakNode(osm_id=2, name="Vârful Viștea Mare", lat=45.6029, lon=24.7354, ele=2527.0, kind="peak"),
            RawPeakNode(osm_id=3, name="Dealul Mic", lat=44.4300, lon=26.1000, ele=120.0, kind="peak"),
            RawPeakNode(osm_id=4, name="Șaua Caprei", lat=45.6008, lon=24.6285, ele=2315.0, kind="pass"),
        ]
        catalog = build_columnar_catalog(raw, min_ele_m=400.0)
        self.assertEqual(catalog["version"], 1)
        self.assertEqual(catalog["count"], 3)
        self.assertEqual(catalog["names"][0], "Vârful Moldoveanu")
        self.assertEqual(catalog["eles"][0], 2544)
        # Moldoveanu is highest in catalog -> high prominence proxy; Viștea Mare (~380 m away) gets lower local dominance
        self.assertGreater(catalog["prominences"][0], catalog["prominences"][1])
        self.assertIn("pass", catalog["kinds"])

    def test_curated_seed_contains_major_romanian_summits_and_serializes_compactly(self) -> None:
        seed = curated_carpathian_seed_peaks()
        catalog = build_columnar_catalog(seed, min_ele_m=400.0)
        names = set(catalog["names"])
        self.assertIn("Vârful Omu", names)
        self.assertIn("Vârful Moldoveanu", names)
        self.assertIn("Vârful Negoiu", names)
        self.assertIn("Vârful Parângul Mare", names)
        self.assertIn("Vârful Pietrosul Rodnei", names)
        encoded = json.dumps(catalog, ensure_ascii=False, separators=(",", ":"))
        self.assertLess(len(encoded.encode("utf-8")), 250_000)

    def test_generated_romania_peaks_v1_bundles_match_and_satisfy_columnar_schema(self) -> None:
        if not WEB_PEAKS_JSON.exists() or not APP_PEAKS_JSON.exists():
            self.skipTest("romania_peaks_v1.json bundles not yet generated")
        web_bytes = WEB_PEAKS_JSON.read_bytes()
        app_bytes = APP_PEAKS_JSON.read_bytes()
        self.assertEqual(web_bytes, app_bytes, "web and app romania_peaks_v1.json must be byte-identical")

        cat = json.loads(web_bytes.decode("utf-8"))
        self.assertEqual(cat["version"], 1)
        n = cat["count"]
        self.assertGreaterEqual(n, 40)
        for col in ("ids", "names", "lats", "lons", "eles", "prominences", "kinds"):
            self.assertEqual(len(cat[col]), n, f"Column {col} length mismatch")
        self.assertTrue(all(k in ("peak", "pass") for k in cat["kinds"]))
        self.assertIn("peak", cat["kinds"])
        self.assertIn("pass", cat["kinds"])

        names = set(cat["names"])
        for must_have in (
            "Vârful Moldoveanu",
            "Vârful Negoiu",
            "Vârful Omu",
            "Vârful Parângul Mare",
            "Vârful Pietrosul Rodnei",
        ):
            self.assertIn(must_have, names)

    def test_online_failure_without_seed_curated_exits_nonzero_and_preserves_output(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            tmp_dir = Path(tmp)
            out_path = tmp_dir / "romania_peaks_v1.json"
            sentinel = b'{"sentinel":"existing-real-peaks-catalog","count":4200}\n'
            out_path.write_bytes(sentinel)

            stderr_buf = io.StringIO()
            with (
                mock.patch.object(
                    extract_romania_peaks,
                    "fetch_online_qlever_peaks",
                    side_effect=RuntimeError("simulated QLever outage"),
                ) as mock_fetch,
                mock.patch.object(
                    sys,
                    "argv",
                    ["extract_romania_peaks.py", "--online", "--out", str(out_path)],
                ),
                contextlib.redirect_stdout(io.StringIO()),
                contextlib.redirect_stderr(stderr_buf),
            ):
                with self.assertRaises(SystemExit) as cm:
                    extract_romania_peaks.main()

            self.assertIsNotNone(cm.exception.code)
            self.assertNotEqual(cm.exception.code, 0)
            mock_fetch.assert_called_once()
            self.assertTrue(stderr_buf.getvalue().strip())
            self.assertEqual(out_path.read_bytes(), sentinel)
            self.assertEqual([p.name for p in tmp_dir.iterdir() if p.name.endswith(".tmp")], [])

    def test_seed_curated_succeeds_and_writes_atomically_without_orphan_tmp(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            tmp_dir = Path(tmp)
            out_path = tmp_dir / "romania_peaks_v1.json"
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
                    ["extract_romania_peaks.py", "--seed-curated", "--out", str(out_path)],
                ),
                contextlib.redirect_stdout(io.StringIO()),
                contextlib.redirect_stderr(io.StringIO()),
            ):
                extract_romania_peaks.main()

            self.assertEqual(len(replace_calls), 1)
            self.assertEqual(replace_calls[0][1].resolve(), out_path.resolve())
            self.assertEqual([p.name for p in tmp_dir.iterdir() if p.name.endswith(".tmp")], [])
            cat = json.loads(out_path.read_text(encoding="utf-8"))
            self.assertEqual(cat["version"], 1)
            self.assertGreaterEqual(cat["count"], 40)

            sentinel = b'{"sentinel":"preserve-on-replace-error"}\n'
            out_path.write_bytes(sentinel)
            with (
                mock.patch("os.replace", side_effect=OSError("simulated replace failure")),
                mock.patch.object(
                    sys,
                    "argv",
                    ["extract_romania_peaks.py", "--seed-curated", "--out", str(out_path)],
                ),
                contextlib.redirect_stdout(io.StringIO()),
                contextlib.redirect_stderr(io.StringIO()),
            ):
                with self.assertRaises(OSError):
                    extract_romania_peaks.main()

            self.assertEqual(out_path.read_bytes(), sentinel)
            self.assertEqual([p.name for p in tmp_dir.iterdir() if p.name.endswith(".tmp")], [])

    @staticmethod
    def _make_existing_peaks_catalog_bytes(count: int) -> bytes:
        payload = {
            "version": 1,
            "count": count,
            "ids": list(range(2000, 2000 + count)),
            "names": [f"Vârful Existing {i}" for i in range(count)],
            "lats": [45.5 + (i % 10) * 0.01 for i in range(count)],
            "lons": [24.5 + (i // 10) * 0.01 for i in range(count)],
            "eles": [1500 + i for i in range(count)],
            "prominences": [200] * count,
            "kinds": ["peak"] * count,
        }
        return json.dumps(payload, ensure_ascii=False, separators=(",", ":")).encode("utf-8")

    @staticmethod
    def _mock_qlever_urlopen(peak_count: int):
        bindings = [
            {
                "item": {"value": f"https://www.openstreetmap.org/node/{100000 + i}"},
                "nat": {"value": "peak"},
                "name": {"value": f"Vârful Online {i}"},
                "ele": {"value": str(1200 + i)},
                "wkt": {"value": f"POINT({24.2 + (i // 10) * 0.03:.5f} {45.2 + (i % 10) * 0.03:.5f})"},
            }
            for i in range(peak_count)
        ]
        body = json.dumps({"results": {"bindings": bindings}}).encode("utf-8")

        class _FakeResp:
            status = 200

            def read(self) -> bytes:
                return body

            def __enter__(self) -> "_FakeResp":
                return self

            def __exit__(self, *args: object) -> None:
                return None

        return lambda *args, **kwargs: _FakeResp()

    def test_online_empty_result_exits_nonzero_and_preserves_existing_output(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            tmp_dir = Path(tmp)
            out_path = tmp_dir / "romania_peaks_v1.json"
            existing_bytes = self._make_existing_peaks_catalog_bytes(100)
            out_path.write_bytes(existing_bytes)

            stderr_buf = io.StringIO()
            with (
                mock.patch("urllib.request.urlopen", side_effect=self._mock_qlever_urlopen(0)),
                mock.patch.object(
                    sys,
                    "argv",
                    ["extract_romania_peaks.py", "--online", "--out", str(out_path)],
                ),
                contextlib.redirect_stdout(io.StringIO()),
                contextlib.redirect_stderr(stderr_buf),
            ):
                with self.assertRaises(SystemExit) as cm:
                    extract_romania_peaks.main()

            self.assertEqual(cm.exception.code, 1)
            self.assertTrue(stderr_buf.getvalue().strip())
            self.assertEqual(out_path.read_bytes(), existing_bytes)
            self.assertEqual([p.name for p in tmp_dir.iterdir() if p.name.endswith(".tmp")], [])

    def test_online_below_half_existing_count_exits_nonzero_and_preserves_existing_output(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            tmp_dir = Path(tmp)
            out_path = tmp_dir / "romania_peaks_v1.json"
            existing_bytes = self._make_existing_peaks_catalog_bytes(100)
            out_path.write_bytes(existing_bytes)

            stderr_buf = io.StringIO()
            with (
                mock.patch("urllib.request.urlopen", side_effect=self._mock_qlever_urlopen(10)),
                mock.patch.object(
                    sys,
                    "argv",
                    ["extract_romania_peaks.py", "--online", "--out", str(out_path)],
                ),
                contextlib.redirect_stdout(io.StringIO()),
                contextlib.redirect_stderr(stderr_buf),
            ):
                with self.assertRaises(SystemExit) as cm:
                    extract_romania_peaks.main()

            self.assertEqual(cm.exception.code, 1)
            self.assertTrue(stderr_buf.getvalue().strip())
            self.assertEqual(out_path.read_bytes(), existing_bytes)
            self.assertEqual([p.name for p in tmp_dir.iterdir() if p.name.endswith(".tmp")], [])

    def test_online_empty_result_with_no_existing_file_exits_nonzero_without_writing(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            tmp_dir = Path(tmp)
            out_path = tmp_dir / "romania_peaks_v1.json"

            stderr_buf = io.StringIO()
            with (
                mock.patch("urllib.request.urlopen", side_effect=self._mock_qlever_urlopen(0)),
                mock.patch.object(
                    sys,
                    "argv",
                    ["extract_romania_peaks.py", "--online", "--out", str(out_path)],
                ),
                contextlib.redirect_stdout(io.StringIO()),
                contextlib.redirect_stderr(stderr_buf),
            ):
                with self.assertRaises(SystemExit) as cm:
                    extract_romania_peaks.main()

            self.assertEqual(cm.exception.code, 1)
            self.assertTrue(stderr_buf.getvalue().strip())
            self.assertFalse(out_path.exists())

    def test_online_at_least_half_existing_count_and_fresh_nonempty_succeed(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            tmp_dir = Path(tmp)
            out_path = tmp_dir / "romania_peaks_v1.json"
            existing_bytes = self._make_existing_peaks_catalog_bytes(100)
            out_path.write_bytes(existing_bytes)

            with (
                mock.patch("urllib.request.urlopen", side_effect=self._mock_qlever_urlopen(50)),
                mock.patch.object(
                    sys,
                    "argv",
                    ["extract_romania_peaks.py", "--online", "--out", str(out_path)],
                ),
                contextlib.redirect_stdout(io.StringIO()),
                contextlib.redirect_stderr(io.StringIO()),
            ):
                extract_romania_peaks.main()

            updated = json.loads(out_path.read_text(encoding="utf-8"))
            self.assertEqual(updated["version"], 1)
            self.assertGreaterEqual(updated["count"], 50)

            fresh_path = tmp_dir / "fresh_peaks.json"
            with (
                mock.patch("urllib.request.urlopen", side_effect=self._mock_qlever_urlopen(5)),
                mock.patch.object(
                    sys,
                    "argv",
                    ["extract_romania_peaks.py", "--online", "--out", str(fresh_path)],
                ),
                contextlib.redirect_stdout(io.StringIO()),
                contextlib.redirect_stderr(io.StringIO()),
            ):
                extract_romania_peaks.main()

            fresh = json.loads(fresh_path.read_text(encoding="utf-8"))
            self.assertEqual(fresh["version"], 1)
            self.assertGreater(fresh["count"], 5)

    def test_explicit_seed_curated_still_overwrites_when_requested_offline(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            tmp_dir = Path(tmp)
            out_path = tmp_dir / "romania_peaks_v1.json"
            out_path.write_bytes(self._make_existing_peaks_catalog_bytes(100))

            with (
                mock.patch.object(
                    sys,
                    "argv",
                    ["extract_romania_peaks.py", "--seed-curated", "--out", str(out_path)],
                ),
                contextlib.redirect_stdout(io.StringIO()),
                contextlib.redirect_stderr(io.StringIO()),
            ):
                extract_romania_peaks.main()

            cat = json.loads(out_path.read_text(encoding="utf-8"))
            self.assertEqual(cat["version"], 1)
            self.assertGreaterEqual(cat["count"], 40)

    def test_online_failure_with_seed_curated_refuses_to_overwrite_existing_data(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            tmp_dir = Path(tmp)
            out_path = tmp_dir / "romania_peaks_v1.json"
            existing_bytes = self._make_existing_peaks_catalog_bytes(100)
            out_path.write_bytes(existing_bytes)

            for simulated_exc in (
                urllib.error.URLError("simulated QLever network outage"),
                TimeoutError("simulated QLever timeout"),
                RuntimeError("simulated QLever HTTP 503"),
            ):
                stderr_buf = io.StringIO()
                with (
                    mock.patch.object(
                        extract_romania_peaks,
                        "fetch_online_qlever_peaks",
                        side_effect=simulated_exc,
                    ) as mock_fetch,
                    mock.patch.object(
                        sys,
                        "argv",
                        [
                            "extract_romania_peaks.py",
                            "--online",
                            "--seed-curated",
                            "--out",
                            str(out_path),
                        ],
                    ),
                    contextlib.redirect_stdout(io.StringIO()),
                    contextlib.redirect_stderr(stderr_buf),
                ):
                    with self.assertRaises(SystemExit) as cm:
                        extract_romania_peaks.main()

                self.assertEqual(cm.exception.code, 1)
                mock_fetch.assert_called_once()
                self.assertIn("Error", stderr_buf.getvalue())
                self.assertEqual(out_path.read_bytes(), existing_bytes)
                self.assertEqual([p.name for p in tmp_dir.iterdir() if p.name.endswith(".tmp")], [])

            missing_out = tmp_dir / "missing_second_out.json"
            stderr_buf = io.StringIO()
            with (
                mock.patch.object(
                    extract_romania_peaks,
                    "fetch_online_qlever_peaks",
                    side_effect=urllib.error.URLError("simulated outage"),
                ),
                mock.patch.object(
                    sys,
                    "argv",
                    [
                        "extract_romania_peaks.py",
                        "--online",
                        "--seed-curated",
                        "--out",
                        str(missing_out),
                        "--out",
                        str(out_path),
                    ],
                ),
                contextlib.redirect_stdout(io.StringIO()),
                contextlib.redirect_stderr(stderr_buf),
            ):
                with self.assertRaises(SystemExit) as cm:
                    extract_romania_peaks.main()

            self.assertEqual(cm.exception.code, 1)
            self.assertTrue(stderr_buf.getvalue().strip())
            self.assertFalse(missing_out.exists())
            self.assertEqual(out_path.read_bytes(), existing_bytes)

    def test_online_failure_with_seed_curated_falls_back_when_output_missing_empty_or_corrupt(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            tmp_dir = Path(tmp)

            for case_name, initial_bytes in (
                ("missing", None),
                ("empty_file", b""),
                ("corrupt_json", b"{not-valid-json"),
                ("zero_rows", b'{"version":1,"count":0,"ids":[],"names":[],"lats":[],"lons":[],"eles":[],"prominences":[],"kinds":[]}'),
            ):
                out_path = tmp_dir / f"{case_name}_peaks.json"
                if initial_bytes is not None:
                    out_path.write_bytes(initial_bytes)

                with (
                    mock.patch.object(
                        extract_romania_peaks,
                        "fetch_online_qlever_peaks",
                        side_effect=urllib.error.URLError("simulated offline build"),
                    ),
                    mock.patch.object(
                        sys,
                        "argv",
                        [
                            "extract_romania_peaks.py",
                            "--online",
                            "--seed-curated",
                            "--out",
                            str(out_path),
                        ],
                    ),
                    contextlib.redirect_stdout(io.StringIO()),
                    contextlib.redirect_stderr(io.StringIO()),
                ):
                    extract_romania_peaks.main()

                cat = json.loads(out_path.read_text(encoding="utf-8"))
                self.assertEqual(cat["version"], 1, case_name)
                self.assertGreaterEqual(cat["count"], 40, case_name)

    def test_missing_pbf_with_seed_curated_refuses_to_overwrite_existing_data(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            tmp_dir = Path(tmp)
            missing_pbf = tmp_dir / "missing-romania-latest.osm.pbf"
            out_path = tmp_dir / "romania_peaks_v1.json"
            existing_bytes = self._make_existing_peaks_catalog_bytes(100)
            out_path.write_bytes(existing_bytes)

            stderr_buf = io.StringIO()
            with (
                mock.patch.object(
                    sys,
                    "argv",
                    [
                        "extract_romania_peaks.py",
                        "--pbf",
                        str(missing_pbf),
                        "--seed-curated",
                        "--out",
                        str(out_path),
                    ],
                ),
                contextlib.redirect_stdout(io.StringIO()),
                contextlib.redirect_stderr(stderr_buf),
            ):
                with self.assertRaises(SystemExit) as cm:
                    extract_romania_peaks.main()

            self.assertEqual(cm.exception.code, 1)
            self.assertIn("Error", stderr_buf.getvalue())
            self.assertEqual(out_path.read_bytes(), existing_bytes)
            self.assertEqual([p.name for p in tmp_dir.iterdir() if p.name.endswith(".tmp")], [])

            missing_out = tmp_dir / "missing_second_out.json"
            stderr_buf = io.StringIO()
            with (
                mock.patch.object(
                    sys,
                    "argv",
                    [
                        "extract_romania_peaks.py",
                        "--pbf",
                        str(missing_pbf),
                        "--seed-curated",
                        "--out",
                        str(missing_out),
                        "--out",
                        str(out_path),
                    ],
                ),
                contextlib.redirect_stdout(io.StringIO()),
                contextlib.redirect_stderr(stderr_buf),
            ):
                with self.assertRaises(SystemExit) as cm:
                    extract_romania_peaks.main()

            self.assertEqual(cm.exception.code, 1)
            self.assertIn("Error", stderr_buf.getvalue())
            self.assertFalse(missing_out.exists())
            self.assertEqual(out_path.read_bytes(), existing_bytes)

    def test_missing_pbf_with_seed_curated_falls_back_when_output_missing_empty_or_corrupt(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            tmp_dir = Path(tmp)
            missing_pbf = tmp_dir / "missing-romania-latest.osm.pbf"

            for case_name, initial_bytes in (
                ("missing", None),
                ("empty_file", b""),
                ("corrupt_json", b"{not-valid-json"),
                ("zero_rows", b'{"version":1,"count":0,"ids":[],"names":[],"lats":[],"lons":[],"eles":[],"prominences":[],"kinds":[]}'),
            ):
                out_path = tmp_dir / f"{case_name}_pbf_peaks.json"
                if initial_bytes is not None:
                    out_path.write_bytes(initial_bytes)

                stderr_buf = io.StringIO()
                with (
                    mock.patch.object(
                        sys,
                        "argv",
                        [
                            "extract_romania_peaks.py",
                            "--pbf",
                            str(missing_pbf),
                            "--seed-curated",
                            "--out",
                            str(out_path),
                        ],
                    ),
                    contextlib.redirect_stdout(io.StringIO()),
                    contextlib.redirect_stderr(stderr_buf),
                ):
                    extract_romania_peaks.main()

                self.assertIn("Warning", stderr_buf.getvalue(), case_name)
                cat = json.loads(out_path.read_text(encoding="utf-8"))
                self.assertEqual(cat["version"], 1, case_name)
                self.assertGreaterEqual(cat["count"], 40, case_name)

    def test_missing_pbf_with_seed_curated_allows_re_emitting_over_existing_seed_output(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            tmp_dir = Path(tmp)
            missing_pbf = tmp_dir / "missing-romania-latest.osm.pbf"
            out_path = tmp_dir / "romania_peaks_v1.json"

            with (
                mock.patch.object(
                    sys,
                    "argv",
                    [
                        "extract_romania_peaks.py",
                        "--seed-curated",
                        "--out",
                        str(out_path),
                    ],
                ),
                contextlib.redirect_stdout(io.StringIO()),
                contextlib.redirect_stderr(io.StringIO()),
            ):
                extract_romania_peaks.main()

            seed_cat = json.loads(out_path.read_text(encoding="utf-8"))
            seed_count = seed_cat["count"]
            self.assertGreater(seed_count, 0)

            stderr_buf = io.StringIO()
            with (
                mock.patch.object(
                    sys,
                    "argv",
                    [
                        "extract_romania_peaks.py",
                        "--pbf",
                        str(missing_pbf),
                        "--seed-curated",
                        "--out",
                        str(out_path),
                    ],
                ),
                contextlib.redirect_stdout(io.StringIO()),
                contextlib.redirect_stderr(stderr_buf),
            ):
                extract_romania_peaks.main()

            self.assertIn("Warning", stderr_buf.getvalue())
            re_emitted = json.loads(out_path.read_text(encoding="utf-8"))
            self.assertEqual(re_emitted["count"], seed_count)
            self.assertEqual(len(re_emitted["ids"]), seed_count)


if __name__ == "__main__":
    unittest.main()
