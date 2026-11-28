#!/usr/bin/env python3
"""Enforce the 700-line maximum across source files with an explicit baseline.

Generated files, vendored libraries, applied PocketBase migrations, and test
files are exempt. Any new file exceeding MAX_LINES or any baseline file that
grows above its recorded line count causes the check to exit non-zero.
"""

from __future__ import annotations

import argparse
import os
import sys
from pathlib import Path

MAX_LINES = 700

SCAN_ROOTS: tuple[tuple[str, tuple[str, ...]], ...] = (
    ("app/lib", (".dart",)),
    ("web/src", (".svelte", ".ts", ".js")),
    ("db", (".go",)),
)

SKIP_DIRS = frozenset({
    ".git",
    ".dart_tool",
    ".svelte-kit",
    "build",
    "node_modules",
    "__pycache__",
})


def is_exempt(rel_posix: str) -> bool:
    """Return True if a repository-relative POSIX path is exempt from the cap."""
    parts = rel_posix.split("/")
    if "vendor" in parts:
        return True
    if rel_posix.startswith("app/lib/i18n/"):
        return True
    if rel_posix.startswith("web/src/lib/i18n/paraglide/"):
        return True
    if rel_posix.startswith("web/src/lib/assets/fonts/"):
        return True
    if rel_posix.startswith("db/migrations/"):
        return True
    name = parts[-1]
    if rel_posix == "web/src/lib/models/api/openapi_schemas.ts":
        return True
    if name == "objectbox.g.dart" or name.endswith(".g.dart"):
        return True
    if name.endswith(".freezed.dart"):
        return True
    if name.endswith("_test.go"):
        return True
    if name.endswith((".test.ts", ".test.js", ".spec.ts", ".spec.js")):
        return True
    return False


def count_lines(path: Path) -> int:
    with path.open("rb") as fh:
        return sum(1 for _ in fh)


def scan_repo(root: Path) -> dict[str, int]:
    """Return {rel_posix: line_count} for every non-exempt source file."""
    counts: dict[str, int] = {}
    for rel_dir, exts in SCAN_ROOTS:
        scan_root = root / rel_dir
        if not scan_root.is_dir():
            continue
        for dirpath, dirnames, filenames in os.walk(scan_root):
            dirnames[:] = sorted(
                d for d in dirnames if not d.startswith(".") and d not in SKIP_DIRS
            )
            for fn in sorted(filenames):
                if not fn.endswith(exts):
                    continue
                full = Path(dirpath) / fn
                rel_posix = full.relative_to(root).as_posix()
                if is_exempt(rel_posix):
                    continue
                counts[rel_posix] = count_lines(full)
    return dict(sorted(counts.items()))


def load_baseline(baseline_path: Path) -> dict[str, int]:
    baseline: dict[str, int] = {}
    if not baseline_path.is_file():
        return baseline
    for lineno, raw in enumerate(baseline_path.read_text(encoding="utf-8").splitlines(), 1):
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        parts = line.split(maxsplit=1)
        if len(parts) != 2 or not parts[0].isdigit():
            raise ValueError(f"{baseline_path}:{lineno}: expected '<lines> <path>', got {raw!r}")
        baseline[parts[1].strip()] = int(parts[0])
    return baseline


def write_baseline(baseline_path: Path, counts: dict[str, int]) -> list[tuple[str, int]]:
    oversize = [(path, n) for path, n in sorted(counts.items()) if n > MAX_LINES]
    header = [
        f"# Files exceeding {MAX_LINES} lines at RC-0 baseline (format: '<lines> <path>').",
        "# Allowed while shrinking; no file here may grow, and new files > 700 lines fail CI.",
        "# Remove a path once refactored to <= 700 lines.",
    ]
    lines = header + [f"{n} {path}" for path, n in oversize]
    baseline_path.write_text("\n".join(lines) + "\n", encoding="utf-8")
    return oversize


def check_limits(
    root: Path, baseline_path: Path
) -> tuple[list[tuple[str, int]], list[tuple[str, int, int]], list[str]]:
    counts = scan_repo(root)
    baseline = load_baseline(baseline_path)

    new_oversize: list[tuple[str, int]] = []
    grew_oversize: list[tuple[str, int, int]] = []
    shrinkable: list[str] = []

    for path, n in counts.items():
        if path in baseline:
            limit = baseline[path]
            if n > limit:
                grew_oversize.append((path, limit, n))
            elif n <= MAX_LINES:
                shrinkable.append(f"{path} ({n} <= {MAX_LINES}; remove from baseline)")
        elif n > MAX_LINES:
            new_oversize.append((path, n))

    for path in sorted(baseline):
        if path not in counts:
            shrinkable.append(f"{path} (removed/moved; prune from baseline)")

    return new_oversize, grew_oversize, shrinkable


def main(argv: list[str] | None = None) -> int:
    repo_default = Path(__file__).resolve().parent.parent
    parser = argparse.ArgumentParser(description="Check 700-line source file limit.")
    parser.add_argument("--root", type=Path, default=repo_default)
    parser.add_argument(
        "--baseline",
        type=Path,
        default=None,
        help="Defaults to <root>/scripts/file_length_baseline.txt",
    )
    parser.add_argument(
        "--write-baseline",
        action="store_true",
        help="Regenerate the baseline file from current >700-line files.",
    )
    args = parser.parse_args(argv)
    root = args.root.resolve()
    baseline_path = (args.baseline or (root / "scripts/file_length_baseline.txt")).resolve()

    if args.write_baseline:
        oversize = write_baseline(baseline_path, scan_repo(root))
        print(f"Wrote {len(oversize)} oversize entries to {baseline_path}")
        return 0

    new_oversize, grew_oversize, shrinkable = check_limits(root, baseline_path)

    for note in shrinkable:
        print(f"NOTE: {note}")

    if new_oversize or grew_oversize:
        print(f"FAIL: 700-line limit violated (max {MAX_LINES} lines).", file=sys.stderr)
        for path, n in new_oversize:
            print(f"  NEW OVERSIZE: {path}: {n} lines (limit {MAX_LINES})", file=sys.stderr)
        for path, prev, curr in grew_oversize:
            print(
                f"  BASELINE GREW: {path}: {curr} lines (baseline {prev}, +{curr - prev})",
                file=sys.stderr,
            )
        return 1

    baseline_count = len(load_baseline(baseline_path))
    print(f"OK: file length check passed (0 new oversize, {baseline_count} baseline files within caps).")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
