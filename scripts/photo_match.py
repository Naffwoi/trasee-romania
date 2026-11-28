"""Destination matching and photo candidate acceptance rules (P-1 & P-2)."""

from __future__ import annotations

from datetime import datetime, timezone
import functools
import html
import json
import math
from pathlib import Path
import re
from typing import Any, NamedTuple

try:
    from _geo_io import EARTH_RADIUS_M, fold_diacritics, haversine_m
except ImportError:
    from scripts._geo_io import EARTH_RADIUS_M, fold_diacritics, haversine_m

RO_LAT_MIN = 43.4
RO_LAT_MAX = 48.5
RO_LON_MIN = 20.0
RO_LON_MAX = 30.0

GENERIC_PLACE_STOPWORDS: frozenset[str] = frozenset(
    {
        "varf",
        "varful",
        "vf",
        "valea",
        "vale",
        "lacul",
        "lac",
        "cascada",
        "cheile",
        "chei",
        "cabana",
        "cab",
        "refugiu",
        "refugiul",
        "muntii",
        "muntele",
        "saua",
        "sa",
        "traseu",
        "traseul",
        "poteca",
        "drum",
        "drumul",
        "pasul",
        "pas",
        "curmatura",
        "culmea",
        "creasta",
        "munte",
        "romania",
        "din",
        "sub",
        "spre",
        "langa",
        "intre",
        "prin",
        "catre",
        "peste",
        "dupa",
        "fara",
        "pentru",
        "sau",
        "ori",
        "pestera",
        "pesterii",
        "grota",
        "izbuc",
        "izbucul",
        "via",
        "ferrata",
        "circuit",
        "circuitul",
        "legatura",
        "acces",
        "complex",
        "complexul",
        "statiunea",
        "intersectie",
    }
)

DISTANCE_THRESHOLDS_M: dict[str, float] = {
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
}

AI_MARKERS: tuple[str, ...] = (
    "pd-algorithm",
    "ai-generated",
    "ai generated",
    "midjourney",
    "stable diffusion",
    "dall-e",
    "dalle",
)

