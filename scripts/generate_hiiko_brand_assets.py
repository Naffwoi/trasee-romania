#!/usr/bin/env python3
"""Pure-Python stdlib generator for hiiko brand visual assets (Wave RD10).

Generates from a single 1024x1024 Creasta SDF master and a single canonical
hiiko monoline wordmark specification:
  - Single-source swappable wordmark SVGs (app + web, byte-for-byte identical)
  - All iOS AppIcon.appiconset PNGs listed in Contents.json (RGB color_type=2, zero alpha)
  - iOS LaunchBackground.colorset/Contents.json (light #F4F6F3, dark #0F1A17)
  - iOS LaunchImage.imageset PNGs (light #1F5A4E / dark #F2F6F4 on transparent RGBA)
  - Android mipmap launcher_icon & ic_launcher PNGs (mdpi..xxxhdpi)
  - Android adaptive ic_launcher_foreground PNGs (mdpi..xxxhdpi, 66% safe zone RGBA)
  - Web favicons (192, 512, favicon.png 192, apple-touch-icon.png 180 RGB no-alpha, favicon.ico 16+32)
  - Web Open Graph card og-hiiko.png (1200x630 RGB #142420 ink canvas)
"""

from __future__ import annotations

import itertools
import json
import math
import operator
from pathlib import Path
import struct
import zlib
from typing import Iterable, Sequence

REPO_ROOT = Path(__file__).resolve().parent.parent

# Canonical hiiko brand palette (strictly forest/pine + clean neutrals; zero yellow/gold)
COLOR_FOREST = (31, 90, 78)  # #1F5A4E
COLOR_WHITE = (255, 255, 255)  # #FFFFFF
COLOR_LIGHT_BG = (244, 246, 243)  # #F4F6F3
COLOR_DARK_BG = (15, 26, 23)  # #0F1A17
COLOR_DARK_EMBLEM = (242, 246, 244)  # #F2F6F4
COLOR_OG_INK = (20, 36, 32)  # #142420
COLOR_OG_RIDGE_SUBTLE = (25, 48, 42)  # #19302A subtle contour ridge on dark ink
COLOR_OG_FOREST_ACCENT = (61, 158, 136)  # #3D9E88 luminous forest dots on dark ink

MASTER_SIZE = 1024
CREASTA_STROKE_HALF_WIDTH = 0.039  # ~80px stroke width on 1024x1024 master

Point = tuple[float, float]
RGB = tuple[int, int, int]


# ---------------------------------------------------------------------------
# Geometry & Signed Distance Field helpers
# ---------------------------------------------------------------------------


def dist_point_to_segment(
    px: float, py: float, ax: float, ay: float, bx: float, by: float
) -> float:
    """Euclidean distance from point (px, py) to line segment AB (rounded caps/joins)."""
    dx = bx - ax
    dy = by - ay
    len_sq = dx * dx + dy * dy
    if len_sq <= 1e-18:
        return math.hypot(px - ax, py - ay)
    t = ((px - ax) * dx + (py - ay) * dy) / len_sq
    if t < 0.0:
        t = 0.0
    elif t > 1.0:
        t = 1.0
    cx = ax + t * dx
    cy = ay + t * dy
    return math.hypot(px - cx, py - cy)


def dist_to_polyline(px: float, py: float, points: Sequence[Point]) -> float:
    """Minimum Euclidean distance from (px, py) to a continuous polyline."""
    best = math.inf
    for i in range(len(points) - 1):
        ax, ay = points[i]
        bx, by = points[i + 1]
        d = dist_point_to_segment(px, py, ax, ay, bx, by)
        if d < best:
            best = d
    return best


def sample_quad_bezier(
    p0: Point, p1: Point, p2: Point, steps: int = 12
) -> list[Point]:
    """Sample a quadratic Bezier curve into (steps + 1) polyline vertices."""
    pts: list[Point] = []
    for i in range(steps + 1):
        t = i / steps
        mt = 1.0 - t
        x = mt * mt * p0[0] + 2.0 * mt * t * p1[0] + t * t * p2[0]
        y = mt * mt * p0[1] + 2.0 * mt * t * p1[1] + t * t * p2[1]
        pts.append((x, y))
    return pts


def sample_cubic_bezier(
    p0: Point, p1: Point, p2: Point, p3: Point, steps: int = 24
) -> list[Point]:
    """Sample a cubic Bezier curve into (steps + 1) polyline vertices."""
    pts: list[Point] = []
    for i in range(steps + 1):
        t = i / steps
        mt = 1.0 - t
        mt2 = mt * mt
        t2 = t * t
        x = (
            mt2 * mt * p0[0]
            + 3.0 * mt2 * t * p1[0]
            + 3.0 * mt * t2 * p2[0]
            + t2 * t * p3[0]
        )
        y = (
            mt2 * mt * p0[1]
            + 3.0 * mt2 * t * p1[1]
            + 3.0 * mt * t2 * p2[1]
            + t2 * t * p3[1]
        )
        pts.append((x, y))
    return pts


