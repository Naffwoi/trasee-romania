import tempfile
import unittest
from pathlib import Path

from check_file_length import MAX_LINES, check_limits, is_exempt, write_baseline, scan_repo


def _write_lines(path: Path, count: int) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text("line\n" * count, encoding="utf-8")


class CheckFileLengthTests(unittest.TestCase):
    def test_exemptions_cover_generated_vendor_migrations_and_tests(self) -> None:
        self.assertTrue(is_exempt("app/lib/i18n/app_localizations_ro.dart"))
        self.assertTrue(is_exempt("app/lib/objectbox.g.dart"))
        self.assertTrue(is_exempt("app/lib/models/foo.g.dart"))
        self.assertTrue(is_exempt("app/lib/models/trail.freezed.dart"))
        self.assertTrue(is_exempt("app/lib/vendor/gpx/gpx_reader.dart"))
        self.assertTrue(is_exempt("web/src/lib/models/api/openapi_schemas.ts"))
        self.assertTrue(is_exempt("web/src/lib/i18n/paraglide/messages.js"))
        self.assertTrue(is_exempt("web/src/lib/assets/fonts/Figtree.js"))
        self.assertTrue(is_exempt("web/src/lib/vendor/toGeoJSON/toGeoJSON.js"))
        self.assertTrue(is_exempt("web/src/lib/live/live_client.test.ts"))
        self.assertTrue(is_exempt("db/migrations/1742167087_collections_snapshot.go"))
        self.assertTrue(is_exempt("db/routes/account_test.go"))
        self.assertFalse(is_exempt("app/lib/routes/map_screen.dart"))
        self.assertFalse(is_exempt("web/src/lib/live/live_client.ts"))
        self.assertFalse(is_exempt("db/routes/trail_live.go"))

    def test_new_oversize_file_fails_while_700_passes(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            baseline = root / "scripts/file_length_baseline.txt"
            baseline.parent.mkdir(parents=True)
            _write_lines(root / "app/lib/ok.dart", MAX_LINES)
            _write_lines(root / "app/lib/i18n/big.dart", MAX_LINES + 500)
            _write_lines(root / "db/migrations/001.go", MAX_LINES + 500)
            write_baseline(baseline, scan_repo(root))

            new_over, grew, shrink = check_limits(root, baseline)
            self.assertEqual(new_over, [])
            self.assertEqual(grew, [])
            self.assertEqual(shrink, [])

            _write_lines(root / "app/lib/new_big.dart", MAX_LINES + 1)
            new_over, grew, _ = check_limits(root, baseline)
            self.assertEqual(new_over, [("app/lib/new_big.dart", MAX_LINES + 1)])
            self.assertEqual(grew, [])

    def test_baseline_file_cannot_grow_and_reports_when_shrunk(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            baseline = root / "scripts/file_length_baseline.txt"
            baseline.parent.mkdir(parents=True)
            legacy = root / "web/src/lib/legacy.ts"
            _write_lines(legacy, 850)
            write_baseline(baseline, scan_repo(root))

            new_over, grew, shrink = check_limits(root, baseline)
            self.assertEqual(new_over, [])
            self.assertEqual(grew, [])
            self.assertEqual(shrink, [])

            _write_lines(legacy, 851)
            _, grew, _ = check_limits(root, baseline)
            self.assertEqual(grew, [("web/src/lib/legacy.ts", 850, 851)])

            _write_lines(legacy, 650)
            new_over, grew, shrink = check_limits(root, baseline)
            self.assertEqual(new_over, [])
            self.assertEqual(grew, [])
            self.assertEqual(len(shrink), 1)
            self.assertIn("web/src/lib/legacy.ts", shrink[0])


if __name__ == "__main__":
    unittest.main()