_CYRILLIC_RE = re.compile(r"[\u0400-\u04FF]")
_FOREIGN_PLACE_WORDS: frozenset[str] = frozenset(
    {
        "budapest",
        "hungary",
        "hungarian",
        "alfoldi",
        "kektura",
        "gyulavari",
        "geszten",
        "serbia",
        "derdap",
        "djerdap",
        "ukraine",
        "zakarpattia",
        "south africa",
        "colombia",
        "louvre",
        "paris",
        "malaysia",
        "new jersey",
        "congo",
        "hindi",
        "lleida",
        "gera",
        "belgium",
        "argentina",
        "nepal",
        "alps",
        "tatra",
        "tatras",
        "dolomites",
        "switzerland",
        "austria",
        "slovakia",
        "poland",
        "tahoe",
        "california",
        "colorado",
        "yosemite",
        "canada",
        "norway",
        "scotland",
        "england",
        "australia",
        "france",
        "germany",
        "italy",
        "england",
        "uk",
        "manchester",
        "st helens",
        "lancashire",
        "wales",
        "portugal",
        "portugalia",
        "spain",
        "spania",
        "brazil",
        "bulgaria",
        "greece",
        "croatia",
        "slovenia",
        "republic of moldova",
        "republica moldova",
        "chisinau",
        "marcauti",
        "pitusca",
        "briceni",
        "orhei",
        "soroca",
        "tiraspol",
    }
)
_EXCLUDED_SUBJECT_RE = re.compile(
    r"(?<![a-z0-9])("
    r"sarmale|pizza|cabernet|sauvignon|donburi|mayo|kitchen|mancare|ciorba|wine|"
    r"cimitir|cemetery|kripta|crypt|mormant|grave|straulesti|"
    r"hospital|spital|embolization|radiology|kidney|"
    r"bus[\s_]+station|autogara|railway[\s_]+station|locomotiv\w*|raliu\w*|rally|"
    r"motorsport\w*|motorcycle\w*|motocross|enduro|dirt[\s_]+bike|off[\s_-]?road|"
    r"tesla[\s_]+model|electric[\s_]+car|electric[\s_]+vehicle|automobile\w*|sedan|suv|hatchback|license[\s_]+plate|"
    r"airways|embraer|airport|aircraft|tram|tunnel|highway|asphalt|traffic|cars|drive|"
    r"dn\s*\d+[a-z]?|dj\s*\d+[a-z]?|dc\s*\d+[a-z]?|roadside|snowbank|parcare|parking|"
    r"gas[\s_]+station|petrol[\s_]+station|benzinarie|peco|"
    r"pylon\w*|power[\s_-]+line\w*|electrical[\s_]+tower\w*|high[\s_]+voltage|"
    r"cooling[\s_]+tower\w*|power[\s_]+plant|smokestack\w*|termocentrala|"
    r"memorial[\s_]+plaque|plaque|placut[aă]|epitaph|inscription|commemorative|monuments[\s_]+and[\s_]+memorials|"
    r"election\w*|official[\s_]+results|referendum|parliament\w*|alegeri|infographic|"
    r"bad[\s_]+file[\s_]+names|"
    r"resort|black[\s_]+and[\s_]+white[\s_]+photographs|black[\s_&]+and[\s_&]+white|alb[\s_-]+negru|sepia|monochrome|sunbath\w*|beaches[\s_]+at|"
    r"warning[\s_]+sign\w*|traffic[\s_]+sign\w*|road[\s_]+sign\w*|street[\s_]+sign\w*|trail[\s_]+sign\w*|trail[\s_]+map\w*|hiking[\s_]+map\w*|maps[\s_]+of|"
    r"indicat(?:or|oare)|fingerpost\w*|podul[\s_]+de[\s_]+fonta|wooden[\s_]+pavilion|electromures|rockstadt|"
    r"ro[\s_]+bv[\s_]+petocile(?:\s*\d+)?|petocile|campervan\w*|motorhome\w*|parking[\s_]+lot|hairpin\w*|switchback\w*|"
    r"trolleybus\w*|bus(?:es)?|hidrocentral[aă]|hydroelectric|lacul[\s_]+de[\s_]+evacuare|replanting|"
    r"villa|cannon\w*|artillery|01asd|sommerresidenz|museum|muzeu\w*|backyard|bulevardul|"
    r"man\.turnu[\s_]+2021|chilii[\s_]+20181002|szentegyhaza[\s_]+gyongye|taverna|"
    r"zlatna[\s_]+panorama|lunca[\s_]+bradului|fagaras[\s_]+cetate[\s_]+07|"
    r"train[\s_]+station|gara[\s_]+cfr|railway[\s_]+track\w*|noaptea|portile[\s_]+din|wooden[\s_]+gate|"
    r"conferinta[\s_]+de[\s_]+presa|press[\s_]+conference|partid\w*|politician\w*|constantin[\s_]+nita|"
    r"varsanufie|bishop|episcop\w*|clergy|realizatorii|matinal|radio|studio|releul?|telecom[\s_]+tower|"
    r"paraglider\w*|paragliding|parapanta|carpathian[\s_]+shepherd[\s_]+dog|meadow[\s_]+rain|fenomene[\s_]+in[\s_]+zapada|"
    r"vykal\w*|feces|excrement\w*|dung|scat|balega|"
    r"camin(?:ul)?[\s_]+cultural|primari[ae]|town[\s_]+hall|city[\s_]+hall|scoal[ae]|school|gradinit[ae]|"
    r"mina[\s_]+de[\s_]+sare|salina|salt[\s_]+mine|sculptur\w*|statuie|statue|basorelief|graffiti|"
    r"watermark|shutterstock|getty[\s_]+images|alamy|istock|dreamstime|crina[\s_]+miana|panoramio[\s_]+id[\s_]+2659768|tripandtravelblog|blogspot|"
    r"tiberiu[\s_]+a\.?[\s_]+kiss|ionel[\s_]+curcan|hotelalpin(?:\.ro)?|padurari?u[\s_]+adrian|susara[\s_]+river[\s_-]+panoramio|"
    r"pastrav\w*|pisztrang\w*|fish[\s_]+farm\w*|trout[\s_]+pond\w*|trout[\s_]+farm\w*|halasto\w*|iaz[\s_]+piscicol|"
    r"roata[\s_]+morii|watermill|"
    r"waterpark|water[\s_]+park|strand|swimming[\s_]+pool|bathers|aquapark|"
    r"water[-_\s]+lily|crocus|pulmonaria(?:\s+rubra)?|dianthus(?:\s+callizonus)?|amanita|mushroom|ciuperc\w*|butterfly|butterflies|flutur\w*|insect\w*|beetle|"
    r"lizard\w*|soparl[aă]\w*|lacerta|podarcis|zootoca|"
    r"inaturalist\w*|lepidoptera|nymphalidae|papilionidae|pieridae|satyrinae|moth|moths|"
    r"evergestis|pyralidae|crambidae|geometridae|noctuidae|erebidae|tortricidae|sphingidae|"
    r"lycaenidae|hesperiidae|cerambycidae|carabidae|curculionidae|coccinellidae|"
    r"arthropod\w*|arachnid\w*|coleoptera|diptera|hymenoptera|odonata|orthoptera|hemiptera|"
    r"aves|passeriformes|anthus|salamandra|amphibia|reptilia|fauna[\s_]+of|birds[\s_]+of|"
    r"fungi|lichen\w*|bryophyt\w*|"
    r"fleurs|flori|flower|flowers|blossom|seed[\s_]+pod\w*|flora(?:\s+of)?|plants|unidentified[\s_]+plants|"
    r"botan(?:y|ical)|asteraceae|primula|gentiana|lens[\s_]+flares|"
    r"spider|pinus|needles|goat|goats|sheep|cow|cows|crow|cioara|"
    r"elderly[\s_]+woman|portrait|portraits|selfie|wedding|concert|football|tennis|"
    r"signpost\w*|information[\s_]+sign|village[\s_]+museum|muzeul[\s_]+satului|"
    r"hostel|roundabout|stores|night[\s_]+city|shopping|mall|crown"
    r")(?![a-z0-9])"
)
_GENERIC_NONPLACE_STEM_RE = re.compile(
    r"^(?:"
    r"(?:autumn|spring|summer|winter|fall)(?:is)?here|"
    r"(?:autumn|spring|summer|winter|fall|nature|forest|trees|sky|clouds|sunset|sunrise|waterfall|cascade|brook|stream|untitled|dscn?|img|pict?|photo|image)"
    r")[\s_-]*(?:\d+)?$"
)
_BLOCKED_EXACT_TITLES: frozenset[str] = frozenset(
    {
        "file:lake and wooden pavilion in baile tusnad, romania (april 2026).jpg",
        "file:cheile sugaului 06.jpg",
        "file:cheile sugaului 03.jpg",
        "file:rezervatia scaunul rotund - borsec-pestera de gheata 03.jpg",
        "file:turnu rosu 2018 (2).jpg",
        "file:lunca bradului - panoramio - paulnasca (2).jpg",
        "file:electromures - panoramio - paulnasca.jpg",
        "file:baile herculane 2018 (13).jpg",
        "file:bicaz gorge (red lake), romania.jpg",
        "file:river forest landscape romania. the keys of the bicaz photo from 2024.jpg",
        "file:lacul rosu.jpg",
        "file:cheile sugaului 04.jpg",
        "file:cheile sugaului 09.jpg",
        "file:ro bv petocile 158.jpg",
        "file:ro ag nucsoara valea rea.jpg",
        "file:boga rocks clouds 02.jpg",
        "file:gory fogaraskie (fagaras mountains) 40.jpg",
        "file:calimanesti 2018 (12).jpg",
        "file:gipfel des varful la om.jpg",
        "file:bigar village.jpg",
        "file:llac balea.jpg",
        "file:balea lake, fagaras mountains, romania (48677752623).jpg",
        "file:turnu rosu 2018 (6).jpg",
        "file:autumn in sinaia (54949582268).jpg",
        "file:cabane in zona padis - panoramio.jpg",
        "file:gory fogaraskie (fagaras mountains) 36.jpg",
        "file:manastirea turnu train station 2021-07.jpg",
        "file:cheile turzii (2).jpg",
        "file:cheile turzii (3).jpg",
        "file:turda gorges (3959701283).jpg",
        "file:turda gorges (3960415148).jpg",
        "file:turda gorges (3960416412).jpg",
        "file:carpathian shepherd dog, camping glavoi, apuseni mountains, carpathian mountains, romania (2023-08-16).jpg",
        "file:predeal pass.jpg",
        "file:portile din balan harghita,hasmas 03.jpg",
        "file:campulung noaptea (3).jpg",
        "file:varasoaia meadow rain 02.jpg",
        "file:releul - panoramio.jpg",
        "file:spring landscape - route from village carbunari to the hell's lake - panoramio (1).jpg",
        "file:broken bridge over the nera river.jpg",
        "file:cheia prahova (242373897).jpeg",
        "file:munte in borsa.jpg",
        "file:fagaras mountains rocks (168890467).jpeg",
        "file:anina - panoramio.jpg",
        "file:articulated trolleybus in \"valea cetatii\" district of brasov, romania - 14 april 2025.jpg",
        "file:bran-market-cannon (part of the traian mosoiu memorial)-01asd.jpg",
        "file:bran-turcul (river)-01asd.jpg",
        "file:hidrocentrala si lacul de evacuare de la maneciu.jpg",
        "file:villa redford in cheia - panoramio.jpg",
        "file:man.turnu 2021 03.jpg",
        "file:racadau river 2.jpg",
        "file:ro.sv.campulung moldovenesc - muntii rarau, vedere de pe transrarau - may 2026 - 01.jpg",
        "file:chilii 20181002 123913 22.jpg",
        "file:szentegyhaza gyongye - panoramio.jpg",
        "file:dianthus callizonus 6.jpg",
        "file:b.olanesti -cheia 2017 (7).jpg",
        "file:trasa transfogarska - panoramio (1).jpg",
        "file:ceahlaul in ceata - panoramio.jpg",
        "file:lacul iezer - rodnei.jpg",
        "file:lacu rosu.jpg",
        "file:manastirea piatra taieturii (4).jpg",
        "file:traseu spre ochiul beiului - panoramio.jpg",
        "file:p1172189 4k sm.jpg",
        "file:varsanufie gogescu (1).jpg",
        "file:varsanufie gogescu (2).jpg",
        "file:brukenthal’sche sommerresidenz museum-06.jpg",
        "file:brukenthal'sche sommerresidenz museum-06.jpg",
        "file:backyard (168629467).jpeg",
        "file:fagaras cetate 07.jpg",
        "file:zlatna panorama.jpg",
        "file:lunca bradului - panoramio - paulnasca (5).jpg",
        "file:ciucas mountains 18.jpg",
        "file:hill in romania.jpg",
    }
)
_BINOMIAL_INAT_TITLE_RE = re.compile(
    r"^(?:File:)?[A-Z][a-z]{2,}[\s_]+[a-z]{3,}[\s_]+(?:kz\d+|\(\d{5,}\)|\d{5,})(?:[\s_]+\(\d+\))?\.[a-z0-9]+$"
)
_LANDMARK_SYNONYMS: dict[str, tuple[str, ...]] = {
    "cheile varghisului": ("Vargyas-szoros", "Varghis Gorge", "Varghis Gorges"),
    "cheile turzii": ("Tordai-hasadék", "Turda Gorges"),
    "lacu rosu": ("Gyilkos-tó", "Lacu Roșu"),
    "lacul rosu": ("Gyilkos-tó", "Lacu Roșu"),
    "suhardu mic": ("Kis-Cohárd", "Suhardu Mic"),
    "vf suhardu mic": ("Kis-Cohárd", "Suhardu Mic"),
    "cheile bicazului": ("Békás-szoros", "Bicaz Gorge"),
    "grota cu hamace": ("Șuncuiuș", "Defileul Crișului Repede", "Peștera Unguru Mare"),
    "pestera cu cristale din mina farcu": ("Peștera Farcu", "Mina Farcu", "Peștera cu Cristale"),
    "pestera farcu": ("Peștera cu Cristale din Mina Farcu", "Mina Farcu"),
    "cheile cutilor": ("Cheile Cuților", "Roșia Bihor"),
    "cheile lazurilor": ("Cheile Lazurilor", "Roșia Bihor"),
    "pietrele negre": ("Pietrele Negre", "Vârtop", "Piatra Grăitoare"),
    "cetatea dezna": ("Cetatea Dezna", "Castle Dezna"),
    "vadu crisului": ("Defileul Crișului Repede", "Cascada Vadu Crișului"),
    "grota sulfuroasa": ("Büdös-barlang", "Smelly cave of Torja", "Peștera Puturosu"),
    "pestera puturosu": ("Büdös-barlang", "Smelly cave of Torja", "Grota Sulfuroasă"),
}
_TOURIST_NATURE_KEYWORDS: tuple[str, ...] = (
    "munt",
    "varf",
    "lac",
    "cascad",
    "chei",
    "canion",
    "pester",
    "ghetar",
    "caban",
    "refug",
    "creast",
    "panoram",
    "peisaj",
    "belvedere",
    "stanc",
    "saua",
    "valea",
    "biserica",
    "manastir",
    "schit",
    "capela",
    "cetat",
    "castel",
    "mountain",
    "peak",
    "lake",
    "gorge",
    "waterfall",
    "cave",
    "monastery",
    "church",
    "chapel",
    "fortress",
    "castle",
    "ridge",
    "valley",
    "forest",
    "rezervat",
    "carpat",
    "bucegi",
    "fagaras",
    "retezat",
    "ceahlau",
    "ciucas",
    "postavar",
    "apuseni",
    "rodn",
    "rarau",
    "via ferrata",
    "ferrata",
)

