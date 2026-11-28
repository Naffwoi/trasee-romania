"""Strict TDD unit tests for scripts/photo_match.py (P-1 & P-2)."""

from __future__ import annotations

import json
from pathlib import Path
import sys
import unittest
from unittest import mock

SCRIPTS_DIR = Path(__file__).resolve().parent
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

import enrich_trail_photos_commons  # noqa: E402
from _geo_io import haversine_m  # noqa: E402
from photo_match import (  # noqa: E402
    AI_MARKERS,
    DISTANCE_THRESHOLDS_M,
    GENERIC_PLACE_STOPWORDS,
    RO_LAT_MAX,
    RO_LAT_MIN,
    RO_LON_MAX,
    RO_LON_MIN,
    MatchDecision,
    PeakIndex,
    accept,
    decode_polyline,
    decode_trail_polyline,
    destination_for,
    destination_key,
    distance_to_route_m,
    distinctive_place_phrase,
    distinctive_tokens,
    extract_captured_at,
    extract_captured_year,
    extract_trail_objectives,
    has_distinctive_name_match,
    has_excluded_title_token,
    is_ai_candidate,
    is_allowed_license,
    is_excluded_subject,
    is_panoramio_candidate,
    landmark_search_queries,
    load_peaks,
    primary_objective_for,
    score_candidate_for_objective,
)

FIXTURES_DIR = SCRIPTS_DIR / "fixtures" / "photo_match"


def _load_fixture(name: str) -> dict:
    return json.loads((FIXTURES_DIR / name).read_text(encoding="utf-8"))


def _offset_lat(lat: float, meters_north: float) -> float:
    return lat + meters_north / 111320.0


class PhotoMatchContractTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.peaks_data = _load_fixture("peaks_sample.json")
        cls.peaks = PeakIndex(cls.peaks_data)
        cls.tc = _load_fixture("trails_and_candidates.json")

    def test_constants_match_contract(self) -> None:
        self.assertEqual((RO_LAT_MIN, RO_LAT_MAX, RO_LON_MIN, RO_LON_MAX), (43.4, 48.5, 20.0, 30.0))
        for word in (
            "varf", "varful", "vf", "valea", "vale", "lacul", "lac",
            "cascada", "cheile", "chei", "cabana", "cab", "refugiu",
            "refugiul", "muntii", "muntele", "saua", "sa", "traseu",
            "traseul", "poteca", "drum", "drumul", "pasul", "pas",
            "curmatura", "culmea", "creasta", "munte", "romania",
        ):
            self.assertIn(word, GENERIC_PLACE_STOPWORDS)
        self.assertEqual(
            DISTANCE_THRESHOLDS_M,
            {
                "peak": 1500.0,
                "saddle": 1500.0,
                "lake": 1500.0,
                "waterfall": 1500.0,
                "valley": 1000.0,
                "gorge": 1000.0,
                "cabin": 300.0,
                "shelter": 300.0,
                "start": 300.0,
                "end": 1500.0,
            },
        )
        for marker in ("pd-algorithm", "ai-generated", "ai generated", "midjourney", "stable diffusion", "dall-e", "dalle"):
            self.assertIn(marker, AI_MARKERS)

    def test_decode_polyline_and_precision_fallback(self) -> None:
        pts5 = decode_polyline(self.tc["trails"]["omu_caraiman"]["polyline"], precision=5)
        self.assertEqual(len(pts5), 3)
        self.assertAlmostEqual(pts5[0][0], 45.40669, places=4)
        self.assertAlmostEqual(pts5[0][1], 25.47169, places=4)
        self.assertAlmostEqual(pts5[-1][0], 45.44572, places=4)
        self.assertAlmostEqual(pts5[-1][1], 25.45628, places=4)

        # Precision 6 polyline decodes outside Romania at precision 5, so fallback uses precision 6.
        p6_encoded = self.tc["trails"]["precision6_omu"]["polyline"]
        wrong_p5 = decode_polyline(p6_encoded, precision=5)
        self.assertGreater(wrong_p5[0][0], 100.0)
        pts6 = decode_trail_polyline(p6_encoded)
        self.assertEqual(len(pts6), 2)
        self.assertAlmostEqual(pts6[1][0], 45.44572, places=5)
        self.assertAlmostEqual(pts6[1][1], 25.45628, places=5)
        self.assertEqual(decode_trail_polyline(""), [])

    def test_peak_index_supports_columnar_and_list_formats(self) -> None:
        list_peaks = PeakIndex(
            [
                {"name": "Vârful Test", "lat": 45.5, "lon": 25.5, "ele": 2100, "kind": "peak"},
                {"name": "Șaua Test", "lat": 45.52, "lon": 25.52, "ele": 1900, "kind": "saddle"},
            ]
        )
        self.assertEqual(len(list_peaks), 2)
        self.assertEqual(len(self.peaks), 5)

    def test_destination_for_omu_vs_caraiman_highest_peak_wins(self) -> None:
        dest = destination_for(self.tc["trails"]["omu_caraiman"], self.peaks)
        self.assertEqual(dest["name"], "Vârful Omu")
        self.assertEqual(dest["ele"], 2505)
        self.assertEqual(dest["kind"], "peak")
        self.assertEqual(dest["trail_id"], "trail_omu_caraiman")
        self.assertAlmostEqual(dest["lat"], 45.44572, places=5)
        self.assertAlmostEqual(dest["lon"], 25.45628, places=5)
        self.assertEqual(len(dest["route_points"]), 3)
        self.assertEqual(destination_key(dest), "peak:Vârful Omu:2505")

        # Higher peak at ~100m beats lower peak at 0m; peak at >120m (140m) is ignored.
        radius_peaks = [
            {"name": "Lower Peak", "lat": 45.50000, "lon": 25.50000, "ele": 1800, "kind": "peak"},
            {"name": "Higher Within 120m", "lat": _offset_lat(45.50000, 100.0), "lon": 25.50000, "ele": 2000, "kind": "peak"},
            {"name": "Too Far Peak", "lat": _offset_lat(45.50000, 140.0), "lon": 25.50000, "ele": 2500, "kind": "peak"},
        ]
        dest_radius = destination_for(
            {"id": "t_rad", "name": "Radius Check", "lat": 45.5, "lon": 25.5, "route_points": [(45.5, 25.5)]},
            radius_peaks,
        )
        self.assertEqual(dest_radius["name"], "Higher Within 120m")
        self.assertEqual(dest_radius["ele"], 2000)

    def test_destination_for_saddle_pass_and_saddle_normalized(self) -> None:
        # kind == "pass" in catalog -> normalized to "saddle"
        dest_pass = destination_for(self.tc["trails"]["saua_caprei_pass"], self.peaks)
        self.assertEqual(dest_pass["name"], "Șaua Caprei")
        self.assertEqual(dest_pass["kind"], "saddle")
        self.assertEqual(dest_pass["ele"], 2315)
        self.assertEqual(destination_key(dest_pass), "peak:Șaua Caprei:2315")

        # kind == "saddle" in list format -> normalized to "saddle"
        saddle_trail = {
            "id": "t_saddle",
            "name": "Trail to Strunga",
            "lat": 45.709,
            "lon": 24.709,
            "route_points": [(45.709, 24.709), (45.71000, 24.71000)],
        }
        dest_saddle = destination_for(saddle_trail, self.peaks)
        self.assertEqual(dest_saddle["name"], "Șaua Strunga")
        self.assertEqual(dest_saddle["kind"], "saddle")
        self.assertEqual(destination_key(dest_saddle), "peak:Șaua Strunga:1950")

        # Peak always beats saddle even if saddle has higher elevation.
        both_peaks = [
            {"name": "Șaua Înaltă", "lat": 45.8, "lon": 24.8, "ele": 2200, "kind": "pass"},
            {"name": "Vârful Mic", "lat": 45.8, "lon": 24.8, "ele": 1800, "kind": "peak"},
        ]
        dest_peak_wins = destination_for(
            {"id": "t_both", "name": "Both", "lat": 45.8, "lon": 24.8, "route_points": [(45.8, 24.8)]},
            both_peaks,
        )
        self.assertEqual(dest_peak_wins["kind"], "peak")
        self.assertEqual(dest_peak_wins["name"], "Vârful Mic")

    def test_destination_for_non_peak_end_loop_farthest_and_empty_polyline(self) -> None:
        # Linear trail far from peaks -> pts[-1], kind="end"
        dest_end = destination_for(self.tc["trails"]["linear_end_trail"], self.peaks)
        self.assertEqual(dest_end["kind"], "end")
        self.assertAlmostEqual(dest_end["lat"], 46.12, places=4)
        self.assertAlmostEqual(dest_end["lon"], 25.12, places=4)
        self.assertEqual(destination_key(dest_end), "trail:trail_linear_1")

        # Loop trail -> farthest point from pts[0], kind="end"
        dest_loop = destination_for(self.tc["trails"]["loop_trail"], self.peaks)
        self.assertEqual(dest_loop["kind"], "end")
        self.assertAlmostEqual(dest_loop["lat"], 46.02, places=4)
        self.assertAlmostEqual(dest_loop["lon"], 25.02, places=4)
        self.assertEqual(destination_key(dest_loop), "trail:trail_loop_1")

        # Empty polyline -> trail start coords, kind="start"
        dest_empty = destination_for(self.tc["trails"]["empty_polyline_trail"], self.peaks)
        self.assertEqual(dest_empty["kind"], "start")
        self.assertAlmostEqual(dest_empty["lat"], 45.5, places=5)
        self.assertAlmostEqual(dest_empty["lon"], 25.5, places=5)
        self.assertEqual(dest_empty["route_points"], [])
        self.assertEqual(destination_key(dest_empty), "trail:trail_empty_1")

    def test_real_romania_peaks_v1_smoke(self) -> None:
        real_peaks = load_peaks()
        self.assertGreater(len(real_peaks), 4000)
        dest_omu = destination_for(self.tc["trails"]["omu_caraiman"], real_peaks)
        self.assertEqual(dest_omu["name"], "Vârful Omu")
        self.assertEqual(dest_omu["ele"], 2505)
        self.assertEqual(dest_omu["kind"], "peak")

        dest_capra = destination_for(self.tc["trails"]["saua_caprei_pass"], real_peaks)
        self.assertEqual(dest_capra["name"], "Șaua Caprei")
        self.assertEqual(dest_capra["kind"], "saddle")

    def test_distinctive_tokens_phrase_and_name_matching(self) -> None:
        self.assertEqual(distinctive_tokens("Vârful Omu"), {"omu"})
        self.assertEqual(distinctive_place_phrase("Vârful Omu"), "Omu")
        self.assertEqual(distinctive_place_phrase("Vf. Ciucaș"), "Ciucaș")
        self.assertEqual(distinctive_place_phrase("Lacul Bucura"), "Bucura")

        self.assertTrue(has_distinctive_name_match("Sunrise at Varful Omu", "Vârful Omu"))
        self.assertTrue(has_distinctive_name_match("Cheile Bicazului panorama", "", "Cheile Bicazului"))
        self.assertFalse(has_distinctive_name_match("Valea Albă", "Valea Cerbului"))
        self.assertFalse(has_distinctive_name_match("Om în pădure", "Vârful Omu"))
        self.assertFalse(has_distinctive_name_match("Lacul Roșu", "Lacul Bucura"))

    def test_distance_to_route_m(self) -> None:
        # Route running due east along lat=45.5 from lon=25.0 to lon=25.1
        route = [(45.5, 25.0), (45.5, 25.1)]
        # Point 500m north of the midpoint (lon=25.05) -> ~500m to route, even though >3.9km from endpoints
        mid_north_lat = _offset_lat(45.5, 500.0)
        d = distance_to_route_m(mid_north_lat, 25.05, route)
        self.assertAlmostEqual(d, 500.0, delta=5.0)

        # Single-point fallback to haversine
        d_single = distance_to_route_m(mid_north_lat, 25.0, [(45.5, 25.0)])
        self.assertAlmostEqual(d_single, haversine_m(mid_north_lat, 25.0, 45.5, 25.0), delta=1e-6)

    def test_distance_thresholds_and_review_band_for_all_kinds(self) -> None:
        base_lat, base_lon = 45.5, 25.5
        for kind, thresh in DISTANCE_THRESHOLDS_M.items():
            dest = {
                "name": f"Test {kind}",
                "lat": base_lat,
                "lon": base_lon,
                "ele": None,
                "kind": kind,
                "trail_id": f"t_{kind}",
                "route_points": [(base_lat, base_lon), (base_lat, base_lon + 0.001)]
                if kind in ("valley", "gorge")
                else [],
            }
            # Inside threshold -> accept
            d_in = accept(
                {"title": "File:Valid.jpg", "lat": _offset_lat(base_lat, thresh * 0.8), "lon": base_lon, "license": "CC0"},
                dest,
            )
            self.assertEqual(d_in.decision, "accept", msg=f"kind={kind}")
            self.assertEqual(d_in.reason, "within_distance", msg=f"kind={kind}")
            self.assertIsNotNone(d_in.dist_m)

            # Between 1x and 2x threshold -> review
            d_mid = accept(
                {"title": "File:Near.jpg", "lat": _offset_lat(base_lat, thresh * 1.5), "lon": base_lon, "license": "CC0"},
                dest,
            )
            self.assertEqual(d_mid.decision, "review", msg=f"kind={kind}")
            self.assertEqual(d_mid.reason, "near_distance", msg=f"kind={kind}")

            # Beyond 2x threshold -> reject
            d_far = accept(
                {"title": "File:Far.jpg", "lat": _offset_lat(base_lat, thresh * 2.3), "lon": base_lon, "license": "CC0"},
                dest,
            )
            self.assertEqual(d_far.decision, "reject", msg=f"kind={kind}")
            self.assertEqual(d_far.reason, "too_far", msg=f"kind={kind}")

    def test_valley_and_gorge_use_route_line_distance(self) -> None:
        # Route spans ~8 km east-west; destination point is at east end, photo is 400m north of west/mid route
        route = [(45.5, 25.0), (45.5, 25.1)]
        for kind in ("valley", "gorge"):
            dest = {
                "name": "Valea Testului",
                "lat": 45.5,
                "lon": 25.1,
                "ele": None,
                "kind": kind,
                "trail_id": "t_valley",
                "route_points": route,
            }
            cand = {
                "title": "File:Valley_view.jpg",
                "lat": _offset_lat(45.5, 400.0),
                "lon": 25.02,
                "license": "CC BY 4.0",
            }
            res = accept(cand, dest)
            self.assertEqual(res.decision, "accept", msg=f"kind={kind}")
            self.assertLess(res.dist_m, 450.0)

    def test_no_coords_distinctive_vs_generic_only(self) -> None:
        omu_dest = destination_for(self.tc["trails"]["omu_caraiman"], self.peaks)

        # Distinctive match with no coords -> review (NEVER accept)
        res_omu = accept(self.tc["candidates"]["no_coords_omu"], omu_dest)
        self.assertEqual(res_omu, MatchDecision("review", "no_coords_name_match", None))

        # Partial word match ("Om" vs "Omu") -> reject
        res_om = accept(self.tc["candidates"]["no_coords_partial_om"], omu_dest)
        self.assertEqual(res_om, MatchDecision("reject", "no_coords", None))

        # Generic-only overlap ("Valea Albă" vs "Valea Cerbului") -> reject
        valea_cerbului_dest = {
            "name": "Valea Cerbului",
            "lat": 45.43,
            "lon": 25.50,
            "ele": None,
            "kind": "valley",
            "trail_id": "t_vc",
            "route_points": [],
        }
        res_valea = accept(self.tc["candidates"]["no_coords_valea_alba"], valea_cerbului_dest)
        self.assertEqual(res_valea, MatchDecision("reject", "no_coords", None))

        # Generic-only overlap ("Lacul Bucura" vs "Lacul Roșu") -> reject
        lacul_bucura_dest = {
            "name": "Lacul Bucura",
            "lat": 45.36,
            "lon": 22.87,
            "ele": None,
            "kind": "lake",
            "trail_id": "t_lb",
            "route_points": [],
        }
        res_lac = accept(self.tc["candidates"]["no_coords_lacul_rosu"], lacul_bucura_dest)
        self.assertEqual(res_lac, MatchDecision("reject", "no_coords", None))

    def test_license_allowlist_and_rejects(self) -> None:
        for lic in (
            "CC0",
            "CC0 1.0",
            "PDM",
            "Public Domain",
            "CC BY 2.0",
            "CC BY 4.0",
            "CC BY-SA 3.0",
            "CC-BY-SA-4.0",
            "Attribution License",
            "Attribution-ShareAlike License",
        ):
            self.assertTrue(is_allowed_license(lic), msg=f"expected allowed: {lic!r}")

        for lic in (
            "CC BY-NC 4.0",
            "CC BY-ND 4.0",
            "CC BY-NC-SA 4.0",
            "Attribution-NonCommercial License",
            "Attribution-NoDerivs License",
            "All Rights Reserved",
            "Fair Use",
            "Copyrighted",
            "PD-algorithm",
            "unknown",
            "",
            None,
        ):
            self.assertFalse(is_allowed_license(lic), msg=f"expected rejected: {lic!r}")

    def test_ai_markers_and_excluded_title_tokens_reuse(self) -> None:
        omu_dest = destination_for(self.tc["trails"]["omu_caraiman"], self.peaks)

        self.assertTrue(is_ai_candidate(self.tc["candidates"]["ai_midjourney"]))
        self.assertTrue(is_ai_candidate(self.tc["candidates"]["ai_pd_algorithm"]))
        self.assertTrue(is_ai_candidate({"title": "Omu", "tags": ["mountain", "stable diffusion"]}))
        self.assertTrue(is_ai_candidate({"title": "Omu", "ai_generated": True}))
        self.assertFalse(is_ai_candidate(self.tc["candidates"]["valid_omu_photo"]))

        self.assertEqual(
            accept(self.tc["candidates"]["ai_midjourney"], omu_dest),
            MatchDecision("reject", "ai_generated", None),
        )
        self.assertEqual(
            accept(self.tc["candidates"]["ai_pd_algorithm"], omu_dest),
            MatchDecision("reject", "ai_generated", None),
        )
        self.assertEqual(
            accept(self.tc["candidates"]["excluded_svg_map"], omu_dest),
            MatchDecision("reject", "excluded_title", None),
        )
        self.assertEqual(
            accept(self.tc["candidates"]["excluded_harta"], omu_dest),
            MatchDecision("reject", "excluded_title", None),
        )
        self.assertEqual(
            accept(self.tc["candidates"]["disallowed_nc"], omu_dest),
            MatchDecision("reject", "disallowed_license", None),
        )
        self.assertEqual(
            accept(self.tc["candidates"]["outside_romania_swiss"], omu_dest),
            MatchDecision("reject", "outside_romania", None),
        )
        self.assertEqual(
            accept(self.tc["candidates"]["valid_omu_photo"], omu_dest).decision,
            "accept",
        )

        # Verify has_excluded_title_token reuses enrich_trail_photos_commons.EXCLUDED_TITLE_TOKENS.
        with mock.patch.object(
            enrich_trail_photos_commons,
            "EXCLUDED_TITLE_TOKENS",
            ("custom_excluded_marker",),
        ):
            self.assertTrue(has_excluded_title_token("File:custom_excluded_marker.jpg"))
            self.assertFalse(has_excluded_title_token("File:Romania_harta.jpg"))

    def test_extract_trail_objectives_and_priority(self) -> None:
        objs = extract_trail_objectives(
            {"name": "Chiscău - Circuitul Peșterii Urșilor - Cascada Moara Dracului (blue dot)"}
        )
        names = [o["name"] for o in objs]
        self.assertTrue(any("Peșterii Urșilor" in n for n in names), names)
        self.assertTrue(any("Cascada Moara Dracului" in n for n in names), names)
        kinds = {o["kind"] for o in objs}
        self.assertIn("cave", kinds)
        self.assertIn("waterfall", kinds)

        church_objs = extract_trail_objectives(
            {"name": "Căpâlna - Cetatea Căpâlna - Mănăstirea Râmeț"}
        )
        self.assertEqual([o["kind"] for o in church_objs], ["landmark", "landmark"])
        prim = primary_objective_for(
            {"name": "sat Borșa - Cascada Cailor - Șaua Știol"},
            {"name": "Șaua Știol", "kind": "saddle", "ele": 1610},
        )
        self.assertIsNotNone(prim)
        assert prim is not None
        self.assertEqual(prim["kind"], "waterfall")

    def test_is_excluded_subject_keeps_churches_and_rejects_bs(self) -> None:
        # Churches, monasteries, fortresses, castles MUST stay allowed
        for title, cat in (
            ("File:Biserica_Ortodoxa_Cacica_-_panoramio.jpg", "Churches in Romania"),
            ("File:Szent_Kereszt_kapolna_(2)_Bekecs-hegy.jpg", "Chapels in Mureș County"),
            ("File:Dacian_Fortress_of_Capalna_084.jpg", "Căpâlna fortress"),
            ("File:Mănăstirea_Brâncoveanu_Sâmbăta.jpg", "Monasteries in Brașov"),
            ("File:Bran_Castle_Romania.jpg", "Castles in Transylvania"),
        ):
            self.assertFalse(is_excluded_subject(title, cat), msg=f"should keep: {title}")

        # Real junk MUST be rejected
        for title, cat in (
            ("File:Sarmale_din_zona_Apuseni_4.jpg", "Romanian food"),
            ("File:Valeriu_Pantazi_-_Cimitirul_Străulești_2.jpg", "Străulești cemetery"),
            ("File:Hospital_of_Mureş_County_2.jpg", "Hospitals in Romania"),
            ("File:Велятино_водяна_гірка.jpg", "Waterparks in Zakarpattia"),
            ("File:Raliul_Clujului_-_Tarnita_2007_(602917103).jpg", "Rally cars"),
            ("File:10.10.07_Caransebeş_69.0016_(6823979541).jpg", "CFR Locomotives"),
            ("File:Nature_near_Cluj-Napoca_(2750404962).jpg", "Goats in Romania"),
            ("File:Elderly_woman_in_Transylvania.jpg", "Portraits of women"),
            ("File:Romania_trip_(51379723913).jpg", "Trail signposts"),
            ("File:Tisza-kripta_Geszten.jpg", "Hungary crypt"),
        ):
            self.assertTrue(is_excluded_subject(title, cat), msg=f"should reject: {title}")

        # accept() rejects excluded subjects cleanly
        dest = {"name": "Peștera Urșilor", "lat": 46.55, "lon": 22.57, "ele": None, "kind": "end", "trail_id": "t1", "route_points": []}
        res = accept({"title": "File:Sarmale_din_zona_Apuseni_4.jpg", "lat": 46.5501, "lon": 22.5701, "license": "CC BY 4.0"}, dest)
        self.assertEqual(res.decision, "reject")
        self.assertEqual(res.reason, "excluded_subject")

    def test_score_candidate_for_objective_prefers_landmark_over_closer_generic(self) -> None:
        dest = {
            "name": "Peștera Urșilor",
            "lat": 46.55,
            "lon": 22.57,
            "ele": None,
            "kind": "end",
            "trail_id": "t1",
            "route_points": [],
        }
        objs = extract_trail_objectives({"name": "Chiscău - Peștera Urșilor"})
        generic_close = {"title": "File:Chiscau_village_house.jpg", "categories": ""}
        landmark_farther = {"title": "File:Pestera_Ursilor_interior.jpg", "categories": "Caves in Bihor"}
        self.assertGreater(
            score_candidate_for_objective(landmark_farther, 600.0, dest, "Chiscău - Peștera Urșilor", objs),
            score_candidate_for_objective(generic_close, 80.0, dest, "Chiscău - Peștera Urșilor", objs),
        )

    def test_extract_via_ferrata_and_discovered_route_landmarks(self) -> None:
        vf_objs = extract_trail_objectives(
            {
                "name": "Via Ferrata Casa Zmeului – Vadu Crișului",
                "landmarks": [
                    {
                        "name": "Peștera Vadu Crișului",
                        "kind": "cave",
                        "priority": 1,
                        "lat": 46.968,
                        "lon": 22.511,
                    }
                ],
            }
        )
        self.assertEqual(vf_objs[0]["kind"], "via_ferrata")
        self.assertEqual(vf_objs[0]["priority"], 1)
        self.assertTrue(any(o["name"] == "Peștera Vadu Crișului" and o["lat"] == 46.968 for o in vf_objs))

    def test_wave0_junk_exclusions_and_via_ferrata_sub_landmarks(self) -> None:
        # Wave 0 false positives MUST be excluded
        for title, meta in (
            ("File:DN75 - panoramio (12).jpg", "DN75"),
            ("File:DJ106E_Sibiu.jpg", "Road DJ106E"),
            ("File:Pisztrángos tavak Deznanál - panoramio.jpg", "Pisztrángos tavak Deznanál"),
            ("File:Pastravarie_Apuseni.jpg", "Trout farm"),
            ("File:Roata morii de la Rosia - panoramio.jpg", "Roata morii de la Rosia"),
            ("File:Autumnishere (48909678).jpeg", "500px provided description: Autumnishere [#autumn ,#trees ,#nature]"),
            ("File:Turda Gorges (4675834493).jpg", "Unidentified plants in Romania|Plants with blue sky background|Flora (Cheile Turzii)|Lens flares"),
            ("File:En nageant dans les fleurs, Suhard , 19.07.09 - panoramio.jpg", "Lacu Roșu, Harghita"),
        ):
            self.assertTrue(is_excluded_subject(title, meta), msg=f"should exclude: {title}")

        # Underlying landmarks inside "Via Ferrata <Landmark>" must be extracted
        dezna_objs = extract_trail_objectives({"name": "Via Ferrata Cetatea Dezna"})
        self.assertTrue(any(o["name"] == "Cetatea Dezna" and o["kind"] == "landmark" for o in dezna_objs), dezna_objs)
        cutilor_objs = extract_trail_objectives({"name": "Via Ferrata Cheile Cuților – Roșia"})
        self.assertTrue(any(o["name"] == "Cheile Cuților" and o["kind"] == "gorge" for o in cutilor_objs), cutilor_objs)
        lazuri_objs = extract_trail_objectives({"name": "Via Ferrata Cheile Lazurilor"})
        self.assertTrue(any(o["name"] == "Cheile Lazurilor" and o["kind"] == "gorge" for o in lazuri_objs), lazuri_objs)

        # Generic prepositions like "din" and "pestera" must not be distinctive tokens
        self.assertEqual(distinctive_tokens("Peștera cu Cristale din Mina Farcu"), {"cristale", "farcu", "mina"})

        # Bilingual & stripped search queries
        self.assertEqual(landmark_search_queries("Via Ferrata Cetatea Dezna")[0], "Cetatea Dezna")
        self.assertIn("Vargyas-szoros", landmark_search_queries("Cheile Vârghișului"))
        self.assertIn("Kis-Cohárd", landmark_search_queries("Vf. Suhardu Mic"))
        self.assertIn("Scaunul Domnului", landmark_search_queries("Vf. Scaunul Domnului"))
        self.assertIn("Vârful Retezat", landmark_search_queries("Vf. Retezat"))

        # Wave 1 exclusions & prefix stripping & route-corridor inflected match
        self.assertTrue(
            is_excluded_subject("File:Cacica - Mina de Sare ( sculptura in piatra) - panoramio.jpg", "Salt mine")
        )
        self.assertTrue(is_excluded_subject("File:Toplita_gas_station.jpg", "Petrol station"))
        acces_objs = extract_trail_objectives({"name": "Acces Iezerul Mare"})
        self.assertEqual(acces_objs[0]["name"], "Iezerul Mare")
        circuit_objs = extract_trail_objectives({"name": "Circuit Vf. Rențea (Bandă Albastră)"})
        self.assertEqual(circuit_objs[0]["name"], "Vf. Rențea")

        sambata_dest = {
            "name": "Fereastra Mică a Sâmbetei",
            "lat": 45.6056,
            "lon": 24.7875,
            "ele": 2196,
            "kind": "saddle",
            "trail_id": "07m5disosgetxks",
            "route_points": [(45.6166, 24.7893), (45.6056, 24.7875)],
        }
        sambata_photo = {
            "title": "File:View of the Fagaraș Mountains from Sâmbăta valley, Romania (51167037133).jpg",
            "lat": 45.6270,
            "lon": 24.7893,
            "license": "CC BY 2.0",
        }
        res_sambata = accept(sambata_photo, sambata_dest, "Valea Sâmbetei – Fereastra Mică a Sâmbetei")
        self.assertEqual(res_sambata.decision, "accept")
        self.assertEqual(res_sambata.reason, "within_route_distance")

        # Cross-massif guard: Postăvaru title rejected for Bucegi trail, while Bucegi photo stays accepted
        bucegi_dest = {
            "name": "Muchia Cenușie",
            "lat": 45.484,
            "lon": 25.493,
            "ele": None,
            "kind": "end",
            "massif": "Munții Bucegi",
            "trail_id": "alrzw9wdo6b49k4",
            "route_points": [(45.484, 25.493)],
        }
        wrong_m = accept(
            {
                "title": "File:Postăvaru mountain, Romania - Flickr - xulescu g.jpg",
                "lat": 45.485,
                "lon": 25.494,
                "license": "CC BY-SA 2.0",
            },
            bucegi_dest,
            "Muchia Cenușie între traseul CG și traseul CA",
        )
        self.assertEqual(wrong_m.decision, "reject")
        self.assertEqual(wrong_m.reason, "wrong_massif")

        self.assertTrue(
            is_excluded_subject("File:Rosia, căminul cultural.jpg", "Bihor")
        )
        self.assertTrue(
            is_excluded_subject(
                "File:Dezna 317110, Romania - panoramio (6).jpg",
                "Motorsports in Romania|Photos from Panoramio",
            )
        )
        self.assertTrue(
            is_excluded_subject(
                "File:Vadul Crisului, Bihor - panoramio.jpg",
                "Vadu Crișului, Bihor|Photos from Panoramio ID 2659768",
            )
        )
        self.assertTrue(
            is_excluded_subject(
                "File:Hipparchia fagi 557462488.jpg",
                "Hipparchia fagi|Media from iNaturalist|Uploaded with iNaturalist2Commons",
            )
        )
        self.assertTrue(is_excluded_subject("File:Hipparchia fagi 557462488.jpg", ""))
        self.assertFalse(
            is_excluded_subject("File:Piatra_Craiului_Mountains_(45942164324).jpg", "Piatra Craiului")
        )

        # Bilingual & Romanian inflected no-coords matches surface in review instead of rejecting as no_coords
        varghis_dest = {
            "name": "Via Ferrata Șoim Călător – Cheile Vârghișului",
            "lat": 46.21,
            "lon": 25.54,
            "ele": None,
            "kind": "gorge",
            "trail_id": "vf_soim",
            "route_points": [],
        }
        vargyas_dec = accept(
            {"title": "File:Vargyas-szoros.jpg", "description": "A Vargyas-szoros egyik része", "license": "CC BY-SA 3.0"},
            varghis_dest,
        )
        self.assertEqual(vargyas_dec, MatchDecision("review", "no_coords_name_match", None))
        varghis_inflected_dec = accept(
            {"title": "File:Varghis in Chei.jpg", "description": "The river Varghis in Varghis Gorge", "license": "CC BY-SA 3.0"},
            varghis_dest,
        )
        self.assertEqual(varghis_inflected_dec, MatchDecision("review", "no_coords_name_match", None))

        # Wave 1 R2: UK homonyms, B&W resorts, and church photos on non-church trails are rejected
        self.assertEqual(
            accept(
                {
                    "title": "File:Manchester Row, Vulcan Village 2.jpg",
                    "categories": "Vulcan Village|Metropolitan Borough of St Helens",
                    "license": "CC BY-SA 4.0",
                },
                {"name": "Vf. Vulcan", "lat": 46.23, "lon": 22.96, "ele": 1263, "kind": "peak", "trail_id": "t_vulcan", "route_points": []},
            ).decision,
            "reject",
        )
        self.assertTrue(
            is_excluded_subject(
                "File:Lacul Ursu resort, seen through foliage from across the lake, Sovata, 2017.jpg",
                "Lake Ursu|Black and white photographs of Romania",
            )
        )
        self.assertEqual(
            accept(
                {
                    "title": "File:Cacica Bucovina Romania - panoramio - bajerskip.jpg",
                    "categories": "Saint John the New of Suceava church in Cacica, Suceava|Photos from Panoramio",
                    "lat": 47.637,
                    "lon": 25.905,
                    "license": "CC BY-SA 3.0",
                },
                {"name": "Cetatea de piatră", "lat": 47.637, "lon": 25.905, "ele": None, "kind": "end", "trail_id": "a399", "route_points": []},
            ).reason,
            "excluded_subject",
        )
        # Church photo STILL accepted on actual church trail
        self.assertEqual(
            accept(
                {
                    "title": "File:Biserica_Ortodoxa_Cacica.jpg",
                    "categories": "Churches in Suceava County",
                    "lat": 47.6362,
                    "lon": 25.9002,
                    "license": "CC BY-SA 4.0",
                },
                {"name": "Biserica Cacica", "lat": 47.636, "lon": 25.900, "ele": None, "kind": "end", "trail_id": "t_church", "route_points": []},
            ).decision,
            "accept",
        )
        # Generic locality Panoramio without mountain/nature/landmark categories is demoted to review
        pietroasa_dec = accept(
            {
                "title": "File:Pietroasa, Romania - panoramio (3).jpg",
                "categories": "Vârtop, Alba|Photos from Panoramio",
                "lat": 46.518,
                "lon": 22.633,
                "license": "CC BY 3.0",
            },
            {
                "name": "Via Ferrata Pietrele Negre",
                "lat": 46.517,
                "lon": 22.631,
                "ele": None,
                "kind": "end",
                "trail_id": "vf_pietrele_negre_vartop",
                "route_points": [(46.517, 22.631)],
            },
        )
        self.assertEqual(pietroasa_dec.decision, "review")
        self.assertEqual(pietroasa_dec.reason, "generic_panoramio")

    def test_recency_and_popularity_scoring_beats_old_panoramio(self) -> None:
        self.assertEqual(extract_captured_year({"captured_at": "Taken on\xa03 May 2003"}), 2003)
        self.assertEqual(extract_captured_year({"date_taken": "2019-10-18 13:28:51"}), 2019)
        self.assertEqual(extract_captured_year({"captured_at": 1700000000000}), 2023)
        self.assertTrue(extract_captured_at({"date_upload": "1692000000"}).startswith("2023-"))
        self.assertTrue(is_panoramio_candidate({"title": "File:Dezna - panoramio.jpg"}))

        dest = {
            "name": "Cheile Turzii",
            "lat": 46.565,
            "lon": 23.676,
            "ele": None,
            "kind": "gorge",
            "trail_id": "t_turzii",
            "route_points": [(46.565, 23.676)],
        }
        old_panoramio = {
            "title": "File:Cheile Turzii - panoramio.jpg",
            "categories": "Cheile Turzii|Photos from Panoramio",
            "captured_at": "Taken on 5 May 2009",
            "width": 1024,
            "height": 768,
        }
        recent_featured = {
            "title": "File:Cheile Turzii 2022.jpg",
            "categories": "Cheile Turzii",
            "assessments": "quality",
            "captured_at": "2022-07-15 11:20:00",
            "width": 3600,
            "height": 2400,
        }
        self.assertGreater(
            score_candidate_for_objective(recent_featured, 600.0, dest, "Cheile Turzii"),
            score_candidate_for_objective(old_panoramio, 100.0, dest, "Cheile Turzii"),
        )


        # Wave 2: Tesla EVs, bird binomials w/ parens, plaques, pylons, Holzkirche, tematic prefix
        self.assertTrue(is_excluded_subject("File:Tesla Model Y (2025).jpg", "Electric cars"))
        self.assertTrue(is_excluded_subject("File:Anthus spinoletta (28965878508).jpg", "Aves"))
        self.assertTrue(is_excluded_subject("File:Anthus spinoletta (28965878508).jpg", ""))
        self.assertTrue(is_excluded_subject("File:Guy Kints memorial plaque.jpg", "Bucegi"))
        self.assertTrue(is_excluded_subject("File:Pylons_over_hill.jpg", "High voltage power lines"))
        self.assertEqual(
            accept(
                {"title": "File:Holzkirche Poiana-BV.JPG", "lat": 45.59, "lon": 25.55, "license": "CC BY-SA 3.0"},
                {"name": "Vârful Postăvaru", "lat": 45.59, "lon": 25.55, "ele": 1799, "kind": "peak", "trail_id": "s9", "route_points": []},
            ).reason,
            "excluded_subject",
        )
        sfinx_objs = extract_trail_objectives({"name": "Traseul tematic Sfinxul Lainicilor"})
        self.assertEqual(sfinx_objs[0]["name"], "Sfinxul Lainicilor")

        # Cross-massif homonym on un-geotagged Commons search (Vf. Lespezi in Apuseni vs Făgăraș)
        apuseni_lespezi = {
            "name": "Poiana Lespezi – Vârful Lespezi – Valea Stanciului",
            "lat": 46.7124,
            "lon": 22.8340,
            "ele": None,
            "kind": "end",
            "massif": "Poiana Lespezi",
            "trail_id": "4yfks9x4i54n68o",
            "route_points": [],
        }
        lespezi_fagaras = {
            "title": "File:Vârful Lespezi cu Roza Vânturilor.jpg",
            "categories": "Făgăraș Mountains|Self-published work",
            "description": "Vârful Lezpezi și Vârful Negoiu",
            "license": "CC BY-SA 4.0",
        }
        self.assertEqual(accept(lespezi_fagaras, apuseni_lespezi).reason, "wrong_massif")
        self.assertTrue(is_excluded_subject("File:Cooling_towers_power_plant.jpg", "Power plant"))
        self.assertTrue(
            is_excluded_subject(
                "File:Waterfall (179023651).jpeg",
                "500px provided description: waterfall in the fall [#waterfall ,#romania ,#brasov]",
            )
        )
        self.assertTrue(
            is_excluded_subject(
                "File:Romanian general election 1946, official results.png",
                "1946 Romanian general election",
            )
        )
        self.assertTrue(
            is_excluded_subject(
                "File:Crucea lui Cuxi, de pe Valea Pietrele, Munții Retezat.jpg",
                "Monuments and memorials|Self-published work",
            )
        )

        # Wave 3: Alb-negru B&W, Portugal homonym, warning signs, Costești sibling, cave on outdoor trail
        self.assertTrue(is_excluded_subject("File:Cetatea Trascau - Alb-negru.jpg", "Trascău"))
        self.assertTrue(is_excluded_subject("File:Termas de Caldas de Vizela - Portugal.jpg", ""))
        self.assertTrue(is_excluded_subject('File:Warning Sign "Children" in Zizin.jpg', ""))
        self.assertEqual(
            accept(
                {"title": "File:Cetatea Costești-Blidaru.jpg", "lat": 45.67, "lon": 23.16, "license": "CC BY-SA 4.0"},
                {"name": "Cetatea Costești – Cetățuie", "lat": 45.67, "lon": 23.16, "ele": None, "kind": "end", "trail_id": "c3s", "route_points": []},
            ).reason,
            "wrong_landmark",
        )
        self.assertEqual(
            accept(
                {"title": "File:Pestera Hotilor CS-I-s-B-10772 (9).jpg", "lat": 44.91, "lon": 22.44, "license": "CC BY-SA 4.0"},
                {"name": "Cheile Feregari – Poiana Stiubei", "lat": 44.91, "lon": 22.44, "ele": None, "kind": "gorge", "trail_id": "jaw", "route_points": []},
            ).reason,
            "excluded_subject",
        )

        # Wave 4: indicatoare, animal scat, urban iron bridge, visually verified repeat blocklist
        self.assertTrue(is_excluded_subject("File:Nadăș, Timiș, Indicator intrare în localitate 01.jpg", ""))
        self.assertTrue(is_excluded_subject("File:Indicatoare turistice Cabana Groapa Seacă - panoramio.jpg", ""))
        self.assertTrue(is_excluded_subject("File:Medvědí výkal.jpg", ""))
        self.assertTrue(is_excluded_subject("File:Podul de fontă Băile Herculane.jpg", ""))
        self.assertTrue(is_excluded_subject("File:Cheile_Şugăului_06.JPG", ""))
        self.assertTrue(is_excluded_subject("File:Lake and wooden pavilion in Băile Tușnad, Romania (April 2026).jpg", ""))

        # Pop_01: Bicaz watermarks/dam/timestamps, insect binomials, Brașov street meters, Moldova homonyms, Peleș Castle
        for bad_title in (
            "File:Bicaz Gorge (Red Lake), Romania.jpg",
            "File:River forest landscape Romania. The keys of the bicaz photo from 2024.jpg",
            "File:Lacul Rosu.jpg",
            "File:Cheile Şugăului 04.JPG",
            "File:Cheile Şugăului 09.JPG",
            "File:Evergestis pallidata Poiana Brașov.jpg",
            "File:Ro Bv PeTocile 158.jpg",
            "File:RO AG Nucsoara Valea Rea.jpg",
            "File:Boga Rocks clouds 02.jpg",
            "File:Gory Fogaraskie (Fagaras Mountains) 40.jpg",
            "File:Calimanesti 2018 (12).jpg",
            "File:Gipfel des Vârful La Om.jpg",
            "La Răscruce, Mărcăuți, Republic of Moldova",
            "Pitușca, Republica Moldova",
        ):
            self.assertTrue(is_excluded_subject(bad_title, ""), msg=f"expected excluded for {bad_title}")

        self.assertEqual(
            accept(
                {"title": "File:Peles Castle, Sinaia (54946499772).jpg", "lat": 45.36, "lon": 25.54, "license": "CC BY 2.0"},
                {"name": "Poiana Stânii", "lat": 45.37, "lon": 25.53, "ele": None, "kind": "end", "trail_id": "mvv", "route_points": []},
                "Drumul Sinaia-Cota 1400 – Poiana Stânii",
            ).reason,
            "wrong_landmark",
        )
        self.assertEqual(
            accept(
                {"title": "File:Peles Castle, Sinaia (54946499772).jpg", "lat": 45.36, "lon": 25.54, "license": "CC BY 2.0"},
                {"name": "Castelul Peleș", "lat": 45.36, "lon": 25.54, "ele": None, "kind": "end", "trail_id": "peles", "route_points": []},
                "Sinaia – Castelul Peleș",
            ).decision,
            "accept",
        )

        # Pop_02: fingerpost, politicians, Pulmonaria kz04, lizard, train station, Rockstadt, watermarks, exact blocklist, Pietrele Doamnei homonym
        for bad_title in (
            "File:Fingerpost near Steierdorf, Lacul Buhui 6,2 km.jpg",
            "File:Fingerpost Cascada Beușnița 25 min.jpg",
            "File:Constantin Nita si Liviu Dragnea la conferinta de presa de la Brasov - 05.04.2013 (13756124924).jpg",
            "File:Pulmonaria rubra kz04.jpg",
            "File:Lizard Poiana Brasov.jpg",
            "File:Mânăstirea Turnu train station 2021-07.jpg",
            "File:Rockstadt Extreme Fest Rasnov.jpg",
            "File:Susara river - panoramio (1).jpg",
            "File:Poiana Brasov www.hotelalpin.ro.jpg",
            "File:Bigar village.jpg",
            "File:Llac Bâlea.jpg",
            "File:Bâlea Lake, Făgăraș Mountains, Romania (48677752623).jpg",
            "File:Turnu Rosu 2018 (6).jpg",
            "File:Autumn in Sinaia (54949582268).jpg",
            "File:Cabane în zona Padiş - panoramio.jpg",
            "File:Gory Fogaraskie (Fagaras Mountains) 36.jpg",
        ):
            self.assertTrue(is_excluded_subject(bad_title, ""), msg=f"expected excluded for {bad_title}")

        # Pietrele Doamnei (Rarău) must be rejected on Cabana Pietrele (Retezat)
        self.assertEqual(
            accept(
                {"title": "File:Pietrele Doamnei.jpg", "lat": 45.40, "lon": 22.87, "license": "CC BY-SA 4.0"},
                {"name": "Cabana Pietrele", "lat": 45.40, "lon": 22.87, "ele": None, "kind": "hut", "trail_id": "dobi", "route_points": []},
                "Cabana Pietrele – Lacul Bucura",
            ).reason,
            "wrong_landmark",
        )

        # Pop_03: deceptive Commons gorge/peak traps, night street, radio studio, telecom tower, paraglider
        for bad_title in (
            "File:Cheile Turzii (2).jpg",
            "File:Cheile Turzii (3).jpg",
            "File:Turda gorges (3959701283).jpg",
            "File:Turda gorges (3960415148).jpg",
            "File:Turda gorges (3960416412).jpg",
            "File:Carpathian Shepherd Dog, camping Glavoi, Apuseni Mountains, Carpathian Mountains, Romania (2023-08-16).jpg",
            "File:Predeal Pass.jpg",
            "File:Porțile din Bălan Harghita,Hășmaș 03.jpg",
            "File:Câmpulung noaptea (3).jpg",
            "File:Realizatorii celui mai de succes matinal la Radio Romania Timisoara.jpg",
            "File:Varasoaia Meadow rain 02.jpg",
            "File:Releul - panoramio.jpg",
            "File:Spring landscape - route from village Carbunari to the Hell's lake - panoramio (1).jpg",
            "File:Broken bridge over the Nera river.jpg",
        ):
            self.assertTrue(is_excluded_subject(bad_title, ""), msg=f"expected excluded for {bad_title}")

        # Pop_04: hidden-author watermarks, trolleybus/bus, hydro plant, Bran-01ASD, villa, Dianthus, pebbles, fence
        for bad_title in (
            "File:Munte în Borșa.jpg",
            "File:Fagaras Mountains Rocks (168890467).jpeg",
            "File:Anina - panoramio.jpg",
            "File:Articulated Trolleybus in \"Valea Cetății\" district of Brașov, Romania - 14 April 2025.jpg",
            "File:Bran-market-cannon (part of the Traian Mosoiu memorial)-01ASD.jpg",
            "File:Bran-Turcul (river)-01ASD.jpg",
            "File:Hidrocentrala și lacul de evacuare de la Măneciu.JPG",
            "File:Villa Redford in Cheia - panoramio.jpg",
            "File:Man.Turnu 2021 03.jpg",
            "File:Răcădău River 2.jpg",
            "File:RO.SV.Câmpulung Moldovenesc - Munții Rarău, vedere de pe Transrarău - may 2026 - 01.jpg",
            "File:Chilii 20181002 123913 22.jpg",
            "File:Szentegyháza Gyöngye - panoramio.jpg",
            "File:Dianthus callizonus 6.JPG",
        ):
            self.assertTrue(is_excluded_subject(bad_title, ""), msg=f"expected excluded for {bad_title}")

        # Pop_05: museum/indoor, clergy portrait, replanting, town panoramas, watermarks, Sarmisegetusa Regia & Detunatele collisions
        for bad_title in (
            "File:Brukenthal’sche Sommerresidenz Museum-06.JPG",
            "File:Varsanufie Gogescu (1).JPG",
            "File:Manastirea Piatra Taieturii (4).jpg",
            "File:Traseu spre ochiul beiului - panoramio.jpg",
            "File:Backyard (168629467).jpeg",
            "File:Zlatna panorama.jpg",
            "File:Lunca Bradului - panoramio - paulnasca (5).jpg",
            "File:Făgăraș Cetate 07.jpg",
            "File:P1172189 4k sm.jpg",
            "File:Fenomene în zapadă 01.jpg",
        ):
            self.assertTrue(is_excluded_subject(bad_title, ""), msg=f"expected excluded for {bad_title}")

        self.assertEqual(
            accept(
                {
                    "title": "File:Sarmisegetusa Regia - Poarta de est – Gradistea Muntelui, Muntii Sureanu, Hunedoara, Romania 04.JPG",
                    "lat": 45.51,
                    "lon": 22.78,
                    "license": "CC BY-SA 4.0",
                },
                {"name": "Sarmizegetusa", "lat": 45.51, "lon": 22.78, "ele": None, "kind": "end", "trail_id": "31hj", "route_points": []},
                "Șaua Iepii – Vf. Petreanu – Sarmizegetusa",
            ).reason,
            "wrong_landmark",
        )
        self.assertEqual(
            accept(
                {"title": "File:Detunatele Apuseni.jpg", "lat": 46.96, "lon": 25.95, "license": "CC BY-SA 4.0"},
                {"name": "Cabana Dochia", "lat": 46.96, "lon": 25.95, "ele": None, "kind": "hut", "trail_id": "f4kd", "route_points": []},
                "Bicazu Ardelean – Cabana Dochia",
            ).reason,
            "wrong_landmark",
        )


if __name__ == "__main__":
    unittest.main()