def creasta_polyline() -> list[Point]:
    """Return normalized [0, 1]x[0, 1] vertices of the two-peak Carpathian Creasta ridge.

    Minimalist continuous polyline:
      - Left foothills base -> dominant Carpathian primary summit
      - Smooth gentle valley saddle (quadratic Bezier fillet)
      - Proud secondary Carpathian ridge peak -> right descending slope
    """
    p0 = (0.14, 0.66)
    p1 = (0.39, 0.29)
    saddle_ctrl = (0.55, 0.54)
    p3 = (0.67, 0.38)
    p4 = (0.86, 0.66)

    # Smooth quadratic fillet around the valley saddle while keeping summits crisp
    s_in = (
        p1[0] + 0.80 * (saddle_ctrl[0] - p1[0]),
        p1[1] + 0.80 * (saddle_ctrl[1] - p1[1]),
    )
    s_out = (
        saddle_ctrl[0] + 0.24 * (p3[0] - saddle_ctrl[0]),
        saddle_ctrl[1] + 0.24 * (p3[1] - saddle_ctrl[1]),
    )
    saddle_curve = sample_quad_bezier(s_in, saddle_ctrl, s_out, steps=10)

    return [p0, p1, *saddle_curve, p3, p4]


def transform_polyline(
    points: Sequence[Point],
    scale: float,
    offset_x: float,
    offset_y: float,
    center: Point = (0.5, 0.5),
) -> list[Point]:
    """Scale polyline around `center` and map into pixel space shifted by (offset_x, offset_y)."""
    cx, cy = center
    return [
        ((x - cx) * scale + offset_x, (y - cy) * scale + offset_y)
        for x, y in points
    ]


# ---------------------------------------------------------------------------
# Fast row-pruned SDF rasterization primitives
# ---------------------------------------------------------------------------


def _prepare_segments(
    polylines: Sequence[tuple[Sequence[Point], float]],
    aa: float = 1.0,
) -> list[tuple[float, float, float, float, float, float, float, float, float, float]]:
    """Precompute segment tuples for fast row-bounded SDF rasterization.

    Tuple fields:
      (ax, ay, bx, by, dx, dy, inv_len_sq, radius, pad, min_y, max_y) -> packed below.
    """
    segs: list[tuple[float, float, float, float, float, float, float, float, float, float, float]] = []
    for pts, radius in polylines:
        pad = radius + aa
        for i in range(len(pts) - 1):
            ax, ay = pts[i]
            bx, by = pts[i + 1]
            dx = bx - ax
            dy = by - ay
            len_sq = dx * dx + dy * dy
            inv_len_sq = (1.0 / len_sq) if len_sq > 1e-18 else 0.0
            min_y = min(ay, by) - pad
            max_y = max(ay, by) + pad
            segs.append((ax, ay, bx, by, dx, dy, inv_len_sq, radius, pad, min_y, max_y))
    return segs


def _merge_intervals(intervals: list[tuple[int, int]]) -> list[tuple[int, int]]:
    """Merge overlapping integer [x0, x1] pixel intervals."""
    if len(intervals) <= 1:
        return intervals
    intervals.sort()
    merged: list[tuple[int, int]] = [intervals[0]]
    for x0, x1 in intervals[1:]:
        last_x0, last_x1 = merged[-1]
        if x0 <= last_x1 + 1:
            if x1 > last_x1:
                merged[-1] = (last_x0, x1)
        else:
            merged.append((x0, x1))
    return merged


def _composite_polylines_rgb(
    buf: bytearray,
    width: int,
    height: int,
    polylines: Sequence[tuple[Sequence[Point], float]],
    color: RGB,
    aa: float = 1.0,
) -> None:
    """Alpha-composite anti-aliased polylines onto an existing RGB buffer in place."""
    segs = _prepare_segments(polylines, aa=aa)
    if not segs:
        return

    global_y0 = max(0, int(math.floor(min(s[9] for s in segs))))
    global_y1 = min(height - 1, int(math.ceil(max(s[10] for s in segs))))
    cr, cg, cb = color
    inv_aa = 1.0 / aa

    for y in range(global_y0, global_y1 + 1):
        yc = y + 0.5
        active = []
        intervals: list[tuple[int, int]] = []
        for s in segs:
            if s[9] <= yc <= s[10]:
                ax, ay, bx, by, dx, dy, inv_len_sq, radius, pad, _, _ = s
                if abs(dy) > 1e-9:
                    ta = (yc - pad - ay) / dy
                    tb = (yc + pad - ay) / dy
                    t_lo = max(0.0, min(ta, tb))
                    t_hi = min(1.0, max(ta, tb))
                    xa = ax + t_lo * dx
                    xb = ax + t_hi * dx
                    x0 = max(0, int(math.floor(min(xa, xb) - pad)))
                    x1 = min(width - 1, int(math.ceil(max(xa, xb) + pad)))
                else:
                    x0 = max(0, int(math.floor(min(ax, bx) - pad)))
                    x1 = min(width - 1, int(math.ceil(max(ax, bx) + pad)))
                if x0 <= x1:
                    active.append((ax, ay, dx, dy, inv_len_sq, radius, x0, x1))
                    intervals.append((x0, x1))

        if not intervals:
            continue

        row_base = y * width * 3
        for ix0, ix1 in _merge_intervals(intervals):
            for x in range(ix0, ix1 + 1):
                xc = x + 0.5
                best_sdf = math.inf
                for ax, ay, dx, dy, inv_len_sq, radius, sx0, sx1 in active:
                    if x < sx0 or x > sx1:
                        continue
                    if inv_len_sq == 0.0:
                        d = math.hypot(xc - ax, yc - ay)
                    else:
                        t = ((xc - ax) * dx + (yc - ay) * dy) * inv_len_sq
                        if t < 0.0:
                            t = 0.0
                        elif t > 1.0:
                            t = 1.0
                        d = math.hypot(xc - (ax + t * dx), yc - (ay + t * dy))
                    sdf = d - radius
                    if sdf < best_sdf:
                        best_sdf = sdf
                cov = 0.5 - best_sdf * inv_aa
                if cov <= 0.0:
                    continue
                idx = row_base + x * 3
                if cov >= 1.0:
                    buf[idx] = cr
                    buf[idx + 1] = cg
                    buf[idx + 2] = cb
                else:
                    inv_cov = 1.0 - cov
                    buf[idx] = int(buf[idx] * inv_cov + cr * cov + 0.5)
                    buf[idx + 1] = int(buf[idx + 1] * inv_cov + cg * cov + 0.5)
                    buf[idx + 2] = int(buf[idx + 2] * inv_cov + cb * cov + 0.5)


