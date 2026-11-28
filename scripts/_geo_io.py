"""Shared geo, text, SSL, atomic I/O, and PocketBase HTTP helpers for scripts/.

Consolidates OPS-12 (haversine + fold_diacritics), OPS-15 (SSL context + atomic
file writes), and OPS-16 (PocketBase auth + JSON/multipart upload requests).
"""

from __future__ import annotations

import http.client
import json
import math
import os
from pathlib import Path
import ssl
import tempfile
from typing import Any
import unicodedata
import urllib.error
import urllib.parse
import urllib.request
import uuid

EARTH_RADIUS_M = 6371000.0

# Canonical verified reference summits & passes across major Romanian Carpathian massifs.
# Shared by extract_romania_peaks.py and extract_romania_cell_towers.py (OPS-19) so both
# offline catalogs agree to the meter on summit coordinates and elevations.
# Format: (osm_id, full_name, lat, lon, ele_m, kind, prominence_m)
CARPATHIAN_SEED_SUMMITS: tuple[tuple[int, str, float, float, int, str, int], ...] = (
    (1001, "Vârful Moldoveanu", 45.59950, 24.73620, 2544, "peak", 2046),
    (1002, "Vârful Negoiu", 45.58478, 24.55864, 2535, "peak", 425),
    (1003, "Vârful Viștea Mare", 45.60292, 24.73544, 2527, "peak", 40),
    (1004, "Vârful Lespezi", 45.57661, 24.56817, 2517, "peak", 150),
    (1005, "Vârful Parângul Mare", 45.34014, 23.54106, 2519, "peak", 2103),
    (1006, "Vârful Peleaga", 45.36619, 22.89389, 2509, "peak", 1759),
    (1007, "Vârful Păpușa (Retezat)", 45.37008, 22.90814, 2508, "peak", 210),
    (1008, "Vârful Omu", 45.44572, 25.45628, 2505, "peak", 1460),
    (1009, "Vârful Bucura", 45.36369, 22.86869, 2433, "peak", 185),
    (1010, "Vârful Retezat", 45.38228, 22.85294, 2482, "peak", 260),
    (1011, "Vârful Caraiman", 45.41614, 25.48789, 2384, "peak", 145),
    (1012, "Vârful Coștila", 45.42925, 25.48836, 2490, "peak", 170),
    (1013, "Vârful Bucșoiu", 45.45781, 25.46506, 2492, "peak", 160),
    (1014, "Vârful Babele", 45.40669, 25.47169, 2292, "peak", 80),
    (1015, "Vârful Piatra Mare", 45.54986, 25.64589, 1844, "peak", 680),
    (1016, "Vârful Postăvaru", 45.56883, 25.56667, 1799, "peak", 740),
    (1017, "Vârful La Om (Piscul Baciului)", 45.52453, 25.21453, 2238, "peak", 960),
    (1018, "Vârful Ascuțit", 45.54531, 25.23192, 2150, "peak", 140),
    (1019, "Vârful Ciucaș", 45.52108, 25.92703, 1954, "peak", 1040),
    (1020, "Vârful Gropșoarele", 45.50214, 25.96136, 1883, "peak", 260),
    (1021, "Vârful Roșu (Iezer-Păpușa)", 45.50919, 24.94889, 2469, "peak", 690),
    (1022, "Vârful Păpușa (Iezer)", 45.48583, 25.00528, 2391, "peak", 460),
    (1023, "Vârful Cozia (Ciuha Mare)", 45.32100, 24.33700, 1668, "peak", 910),
    (1024, "Vârful Buila", 45.24211, 24.12281, 1849, "peak", 720),
    (1025, "Vârful Godeanu", 45.22250, 22.63361, 2229, "peak", 620),
    (1026, "Vârful Țarcu", 45.28139, 22.53389, 2190, "peak", 980),
    (1027, "Vârful Pietrosul Rodnei", 47.59819, 24.63614, 2303, "peak", 1565),
    (1028, "Vârful Ineu", 47.52556, 24.88389, 2279, "peak", 460),
    (1029, "Vârful Toaca (Ceahlău)", 46.97744, 25.94983, 1904, "peak", 1090),
    (1030, "Vârful Ocolașul Mare", 46.95314, 25.94558, 1907, "peak", 210),
    (1031, "Vârful Pietrosul Călimanilor", 47.11972, 25.18250, 2100, "peak", 1230),
    (1032, "Vârful Giumalău", 47.43500, 25.48361, 1857, "peak", 740),
    (1033, "Vârful Rarău", 47.45194, 25.57472, 1651, "peak", 490),
    (1034, "Vârful Hășmașul Mare", 46.69611, 25.81611, 1792, "peak", 670),
    (1035, "Vârful Harghita-Mădăraș", 46.45611, 25.57667, 1801, "peak", 790),
    (1036, "Vârful Bihorul Mare (Curcubăta Mare)", 46.44097, 22.68858, 1849, "peak", 1470),
    (1037, "Vârful Vlădeasa", 46.75917, 22.79417, 1836, "peak", 520),
    (1038, "Vârful Muntele Mare", 46.49111, 23.22917, 1826, "peak", 490),
    (1039, "Șaua Caprei", 45.60080, 24.62850, 2315, "pass", 90),
    (1040, "Curmătura Brătilei", 45.56800, 24.83900, 2122, "pass", 80),
    (1041, "Vârful Vânătarea lui Buteanu", 45.60417, 24.63056, 2507, "peak", 170),
    (1042, "Vârful Cornul Călțunului", 45.58139, 24.57361, 2505, "peak", 65),
    (1043, "Vârful Dara", 45.58917, 24.82861, 2500, "peak", 220),
    (1044, "Vârful Cindrel", 45.57972, 23.79444, 2244, "peak", 690),
    (1045, "Vârful Șureanu", 45.58250, 23.50722, 2059, "peak", 410),
    (1046, "Vârful Leaota", 45.32472, 25.30889, 2133, "peak", 700),
    (1047, "Vârful Fărcău", 47.89806, 24.45556, 1957, "peak", 880),
    (1048, "Vârful Pietrosul Maramureșului", 47.92194, 24.64611, 1850, "peak", 610),
    (1049, "Vârful Gutâi", 47.70028, 23.84889, 1443, "peak", 720),
    (1050, "Vârful Heniu Mare", 47.27389, 24.73528, 1611, "peak", 660),
    (1051, "Vârful Penteleu", 45.60528, 26.41611, 1772, "peak", 730),
    (1052, "Vârful Semenic", 45.18056, 22.05611, 1447, "peak", 580),
    (1053, "Pasul Urdele", 45.33583, 23.65806, 2145, "pass", 95),
    (1054, "Pasul Prislop", 47.60833, 24.85556, 1416, "pass", 110),
)

