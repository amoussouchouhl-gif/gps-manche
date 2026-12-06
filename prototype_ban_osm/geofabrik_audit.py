"""Audit BAN/OSM on Geofabrik's downloadable Basse-Normandie PBF extract.

Requires pyproj and osmium. This checks nearest-road distances, not street
name agreement or intersection topology. Download is ~140 MB.
"""
import csv
import gzip
import io
import json
import os
import statistics
import tempfile
import urllib.request

import osmium
from pyproj import Transformer

from real_osm_comparison import BAN_URL, BBOX, point_segment_distance

GEOFABRIK_URL = "https://download.geofabrik.de/europe/france/basse-normandie-latest.osm.pbf"
PROJECT = Transformer.from_crs("EPSG:4326", "EPSG:2154", always_xy=True)
EXCLUDED = {"footway", "path", "cycleway", "steps", "construction", "proposed"}


def inside(lon, lat):
    return BBOX[0] <= lat <= BBOX[2] and BBOX[1] <= lon <= BBOX[3]


class Roads(osmium.SimpleHandler):
    def __init__(self):
        super().__init__()
        self.ways = 0
        self.segments = []

    def way(self, way):
        highway = way.tags.get("highway")
        if not highway or highway in EXCLUDED:
            return
        try:
            coords = [(n.lon, n.lat) for n in way.nodes]
        except osmium.InvalidLocationError:
            return
        if len(coords) < 2 or not any(inside(x, y) for x, y in coords):
            return
        self.ways += 1
        projected = [PROJECT.transform(x, y) for x, y in coords]
        self.segments.extend(zip(projected, projected[1:]))


def download(url, destination):
    request = urllib.request.Request(url, headers={"User-Agent": "GPSMancheQA/0.1"})
    with urllib.request.urlopen(request, timeout=180) as response, open(destination, "wb") as output:
        while True:
            chunk = response.read(1024 * 1024)
            if not chunk:
                break
            output.write(chunk)


def audit(ban_url=BAN_URL, osm_url=GEOFABRIK_URL):
    with urllib.request.urlopen(ban_url, timeout=120) as response:
        compressed = response.read()
    points = []
    with gzip.open(io.BytesIO(compressed), "rt", encoding="utf-8-sig", newline="") as stream:
        for row in csv.DictReader(stream, delimiter=";"):
            try:
                lon, lat = float(row["lon"]), float(row["lat"])
            except (KeyError, TypeError, ValueError):
                continue
            if inside(lon, lat):
                points.append(PROJECT.transform(lon, lat))
    if not points:
        raise ValueError("No BAN points in Saint-Lô sample")
    with tempfile.TemporaryDirectory() as directory:
        filename = os.path.join(directory, "basse-normandie.osm.pbf")
        download(osm_url, filename)
        roads = Roads()
        roads.apply_file(filename, locations=True)
    if not roads.segments:
        raise ValueError("No road segments in Saint-Lô sample")
    distances = sorted(
        min(point_segment_distance(*point, *a, *b) for a, b in roads.segments)
        for point in points
    )
    return {"source": osm_url, "area": "Saint-Lô sample",
            "ban_addresses": len(points), "osm_road_ways": roads.ways,
            "osm_road_segments": len(roads.segments),
            "distance_median_m": round(statistics.median(distances), 2),
            "distance_p90_m": round(distances[int((len(distances) - 1) * .9)], 2),
            "within_30m": sum(d <= 30 for d in distances),
            "warning": "Distance alone does not verify street names or intersections"}


if __name__ == "__main__":
    print(json.dumps(audit(), ensure_ascii=False, indent=2))