def _composite_polylines_rgba(
    buf: bytearray,
    width: int,
    height: int,
    polylines: Sequence[tuple[Sequence[Point], float]],
    color: RGB,
    aa: float = 1.0,
) -> None:
    """Render anti-aliased polylines onto a transparent RGBA buffer in place."""
    segs = _prepare_segments(polylines, aa=aa)
    if not segs:
        return

    global_y0 = max(0, int(math.floor(min(s[9] for s in segs))))
    global_y1 = min(height - 1, int(math.ceil(max(s[10] for s in segs))))
    cr, cg, cb = color
    inv_aa = 1.0 / aa

    for y in range(global_y0, global_y1 + 1):
        yc = y + 0.5
        active = []
        intervals: list[tuple[int, int]] = []
        for s in segs:
            if s[9] <= yc <= s[10]:
                ax, ay, bx, by, dx, dy, inv_len_sq, radius, pad, _, _ = s
                if abs(dy) > 1e-9:
                    ta = (yc - pad - ay) / dy
                    tb = (yc + pad - ay) / dy
                    t_lo = max(0.0, min(ta, tb))
                    t_hi = min(1.0, max(ta, tb))
                    xa = ax + t_lo * dx
                    xb = ax + t_hi * dx
                    x0 = max(0, int(math.floor(min(xa, xb) - pad)))
                    x1 = min(width - 1, int(math.ceil(max(xa, xb) + pad)))
                else:
                    x0 = max(0, int(math.floor(min(ax, bx) - pad)))
                    x1 = min(width - 1, int(math.ceil(max(ax, bx) + pad)))
                if x0 <= x1:
                    active.append((ax, ay, dx, dy, inv_len_sq, radius, x0, x1))
                    intervals.append((x0, x1))

        if not intervals:
            continue

        row_base = y * width * 4
        for ix0, ix1 in _merge_intervals(intervals):
            for x in range(ix0, ix1 + 1):
                xc = x + 0.5
                best_sdf = math.inf
                for ax, ay, dx, dy, inv_len_sq, radius, sx0, sx1 in active:
                    if x < sx0 or x > sx1:
                        continue
                    if inv_len_sq == 0.0:
                        d = math.hypot(xc - ax, yc - ay)
                    else:
                        t = ((xc - ax) * dx + (yc - ay) * dy) * inv_len_sq
                        if t < 0.0:
                            t = 0.0
                        elif t > 1.0:
                            t = 1.0
                        d = math.hypot(xc - (ax + t * dx), yc - (ay + t * dy))
                    sdf = d - radius
                    if sdf < best_sdf:
                        best_sdf = sdf
                cov = 0.5 - best_sdf * inv_aa
                if cov <= 0.0:
                    continue
                if cov > 1.0:
                    cov = 1.0
                alpha = int(cov * 255.0 + 0.5)
                if alpha == 0:
                    continue
                idx = row_base + x * 4
                if alpha > buf[idx + 3]:
                    buf[idx] = cr
                    buf[idx + 1] = cg
                    buf[idx + 2] = cb
                    buf[idx + 3] = alpha


def _composite_circle_rgb(
    buf: bytearray,
    width: int,
    height: int,
    cx: float,
    cy: float,
    radius: float,
    color: RGB,
    aa: float = 1.0,
) -> None:
    """Alpha-composite an anti-aliased filled circle onto an RGB buffer."""
    pad = radius + aa
    y0 = max(0, int(math.floor(cy - pad)))
    y1 = min(height - 1, int(math.ceil(cy + pad)))
    x0 = max(0, int(math.floor(cx - pad)))
    x1 = min(width - 1, int(math.ceil(cx + pad)))
    cr, cg, cb = color
    inv_aa = 1.0 / aa

    for y in range(y0, y1 + 1):
        dy = (y + 0.5) - cy
        row_base = y * width * 3
        for x in range(x0, x1 + 1):
            d = math.hypot((x + 0.5) - cx, dy)
            cov = 0.5 + (radius - d) * inv_aa
            if cov <= 0.0:
                continue
            idx = row_base + x * 3
            if cov >= 1.0:
                buf[idx] = cr
                buf[idx + 1] = cg
                buf[idx + 2] = cb
            else:
                inv_cov = 1.0 - cov
                buf[idx] = int(buf[idx] * inv_cov + cr * cov + 0.5)
                buf[idx + 1] = int(buf[idx + 1] * inv_cov + cg * cov + 0.5)
                buf[idx + 2] = int(buf[idx + 2] * inv_cov + cb * cov + 0.5)