CARPATHIAN_SEED_SUMMITS_BY_ID: dict[int, tuple[int, str, float, float, int, str, int]] = {
    row[0]: row for row in CARPATHIAN_SEED_SUMMITS
}


def haversine_m(lat1: float, lon1: float, lat2: float, lon2: float) -> float:
    """Great-circle Haversine distance in metres (R = 6371000.0)."""
    p1 = math.radians(lat1)
    p2 = math.radians(lat2)
    dp = math.radians(lat2 - lat1)
    dl = math.radians(lon2 - lon1)
    a = math.sin(dp / 2.0) ** 2 + math.cos(p1) * math.cos(p2) * math.sin(dl / 2.0) ** 2
    a = min(1.0, max(0.0, a))
    return 2.0 * EARTH_RADIUS_M * math.atan2(math.sqrt(a), math.sqrt(1.0 - a))


def fold_diacritics(text: str, *, normalize_whitespace: bool = False) -> str:
    """Fold Romanian and Unicode diacritics to lowercase ASCII."""
    replaced = (
        text.lower()
        .replace("ă", "a")
        .replace("â", "a")
        .replace("î", "i")
        .replace("ș", "s")
        .replace("ş", "s")
        .replace("ț", "t")
        .replace("ţ", "t")
    )
    decomposed = unicodedata.normalize("NFKD", replaced)
    ascii_only = "".join(ch for ch in decomposed if not unicodedata.combining(ch))
    if normalize_whitespace:
        return " ".join(ascii_only.split())
    return ascii_only


def make_ssl_context() -> ssl.SSLContext:
    """Create an SSLContext using certifi or common system CA bundle paths."""
    try:
        import certifi

        return ssl.create_default_context(cafile=certifi.where())
    except ImportError:
        for ca_path in ("/etc/ssl/cert.pem", "/etc/ssl/certs/ca-certificates.crt"):
            if Path(ca_path).exists():
                return ssl.create_default_context(cafile=ca_path)
        return ssl.create_default_context()


