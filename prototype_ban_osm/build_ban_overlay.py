"""Generate independent BAN name anchors from the official department extract.
No OSM data is read or modified. These points are not road assignments.
"""
import argparse
import csv
import datetime
import gzip
import json
import math
import pathlib
import tempfile
import urllib.request
from collections import defaultdict

SOURCE = "https://adresse.data.gouv.fr/data/ban/adresses/latest/csv/adresses-50.csv.gz"
CELL = 0.004
REQUIRED = {"id", "nom_voie", "code_insee", "nom_commune", "lon", "lat"}

def generate(source, output, downloaded_at):
    groups = defaultdict(dict)
    with gzip.open(source, "rt", encoding="utf-8-sig", newline="") as file:
        rows = csv.DictReader(file, delimiter=";")
        if not REQUIRED.issubset(rows.fieldnames or ()):
            raise ValueError("Unexpected BAN CSV columns")
        for row in rows:
            name = (row["nom_voie"] or "").strip()
            commune = (row["code_insee"] or "").strip()
            address = (row["id"] or "").strip()
            town = (row["nom_commune"] or "").strip()
            if not (name and address and town and commune.startswith("50")):
                continue
            try:
                lat, lon = float(row["lat"]), float(row["lon"])
            except (TypeError, ValueError):
                continue
            if not (math.isfinite(lat) and math.isfinite(lon) and 48.3 <= lat <= 50.0 and -2.1 <= lon <= -0.5):
                continue
            way = (row.get("id_fantoir") or "").strip() or name.casefold()
            key = (commune, way, name, town, math.floor(lat / CELL), math.floor(lon / CELL))
            groups[key][address] = (lat, lon)
    labels = []
    for (commune, way, name, town, _, _), addresses in sorted(groups.items()):
        if len(addresses) < 2:
            continue
        points = list(addresses.values())
        lat = sum(p[0] for p in points) / len(points)
        lon = sum(p[1] for p in points) / len(points)
        # The anchor is an actual BAN coordinate, not a synthetic road center.
        anchor = min(points, key=lambda p: ((p[0]-lat)**2 + (p[1]-lon)**2, p))
        labels.append([round(anchor[0], 6), round(anchor[1], 6), name, town,
                       len(addresses), commune + "|" + way + "|" + name])
    if not labels:
        raise ValueError("No BAN label groups in the department extract")
    payload = {"schema": 1, "source": SOURCE, "license": "Licence Ouverte 2.0",
               "downloaded_at": downloaded_at, "kind": "ban_address_anchors",
               "labels": labels}
    output = pathlib.Path(output)
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text(json.dumps(payload, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")
    return len(labels)

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--output", default="assets/ban_manche.json")
    parser.add_argument("--input", help="local BAN CSV.gz for repeatable tests")
    args = parser.parse_args()
    date = datetime.datetime.now(datetime.timezone.utc).date().isoformat()
    if args.input:
        count = generate(args.input, args.output, date)
    else:
        with tempfile.TemporaryDirectory() as folder:
            path = pathlib.Path(folder) / "adresses-50.csv.gz"
            request = urllib.request.Request(SOURCE, headers={"User-Agent": "GPS-Manche/0.1 BAN data build"})
            with urllib.request.urlopen(request, timeout=120) as response, path.open("wb") as file:
                while chunk := response.read(1024 * 1024):
                    file.write(chunk)
            count = generate(path, args.output, date)
    print(f"BAN Manche : {count} repères de noms (non associés aux routes OSM).")

if __name__ == "__main__":
    main()
