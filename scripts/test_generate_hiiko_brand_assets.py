"""Tests for scripts/generate_hiiko_brand_assets.py and generated hiiko brand assets."""

from __future__ import annotations

import json
import math
from pathlib import Path
import re
import struct
import sys
import unittest
import xml.etree.ElementTree as ET
import zlib

SCRIPTS_DIR = Path(__file__).resolve().parent
REPO_ROOT = SCRIPTS_DIR.parent
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

import generate_hiiko_brand_assets as gen  # noqa: E402


PNG_SIGNATURE = b"\x89PNG\r\n\x1a\n"


def parse_png(data: bytes) -> tuple[int, int, int, int, bytes]:
    """Parse PNG bytes and return (width, height, bit_depth, color_type, raw_pixels)."""
    if not data.startswith(PNG_SIGNATURE):
        raise AssertionError("Missing PNG signature")
    pos = len(PNG_SIGNATURE)
    width = height = bit_depth = color_type = 0
    idat_parts: list[bytes] = []
    seen_ihdr = False
    seen_iend = False

    while pos < len(data):
        if pos + 8 > len(data):
            raise AssertionError("Truncated PNG chunk header")
        length, chunk_type = struct.unpack(">I4s", data[pos : pos + 8])
        pos += 8
        if pos + length + 4 > len(data):
            raise AssertionError(f"Truncated PNG chunk {chunk_type!r}")
        chunk_data = data[pos : pos + length]
        pos += length
        (stored_crc,) = struct.unpack(">I", data[pos : pos + 4])
        pos += 4
        calc_crc = zlib.crc32(chunk_type + chunk_data) & 0xFFFFFFFF
        if stored_crc != calc_crc:
            raise AssertionError(
                f"CRC mismatch in {chunk_type!r}: {stored_crc:#x} != {calc_crc:#x}"
            )

        if chunk_type == b"IHDR":
            width, height, bit_depth, color_type, comp, filt, interlace = struct.unpack(
                ">IIBBBBB", chunk_data
            )
            if (comp, filt, interlace) != (0, 0, 0):
                raise AssertionError(
                    f"Unsupported PNG IHDR flags: {(comp, filt, interlace)}"
                )
            seen_ihdr = True
        elif chunk_type == b"IDAT":
            idat_parts.append(chunk_data)
        elif chunk_type == b"IEND":
            seen_iend = True
            break

    if not seen_ihdr or not seen_iend:
        raise AssertionError("PNG missing IHDR or IEND chunk")

    channels = {2: 3, 6: 4}.get(color_type)
    if channels is None:
        raise AssertionError(f"Unexpected PNG color_type {color_type}")
    if bit_depth != 8:
        raise AssertionError(f"Unexpected PNG bit_depth {bit_depth}")

    decompressed = zlib.decompress(b"".join(idat_parts))
    stride = width * channels
    expected_len = height * (1 + stride)
    if len(decompressed) != expected_len:
        raise AssertionError(
            f"Decompressed IDAT size {len(decompressed)} != expected {expected_len}"
        )

    pixels = bytearray(width * height * channels)
    for y in range(height):
        row_start = y * (1 + stride)
        filter_type = decompressed[row_start]
        if filter_type != 0:
            raise AssertionError(f"Expected filter type 0, got {filter_type} at row {y}")
        pixels[y * stride : (y + 1) * stride] = decompressed[
            row_start + 1 : row_start + 1 + stride
        ]

    return width, height, bit_depth, color_type, bytes(pixels)


def is_yellow_or_gold(r: int, g: int, b: int) -> bool:
    """Return True if an RGB color falls in the forbidden yellow/amber/gold band."""
    return r >= 170 and g >= 130 and b <= 110 and (r - b) >= 60 and (g - b) >= 40