def _composite_rounded_rect_rgb(
    buf: bytearray,
    width: int,
    height: int,
    x_min: float,
    y_min: float,
    rect_w: float,
    rect_h: float,
    corner_radius: float,
    color: RGB,
    aa: float = 1.0,
) -> None:
    """Alpha-composite an anti-aliased filled rounded rectangle onto an RGB buffer."""
    half_w = rect_w * 0.5
    half_h = rect_h * 0.5
    cx = x_min + half_w
    cy = y_min + half_h
    bx = half_w - corner_radius
    by = half_h - corner_radius
    cr, cg, cb = color
    inv_aa = 1.0 / aa

    y0 = max(0, int(math.floor(y_min - aa)))
    y1 = min(height - 1, int(math.ceil(y_min + rect_h + aa)))
    x0 = max(0, int(math.floor(x_min - aa)))
    x1 = min(width - 1, int(math.ceil(x_min + rect_w + aa)))

    for y in range(y0, y1 + 1):
        qy = abs((y + 0.5) - cy) - by
        row_base = y * width * 3
        for x in range(x0, x1 + 1):
            qx = abs((x + 0.5) - cx) - bx
            outside = math.hypot(max(qx, 0.0), max(qy, 0.0))
            inside = min(max(qx, qy), 0.0)
            sdf = outside + inside - corner_radius
            cov = 0.5 - sdf * inv_aa
            if cov <= 0.0:
                continue
            idx = row_base + x * 3
            if cov >= 1.0:
                buf[idx] = cr
                buf[idx + 1] = cg
                buf[idx + 2] = cb
            else:
                inv_cov = 1.0 - cov
                buf[idx] = int(buf[idx] * inv_cov + cr * cov + 0.5)
                buf[idx + 1] = int(buf[idx + 1] * inv_cov + cg * cov + 0.5)
                buf[idx + 2] = int(buf[idx + 2] * inv_cov + cb * cov + 0.5)


# ---------------------------------------------------------------------------
# Exact continuous 2D area / box-filter downsampling via Summed-Area Table
# ---------------------------------------------------------------------------


class SummedAreaTableRGB:
    """2D summed-area table for O(1) exact continuous area-filter downsampling."""

    def __init__(self, rgb_bytes: bytes | bytearray, width: int, height: int) -> None:
        if len(rgb_bytes) != width * height * 3:
            raise ValueError(
                f"Expected {width * height * 3} RGB bytes, got {len(rgb_bytes)}"
            )
        self.width = width
        self.height = height
        self._raw = rgb_bytes
        stride = width * 3
        zero_row = [0] * (width + 1)
        sats: list[list[list[int]]] = [[zero_row] for _ in range(3)]
        for y in range(height):
            row_start = y * stride
            row_end = row_start + stride
            for c in range(3):
                row_vals = rgb_bytes[row_start + c : row_end : 3]
                prefix = [0, *itertools.accumulate(row_vals)]
                sats[c].append(list(map(operator.add, sats[c][-1], prefix)))
        self._sats = sats

    def downsample(self, dst_w: int, dst_h: int) -> bytes:
        """Downsample to (dst_w, dst_h) using exact continuous 2D area averaging."""
        if dst_w == self.width and dst_h == self.height:
            return bytes(self._raw)
        if dst_w <= 0 or dst_h <= 0:
            raise ValueError(f"Invalid target dimensions: {(dst_w, dst_h)}")

        src_w = self.width
        src_h = self.height
        sx_scale = src_w / dst_w
        sy_scale = src_h / dst_h
        inv_area = 1.0 / (sx_scale * sy_scale)

        # Precompute horizontal sample coordinates & interpolation weights
        x_coords: list[tuple[int, int, float]] = []
        for dx in range(dst_w + 1):
            x = min(dx * sx_scale, float(src_w))
            x0 = int(x)
            fx = x - x0
            x1 = x0 + 1 if x0 < src_w else src_w
            x_coords.append((x0, x1, fx))

        y_coords: list[tuple[int, int, float]] = []
        for dy in range(dst_h + 1):
            y = min(dy * sy_scale, float(src_h))
            y0 = int(y)
            fy = y - y0
            y1 = y0 + 1 if y0 < src_h else src_h
            y_coords.append((y0, y1, fy))

        sat_r, sat_g, sat_b = self._sats
        out = bytearray(dst_w * dst_h * 3)

        # Evaluate 1D horizontal interpolation at each y boundary row once
        def eval_y_row(sat_c: list[list[int]], y_idx: int) -> list[float]:
            y0, y1, fy = y_coords[y_idx]
            r0 = sat_c[y0]
            r1 = sat_c[y1]
            row_out = [0.0] * (dst_w + 1)
            for i, (x0, x1, fx) in enumerate(x_coords):
                v0 = r0[x0] + fx * (r0[x1] - r0[x0])
                v1 = r1[x0] + fx * (r1[x1] - r1[x0])
                row_out[i] = v0 + fy * (v1 - v0)
            return row_out

        prev_r = eval_y_row(sat_r, 0)
        prev_g = eval_y_row(sat_g, 0)
        prev_b = eval_y_row(sat_b, 0)

        for dy in range(dst_h):
            curr_r = eval_y_row(sat_r, dy + 1)
            curr_g = eval_y_row(sat_g, dy + 1)
            curr_b = eval_y_row(sat_b, dy + 1)
            row_off = dy * dst_w * 3
            for dx in range(dst_w):
                idx = row_off + dx * 3
                vr = (curr_r[dx + 1] - curr_r[dx] - prev_r[dx + 1] + prev_r[dx]) * inv_area
                vg = (curr_g[dx + 1] - curr_g[dx] - prev_g[dx + 1] + prev_g[dx]) * inv_area
                vb = (curr_b[dx + 1] - curr_b[dx] - prev_b[dx + 1] + prev_b[dx]) * inv_area
                out[idx] = 0 if vr < 0.0 else (255 if vr > 255.0 else int(vr + 0.5))
                out[idx + 1] = 0 if vg < 0.0 else (255 if vg > 255.0 else int(vg + 0.5))
                out[idx + 2] = 0 if vb < 0.0 else (255 if vb > 255.0 else int(vb + 0.5))
            prev_r, prev_g, prev_b = curr_r, curr_g, curr_b

        return bytes(out)