_OBJECTIVE_RULES: tuple[tuple[int, str, re.Pattern[str]], ...] = (
    (1, "via_ferrata", re.compile(r"\bvia\s+ferrata\b", re.I)),
    (1, "waterfall", re.compile(r"\b(cascad[aăe]?\w*)\b", re.I)),
    (1, "gorge", re.compile(r"\b(cheil[eă]|chei|canion\w*|defileu\w*)\b", re.I)),
    (1, "lake", re.compile(r"\b(lacul|lacur\w*|iezerul|t[ăa]ul)\b", re.I)),
    (1, "cave", re.compile(r"\b(pe[șs]ter\w*|ghe[țt]ar\w*|avenul|grota|izbucul)\b", re.I)),
    (
        1,
        "rock_formation",
        re.compile(
            r"\b(sfinxul|babele|st[âa]nc[aă]\w*|pietrele|col[țt]ul|strunga|fereastra|poarta)\b",
            re.I,
        ),
    ),
    (
        2,
        "landmark",
        re.compile(
            r"\b(m[ăa]n[ăa]stirea|schitul|biserica|capela|cetatea|castelul|ruinele|crucea)\b",
            re.I,
        ),
    ),
    (3, "peak", re.compile(r"\b(v[âa]rful|varful|vf\.?|muntele|masivul|creasta|platoul)\b", re.I)),
    (3, "saddle", re.compile(r"\b([șs]aua|saua|curm[ăa]tura|pasul)\b", re.I)),
    (4, "viewpoint", re.compile(r"\b(belvedere|foi[șs]orul)\b", re.I)),
    (4, "cabin", re.compile(r"\b(cabana|refugiul)\b", re.I)),
    (4, "nature", re.compile(r"\b(poiana|valea|rezerva[țt]ia)\b", re.I)),
)
_OBJ_NOISE_RE = re.compile(
    r"(\([^)]*\)|\b(blue|red|yellow|green|black|orange|white)\s+(dot|stripe|cross|triangle|circle)\b|"
    r"\btraseul?\s+[a-z]{1,4}\b|\bintersec[țt]ie\s+cu\s+traseul?\b|\bDN\d+[A-Z]?\b|\bDJ\d+[A-Z]?\b)",
    re.I,
)
_OBJ_PREFIX_STRIP_RE = re.compile(
    r"^(sat|ora[șs]|comuna|cartier|acces(?:\s+(?:pe|la|spre))?|circuit(?:ul)?|"
    r"traseu(?:l)?(?:\s+(?:turistic|tematic|ecoturistic))?|potec[aă](?:\s+(?:tematic[aă]|ecoturistic[aă]))?|"
    r"tematic[aă]?|scurt[aă]tur[aă](?:\s+traseu)?|ocolire|belvedere(?:\s+(?:la|spre|catre))?|l[âa]ng[ăa]|sub|spre|din)\s+",
    re.I,
)

PEAK_MATCH_RADIUS_M = 120.0
LOOP_GAP_M = 150.0
_WORD_RE = re.compile(r"[a-z0-9]+")
_NC_ND_RE = re.compile(r"(?<![a-z])(nc|nd)(?![a-z])")
_CC0_RE = re.compile(r"(?<![a-z0-9])cc[- ]?0(?![a-z0-9])")
_CC_BY_RE = re.compile(r"(?<![a-z])cc[- ]?by(?:[- ]?sa)?(?![a-z])")
_PD_WORD_RE = re.compile(r"(?<![a-z])pd(?:m)?(?![a-z])")
_FLICKR_ATTRIB_RE = re.compile(r"^attribution(?:[- ]sharealike)?(?:\s+license)?$")


class MatchDecision(NamedTuple):
    decision: str
    reason: str
    dist_m: float | None = None


class _PeakEntry(NamedTuple):
    name: str
    lat: float
    lon: float
    ele: int | None
    kind: str  # "peak" | "saddle"


def _normalize_peak_kind(raw_kind: Any) -> str:
    kind = str(raw_kind or "peak").strip().lower()
    if kind in ("pass", "saddle"):
        return "saddle"
    return kind or "peak"


def _in_romania_bbox(lat: float, lon: float) -> bool:
    return (
        math.isfinite(lat)
        and math.isfinite(lon)
        and RO_LAT_MIN <= lat <= RO_LAT_MAX
        and RO_LON_MIN <= lon <= RO_LON_MAX
    )


class PeakIndex:
    """Grid-indexed peak/saddle catalog using 0.02-degree spatial cells."""

    CELL_DEG = 0.02

    def __init__(
        self,
        data: dict[str, Any] | list[dict[str, Any]] | None = None,
        cell_deg: float = 0.02,
    ) -> None:
        self.cell_deg = float(cell_deg)
        self._entries: list[_PeakEntry] = []
        self._cells: dict[tuple[int, int], list[_PeakEntry]] = {}
        if data is None:
            return
        if isinstance(data, dict):
            names = data.get("names") or []
            lats = data.get("lats") or []
            lons = data.get("lons") or []
            eles = data.get("eles") or []
            kinds = data.get("kinds") or []
            count = min(len(names), len(lats), len(lons))
            for idx in range(count):
                raw_ele = eles[idx] if idx < len(eles) else None
                raw_kind = kinds[idx] if idx < len(kinds) else "peak"
                self._add_entry(names[idx], lats[idx], lons[idx], raw_ele, raw_kind)
        elif isinstance(data, list):
            for item in data:
                if not isinstance(item, dict):
                    continue
                self._add_entry(
                    item.get("name"),
                    item.get("lat"),
                    item.get("lon"),
                    item.get("ele"),
                    item.get("kind", "peak"),
                )
        else:
            raise TypeError(f"Unsupported peaks data type: {type(data).__name__}")

    def _add_entry(
        self,
        raw_name: Any,
        raw_lat: Any,
        raw_lon: Any,
        raw_ele: Any,
        raw_kind: Any,
    ) -> None:
        name = str(raw_name or "").strip()
        if not name or raw_lat is None or raw_lon is None:
            return
        lat = float(raw_lat)
        lon = float(raw_lon)
        if not (math.isfinite(lat) and math.isfinite(lon)):
            return
        ele = int(round(float(raw_ele))) if raw_ele is not None else None
        entry = _PeakEntry(
            name=name,
            lat=lat,
            lon=lon,
            ele=ele,
            kind=_normalize_peak_kind(raw_kind),
        )
        self._entries.append(entry)
        cell = (math.floor(lat / self.cell_deg), math.floor(lon / self.cell_deg))
        self._cells.setdefault(cell, []).append(entry)

    def __len__(self) -> int:
        return len(self._entries)

    def query_cells(self, lat: float, lon: float, radius_m: float = PEAK_MATCH_RADIUS_M) -> list[_PeakEntry]:
        dlat_cells = max(1, math.ceil((radius_m / 111000.0) / self.cell_deg))
        cos_lat = max(0.1, math.cos(math.radians(lat)))
        dlon_cells = max(1, math.ceil((radius_m / (111000.0 * cos_lat)) / self.cell_deg))
        base_lat = math.floor(lat / self.cell_deg)
        base_lon = math.floor(lon / self.cell_deg)
        out: list[_PeakEntry] = []
        for ci in range(base_lat - dlat_cells, base_lat + dlat_cells + 1):
            for cj in range(base_lon - dlon_cells, base_lon + dlon_cells + 1):
                out.extend(self._cells.get((ci, cj), ()))
        return out


def decode_polyline(encoded: str, precision: int = 5) -> list[tuple[float, float]]:
    """Decode a Google-encoded polyline string into [(lat, lon), ...]."""
    if not encoded:
        return []
    scale = float(10**precision)
    points: list[tuple[float, float]] = []
    index = 0
    length = len(encoded)
    lat = 0
    lon = 0

    while index < length:
        for is_lon in (False, True):
            shift = 0
            result = 0
            while index < length:
                b = ord(encoded[index]) - 63
                index += 1
                result |= (b & 0x1F) << shift
                shift += 5
                if b < 0x20:
                    break
            else:
                # Truncated coordinate mid-stream; stop cleanly.
                return points
            delta = ~(result >> 1) if (result & 1) else (result >> 1)
            if is_lon:
                lon += delta
            else:
                lat += delta
        points.append((lat / scale, lon / scale))
    return points


