import csv
import io
import json
import tempfile
from pathlib import Path
import unittest
from unittest.mock import patch

import enrich_trail_photos_commons as enrich
from enrich_trail_photos_commons import (
    build_credit,
    build_photo_upload_body,
    is_acceptable_commons_title,
    is_free_license,
    is_in_romania_bbox,
    is_placeholder_photo,
    match_curated_slug,
    new_photo_filename,
    openverse_pick,
    parse_manual_manifest,
    plan_manual_entries,
    run_all,
    should_retry_credit,
)
from photo_match import PeakIndex
from photo_sources import IllustrativePool


class EnrichTrailPhotosCommonsTest(unittest.TestCase):
    def test_romania_bbox_rejects_swiss_tamina_and_accepts_brasov(self) -> None:
        # Pfafers, Switzerland (~46.99N, 9.50E) must be rejected.
        self.assertFalse(is_in_romania_bbox(46.991, 9.501))
        # Canionul Tamina, Brasov (~45.548N, 25.643E) must be accepted.
        self.assertTrue(is_in_romania_bbox(45.548, 25.643))

    def test_license_and_title_filters(self) -> None:
        self.assertTrue(is_free_license("CC0"))
        self.assertTrue(is_free_license("CC BY-SA 4.0"))
        self.assertTrue(is_free_license("CC BY 3.0"))
        self.assertFalse(is_free_license("CC BY-NC 4.0"))
        self.assertFalse(is_free_license("Copyrighted"))

        self.assertTrue(is_acceptable_commons_title("File:RO BV Canionul Tamina.jpg"))
        self.assertFalse(is_acceptable_commons_title("File:Brasov_location_map.svg"))
        self.assertFalse(is_acceptable_commons_title("File:Romania_harta.png"))

    def test_placeholder_detection_and_curated_slug_matching(self) -> None:
        self.assertTrue(is_placeholder_photo(""))
        self.assertTrue(is_placeholder_photo("wanderer_route_placeholder_abc.svg"))
        self.assertFalse(is_placeholder_photo("cascada_tamina_xyz.jpg"))

        self.assertEqual(
            match_curated_slug("Timișu de Sus - Cascada Tamina - Stâna sub Piatra Mare", "DN1"),
            "cascada_tamina",
        )
        self.assertEqual(
            match_curated_slug("Predeal - Fetifoiu - La Șipote", "Predeal"),
            "predeal_clabucet",
        )
        self.assertEqual(
            match_curated_slug("Vf. Ciucaș din Pasul Bratocea"),
            "varful_ciucas",
        )

    def test_match_curated_slug_needs_whole_words_and_nearby_trail(self) -> None:
        # "comuna" contains "omu" but is not the Omu peak.
        self.assertIsNone(match_curated_slug("DJ762 (comuna Vidra) - Cascada Pișoaia Vidrei", ""))
        # A generic word far from the curated place does not match.
        self.assertIsNone(
            match_curated_slug("Bran-sub Măgura Mare-Măgura", "", lat=47.60, lon=24.70)
        )
        # The same word next to the place still matches.
        self.assertEqual(
            match_curated_slug("Curmătura Mocirlele - Poarta de Piatră", "", lat=45.54, lon=25.25),
            "piatra_craiului",
        )
        self.assertEqual(match_curated_slug("Bușteni - Vârful Omu", "", lat=45.42, lon=25.53), "cabana_carpati")
        self.assertIsNone(match_curated_slug("Bușteni - Vârful Omu", "", lat=46.80, lon=23.60))

    def test_build_credit_drops_user_prefix(self) -> None:
        c = build_credit(filename="f.jpg", author='<a href="//x">User:flaviu</a>', license="CC BY-SA 3.0",
                         source_name="Wikimedia Commons", source_url="https://c")
        self.assertEqual(c["author"], "flaviu")

    def test_build_credit_strips_html_and_truncates_author(self) -> None:
        credit = build_credit(
            filename="abc_k3.jpg",
            author="Ana <b>Pop</b>",
            license="CC BY 4.0",
            source_name="Wikimedia Commons",
            source_url="https://commons.wikimedia.org/wiki/File:X.jpg",
        )
        self.assertEqual(
            set(credit.keys()),
            {"file", "author", "license", "source_name", "source_url"},
        )
        self.assertEqual(credit["file"], "abc_k3.jpg")
        self.assertEqual(credit["author"], "Ana Pop")
        self.assertEqual(credit["license"], "CC BY 4.0")
        self.assertEqual(credit["source_name"], "Wikimedia Commons")
        self.assertEqual(credit["source_url"], "https://commons.wikimedia.org/wiki/File:X.jpg")

        long_author = "<span>" + ("A" * 120) + "</span>"
        truncated = build_credit(
            filename="long.jpg",
            author=long_author,
            license="CC0",
            source_name="Openverse",
            source_url="https://example.org/photo",
        )
        self.assertEqual(len(truncated["author"]), 80)

    def test_new_photo_filename_detects_added_file_or_none(self) -> None:
        self.assertEqual(
            new_photo_filename(before=["a.jpg"], after=["a.jpg", "munte_x9.jpg"]),
            "munte_x9.jpg",
        )
        self.assertIsNone(
            new_photo_filename(before=["a.jpg"], after=["a.jpg"]),
        )
        self.assertEqual(
            new_photo_filename(before=["wanderer_route_placeholder_1.svg"], after=["munte_x9.jpg"]),
            "munte_x9.jpg",
        )

    def test_parse_manual_manifest_permissions_and_validation(self) -> None:
        lines = [
            '{"trail_id": "t1", "image": "local.jpg", "author": "Ion Popescu", "source_url": "https://example.ro/1", "permission": "written-permission"}',
            '{"osm_relation": 12345, "image": "https://example.ro/2.jpg", "author": "Maria Ionescu", "source_url": "https://example.ro/2", "permission": "unknown"}',
        ]
        entries, skipped = parse_manual_manifest(lines, allow_unlicensed=False)
        self.assertEqual(len(entries), 1)
        self.assertEqual(entries[0]["trail_id"], "t1")
        self.assertEqual(len(skipped), 1)
        self.assertEqual(skipped[0]["osm_relation"], 12345)

        entries_all, skipped_all = parse_manual_manifest(lines, allow_unlicensed=True)
        self.assertEqual(len(entries_all), 2)
        self.assertEqual(len(skipped_all), 0)

        missing_author = [
            '{"trail_id": "t1", "image": "a.jpg", "author": "Ana", "source_url": "https://example.ro/1", "permission": "cc"}',
            '{"trail_id": "t2", "image": "b.jpg", "source_url": "https://example.ro/2", "permission": "cc"}',
        ]
        with self.assertRaisesRegex(ValueError, r"line 2"):
            parse_manual_manifest(missing_author)

        missing_source_url = [
            '{"trail_id": "t1", "image": "a.jpg", "author": "Ana", "permission": "own"}',
        ]
        with self.assertRaisesRegex(ValueError, r"line 1"):
            parse_manual_manifest(missing_source_url)

    def test_openverse_pick_filters_license_and_width(self) -> None:
        results = [
            {
                "title": "Non-commercial photo",
                "license": "by-nc",
                "license_version": "2.0",
                "width": 1600,
                "height": 1200,
                "creator": "NC Author",
                "foreign_landing_url": "https://flickr.com/photos/nc/1",
                "url": "https://live.staticflickr.com/nc.jpg",
            },
            {
                "title": "No-derivatives photo",
                "license": "by-nd",
                "license_version": "4.0",
                "width": 1600,
                "height": 1200,
                "creator": "ND Author",
                "foreign_landing_url": "https://flickr.com/photos/nd/2",
                "url": "https://live.staticflickr.com/nd.jpg",
            },
            {
                "title": "Too small photo",
                "license": "by-sa",
                "license_version": "2.0",
                "width": 800,
                "height": 600,
                "creator": "Small Author",
                "foreign_landing_url": "https://flickr.com/photos/small/3",
                "url": "https://live.staticflickr.com/small.jpg",
            },
            {
                "title": "Fagaras Ridge",
                "license": "by-sa",
                "license_version": "2.0",
                "width": 1400,
                "height": 933,
                "creator": "Andrei Muntean",
                "foreign_landing_url": "https://flickr.com/photos/andrei/4",
                "url": "https://live.staticflickr.com/fagaras.jpg",
                "source": "flickr",
            },
        ]
        picked = openverse_pick(results)
        self.assertIsNotNone(picked)
        assert picked is not None
        self.assertEqual(picked["author"], "Andrei Muntean")
        self.assertEqual(picked["source_url"], "https://flickr.com/photos/andrei/4")
        self.assertEqual(picked["license"], "CC BY-SA 2.0")

    def test_build_photo_upload_body_appends_with_photos_plus(self) -> None:
        body = build_photo_upload_body("vf_omu.jpg", b"\xff\xd8\xff\xd9", "Boundary123")
        self.assertIn(b'name="photos+"', body)
        self.assertNotIn(b'name="photos";', body)
        self.assertIn(b'filename="vf_omu.jpg"', body)
        self.assertIn(b"--Boundary123--", body)

    def test_plan_manual_entries_skips_already_credited_source_url(self) -> None:
        entries = [
            {
                "trail_id": "t1",
                "image": "a.jpg",
                "author": "Ana",
                "source_url": "https://example.ro/already",
                "permission": "cc",
            },
            {
                "trail_id": "t1",
                "image": "b.jpg",
                "author": "Bogdan",
                "source_url": "https://example.ro/new",
                "permission": "written-permission",
            },
        ]
        existing_credits = [
            {
                "file": "t1_a_xyz.jpg",
                "author": "Ana",
                "license": "CC BY 4.0",
                "source_name": "Manual",
                "source_url": "https://example.ro/already",
            }
        ]
        planned = plan_manual_entries(entries, existing_credits)
        self.assertEqual([e["source_url"] for e in planned], ["https://example.ro/new"])

    def test_should_retry_credit_detects_real_photo_without_credit(self) -> None:
        self.assertTrue(
            should_retry_credit({"id": "t1", "photos": ["real_photo.jpg"], "photo_credits": []})
        )
        self.assertTrue(
            should_retry_credit(
                {
                    "id": "t2",
                    "photos": ["old.jpg", "new.jpg"],
                    "photo_credits": [{"file": "old.jpg", "author": "Ana"}],
                }
            )
        )
        self.assertFalse(
            should_retry_credit(
                {
                    "id": "t3",
                    "photos": ["wanderer_route_placeholder_1.svg"],
                    "photo_credits": [],
                }
            )
        )
        self.assertFalse(
            should_retry_credit(
                {
                    "id": "t4",
                    "photos": ["real_photo.jpg"],
                    "photo_credits": [{"file": "real_photo.jpg", "author": "Ana"}],
                }
            )
        )

    def test_openverse_pick_caps_dimensions_size_and_matches_title_words(self) -> None:
        results = [
            {
                "title": "Random Sunset Beach Ocean",
                "license": "by",
                "license_version": "4.0",
                "width": 1600,
                "height": 1200,
                "creator": "Unrelated",
                "foreign_landing_url": "https://flickr.com/photos/u/1",
                "url": "https://live.staticflickr.com/unrelated.jpg",
            },
            {
                "title": "Creasta Făgăraș Huge Raw",
                "license": "by",
                "license_version": "4.0",
                "width": 1800,
                "height": 1200,
                "filesize": 9 * 1024 * 1024,
                "creator": "Oversize",
                "foreign_landing_url": "https://flickr.com/photos/u/2",
                "url": "https://live.staticflickr.com/oversize.jpg",
            },
            {
                "title": "Creasta Fagaras Moldoveanu",
                "license": "by-sa",
                "license_version": "4.0",
                "width": 3600,
                "height": 2400,
                "creator": "Radu",
                "foreign_landing_url": "https://flickr.com/photos/u/3",
                "url": "https://live.staticflickr.com/3600px.jpg",
                "thumbnail": "https://api.openverse.org/v1/images/3/thumb/",
            },
        ]
        picked = openverse_pick(
            results,
            trail_name="Vârful Moldoveanu",
            location="Munții Făgăraș",
        )
        self.assertIsNotNone(picked)
        assert picked is not None
        self.assertEqual(picked["author"], "Radu")
        self.assertEqual(picked["download_url"], "https://api.openverse.org/v1/images/3/thumb/")


    def test_plan_manual_entries_keys_on_source_url_and_image(self) -> None:
        entries = [
            {"source_url": "https://x/p", "image": "a.jpg"},
            {"source_url": "https://x/p", "image": "b.jpg"},
            {"source_url": "https://x/p", "image": "a.jpg"},
        ]
        planned = plan_manual_entries(entries, [])
        self.assertEqual([e["image"] for e in planned], ["a.jpg", "b.jpg"])
        existing = [{"source_url": "https://x/p", "image": "a.jpg"}]
        planned = plan_manual_entries(entries, existing)
        self.assertEqual([e["image"] for e in planned], ["b.jpg"])

    def test_build_credit_stores_image_only_when_given(self) -> None:
        base = dict(
            filename="f.jpg",
            author="A",
            license="CC0",
            source_name="Manual",
            source_url="https://x/p",
        )
        self.assertEqual(build_credit(**base, image="b.jpg")["image"], "b.jpg")
        self.assertNotIn("image", build_credit(**base))
        self.assertNotIn("image", build_credit(**base, image=""))

    def test_plan_manual_entries_credit_with_image_blocks_only_that_pair(self) -> None:
        entries = [
            {"source_url": "https://x/p", "image": "a.jpg"},
            {"source_url": "https://x/p", "image": "b.jpg"},
        ]
        credit = build_credit(
            filename="f.jpg",
            author="A",
            license="CC0",
            source_name="Manual",
            source_url="https://x/p",
            image="a.jpg",
        )
        planned = plan_manual_entries(entries, [credit])
        self.assertEqual([e["image"] for e in planned], ["b.jpg"])

    def test_run_all_continues_after_failure_and_reports_ids(self) -> None:
        credits_missing = []
        seen = []

        def process(trail):
            seen.append(trail["id"])
            if trail["id"] == "b":
                raise RuntimeError("upload boom")
            if trail["id"] == "c":
                credits_missing.append("c")

        missing, failed = run_all(
            [{"id": "a"}, {"id": "b"}, {"id": "c"}, {"id": "d"}],
            process,
            credits_missing,
        )
        self.assertEqual(seen, ["a", "b", "c", "d"])
        self.assertEqual(missing, ["c"])
        self.assertEqual(failed, ["b"])


