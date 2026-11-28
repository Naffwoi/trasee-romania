from __future__ import annotations

import io
import json
import sys
import unittest
import urllib.error
from datetime import datetime, timezone
from pathlib import Path

SCRIPTS_DIR = Path(__file__).resolve().parent
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

FIXTURES_DIR = SCRIPTS_DIR / "fixtures" / "photo_sources"

from photo_sources import (  # noqa: E402
    FLICKR_NOTICE,
    IllustrativePool,
    MAPILLARY_API,
    MAPILLARY_NOTICE,
    MapillaryClient,
    MapillaryRateLimitError,
    OPENVERSE_NOTICE,
    SourceRateLimiter,
    allowed_flickr_license_ids,
    check_magnific_allowed,
    check_source_key,
    classify_stock_candidate,
    flickr_search_params,
    mapillary_bbox,
    mapillary_params,
    openverse_params,
    parse_flickr,
    parse_flickr_licenses,
    parse_mapillary,
    parse_openverse,
    parse_pexels,
    parse_pixabay,
    parse_unsplash,
    pick_best_mapillary_image,
    stock_queries,
)


def _load_fixture(name: str) -> dict:
    return json.loads((FIXTURES_DIR / name).read_text(encoding="utf-8"))


class RateLimiterAndKeysTest(unittest.TestCase):
    def test_source_rate_limiter_enforces_delay_without_real_sleep(self) -> None:
        now = [100.0]
        sleeps: list[float] = []

        def fake_clock() -> float:
            return now[0]

        def fake_sleep(dt: float) -> None:
            sleeps.append(dt)
            now[0] += dt

        limiter = SourceRateLimiter({"openverse": 1.0, "flickr": 0.5}, clock=fake_clock, sleeper=fake_sleep)
        limiter.wait("openverse")
        now[0] += 0.25
        limiter.wait("openverse")
        limiter.wait("pexels")  # unconfigured -> 0s

        self.assertEqual(len(sleeps), 1)
        self.assertAlmostEqual(sleeps[0], 0.75, places=6)

    def test_check_source_key_missing_prints_one_line_and_never_leaks_secret(self) -> None:
        buf = io.StringIO()
        missing = check_source_key("flickr", "FLICKR_API_KEY", secret_map={}, err_stream=buf)
        self.assertIsNone(missing)
        lines = [ln for ln in buf.getvalue().splitlines() if ln.strip()]
        self.assertEqual(len(lines), 1)
        self.assertIn("flickr", lines[0].lower())
        self.assertIn("FLICKR_API_KEY", lines[0])

        buf_ok = io.StringIO()
        fake_val = "TEST_ONLY_NONSECRET_PLACEHOLDER_123"
        present = check_source_key(
            "flickr",
            "FLICKR_API_KEY",
            secret_map={"FLICKR_API_KEY": fake_val},
            err_stream=buf_ok,
        )
        self.assertEqual(present, fake_val)
        self.assertEqual(buf_ok.getvalue(), "")

    def test_check_magnific_allowed_gate(self) -> None:
        with self.assertRaises(RuntimeError):
            check_magnific_allowed(False)
        self.assertIsNone(check_magnific_allowed(True))