def downsample_box_rgb(
    rgb_bytes: bytes | bytearray, src_w: int, src_h: int, dst_w: int, dst_h: int
) -> bytes:
    """Downsample an RGB byte buffer using exact continuous 2D box/area filtering."""
    return SummedAreaTableRGB(rgb_bytes, src_w, src_h).downsample(dst_w, dst_h)


# ---------------------------------------------------------------------------
# PNG and ICO encoders (stdlib-only)
# ---------------------------------------------------------------------------


def _png_chunk(chunk_type: bytes, data: bytes) -> bytes:
    crc = zlib.crc32(chunk_type + data) & 0xFFFFFFFF
    return struct.pack(">I", len(data)) + chunk_type + data + struct.pack(">I", crc)


def _encode_png(
    width: int, height: int, raw_pixels: bytes | bytearray, color_type: int, channels: int
) -> bytes:
    expected = width * height * channels
    if len(raw_pixels) != expected:
        raise ValueError(f"Expected {expected} bytes for {width}x{height}x{channels}, got {len(raw_pixels)}")

    stride = width * channels
    scanlines = bytearray(height * (1 + stride))
    for y in range(height):
        dst = y * (1 + stride)
        scanlines[dst] = 0  # Filter type 0 (None)
        src = y * stride
        scanlines[dst + 1 : dst + 1 + stride] = raw_pixels[src : src + stride]

    ihdr = struct.pack(">IIBBBBB", width, height, 8, color_type, 0, 0, 0)
    idat = zlib.compress(bytes(scanlines), level=9)
    return (
        b"\x89PNG\r\n\x1a\n"
        + _png_chunk(b"IHDR", ihdr)
        + _png_chunk(b"IDAT", idat)
        + _png_chunk(b"IEND", b"")
    )


def encode_png_rgb(width: int, height: int, rgb_bytes: bytes | bytearray) -> bytes:
    """Encode 8-bit RGB PNG (color_type=2, ZERO alpha channel)."""
    return _encode_png(width, height, rgb_bytes, color_type=2, channels=3)


def encode_png_rgba(width: int, height: int, rgba_bytes: bytes | bytearray) -> bytes:
    """Encode 8-bit RGBA PNG (color_type=6, with alpha channel)."""
    return _encode_png(width, height, rgba_bytes, color_type=6, channels=4)


def encode_ico(png_entries: Sequence[tuple[int, int, bytes]]) -> bytes:
    """Encode a multi-size ICO file wrapping standard PNG image entries."""
    count = len(png_entries)
    if count == 0:
        raise ValueError("ICO must contain at least one image entry")

    header = struct.pack("<HHH", 0, 1, count)
    offset = 6 + 16 * count
    directory = bytearray()
    payload = bytearray()

    for width, height, png_bytes in png_entries:
        bw = 0 if width >= 256 else width
        bh = 0 if height >= 256 else height
        directory.extend(
            struct.pack("<BBBBHHII", bw, bh, 0, 0, 1, 24, len(png_bytes), offset)
        )
        payload.extend(png_bytes)
        offset += len(png_bytes)

    return header + bytes(directory) + bytes(payload)


# ---------------------------------------------------------------------------
# Brand asset renderers (Creasta Icon, LaunchImage, Foreground, Wordmark, OG)
# ---------------------------------------------------------------------------


def render_creasta_icon_rgb(size: int = MASTER_SIZE) -> bytes:
    """Render solid #1F5A4E forest square icon with crisp anti-aliased white Creasta ridge."""
    bg_row = bytes(COLOR_FOREST) * size
    buf = bytearray(bg_row * size)
    pts = transform_polyline(
        creasta_polyline(),
        scale=float(size),
        offset_x=size * 0.5,
        offset_y=size * 0.5,
    )
    radius = CREASTA_STROKE_HALF_WIDTH * size
    _composite_polylines_rgb(buf, size, size, [(pts, radius)], COLOR_WHITE, aa=1.0)
    return bytes(buf)


def render_creasta_adaptive_foreground_rgba(size: int) -> bytes:
    """Render transparent RGBA Android adaptive foreground strictly inside 66% safe zone."""
    buf = bytearray(size * size * 4)
    # 0.64 scale ensures every non-transparent pixel (incl. stroke radius + AA)
    # stays strictly inside the 61.1% (66dp/108dp) and 66% adaptive safe circles.
    safe_scale = 0.64
    pts = transform_polyline(
        creasta_polyline(),
        scale=size * safe_scale,
        offset_x=size * 0.5,
        offset_y=size * 0.5,
    )
    radius = CREASTA_STROKE_HALF_WIDTH * size * safe_scale
    _composite_polylines_rgba(buf, size, size, [(pts, radius)], COLOR_WHITE, aa=1.0)
    return bytes(buf)


