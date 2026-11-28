#!/usr/bin/env python3
"""Lookup Mapillary street-level trailhead images for published PocketBase trails (MPL-1).

Dry-run by default; pass `--apply` to PATCH `trails.mapillary_start` and
`trails.mapillary_end` JSON records. Writes a TSV report per run.
"""

from __future__ import annotations

import argparse
from concurrent.futures import ThreadPoolExecutor, as_completed
from datetime import datetime, timezone
import json
from pathlib import Path
import sys
import threading
from typing import Any, Callable, Iterable
import urllib.parse
import urllib.request

SCRIPTS_DIR = Path(__file__).resolve().parent
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

from _geo_io import (  # noqa: E402
    make_ssl_context,
    pb_auth_with_password,
    pb_json_request,
    write_text_atomic,
)
from photo_sources import (  # noqa: E402
    MapillaryClient,
    MapillaryRateLimitError,
    check_source_key,
    mapillary_bbox,
    pick_best_mapillary_image,
)

MAPILLARY_TRAILHEAD_FIELDS = (
    "id,geometry,computed_geometry,captured_at,is_pano,"
    "compass_angle,quality_score,creator"
)


def _decode_end_point(trail: dict[str, Any]) -> tuple[float, float] | None:
    end_lat = trail.get("end_lat")
    end_lon = trail.get("end_lon")
    if end_lat is not None and end_lon is not None:
        return float(end_lat), float(end_lon)

    polyline = str(trail.get("polyline") or "").strip()
    if polyline:
        try:
            import photo_match  # type: ignore[import-not-found]

            pts = photo_match.decode_trail_polyline(polyline)
            if pts:
                return float(pts[-1][0]), float(pts[-1][1])
        except ImportError:
            try:
                from scripts import photo_match  # type: ignore[import-not-found]

                pts = photo_match.decode_trail_polyline(polyline)
                if pts:
                    return float(pts[-1][0]), float(pts[-1][1])
            except ImportError:
                pass
    return None


def _to_trailhead_meta(cand: dict[str, Any]) -> dict[str, Any]:
    return {
        "image_id": str(cand["image_id"]),
        "lat": float(cand["lat"]),
        "lon": float(cand["lon"]),
        "captured_at": cand.get("captured_at"),
        "is_pano": bool(cand.get("is_pano")),
        "creator_username": str(cand.get("creator_username") or ""),
    }


def _format_tsv(rows: Iterable[dict[str, Any]]) -> str:
    lines = ["trail_id\tstart_image_id\tend_image_id\tstatus"]
    for row in rows:
        lines.append(
            f"{row['trail_id']}\t{row['start_image_id']}\t"
            f"{row['end_image_id']}\t{row['status']}"
        )
    return "\n".join(lines) + "\n"


def _process_single_trail(
    trail: dict[str, Any],
    *,
    client: MapillaryClient,
    dry_run: bool,
    patch_fn: Callable[[str, dict[str, Any]], Any] | None,
    stop_event: threading.Event,
    now_utc: datetime,
) -> dict[str, Any]:
    tid = str(trail["id"])
    if stop_event.is_set():
        return {
            "trail_id": tid,
            "start_image_id": "",
            "end_image_id": "",
            "status": "rate_limited",
        }

    start_lat = trail.get("lat")
    start_lon = trail.get("lon")
    start_meta: dict[str, Any] | None = None
    end_meta: dict[str, Any] | None = None

    try:
        if start_lat is not None and start_lon is not None:
            slat, slon = float(start_lat), float(start_lon)
            bbox = mapillary_bbox(slat, slon, half_deg=0.0005)
            start_cands = client.fetch_images_in_bbox(
                bbox, fields=MAPILLARY_TRAILHEAD_FIELDS, limit=20
            )
            best_start = pick_best_mapillary_image(
                start_cands, slat, slon, max_dist_m=50.0, max_age_years=6.0, now_utc=now_utc
            )
            if best_start is not None:
                start_meta = _to_trailhead_meta(best_start)

        if stop_event.is_set():
            return {
                "trail_id": tid,
                "start_image_id": start_meta["image_id"] if start_meta else "",
                "end_image_id": "",
                "status": "rate_limited",
            }

        end_pt = _decode_end_point(trail)
        if end_pt is not None:
            elat, elon = end_pt
            ebbox = mapillary_bbox(elat, elon, half_deg=0.0005)
            end_cands = client.fetch_images_in_bbox(
                ebbox, fields=MAPILLARY_TRAILHEAD_FIELDS, limit=20
            )
            best_end = pick_best_mapillary_image(
                end_cands, elat, elon, max_dist_m=50.0, max_age_years=6.0, now_utc=now_utc
            )
            if best_end is not None:
                end_meta = _to_trailhead_meta(best_end)
    except MapillaryRateLimitError:
        stop_event.set()
        return {
            "trail_id": tid,
            "start_image_id": start_meta["image_id"] if start_meta else "",
            "end_image_id": end_meta["image_id"] if end_meta else "",
            "status": "rate_limited",
        }

    patch_body: dict[str, Any] = {}
    if start_meta is not None:
        patch_body["mapillary_start"] = start_meta
    if end_meta is not None:
        patch_body["mapillary_end"] = end_meta

    if start_meta and end_meta:
        status = "matched"
    elif start_meta:
        status = "matched_start_only"
    elif end_meta:
        status = "matched_end_only"
    else:
        status = "no_match"

    if not dry_run and patch_body and patch_fn is not None:
        patch_fn(tid, patch_body)
        status = f"applied:{status}"

    return {
        "trail_id": tid,
        "start_image_id": start_meta["image_id"] if start_meta else "",
        "end_image_id": end_meta["image_id"] if end_meta else "",
        "status": status,
    }