class WavePP6EnrichmentTest(unittest.TestCase):
    def _omu_peaks(self) -> PeakIndex:
        return PeakIndex(
            [
                {
                    "name": "Vârful Omu",
                    "lat": 45.44572,
                    "lon": 25.45628,
                    "ele": 2505,
                    "kind": "peak",
                }
            ]
        )

    def test_build_credit_full_fields_and_8_credits_under_20kb(self) -> None:
        base = build_credit(
            filename="omu.jpg",
            author="Ion Popescu",
            license="CC BY-SA 4.0",
            source_name="Wikimedia Commons",
            source_url="https://commons.wikimedia.org/wiki/File:Omu.jpg",
        )
        self.assertEqual(
            set(base.keys()),
            {"file", "author", "license", "source_name", "source_url"},
        )

        full = build_credit(
            filename="omu.jpg",
            author="Ion Popescu",
            license="CC BY-SA 4.0",
            source_name="Flickr",
            source_url="https://www.flickr.com/photos/123/456/",
            author_url="https://www.flickr.com/people/123/",
            license_url="https://creativecommons.org/licenses/by-sa/4.0/",
            original_url="https://live.staticflickr.com/123/456_b.jpg",
            fetched_at="2026-11-26T12:00:00Z",
            photo_lat=45.4458,
            photo_lon=25.4563,
            dist_m=12.4,
            title="Vârful Omu iarna",
            destination_key="peak:Vârful Omu:2505",
            match="place",
            hotlink_required=False,
            image_url="https://images.unsplash.com/photo-123",
            notice="This product uses the Flickr API but is not endorsed or certified by SmugMug, Inc.",
        )
        for key in (
            "file",
            "author",
            "license",
            "source_name",
            "source_url",
            "author_url",
            "license_url",
            "original_url",
            "fetched_at",
            "photo_lat",
            "photo_lon",
            "dist_m",
            "title",
            "destination_key",
            "match",
            "hotlink_required",
            "image_url",
            "notice",
        ):
            self.assertIn(key, full)

        eight_credits = [dict(full, file=f"photo_{i}.jpg") for i in range(8)]
        encoded = json.dumps(eight_credits, ensure_ascii=False).encode("utf-8")
        self.assertLess(len(encoded), 20_000)

    def test_is_ai_commons_metadata_and_geosearch_rejection(self) -> None:
        self.assertTrue(
            enrich.is_ai_commons_metadata(
                {"LicenseShortName": {"value": "PD-algorithm"}},
                "File:Mountain.jpg",
            )
        )
        self.assertTrue(
            enrich.is_ai_commons_metadata(
                {"Categories": {"value": "Bucegi|Images_generated_by_Midjourney"}},
                "File:Bucegi.jpg",
            )
        )
        self.assertTrue(
            enrich.is_ai_commons_metadata(
                {"UsageTerms": {"value": "AI-generated image"}},
                "File:Peak.jpg",
            )
        )
        self.assertTrue(
            enrich.is_ai_commons_metadata(
                {"ImageDescription": {"value": "Created with Stable Diffusion"}},
                "File:Peak.jpg",
            )
        )
        self.assertFalse(
            enrich.is_ai_commons_metadata(
                {
                    "LicenseShortName": {"value": "CC BY-SA 4.0"},
                    "Categories": {"value": "Bucegi Mountains"},
                    "ImageDescription": {"value": "View from Varful Omu"},
                },
                "File:Varful_Omu_Bucegi.jpg",
            )
        )

        geo_payload = {
            "query": {
                "geosearch": [
                    {"title": "File:AI_Omu.jpg", "lat": 45.4457, "lon": 25.4563, "dist": 10},
                    {"title": "File:Real_Omu.jpg", "lat": 45.4458, "lon": 25.4562, "dist": 15},
                ]
            }
        }
        info_payload = {
            "query": {
                "pages": {
                    "1": {
                        "title": "File:AI_Omu.jpg",
                        "imageinfo": [
                            {
                                "width": 1600,
                                "height": 1200,
                                "thumburl": "https://upload.wikimedia.org/ai.jpg",
                                "descriptionurl": "https://commons.wikimedia.org/wiki/File:AI_Omu.jpg",
                                "extmetadata": {
                                    "LicenseShortName": {"value": "PD-algorithm"},
                                    "Artist": {"value": "Bot"},
                                },
                            }
                        ],
                    },
                    "2": {
                        "title": "File:Real_Omu.jpg",
                        "imageinfo": [
                            {
                                "width": 1600,
                                "height": 1200,
                                "thumburl": "https://upload.wikimedia.org/real.jpg",
                                "descriptionurl": "https://commons.wikimedia.org/wiki/File:Real_Omu.jpg",
                                "extmetadata": {
                                    "LicenseShortName": {"value": "CC BY-SA 4.0"},
                                    "Artist": {"value": "Andrei"},
                                },
                            }
                        ],
                    },
                }
            }
        }

        def fake_get_json(url: str) -> dict:
            if "list=geosearch" in url:
                return geo_payload
            return info_payload

        picked = enrich.commons_geosearch_photo(45.44572, 25.45628, get_json=fake_get_json)
        self.assertIsNotNone(picked)
        assert picked is not None
        self.assertEqual(picked["title"], "File:Real_Omu.jpg")

    def test_cli_flags_default_off_and_source_gating(self) -> None:
        args = enrich.parse_args([])
        for flag in (
            "enable_unsplash",
            "enable_pexels",
            "enable_pixabay",
            "enable_magnific",
            "magnific_license_confirmed",
            "enable_flickr",
            "flickr_storage_approved",
            "enable_mapillary",
            "mapillary_approved",
            "enable_openverse",
        ):
            self.assertFalse(getattr(args, flag), msg=f"{flag} must default to False")
        self.assertEqual(args.review_html, "")
        self.assertEqual(args.review_out, "")
        self.assertEqual(args.approve_from, "")
        self.assertEqual(args.peaks_file, "")

        # Magnific without confirmation must refuse cleanly via check_magnific_allowed
        mag_args = enrich.parse_args(["--enable-magnific"])
        with self.assertRaises(RuntimeError):
            enrich.resolve_enabled_sources(mag_args, secret_map={"MAGNIFIC_API_KEY": "k"})

        # Missing keys emit 1-line skip and return disabled without exception
        err = io.StringIO()
        all_on = enrich.parse_args(
            [
                "--enable-unsplash",
                "--enable-pexels",
                "--enable-pixabay",
                "--enable-flickr",
                "--enable-mapillary",
                "--enable-openverse",
            ]
        )
        enabled = enrich.resolve_enabled_sources(all_on, secret_map={}, err_stream=err)
        self.assertEqual(enabled["unsplash"], None)
        self.assertEqual(enabled["pexels"], None)
        self.assertEqual(enabled["pixabay"], None)
        self.assertEqual(enabled["flickr"], None)
        self.assertEqual(enabled["mapillary"], None)
        self.assertTrue(enabled["openverse"])
        self.assertEqual(len([ln for ln in err.getvalue().splitlines() if ln.strip()]), 5)

    def test_fetch_public_trails_requests_polyline_field(self) -> None:
        requested_urls: list[str] = []

        def fake_get_json(url: str, timeout: int = 30, user_agent: str = "") -> dict:
            requested_urls.append(url)
            return {"items": [], "totalPages": 1}

        with patch.object(enrich, "http_get_json", side_effect=fake_get_json):
            enrich.fetch_public_trails("https://trasee.skillfy.ro")

        self.assertEqual(len(requested_urls), 1)
        self.assertIn("polyline", requested_urls[0])

    def test_shared_destination_photo_three_omu_trails_one_search_three_uploads(self) -> None:
        peaks = self._omu_peaks()
        trails = [
            {
                "id": f"omu_{i}",
                "name": f"Traseu {i} spre Omu",
                "location": "Bucegi",
                "lat": 45.410 + i * 0.001,
                "lon": 25.500,
                "route_points": [(45.410 + i * 0.001, 25.500), (45.44572, 25.45628)],
                "photos": [],
                "photo_credits": [],
            }
            for i in range(1, 4)
        ]
        opts = enrich.parse_args(["--radius-m", "4000"])
        counters = {"matched": 0, "shared_reuses": 0}
        dest_cache: dict = {}
        search_calls = []
        download_calls = []
        uploads = []

        def fake_commons(lat: float, lon: float, radius_m: int = 4000) -> list[dict]:
            search_calls.append((lat, lon))
            return [
                {
                    "title": "File:Varful_Omu_2505.jpg",
                    "author": "Elena",
                    "author_url": "https://commons.wikimedia.org/wiki/User:Elena",
                    "license": "CC BY-SA 4.0",
                    "license_url": "https://creativecommons.org/licenses/by-sa/4.0/",
                    "download_url": "https://upload.wikimedia.org/omu.jpg",
                    "original_url": "https://upload.wikimedia.org/omu.jpg",
                    "description_url": "https://commons.wikimedia.org/wiki/File:Varful_Omu_2505.jpg",
                    "lat": 45.4457,
                    "lon": 25.4563,
                    "width": 1600,
                    "height": 1200,
                }
            ]

        def fake_download(url: str) -> bytes:
            download_calls.append(url)
            return b"JPEG_OMU_BYTES"

        def fake_upload(trail: dict, **kwargs) -> None:
            uploads.append((trail["id"], kwargs))

        for t in trails:
            enrich.process_trail(
                t,
                opts=opts,
                curated={},
                token="pb-tok",
                upload=fake_upload,
                counters=counters,
                peaks=peaks,
                destination_cache=dest_cache,
                commons_search_fn=fake_commons,
                download_fn=fake_download,
            )

        self.assertEqual(len(search_calls), 1)
        self.assertAlmostEqual(search_calls[0][0], 45.44572, places=4)
        self.assertEqual(len(download_calls), 1)
        self.assertEqual(len(uploads), 3)
        self.assertEqual(counters["shared_reuses"], 2)
        self.assertEqual(uploads[0][1]["credit_extra"]["destination_key"], "peak:Vârful Omu:2505")

    def test_search_order_and_unsplash_hotlink_and_gating(self) -> None:
        peaks = self._omu_peaks()
        trail = {
            "id": "t_unsplash",
            "name": "Bușteni – Vârful Omu",
            "location": "Bucegi",
            "lat": 45.41,
            "lon": 25.50,
            "route_points": [(45.41, 25.50), (45.44572, 25.45628)],
            "photos": [],
            "photo_credits": [],
        }
        opts = enrich.parse_args([])  # live upload mode (dry_run=False)
        approved_picks = {
            "peak:Vârful Omu:2505": {
                "source": "unsplash",
                "source_name": "Unsplash",
                "match": "place",
                "title": "Omu summit",
                "author": "Ana",
                "author_url": "https://unsplash.com/@ana",
                "license": "Unsplash License",
                "license_url": "https://unsplash.com/license",
                "source_url": "https://unsplash.com/photos/xyz",
                "image_url": "https://images.unsplash.com/photo-xyz",
                "download_location": "https://api.unsplash.com/photos/xyz/download",
                "hotlink_required": True,
            }
        }
        commons_called = []
        uploads = []
        dl_triggers = []
        patched_credits = []

        enrich.process_trail(
            trail,
            opts=opts,
            curated={},
            token="pb-tok",
            upload=lambda *a, **k: uploads.append((a, k)),
            counters={"matched": 0},
            peaks=peaks,
            approved_picks=approved_picks,
            commons_search_fn=lambda *a, **k: commons_called.append(1) or [],
            trigger_download_fn=lambda url: dl_triggers.append(url),
            patch_credits_fn=lambda tr, credits: patched_credits.append((tr["id"], credits)),
        )

        self.assertEqual(commons_called, [])  # approved place stock beats Commons
        self.assertEqual(uploads, [])  # Unsplash never uploads file
        self.assertEqual(dl_triggers, ["https://api.unsplash.com/photos/xyz/download"])
        self.assertEqual(len(patched_credits), 1)
        credit = patched_credits[0][1][-1]
        self.assertTrue(credit["hotlink_required"])
        self.assertEqual(credit["image_url"], "https://images.unsplash.com/photo-xyz")

        # Flickr without --flickr-storage-approved forces dry-run (no upload)
        flickr_opts = enrich.parse_args(["--enable-flickr"])
        flickr_uploads = []
        flickr_trail = {
            "id": "t_flickr",
            "name": "Vârful Necunoscut",
            "location": "Făgăraș",
            "lat": 45.60,
            "lon": 24.73,
            "route_points": [(45.60, 24.73), (45.601, 24.731)],
            "photos": [],
            "photo_credits": [],
        }
        enrich.process_trail(
            flickr_trail,
            opts=flickr_opts,
            curated={},
            token="pb-tok",
            upload=lambda *a, **k: flickr_uploads.append(1),
            counters={"matched": 0},
            peaks=PeakIndex([]),
            commons_search_fn=lambda *a, **k: [],
            flickr_search_fn=lambda lat, lon: [
                {
                    "id": "f1",
                    "source": "flickr",
                    "source_name": "Flickr",
                    "title": "Fagaras",
                    "author": "Mihai",
                    "license": "CC BY 2.0",
                    "source_url": "https://www.flickr.com/photos/u/f1/",
                    "original_url": "https://live.staticflickr.com/f1.jpg",
                    "lat": 45.601,
                    "lon": 24.731,
                    "notice": "This product uses the Flickr API but is not endorsed or certified by SmugMug, Inc.",
                }
            ],
            download_fn=lambda url: b"FLICKR_BYTES",
        )
        self.assertEqual(flickr_uploads, [])

        # Mapillary skipped for peak destinations; only runs for cabin/shelter/start
        mly_calls = []
        mly_opts = enrich.parse_args(["--enable-mapillary", "--mapillary-approved"])
        enrich.process_trail(
            {
                "id": "t_peak",
                "name": "Spre Vârful Omu",
                "lat": 45.41,
                "lon": 25.50,
                "route_points": [(45.41, 25.50), (45.44572, 25.45628)],
                "photos": [],
            },
            opts=mly_opts,
            curated={},
            token="pb-tok",
            upload=lambda *a, **k: None,
            counters={"matched": 0},
            peaks=peaks,
            commons_search_fn=lambda *a, **k: [],
            mapillary_search_fn=lambda lat, lon: mly_calls.append((lat, lon)) or [],
        )
        self.assertEqual(mly_calls, [])

        # Openverse without coords -> review only, never uploaded; illustrative fallback runs after
        ov_uploads = []
        review_items = []
        pool = IllustrativePool(max_per_massif=6)
        pool.add(
            "Făgăraș",
            {
                "id": "px1",
                "source": "pexels",
                "source_name": "Pexels",
                "title": "Fagaras mountains ridge",
                "author": "Dan",
                "license": "Pexels License",
                "source_url": "https://www.pexels.com/photo/1/",
                "original_url": "https://images.pexels.com/photos/1.jpeg",
                "match": "illustrative",
            },
        )
        ov_opts = enrich.parse_args(["--enable-openverse"])
        enrich.process_trail(
            {
                "id": "t_ov",
                "name": "Lacul Bâlea",
                "location": "Făgăraș",
                "lat": 45.60,
                "lon": 24.61,
                "route_points": [],
                "photos": [],
            },
            opts=ov_opts,
            curated={},
            token="pb-tok",
            upload=lambda tr, **k: ov_uploads.append((tr["id"], k)),
            counters={"matched": 0},
            peaks=PeakIndex([]),
            commons_search_fn=lambda *a, **k: [],
            openverse_search_fn=lambda query: [
                {
                    "id": "ov1",
                    "source": "openverse",
                    "source_name": "Openverse (flickr)",
                    "title": "Lacul Bâlea",
                    "author": "Radu",
                    "license": "CC BY 4.0",
                    "source_url": "https://example.org/balea",
                    "download_url": "https://example.org/balea.jpg",
                    "thumbnail_url": "https://example.org/balea_thumb.jpg",
                    "lat": None,
                    "lon": None,
                }
            ],
            illustrative_pool=pool,
            review_items=review_items,
            download_fn=lambda url: b"PEXELS_BYTES",
        )
        self.assertEqual(len(review_items), 1)
        self.assertEqual(review_items[0]["source"], "openverse")
        self.assertEqual(len(ov_uploads), 1)
        self.assertEqual(ov_uploads[0][1]["credit_extra"]["match"], "illustrative")