def decode_trail_polyline(encoded: str) -> list[tuple[float, float]]:
    """Decode a trail polyline at precision 5, falling back to 6 if outside Romania."""
    cleaned = (encoded or "").strip()
    if not cleaned:
        return []
    pts5 = decode_polyline(cleaned, precision=5)
    if pts5 and _in_romania_bbox(pts5[0][0], pts5[0][1]):
        return pts5
    pts6 = decode_polyline(cleaned, precision=6)
    if pts6 and _in_romania_bbox(pts6[0][0], pts6[0][1]):
        return pts6
    return pts5


def load_peaks(path: Path | str | None = None) -> PeakIndex:
    """Load the peak/saddle catalog into a PeakIndex."""
    target = (
        Path(path)
        if path is not None
        else Path(__file__).resolve().parent.parent / "app" / "assets" / "data" / "romania_peaks_v1.json"
    )
    data = json.loads(target.read_text(encoding="utf-8"))
    return PeakIndex(data)


@functools.lru_cache(maxsize=1)
def _default_peaks() -> PeakIndex:
    return load_peaks()


def _coerce_peak_index(
    peaks: PeakIndex | dict[str, Any] | list[dict[str, Any]] | None,
) -> PeakIndex:
    if isinstance(peaks, PeakIndex):
        return peaks
    if peaks is not None:
        return PeakIndex(peaks)
    return _default_peaks()


def _extract_route_points(trail: dict[str, Any]) -> list[tuple[float, float]]:
    raw_pts = trail.get("route_points")
    if isinstance(raw_pts, (list, tuple)) and raw_pts:
        return [(float(p[0]), float(p[1])) for p in raw_pts]
    encoded = str(trail.get("polyline") or trail.get("encoded_polyline") or "")
    return decode_trail_polyline(encoded)


def _best_nearby_feature(
    route_points: list[tuple[float, float]],
    peak_index: PeakIndex,
    radius_m: float = PEAK_MATCH_RADIUS_M,
) -> tuple[_PeakEntry | None, float]:
    """Find highest-elevation peak <= radius_m from route, else highest saddle."""
    candidate_cells: set[tuple[int, int]] = set()
    cell_deg = peak_index.cell_deg
    dlat_cells = max(1, math.ceil((radius_m / 111000.0) / cell_deg))
    for lat, lon in route_points:
        cos_lat = max(0.1, math.cos(math.radians(lat)))
        dlon_cells = max(1, math.ceil((radius_m / (111000.0 * cos_lat)) / cell_deg))
        base_lat = math.floor(lat / cell_deg)
        base_lon = math.floor(lon / cell_deg)
        for di in range(-dlat_cells, dlat_cells + 1):
            for dj in range(-dlon_cells, dlon_cells + 1):
                candidate_cells.add((base_lat + di, base_lon + dj))

    candidates: list[_PeakEntry] = []
    for cell in candidate_cells:
        candidates.extend(peak_index._cells.get(cell, ()))

    best_peak: tuple[int, float, _PeakEntry] | None = None
    best_saddle: tuple[int, float, _PeakEntry] | None = None

    for entry in candidates:
        if not entry.name:
            continue
        min_dist = min(haversine_m(plat, plon, entry.lat, entry.lon) for plat, plon in route_points)
        if min_dist > radius_m:
            continue
        ele_key = entry.ele if entry.ele is not None else -10_000
        score = (ele_key, -min_dist)
        if entry.kind == "peak":
            if best_peak is None or score > (best_peak[0], best_peak[1]):
                best_peak = (ele_key, -min_dist, entry)
        elif entry.kind == "saddle":
            if best_saddle is None or score > (best_saddle[0], best_saddle[1]):
                best_saddle = (ele_key, -min_dist, entry)

    if best_peak is not None:
        return best_peak[2], -best_peak[1]
    if best_saddle is not None:
        return best_saddle[2], -best_saddle[1]
    return None, 0.0


def destination_for(
    trail: dict[str, Any],
    peaks: PeakIndex | dict[str, Any] | list[dict[str, Any]] | None = None,
) -> dict[str, Any]:
    """Select the representative destination point for a trail."""
    route_points = _extract_route_points(trail)
    peak_index = _coerce_peak_index(peaks)
    trail_id = str(trail.get("id") or trail.get("trail_id") or "").strip()
    trail_name = str(trail.get("name") or "").strip()

    if route_points:
        feature, _ = _best_nearby_feature(route_points, peak_index, PEAK_MATCH_RADIUS_M)
        if feature is not None:
            dest = {
                "name": feature.name,
                "lat": feature.lat,
                "lon": feature.lon,
                "ele": feature.ele,
                "kind": feature.kind,
                "trail_id": trail_id,
                "route_points": route_points,
            }
            dest["objectives"] = extract_trail_objectives(trail)
            return dest

        start = route_points[0]
        end = route_points[-1]
        if len(route_points) >= 2 and haversine_m(start[0], start[1], end[0], end[1]) <= LOOP_GAP_M:
            farthest = max(
                route_points,
                key=lambda pt: haversine_m(start[0], start[1], pt[0], pt[1]),
            )
            chosen_lat, chosen_lon = farthest
        else:
            chosen_lat, chosen_lon = end

        dest = {
            "name": trail_name,
            "lat": chosen_lat,
            "lon": chosen_lon,
            "ele": None,
            "kind": "end",
            "trail_id": trail_id,
            "route_points": route_points,
        }
        dest["objectives"] = extract_trail_objectives(trail)
        return dest

    dest = {
        "name": trail_name,
        "lat": float(trail.get("lat") or 0.0),
        "lon": float(trail.get("lon") or 0.0),
        "ele": None,
        "kind": "start",
        "trail_id": trail_id,
        "route_points": [],
    }
    dest["objectives"] = extract_trail_objectives(trail)
    return dest


def destination_key(dest: dict[str, Any]) -> str:
    """Return a deduplication cache key for a trail destination."""
    kind = _normalize_peak_kind(dest.get("kind"))
    name = str(dest.get("name") or "").strip()
    if kind in ("peak", "saddle") and name:
        return f"peak:{name}:{int(round(dest.get('ele') or 0))}"
    return f"trail:{dest.get('trail_id') or ''}"


def distinctive_tokens(name: str) -> set[str]:
    """Extract diacritics-folded distinctive tokens (len >= 3, excluding stopwords)."""
    folded = fold_diacritics(name or "")
    return {
        word
        for word in _WORD_RE.findall(folded)
        if len(word) >= 3 and word not in GENERIC_PLACE_STOPWORDS
    }


def distinctive_place_phrase(name: str) -> str:
    """Strip generic Romanian place prefixes/stopwords while preserving display form."""
    kept: list[str] = []
    for raw_part in (name or "").strip().split():
        cleaned = raw_part.strip(".,;:!?()[]{}")
        if not cleaned:
            continue
        folded_words = _WORD_RE.findall(fold_diacritics(cleaned))
        if not folded_words:
            continue
        if all(w in GENERIC_PLACE_STOPWORDS for w in folded_words):
            continue
        kept.append(cleaned)
    return " ".join(kept) if kept else (name or "").strip()


def has_distinctive_name_match(text: str, dest_name: str, trail_name: str = "") -> bool:
    """Whole-word diacritics-folded match on distinctive place tokens only."""
    target_tokens = distinctive_tokens(dest_name) | distinctive_tokens(trail_name)
    if not target_tokens:
        return False
    text_tokens = set(_WORD_RE.findall(fold_diacritics(text or "")))
    return bool(text_tokens & target_tokens)


def distance_to_route_m(
    lat: float,
    lon: float,
    route_points: list[tuple[float, float]],
) -> float:
    """Minimum point-to-segment distance in metres via local equirectangular projection."""
    if not route_points:
        return float("inf")
    if len(route_points) == 1:
        return haversine_m(lat, lon, route_points[0][0], route_points[0][1])

    m_per_deg_lat = math.radians(1.0) * EARTH_RADIUS_M
    m_per_deg_lon = m_per_deg_lat * math.cos(math.radians(lat))

    projected = [
        ((plon - lon) * m_per_deg_lon, (plat - lat) * m_per_deg_lat)
        for plat, plon in route_points
    ]

    min_dist = float("inf")
    for idx in range(len(projected) - 1):
        x1, y1 = projected[idx]
        x2, y2 = projected[idx + 1]
        dx = x2 - x1
        dy = y2 - y1
        seg_len_sq = dx * dx + dy * dy
        if seg_len_sq == 0.0:
            dist = math.hypot(x1, y1)
        else:
            t = max(0.0, min(1.0, -(x1 * dx + y1 * dy) / seg_len_sq))
            dist = math.hypot(x1 + t * dx, y1 + t * dy)
        if dist < min_dist:
            min_dist = dist
    return min_dist


