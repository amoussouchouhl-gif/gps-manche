"""Import BAN CSV points in WGS84, with explicit coordinate conversion.

Use BAN exports with longitude/latitude fields. No implicit use of degree
coordinates in metric distance algorithms.
"""
import csv
from dataclasses import dataclass
from io import StringIO


@dataclass(frozen=True)
class BanAddress:
    address_id: str
    voie_id: str
    commune_id: str
    longitude: float
    latitude: float


def read_ban_csv(csv_text: str, department_prefix="50") -> list[BanAddress]:
    header = csv_text.splitlines()[0] if csv_text.splitlines() else ""
    delimiter = ";" if header.count(";") > header.count(",") else ","
    reader = csv.DictReader(StringIO(csv_text.lstrip(chr(0xfeff))), delimiter=delimiter)
    required = {"id", "id_fantoir", "code_insee", "lon", "lat"}
    if not required.issubset(reader.fieldnames or []):
        raise ValueError("Missing BAN CSV columns")
    result = []
    for row in reader:
        commune = (row["code_insee"] or "").strip()
        if not commune.startswith(department_prefix):
            continue
        voie_id = (row["id_fantoir"] or "").strip()
        address_id = (row["id"] or "").strip()
        if not voie_id or not address_id:
            continue  # no stable street identifier: manual review required
        try:
            lon, lat = float(row["lon"]), float(row["lat"])
        except (TypeError, ValueError):
            continue
        if not (-180 <= lon <= 180 and -90 <= lat <= 90):
            continue
        result.append(BanAddress(address_id, voie_id, commune, lon, lat))
    return result