class WavePP7ReviewAndReportTest(unittest.TestCase):
    def test_render_review_html_and_picks_json_round_trip(self) -> None:
        stock_groups = {
            "peak:Vârful Omu:2505": {
                "destination_key": "peak:Vârful Omu:2505",
                "destination_name": "Vârful Omu",
                "trail_id": "t1",
                "trail_name": "Bușteni – Vârful Omu",
                "massif": "Bucegi",
                "candidates": [
                    {
                        "id": f"u{i}",
                        "source": "unsplash" if i % 2 == 0 else "pexels",
                        "source_name": "Unsplash" if i % 2 == 0 else "Pexels",
                        "match": "place" if i == 0 else "illustrative",
                        "title": f"Bucegi Candidate {i}",
                        "author": f"Author {i}",
                        "author_url": f"https://example.org/u{i}",
                        "license": "Unsplash License" if i % 2 == 0 else "Pexels License",
                        "license_url": "https://unsplash.com/license",
                        "source_url": f"https://example.org/photo/{i}",
                        "image_url": f"https://images.example.org/img_{i}.jpg",
                        "original_url": f"https://images.example.org/img_{i}.jpg",
                        "thumbnail_url": f"https://images.example.org/thumb_{i}.jpg",
                        "download_location": f"https://api.unsplash.com/photos/u{i}/download",
                        "hotlink_required": i % 2 == 0,
                    }
                    for i in range(8)  # >6 to verify cap at 6 stock candidates per destination
                ],
            }
        }
        review_items = [
            {
                "trail_id": "t1",
                "trail_name": "Bușteni – Vârful Omu",
                "destination": "Vârful Omu",
                "destination_key": "peak:Vârful Omu:2505",
                "source": "openverse",
                "source_name": "Openverse (flickr)",
                "title": "Omu Openverse Review",
                "distance": "",
                "license": "CC BY 4.0",
                "license_url": "https://creativecommons.org/licenses/by/4.0/",
                "author": "Radu",
                "author_url": "",
                "source_url": "https://example.org/ov1",
                "thumbnail_url": "https://example.org/ov1_thumb.jpg",
                "original_url": "https://example.org/ov1.jpg",
                "match": "place",
                "status": "review",
            }
        ]

        html_doc = enrich.render_review_html(stock_groups, review_items)
        self.assertIn("<!DOCTYPE html>", html_doc)
        self.assertIn("Vârful Omu", html_doc)
        self.assertIn("Bucegi Candidate 0", html_doc)
        self.assertIn("Bucegi Candidate 5", html_doc)
        self.assertNotIn("Bucegi Candidate 6", html_doc)
        self.assertIn("Omu Openverse Review", html_doc)
        self.assertIn("place", html_doc)
        self.assertIn("illustrative", html_doc)
        self.assertIn('type="radio"', html_doc)
        self.assertIn("picks.json", html_doc)

        with tempfile.TemporaryDirectory() as tmpdir:
            picks_path = Path(tmpdir) / "picks.json"
            selected = {
                "peak:Vârful Omu:2505": stock_groups["peak:Vârful Omu:2505"]["candidates"][0],
                "trail:t2": {
                    "destination_key": "trail:t2",
                    "massif": "Făgăraș",
                    "source": "pexels",
                    "source_name": "Pexels",
                    "match": "illustrative",
                    "title": "Fagaras Ridge",
                    "author": "Dan",
                    "license": "Pexels License",
                    "source_url": "https://www.pexels.com/photo/9/",
                    "original_url": "https://images.pexels.com/9.jpg",
                },
            }
            picks_path.write_text(json.dumps(selected), encoding="utf-8")
            place_picks, ill_pool = enrich.load_approved_picks(picks_path)
            self.assertIn("peak:Vârful Omu:2505", place_picks)
            self.assertEqual(place_picks["peak:Vârful Omu:2505"]["id"], "u0")
            self.assertNotIn("trail:t2", place_picks)
            self.assertIsNotNone(ill_pool.next_for("Făgăraș"))

    def test_write_review_csv_and_approve_from_csv(self) -> None:
        rows = [
            {
                "trail_id": "t1",
                "trail_name": "Lacul Bucura",
                "destination": "Lacul Bucura",
                "destination_key": "trail:t1",
                "source": "openverse",
                "source_name": "Openverse",
                "title": "Lacul Bucura",
                "distance": 120.5,
                "license": "CC BY 4.0",
                "source_url": "https://example.org/b1",
                "thumbnail_url": "https://example.org/b1_thumb.jpg",
                "original_url": "https://example.org/b1.jpg",
                "author": "Ion",
                "status": "ok",
                "match": "place",
            },
            {
                "trail_id": "t2",
                "trail_name": "Lacul Zănoaga",
                "destination": "Lacul Zănoaga",
                "destination_key": "trail:t2",
                "source": "openverse",
                "source_name": "Openverse",
                "title": "Lacul Zanoaga",
                "distance": "",
                "license": "CC0",
                "source_url": "https://example.org/z2",
                "thumbnail_url": "https://example.org/z2_thumb.jpg",
                "original_url": "https://example.org/z2.jpg",
                "author": "Ana",
                "status": "review",
                "match": "place",
            },
        ]
        with tempfile.TemporaryDirectory() as tmpdir:
            csv_path = Path(tmpdir) / "review.csv"
            enrich.write_review_csv(csv_path, rows)
            with csv_path.open("r", encoding="utf-8", newline="") as fh:
                reader = list(csv.DictReader(fh))
            self.assertEqual(len(reader), 2)
            for col in (
                "trail_id",
                "trail_name",
                "destination",
                "source",
                "title",
                "distance",
                "license",
                "source_url",
                "thumbnail_url",
                "status",
                "match",
            ):
                self.assertIn(col, reader[0])

            place_picks, _ = enrich.load_approved_picks(csv_path)
            self.assertIn("t1", place_picks)
            self.assertNotIn("t2", place_picks)
            self.assertEqual(place_picks["t1"]["source_url"], "https://example.org/b1")

    def test_format_dry_run_summary_on_fixtures(self) -> None:
        stats = enrich.new_run_stats()
        stats["trails_processed"] = 5
        stats["accepted_by_source"] = {"commons": 2, "flickr": 1}
        stats["review"] = 3
        stats["rejected_by_reason"] = {"too_far": 4, "ai_generated": 1}
        stats["shared_reuses"] = 2
        stats["api_calls_by_source"] = {"commons": 3, "flickr": 2, "openverse": 1}

        summary = enrich.format_dry_run_summary(stats)
        self.assertIn("5", summary)
        self.assertIn("commons: 2", summary)
        self.assertIn("flickr: 1", summary)
        self.assertIn("review: 3", summary.lower())
        self.assertIn("too_far: 4", summary)
        self.assertIn("ai_generated: 1", summary)
        self.assertIn("shared reuses: 2", summary.lower())
        self.assertIn("api calls", summary.lower())

    def test_http_get_bytes_sanitizes_secrets_on_error(self) -> None:
        from unittest import mock
        import subprocess
        import urllib.error

        # 1. HTTPError does not trigger curl fallback or leak URL query/headers.
        http_err = urllib.error.HTTPError(
            "https://pixabay.com/api/?key=TOPSECRET_PIXABAY&q=bucegi",
            403,
            "Forbidden",
            hdrs=None,
            fp=None,
        )
        with mock.patch("urllib.request.urlopen", side_effect=http_err), mock.patch(
            "subprocess.run"
        ) as run_mock:
            with self.assertRaises(RuntimeError) as ctx:
                enrich.http_get_bytes(
                    "https://pixabay.com/api/?key=TOPSECRET_PIXABAY&q=bucegi",
                    headers={"Authorization": "Client-ID TOPSECRET_UNSPLASH"},
                )
            run_mock.assert_not_called()
            msg = str(ctx.exception)
            self.assertNotIn("TOPSECRET_PIXABAY", msg)
            self.assertNotIn("TOPSECRET_UNSPLASH", msg)
            self.assertIn("pixabay.com/api/", msg)

        # 2. Transport URLError -> curl fallback failure never leaks headers or query params.
        url_err = urllib.error.URLError("tls handshake failed")
        curl_err = subprocess.CalledProcessError(
            22,
            ["/usr/bin/curl", "-H", "Authorization: Client-ID TOPSECRET_UNSPLASH", "https://api.unsplash.com/search/photos?client_id=TOPSECRET_QUERY"],
        )
        with mock.patch("urllib.request.urlopen", side_effect=url_err), mock.patch(
            "subprocess.run", side_effect=curl_err
        ):
            with self.assertRaises(RuntimeError) as ctx2:
                enrich.http_get_bytes(
                    "https://api.unsplash.com/search/photos?client_id=TOPSECRET_QUERY",
                    headers={"Authorization": "Client-ID TOPSECRET_UNSPLASH"},
                )
            msg2 = str(ctx2.exception)
            self.assertNotIn("TOPSECRET_QUERY", msg2)
            self.assertNotIn("TOPSECRET_UNSPLASH", msg2)
            self.assertIn("api.unsplash.com/search/photos", msg2)

    def test_truncate_pixabay_query_caps_at_100_chars(self) -> None:
        long_query = (
            "Intersecție cu traseul bandă albastră spre Poiana Între Vulcani și platoul Masivului "
            "Vulcan pe creasta principală a Munților Apuseni"
        )
        truncated = enrich._truncate_pixabay_query(long_query)
        self.assertLessEqual(len(truncated), 100)
        self.assertTrue(truncated)
        self.assertFalse(truncated.endswith(" "))
        self.assertEqual(enrich._truncate_pixabay_query("  Vârful   Omu   Bucegi "), "Vârful Omu Bucegi")

    def test_stock_rate_limit_disables_source_without_failing_trail(self) -> None:
        opts = enrich.parse_args(["--dry-run", "--enable-unsplash", "--enable-pixabay"])
        enabled = {"unsplash": "k-u", "pixabay": "k-p"}
        stock_groups: dict[str, dict] = {}
        stats = enrich.new_run_stats()
        calls: list[tuple[str, str]] = []

        def stock_search(source: str, query: str) -> list[dict]:
            calls.append((source, query))
            if source == "unsplash":
                raise RuntimeError("HTTP 403 GET https://api.unsplash.com/search/photos")
            return [
                {
                    "id": "px1",
                    "source": "pixabay",
                    "source_name": "Pixabay",
                    "title": "Bucegi mountains",
                    "author": "Ion",
                    "license": "Pixabay Content License",
                    "source_url": "https://pixabay.com/photos/1/",
                    "original_url": "https://pixabay.com/get/1.jpg",
                    "tags": ["Bucegi", "Romania", "mountains"],
                }
            ]

        trail = {
            "id": "t1",
            "name": "Bușteni - Vârful Omu",
            "location": "Bucegi",
            "lat": 45.41,
            "lon": 25.53,
            "route_points": [],
            "photos": [],
        }
        enrich.process_trail(
            trail,
            opts=opts,
            curated={},
            token=None,
            upload=lambda *a, **k: None,
            counters={"matched": 0},
            enabled_sources=enabled,
            stock_review_groups=stock_groups,
            stats=stats,
            commons_search_fn=lambda *a, **k: [],
            stock_search_fn=stock_search,
        )
        self.assertIsNone(enabled["unsplash"])
        self.assertEqual(enabled["pixabay"], "k-p")
        self.assertEqual(len(stock_groups["trail:t1"]["candidates"]), 1)
        self.assertEqual(stock_groups["trail:t1"]["candidates"][0]["source"], "pixabay")
        # Second trail should not hit unsplash again
        calls.clear()
        enrich.process_trail(
            {**trail, "id": "t2", "name": "Sinaia - Babele"},
            opts=opts,
            curated={},
            token=None,
            upload=lambda *a, **k: None,
            counters={"matched": 0},
            enabled_sources=enabled,
            stock_review_groups=stock_groups,
            stats=stats,
            commons_search_fn=lambda *a, **k: [],
            stock_search_fn=stock_search,
        )
        self.assertFalse(any(src == "unsplash" for src, _ in calls))