def is_allowed_license(license_str: str | None) -> bool:
    """Check whether a license string is in the free commercial-friendly allowlist."""
    if not license_str:
        return False
    lower = str(license_str).strip().lower()
    if not lower:
        return False

    reject_markers = (
        "pd-algorithm",
        "all rights reserved",
        "fair use",
        "copyrighted",
        "noncommercial",
        "non-commercial",
        "noderiv",
        "no-deriv",
        "no deriv",
        "unknown",
    )
    if any(marker in lower for marker in reject_markers):
        return False
    if _NC_ND_RE.search(lower):
        return False

    if _CC0_RE.search(lower):
        return True
    if "public domain" in lower or "public-domain" in lower or _PD_WORD_RE.search(lower):
        return True
    if _CC_BY_RE.search(lower):
        return True
    if _FLICKR_ATTRIB_RE.match(lower):
        return True
    return False


def _iter_tag_values(raw: Any) -> list[str]:
    if isinstance(raw, (list, tuple, set)):
        return [str(v) for v in raw if v is not None]
    if isinstance(raw, str):
        return [raw]
    return []


def is_ai_candidate(candidate: dict[str, Any]) -> bool:
    """Return True if candidate carries AI-generation flags or markers."""
    if candidate.get("ai_generated") or candidate.get("is_ai"):
        return True

    text_parts = [
        str(candidate.get("title") or ""),
        str(candidate.get("description") or ""),
        str(candidate.get("license") or ""),
        str(candidate.get("license_short_name") or ""),
        str(candidate.get("credit") or ""),
        *_iter_tag_values(candidate.get("tags")),
        *_iter_tag_values(candidate.get("categories")),
    ]
    haystack = fold_diacritics(" ".join(text_parts))
    if any(marker in haystack for marker in AI_MARKERS):
        return True

    # Also treat an explicit standalone "ai" tag as AI-generated without false positives in prose.
    raw_tags = candidate.get("tags")
    if isinstance(raw_tags, (list, tuple, set)):
        for tag in raw_tags:
            if fold_diacritics(str(tag)).strip() == "ai":
                return True
    elif isinstance(raw_tags, str):
        for tag in re.split(r"[,;|]+", raw_tags):
            if fold_diacritics(tag).strip() == "ai":
                return True
    return False


def _excluded_title_tokens() -> tuple[str, ...]:
    try:
        from enrich_trail_photos_commons import EXCLUDED_TITLE_TOKENS
    except ImportError:
        from scripts.enrich_trail_photos_commons import EXCLUDED_TITLE_TOKENS
    return EXCLUDED_TITLE_TOKENS


def has_excluded_title_token(title: str) -> bool:
    """Check title against enrich_trail_photos_commons.EXCLUDED_TITLE_TOKENS."""
    cleaned = (title or "").strip()
    if not cleaned:
        return False
    lower = cleaned.lower()
    folded = fold_diacritics(cleaned)
    tokens = _excluded_title_tokens()
    return any(tok in lower or tok in folded for tok in tokens)


def _coerce_coord(val: Any) -> float | None:
    if val is None or isinstance(val, bool):
        return None
    if isinstance(val, str) and not val.strip():
        return None
    try:
        num = float(val)
    except (TypeError, ValueError):
        return None
    return num if math.isfinite(num) else None


def is_foreign_non_romania(text: str) -> bool:
    """Detect Cyrillic text or known non-Romanian place names/homonyms."""
    raw = str(text or "")
    if _CYRILLIC_RE.search(raw):
        return True
    folded = fold_diacritics(raw, normalize_whitespace=True)
    return any(
        re.search(r"(?<![a-z0-9])" + re.escape(term) + r"(?![a-z0-9])", folded)
        for term in _FOREIGN_PLACE_WORDS
    )


_HTML_TAG_RE = re.compile(r"<[^>]+>")
_YEAR_RE = re.compile(r"\b(19\d{2}|20[0-3]\d)\b")
_PANORAMIO_RE = re.compile(r"\bpanoramio\b", re.I)
_VIA_FERRATA_PREFIX_RE = re.compile(r"^\s*via\s+ferrata\s+", re.I)
_PEAK_PREFIX_RE = re.compile(r"^\s*(?:v[âa]rful|varful|vf\.?)\s+", re.I)


def _clean_title_stem(title: str) -> str:
    stem = str(title or "").strip()
    if stem.lower().startswith("file:"):
        stem = stem[5:]
    stem = re.sub(r"\.[a-z0-9]{2,5}$", "", stem, flags=re.I)
    stem = re.sub(r"\s*-\s*panoramio(?:\s*\(\d+\))?$", "", stem, flags=re.I)
    stem = re.sub(r"\s*\(\d+\)\s*$", "", stem)
    return fold_diacritics(stem, normalize_whitespace=True)


_CHURCH_CANDIDATE_RE = re.compile(
    r"(?<![a-z0-9])("
    r"church|churches|biseric\w*|bis\.?\s*lemn|manastir\w*|monaster\w*|chapel\w*|kapolna|"
    r"holzkirche|kirche|templom|schit(?:ul)?|catedral\w*|parish|parohia|ortodox\w*|catolic\w*"
    r")(?![a-z0-9])"
)
_CHURCH_TRAIL_RE = re.compile(
    r"\b(biseric\w*|manastir\w*|schit(?:ul)?|capel\w*|catedral\w*|church|monastery|chapel)\b",
    re.I,
)
_CAVE_CANDIDATE_RE = re.compile(
    r"(?<![a-z0-9])(pester\w*|grot[aă]|avenul|barlang|cave|caves)(?![a-z0-9])"
)
_CAVE_TRAIL_RE = re.compile(
    r"\b(pe[șs]ter\w*|pester\w*|grot[aă]|aven\w*|ghe[țt]ar\w*|ghetar\w*|izbuc\w*|cave)\b",
    re.I,
)
_PALACE_CANDIDATE_RE = re.compile(
    r"(?<![a-z0-9])("
    r"peles(?:[\s_]+castle)?|pelisor(?:[\s_]+castle)?|castelul[\s_]+peles|castelul[\s_]+pelisor|"
    r"bran[\s_]+castle|castelul[\s_]+bran|cantacuzino[\s_]+castle|castelul[\s_]+cantacuzino"
    r")(?![a-z0-9])"
)
_PALACE_TRAIL_RE = re.compile(
    r"\b(peles|pelisor|castel\w*|palat\w*|castle|palace|cantacuzino|bran)\b",
    re.I,
)
_SETTLEMENT_CONFLICT_RE = re.compile(
    r"(?<![a-z0-9])(viscri|richis|biertan|blaj|sighisoara|saschiz|rimetea)(?![a-z0-9])"
)


def is_excluded_subject(title: str, metadata_text: str = "") -> bool:
    """Reject non-scenery junk (food, cemeteries, hospitals, vehicles, roads, aquaculture, flora/macro) while keeping churches/castles."""
    combined = f"{title or ''} {metadata_text or ''}".strip()
    if not combined:
        return False
    if is_foreign_non_romania(combined):
        return True
    folded = fold_diacritics(combined, normalize_whitespace=True)
    folded_title = fold_diacritics(str(title or "").replace("_", " "), normalize_whitespace=True)
    if folded_title in _BLOCKED_EXACT_TITLES:
        return True
    if _EXCLUDED_SUBJECT_RE.search(folded):
        return True
    raw_title = str(title or "").strip()
    if raw_title and _BINOMIAL_INAT_TITLE_RE.match(raw_title):
        if not any(kw in folded for kw in _TOURIST_NATURE_KEYWORDS):
            return True
    stem = _clean_title_stem(title)
    if stem and _GENERIC_NONPLACE_STEM_RE.match(stem):
        folded_meta = fold_diacritics(metadata_text or "", normalize_whitespace=True)
        has_place_hint = bool(
            re.search(
                r"\b(cheile|cascada|pester\w*|lacul|varful|cetatea|manastirea|bucegi|fagaras|"
                r"retezat|apuseni|ciucas|ceahlau|piatra\s+craiului|rodn\w*|parang|maramures)\b",
                folded_meta,
            )
        )
        if not has_place_hint:
            return True
    return False


