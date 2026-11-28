#!/usr/bin/env python3
from __future__ import annotations

from pathlib import Path
import math
import sys
import unittest
from unittest.mock import MagicMock

SCRIPTS_DIR = Path(__file__).resolve().parent
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

from extract_romania_osm_trails import (  # noqa: E402
    add_gazetteer_place,
    build_trail_record,
    detect_water_gorge,
    find_nearest_rail_stop,
    is_valid_passenger_rail_stop,
    keep_main_chain,
    normalize_station_name,
    orient_route,
    stitch_ways,
)
from import_trails_pocketbase import build_trail_multipart_fields  # noqa: E402


class TestRomaniaRailAndGorgeExtraction(unittest.TestCase):
    def test_passenger_rail_stop_filtering(self) -> None:
        self.assertTrue(is_valid_passenger_rail_stop({"railway": "station", "name": "Gara Bușteni"}))
        self.assertTrue(is_valid_passenger_rail_stop({"railway": "halt", "name": "Halta Timișu de Sus"}))
        self.assertFalse(is_valid_passenger_rail_stop({"railway": "station", "station": "subway", "name": "Piața Unirii"}))
        self.assertFalse(is_valid_passenger_rail_stop({"railway": "station", "subway": "yes", "name": "Eroilor"}))
        self.assertFalse(is_valid_passenger_rail_stop({"railway": "station", "usage": "industrial", "name": "Triaj"}))
        self.assertFalse(is_valid_passenger_rail_stop({"railway": "station", "disused:railway": "station", "name": "Veche"}))
        self.assertFalse(is_valid_passenger_rail_stop({"railway": "abandoned", "name": "Cale Ferată Veche"}))
        self.assertEqual(normalize_station_name("Gara CFR Sinaia"), "Sinaia")
        self.assertEqual(normalize_station_name("Halta Timișu de Sus"), "Timișu de Sus")

    def test_nearest_rail_stop_matches_trailhead_within_2km(self) -> None:
        stops = [
            {"name": "Bușteni", "lat": 45.4119, "lon": 25.5378},
            {"name": "Brașov", "lat": 45.6606, "lon": 25.6136},
        ]
        # Jepii Mici trailhead ~450m from Gara Bușteni
        match = find_nearest_rail_stop([(25.5325, 45.4130), (25.4710, 45.4080)], stops, max_distance_m=2000.0)
        self.assertIsNotNone(match)
        assert match is not None
        self.assertEqual(match["name"], "Bușteni")
        self.assertLess(match["distance_m"], 700.0)

        # Remote Retezat trailhead >20km from stations
        far = find_nearest_rail_stop([(22.8750, 45.3670), (22.8900, 45.3500)], stops, max_distance_m=2000.0)
        self.assertIsNone(far)

    def test_water_gorge_detection_and_build_trail_record(self) -> None:
        self.assertTrue(detect_water_gorge("Traseu Cheile Nerei – La Tunele", {}, [(21.78, 44.89)], []))
        self.assertTrue(
            detect_water_gorge(
                "Poteca Stâncoasă",
                {},
                [(23.6900, 46.5600), (23.6905, 46.5604), (23.6910, 46.5608)],
                [(23.6901, 46.5601), (23.6909, 46.5607)],
            )
        )
        self.assertFalse(detect_water_gorge("Vârful Omu pe Culmea Bucșoiu", {}, [(25.45, 45.44)], []))

        dem = MagicMock()
        dem.sample.return_value = 920.0
        ways = {
            101: [(25.5350, 45.4120), (25.5280, 45.4125), (25.5200, 45.4130)],
        }
        rel = {
            "id": 99901,
            "tags": {
                "type": "route",
                "route": "hiking",
                "name": "Bușteni – Cascada Urlătoarea",
                "osmc:symbol": "red:white:red_dot",
            },
            "way_ids": [101],
        }
        stops = [{"name": "Gara Bușteni", "lat": 45.4119, "lon": 25.5378}]
        res = build_trail_record(rel, ways, dem, rail_stops=stops, gorge_pts=[])
        self.assertIsNotNone(res)
        assert res is not None
        rec, _ = res
        self.assertTrue(rec["train_accessible"])
        self.assertEqual(rec["rail_station_name"], "Bușteni")
        self.assertGreater(rec["rail_station_distance_m"], 0)
        self.assertAlmostEqual(rec["rail_station_lat"], 45.4119, places=4)
        self.assertAlmostEqual(rec["rail_station_lon"], 25.5378, places=4)
        self.assertFalse(rec["is_water_gorge"])
        self.assertIn("Cu trenul", rec["tags"])
        self.assertIn("Gara Bușteni", rec["description"])

        # Verify PocketBase importer field mapping preserves rail & gorge attributes
        pb_fields = dict(
            build_trail_multipart_fields(
                rec,
                actor_id="actor123",
                cat_id="cat_hike",
                tag_map={"România": "t1", "Cu trenul": "t2"},
                existing_record_id=None,
            )
        )
        self.assertEqual(pb_fields["train_accessible"], "true")
        self.assertEqual(pb_fields["rail_station_name"], "Bușteni")
        self.assertEqual(pb_fields["rail_station_distance_m"], str(rec["rail_station_distance_m"]))
        self.assertEqual(pb_fields["rail_station_lat"], "45.4119")
        self.assertEqual(pb_fields["rail_station_lon"], "25.5378")
        self.assertEqual(pb_fields["is_water_gorge"], "false")

    def test_drops_multi_day_routes_over_12_hours(self) -> None:
        dem = MagicMock()
        dem.sample.return_value = None

        # 60 km straight segment along a meridian (duration = 60/4 = 15h > 12h)
        dlat_60km = math.degrees(60000.0 / 6371000.0)
        ways_60km = {
            201: [(25.0, 45.0), (25.0, 45.0 + dlat_60km)],
        }
        rel_60km = {
            "id": 99902,
            "tags": {"type": "route", "route": "hiking", "name": "Traseu Lung 60km"},
            "way_ids": [201],
        }
        self.assertIsNone(build_trail_record(rel_60km, ways_60km, dem))

        # 10 km straight segment (duration = 10/4 = 2.5h = 9000s <= 12h)
        dlat_10km = math.degrees(10000.0 / 6371000.0)
        ways_10km = {
            202: [(25.0, 45.0), (25.0, 45.0 + dlat_10km)],
        }
        rel_10km = {
            "id": 99903,
            "tags": {"type": "route", "route": "hiking", "name": "Traseu Zi 10km"},
            "way_ids": [202],
        }
        res_10km = build_trail_record(rel_10km, ways_10km, dem)
        self.assertIsNotNone(res_10km)
        assert res_10km is not None
        rec_10km, _ = res_10km
        self.assertEqual(rec_10km["duration"], 9000)