class OpenverseAdapterTest(unittest.TestCase):
    def test_openverse_params_and_notice(self) -> None:
        self.assertEqual(OPENVERSE_NOTICE, "Powered by Openverse; not endorsed by Openverse.")
        params = openverse_params("Lacul Bucura", page_size=10)
        self.assertEqual(params["q"], "Lacul Bucura")
        self.assertEqual(params["license_type"], "commercial,modification")
        self.assertEqual(params["page_size"], "10")

    def test_parse_openverse_filters_size_and_preserves_missing_coords(self) -> None:
        payload = _load_fixture("openverse_search.json")
        candidates = parse_openverse(payload)
        ids = [c["id"] for c in candidates]
        self.assertNotIn("ov-too-small", ids)
        self.assertNotIn("ov-too-heavy", ids)
        self.assertEqual(
            ids,
            [
                "ov-lacul-rosu-nocoord",
                "ov-lacul-bucura-nocoord",
                "ov-lacul-bucura-geo-large",
                "ov-pdm-valid",
            ],
        )

        by_id = {c["id"]: c for c in candidates}
        self.assertIsNone(by_id["ov-lacul-rosu-nocoord"]["lat"])
        self.assertIsNone(by_id["ov-lacul-rosu-nocoord"]["lon"])
        self.assertEqual(
            by_id["ov-lacul-bucura-nocoord"]["original_url"],
            "https://cdn.example.org/lacul-bucura-1800.jpg",
        )
        # >2000px uses thumbnail URL rather than oversized full URL
        self.assertEqual(
            by_id["ov-lacul-bucura-geo-large"]["original_url"],
            "https://api.openverse.org/v1/images/ov-lacul-bucura-geo-large/thumb/",
        )
        self.assertAlmostEqual(by_id["ov-lacul-bucura-geo-large"]["lat"], 45.3608)
        self.assertAlmostEqual(by_id["ov-lacul-bucura-geo-large"]["lon"], 22.8758)
        self.assertEqual(by_id["ov-pdm-valid"]["license"], "Public Domain")
        self.assertEqual(by_id["ov-pdm-valid"]["notice"], OPENVERSE_NOTICE)

    def test_lacul_bucura_vs_lacul_rosu_no_coords_bug_fixed_with_photo_match(self) -> None:
        import photo_match

        payload = _load_fixture("openverse_search.json")
        by_id = {c["id"]: c for c in parse_openverse(payload)}
        dest = {
            "name": "Lacul Bucura",
            "lat": 45.3605,
            "lon": 22.8755,
            "ele": 2040,
            "kind": "lake",
            "trail_id": "trail-bucura",
            "route_points": [(45.3605, 22.8755)],
        }

        rosu_res = photo_match.accept(by_id["ov-lacul-rosu-nocoord"], dest, trail_name="Lacul Bucura")
        self.assertEqual(rosu_res.decision, "reject")

        bucura_nocoord = photo_match.accept(by_id["ov-lacul-bucura-nocoord"], dest, trail_name="Lacul Bucura")
        self.assertEqual(bucura_nocoord.decision, "review")

        bucura_geo = photo_match.accept(by_id["ov-lacul-bucura-geo-large"], dest, trail_name="Lacul Bucura")
        self.assertEqual(bucura_geo.decision, "accept")