def render_launch_image_rgba(width: int, height: int, emblem_color: RGB) -> bytes:
    """Render portrait LaunchImage RGBA with crisp anti-aliased Creasta emblem."""
    buf = bytearray(width * height * 4)
    emblem_scale = min(width, height) * 0.84
    pts = transform_polyline(
        creasta_polyline(),
        scale=emblem_scale,
        offset_x=width * 0.5,
        offset_y=height * 0.5,
    )
    radius = CREASTA_STROKE_HALF_WIDTH * emblem_scale
    _composite_polylines_rgba(buf, width, height, [(pts, radius)], emblem_color, aa=1.0)
    return bytes(buf)


# Canonical connected thin monoline `hiiko` wordmark geometry in 162x56 viewBox.
WORDMARK_VIEWBOX_W = 162.0
WORDMARK_VIEWBOX_H = 56.0
WORDMARK_STROKE_WIDTH = 2.8
WORDMARK_DOTS: tuple[tuple[float, float, float], ...] = (
    (54.0, 14.0, 2.5),  # first 'i' dot
    (71.0, 14.0, 2.5),  # second 'i' dot
)
WORDMARK_O_CIRCLE: tuple[float, float, float] = (135.5, 33.75, 10.25)


def _wordmark_stroke_polylines() -> list[list[Point]]:
    """Sample canonical connected thin monoline `hiiko` paths into high-res polylines."""
    # 1. 'h' vertical ascender stem
    h_stem = [(16.0, 10.0), (16.0, 44.0)]

    # 2. 'h' arch -> right leg -> connected trail flow into 'i1'
    h_arch = [
        *sample_cubic_bezier(
            (16.0, 31.5), (16.0, 25.0), (21.0, 23.2), (26.5, 23.2), steps=20
        ),
        *sample_cubic_bezier(
            (26.5, 23.2), (32.0, 23.2), (37.0, 25.0), (37.0, 31.5), steps=20
        )[1:],
        (37.0, 39.5),
        *sample_cubic_bezier(
            (37.0, 39.5), (37.0, 43.2), (39.4, 44.0), (42.5, 44.0), steps=14
        )[1:],
        *sample_cubic_bezier(
            (42.5, 44.0), (46.8, 44.0), (50.8, 41.6), (54.0, 38.5), steps=16
        )[1:],
    ]

    # 3. 'i1' stem -> connected trail flow into 'i2'
    i1_flow = [
        (54.0, 23.5),
        (54.0, 39.5),
        *sample_cubic_bezier(
            (54.0, 39.5), (54.0, 43.2), (56.4, 44.0), (59.5, 44.0), steps=14
        )[1:],
        *sample_cubic_bezier(
            (59.5, 44.0), (63.8, 44.0), (67.8, 41.6), (71.0, 38.5), steps=16
        )[1:],
    ]

    # 4. 'i2' stem -> connected trail flow into 'k'
    i2_flow = [
        (71.0, 23.5),
        (71.0, 39.5),
        *sample_cubic_bezier(
            (71.0, 39.5), (71.0, 43.2), (73.8, 44.0), (77.5, 44.0), steps=14
        )[1:],
        *sample_cubic_bezier(
            (77.5, 44.0), (82.5, 44.0), (87.4, 41.6), (91.0, 38.5), steps=16
        )[1:],
    ]

    # 5. 'k' ascender stem
    k_stem = [(91.0, 10.0), (91.0, 44.0)]

    # 6. 'k' upper diagonal arm
    k_upper = [(111.5, 23.5), (91.0, 36.5)]

    # 7. 'k' lower leg -> connected trail flow seamlessly meeting 'o'
    k_lower_flow = [
        (98.5, 31.8),
        (110.2, 42.2),
        *sample_cubic_bezier(
            (110.2, 42.2), (112.6, 44.2), (115.6, 44.2), (119.2, 43.2), steps=14
        )[1:],
        *sample_cubic_bezier(
            (119.2, 43.2), (122.2, 42.3), (124.6, 40.8), (126.62, 38.88), steps=14
        )[1:],
    ]

    # 8. 'o' clean geometric ring
    ocx, ocy, orad = WORDMARK_O_CIRCLE
    o_ring: list[Point] = []
    ring_steps = 64
    for i in range(ring_steps + 1):
        ang = 2.0 * math.pi * i / ring_steps
        o_ring.append((ocx + orad * math.cos(ang), ocy + orad * math.sin(ang)))

    return [h_stem, h_arch, i1_flow, i2_flow, k_stem, k_upper, k_lower_flow, o_ring]


def build_wordmark_svg() -> str:
    """Build single-source swappable minimalist connected thin monoline `hiiko` SVG."""
    d1_x, d1_y, d1_r = WORDMARK_DOTS[0]
    d2_x, d2_y, d2_r = WORDMARK_DOTS[1]
    ocx, ocy, orad = WORDMARK_O_CIRCLE

    lines = [
        '<svg xmlns="http://www.w3.org/2000/svg" '
        f'viewBox="0 0 {int(WORDMARK_VIEWBOX_W)} {int(WORDMARK_VIEWBOX_H)}" '
        'fill="none" role="img" aria-label="hiiko">',
        f'  <g stroke="currentColor" stroke-width="{WORDMARK_STROKE_WIDTH:g}" '
        'stroke-linecap="round" stroke-linejoin="round">',
        '    <path d="M16 10V44"/>',
        '    <path d="M16 31.5C16 25 21 23.2 26.5 23.2C32 23.2 37 25 37 31.5V39.5'
        'C37 43.2 39.4 44 42.5 44C46.8 44 50.8 41.6 54 38.5"/>',
        '    <path d="M54 23.5V39.5C54 43.2 56.4 44 59.5 44C63.8 44 67.8 41.6 71 38.5"/>',
        '    <path d="M71 23.5V39.5C71 43.2 73.8 44 77.5 44C82.5 44 87.4 41.6 91 38.5"/>',
        '    <path d="M91 10V44"/>',
        '    <path d="M111.5 23.5L91 36.5"/>',
        '    <path d="M98.5 31.8L110.2 42.2C112.6 44.2 115.6 44.2 119.2 43.2'
        'C122.2 42.3 124.6 40.8 126.62 38.88"/>',
        f'    <circle cx="{ocx:g}" cy="{ocy:g}" r="{orad:g}"/>',
        '  </g>',
        f'  <circle cx="{d1_x:g}" cy="{d1_y:g}" r="{d1_r:g}" fill="#1F5A4E"/>',
        f'  <circle cx="{d2_x:g}" cy="{d2_y:g}" r="{d2_r:g}" fill="#1F5A4E"/>',
        '</svg>',
        "",
    ]
    return "\n".join(lines)