def landmark_search_queries(name: str, location: str = "") -> list[str]:
    """Generate ordered Wikimedia/Openverse search queries with Via Ferrata stripping & bilingual synonyms."""
    cleaned = " ".join(str(name or "").split()).strip()
    if not cleaned:
        return []
    candidates: list[str] = []
    stripped_vf = _VIA_FERRATA_PREFIX_RE.sub("", cleaned).strip()
    if stripped_vf and stripped_vf.lower() != cleaned.lower():
        candidates.append(stripped_vf)
    candidates.append(cleaned)

    stripped_peak = _PEAK_PREFIX_RE.sub("", stripped_vf or cleaned).strip()
    if stripped_peak and stripped_peak.lower() != (stripped_vf or cleaned).lower():
        if len(stripped_peak.split()) >= 2:
            candidates.append(stripped_peak)
        if location and location.strip():
            loc_clean = re.sub(r"\([^)]*\)", "", location).strip()
            if loc_clean:
                candidates.append(f"{stripped_peak} {loc_clean}")
        candidates.append(f"Vârful {stripped_peak}")
        if len(stripped_peak.split()) == 1:
            candidates.append(stripped_peak)

    folded_base = fold_diacritics(stripped_vf or cleaned, normalize_whitespace=True)
    for key, syns in _LANDMARK_SYNONYMS.items():
        if key == folded_base or key in folded_base:
            candidates.extend(syns)

    folded_vf = fold_diacritics(stripped_vf or cleaned)
    if folded_vf and folded_vf.lower() != (stripped_vf or cleaned).lower():
        candidates.append(folded_vf)

    seen: set[str] = set()
    out: list[str] = []
    for item in candidates:
        norm = " ".join(str(item).split()).strip()
        low = norm.lower()
        if norm and low not in seen:
            seen.add(low)
            out.append(norm)
    return out