class StockAdaptersTest(unittest.TestCase):
    def test_stock_queries_for_omu_bucegi(self) -> None:
        self.assertEqual(
            stock_queries("Vârful Omu", "Bucegi"),
            [
                "Omu Bucegi",
                "Omu Romania",
                "Munții Bucegi",
                "Bucegi Romania mountains",
            ],
        )
        self.assertEqual(
            stock_queries({"name": "Vârful Omu", "kind": "peak"}, "Bucegi"),
            [
                "Omu Bucegi",
                "Omu Romania",
                "Munții Bucegi",
                "Bucegi Romania mountains",
            ],
        )

    def test_parse_unsplash_with_and_without_photo_detail(self) -> None:
        search_json = _load_fixture("unsplash_search.json")
        photo_json = _load_fixture("unsplash_photo.json")

        without_detail = parse_unsplash(search_json)
        self.assertEqual(len(without_detail), 4)
        self.assertIsNone(without_detail[0]["lat"])
        self.assertTrue(without_detail[0]["hotlink_required"])
        self.assertEqual(without_detail[0]["license"], "Unsplash License")
        self.assertEqual(
            without_detail[0]["image_url"],
            "https://images.unsplash.com/photo-omu-1?w=1080",
        )
        self.assertEqual(
            without_detail[0]["download_location"],
            "https://api.unsplash.com/photos/uns-omu-1/download",
        )
        self.assertEqual(without_detail[0]["author"], "Andrei Munteanu")
        self.assertEqual(without_detail[0]["author_url"], "https://unsplash.com/@andreim")

        with_detail = parse_unsplash(search_json, photo_json)
        self.assertAlmostEqual(with_detail[0]["lat"], 45.44585)
        self.assertAlmostEqual(with_detail[0]["lon"], 25.45640)

        with_map = parse_unsplash(search_json, {"uns-omu-1": photo_json})
        self.assertAlmostEqual(with_map[0]["lat"], 45.44585)

        pop_unsplash = parse_unsplash(
            {
                "results": [
                    {
                        "id": "u99",
                        "created_at": "2024-05-01T12:00:00Z",
                        "likes": 120,
                        "width": 3000,
                        "height": 2000,
                        "description": "Bucegi ridge",
                        "urls": {"regular": "https://images.unsplash.com/u99"},
                        "links": {"html": "https://unsplash.com/photos/u99"},
                        "user": {"name": "Alex", "links": {"html": "https://unsplash.com/@alex"}},
                    }
                ]
            }
        )
        self.assertEqual(pop_unsplash[0]["captured_year"], 2024)
        self.assertEqual(pop_unsplash[0]["likes"], 120)

    def test_parse_pexels(self) -> None:
        payload = _load_fixture("pexels_search.json")
        items = parse_pexels(payload)
        self.assertEqual(len(items), 3)
        self.assertFalse(items[0]["hotlink_required"])
        self.assertIsNone(items[0]["lat"])
        self.assertIsNone(items[0]["lon"])
        self.assertEqual(items[0]["license"], "Pexels License")
        self.assertIn("dpr=2", items[0]["original_url"])

    def test_parse_pixabay_drops_ai_tagged_items(self) -> None:
        payload = _load_fixture("pixabay_search.json")
        items = parse_pixabay(payload)
        ids = [c["id"] for c in items]
        self.assertEqual(ids, ["7701", "7702", "7705"])
        self.assertFalse(items[0]["hotlink_required"])
        self.assertIsNone(items[0]["lat"])
        self.assertIsNone(items[0]["lon"])
        self.assertEqual(items[0]["license"], "Pixabay Content License")
        self.assertEqual(items[0]["original_url"], "https://pixabay.com/get/7701_1280.jpg")

        pop_px = parse_pixabay(
            {
                "hits": [
                    {
                        "id": 8801,
                        "tags": "bucegi, mountains, romania",
                        "largeImageURL": "https://pixabay.com/get/8801.jpg",
                        "user": "ion",
                        "user_id": 42,
                        "likes": 95,
                        "downloads": 410,
                        "views": 12000,
                        "imageWidth": 4000,
                        "imageHeight": 2667,
                    }
                ]
            }
        )
        self.assertEqual(pop_px[0]["likes"], 95)
        self.assertEqual(pop_px[0]["downloads"], 410)
        self.assertEqual(pop_px[0]["views"], 12000)

    def test_classify_stock_candidate_place_illustrative_and_reject(self) -> None:
        dest = {
            "name": "Vârful Omu",
            "lat": 45.44572,
            "lon": 25.45628,
            "ele": 2505,
            "kind": "peak",
            "trail_id": "t-omu",
            "route_points": [(45.44572, 25.45628)],
        }
        uns_items = {
            c["id"]: c
            for c in parse_unsplash(_load_fixture("unsplash_search.json"), _load_fixture("unsplash_photo.json"))
        }
        self.assertEqual(classify_stock_candidate(uns_items["uns-omu-1"], dest, "Bucegi")[0], "place")
        self.assertEqual(classify_stock_candidate(uns_items["uns-bucegi-illus"], dest, "Bucegi")[0], "illustrative")
        self.assertEqual(classify_stock_candidate(uns_items["uns-dutch-om"], dest, "Bucegi")[0], "reject")
        self.assertEqual(classify_stock_candidate(uns_items["uns-swiss-alps"], dest, "Bucegi")[0], "reject")

        px_items = {c["id"]: c for c in parse_pexels(_load_fixture("pexels_search.json"))}
        self.assertEqual(classify_stock_candidate(px_items["9001"], dest, "Bucegi")[0], "place")
        self.assertEqual(classify_stock_candidate(px_items["9002"], dest, "Bucegi")[0], "illustrative")
        self.assertEqual(classify_stock_candidate(px_items["9003"], dest, "Bucegi")[0], "reject")

        pb_items = {c["id"]: c for c in parse_pixabay(_load_fixture("pixabay_search.json"))}
        self.assertEqual(classify_stock_candidate(pb_items["7701"], dest, "Bucegi")[0], "place")
        self.assertEqual(classify_stock_candidate(pb_items["7702"], dest, "Bucegi")[0], "illustrative")
        self.assertEqual(classify_stock_candidate(pb_items["7705"], dest, "Bucegi")[0], "reject")

        # Partial word "Om" without foreign country still rejected (no Omu + no massif/Romania)
        om_only = {"title": "Om yoga peak", "tags": ["om"], "lat": None, "lon": None}
        self.assertEqual(classify_stock_candidate(om_only, dest, "Bucegi")[0], "reject")
        # Even with Romania context, "Om" must NOT become "place" for "Vârful Omu"
        om_ro = {"title": "Om yoga retreat in Romania", "tags": ["om", "romania"], "lat": None, "lon": None}
        self.assertEqual(classify_stock_candidate(om_ro, dest, "Bucegi")[0], "illustrative")

    def test_illustrative_pool_caps_at_six_and_rotates(self) -> None:
        pool = IllustrativePool(max_per_massif=6)
        for i in range(8):
            pool.add("Bucegi", {"id": f"img-{i}", "source": "pexels", "original_url": f"https://ex/{i}.jpg"})
        # Duplicate should not take another slot
        pool.add("Bucegi", {"id": "img-0", "source": "pexels", "original_url": "https://ex/0.jpg"})

        seen = [pool.next_for("Bucegi")["id"] for _ in range(8)]
        self.assertEqual(seen, ["img-0", "img-1", "img-2", "img-3", "img-4", "img-5", "img-0", "img-1"])
        self.assertIsNone(pool.next_for("Făgăraș"))