def build_launch_background_colorset() -> dict:
    """Build iOS LaunchBackground.colorset/Contents.json dict (#F4F6F3 light / #0F1A17 dark)."""
    return {
        "colors": [
            {
                "idiom": "universal",
                "color": {
                    "color-space": "srgb",
                    "components": {
                        "red": "0xF4",
                        "green": "0xF6",
                        "blue": "0xF3",
                        "alpha": "1.000",
                    },
                },
            },
            {
                "idiom": "universal",
                "appearances": [{"appearance": "luminosity", "value": "dark"}],
                "color": {
                    "color-space": "srgb",
                    "components": {
                        "red": "0x0F",
                        "green": "0x1A",
                        "blue": "0x17",
                        "alpha": "1.000",
                    },
                },
            },
        ],
        "info": {"version": 1, "author": "xcode"},
    }


def render_og_image_rgb(width: int = 1200, height: int = 630) -> bytes:
    """Render 1200x630 RGB Open Graph card on #142420 ink canvas.

    Features a subtle ambient Carpathian ridge contour across the lower canvas,
    a bold #1F5A4E rounded Creasta emblem badge with white ridge, and the crisp
    white `hiiko` monoline wordmark with twin forest green dots.
    """
    bg_row = bytes(COLOR_OG_INK) * width
    buf = bytearray(bg_row * height)

    # Subtle ambient oversized Creasta horizon ridge framing the lower canvas cleanly
    bg_ridge = transform_polyline(
        creasta_polyline(),
        scale=1500.0,
        offset_x=width * 0.50,
        offset_y=height * 1.12,
    )
    _composite_polylines_rgb(
        buf, width, height, [(bg_ridge, 3.5)], COLOR_OG_RIDGE_SUBTLE, aa=1.5
    )

    # Centerpiece lockup: pixel-balanced 256x256 forest badge + `hiiko` monoline wordmark
    badge_size = 256.0
    badge_x = 197.0
    badge_y = (height - badge_size) * 0.5
    _composite_rounded_rect_rgb(
        buf,
        width,
        height,
        x_min=badge_x,
        y_min=badge_y,
        rect_w=badge_size,
        rect_h=badge_size,
        corner_radius=56.0,
        color=COLOR_FOREST,
        aa=1.0,
    )

    badge_ridge = transform_polyline(
        creasta_polyline(),
        scale=badge_size,
        offset_x=badge_x + badge_size * 0.5,
        offset_y=badge_y + badge_size * 0.5,
    )
    _composite_polylines_rgb(
        buf,
        width,
        height,
        [(badge_ridge, CREASTA_STROKE_HALF_WIDTH * badge_size)],
        COLOR_WHITE,
        aa=1.0,
    )

    # Crisp `hiiko` connected monoline strokes rendered from the same canonical spec
    wm_scale = 3.55
    wm_origin_x = 485.0
    wm_origin_y = (height - WORDMARK_VIEWBOX_H * wm_scale) * 0.5 + 4.0
    wm_radius = (WORDMARK_STROKE_WIDTH * 0.5) * wm_scale

    wm_polylines = [
        (
            [(wm_origin_x + x * wm_scale, wm_origin_y + y * wm_scale) for x, y in pts],
            wm_radius,
        )
        for pts in _wordmark_stroke_polylines()
    ]
    _composite_polylines_rgb(buf, width, height, wm_polylines, COLOR_WHITE, aa=1.0)

    # Twin forest dots above "ii" (luminous pine so they stay crisp on #142420 ink)
    for dx, dy, dr in WORDMARK_DOTS:
        _composite_circle_rgb(
            buf,
            width,
            height,
            cx=wm_origin_x + dx * wm_scale,
            cy=wm_origin_y + dy * wm_scale,
            radius=dr * wm_scale,
            color=COLOR_OG_FOREST_ACCENT,
            aa=1.0,
        )

    return bytes(buf)


# ---------------------------------------------------------------------------
# File generation orchestrator
# ---------------------------------------------------------------------------


def _write_bytes(path: Path, data: bytes) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(data)


def _write_text(path: Path, text: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text, encoding="utf-8")


