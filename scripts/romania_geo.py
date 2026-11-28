#!/usr/bin/env python3
"""Accurate Romania border polygon, massif classifier, and trail quality filters (stdlib-only)."""

from __future__ import annotations

from functools import lru_cache
import json
from pathlib import Path
import re
from typing import Iterable, Sequence

try:
    from _geo_io import fold_diacritics, haversine_m
except ImportError:
    from scripts._geo_io import fold_diacritics, haversine_m

_BORDER_JSON = Path(__file__).resolve().parent / "data" / "romania_border.json"

_CYRILLIC_RE = re.compile(r"[\u0400-\u04FF]{2,}")

# Explicit foreign countries/routes/towns outside Romania (never match RO settlements like Comandau)
_FOREIGN_TEXT_RE = re.compile(
    r"\b("
    r"serbia|srbija|hungary|magyarorszag\w*|mo\.\s*-i|ukraine|bulgaria|"
    r"part\s+serbia|part\s+hungary|part\s+bulgaria|part\s+ukraine|"
    r"derdap|djerdap|vratna|beljanica|lepenski\s+vir|osipaonica|veliko\s+gradiste|"
    r"alfoldi\s+kektura|gyula|gyulavari|geszt|szeged|mindszent|nagylak|"
    r"oroshaza|mezokovacshaza|malyvadi|solymos|szo-ret|maros-parti|piricse|"
    r"batorliget|demjen|kristalyhid|menekulo|babamisa|rasput|"
    r"hungarian\s+blue|kek\s+belyegzo|maroshati"
    r")\b",
    re.I,
)

# Notice: Comandau (Covasna) has a route named "Comandau - Gyula" referring to a local spot/person;
# we guard against blocking trails clearly inside Romania unless points are outside RO.
_RO_EXPLICIT_EXCEPTION_RE = re.compile(r"\b(comandau|ponicova|ciucaru|sfanta\s+elena)\b", re.I)

_PILGRIMAGE_RE = re.compile(
    r"\b(via\s+mariae|maria[-\s]+ut|camino)\b",
    re.I,
)

_NON_HIKING_RE = re.compile(
    r"\b("
    r"bike|mtb|ciclo|biciclet\w*|cycling|velo|eurovelo|marathon|maraton|triatlon|"
    r"mbm\s*\d*|mbm\s+plus|centru\s+spa|wellness|forest\s+road(?:\s*\d+)?|"
    r"pomenada|promenada|european\s+long\s+distance|hosszutavu|"
    r"alfoldi\s+kektura"
    r")\b",
    re.I,
)

_GENERIC_NAME_RE = re.compile(
    r"^(?:"
    r"(?:traseu\s+)?(?:blue|red|yellow|green|white|black|orange)\s+"
    r"(?:stripe|band|dot|point|circle|triangle|cross|line|bar|trail|route|path|loop)"
    r"(?:\s+(?:path|trail|route))?(?:\s*\d+|\s*\([^)]*\))?"
    r"|(?:tourist|turist)\s+(?:path|trail|route)(?:\s*\([^)]*\))?"
    r"|(?:traseu\s+|traseul\s+)?(?:banda|cruce|punct|triunghi)\s+"
    r"(?:albastra|albastru|rosie|rosu|galbena|galben|verde)(?:\s*[a-z0-9]+)?"
    r"|(?:traseu|traseul|route|trail|path|drum|poteca)?\s*(?:nr\.?\s*)?\d+\s*[a-z]{0,3}"
    r"|[a-z]{1,4}\s*\d{0,3}"
    r"|(?:traseu\s+)?(?:traseu|traseul)\s+"
    r"(?:scurt|mediu|lung|albastru|rosu|galben|verde|principal|secundar|c\d+|rosu\s+s)"
    r"|traseu\s+[a-z]+:[a-z]+:[a-z]+(?:\s*\([^)]*\))?"
    r"|traseu\s+patrat\s+[a-z]+(?:\s*\([^)]*\))?"
    r"|(?:traseu\s+){2,}.*"
    r"|hike|tunel|forest\s+road(?:\s*\d+)?|centru\s+spa|panorama"
    r"|e\d+(?::.*)?"
    r")$",
    re.I,
)

_POLLUTED_LOCATION_RE = re.compile(
    r"\b(traseu|traseul|intersec\w*|dn\s*\d+|dj\s*\d+|dc\s*\d+|cp\s*\d+|circuit\w*|km\s*\d+)\b|^sub\s+",
    re.I,
)