class FlickrAdapterTest(unittest.TestCase):
    def test_flickr_search_params_and_notice(self) -> None:
        self.assertEqual(
            FLICKR_NOTICE,
            "This product uses the Flickr API but is not endorsed or certified by SmugMug, Inc.",
        )
        params = flickr_search_params(
            45.4457,
            25.4563,
            1.5,
            api_key="FAKE_KEY",
            accuracy=5,
            per_page=100,
            license_ids=["4", "5"],
        )
        self.assertEqual(params["method"], "flickr.photos.search")
        self.assertEqual(params["has_geo"], "1")
        self.assertGreaterEqual(int(params["accuracy"]), 12)
        self.assertTrue(params["min_taken_date"])
        self.assertEqual(
            params["extras"],
            "geo,license,owner_name,url_l,url_o,date_taken,date_upload,views,count_faves,tags",
        )
        self.assertEqual(params["sort"], "interestingness-desc")
        self.assertEqual(params["content_type"], "1")
        self.assertEqual(params["safe_search"], "1")
        self.assertLessEqual(int(params["per_page"]), 50)
        self.assertEqual(params["license"], "4,5")

        text_params = flickr_search_params(
            None,
            None,
            api_key="FAKE_KEY",
            text="Cheile Lazurilor",
            bbox="20.0,43.4,30.0,48.5",
        )
        self.assertEqual(text_params["text"], "Cheile Lazurilor")
        self.assertEqual(text_params["bbox"], "20.0,43.4,30.0,48.5")
        self.assertNotIn("lat", text_params)

    def test_flickr_runtime_license_mapping_and_parse(self) -> None:
        lic_payload = _load_fixture("flickr_licenses.json")
        lic_map = parse_flickr_licenses(lic_payload)
        allowed = allowed_flickr_license_ids(lic_map)
        self.assertEqual(set(allowed), {"4", "5", "9", "10"})

        # Verify zero hardcoded license IDs: arbitrary ID "77" with CC BY works
        custom_map = {
            "77": {"name": "Attribution License", "url": "https://creativecommons.org/licenses/by/4.0/"},
            "88": {"name": "Attribution-NonCommercial License", "url": "https://creativecommons.org/licenses/by-nc/4.0/"},
        }
        self.assertEqual(allowed_flickr_license_ids(custom_map), ["77"])

        search_payload = _load_fixture("flickr_search.json")
        photos = parse_flickr(search_payload, lic_map)
        self.assertEqual(len(photos), 3)
        by_id = {p["id"]: p for p in photos}
        self.assertAlmostEqual(by_id["530001"]["lat"], 45.4459)
        self.assertAlmostEqual(by_id["530001"]["lon"], 25.4565)
        self.assertEqual(by_id["530001"]["author"], "sorin_hiker")
        self.assertEqual(by_id["530001"]["original_url"], "https://live.staticflickr.com/65535/530001_b.jpg")
        # url_l missing -> url_o fallback
        self.assertEqual(by_id["530002"]["original_url"], "https://live.staticflickr.com/65535/530002_o.jpg")
        self.assertEqual(by_id["530001"]["notice"], FLICKR_NOTICE)
        self.assertIn("flickr.com/photos/998877@N01/530001", by_id["530001"]["source_url"])

        enriched_payload = {
            "photos": {
                "photo": [
                    {
                        "id": "539999",
                        "owner": "998877@N01",
                        "ownername": "elena_m",
                        "title": "Piatra Craiului Ridge",
                        "license": "4",
                        "latitude": "45.528",
                        "longitude": "25.217",
                        "url_l": "https://live.staticflickr.com/65535/539999_b.jpg",
                        "datetaken": "2023-08-14 09:30:00",
                        "dateupload": "1692000000",
                        "views": "1520",
                        "count_faves": "48",
                        "tags": "piatra craiului romania",
                    }
                ]
            }
        }
        parsed_enriched = parse_flickr(enriched_payload, lic_map)
        self.assertEqual(len(parsed_enriched), 1)
        self.assertEqual(parsed_enriched[0]["captured_year"], 2023)
        self.assertEqual(parsed_enriched[0]["views"], 1520)
        self.assertEqual(parsed_enriched[0]["count_faves"], 48)
        self.assertEqual(parsed_enriched[0]["likes"], 48)