def assert_no_yellow_gold_pixels(
    test: unittest.TestCase, pixels: bytes, channels: int, label: str
) -> None:
    step = channels
    for i in range(0, len(pixels), step):
        if channels == 4 and pixels[i + 3] == 0:
            continue
        r, g, b = pixels[i], pixels[i + 1], pixels[i + 2]
        if is_yellow_or_gold(r, g, b):
            test.fail(f"Forbidden yellow/gold pixel {(r, g, b)} found in {label}")


class GeneratorHelperTests(unittest.TestCase):
    def test_dist_point_to_segment_projection_and_endpoints(self) -> None:
        # Perpendicular midpoint projection
        self.assertAlmostEqual(
            gen.dist_point_to_segment(5.0, 3.0, 0.0, 0.0, 10.0, 0.0), 3.0, places=6
        )
        # Clamped to start endpoint (produces rounded cap)
        self.assertAlmostEqual(
            gen.dist_point_to_segment(-3.0, 4.0, 0.0, 0.0, 10.0, 0.0), 5.0, places=6
        )
        # Clamped to end endpoint
        self.assertAlmostEqual(
            gen.dist_point_to_segment(13.0, -4.0, 0.0, 0.0, 10.0, 0.0), 5.0, places=6
        )
        # Degenerate zero-length segment
        self.assertAlmostEqual(
            gen.dist_point_to_segment(3.0, 4.0, 0.0, 0.0, 0.0, 0.0), 5.0, places=6
        )

    def test_creasta_polyline_has_two_peaks_and_valley_saddle(self) -> None:
        pts = gen.creasta_polyline()
        self.assertGreaterEqual(len(pts), 5)
        for x, y in pts:
            self.assertGreater(x, 0.05)
            self.assertLess(x, 0.95)
            self.assertGreater(y, 0.15)
            self.assertLess(y, 0.85)

        # Must be strictly left-to-right monotonic ridge
        xs = [p[0] for p in pts]
        self.assertEqual(xs, sorted(xs))

        # Local minima in y are visual peaks (y grows downward)
        ys = [p[1] for p in pts]
        peak_indices = [
            i for i in range(1, len(ys) - 1) if ys[i] < ys[i - 1] and ys[i] < ys[i + 1]
        ]
        self.assertEqual(
            len(peak_indices), 2, f"Expected 2 peaks in Creasta ridge, got {peak_indices}"
        )
        primary_peak_y = ys[peak_indices[0]]
        secondary_peak_y = ys[peak_indices[1]]
        self.assertLess(
            primary_peak_y,
            secondary_peak_y,
            "Primary Carpathian summit should be taller (smaller y) than secondary peak",
        )
        saddle_y = max(ys[peak_indices[0] : peak_indices[1] + 1])
        self.assertGreater(
            saddle_y,
            secondary_peak_y + 0.05,
            "Valley saddle between peaks should dip noticeably below secondary peak",
        )

    def test_downsample_box_rgb_constant_and_quadrants(self) -> None:
        # Constant color invariance across non-integer ratio
        solid = bytes((31, 90, 78)) * (10 * 10)
        out = gen.downsample_box_rgb(solid, 10, 10, 3, 3)
        self.assertEqual(len(out), 3 * 3 * 3)
        self.assertEqual(out, bytes((31, 90, 78)) * 9)

        # 4x4 image split into 4 solid 2x2 quadrants -> 2x2 exact match
        q_tl = (10, 20, 30)
        q_tr = (40, 50, 60)
        q_bl = (70, 80, 90)
        q_br = (200, 210, 220)
        buf = bytearray()
        for y in range(4):
            for x in range(4):
                if y < 2 and x < 2:
                    buf.extend(q_tl)
                elif y < 2 and x >= 2:
                    buf.extend(q_tr)
                elif y >= 2 and x < 2:
                    buf.extend(q_bl)
                else:
                    buf.extend(q_br)
        down2 = gen.downsample_box_rgb(bytes(buf), 4, 4, 2, 2)
        self.assertEqual(down2, bytes(q_tl + q_tr + q_bl + q_br))

        # Downsampling to 1x1 averages all 4 quadrants evenly
        down1 = gen.downsample_box_rgb(bytes(buf), 4, 4, 1, 1)
        expected_avg = bytes(
            round((q_tl[c] + q_tr[c] + q_bl[c] + q_br[c]) / 4.0) for c in range(3)
        )
        self.assertEqual(down1, expected_avg)

    def test_png_rgb_and_rgba_roundtrip(self) -> None:
        rgb = bytes([31, 90, 78, 255, 255, 255, 20, 36, 32, 242, 246, 244])
        png_rgb = gen.encode_png_rgb(2, 2, rgb)
        w, h, depth, ctype, decoded = parse_png(png_rgb)
        self.assertEqual((w, h, depth, ctype), (2, 2, 8, 2))
        self.assertEqual(decoded, rgb)

        rgba = bytes([31, 90, 78, 255, 0, 0, 0, 0])
        png_rgba = gen.encode_png_rgba(2, 1, rgba)
        w, h, depth, ctype, decoded = parse_png(png_rgba)
        self.assertEqual((w, h, depth, ctype), (2, 1, 8, 6))
        self.assertEqual(decoded, rgba)

    def test_encode_ico_structure(self) -> None:
        p16 = gen.encode_png_rgb(16, 16, bytes((31, 90, 78)) * (16 * 16))
        p32 = gen.encode_png_rgb(32, 32, bytes((31, 90, 78)) * (32 * 32))
        ico = gen.encode_ico([(16, 16, p16), (32, 32, p32)])

        reserved, ico_type, count = struct.unpack_from("<HHH", ico, 0)
        self.assertEqual((reserved, ico_type, count), (0, 1, 2))

        e1 = struct.unpack_from("<BBBBHHII", ico, 6)
        e2 = struct.unpack_from("<BBBBHHII", ico, 22)
        self.assertEqual((e1[0], e1[1], e1[6]), (16, 16, len(p16)))
        self.assertEqual((e2[0], e2[1], e2[6]), (32, 32, len(p32)))
        self.assertEqual(ico[e1[7] : e1[7] + e1[6]], p16)
        self.assertEqual(ico[e2[7] : e2[7] + e2[6]], p32)

    def test_render_creasta_icon_small_preview(self) -> None:
        rgb = gen.render_creasta_icon_rgb(64)
        self.assertEqual(len(rgb), 64 * 64 * 3)
        # Top-left corner must be solid forest #1F5A4E
        self.assertEqual(tuple(rgb[0:3]), (31, 90, 78))
        # Must contain bright white pixels from Creasta ridge
        has_white = any(
            rgb[i] >= 250 and rgb[i + 1] >= 250 and rgb[i + 2] >= 250
            for i in range(0, len(rgb), 3)
        )
        self.assertTrue(has_white, "Creasta icon must contain crisp white ridge pixels")
        assert_no_yellow_gold_pixels(self, rgb, 3, "render_creasta_icon_rgb(64)")