def extract_captured_at(candidate: dict[str, Any]) -> str:
    """Normalize capture/upload timestamp string from candidate metadata."""
    for key in ("captured_at", "date_taken", "created_at", "date_upload", "timestamp"):
        raw = candidate.get(key)
        if raw is None or isinstance(raw, bool):
            continue
        if isinstance(raw, (int, float)):
            val = float(raw)
            if math.isfinite(val) and val > 0:
                sec = val / 1000.0 if val > 1e11 else val
                try:
                    return datetime.fromtimestamp(sec, tz=timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
                except (OverflowError, OSError, ValueError):
                    continue
            continue
        text = html.unescape(str(raw)).replace("\xa0", " ")
        text = " ".join(_HTML_TAG_RE.sub(" ", text).split()).strip()
        if not text or text.startswith("0000"):
            continue
        if text.isdigit():
            val = float(text)
            if val > 0:
                sec = val / 1000.0 if val > 1e11 else val
                try:
                    return datetime.fromtimestamp(sec, tz=timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
                except (OverflowError, OSError, ValueError):
                    pass
        return text
    return ""


def extract_captured_year(candidate: dict[str, Any]) -> int | None:
    """Extract 4-digit capture year (1900..2030) from candidate metadata."""
    raw_year = candidate.get("captured_year")
    if raw_year is not None and not isinstance(raw_year, bool):
        try:
            y = int(raw_year)
            if 1900 <= y <= 2030:
                return y
        except (TypeError, ValueError):
            pass
    captured = extract_captured_at(candidate)
    if captured:
        m = _YEAR_RE.search(captured)
        if m:
            y = int(m.group(1))
            if 1900 <= y <= 2030:
                return y
    return None


def is_generic_locality_panoramio(candidate: dict[str, Any]) -> bool:
    """Return True for Panoramio files titled only '<Locality> [PostalCode], Romania' without nature/landmark context."""
    if not is_panoramio_candidate(candidate):
        return False
    stem = _clean_title_stem(str(candidate.get("title") or ""))
    if any(kw in stem for kw in _TOURIST_NATURE_KEYWORDS):
        return False
    meta_parts = [
        str(candidate.get("description") or ""),
        *_iter_tag_values(candidate.get("categories")),
        *_iter_tag_values(candidate.get("tags")),
    ]
    folded_meta = fold_diacritics(" ".join(meta_parts), normalize_whitespace=True)
    nature_or_park_re = re.compile(
        r"\b(mountains?|muntii|muntele|gorges?|cheil[ea]|caves?|pester\w*|lakes?|lacul|"
        r"waterfalls?|cascad\w*|peaks?|varf\w*|castles?|castel\w*|fortress\w*|cetat\w*|"
        r"monaster\w*|manastir\w*|natural\s+park|national\s+park|rezervat\w*|ridge|creast\w*)\b"
    )
    if nature_or_park_re.search(folded_meta):
        return False
    return True


def is_panoramio_candidate(candidate: dict[str, Any]) -> bool:
    """Return True if candidate originates from the archived Panoramio import."""
    parts = [
        str(candidate.get("title") or ""),
        str(candidate.get("author_url") or ""),
        str(candidate.get("source_url") or ""),
        *_iter_tag_values(candidate.get("categories")),
    ]
    return bool(_PANORAMIO_RE.search(" ".join(parts)))


def extract_trail_objectives(trail: dict[str, Any]) -> list[dict[str, Any]]:
    """Extract ordered tourist objectives (waterfalls, caves, lakes, churches, peaks, cabins) from trail metadata."""
    raw_sources = [str(trail.get("name") or "")]
    waypoints = trail.get("waypoints")
    if isinstance(waypoints, (list, tuple)):
        raw_sources.extend(str(w) for w in waypoints if w)

    found: list[tuple[int, int, dict[str, Any]]] = []
    seen_folded: set[str] = set()
    order_idx = 0

    for source_text in raw_sources:
        segments = re.split(r"\s+(?:-|–|—|->|→)\s+|[,;]+", source_text)
        for raw_seg in segments:
            cleaned = _OBJ_NOISE_RE.sub(" ", raw_seg)
            cleaned = " ".join(cleaned.split()).strip(" -–—.,;:!?")
            while True:
                next_cleaned = _OBJ_PREFIX_STRIP_RE.sub("", cleaned).strip()
                if next_cleaned == cleaned:
                    break
                cleaned = next_cleaned
            if not cleaned or len(cleaned) < 3:
                continue
            folded_seg = fold_diacritics(cleaned, normalize_whitespace=True)
            if folded_seg in seen_folded:
                continue
            for priority, kind, pattern in _OBJECTIVE_RULES:
                if pattern.search(cleaned):
                    tokens = sorted(distinctive_tokens(cleaned))
                    if not tokens:
                        continue
                    seen_folded.add(folded_seg)
                    found.append(
                        (
                            priority,
                            order_idx,
                            {
                                "name": cleaned,
                                "kind": kind,
                                "priority": priority,
                                "distinctive": tokens,
                            },
                        )
                    )
                    order_idx += 1
                    # Also extract the underlying landmark inside "Via Ferrata <Landmark>" (e.g. Cetatea Dezna, Cheile Cuților)
                    if kind == "via_ferrata":
                        inner = _VIA_FERRATA_PREFIX_RE.sub("", cleaned).strip()
                        folded_inner = fold_diacritics(inner, normalize_whitespace=True)
                        if inner and len(inner) >= 3 and folded_inner not in seen_folded:
                            for p2, k2, pat2 in _OBJECTIVE_RULES:
                                if k2 == "via_ferrata":
                                    continue
                                if pat2.search(inner):
                                    t2 = sorted(distinctive_tokens(inner))
                                    if t2:
                                        seen_folded.add(folded_inner)
                                        found.append(
                                            (
                                                p2,
                                                order_idx,
                                                {
                                                    "name": inner,
                                                    "kind": k2,
                                                    "priority": p2,
                                                    "distinctive": t2,
                                                },
                                            )
                                        )
                                        order_idx += 1
                                    break
                    break

    raw_landmarks = trail.get("landmarks") or ()
    if isinstance(raw_landmarks, (list, tuple)):
        for lm in raw_landmarks:
            if not isinstance(lm, dict):
                continue
            lm_name = str(lm.get("name") or "").strip()
            if not lm_name:
                continue
            folded_lm = fold_diacritics(lm_name, normalize_whitespace=True)
            tokens = sorted(distinctive_tokens(lm_name))
            if not tokens:
                continue
            prio = int(lm.get("priority") or 3)
            if folded_lm in seen_folded:
                for _, _, item in found:
                    if fold_diacritics(item["name"], normalize_whitespace=True) == folded_lm:
                        if lm.get("lat") is not None and lm.get("lon") is not None:
                            item["lat"] = lm["lat"]
                            item["lon"] = lm["lon"]
                        break
                continue
            seen_folded.add(folded_lm)
            found.append(
                (
                    prio,
                    order_idx,
                    {
                        "name": lm_name,
                        "kind": str(lm.get("kind") or "landmark"),
                        "priority": prio,
                        "distinctive": tokens,
                        **({"lat": lm["lat"], "lon": lm["lon"]} if lm.get("lat") is not None and lm.get("lon") is not None else {}),
                    },
                )
            )
            order_idx += 1

    found.sort(key=lambda item: (item[0], item[1]))
    return [item[2] for item in found]


def primary_objective_for(
    trail: dict[str, Any],
    dest: dict[str, Any] | None = None,
) -> dict[str, Any] | None:
    """Pick the single best tourist objective for searching photos of a trail."""
    objectives = extract_trail_objectives(trail)
    if objectives and objectives[0]["priority"] <= 2:
        return objectives[0]
    if dest and _normalize_peak_kind(dest.get("kind")) in ("peak", "saddle") and dest.get("name"):
        dname = str(dest["name"]).strip()
        return {
            "name": dname,
            "kind": _normalize_peak_kind(dest.get("kind")),
            "priority": 3,
            "distinctive": sorted(distinctive_tokens(dname)),
        }
    return objectives[0] if objectives else None


def _coerce_nonneg_int(val: Any) -> int:
    if val is None or isinstance(val, bool):
        return 0
    try:
        num = int(float(val))
    except (TypeError, ValueError):
        return 0
    return max(0, num)


def score_candidate_for_objective(
    candidate: dict[str, Any],
    dist_m: float | None,
    dest: dict[str, Any],
    trail_name: str = "",
    objectives: list[dict[str, Any]] | None = None,
) -> tuple[int, float]:
    """Rank accepted candidates by objective match tier, then quality/popularity/recency/distance."""
    text = " ".join(
        part
        for part in (
            str(candidate.get("title") or ""),
            str(candidate.get("description") or ""),
            *_iter_tag_values(candidate.get("categories")),
            *_iter_tag_values(candidate.get("tags")),
        )
        if part
    )
    folded = fold_diacritics(text, normalize_whitespace=True)
    text_tokens = set(_WORD_RE.findall(folded))

    objs = objectives if objectives is not None else (dest.get("objectives") or [])
    obj_tokens: set[str] = set()
    for obj in objs:
        obj_tokens.update(obj.get("distinctive") or ())
    if _normalize_peak_kind(dest.get("kind")) in ("peak", "saddle"):
        obj_tokens.update(distinctive_tokens(str(dest.get("name") or "")))
    if not obj_tokens:
        obj_tokens = distinctive_tokens(trail_name)

    if obj_tokens and (text_tokens & obj_tokens):
        tier = 3
    elif any(kw in folded for kw in _TOURIST_NATURE_KEYWORDS):
        tier = 2
    else:
        tier = 1

    quality_score = 0.0

    # Wikimedia Commons Assessments (Featured / Quality / Valued)
    assessments = fold_diacritics(str(candidate.get("assessments") or ""), normalize_whitespace=True)
    if "featured" in assessments:
        quality_score += 40.0
    elif "quality" in assessments:
        quality_score += 25.0
    elif "valued" in assessments:
        quality_score += 15.0

    # Social popularity signals across Flickr / Unsplash / Pixabay / Mapillary
    likes = max(_coerce_nonneg_int(candidate.get("likes")), _coerce_nonneg_int(candidate.get("count_faves")))
    downloads = _coerce_nonneg_int(candidate.get("downloads"))
    views = _coerce_nonneg_int(candidate.get("views"))
    if likes > 0:
        quality_score += min(30.0, math.log1p(likes) * 5.0)
    if downloads > 0:
        quality_score += min(10.0, math.log1p(downloads) * 1.2)
    if views > 0:
        quality_score += min(10.0, math.log1p(views) * 1.0)
    mly_q = _coerce_coord(candidate.get("quality_score"))
    if mly_q is not None and 0.0 <= mly_q <= 1.0:
        quality_score += mly_q * 20.0

    # Recency preference (2018-2026 preferred over older / 2006-2016 Panoramio shots)
    year = extract_captured_year(candidate)
    if year is not None:
        if year >= 2022:
            quality_score += 30.0
        elif year >= 2018:
            quality_score += 24.0
        elif year >= 2015:
            quality_score += 12.0
        elif year >= 2010:
            quality_score += 4.0
    else:
        quality_score += 6.0

    if is_panoramio_candidate(candidate):
        quality_score -= 12.0

    # Resolution & landscape framing preference
    width = _coerce_nonneg_int(candidate.get("width"))
    height = _coerce_nonneg_int(candidate.get("height"))
    if width >= 1600 and height >= 900:
        quality_score += 8.0
    elif width >= 1000 and height >= 600:
        quality_score += 4.0
    elif 0 < width < 800:
        quality_score -= 5.0
    if width > height > 0:
        quality_score += 3.0

    dist_val = float(dist_m) if dist_m is not None and math.isfinite(float(dist_m)) else 1e9
    return (tier, round(quality_score - dist_val / 250.0, 4))


_KNOWN_MASSIF_GROUPS: tuple[tuple[str, ...], ...] = (
    ("bucegi",),
    ("postavar",),
    ("piatra craiului",),
    ("piatra mare",),
    ("fagaras", "transfagarasan"),
    ("retezat",),
    ("ceahlau",),
    ("ciucas",),
    ("rarau", "giumalau", "bucovina", "bukovina", "obcin", "pietrele doamnei"),
    ("rodn",),
    ("parang",),
    ("apuseni", "bihor", "vladeasa", "padurea craiului"),
    ("baiului",),
    ("leaota",),
    ("iezer", "papusa"),
    ("tibles",),
    ("calimani",),
    ("hasmas",),
    ("maramures",),
    ("cozia",),
    ("macin",),
    ("trascau",),
    ("cindrel",),
    ("anina", "aninei"),
    ("locvei",),
    ("semenic",),
    ("almaj",),
    ("sureanu",),
    ("lotrului", "lotru"),
    ("capatanii",),
    ("valcan",),
    ("godeanu",),
    ("tarcu",),
    ("cernei", "domogled"),
    ("mehedinti",),
    ("harghita",),
    ("giurgeu",),
    ("bodoc",),
    ("baraolt",),
    ("persani",),
    ("intorsurii",),
    ("nemira",),
    ("vrancei",),
    ("siriu",),
    ("penteleu",),
    ("ciomatu",),
    ("gurghiu",),
    ("gutai", "ignis"),
    ("suhard",),
    ("tarcau",),
    ("stansoara",),
)


def _detect_massif_groups(text: str) -> set[int]:
    folded = fold_diacritics(text or "", normalize_whitespace=True)
    if not folded:
        return set()
    hits: set[int] = set()
    for idx, keywords in enumerate(_KNOWN_MASSIF_GROUPS):
        if any(re.search(r"(?<![a-z0-9])" + re.escape(kw), folded) for kw in keywords):
            hits.add(idx)
    return hits


_MASSIF_BBOXES: tuple[tuple[str, float, float, float, float], ...] = (
    ("apuseni", 46.20, 47.05, 22.15, 23.45),
    ("fagaras", 45.50, 45.75, 24.30, 25.08),
    ("retezat", 45.25, 45.48, 22.70, 23.10),
    ("bucegi", 45.32, 45.52, 25.35, 25.58),
    ("piatra craiului", 45.45, 45.60, 25.15, 25.32),
    ("rodn", 47.45, 47.65, 24.55, 25.05),
    ("ceahlau", 46.90, 47.05, 25.88, 26.02),
    ("parang", 45.25, 45.45, 23.38, 23.78),
    ("tibles", 47.48, 47.58, 24.18, 24.34),
)


def _infer_massif_from_coords(lat: Any, lon: Any) -> str:
    flat = _coerce_coord(lat)
    flon = _coerce_coord(lon)
    if flat is None or flon is None:
        return ""
    for name, la_min, la_max, lo_min, lo_max in _MASSIF_BBOXES:
        if la_min <= flat <= la_max and lo_min <= flon <= lo_max:
            return name
    return ""


def is_wrong_massif(
    title: str,
    metadata_text: str,
    massif: str,
    dest_name: str = "",
    trail_name: str = "",
    *,
    has_coords: bool = True,
) -> bool:
    """Reject candidates explicitly labeled as a different Romanian massif from the trail's massif."""
    if not massif:
        return False
    trail_groups = _detect_massif_groups(massif)
    if not trail_groups:
        return False
    combined = f"{title} {metadata_text}"
    if has_coords:
        title_groups = _detect_massif_groups(title)
        if not title_groups or (title_groups & trail_groups):
            return False
        if _detect_massif_groups(combined) & trail_groups:
            return False
        if has_distinctive_name_match(combined, dest_name, trail_name):
            return False
        return True

    # For un-geotagged candidates, reject if metadata/title names a different massif
    # and does NOT confirm the trail's massif (prevents cross-massif homonyms like Vf. Lespezi).
    cand_groups = _detect_massif_groups(combined)
    if not cand_groups or (cand_groups & trail_groups):
        return False
    return True


def _strip_ro_case_suffix(word: str) -> str:
    for suf in ("ului", "ilor", "elor", "uri", "ele", "ea", "ei", "ii", "ul", "a", "e", "i", "u"):
        if len(word) > len(suf) + 3 and word.endswith(suf):
            return word[: -len(suf)]
    return word


def _has_ro_inflected_match(text: str, dest_name: str, trail_name: str = "") -> bool:
    """Safe stem-prefix match for >=5-char Romanian inflected place names (e.g. Sâmbăta <-> Sâmbetei)."""
    if has_distinctive_name_match(text, dest_name, trail_name):
        return True
    target_tokens = {t for t in (distinctive_tokens(dest_name) | distinctive_tokens(trail_name)) if len(t) >= 5}
    if not target_tokens:
        return False
    text_tokens = {t for t in _WORD_RE.findall(fold_diacritics(text or "")) if len(t) >= 5}
    for tt in target_tokens:
        tt_base = _strip_ro_case_suffix(tt)
        tt_norm = tt_base.replace("e", "a")
        for wt in text_tokens:
            wt_base = _strip_ro_case_suffix(wt)
            if wt_base == tt_base:
                return True
            if len(tt_base) >= 5 and len(wt_base) >= 5 and abs(len(tt_base) - len(wt_base)) <= 1:
                if tt_base[:4] == wt_base[:4] and tt_norm == wt_base.replace("e", "a"):
                    return True
    return False


def _has_no_coords_landmark_match(text: str, dest: dict[str, Any], trail_name: str = "") -> bool:
    dest_name = str(dest.get("name") or "")
    effective_trail_name = trail_name or str(dest.get("trail_name") or "")
    if _has_ro_inflected_match(text, dest_name, effective_trail_name):
        return True
    folded_text = fold_diacritics(text or "", normalize_whitespace=True)
    probe_names = [dest_name, effective_trail_name]
    for obj in dest.get("objectives") or ():
        if isinstance(obj, dict) and obj.get("name"):
            probe_names.append(str(obj["name"]))
    for pname in probe_names:
        folded_p = fold_diacritics(pname, normalize_whitespace=True)
        for key, syns in _LANDMARK_SYNONYMS.items():
            if key in folded_p:
                for syn in syns:
                    folded_syn = fold_diacritics(syn, normalize_whitespace=True)
                    if folded_syn and re.search(
                        r"(?<![a-z0-9])" + re.escape(folded_syn) + r"(?![a-z0-9])",
                        folded_text,
                    ):
                        return True
    return False


def accept(
    candidate: dict[str, Any],
    dest: dict[str, Any],
    trail_name: str = "",
) -> MatchDecision:
    """Evaluate a photo candidate against a trail destination and return MatchDecision."""
    title = str(candidate.get("title") or "")
    if has_excluded_title_token(title):
        return MatchDecision("reject", "excluded_title", None)

    meta_text = " ".join(
        part
        for part in (
            str(candidate.get("description") or ""),
            *_iter_tag_values(candidate.get("categories")),
            *_iter_tag_values(candidate.get("tags")),
        )
        if part
    )
    if is_excluded_subject(title, meta_text):
        return MatchDecision("reject", "excluded_subject", None)

    effective_trail_name = trail_name or str(dest.get("trail_name") or "")
    dest_massif = str(dest.get("massif") or "")
    if not _detect_massif_groups(dest_massif):
        inferred_massif = _infer_massif_from_coords(dest.get("lat"), dest.get("lon"))
        if inferred_massif:
            dest_massif = inferred_massif
    trail_context_for_church = f"{dest.get('name') or ''} {effective_trail_name}"
    folded_trail_ctx = fold_diacritics(trail_context_for_church, normalize_whitespace=True)
    folded_cand_text = fold_diacritics(f"{title} {meta_text}", normalize_whitespace=True)
    if not _CHURCH_TRAIL_RE.search(folded_trail_ctx):
        if _CHURCH_CANDIDATE_RE.search(folded_cand_text):
            return MatchDecision("reject", "excluded_subject", None)
    if not _CAVE_TRAIL_RE.search(folded_trail_ctx):
        if _CAVE_CANDIDATE_RE.search(folded_cand_text):
            return MatchDecision("reject", "excluded_subject", None)
    if not _PALACE_TRAIL_RE.search(folded_trail_ctx):
        if _PALACE_CANDIDATE_RE.search(folded_cand_text):
            return MatchDecision("reject", "wrong_landmark", None)
    if "pietrele doamnei" in folded_cand_text:
        folded_massif_ctx = fold_diacritics(dest_massif, normalize_whitespace=True)
        if "pietrele doamnei" not in folded_trail_ctx and "rarau" not in f"{folded_trail_ctx} {folded_massif_ctx}":
            return MatchDecision("reject", "wrong_landmark", None)
    settlement_hit = _SETTLEMENT_CONFLICT_RE.search(folded_cand_text)
    if settlement_hit and settlement_hit.group(1) not in f"{folded_trail_ctx} {fold_diacritics(dest_massif, normalize_whitespace=True)}":
        return MatchDecision("reject", "wrong_landmark", None)
    # Disambiguate Sarmisegetusa Regia (Munții Șureanu) vs Ulpia Traiana Sarmizegetusa (Țarcu/Hațeg)
    if re.search(r"\bsarmi[sz]egetusa\b", folded_cand_text) and "regia" in folded_cand_text:
        folded_full_ctx = f"{folded_trail_ctx} {fold_diacritics(dest_massif, normalize_whitespace=True)}"
        if "regia" not in folded_full_ctx and "sureanu" not in folded_full_ctx:
            return MatchDecision("reject", "wrong_landmark", None)
    # Detunatele are volcanic basalt columns strictly in Munții Metaliferi / Apuseni
    if re.search(r"\bdetunat\w*\b", folded_cand_text):
        folded_full_ctx = f"{folded_trail_ctx} {fold_diacritics(dest_massif, normalize_whitespace=True)}"
        if not any(tok in folded_full_ctx for tok in ("detunat", "metaliferi", "apuseni", "bucium", "rosia montana")):
            return MatchDecision("reject", "wrong_landmark", None)

    # Disambiguate adjacent Dacian fortresses (Costești-Cetățuie vs Costești-Blidaru)
    if "cetatuie" in folded_trail_ctx and "blidaru" not in folded_trail_ctx:
        if "blidaru" in folded_cand_text and "cetatuie" not in folded_cand_text:
            return MatchDecision("reject", "wrong_landmark", None)
    elif "blidaru" in folded_trail_ctx and "cetatuie" not in folded_trail_ctx:
        if "cetatuie" in folded_cand_text and "blidaru" not in folded_cand_text:
            return MatchDecision("reject", "wrong_landmark", None)

    lat = _coerce_coord(candidate.get("lat"))
    lon = _coerce_coord(candidate.get("lon"))
    has_coords = lat is not None and lon is not None
    if dest_massif and is_wrong_massif(
        title,
        meta_text,
        dest_massif,
        str(dest.get("name") or ""),
        effective_trail_name,
        has_coords=has_coords,
    ):
        return MatchDecision("reject", "wrong_massif", None)

    if is_ai_candidate(candidate):
        return MatchDecision("reject", "ai_generated", None)

    lic = candidate.get("license") or candidate.get("license_short_name")
    if not is_allowed_license(lic):
        return MatchDecision("reject", "disallowed_license", None)

    if lat is None or lon is None:
        tags_text = " ".join(_iter_tag_values(candidate.get("tags")))
        text = " ".join(
            part for part in (title, str(candidate.get("description") or ""), tags_text) if part
        )
        if _has_no_coords_landmark_match(text, dest, effective_trail_name):
            return MatchDecision("review", "no_coords_name_match", None)
        return MatchDecision("reject", "no_coords", None)

    if not _in_romania_bbox(lat, lon):
        return MatchDecision("reject", "outside_romania", None)

    effective_kind = _normalize_peak_kind(dest.get("kind") or "end")
    route_points = dest.get("route_points") or []
    if effective_kind in ("valley", "gorge") and route_points:
        dist_m = distance_to_route_m(lat, lon, route_points)
    else:
        dist_m = haversine_m(lat, lon, float(dest["lat"]), float(dest["lon"]))

    threshold = DISTANCE_THRESHOLDS_M.get(effective_kind, 1500.0)
    if dist_m <= threshold:
        if is_generic_locality_panoramio(candidate):
            return MatchDecision("review", "generic_panoramio", dist_m)
        return MatchDecision("accept", "within_distance", dist_m)

    # If the photo is along the trail route itself and explicitly names the destination/trail, accept it.
    if effective_kind not in ("valley", "gorge") and route_points:
        route_dist_m = distance_to_route_m(lat, lon, route_points)
        if route_dist_m <= threshold:
            dest_name = str(dest.get("name") or "")
            if _has_ro_inflected_match(f"{title} {meta_text}", dest_name, effective_trail_name):
                if is_generic_locality_panoramio(candidate):
                    return MatchDecision("review", "generic_panoramio", route_dist_m)
                return MatchDecision("accept", "within_route_distance", route_dist_m)

    if dist_m <= 2.0 * threshold:
        return MatchDecision("review", "near_distance", dist_m)
    return MatchDecision("reject", "too_far", dist_m)