class MapillaryAdapterTest(unittest.TestCase):
    def test_mapillary_constants_bbox_and_params(self) -> None:
        self.assertEqual(MAPILLARY_API, "https://graph.mapillary.com/images")
        self.assertEqual(MAPILLARY_NOTICE, "© Mapillary contributors (CC BY-SA 4.0)")
        self.assertEqual(
            mapillary_bbox(45.4457, 25.4563, 0.0005),
            "25.455800,45.445200,25.456800,45.446200",
        )
        params = mapillary_params(45.4457, 25.4563, radius_m=500.0)
        parts = [float(x) for x in params["bbox"].split(",")]
        self.assertEqual(len(parts), 4)
        min_lon, min_lat, max_lon, max_lat = parts
        self.assertLess(min_lon, max_lon)
        self.assertLess(min_lat, max_lat)
        # Clamped to <= 50m -> delta lat ~ 0.0009 total
        self.assertLess(max_lat - min_lat, 0.002)

    def test_parse_mapillary_prefers_computed_geometry_and_thumb_fallback(self) -> None:
        payload = _load_fixture("mapillary_images.json")
        items = parse_mapillary(payload)
        by_id = {c["image_id"]: c for c in items}
        self.assertAlmostEqual(by_id["mly_pano_best"]["lat"], 45.44580)
        self.assertAlmostEqual(by_id["mly_pano_best"]["lon"], 25.45640)
        self.assertEqual(by_id["mly_pano_best"]["creator_username"], "best_pano_user")
        self.assertEqual(by_id["mly_pano_best"]["license"], "CC BY-SA 4.0")
        self.assertEqual(
            by_id["mly_pano_best"]["source_url"],
            "https://www.mapillary.com/app/?pKey=mly_pano_best",
        )
        self.assertEqual(
            by_id["mly_pano_best"]["original_url"],
            "https://scontent.mapillary.test/mly_best_2048.jpg",
        )
        self.assertEqual(
            by_id["mly_pano_lowq"]["original_url"],
            "https://scontent.mapillary.test/mly_lowq_1024.jpg",
        )

    def test_mapillary_client_auth_retry_and_429(self) -> None:
        payload = _load_fixture("mapillary_images.json")
        calls: list[tuple[str, dict[str, str]]] = []
        sleeps: list[float] = []

        def flaky_get(url: str, headers: dict[str, str]) -> dict:
            calls.append((url, headers))
            if len(calls) < 3:
                raise urllib.error.HTTPError(url, 503, "Service Unavailable", {}, None)
            return payload

        client = MapillaryClient(
            "TEST_TOKEN",
            http_get=flaky_get,
            sleeper=sleeps.append,
            backoff_base=0.1,
        )
        items = client.fetch_nearby(45.4457, 25.4563, half_deg=0.0005)
        self.assertEqual(len(calls), 3)
        self.assertEqual(len(sleeps), 2)
        self.assertEqual(calls[0][1]["Authorization"], "OAuth TEST_TOKEN")
        self.assertEqual(len(items), 5)

        rl_calls = 0

        def rate_limited_get(url: str, headers: dict[str, str]) -> dict:
            nonlocal rl_calls
            rl_calls += 1
            raise urllib.error.HTTPError(url, 429, "Too Many Requests", {}, None)

        rl_client = MapillaryClient("TEST_TOKEN", http_get=rate_limited_get, sleeper=sleeps.append)
        with self.assertRaises(MapillaryRateLimitError):
            rl_client.fetch_nearby(45.4457, 25.4563)
        self.assertEqual(rl_calls, 1)

    def test_stock_rejects_roads_tunnels_waterlilies_and_foreign_homonyms_while_keeping_churches(self) -> None:
        dest = {"name": "Șimon", "kind": "end", "lat": 45.49, "lon": 25.37, "route_points": []}
        # Foreign / BS stock candidates MUST be rejected
        for cand, label in (
            (
                {"source": "pixabay", "title": "road, mountain, trees, forest, sky, traffic, romania", "tags": ["road", "mountain", "traffic", "romania"]},
                "highway road",
            ),
            (
                {"source": "pixabay", "title": "tunnel, road, fog, drive, transport, romania", "tags": ["tunnel", "road", "drive", "romania"]},
                "avalanche tunnel",
            ),
            (
                {"source": "pixabay", "title": "water lily, rain, flower, romania", "tags": ["water lily", "flower", "romania"]},
                "water lily macro",
            ),
            (
                {"source": "pixabay", "title": "penguin, simon town, south africa", "tags": ["penguin", "simon", "south africa"]},
                "south africa simon",
            ),
            (
                {"source": "pixabay", "title": "budapest, church, hungary", "tags": ["budapest", "church", "hungary"]},
                "budapest church",
            ),
            (
                {"source": "pixabay", "title": "town, night, city, stores, urban, romania", "tags": ["town", "night", "city", "stores", "romania"]},
                "night city stores",
            ),
        ):
            cls, _ = classify_stock_candidate(cand, dest, "Bucegi", "Bran - Șimon")
            self.assertEqual(cls, "reject", msg=f"expected reject for {label}")

        # Churches in Romania & real mountain landscapes MUST stay allowed
        church_cls, _ = classify_stock_candidate(
            {"source": "unsplash", "title": "Viscri fortified saxon Church in Transylvania, Romania", "tags": ["viscri", "church", "romania"]},
            {"name": "Biserica Fortificată Viscri", "kind": "end", "lat": 46.05, "lon": 25.09, "route_points": []},
            "Viscri",
            "Biserica Fortificată Viscri",
        )
        self.assertEqual(church_cls, "place")

        mtn_cls, _ = classify_stock_candidate(
            {"source": "pixabay", "title": "transilvania, romania, alpine, mountains", "tags": ["transilvania", "romania", "alpine", "mountains"]},
            dest,
            "Bucegi",
        )
        self.assertEqual(mtn_cls, "illustrative")

    def test_stock_rejects_ambiguous_short_place_tokens_without_landmark_type(self) -> None:
        # "Buda" in generic title without peak/cabin/massif context must not become a `place` match
        cls, _ = classify_stock_candidate(
            {"source": "pixabay", "title": "Buda old building, Romania", "tags": ["buda", "romania"]},
            {"name": "Vârful Buda", "kind": "peak", "lat": 45.58, "lon": 24.64, "route_points": []},
            "Făgăraș",
            "Valea Buda - Vârful Buda",
        )
        self.assertNotEqual(cls, "place")

    def test_stock_rejects_cross_massif_and_transfagarasan_road_reuse(self) -> None:
        fagarasi_cand = {
            "source": "pixabay",
            "title": "transilvania, romania, alpine, mountains, fagarasi",
            "tags": ["transilvania", "romania", "alpine", "mountains", "fagarasi"],
        }
        transfagarasan_road = {
            "source": "pixabay",
            "title": "transfagarasan, road, mountain, romania",
            "tags": ["transfagarasan", "road", "mountain", "romania"],
        }
        bukovina_cand = {
            "source": "pixabay",
            "title": "campulung, bukovina, romania, hill",
            "tags": ["campulung", "bukovina", "romania", "hill"],
        }
        cindrel_dest = {"name": "Vârful Cindrel", "kind": "peak", "lat": 45.58, "lon": 23.79, "route_points": []}
        self.assertEqual(classify_stock_candidate(fagarasi_cand, cindrel_dest, "Munții Cindrel")[0], "reject")
        self.assertEqual(classify_stock_candidate(transfagarasan_road, cindrel_dest, "Munții Cindrel")[0], "reject")
        self.assertEqual(classify_stock_candidate(bukovina_cand, cindrel_dest, "Munții Cindrel")[0], "reject")

        # Făgăraș valley photo IS valid as illustrative on a Făgăraș trail, while highway road stays rejected
        urlea_dest = {"name": "Lacul Urlea", "kind": "lake", "lat": 45.59, "lon": 24.84, "route_points": []}
        self.assertEqual(classify_stock_candidate(fagarasi_cand, urlea_dest, "Munții Făgăraș")[0], "illustrative")
        self.assertEqual(classify_stock_candidate(transfagarasan_road, urlea_dest, "Munții Făgăraș")[0], "reject")

    def test_stock_rejects_pietrele_doamnei_and_saxon_villages_on_unrelated_massifs(self) -> None:
        pietrele_doamnei = {
            "source": "pixabay",
            "title": "pietrele doamnei, rarau, mountains, romania",
            "tags": ["pietrele doamnei", "rarau", "mountains", "romania"],
        }
        cabana_pietrele = {"name": "Cabana Pietrele", "kind": "hut", "lat": 45.40, "lon": 22.87, "route_points": []}
        self.assertEqual(classify_stock_candidate(pietrele_doamnei, cabana_pietrele, "Munții Retezat")[0], "reject")
        self.assertEqual(
            classify_stock_candidate(pietrele_doamnei, cabana_pietrele, "")[0],
            "reject",
        )
        # Unsplash Viscri / Blaj / Richis must be rejected on Retezat / Hășmaș
        for village_title in ("Viscri village, Transylvania, Romania", "Richiș church, Romania", "Blaj town sign, Romania"):
            self.assertEqual(
                classify_stock_candidate(
                    {"source": "unsplash", "title": village_title, "tags": []},
                    cabana_pietrele,
                    "Munții Retezat",
                )[0],
                "reject",
                msg=village_title,
            )


if __name__ == "__main__":
    unittest.main()