# (Label, lat_min, lat_max, lon_min, lon_max, center_lat, center_lon)
_MASSIFS: tuple[tuple[str, float, float, float, float, float, float], ...] = (
    # Smaller / tightly bounded signature massifs first
    ("Munții Piatra Craiului", 45.44, 45.58, 25.15, 25.30, 45.52, 25.22),
    ("Masivul Postăvaru", 45.53, 45.64, 25.51, 25.63, 45.57, 25.57),
    ("Masivul Piatra Mare", 45.51, 45.62, 25.60, 25.73, 45.56, 25.65),
    ("Munții Bucegi", 45.32, 45.52, 25.38, 25.57, 45.44, 25.47),
    ("Munții Baiului", 45.30, 45.52, 25.55, 25.75, 45.41, 25.65),
    ("Munții Leaota", 45.22, 45.44, 25.20, 25.43, 45.33, 25.31),
    ("Munții Iezer-Păpușa", 45.38, 45.56, 24.92, 25.22, 45.48, 25.05),
    ("Munții Ciucaș", 45.45, 45.60, 25.84, 26.06, 45.52, 25.93),
    ("Masivul Cozia", 45.27, 45.37, 24.30, 24.42, 45.32, 24.34),
    ("Masivul Ceahlău", 46.90, 47.04, 25.88, 26.03, 46.96, 25.95),
    ("Munții Rarău-Giumalău", 47.40, 47.53, 25.40, 25.68, 47.45, 25.56),
    ("Munții Hășmaș (Cheile Bicazului)", 46.62, 46.88, 25.68, 25.92, 46.78, 25.81),
    ("Munții Perșani", 45.70, 46.08, 25.32, 25.60, 45.88, 25.46),
    # Medium / large Carpathian massifs
    ("Munții Făgăraș", 45.48, 45.72, 24.28, 25.25, 45.60, 24.75),
    ("Munții Retezat", 45.28, 45.46, 22.68, 23.08, 45.37, 22.88),
    ("Munții Parâng", 45.26, 45.46, 23.38, 23.78, 45.36, 23.56),
    ("Munții Lotrului", 45.42, 45.62, 23.72, 24.26, 45.52, 23.98),
    ("Munții Căpățânii", 45.14, 45.40, 23.75, 24.25, 45.28, 23.98),
    ("Munții Cindrel", 45.52, 45.75, 23.78, 24.22, 45.62, 23.96),
    ("Munții Șureanu", 45.45, 45.75, 23.22, 23.75, 45.58, 23.48),
    ("Munții Vâlcan", 45.18, 45.34, 22.95, 23.40, 45.27, 23.16),
    ("Munții Godeanu", 45.18, 45.38, 22.48, 22.82, 45.28, 22.65),
    ("Munții Țarcu", 45.25, 45.48, 22.35, 22.70, 45.36, 22.52),
    ("Munții Cernei", 44.88, 45.22, 22.40, 22.72, 45.05, 22.56),
    ("Munții Mehedinți", 44.85, 45.18, 22.42, 22.78, 45.00, 22.62),
    ("Munții Semenic", 45.08, 45.28, 21.95, 22.25, 45.18, 22.10),
    ("Munții Aninei (Cheile Nerei)", 44.82, 45.14, 21.68, 22.02, 44.96, 21.86),
    ("Munții Locvei (Clisura Dunării)", 44.58, 44.85, 21.55, 22.35, 44.70, 21.95),
    ("Munții Poiana Ruscă", 45.55, 45.85, 22.15, 22.85, 45.70, 22.45),
    ("Munții Rodnei", 47.45, 47.66, 24.45, 25.02, 47.55, 24.75),
    ("Munții Suhard", 47.34, 47.55, 25.00, 25.35, 47.44, 25.18),
    ("Munții Maramureșului", 47.62, 47.98, 24.30, 25.05, 47.80, 24.68),
    ("Munții Țibleș", 47.46, 47.60, 24.12, 24.42, 47.53, 24.26),
    ("Munții Gutâi", 47.62, 47.85, 23.62, 24.02, 47.72, 23.82),
    ("Munții Igniș", 47.66, 47.90, 23.42, 23.78, 47.76, 23.62),
    ("Munții Oaș", 47.88, 48.08, 23.10, 23.60, 47.98, 23.35),
    ("Munții Călimani", 47.00, 47.28, 24.95, 25.48, 47.13, 25.22),
    ("Munții Bârgăului", 47.18, 47.42, 24.65, 25.05, 47.30, 24.85),
    ("Munții Bistriței", 47.05, 47.36, 25.45, 25.85, 47.20, 25.65),
    ("Munții Stânișoarei", 47.05, 47.38, 25.85, 26.25, 47.20, 26.05),
    ("Munții Giurgeu", 46.68, 47.05, 25.42, 25.78, 46.86, 25.60),
    ("Munții Gurghiu", 46.62, 46.98, 25.05, 25.46, 46.78, 25.26),
    ("Munții Harghita", 46.15, 46.65, 25.45, 25.92, 46.42, 25.68),
    ("Munții Baraolt & Bodoc", 45.85, 46.18, 25.65, 26.05, 46.02, 25.85),
    ("Munții Ciucului", 46.22, 46.65, 25.88, 26.25, 46.44, 26.06),
    ("Munții Tarcău & Goșmanu", 46.50, 46.92, 26.00, 26.45, 46.70, 26.22),
    ("Munții Nemira", 46.12, 46.38, 26.22, 26.55, 46.25, 26.38),
    ("Munții Vrancei", 45.75, 46.15, 26.30, 26.80, 45.95, 26.55),
    ("Munții Întorsurii & Siriu", 45.45, 45.78, 25.95, 26.45, 45.62, 26.20),
    ("Munții Penteleu (Buzăului)", 45.42, 45.75, 26.25, 26.75, 45.58, 26.48),
    ("Obcinele Bucovinei", 47.48, 47.92, 25.20, 25.85, 47.68, 25.55),
    # Apuseni sub-massifs
    ("Munții Pădurea Craiului", 46.76, 47.05, 22.25, 22.65, 46.90, 22.48),
    ("Munții Vlădeasa", 46.64, 46.88, 22.60, 22.95, 46.76, 22.78),
    ("Munții Bihor", 46.38, 46.68, 22.52, 22.96, 46.54, 22.72),
    ("Munții Codru-Moma", 46.38, 46.65, 22.15, 22.52, 46.52, 22.34),
    ("Munții Gilău - Muntele Mare", 46.42, 46.82, 22.95, 23.52, 46.62, 23.24),
    ("Munții Trascău (Cheile Turzii)", 46.15, 46.60, 23.42, 23.82, 46.38, 23.62),
    ("Munții Metaliferi", 46.00, 46.36, 22.75, 23.48, 46.18, 23.12),
    ("Munții Zarandului", 46.05, 46.28, 21.70, 22.30, 46.16, 22.00),
    # Dobrogea
    ("Munții Măcin", 45.05, 45.32, 28.10, 28.45, 45.18, 28.28),
)


