"""Exploratory real-data proximity audit, NOT street-name validation.

Downloads official BAN Manche addresses and OpenStreetMap highways in a
small Saint-Lô bounding box. Reports counts and distance distribution.
No automatic road-name attribution is made.
"""
import csv
import gzip
import io
import json
import statistics
import urllib.parse
import urllib.request
from pyproj import Transformer

BAN_URL = "https://adresse.data.gouv.fr/data/ban/adresses/latest/csv/adresses-50.csv.gz"
OVERPASS_URL = "https://overpass.kumi.systems/api/interpreter"
# south, west, north, east: compact Saint-Lô sample
BBOX = (49.108, -1.106, 49.119, -1.088)
PROJECT = Transformer.from_crs("EPSG:4326", "EPSG:2154", always_xy=True)


def point_segment_distance(px, py, ax, ay, bx, by):
    dx, dy = bx - ax, by - ay
    denom = dx * dx + dy * dy
    t = max(0.0, min(1.0, ((px - ax) * dx + (py - ay) * dy) / denom)) if denom else 0.0
    return ((px - ax - t * dx) ** 2 + (py - ay - t * dy) ** 2) ** 0.5


def audit(ban_url=BAN_URL, overpass_url=OVERPASS_URL):
    with urllib.request.urlopen(ban_url, timeout=90) as response:
        compressed = response.read()
    points = []
    with gzip.open(io.BytesIO(compressed), "rt", encoding="utf-8-sig", newline="") as stream:
        reader = csv.DictReader(stream, delimiter=";")
        for row in reader:
            try:
                lon, lat = float(row["lon"]), float(row["lat"])
            except (KeyError, ValueError, TypeError):
                continue
            if BBOX[0] <= lat <= BBOX[2] and BBOX[1] <= lon <= BBOX[3]:
                points.append(PROJECT.transform(lon, lat))
    if not points:
        raise ValueError("No BAN addresses found in sample box")
    query = ('[out:json][timeout:60];way["highway"]["highway"!~'
             '"footway|path|cycleway|steps|construction|proposed"]'
             f'({BBOX[0]},{BBOX[1]},{BBOX[2]},{BBOX[3]});out geom;')
    request = urllib.request.Request(overpass_url, data=urllib.parse.urlencode({"data": query}).encode(),
                                     headers={"User-Agent": "GPSMancheResearch/0.1 (noncommercial QA)"})
    with urllib.request.urlopen(request, timeout=90) as response:
        osm = json.load(response)
    segments = []
    ways = 0
    for element in osm.get("elements", []):
        if element.get("type") != "way":
            continue
        coords = [PROJECT.transform(n["lon"], n["lat"]) for n in element.get("geometry", [])]
        if len(coords) >= 2:
            ways += 1
            segments.extend(zip(coords, coords[1:]))
    if not segments:
        raise ValueError("No OSM road geometry returned")
    distances = [min(point_segment_distance(*point, *a, *b) for a, b in segments)
                 for point in points]
    distances.sort()
    return {"area": "Saint-Lô sample", "ban_addresses": len(points),
            "osm_road_ways": ways, "osm_road_segments": len(segments),
            "distance_median_m": round(statistics.median(distances), 2),
            "distance_p90_m": round(distances[int((len(distances) - 1) * 0.9)], 2),
            "within_30m": sum(d <= 30 for d in distances),
            "warning": "Proximity is not evidence of correct street-name matching"}


if __name__ == "__main__":
    print(json.dumps(audit(), ensure_ascii=False, indent=2))
