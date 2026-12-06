"""Network smoke test for official Manche BAN CSV.

Run explicitly: python prototype_ban_osm/real_data_probe.py
This is NOT a BAN/OSM matching accuracy test.
"""
import csv
import gzip
import io
import json
import urllib.request

BAN_URL = "https://adresse.data.gouv.fr/data/ban/adresses/latest/csv/adresses-50.csv.gz"


def probe(url=BAN_URL):
    with urllib.request.urlopen(url, timeout=90) as response:
        compressed = response.read()
    with gzip.open(io.BytesIO(compressed), "rt", encoding="utf-8-sig", newline="") as stream:
        reader = csv.DictReader(stream, delimiter=";")
        required = {"id", "id_fantoir", "code_insee", "lon", "lat"}
        missing = sorted(required.difference(reader.fieldnames or []))
        if missing:
            raise ValueError(f"BAN schema mismatch; missing: {missing}; columns: {reader.fieldnames}")
        rows = valid = 0
        communes = set()
        for row in reader:
            rows += 1
            commune = (row.get("code_insee") or "").strip()
            if not commune.startswith("50"):
                raise ValueError(f"Unexpected commune outside Manche: {commune}")
            try:
                lon = float(row["lon"])
                lat = float(row["lat"])
            except (ValueError, TypeError):
                continue
            if -2.5 <= lon <= 0.5 and 48.0 <= lat <= 50.0:
                valid += 1
                communes.add(commune)
        if not rows or not valid:
            raise ValueError("No usable Manche BAN records")
        return {"source": url, "rows": rows, "plausible_coordinates": valid,
                "communes": len(communes), "columns": reader.fieldnames}


if __name__ == "__main__":
    print(json.dumps(probe(), ensure_ascii=False, indent=2))