@lru_cache(maxsize=1)
def load_border_rings() -> tuple[tuple[tuple[float, float], ...], ...]:
    """Load precomputed OSM Romania national border rings as ((lon, lat), ...)."""
    if not _BORDER_JSON.exists():
        raise FileNotFoundError(f"Romania border file missing: {_BORDER_JSON}")
    payload = json.loads(_BORDER_JSON.read_text(encoding="utf-8"))
    rings: list[tuple[tuple[float, float], ...]] = []
    for ring in payload.get("rings") or []:
        pts = tuple((float(p[0]), float(p[1])) for p in ring)
        if len(pts) >= 3:
            rings.append(pts)
    return tuple(rings)


def _point_in_ring(lon: float, lat: float, ring: Sequence[tuple[float, float]]) -> bool:
    inside = False
    n = len(ring)
    j = n - 1
    for i in range(n):
        xi, yi = ring[i]
        xj, yj = ring[j]
        if ((yi > lat) != (yj > lat)) and (
            lon < (xj - xi) * (lat - yi) / ((yj - yi) if abs(yj - yi) > 1e-15 else 1e-15) + xi
        ):
            inside = not inside
        j = i
    return inside


def point_in_romania(lat: float, lon: float) -> bool:
    """Return True if (lat, lon) falls inside Romania's national border polygon."""
    if not (43.55 <= lat <= 48.30 and 20.20 <= lon <= 29.75):
        return False
    for ring in load_border_rings():
        if _point_in_ring(lon, lat, ring):
            return True
    return False


