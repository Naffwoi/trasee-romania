"""Unit tests for scripts/_geo_io.py including golden Haversine distance vectors."""

from __future__ import annotations

import json
from pathlib import Path
import sys
import tempfile
import unittest

SCRIPTS_DIR = Path(__file__).resolve().parent
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

from _geo_io import (  # noqa: E402
    EARTH_RADIUS_M,
    fold_diacritics,
    haversine_m,
    make_ssl_context,
    pb_build_multipart_body,
    write_text_atomic,
)


class GeoIoGoldenVectorsTest(unittest.TestCase):
    def test_golden_distance_vectors(self) -> None:
        fixture_path = SCRIPTS_DIR.parent / "fixtures" / "geo" / "distance_vectors.json"
        data = json.loads(fixture_path.read_text(encoding="utf-8"))
        self.assertEqual(data["earthRadiusMeters"], EARTH_RADIUS_M)
        tol = float(data["toleranceMeters"])
        vectors = data["vectors"]
        self.assertEqual(len(vectors), 10)

        for v in vectors:
            with self.subTest(vector=v["id"]):
                actual = haversine_m(v["lat1"], v["lon1"], v["lat2"], v["lon2"])
                self.assertAlmostEqual(actual, v["expectedMeters"], delta=tol)
                reverse = haversine_m(v["lat2"], v["lon2"], v["lat1"], v["lon1"])
                self.assertAlmostEqual(reverse, actual, delta=1e-6)

    def test_fold_diacritics(self) -> None:
        self.assertEqual(fold_diacritics("Vârful  Omu — Bucegi ȘîȚ"), "varful  omu — bucegi sit")
        self.assertEqual(
            fold_diacritics("  Vârful   Omu   ȘîȚ  ", normalize_whitespace=True),
            "varful omu sit",
        )

    def test_make_ssl_context(self) -> None:
        ctx = make_ssl_context()
        self.assertIsNotNone(ctx)

    def test_write_text_atomic(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            target = Path(tmp) / "sub" / "out.json"
            write_text_atomic(target, '{"ok": true}\n')
            self.assertEqual(target.read_text(encoding="utf-8"), '{"ok": true}\n')
            write_text_atomic(target, '{"ok": 2}\n')
            self.assertEqual(target.read_text(encoding="utf-8"), '{"ok": 2}\n')

    def test_pb_build_multipart_body(self) -> None:
        body = pb_build_multipart_body(
            "TESTBOUNDARY",
            fields=[("name", "Bucegi")],
            files=[("photos+", "pic.jpg", b"\xff\xd8\xff", "image/jpeg")],
        )
        self.assertIn(b'name="name"\r\n\r\nBucegi\r\n', body)
        self.assertIn(b'name="photos+"; filename="pic.jpg"', body)
        self.assertIn(b"\xff\xd8\xff\r\n--TESTBOUNDARY--\r\n", body)


if __name__ == "__main__":
    unittest.main()
