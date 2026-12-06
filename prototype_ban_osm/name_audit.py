"""Real Saint-Lô BAN/OSM street-name audit, without automatic attribution.

Produces counts of exact normalized names for the closest OSM road.
Geographic proximity and equal names are NOT independent proof of identity.
"""
import csv
import gzip
import io
import json
import re
import unicodedata
import urllib.request
from collections import Counter

import osmium

from geofabrik_audit import (
    BAN_URL, BBOX, GEOFABRIK_URL, PROJECT, EXCLUDED,
    download, inside, point_segment_distance,
)
import os
import tempfile


def normalize(name):
    value = unicodedata.normalize("NFKD", name or "")
    value = "".join(c for c in value if not unicodedata.combining(c))
    return " ".join(re.findall(r"[a-z0-9]+", value.casefold()))


class NamedRoads(osmium.SimpleHandler):
    def __init__(self):
        super().__init__()
        self.segments = []

    def way(self, way):
        if not way.tags.get("highway") or way.tags.get("highway") in EXCLUDED:
            return
        try:
            coords = [(node.lon, node.lat) for node in way.nodes]
        except osmium.InvalidLocationError:
            return
        if len(coords) < 2 or not any(inside(*coord) for coord in coords):
            return
        name = normalize(way.tags.get("name"))
        xy = [PROJECT.transform(*coord) for coord in coords]
        self.segments.extend((a, b, name) for a, b in zip(xy, xy[1:]))


def audit():
    with urllib.request.urlopen(BAN_URL, timeout=120) as response:
        content = response.read()
    points = []
    with gzip.open(io.BytesIO(content), "rt", encoding="utf-8-sig", newline="") as stream:
        reader = csv.DictReader(stream, delimiter=";")
        if "nom_voie" not in (reader.fieldnames or []):
            raise ValueError("BAN file missing nom_voie")
        for row in reader:
            try:
                lon, lat = float(row["lon"]), float(row["lat"])
            except (ValueError, TypeError, KeyError):
                continue
            if inside(lon, lat):
                points.append((PROJECT.transform(lon, lat), normalize(row["nom_voie"])))
    if not points:
        raise ValueError("No BAN points")
    with tempfile.TemporaryDirectory() as directory:
        path = os.path.join(directory, "roads.osm.pbf")
        download(GEOFABRIK_URL, path)
        roads = NamedRoads()
        roads.apply_file(path, locations=True)
    if not roads.segments:
        raise ValueError("No OSM segments")
    outcomes = Counter()
    examples = []
    for point, ban_name in points:
        distance, osm_name = min(
            (point_segment_distance(*point, *a, *b), name)
            for a, b, name in roads.segments
        )
        if distance > 30:
            outcome = "beyond_30m"
        elif not ban_name or not osm_name:
            outcome = "missing_name"
        elif ban_name == osm_name:
            outcome = "exact_normalized_match"
        else:
            outcome = "different_name"
        outcomes[outcome] += 1
        if outcome == "different_name" and len(examples) < 12:
            examples.append({"ban": ban_name, "osm": osm_name, "distance_m": round(distance, 1)})
    return {"area": "Saint-Lô", "addresses": len(points), "outcomes": dict(outcomes),
            "disagreement_examples": examples,
            "warning": "Nearest-road name comparison only; not independently validated, no propagation"}


if __name__ == "__main__":
    print(json.dumps(audit(), ensure_ascii=False, indent=2))