def route_in_romania(points: Sequence[tuple[float, float]]) -> bool:
    """Return True when the sampled route points (lat, lon) lie inside Romania.

    Samples up to 15 evenly spaced vertices (always including start, middle, end)
    and requires a strict majority (>= 50%) inside Romania so cross-border routes
    running mainly in Serbia/Hungary/Ukraine/Bulgaria are rejected while Romanian
    Danube bank trails (Ponicova, Ciucaru Mare) stay allowed.
    """
    if not points:
        return False
    n = len(points)
    if n <= 15:
        sample = list(points)
    else:
        idxs = sorted({int(round(i * (n - 1) / 14)) for i in range(15)})
        sample = [points[i] for i in idxs]
    inside = sum(1 for lat, lon in sample if point_in_romania(lat, lon))
    return inside >= max(1, (len(sample) + 1) // 2)


def is_polluted_location(location: str | None) -> bool:
    """Return True when location is missing, generic ('România'), or a road/trail phrase."""
    raw = str(location or "").strip()
    if not raw:
        return True
    folded = fold_diacritics(raw, normalize_whitespace=True)
    if folded in ("romania", "ro", "n/a", "-"):
        return True
    return bool(_POLLUTED_LOCATION_RE.search(folded))


def infer_romania_massif(lat: float, lon: float) -> str:
    """Infer Romanian mountain massif (or natural region) from (lat, lon)."""
    matches: list[tuple[float, str]] = []
    for label, lat_min, lat_max, lon_min, lon_max, clat, clon in _MASSIFS:
        if lat_min <= lat <= lat_max and lon_min <= lon <= lon_max:
            matches.append((haversine_m(lat, lon, clat, clon), label))
    if matches:
        matches.sort(key=lambda item: item[0])
        return matches[0][1]

    # Nearest massif within 28 km
    best_dist = float("inf")
    best_label = ""
    for label, _, _, _, _, clat, clon in _MASSIFS:
        d = haversine_m(lat, lon, clat, clon)
        if d < best_dist:
            best_dist = d
            best_label = label
    if best_dist <= 28_000.0 and best_label:
        return best_label

    # Regional fallbacks when in lowland hills/plateaus far from alpine massifs
    if lon >= 27.6 and lat <= 45.4:
        return "Dobrogea"
    if lat >= 47.45 and lon <= 24.5:
        return "Maramureș"
    if lat >= 47.25 and lon > 24.5:
        return "Bucovina"
    if lon >= 26.2 and lat >= 45.6:
        return "Moldova"
    if lon <= 22.4 and 45.3 <= lat <= 46.3:
        return "Banat"
    if lon <= 22.8 and lat < 45.3:
        return "Oltenia"
    if lat <= 45.45 and lon >= 24.0:
        return "Subcarpații / Muntenia"
    return "Transilvania"


def is_foreign_trail(
    name: str,
    points: Sequence[tuple[float, float]],
) -> tuple[bool, str]:
    """Return (is_foreign, reason) using script, country cues, and border geometry."""
    raw_name = str(name or "").strip()
    if _CYRILLIC_RE.search(raw_name):
        return True, "cyrillic_foreign_name"

    in_ro = route_in_romania(points) if points else False
    folded = fold_diacritics(raw_name, normalize_whitespace=True)

    if _FOREIGN_TEXT_RE.search(folded):
        # Allow true Romanian routes whose local name collides with a foreign word (e.g. Comandau - Gyula)
        if not (in_ro and _RO_EXPLICIT_EXCEPTION_RE.search(folded)):
            return True, "foreign_country_or_place_name"

    if points and not in_ro:
        return True, "outside_romania_border"

    return False, ""


def is_pilgrimage_trail(name: str) -> bool:
    """Return True for Via Mariae / Mária-út / Camino pilgrimage segments."""
    folded = fold_diacritics(str(name or ""), normalize_whitespace=True)
    return bool(_PILGRIMAGE_RE.search(folded))


def is_non_hiking_junk(name: str, category: str = "") -> tuple[bool, str]:
    """Return (is_non_hiking, reason) for MTB routes, bike races, spas, forest roads, etc."""
    cat = str(category or "").strip()
    if cat in ("Biking", "l96fibtf3sicyz2"):
        return True, "mtb_biking_category"
    folded = fold_diacritics(str(name or ""), normalize_whitespace=True)
    if _NON_HIKING_RE.search(folded):
        return True, "non_hiking_name"
    return False, ""


def is_generic_trail_name(name: str) -> bool:
    """Return True if trail name is only a marking symbol/color/code or too short to be meaningful."""
    raw = str(name or "").strip()
    if len(raw) <= 5:
        return True
    folded = fold_diacritics(raw, normalize_whitespace=True)
    return bool(_GENERIC_NAME_RE.match(folded))


_SPECIAL_NAME_REPLACEMENTS: tuple[tuple[re.Pattern[str], str], ...] = (
    (re.compile(r"^varkove\s+kilato$", re.I), "Belvedere Várkő"),
    (re.compile(r"^mohos\s+educational\s+trail$", re.I), "Traseu tematic Tinovul Mohoș"),
    (re.compile(r"^s[oó]szoros\s+tan[oö]sv[eé]ny$", re.I), "Traseu tematic Cheile Sării (Sószoros)"),
    (re.compile(r"^cserevir[aá]g\s+tan[oö]sv[eé]ny$", re.I), "Traseu tematic Cserevirág"),
    (
        re.compile(r"^yellow\s+path\s+kčt\s*[-–]\s*sf[aâ]nta\s+elena\s+and\s+its\s+surroindings$", re.I),
        "Sfânta Elena și împrejurimi (Bandă Galbenă)",
    ),
    (
        re.compile(r"^iezerul\s+mare\s+access\s+route\s+red\s+triangle$", re.I),
        "Acces Iezerul Mare (Triunghi Roșu)",
    ),
    (re.compile(r"^green\s+dot\s+sf\.?\s*elena$", re.I), "Sfânta Elena (Punct Verde)"),
    (re.compile(r"^blue\s+dot\s+sf\.?\s*elena$", re.I), "Sfânta Elena (Punct Albastru)"),
    (re.compile(r"^red\s+dot\s+sf\.?\s*elena$", re.I), "Sfânta Elena (Punct Roșu)"),
    (re.compile(r"^yellow\s+dot\s+sf\.?\s*elena$", re.I), "Sfânta Elena (Punct Galben)"),
)

_EN_MARKING_PARENS: tuple[tuple[str, str], ...] = (
    (r"\(\s*red\s+dot\s*\)", "Punct Roșu"),
    (r"\(\s*blue\s+dot\s*\)", "Punct Albastru"),
    (r"\(\s*yellow\s+dot\s*\)", "Punct Galben"),
    (r"\(\s*green\s+dot\s*\)", "Punct Verde"),
    (r"\(\s*red\s+stripe\s*\)", "Bandă Roșie"),
    (r"\(\s*blue\s+stripe\s*\)", "Bandă Albastră"),
    (r"\(\s*yellow\s+stripe\s*\)", "Bandă Galbenă"),
    (r"\(\s*green\s+stripe\s*\)", "Bandă Verde"),
    (r"\(\s*red\s+triangle\s*\)", "Triunghi Roșu"),
    (r"\(\s*blue\s+triangle\s*\)", "Triunghi Albastru"),
    (r"\(\s*yellow\s+triangle\s*\)", "Triunghi Galben"),
    (r"\(\s*green\s+triangle\s*\)", "Triunghi Verde"),
    (r"\(\s*red\s+cross\s*\)", "Cruce Roșie"),
    (r"\(\s*blue\s+cross\s*\)", "Cruce Albastră"),
    (r"\(\s*yellow\s+cross\s*\)", "Cruce Galbenă"),
    (r"\(\s*green\s+cross\s*\)", "Cruce Verde"),
    (r"\(\s*green\s+tourist\s+path\s*\)", "Bandă Verde"),
    (r"\(\s*red\s+tourist\s+path\s*\)", "Bandă Roșie"),
    (r"\(\s*blue\s+tourist\s+path\s*\)", "Bandă Albastră"),
    (r"\(\s*yellow\s+tourist\s+path\s*\)", "Bandă Galbenă"),
)

_HU_MARKINGS: tuple[tuple[str, str], ...] = (
    (r"\bk[eé]k\s+kereszt\s*(?:\(\s*B\+\s*\))?", "(Cruce Albastră)"),
    (r"\bpiros\s+kereszt\s*(?:\(\s*R\+\s*\))?", "(Cruce Roșie)"),
    (r"\bs[aá]rga\s+kereszt\s*(?:\(\s*Y\+\s*\))?", "(Cruce Galbenă)"),
    (r"\bz[oö]ld\s+kereszt\s*(?:\(\s*G\+\s*\))?", "(Cruce Verde)"),
    (r"\bpiros\s+pont\s*(?:\(\s*RO\s*\))?", "(Punct Roșu)"),
    (r"\bk[eé]k\s+pont\s*(?:\(\s*BO\s*\))?", "(Punct Albastru)"),
    (r"\btriunghi\s+ro[sș]u\s*\(\s*R3\s*\)", "(Triunghi Roșu)"),
)

_ROUTE_SEG_KEYWORDS = (
    r"(?:Vf\.|Vârful\b|Cabana\b|Refugiul\b|Poiana\b|Șaua\b|Saua\b|Lacul\b|Valea\b|Pârâul\b|"
    r"Muntele\b|Culmea\b|Creasta\b|Cascada\b|Peștera\b|Cheile\b|Traseul\b|traseul\b|"
    r"Padina\b|Curmătura\b|Salvamont\b|Hotel\b|Complex\b|Stațiunea\b|Schitul\b|Mănăstirea\b|"
    r"DN\d+\b|DJ\d+\b|DC\d+\b)"
)


def normalize_trail_name(name: str) -> str:
    """Normalize trail title formatting, expand abbreviations, and translate foreign suffixes to Romanian."""
    s = re.sub(r"\s+", " ", str(name or "").strip())
    if not s:
        return s

    for pat, repl in _SPECIAL_NAME_REPLACEMENTS:
        if pat.match(s):
            return repl

    # Handle mid-word ellipsis truncation from 180-char cutoff cleanly before formatting
    if s.endswith("...") or s.endswith("…"):
        trimmed = s.rstrip(".…").strip()
        if " – " in trimmed or " - " in trimmed:
            parts = re.split(r"\s+[–-]\s+", trimmed)
            if len(parts) >= 2:
                parts = parts[:-1]
            s = " – ".join(parts).strip()
        else:
            s = re.sub(r"\s+\S*$", "", trimmed).strip()

    # Translate Hungarian marking codes & English parenthetical markings
    for pat_s, repl in _HU_MARKINGS:
        s = re.sub(pat_s, repl, s, flags=re.I)

    for pat_s, ro_label in _EN_MARKING_PARENS:
        if re.search(pat_s, s, flags=re.I):
            already = ro_label.lower() in s.lower()
            s = re.sub(pat_s, "" if already else f"({ro_label})", s, flags=re.I)

    # Expand cryptic Romanian geographic abbreviations (word-boundary safe)
    s = re.sub(r"\bV\.\s+(?=[A-ZĂÂÎȘȚ])", "Valea ", s)
    s = re.sub(r"\bL\.\s+(?=[A-ZĂÂÎȘȚ])", "Lacul ", s)
    s = re.sub(r"\bP-na\s+", "Poiana ", s)
    s = re.sub(r"\bMt-le\s+", "Muntele ", s)
    s = re.sub(r"\bM-[tț]ii\s+", "Munții ", s)
    s = re.sub(r"\bDl\.\s+", "Dealul ", s)
    s = re.sub(r"\bCab\.\s+", "Cabana ", s)
    s = re.sub(r"\bCasc\.\s+", "Cascada ", s)
    s = re.sub(r"\bIzv\.\s+", "Izvorul ", s)
    s = re.sub(r"\bCabana M\.\s+(Ro[sș]u)\b", r"Cabana Muntele \1", s)
    s = re.sub(r"\bVf\s+(?=[A-ZĂÂÎȘȚ])", "Vf. ", s)
    s = re.sub(r"\bVf\.([A-ZĂÂÎȘȚ])", r"Vf. \1", s)

    # Normalize route dash separators without touching hyphenated place names (Iezer-Păpușa, Negrești-Oaș, dus-întors)
    s = re.sub(r"\s*->\s*", " – ", s)
    s = re.sub(r"(\S)\s+-(?=[A-ZĂÂÎȘȚ0-9])", r"\1 – ", s)
    s = re.sub(r"(?<=[a-zăâîșțA-ZĂÂÎȘȚ0-9])-\s+(\S)", r" – \1", s)
    s = re.sub(rf"(?<![\s-])-(?={_ROUTE_SEG_KEYWORDS})", " – ", s)
    s = re.sub(r"(?<=\b(?:BA|BR|BG|BV|CA|CR|CG|PA|PR|PG|TA|TR|TG))-(?=[A-ZĂÂÎȘȚ])", " – ", s)
    s = re.sub(r"\s+[–-]\s+", " – ", s)

    # Fix unmatched trailing parentheses and whitespace
    while s.count(")") > s.count("(") and s.endswith(")"):
        s = s[:-1].rstrip()
    if s.count("(") > s.count(")"):
        # If truncation left an unclosed parenthetical at the end, strip it cleanly
        last_open = s.rfind("(")
        if last_open > 0 and ")" not in s[last_open:]:
            s = s[:last_open].rstrip(" –-").strip()

    s = re.sub(r"\s+", " ", s).strip()
    if s:
        s = s[0].upper() + s[1:]
    return s