def generate_all(repo_root: Path = REPO_ROOT) -> dict[str, int]:
    """Generate all RD10-2 hiiko brand assets and return per-category file counts."""
    counts: dict[str, int] = {}

    # 1. Single 1024x1024 Creasta master RGB buffer + SAT for exact box-filter downsampling
    master_rgb = render_creasta_icon_rgb(MASTER_SIZE)
    master_sat = SummedAreaTableRGB(master_rgb, MASTER_SIZE, MASTER_SIZE)
    resized_png_cache: dict[int, bytes] = {}

    def get_square_rgb_png(px: int) -> bytes:
        cached = resized_png_cache.get(px)
        if cached is not None:
            return cached
        rgb = master_sat.downsample(px, px)
        png = encode_png_rgb(px, px, rgb)
        resized_png_cache[px] = png
        return png

    # 2. Single-source swappable wordmark SVGs (app + web)
    svg_text = build_wordmark_svg()
    _write_text(repo_root / "app/assets/brand/hiiko_wordmark.svg", svg_text)
    _write_text(repo_root / "web/static/brand/hiiko_wordmark.svg", svg_text)
    counts["wordmark_svgs"] = 2

    # 3. iOS AppIcon.appiconset/*.png (read from Contents.json without corrupting it; RGB color_type=2)
    appicon_dir = repo_root / "app/ios/Runner/Assets.xcassets/AppIcon.appiconset"
    contents = json.loads((appicon_dir / "Contents.json").read_text(encoding="utf-8"))
    ios_targets: dict[str, int] = {}
    for entry in contents["images"]:
        fname = entry["filename"]
        base_size = float(entry["size"].split("x")[0])
        scale = int(entry["scale"].rstrip("x"))
        ios_targets[fname] = round(base_size * scale)

    for fname, px in sorted(ios_targets.items()):
        _write_bytes(appicon_dir / fname, get_square_rgb_png(px))
    counts["ios_app_icons"] = len(ios_targets)

    # 4. iOS LaunchBackground.colorset/Contents.json
    launch_bg_path = (
        repo_root
        / "app/ios/Runner/Assets.xcassets/LaunchBackground.colorset/Contents.json"
    )
    _write_text(
        launch_bg_path,
        json.dumps(build_launch_background_colorset(), indent=2) + "\n",
    )
    counts["ios_launch_background"] = 1

    # 5. iOS LaunchImage.imageset PNGs (RGBA transparent bg, #1F5A4E light / #F2F6F4 dark)
    launch_dir = repo_root / "app/ios/Runner/Assets.xcassets/LaunchImage.imageset"
    launch_specs = [
        ("LaunchImage@1x.png", 209, 256, COLOR_FOREST),
        ("LaunchImage@2x.png", 418, 512, COLOR_FOREST),
        ("LaunchImage@3x.png", 628, 768, COLOR_FOREST),
        ("LaunchImage-dark@1x.png", 209, 256, COLOR_DARK_EMBLEM),
        ("LaunchImage-dark@2x.png", 418, 512, COLOR_DARK_EMBLEM),
        ("LaunchImage-dark@3x.png", 628, 768, COLOR_DARK_EMBLEM),
    ]
    for fname, w, h, color in launch_specs:
        rgba = render_launch_image_rgba(w, h, color)
        _write_bytes(launch_dir / fname, encode_png_rgba(w, h, rgba))
    counts["ios_launch_images"] = len(launch_specs)

    # 6. Android mipmaps (5 densities x 2 files)
    res_dir = repo_root / "app/android/app/src/main/res"
    android_mipmaps = [
        ("mipmap-mdpi", 48),
        ("mipmap-hdpi", 72),
        ("mipmap-xhdpi", 96),
        ("mipmap-xxhdpi", 144),
        ("mipmap-xxxhdpi", 192),
    ]
    mipmap_count = 0
    for folder, px in android_mipmaps:
        png = get_square_rgb_png(px)
        for fname in ("launcher_icon.png", "ic_launcher.png"):
            _write_bytes(res_dir / folder / fname, png)
            mipmap_count += 1
    counts["android_mipmaps"] = mipmap_count

    # 7. Android adaptive foregrounds (5 densities, RGBA transparent bg, 66% safe zone)
    android_foregrounds = [
        ("drawable-mdpi", 108),
        ("drawable-hdpi", 162),
        ("drawable-xhdpi", 216),
        ("drawable-xxhdpi", 324),
        ("drawable-xxxhdpi", 432),
    ]
    for folder, px in android_foregrounds:
        rgba = render_creasta_adaptive_foreground_rgba(px)
        _write_bytes(
            res_dir / folder / "ic_launcher_foreground.png",
            encode_png_rgba(px, px, rgba),
        )
    counts["android_foregrounds"] = len(android_foregrounds)

    # 8. Web favicons, apple-touch-icon (RGB no alpha), multi-size favicon.ico, OG card
    web_static = repo_root / "web/static"
    _write_bytes(web_static / "favicon-192x192.png", get_square_rgb_png(192))
    _write_bytes(web_static / "favicon-512x512.png", get_square_rgb_png(512))
    _write_bytes(web_static / "favicon.png", get_square_rgb_png(192))
    _write_bytes(web_static / "apple-touch-icon.png", get_square_rgb_png(180))

    ico_bytes = encode_ico(
        [
            (16, 16, get_square_rgb_png(16)),
            (32, 32, get_square_rgb_png(32)),
        ]
    )
    _write_bytes(web_static / "favicon.ico", ico_bytes)

    og_rgb = render_og_image_rgb(1200, 630)
    _write_bytes(web_static / "og-hiiko.png", encode_png_rgb(1200, 630, og_rgb))
    counts["web_assets"] = 6

    return counts


def main() -> None:
    counts = generate_all(REPO_ROOT)
    total = sum(counts.values())
    print(f"Generated {total} hiiko brand assets: {json.dumps(counts, sort_keys=True)}")


if __name__ == "__main__":
    main()