class GeneratedBrandAssetsTests(unittest.TestCase):
    def test_wordmark_svgs_identical_and_valid(self) -> None:
        app_svg = REPO_ROOT / "app/assets/brand/hiiko_wordmark.svg"
        web_svg = REPO_ROOT / "web/static/brand/hiiko_wordmark.svg"
        self.assertTrue(app_svg.is_file(), f"Missing {app_svg}")
        self.assertTrue(web_svg.is_file(), f"Missing {web_svg}")

        app_text = app_svg.read_text(encoding="utf-8")
        web_text = web_svg.read_text(encoding="utf-8")
        self.assertEqual(app_text, web_text, "App and Web wordmark SVGs must be identical")

        root = ET.fromstring(app_text)
        self.assertTrue(root.tag.endswith("svg"))
        view_box = root.attrib.get("viewBox", "")
        vb_nums = [float(x) for x in view_box.split()]
        self.assertEqual(len(vb_nums), 4, f"Invalid viewBox: {view_box!r}")
        self.assertGreater(vb_nums[2], 0)
        self.assertGreater(vb_nums[3], 0)

        # Verify currentColor stroke usage and exactly two #1F5A4E green dots on "ii"
        current_color_strokes = [
            el for el in root.iter() if el.attrib.get("stroke") == "currentColor"
        ]
        self.assertGreaterEqual(
            len(current_color_strokes),
            1,
            "Wordmark SVG must use stroke='currentColor' for light/dark theme adaptation",
        )
        green_dots = [
            el
            for el in root.iter()
            if el.tag.endswith("circle")
            and el.attrib.get("fill", "").upper() == "#1F5A4E"
        ]
        self.assertEqual(
            len(green_dots),
            2,
            f"Wordmark SVG must contain exactly 2 #1F5A4E dots on 'ii', found {len(green_dots)}",
        )

        # Ensure zero yellow/gold hex colors in SVG
        for hex_match in re.findall(r"#([0-9a-fA-F]{6})\b", app_text):
            r = int(hex_match[0:2], 16)
            g = int(hex_match[2:4], 16)
            b = int(hex_match[4:6], 16)
            self.assertFalse(
                is_yellow_or_gold(r, g, b),
                f"Forbidden yellow/gold hex #{hex_match} in wordmark SVG",
            )

    def test_ios_app_icons_all_rgb_no_alpha_and_exact_sizes(self) -> None:
        appicon_dir = (
            REPO_ROOT / "app/ios/Runner/Assets.xcassets/AppIcon.appiconset"
        )
        contents = json.loads((appicon_dir / "Contents.json").read_text(encoding="utf-8"))
        expected_sizes: dict[str, int] = {}
        for entry in contents["images"]:
            fname = entry["filename"]
            base_w = float(entry["size"].split("x")[0])
            scale = int(entry["scale"].rstrip("x"))
            px = round(base_w * scale)
            expected_sizes[fname] = px

        self.assertGreaterEqual(len(expected_sizes), 21)

        actual_pngs = sorted(p.name for p in appicon_dir.glob("*.png"))
        self.assertEqual(actual_pngs, sorted(expected_sizes.keys()))

        for fname, expected_px in sorted(expected_sizes.items()):
            with self.subTest(icon=fname, expected_px=expected_px):
                data = (appicon_dir / fname).read_bytes()
                w, h, depth, ctype, pixels = parse_png(data)
                self.assertEqual((w, h), (expected_px, expected_px))
                self.assertEqual(depth, 8)
                self.assertEqual(
                    ctype,
                    2,
                    f"iOS AppIcon {fname} MUST be PNG color_type=2 (RGB, no alpha), got {ctype}",
                )
                # Corner background must be solid forest #1F5A4E
                self.assertEqual(tuple(pixels[0:3]), (31, 90, 78))
                # Must contain bright white Creasta ridge pixels
                max_lum = max(
                    pixels[i] + pixels[i + 1] + pixels[i + 2]
                    for i in range(0, len(pixels), 3)
                )
                self.assertGreaterEqual(max_lum, 650, f"{fname} missing white ridge pixels")
                assert_no_yellow_gold_pixels(self, pixels, 3, fname)

    def test_ios_launch_background_colorset(self) -> None:
        path = (
            REPO_ROOT
            / "app/ios/Runner/Assets.xcassets/LaunchBackground.colorset/Contents.json"
        )
        data = json.loads(path.read_text(encoding="utf-8"))
        colors = data["colors"]
        self.assertEqual(len(colors), 2)

        light = next(c for c in colors if "appearances" not in c)
        dark = next(c for c in colors if "appearances" in c)

        light_comp = light["color"]["components"]
        self.assertEqual(
            (light_comp["red"].upper(), light_comp["green"].upper(), light_comp["blue"].upper()),
            ("0XF4", "0XF6", "0XF3"),
        )
        dark_comp = dark["color"]["components"]
        self.assertEqual(
            (dark_comp["red"].upper(), dark_comp["green"].upper(), dark_comp["blue"].upper()),
            ("0X0F", "0X1A", "0X17"),
        )

    def test_ios_launch_images_dimensions_and_colors(self) -> None:
        launch_dir = (
            REPO_ROOT / "app/ios/Runner/Assets.xcassets/LaunchImage.imageset"
        )
        specs = [
            ("LaunchImage@1x.png", 209, 256, (31, 90, 78)),
            ("LaunchImage@2x.png", 418, 512, (31, 90, 78)),
            ("LaunchImage@3x.png", 628, 768, (31, 90, 78)),
            ("LaunchImage-dark@1x.png", 209, 256, (242, 246, 244)),
            ("LaunchImage-dark@2x.png", 418, 512, (242, 246, 244)),
            ("LaunchImage-dark@3x.png", 628, 768, (242, 246, 244)),
        ]
        for fname, exp_w, exp_h, exp_rgb in specs:
            with self.subTest(launch_image=fname):
                data = (launch_dir / fname).read_bytes()
                w, h, depth, ctype, pixels = parse_png(data)
                self.assertEqual((w, h, depth, ctype), (exp_w, exp_h, 8, 6))
                # Corners must be transparent
                self.assertEqual(pixels[3], 0)
                self.assertEqual(pixels[-1], 0)
                # Must have fully opaque pixels matching target emblem color
                opaque_match = False
                for i in range(0, len(pixels), 4):
                    if pixels[i + 3] == 255:
                        if (pixels[i], pixels[i + 1], pixels[i + 2]) == exp_rgb:
                            opaque_match = True
                            break
                self.assertTrue(
                    opaque_match, f"{fname} missing opaque {exp_rgb} emblem pixels"
                )
                assert_no_yellow_gold_pixels(self, pixels, 4, fname)

    def test_android_mipmaps_and_adaptive_foregrounds(self) -> None:
        res_dir = REPO_ROOT / "app/android/app/src/main/res"
        mipmap_sizes = {
            "mipmap-mdpi": 48,
            "mipmap-hdpi": 72,
            "mipmap-xhdpi": 96,
            "mipmap-xxhdpi": 144,
            "mipmap-xxxhdpi": 192,
        }
        for folder, px in mipmap_sizes.items():
            for fname in ("launcher_icon.png", "ic_launcher.png"):
                path = res_dir / folder / fname
                with self.subTest(path=str(path.relative_to(REPO_ROOT))):
                    w, h, depth, ctype, pixels = parse_png(path.read_bytes())
                    self.assertEqual((w, h, depth), (px, px, 8))
                    self.assertIn(ctype, (2, 6))
                    channels = 3 if ctype == 2 else 4
                    self.assertEqual(tuple(pixels[0:3]), (31, 90, 78))
                    assert_no_yellow_gold_pixels(self, pixels, channels, fname)

        fg_sizes = {
            "drawable-mdpi": 108,
            "drawable-hdpi": 162,
            "drawable-xhdpi": 216,
            "drawable-xxhdpi": 324,
            "drawable-xxxhdpi": 432,
        }
        for folder, px in fg_sizes.items():
            path = res_dir / folder / "ic_launcher_foreground.png"
            with self.subTest(path=str(path.relative_to(REPO_ROOT))):
                w, h, depth, ctype, pixels = parse_png(path.read_bytes())
                self.assertEqual((w, h, depth, ctype), (px, px, 8, 6))
                self.assertEqual(pixels[3], 0, "Foreground corners must be transparent")

                cx = cy = px / 2.0
                safe_radius = 0.33 * px  # 66% adaptive safe-zone diameter
                has_white_opaque = False
                for y in range(px):
                    for x in range(px):
                        idx = (y * px + x) * 4
                        a = pixels[idx + 3]
                        if a > 0:
                            dist = math.hypot((x + 0.5) - cx, (y + 0.5) - cy)
                            self.assertLessEqual(
                                dist,
                                safe_radius + 1.0,
                                f"Non-transparent pixel at ({x},{y}) outside 66% safe zone in {folder}",
                            )
                            if a == 255 and (
                                pixels[idx],
                                pixels[idx + 1],
                                pixels[idx + 2],
                            ) == (255, 255, 255):
                                has_white_opaque = True
                self.assertTrue(
                    has_white_opaque, f"{folder} foreground missing opaque white Creasta"
                )
                assert_no_yellow_gold_pixels(self, pixels, 4, folder)

    def test_web_favicons_apple_touch_ico_and_og_image(self) -> None:
        static_dir = REPO_ROOT / "web/static"

        # Square PNG favicons
        for fname, exp_px, must_be_rgb in (
            ("favicon-192x192.png", 192, False),
            ("favicon-512x512.png", 512, False),
            ("favicon.png", 192, False),
            ("apple-touch-icon.png", 180, True),
        ):
            with self.subTest(web_icon=fname):
                w, h, depth, ctype, pixels = parse_png((static_dir / fname).read_bytes())
                self.assertEqual((w, h, depth), (exp_px, exp_px, 8))
                if must_be_rgb:
                    self.assertEqual(
                        ctype,
                        2,
                        "web/static/apple-touch-icon.png MUST be PNG color_type=2 (RGB no alpha)",
                    )
                channels = 3 if ctype == 2 else 4
                self.assertEqual(tuple(pixels[0:3]), (31, 90, 78))
                assert_no_yellow_gold_pixels(self, pixels, channels, fname)

        # Multi-size ICO (16x16 and 32x32)
        ico_data = (static_dir / "favicon.ico").read_bytes()
        reserved, ico_type, count = struct.unpack_from("<HHH", ico_data, 0)
        self.assertEqual((reserved, ico_type, count), (0, 1, 2))
        seen_dims: set[tuple[int, int]] = set()
        for idx in range(count):
            bw, bh, _cc, _res, _planes, _bpp, size, offset = struct.unpack_from(
                "<BBBBHHII", ico_data, 6 + idx * 16
            )
            entry_bytes = ico_data[offset : offset + size]
            w, h, depth, ctype, pixels = parse_png(entry_bytes)
            self.assertEqual((bw, bh), (w, h))
            seen_dims.add((w, h))
            channels = 3 if ctype == 2 else 4
            assert_no_yellow_gold_pixels(self, pixels, channels, f"favicon.ico[{w}x{h}]")
        self.assertEqual(seen_dims, {(16, 16), (32, 32)})

        # Open Graph card: 1200x630 RGB #142420 canvas + #1F5A4E + white Creasta & hiiko
        og_path = static_dir / "og-hiiko.png"
        self.assertTrue(og_path.is_file(), f"Missing {og_path}")
        w, h, depth, ctype, pixels = parse_png(og_path.read_bytes())
        self.assertEqual((w, h, depth, ctype), (1200, 630, 8, 2))
        self.assertEqual(tuple(pixels[0:3]), (20, 36, 32))  # #142420
        has_forest = False
        has_white = False
        for i in range(0, len(pixels), 3):
            rgb = (pixels[i], pixels[i + 1], pixels[i + 2])
            if rgb == (31, 90, 78):
                has_forest = True
            elif rgb == (255, 255, 255):
                has_white = True
            if has_forest and has_white:
                break
        self.assertTrue(has_forest, "og-hiiko.png must include #1F5A4E forest mark")
        self.assertTrue(has_white, "og-hiiko.png must include crisp white Creasta / hiiko strokes")
        assert_no_yellow_gold_pixels(self, pixels, 3, "og-hiiko.png")


if __name__ == "__main__":
    unittest.main()