class StitchWaysTest(unittest.TestCase):
    A = [(24.6860, 45.6084), (24.6800, 45.6075), (24.6700, 45.6060)]
    B = [(24.6855, 45.6086), (24.6862, 45.6087), (24.6860, 45.6084)]

    def test_prepend_way_at_start_of_multi_way_segment(self) -> None:
        segs = stitch_ways([self.A[:2], self.A[1:], self.B])
        self.assertEqual(len(segs), 1)
        self.assertEqual(segs[0][0], self.B[0])
        self.assertEqual(segs[0][-1], self.A[-1])

    def test_prepend_reversed_way_at_start_of_multi_way_segment(self) -> None:
        segs = stitch_ways([self.A[:2], self.A[1:], list(reversed(self.B))])
        self.assertEqual(len(segs), 1)
        self.assertEqual(segs[0][0], self.B[0])
        self.assertEqual(segs[0][-1], self.A[-1])

    def test_merge_out_of_order_ways_into_single_segment(self) -> None:
        c = [(24.6700, 45.6060), (24.6600, 45.6050)]
        segs = stitch_ways([self.A[:2], c, self.A[1:]])
        self.assertEqual(len(segs), 1)
        self.assertEqual(segs[0][-1], c[-1])

    def test_keep_main_chain_drops_small_far_fragment(self) -> None:
        far = [(24.7500, 45.6500), (24.7502, 45.6501)]
        self.assertEqual(keep_main_chain(stitch_ways([self.A, far])), [self.A])

    def test_keep_main_chain_rejects_broken_split_relation(self) -> None:
        other = [(24.7500, 45.6500), (24.7400, 45.6490), (24.7300, 45.6480)]
        self.assertIsNone(keep_main_chain(stitch_ways([self.A, other])))

    def test_build_trail_record_tracks_fragments_and_broken_relations(self) -> None:
        dem = MagicMock()
        dem.sample.return_value = None
        far = [(24.7500, 45.6500), (24.7502, 45.6501)]
        other = [(24.7500, 45.6500), (24.7400, 45.6490), (24.7300, 45.6480)]
        stats = {"dropped_fragments": 0, "broken_relations": 0}

        res_ok = build_trail_record(
            {"id": 1, "tags": {"type": "route", "route": "hiking", "name": "Cu Fragment"}, "way_ids": [1, 2]},
            {1: self.A, 2: far},
            dem,
            stats=stats,
        )
        self.assertIsNotNone(res_ok)
        self.assertEqual(stats["dropped_fragments"], 1)
        self.assertEqual(stats["broken_relations"], 0)

        res_broken = build_trail_record(
            {"id": 2, "tags": {"type": "route", "route": "hiking", "name": "Rupt"}, "way_ids": [1, 3]},
            {1: self.A, 3: other},
            dem,
            stats=stats,
        )
        self.assertIsNone(res_broken)
        self.assertEqual(stats["broken_relations"], 1)

    def test_first_way_turned_when_second_attaches_at_start(self) -> None:
        a = (25.5000, 45.4000)
        b = (25.5050, 45.4050)
        c = (25.5100, 45.4100)
        d = (25.5150, 45.4150)
        self.assertEqual(stitch_ways([[b, a], [b, c]]), [[a, b, c]])
        self.assertEqual(stitch_ways([[a, b], [c, b], [c, d]]), [[a, b, c, d]])

    def test_keep_main_chain_returns_walking_order_and_reverses_far_end_joins(self) -> None:
        # 0.0009 deg lat is ~100 m; 0.009 deg lat is ~1 km.
        seg_a = [(25.5000, 45.5100), (25.5000, 45.5200)]
        seg_b = [(25.5000, 45.5000), (25.5000, 45.5091)]  # ends ~100 m south of seg_a start
        self.assertEqual(keep_main_chain([seg_a, seg_b]), [seg_b, seg_a])

        # seg_c's far end (seg_c[-1]) joins seg_a's end (45.5200) within ~100 m
        seg_c = [(25.5000, 45.5300), (25.5000, 45.5209)]
        self.assertEqual(
            keep_main_chain([seg_a, seg_c]),
            [seg_a, list(reversed(seg_c))],
        )

    def test_orient_route_follows_from_to_gazetteer_within_3km(self) -> None:
        gazetteer = {
            "busteni": [(25.54, 45.41)],
            "cabana malaiesti": [(25.47, 45.45)],
        }
        # Drawn from Cabana Malaiesti to Busteni (backwards relative to from->to)
        pts = [(25.4705, 45.4498), (25.5050, 45.4300), (25.5395, 45.4102)]
        self.assertEqual(
            orient_route(
                pts,
                from_name="Bușteni",
                to_name="Cabana Mălăiești",
                gazetteer=gazetteer,
            ),
            list(reversed(pts)),
        )
        # Empty gazetteer -> unchanged
        self.assertEqual(
            orient_route(
                pts,
                from_name="Bușteni",
                to_name="Cabana Mălăiești",
                gazetteer={},
            ),
            pts,
        )
        # No from/to tags -> unchanged
        self.assertEqual(
            orient_route(pts, from_name="", to_name="", gazetteer=gazetteer),
            pts,
        )
        # Match further than 3 km from both ends -> ignored
        far_gazetteer = {"busteni": [(25.80, 45.70)]}
        self.assertEqual(
            orient_route(
                pts,
                from_name="Bușteni",
                to_name="",
                gazetteer=far_gazetteer,
            ),
            pts,
        )
        # Mirror test with `to` when `from` has no match in gazetteer
        only_to_gaz = {"cabana malaiesti": [(25.47, 45.45)]}
        self.assertEqual(
            orient_route(
                pts,
                from_name="Poiana Necunoscută",
                to_name="Cabana Mălăiești",
                gazetteer=only_to_gaz,
            ),
            list(reversed(pts)),
        )

    def test_orient_route_does_not_reverse_when_to_matches_end_and_from_is_ambiguous(self) -> None:
        # both ends ~1.5 km from "Busteni"; `to` sits exactly on the END.
        gazetteer = {
            "busteni": [(25.54, 45.41)],
            "cabana x": [(25.5600, 45.4300)],
        }
        pts = [(25.5400, 45.4235), (25.5500, 45.4270), (25.5600, 45.4300)]
        self.assertEqual(
            orient_route(pts, from_name="Bușteni", to_name="Cabana X", gazetteer=gazetteer),
            pts,
        )

    def test_orient_route_unchanged_without_clear_margin(self) -> None:
        # 1561 m vs 1448 m from the only `from` candidate, no `to` match.
        lat0 = 45.41
        dlat_start = 1561.0 / 111195.0
        dlat_end = 1448.0 / 111195.0
        gazetteer = {"busteni": [(25.54, lat0)]}
        pts = [(25.54, lat0 + dlat_start), (25.55, lat0 + 0.03), (25.54, lat0 - dlat_end)]
        self.assertEqual(
            orient_route(pts, from_name="Bușteni", to_name="", gazetteer=gazetteer),
            pts,
        )

    def test_orient_route_near_loop_is_never_reversed(self) -> None:
        gazetteer = {"busteni": [(25.54, 45.41)]}
        # Ends ~15 m apart; end is marginally closer to `from`.
        pts = [(25.54, 45.4150), (25.55, 45.4300), (25.54, 45.4150 - 0.000135)]
        self.assertEqual(
            orient_route(pts, from_name="Bușteni", to_name="", gazetteer=gazetteer),
            pts,
        )

    def test_gazetteer_strips_romanian_prefixes_and_orients_build_trail_record(self) -> None:
        gaz: dict[str, list[tuple[float, float]]] = {}
        add_gazetteer_place(gaz, "Cabana Mălăiești", 25.47, 45.45)
        add_gazetteer_place(gaz, "Vârful Omu", 25.456, 45.445)
        add_gazetteer_place(gaz, "Vf. Ciucaș", 25.928, 45.520)
        add_gazetteer_place(gaz, "Șaua Caprei", 24.620, 45.603)
        add_gazetteer_place(gaz, "Bușteni", 25.54, 45.41)

        self.assertIn("cabana malaiesti", gaz)
        self.assertIn("malaiesti", gaz)
        self.assertIn("varful omu", gaz)
        self.assertIn("omu", gaz)
        self.assertIn("vf. ciucas", gaz)
        self.assertIn("ciucas", gaz)
        self.assertIn("saua caprei", gaz)
        self.assertIn("caprei", gaz)

        dem = MagicMock()
        dem.sample.return_value = 1200.0
        stats: dict[str, int] = {}
        ways = {
            501: [(25.4705, 45.4498), (25.5050, 45.4300), (25.5395, 45.4102)],
        }
        rel = {
            "id": 99950,
            "tags": {
                "type": "route",
                "route": "hiking",
                "name": "Bușteni – Cabana Mălăiești",
                "from": "Bușteni",
                "to": "Cabana Mălăiești",
            },
            "way_ids": [501],
        }
        res = build_trail_record(rel, ways, dem, gazetteer=gaz, stats=stats)
        self.assertIsNotNone(res)
        assert res is not None
        rec, _ = res
        self.assertAlmostEqual(rec["lon"], 25.5395, places=4)
        self.assertAlmostEqual(rec["lat"], 45.4102, places=4)
        self.assertEqual(stats.get("reversed_by_from_to"), 1)

    def test_rejects_foreign_pilgrimage_mtb_and_infers_massif_location(self) -> None:
        dem = MagicMock()
        dem.sample.return_value = 1100.0
        # Outside Romania (Serbia / Golubac)
        self.assertIsNone(
            build_trail_record(
                {"id": 99960, "tags": {"type": "route", "route": "hiking", "name": "Голубачка тврђава"}, "way_ids": [1]},
                {1: [(21.668, 44.654), (21.675, 44.650)]},
                dem,
            )
        )
        # Pilgrimage Via Mariae inside RO -> rejected
        self.assertIsNone(
            build_trail_record(
                {"id": 99961, "tags": {"type": "route", "route": "hiking", "name": "Via Mariae M05-44 Mociu - Pogăceaua"}, "way_ids": [2]},
                {2: [(24.05, 46.80), (24.06, 46.81)]},
                dem,
            )
        )
        # MTB default skipped
        self.assertIsNone(
            build_trail_record(
                {"id": 99962, "tags": {"type": "route", "route": "mtb", "name": "Medias Bike Marathon 30km"}, "way_ids": [3]},
                {3: [(24.35, 46.16), (24.36, 46.17)]},
                dem,
            )
        )
        # Polluted/empty location falls back to massif instead of "România"
        res = build_trail_record(
            {"id": 99963, "tags": {"type": "route", "route": "hiking", "name": "Vârful Omu"}, "way_ids": [4]},
            {4: [(25.456, 45.445), (25.466, 45.448)]},
            dem,
        )
        self.assertIsNotNone(res)
        assert res is not None
        self.assertEqual(res[0]["location"], "Munții Bucegi")


if __name__ == "__main__":
    unittest.main()
