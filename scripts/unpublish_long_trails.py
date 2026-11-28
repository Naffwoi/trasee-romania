#!/usr/bin/env python3
"""Unpublish multi-day OSM trails (> max-hours) from PocketBase.

Leaves user-uploaded trails (without `osm:relation:` in description) untouched.
Dry-run by default; pass `--apply` to PATCH `public=false` and record IDs.
"""

from __future__ import annotations

import argparse
from datetime import datetime, timezone
import math
from pathlib import Path
import sys
from typing import Any, Callable, Iterable, TextIO
import urllib.parse

SCRIPTS_DIR = Path(__file__).resolve().parent
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

from _geo_io import pb_auth_with_password, pb_json_request as json_request  # noqa: E402
from import_trails_pocketbase import ensure_curator_account  # noqa: E402


def resolve_secret(path: Path | str, dry_run: bool = True) -> str:
    """Read curator password from path; in dry-run (or when missing) raise instead of creating it."""
    secret_path = Path(path)
    if not secret_path.exists():
        mode = "dry-run" if dry_run else "apply"
        raise FileNotFoundError(
            f"Curator secret file not found ({mode}): {secret_path}"
        )
    secret = secret_path.read_text(encoding="utf-8").strip()
    if not secret:
        raise ValueError(f"Curator secret file is empty: {secret_path}")
    return secret


def apply_unpublish(
    rows: Iterable[dict[str, Any]],
    patch: Callable[[str], Any],
    log: TextIO,
) -> list[str]:
    """PATCH each trail and immediately write + flush its ID to log."""
    unpublished_ids: list[str] = []
    for row in rows:
        tid = str(row["id"])
        patch(tid)
        log.write(tid + "\n")
        log.flush()
        unpublished_ids.append(tid)
    return unpublished_ids


def select_long_trails(rows: list[dict[str, Any]], max_seconds: int | float) -> list[dict[str, Any]]:
    """Return only public OSM-imported trails whose duration exceeds max_seconds."""
    selected: list[dict[str, Any]] = []
    for row in rows:
        if row.get("public") is not True:
            continue
        duration = row.get("duration")
        if duration is None or float(duration) <= max_seconds:
            continue
        description = row.get("description") or ""
        if "osm:relation:" not in description:
            continue
        selected.append(row)
    return selected


def fetch_candidate_trails(base_url: str, token: str, max_seconds: int) -> list[dict[str, Any]]:
    rows: list[dict[str, Any]] = []
    page = 1
    filter_q = urllib.parse.quote(f"(duration>{max_seconds}&&public=true)")
    while True:
        path = (
            f"/api/collections/trails/records?perPage=500&page={page}"
            f"&fields=id,name,duration,public,description&filter={filter_q}"
        )
        res = json_request(base_url, "GET", path, token=token)
        items = res.get("items") or []
        rows.extend(items)
        if page >= int(res.get("totalPages") or 1):
            break
        page += 1
    return rows


def open_revert_log(directory: Path, now: datetime) -> Any:
    """Create a fresh revert list named with the UTC time to the second.

    Mode "x" never truncates an existing file.
    """
    stamp = now.astimezone(timezone.utc).strftime("%Y%m%dT%H%M%SZ")
    return (Path(directory) / f"unpublished_{stamp}.txt").open("x", encoding="utf-8")


def parse_args(argv: list[str] | None = None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Unpublish public OSM trails exceeding max duration in PocketBase."
    )
    parser.add_argument(
        "--pb-url",
        default="http://127.0.0.1:8090",
        help="PocketBase base URL (default: http://127.0.0.1:8090)",
    )
    parser.add_argument(
        "--secret-file",
        required=True,
        help="Path storing curator account password",
    )
    parser.add_argument(
        "--max-hours",
        type=float,
        default=12.0,
        help="Maximum allowed day-hike duration in hours (default: 12)",
    )
    parser.add_argument(
        "--apply",
        action="store_true",
        help="Actually PATCH matching trails to public=false (default: dry-run)",
    )
    args = parser.parse_args(argv)
    if not math.isfinite(args.max_hours) or args.max_hours <= 0:
        parser.error("--max-hours must be a finite positive number")
    return args


def main() -> None:
    args = parse_args()

    max_seconds = int(round(args.max_hours * 3600))
    secret_path = Path(args.secret_file)
    if not args.apply:
        password = resolve_secret(secret_path, dry_run=True)
        auth = pb_auth_with_password(args.pb_url, "trasee@skillfy.ro", password)
        token = str(auth["token"])
    else:
        resolve_secret(secret_path, dry_run=False)
        token, _, _ = ensure_curator_account(args.pb_url, secret_path)

    candidates = fetch_candidate_trails(args.pb_url, token, max_seconds)
    targets = select_long_trails(candidates, max_seconds)

    if not args.apply:
        for row in targets:
            hours = float(row.get("duration") or 0) / 3600.0
            print(f"{row['id']} | {row.get('name', '')} | {hours:.1f}h")
        print(f"[Dry-run] {len(targets)} OSM trails exceed {args.max_hours:g}h (pass --apply to unpublish).")
        return

    log_handle = open_revert_log(Path.cwd(), datetime.now(timezone.utc))
    out_file = Path(log_handle.name)
    with log_handle as log:
        unpublished_ids = apply_unpublish(
            targets,
            lambda tid: json_request(
                args.pb_url,
                "PATCH",
                f"/api/collections/trails/records/{tid}",
                {"public": False},
                token=token,
            ),
            log,
        )
    print(f"[Applied] Unpublished {len(unpublished_ids)} OSM trails; IDs written to {out_file}")


if __name__ == "__main__":
    main()