def write_text_atomic(out_path: Path, content: str) -> None:
    """Atomically write UTF-8 text to out_path via sibling temp file + fsync + replace."""
    out_path.parent.mkdir(parents=True, exist_ok=True)
    mode = (out_path.stat().st_mode & 0o777) if out_path.exists() else 0o644
    tmp_path: Path | None = None
    try:
        with tempfile.NamedTemporaryFile(
            mode="w",
            encoding="utf-8",
            dir=out_path.parent,
            prefix=f".{out_path.name}.",
            suffix=".tmp",
            delete=False,
        ) as fh:
            tmp_path = Path(fh.name)
            fh.write(content)
            fh.flush()
            os.fsync(fh.fileno())
        os.chmod(tmp_path, mode)
        os.replace(tmp_path, out_path)
        tmp_path = None
    finally:
        if tmp_path is not None:
            try:
                tmp_path.unlink(missing_ok=True)
            except OSError:
                pass


def pb_json_request(
    base_url: str,
    method: str,
    path: str,
    body: dict[str, Any] | None = None,
    token: str | None = None,
    timeout: int = 30,
) -> dict[str, Any]:
    """Perform a JSON HTTP request against a PocketBase server."""
    url = base_url.rstrip("/") + path
    headers = {"Accept": "application/json"}
    data = None
    if body is not None:
        headers["Content-Type"] = "application/json"
        data = json.dumps(body).encode("utf-8")
    if token:
        headers["Authorization"] = token

    req = urllib.request.Request(url, data=data, headers=headers, method=method)
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            raw = resp.read().decode("utf-8")
            return json.loads(raw) if raw else {}
    except urllib.error.HTTPError as exc:
        err_body = exc.read().decode("utf-8", errors="replace")
        raise RuntimeError(f"HTTP {exc.code} {method} {path}: {err_body}") from exc


def pb_auth_with_password(
    base_url: str,
    identity: str,
    password: str,
    timeout: int = 30,
) -> dict[str, Any]:
    """Authenticate a PocketBase user via auth-with-password and return the JSON response."""
    return pb_json_request(
        base_url,
        "POST",
        "/api/collections/users/auth-with-password",
        {"identity": identity, "password": password},
        timeout=timeout,
    )


def pb_build_multipart_body(
    boundary: str,
    fields: list[tuple[str, str]] | None = None,
    files: list[tuple[str, str, bytes, str]] | None = None,
) -> bytes:
    """Build a multipart/form-data payload from text fields and (field_name, filename, content, mime) files."""
    parts: list[bytes] = []
    for k, v in fields or []:
        parts.append(f"--{boundary}\r\n".encode("utf-8"))
        parts.append(f'Content-Disposition: form-data; name="{k}"\r\n\r\n'.encode("utf-8"))
        parts.append(str(v).encode("utf-8") + b"\r\n")
    for field_name, filename, file_bytes, mime in files or []:
        parts.append(f"--{boundary}\r\n".encode("utf-8"))
        parts.append(
            f'Content-Disposition: form-data; name="{field_name}"; filename="{filename}"\r\n'
            f"Content-Type: {mime}\r\n\r\n".encode("utf-8")
        )
        parts.append(file_bytes + b"\r\n")
    parts.append(f"--{boundary}--\r\n".encode("utf-8"))
    return b"".join(parts)


def pb_multipart_request(
    base_url: str,
    method: str,
    path: str,
    token: str,
    *,
    fields: list[tuple[str, str]] | None = None,
    files: list[tuple[str, str, bytes, str]] | None = None,
    boundary_prefix: str = "----HiikoBoundary",
    timeout: int = 60,
) -> dict[str, Any]:
    """Send a multipart/form-data request to PocketBase and return the parsed JSON body."""
    boundary = boundary_prefix + uuid.uuid4().hex
    body = pb_build_multipart_body(boundary, fields=fields, files=files)
    parsed = urllib.parse.urlsplit(base_url)
    conn_cls = http.client.HTTPSConnection if parsed.scheme == "https" else http.client.HTTPConnection
    conn = conn_cls(
        parsed.hostname,
        parsed.port or (443 if parsed.scheme == "https" else 80),
        timeout=timeout,
    )
    try:
        prefix = parsed.path.rstrip("/")
        full_path = f"{prefix}{path}"
        conn.request(
            method,
            full_path,
            body=body,
            headers={
                "Authorization": token,
                "Content-Type": f"multipart/form-data; boundary={boundary}",
                "Content-Length": str(len(body)),
                "Accept": "application/json",
            },
        )
        resp = conn.getresponse()
        raw = resp.read().decode("utf-8", errors="replace")
        if resp.status < 200 or resp.status >= 300:
            raise RuntimeError(f"HTTP {resp.status} {method} {full_path}: {raw}")
        return json.loads(raw) if raw else {}
    finally:
        conn.close()
