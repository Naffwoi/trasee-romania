#!/usr/bin/env python3
from __future__ import annotations

import io
from datetime import datetime, timedelta, timezone
from pathlib import Path
import sys
import tempfile
import unittest

SCRIPTS_DIR = Path(__file__).resolve().parent
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

from unpublish_long_trails import (  # noqa: E402
    apply_unpublish,
    open_revert_log,
    parse_args,
    resolve_secret,
    select_long_trails,
)


class UnpublishLongTrailsTest(unittest.TestCase):
    def test_select_long_trails_filters_public_over_max_osm_only(self) -> None:
        rows = [
            {
                "id": "t_long_osm",
                "name": "Via Transilvanica Etapa Lunga",
                "duration": 50000,
                "public": True,
                "description": "<p>Sursă: OpenStreetMap (osm:relation:12345)</p>",
            },
            {
                "id": "t_exact_boundary",
                "name": "Fix 12 ore",
                "duration": 43200,
                "public": True,
                "description": "<p>osm:relation:12346</p>",
            },
            {
                "id": "t_short_osm",
                "name": "Traseu scurt",
                "duration": 9000,
                "public": True,
                "description": "<p>osm:relation:12347</p>",
            },
            {
                "id": "t_private_osm",
                "name": "Deja privat",
                "duration": 60000,
                "public": False,
                "description": "<p>osm:relation:12348</p>",
            },
            {
                "id": "t_user_upload",
                "name": "Tura mea de 3 zile",
                "duration": 90000,
                "public": True,
                "description": "<p>Încărcat de utilizator din ceas Garmin.</p>",
            },
            {
                "id": "t_missing_desc",
                "name": "Fara descriere",
                "duration": 80000,
                "public": True,
                "description": None,
            },
        ]

        selected = select_long_trails(rows, 43200)
        self.assertEqual([r["id"] for r in selected], ["t_long_osm"])

    def test_apply_unpublish_flushes_ids_before_later_failure(self) -> None:
        rows = [{"id": "id_1"}, {"id": "id_2"}, {"id": "id_3"}, {"id": "id_4"}]
        log = io.StringIO()
        calls: list[str] = []

        def failing_patch(trail_id: str) -> None:
            calls.append(trail_id)
            if trail_id == "id_3":
                raise RuntimeError("network timeout on id_3")

        with self.assertRaisesRegex(RuntimeError, "id_3"):
            apply_unpublish(rows, failing_patch, log)

        self.assertEqual(calls, ["id_1", "id_2", "id_3"])
        self.assertEqual(log.getvalue().splitlines(), ["id_1", "id_2"])

    def test_resolve_secret_dry_run_raises_without_creating_missing_file(self) -> None:
        with tempfile.TemporaryDirectory() as tmpdir:
            missing = Path(tmpdir) / "nested" / "curator.secret"
            with self.assertRaises((FileNotFoundError, RuntimeError, ValueError)):
                resolve_secret(missing, dry_run=True)
            self.assertFalse(missing.exists())
            self.assertFalse(missing.parent.exists())

            existing = Path(tmpdir) / "existing.secret"
            existing.write_text("top-secret-pw\n", encoding="utf-8")
            self.assertEqual(resolve_secret(existing, dry_run=True), "top-secret-pw")


    def test_open_revert_log_name_has_utc_time_and_never_collides(self) -> None:
        now = datetime(2026, 11, 20, 14, 25, 30, tzinfo=timezone.utc)
        with tempfile.TemporaryDirectory() as tmp:
            d = Path(tmp)
            with open_revert_log(d, now) as f1:
                f1.write("keep-me\n")
                p1 = Path(f1.name)
            self.assertEqual(p1.name, "unpublished_20261120T142530Z.txt")
            with open_revert_log(d, now + timedelta(seconds=1)) as f2:
                p2 = Path(f2.name)
            self.assertNotEqual(p1, p2)
            with self.assertRaises(FileExistsError):
                open_revert_log(d, now)
            self.assertEqual(p1.read_text(encoding="utf-8"), "keep-me\n")

    def test_parse_args_rejects_non_positive_or_non_finite_max_hours(self) -> None:
        for bad in ("0", "-1", "-0.5", "nan", "inf", "-inf"):
            with self.subTest(max_hours=bad):
                stderr = io.StringIO()
                original_stderr = sys.stderr
                try:
                    sys.stderr = stderr
                    with self.assertRaises(SystemExit) as ctx:
                        parse_args(["--secret-file", "dummy.secret", "--max-hours", bad])
                    self.assertEqual(ctx.exception.code, 2)
                finally:
                    sys.stderr = original_stderr
                self.assertIn("--max-hours", stderr.getvalue())

    def test_parse_args_accepts_positive_max_hours(self) -> None:
        args = parse_args(["--secret-file", "dummy.secret", "--max-hours", "12.5"])
        self.assertEqual(args.max_hours, 12.5)
        self.assertFalse(args.apply)


if __name__ == "__main__":
    unittest.main()