def process_trailheads(
    trails: list[dict[str, Any]],
    *,
    client: MapillaryClient,
    dry_run: bool = True,
    patch_fn: Callable[[str, dict[str, Any]], Any] | None = None,
    report_path: Path | str | None = None,
    max_workers: int = 6,
    now_utc: datetime | None = None,
) -> list[dict[str, Any]]:
    """Query Mapillary for each trail's start/end and optionally PATCH PocketBase."""
    now = now_utc or datetime.now(timezone.utc)
    stop_event = threading.Event()
    results_by_idx: dict[int, dict[str, Any]] = {}

    with ThreadPoolExecutor(max_workers=max(1, int(max_workers))) as pool:
        futures = {
            pool.submit(
                _process_single_trail,
                trail,
                client=client,
                dry_run=dry_run,
                patch_fn=patch_fn,
                stop_event=stop_event,
                now_utc=now,
            ): idx
            for idx, trail in enumerate(trails)
        }
        for fut in as_completed(futures):
            idx = futures[fut]
            try:
                results_by_idx[idx] = fut.result()
            except Exception as exc:  # noqa: BLE001
                tid = str(trails[idx].get("id") or "")
                results_by_idx[idx] = {
                    "trail_id": tid,
                    "start_image_id": "",
                    "end_image_id": "",
                    "status": f"error:{type(exc).__name__}",
                }

    ordered = [results_by_idx[i] for i in range(len(trails))]
    if report_path is not None:
        write_text_atomic(Path(report_path), _format_tsv(ordered))
    return ordered


_SSL_CONTEXT = make_ssl_context()


def _http_get_json_ssl(url: str, token: str | None = None) -> dict[str, Any]:
    headers = {"Accept": "application/json", "User-Agent": "hiiko-mapillary-trailheads/1.0"}
    if token:
        headers["Authorization"] = token
    req = urllib.request.Request(url, headers=headers)
    with urllib.request.urlopen(req, timeout=30, context=_SSL_CONTEXT) as resp:
        raw = resp.read().decode("utf-8")
        return json.loads(raw) if raw else {}


def fetch_published_trails(
    base_url: str,
    token: str | None = None,
    *,
    http_get: Callable[[str], dict[str, Any]] | None = None,
) -> list[dict[str, Any]]:
    """Fetch published trails from local PocketBase or public `/api/v1/trail` endpoint."""
    trails: list[dict[str, Any]] = []
    page = 1
    parsed = urllib.parse.urlsplit(base_url)
    is_local_pb = parsed.hostname in ("127.0.0.1", "localhost") or ":8090" in base_url
    endpoint = "/api/collections/trails/records" if is_local_pb else "/api/v1/trail"
    filter_q = urllib.parse.quote("public = true")
    getter = http_get or (lambda full_url: _http_get_json_ssl(full_url, token=token))
    while True:
        url = (
            f"{base_url.rstrip('/')}{endpoint}?perPage=200&page={page}"
            f"&filter={filter_q}&fields=id,name,lat,lon,polyline,mapillary_start,mapillary_end"
        )
        res = getter(url)
        items = res.get("items") or []
        trails.extend(items)
        if page >= int(res.get("totalPages") or 1):
            break
        page += 1
    return trails


def parse_args(argv: list[str] | None = None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Find nearest Mapillary trailhead images for published trails."
    )
    parser.add_argument(
        "--pb-url",
        default="http://127.0.0.1:8090",
        help="PocketBase base URL (default: http://127.0.0.1:8090)",
    )
    parser.add_argument(
        "--dry-run",
        action="store_true",
        help="Dry-run mode (default; never modifies PocketBase unless --apply is passed)",
    )
    parser.add_argument(
        "--apply",
        action="store_true",
        help="Actually PATCH mapillary_start/mapillary_end on PocketBase (default: dry-run)",
    )
    parser.add_argument(
        "--report",
        "--report-tsv",
        dest="report",
        default="mapillary_trailhead_report.tsv",
        help="Output TSV report path (default: mapillary_trailhead_report.tsv)",
    )
    parser.add_argument("--email", default="trasee@skillfy.ro")
    parser.add_argument("--secret-file", default="")
    parser.add_argument("--limit", type=int, default=0)
    parser.add_argument("--workers", type=int, default=6)
    return parser.parse_args(argv)


def main() -> None:
    args = parse_args()
    mly_token = check_source_key("mapillary", "MAPILLARY_TOKEN")
    if not mly_token:
        sys.exit(0)

    pb_token: str | None = None
    if args.apply:
        if not args.secret_file:
            raise RuntimeError("--apply requires --secret-file for PocketBase auth")
        password = Path(args.secret_file).read_text(encoding="utf-8").strip()
        auth = pb_auth_with_password(args.pb_url, args.email, password)
        pb_token = str(auth["token"])

    trails = fetch_published_trails(args.pb_url, token=pb_token)
    if args.limit > 0:
        trails = trails[: args.limit]

    client = MapillaryClient(mly_token)
    dry_run = not args.apply
    results = process_trailheads(
        trails,
        client=client,
        dry_run=dry_run,
        patch_fn=(
            None
            if dry_run
            else lambda tid, body: pb_json_request(
                args.pb_url,
                "PATCH",
                f"/api/collections/trails/records/{tid}",
                body,
                token=pb_token,
            )
        ),
        report_path=Path(args.report),
        max_workers=args.workers,
    )
    matched = sum(1 for r in results if r["start_image_id"] or r["end_image_id"])
    print(f"Processed {len(results)} trails; matched={matched}; report={args.report}")


if __name__ == "__main__":
    main()
