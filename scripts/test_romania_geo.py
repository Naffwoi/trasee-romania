#!/usr/bin/env python3
from __future__ import annotations

from pathlib import Path
import sys
import unittest

SCRIPTS_DIR = Path(__file__).resolve().parent
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

from romania_geo import (  # noqa: E402
    infer_romania_massif,
    is_foreign_trail,
    is_generic_trail_name,
    is_non_hiking_junk,
    is_pilgrimage_trail,
    is_polluted_location,
    normalize_trail_name,
    point_in_romania,
    route_in_romania,
)


class RomaniaGeoTests(unittest.TestCase):
    def test_border_polygon_handles_danube_cliffs_and_neighbors(self) -> None:
        # Romanian spots right on borders / Danube cliffs
        inside = [
            ("Ciucaru Mare", 44.610, 22.252),
            ("Pestera Ponicova", 44.6019, 22.2534),
            ("Sfanta Elena", 44.675, 21.695),
            ("Moldova Veche", 44.843, 21.365),
            ("Comandau", 45.711, 26.307),
            ("Tarna Mare", 48.092, 23.195),
            ("Varful Omu", 45.4457, 25.4563),
        ]
        for label, lat, lon in inside:
            with self.subTest(inside=label):
                self.assertTrue(point_in_romania(lat, lon), f"{label} should be inside RO")

        # Neighboring countries that previously leaked through coarse bbox
        outside = [
            ("Serbia Veliki Strbac", 44.600, 22.272),
            ("Serbia Golubac", 44.654, 21.668),
            ("Serbia Derdap", 44.570, 22.500),
            ("Serbia Gornjak", 44.275, 21.526),
            ("Hungary Gyula", 46.642, 21.331),
            ("Hungary Szeged", 46.168, 20.707),
            ("Hungary Geszt", 46.885, 21.575),
            ("Hungary Alfoldi", 47.322, 21.885),
            ("Hungary Demjen", 47.983, 20.439),
            ("Ukraine Bogdan", 48.040, 24.343),
            ("Ukraine Cheremosh", 47.822, 24.826),
            ("Ukraine Shlyakh Pynti", 48.135, 23.245),
            ("Bulgaria Botev", 43.792, 23.698),
            ("Bulgaria Tutrakan", 44.034, 26.653),
        ]
        for label, lat, lon in outside:
            with self.subTest(outside=label):
                self.assertFalse(point_in_romania(lat, lon), f"{label} should be outside RO")

    def test_is_foreign_trail_catches_neighbors_and_keeps_romanian_danubian(self) -> None:
        self.assertTrue(is_foreign_trail("Голубачка тврђава", [(44.654, 21.668)])[0])
        self.assertTrue(is_foreign_trail("Alföldi Kéktúra", [(47.322, 21.885)])[0])
        self.assertTrue(is_foreign_trail("European long distance path E8 - part Serbia", [(44.671, 22.529)])[0])
        self.assertFalse(is_foreign_trail("Comandău - Gyula", [(45.711, 26.307)])[0])
        self.assertFalse(is_foreign_trail("Peștera Ponicova", [(44.6019, 22.2534)])[0])
        self.assertFalse(
            is_foreign_trail("Traseul ecoturistic Ciucaru Mare – Cazanele Mari", [(44.610, 22.252)])[0]
        )

    def test_massif_and_location_pollution(self) -> None:
        self.assertIn("Bucegi", infer_romania_massif(45.41, 25.50))
        self.assertIn("Piatra Craiului", infer_romania_massif(45.52, 25.22))
        self.assertIn("Făgăraș", infer_romania_massif(45.60, 24.62))
        self.assertIn("Retezat", infer_romania_massif(45.36, 22.88))
        self.assertTrue(is_polluted_location("România"))
        self.assertTrue(is_polluted_location("DN57"))
        self.assertTrue(is_polluted_location("DJ763"))
        self.assertTrue(is_polluted_location("traseul TR"))
        self.assertFalse(is_polluted_location("Bușteni"))

    def test_pilgrimage_non_hiking_and_generic_names(self) -> None:
        self.assertTrue(is_pilgrimage_trail("Via Mariae M05-44 Mociu - Pogăceaua"))
        self.assertTrue(is_pilgrimage_trail("Mária-út, M01-38 (Piricse – Foieni)"))
        self.assertFalse(is_pilgrimage_trail("Bușteni – Cascada Urlătoarea"))

        self.assertTrue(is_non_hiking_junk("Medias Bike Marathon 100km", "Biking")[0])
        self.assertTrue(is_non_hiking_junk("centru spa", "Hiking")[0])
        self.assertTrue(is_non_hiking_junk("FOREST ROAD 2", "Hiking")[0])
        self.assertFalse(is_non_hiking_junk("Cabana Voina - Vârful Păpușa", "Hiking")[0])

        for g in (
            "Blue stripe",
            "yellow dot",
            "P+",
            "T1",
            "hike",
            "Traseu Albastru",
            "red triangle",
            "Traseu Traseu Albastru",
            "Red dot path",
            "Tourist path (green dot)",
            "Traseu Alb:Albastru:Alb (Bandă Albastră)",
        ):
            self.assertTrue(is_generic_trail_name(g), f"{g!r} should be generic")
        self.assertFalse(is_generic_trail_name("Bușteni – Cascada Urlătoarea"))
        self.assertFalse(is_generic_trail_name("Peștera Ialomiței"))

    def test_normalize_trail_name_cleans_abbreviations_languages_and_dashes(self) -> None:
        self.assertEqual(normalize_trail_name("varkove kilato"), "Belvedere Várkő")
        self.assertEqual(normalize_trail_name("Mohos Educational Trail"), "Traseu tematic Tinovul Mohoș")
        self.assertEqual(
            normalize_trail_name("Yellow path KČT - Sfânta Elena and its surroindings"),
            "Sfânta Elena și împrejurimi (Bandă Galbenă)",
        )
        self.assertEqual(
            normalize_trail_name("Lacul Lala Mare – Șaua Gajei (red dot)"),
            "Lacul Lala Mare – Șaua Gajei (Punct Roșu)",
        )
        self.assertEqual(
            normalize_trail_name("Csíkcsomortán-Kísérleti Állomás Kék kereszt (B+)"),
            "Csíkcsomortán-Kísérleti Állomás (Cruce Albastră)",
        )
        self.assertEqual(
            normalize_trail_name("V. Sâmbetei - L. Bâlea - P-na Baleia - Vf Moldoveanu - Dl. Căpâlna"),
            "Valea Sâmbetei – Lacul Bâlea – Poiana Baleia – Vf. Moldoveanu – Dealul Căpâlna",
        )
        self.assertEqual(
            normalize_trail_name("Refugiul Diana-Padina Popii-Vf. Padina Popii"),
            "Refugiul Diana – Padina Popii – Vf. Padina Popii",
        )
        # Preserve genuine hyphenated Romanian names
        self.assertEqual(
            normalize_trail_name("oraș Negrești-Oaș - Munții Iezer-Păpușa (dus-întors))"),
            "Oraș Negrești-Oaș – Munții Iezer-Păpușa (dus-întors)",
        )
        # Strip incomplete mid-word truncated tail cleanly
        self.assertEqual(
            normalize_trail_name("Poiana Mărului – Colonia Tomeasa (barajul Gura Ap..."),
            "Poiana Mărului",
        )


if __name__ == "__main__":
    unittest.main()