class LandmarkSearchAndAntiBSTest(unittest.TestCase):
    def test_curated_10km_cap_prevents_cross_massif_mismatches(self) -> None:
        # Măgura Codlei (45.702, 25.405) is ~24km from Piatra Craiului centroid -> must NOT match
        self.assertIsNone(
            match_curated_slug("Complexul Turistic Codlea - Măgura Codlei", "", lat=45.702, lon=25.405)
        )
        # Munții Baiului (45.41, 25.60) ~14km from Cabana Carpați / Predeal -> must NOT match Omu via "sinaia"/"predeal"
        self.assertIsNone(
            match_curated_slug("Sinaia - Vf. Baiul Mare", "", lat=45.38, lon=25.61)
        )

    def test_commons_objective_ranking_and_title_search_keeps_churches(self) -> None:
        from photo_match import PeakIndex

        # 1. Landmark photo at 500m beats closer generic/excluded photos
        opts = enrich.parse_args(["--dry-run"])
        uploads = []
        trail = {
            "id": "t_cave",
            "name": "Chiscău - Peștera Urșilor",
            "lat": 46.550,
            "lon": 22.570,
            "route_points": [(46.550, 22.570)],
            "photos": [],
        }
        commons_cands = [
            {
                "source": "commons",
                "source_name": "Wikimedia Commons",
                "title": "File:Sarmale_din_zona_Apuseni_4.jpg",
                "categories": "Romanian food",
                "lat": 46.5501,
                "lon": 22.5701,
                "license": "CC BY 4.0",
                "author": "A",
                "description_url": "https://commons.wikimedia.org/wiki/File:Sarmale.jpg",
                "download_url": "https://upload.wikimedia.org/sarmale.jpg",
            },
            {
                "source": "commons",
                "source_name": "Wikimedia Commons",
                "title": "File:Chiscau_street.jpg",
                "categories": "Streets in Bihor",
                "lat": 46.5505,
                "lon": 22.5705,
                "license": "CC BY 4.0",
                "author": "B",
                "description_url": "https://commons.wikimedia.org/wiki/File:Street.jpg",
                "download_url": "https://upload.wikimedia.org/street.jpg",
            },
            {
                "source": "commons",
                "source_name": "Wikimedia Commons",
                "title": "File:Pestera_Ursilor_stalagmite.jpg",
                "categories": "Caves in Romania",
                "lat": 46.5540,
                "lon": 22.5700,
                "license": "CC BY-SA 4.0",
                "author": "C",
                "description_url": "https://commons.wikimedia.org/wiki/File:Pestera_Ursilor_stalagmite.jpg",
                "download_url": "https://upload.wikimedia.org/ursilor.jpg",
            },
        ]
        stats = enrich.new_run_stats()
        enrich.process_trail(
            trail,
            opts=opts,
            curated={},
            token=None,
            upload=lambda tr, **k: uploads.append(k),
            counters={"matched": 0},
            peaks=PeakIndex([]),
            commons_search_fn=lambda lat, lon, r: commons_cands,
            stats=stats,
        )
        self.assertEqual(stats["accepted_by_source"].get("commons"), 1)
        self.assertEqual(stats["rejected_by_reason"].get("excluded_subject"), 1)

        # 2. Church / monastery photo is ACCEPTED when it matches trail objective
        church_trail = {
            "id": "t_church",
            "name": "Cacica - Biserica Cacica",
            "lat": 47.636,
            "lon": 25.900,
            "route_points": [(47.636, 25.900)],
            "photos": [],
        }
        church_cands = [
            {
                "source": "commons",
                "source_name": "Wikimedia Commons",
                "title": "File:Biserica_Ortodoxa_Cacica.jpg",
                "categories": "Churches in Suceava County",
                "lat": 47.6362,
                "lon": 25.9002,
                "license": "CC BY-SA 4.0",
                "author": "D",
                "description_url": "https://commons.wikimedia.org/wiki/File:Biserica_Ortodoxa_Cacica.jpg",
                "download_url": "https://upload.wikimedia.org/cacica.jpg",
            }
        ]
        church_stats = enrich.new_run_stats()
        enrich.process_trail(
            church_trail,
            opts=opts,
            curated={},
            token=None,
            upload=lambda *a, **k: None,
            counters={"matched": 0},
            peaks=PeakIndex([]),
            commons_search_fn=lambda lat, lon, r: church_cands,
            stats=church_stats,
        )
        self.assertEqual(church_stats["accepted_by_source"].get("commons"), 1)

    def test_commons_search_objective_candidates_finds_geotagged_landmark(self) -> None:
        calls = []

        def fake_get_json(url: str) -> dict:
            calls.append(url)
            if "list=search" in url:
                return {
                    "query": {
                        "search": [
                            {"title": "File:Cetatea_Capalna_vedere.jpg"},
                        ]
                    }
                }
            return {
                "query": {
                    "pages": {
                        "1": {
                            "title": "File:Cetatea_Capalna_vedere.jpg",
                            "coordinates": [{"lat": 45.845, "lon": 23.610}],
                            "imageinfo": [
                                {
                                    "width": 1200,
                                    "height": 800,
                                    "url": "https://upload.wikimedia.org/capalna.jpg",
                                    "thumburl": "https://upload.wikimedia.org/capalna_thumb.jpg",
                                    "descriptionurl": "https://commons.wikimedia.org/wiki/File:Cetatea_Capalna_vedere.jpg",
                                    "extmetadata": {
                                        "LicenseShortName": {"value": "CC BY-SA 4.0"},
                                        "Artist": {"value": "Ion"},
                                        "Categories": {"value": "Căpâlna Dacian Fortress"},
                                    },
                                }
                            ],
                        }
                    }
                }
            }

        cands = enrich.commons_search_objective_candidates("Cetatea Căpâlna", get_json=fake_get_json)
        self.assertEqual(len(cands), 1)
        self.assertEqual(cands[0]["title"], "File:Cetatea_Capalna_vedere.jpg")
        self.assertAlmostEqual(cands[0]["lat"], 45.845)
        self.assertAlmostEqual(cands[0]["lon"], 23.610)

    def test_openverse_requires_romania_context_when_no_coords(self) -> None:
        from photo_match import PeakIndex

        opts = enrich.parse_args(["--dry-run", "--enable-openverse"])
        review_items = []
        enrich.process_trail(
            {
                "id": "t_buta",
                "name": "Lacul Buta",
                "location": "Retezat",
                "lat": 45.32,
                "lon": 22.90,
                "route_points": [(45.32, 22.90)],
                "photos": [],
            },
            opts=opts,
            curated={},
            token=None,
            upload=lambda *a, **k: None,
            counters={"matched": 0},
            peaks=PeakIndex([]),
            commons_search_fn=lambda *a, **k: [],
            commons_objective_search_fn=lambda *a, **k: [],
            openverse_search_fn=lambda q: [
                {
                    "source": "openverse",
                    "source_name": "Openverse",
                    "title": "Buta Airways Embraer 190 at Kyiv",
                    "author": "X",
                    "license": "CC BY-SA 4.0",
                    "source_url": "https://commons.wikimedia.org/wiki/File:Buta_Airways.jpg",
                    "download_url": "https://upload.wikimedia.org/buta_airways.jpg",
                    "lat": None,
                    "lon": None,
                },
                {
                    "source": "openverse",
                    "source_name": "Openverse",
                    "title": "Lacul Buta, Munții Retezat, Romania",
                    "author": "Y",
                    "license": "CC BY 4.0",
                    "source_url": "https://www.flickr.com/photos/y/1",
                    "download_url": "https://live.staticflickr.com/lacul_buta.jpg",
                    "lat": None,
                    "lon": None,
                },
            ],
            review_items=review_items,
        )
        self.assertEqual(len(review_items), 1)
        self.assertIn("Retezat", review_items[0]["title"])

    def test_trails_json_arg_and_landmark_objective_search(self) -> None:
        from photo_match import PeakIndex

        opts = enrich.parse_args(["--dry-run", "--trails-json", "/tmp/example.json"])
        self.assertEqual(opts.trails_json, "/tmp/example.json")

        seen_queries: list[str] = []
        trail = {
            "id": "vf_test",
            "name": "Traseu Chei",
            "location": "Munții Pădurea Craiului",
            "lat": 46.970,
            "lon": 22.510,
            "route_points": [(46.970, 22.510), (46.972, 22.514)],
            "photos": [],
            "landmarks": [
                {"name": "Via Ferrata Casa Zmeului", "kind": "via_ferrata", "priority": 1, "lat": 46.9712, "lon": 22.5134},
            ],
        }
        enrich.process_trail(
            trail,
            opts=opts,
            curated={},
            token=None,
            upload=lambda *a, **k: None,
            counters={"matched": 0},
            peaks=PeakIndex([]),
            commons_objective_search_fn=lambda q: seen_queries.append(q) or [],
            commons_search_fn=lambda *a, **k: [],
        )
        self.assertIn("Via Ferrata Casa Zmeului", seen_queries)

    def test_commons_objective_fallback_bitmap_and_dedup_and_recency_flickr_upgrade(self) -> None:
        from photo_match import PeakIndex

        # 1. commons_search_objective_candidates strips "Via Ferrata " & uses filetype:bitmap + extracts year/assessments
        seen_srsearch: list[str] = []

        def fake_get_json(url: str) -> dict:
            if "list=search" in url:
                seen_srsearch.append(url)
                if "Via+Ferrata" in url:
                    return {"query": {"search": []}}
                return {"query": {"search": [{"title": "File:Castle_dezna_2022.jpg"}]}}
            return {
                "query": {
                    "pages": {
                        "1": {
                            "title": "File:Castle_dezna_2022.jpg",
                            "coordinates": [{"lat": 46.407, "lon": 22.253}],
                            "imageinfo": [
                                {
                                    "timestamp": "2022-08-01T10:00:00Z",
                                    "width": 2400,
                                    "height": 1600,
                                    "url": "https://upload.wikimedia.org/dezna2022.jpg",
                                    "thumburl": "https://upload.wikimedia.org/dezna2022_thumb.jpg",
                                    "descriptionurl": "https://commons.wikimedia.org/wiki/File:Castle_dezna_2022.jpg",
                                    "extmetadata": {
                                        "LicenseShortName": {"value": "CC BY-SA 4.0"},
                                        "Artist": {"value": "Ana"},
                                        "Categories": {"value": "Castles in Romania"},
                                        "DateTimeOriginal": {"value": "2022-07-20 14:15:00"},
                                        "Assessments": {"value": "quality"},
                                    },
                                }
                            ],
                        }
                    }
                }
            }

        cands = enrich.commons_search_objective_candidates("Via Ferrata Cetatea Dezna", get_json=fake_get_json)
        self.assertEqual(len(cands), 1)
        self.assertEqual(cands[0]["captured_year"], 2022)
        self.assertEqual(cands[0]["assessments"], "quality")
        self.assertTrue(any("filetype%3Abitmap" in u for u in seen_srsearch))

        # 2. Deduplication across two different trails in the same area
        opts = enrich.parse_args(["--dry-run"])
        used_keys: set[str] = set()
        picked_titles: list[str] = []
        area_cands = [
            {
                "source": "commons",
                "title": "File:Vadu_A.jpg",
                "lat": 46.9701,
                "lon": 22.5101,
                "license": "CC BY-SA 4.0",
                "captured_at": "2022-06-01",
                "width": 2000,
                "height": 1333,
                "description_url": "https://commons.wikimedia.org/wiki/File:Vadu_A.jpg",
                "download_url": "https://upload.wikimedia.org/vadu_a.jpg",
            },
            {
                "source": "commons",
                "title": "File:Vadu_B.jpg",
                "lat": 46.9702,
                "lon": 22.5102,
                "license": "CC BY-SA 4.0",
                "captured_at": "2021-06-01",
                "width": 2000,
                "height": 1333,
                "description_url": "https://commons.wikimedia.org/wiki/File:Vadu_B.jpg",
                "download_url": "https://upload.wikimedia.org/vadu_b.jpg",
            },
        ]
        for tid in ("vf_1", "vf_2"):
            tr = {"id": tid, "name": f"Via Ferrata {tid}", "lat": 46.97, "lon": 22.51, "route_points": [(46.97, 22.51)], "photos": []}
            with patch("builtins.print", side_effect=lambda msg: picked_titles.append(str(msg))):
                enrich.process_trail(
                    tr,
                    opts=opts,
                    curated={},
                    token=None,
                    upload=lambda *a, **k: None,
                    counters={"matched": 0},
                    peaks=PeakIndex([]),
                    commons_search_fn=lambda *a, **k: area_cands,
                    used_photo_keys=used_keys,
                )
        self.assertEqual(used_keys, {"File:Vadu_A.jpg", "File:Vadu_B.jpg"})

        # 3. Flickr recent appreciated photo beats old Panoramio Commons match in dry-run
        flickr_opts = enrich.parse_args(["--dry-run", "--enable-flickr"])
        printed: list[str] = []
        tr3 = {
            "id": "vf_turzii",
            "name": "Via Ferrata Cheile Turzii",
            "lat": 46.565,
            "lon": 23.676,
            "route_points": [(46.565, 23.676)],
            "photos": [],
        }
        with patch("builtins.print", side_effect=lambda msg: printed.append(str(msg))):
            enrich.process_trail(
                tr3,
                opts=flickr_opts,
                curated={},
                token=None,
                upload=lambda *a, **k: None,
                counters={"matched": 0},
                peaks=PeakIndex([]),
                commons_search_fn=lambda *a, **k: [
                    {
                        "source": "commons",
                        "title": "File:Cheile Turzii - panoramio.jpg",
                        "categories": "Cheile Turzii|Photos from Panoramio",
                        "captured_at": "Taken on 5 May 2009",
                        "lat": 46.5651,
                        "lon": 23.6761,
                        "license": "CC BY 3.0",
                        "description_url": "https://commons.wikimedia.org/wiki/File:Cheile_Turzii_-_panoramio.jpg",
                        "download_url": "https://upload.wikimedia.org/old.jpg",
                    }
                ],
                flickr_search_fn=lambda lat, lon: [
                    {
                        "id": "fl99",
                        "source": "flickr",
                        "source_name": "Flickr",
                        "title": "Cheile Turzii Gorge 2024",
                        "author": "Radu",
                        "license": "CC BY 2.0",
                        "source_url": "https://www.flickr.com/photos/radu/fl99/",
                        "original_url": "https://live.staticflickr.com/fl99.jpg",
                        "captured_at": "2024-06-15 10:00:00",
                        "captured_year": 2024,
                        "views": 2500,
                        "count_faves": 60,
                        "lat": 46.5652,
                        "lon": 23.6762,
                    }
                ],
            )
        self.assertTrue(any("Flickr" in line for line in printed), printed)

        # 4. Specific Commons match beats generic curated local fallback (e.g. Crucea Eroilor vs Cabana Omu)
        with tempfile.TemporaryDirectory() as tmpdir:
            dummy_curated_img = Path(tmpdir) / "cabana_carpati.jpg"
            dummy_curated_img.write_bytes(b"FAKE_CURATED")
            curated_map = {
                "cabana_carpati": {
                    "slug": "cabana_carpati",
                    "file": str(dummy_curated_img),
                    "author": "Old Curated",
                    "license": "CC BY-SA 3.0",
                    "sourceUrl": "https://commons.wikimedia.org/wiki/File:Cabana_Omu,_Varful_Omu.JPG",
                }
            }
            caraiman_trail = {
                "id": "6lfz2osoxmotu82",
                "name": "Cabana Caraiman – Crucea Eroilor Neamului",
                "location": "Munții Bucegi",
                "lat": 45.415,
                "lon": 25.497,
                "route_points": [(45.415, 25.497)],
                "photos": [],
            }
            c_printed: list[str] = []
            with patch("builtins.print", side_effect=lambda msg: c_printed.append(str(msg))):
                enrich.process_trail(
                    caraiman_trail,
                    opts=enrich.parse_args(["--dry-run"]),
                    curated=curated_map,
                    token=None,
                    upload=lambda *a, **k: None,
                    counters={"matched": 0},
                    peaks=PeakIndex([]),
                    commons_search_fn=lambda *a, **k: [
                        {
                            "source": "commons",
                            "title": "File:Crucea_Eroilor_Caraiman_2022.jpg",
                            "lat": 45.4152,
                            "lon": 25.4972,
                            "license": "CC BY-SA 4.0",
                            "captured_at": "2022-09-01",
                            "description_url": "https://commons.wikimedia.org/wiki/File:Crucea_Eroilor_Caraiman_2022.jpg",
                            "download_url": "https://upload.wikimedia.org/crucea.jpg",
                        }
                    ],
                )
            self.assertTrue(any("Crucea_Eroilor_Caraiman_2022.jpg" in ln for ln in c_printed), c_printed)

    def test_pixabay_proposals_require_massif_or_landmark_overlap_and_dedup_illustrative(self) -> None:
        opts = enrich.parse_args(["--dry-run", "--enable-pixabay"])
        enabled = {"pixabay": "k-p"}
        stock_groups: dict[str, dict] = {}
        stats = enrich.new_run_stats()
        used_keys: set[str] = set()

        def pixabay_search(source: str, query: str) -> list[dict]:
            return [
                {
                    "id": "px-generic",
                    "source": "pixabay",
                    "source_name": "Pixabay",
                    "title": "mountains, nature, romania, trees",
                    "author": "A",
                    "license": "Pixabay Content License",
                    "source_url": "https://pixabay.com/photos/1/",
                    "original_url": "https://pixabay.com/get/generic.jpg",
                    "tags": ["mountains", "nature", "romania", "trees"],
                },
                {
                    "id": "px-fagaras",
                    "source": "pixabay",
                    "source_name": "Pixabay",
                    "title": "fagaras, mountains, romania",
                    "author": "B",
                    "license": "Pixabay Content License",
                    "source_url": "https://pixabay.com/photos/2/",
                    "original_url": "https://pixabay.com/get/fagaras.jpg",
                    "tags": ["fagaras", "mountains", "romania"],
                },
            ]

        trail1 = {
            "id": "t_fag1",
            "name": "Cabana Bâlea – Lacul Urlea",
            "location": "Munții Făgăraș",
            "lat": 45.60,
            "lon": 24.84,
            "route_points": [],
            "photos": [],
        }
        trail2 = {
            "id": "t_fag2",
            "name": "Valea Sâmbetei – Fereastra Mare",
            "location": "Munții Făgăraș",
            "lat": 45.61,
            "lon": 24.79,
            "route_points": [],
            "photos": [],
        }
        enrich.process_trail(
            trail1,
            opts=opts,
            curated={},
            token=None,
            upload=lambda *a, **k: None,
            counters={"matched": 0},
            enabled_sources=enabled,
            stock_review_groups=stock_groups,
            stats=stats,
            used_photo_keys=used_keys,
            commons_search_fn=lambda *a, **k: [],
            stock_search_fn=pixabay_search,
        )
        t1_ids = [
            c["id"]
            for c in next(v for v in stock_groups.values() if v["trail_id"] == "t_fag1")["candidates"]
        ]
        # px-generic lacks massif/landmark tags so it is skipped; px-fagaras passes once
        self.assertEqual(t1_ids, ["px-fagaras"])

        enrich.process_trail(
            trail2,
            opts=opts,
            curated={},
            token=None,
            upload=lambda *a, **k: None,
            counters={"matched": 0},
            enabled_sources=enabled,
            stock_review_groups=stock_groups,
            stats=stats,
            used_photo_keys=used_keys,
            commons_search_fn=lambda *a, **k: [],
            stock_search_fn=pixabay_search,
        )
        # Illustrative px-fagaras must not repeat on every Făgăraș trail in the same wave
        self.assertEqual(
            next(v for v in stock_groups.values() if v["trail_id"] == "t_fag2")["candidates"],
            [],
        )

    def test_load_used_photo_keys_from_curated_prevents_cross_wave_reuse(self) -> None:
        with tempfile.TemporaryDirectory() as tmpdir:
            curated_path = Path(tmpdir) / "curated_approved.json"
            curated_path.write_text(
                json.dumps(
                    [
                        {
                            "trail_id": "wj9n4tg4u10iy1j",
                            "title": "File:Lake Bucura 03.jpg",
                            "url": "https://commons.wikimedia.org/wiki/File:Lake_Bucura_03.jpg",
                        }
                    ]
                ),
                encoding="utf-8",
            )
            used_keys = enrich.load_used_photo_keys(curated_path)
            self.assertIn("File:Lake Bucura 03.jpg", used_keys)
            self.assertIn("File:Lake_Bucura_03.jpg", used_keys)

            opts = enrich.parse_args(["--dry-run", "--used-photos-from", str(curated_path)])
            self.assertEqual(opts.used_photos_from, str(curated_path))
            printed: list[str] = []
            trail = {
                "id": "e2n4l2gjuz7kga3",
                "name": "Lacul Zănoaga – Lacul Bucura",
                "location": "Munții Retezat",
                "lat": 45.36,
                "lon": 22.87,
                "route_points": [(45.36, 22.87)],
                "photos": [],
            }
            with patch("builtins.print", side_effect=lambda msg: printed.append(str(msg))):
                enrich.process_trail(
                    trail,
                    opts=opts,
                    curated={},
                    token=None,
                    upload=lambda *a, **k: None,
                    counters={"matched": 0},
                    peaks=PeakIndex([]),
                    used_photo_keys=used_keys,
                    commons_search_fn=lambda *a, **k: [
                        {
                            "source": "commons",
                            "title": "File:Lake_Bucura_03.jpg",
                            "lat": 45.3601,
                            "lon": 22.8701,
                            "license": "CC BY-SA 4.0",
                            "captured_at": "2023-07-30",
                            "description_url": "https://commons.wikimedia.org/wiki/File:Lake_Bucura_03.jpg",
                            "download_url": "https://upload.wikimedia.org/bucura03.jpg",
                        },
                        {
                            "source": "commons",
                            "title": "File:Lake_Bucura_05.jpg",
                            "lat": 45.3602,
                            "lon": 22.8702,
                            "license": "CC BY-SA 4.0",
                            "captured_at": "2023-07-30",
                            "description_url": "https://commons.wikimedia.org/wiki/File:Lake_Bucura_05.jpg",
                            "download_url": "https://upload.wikimedia.org/bucura05.jpg",
                        },
                    ],
                )
            self.assertTrue(any("Lake_Bucura_05.jpg" in ln for ln in printed), printed)
            self.assertFalse(any("Lake_Bucura_03.jpg" in ln for ln in printed), printed)


if __name__ == "__main__":
    unittest.main()
