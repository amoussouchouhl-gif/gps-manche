"""Read road LineString geometry from an OSM-derived GeoJSON extract.

IMPORTANT: coordinates must be projected metres (EPSG:2154), not the
standard WGS84 lon/lat GeoJSON coordinates. The caller must reproject first.
This parser intentionally rejects out-of-range geometry only via a supplied
coordinate system marker; production must validate CRS from source metadata.
"""
import json
from snap import Point, RoadGeometry


def read_roads_geojson(text: str, expected_crs="EPSG:2154") -> list[RoadGeometry]:
    data = json.loads(text)
    if data.get("type") != "FeatureCollection":
        raise ValueError("Expected GeoJSON FeatureCollection")
    crs = data.get("metadata", {}).get("crs")
    if crs != expected_crs:
        raise ValueError("Expected explicitly declared projected CRS EPSG:2154")
    roads = []
    seen = set()
    for feature in data.get("features", []):
        geometry = feature.get("geometry") or {}
        if geometry.get("type") != "LineString":
            continue
        osm_id = str((feature.get("properties") or {}).get("osm_id") or "")
        if not osm_id or osm_id in seen:
            raise ValueError("Missing or duplicate OSM ID")
        coords = geometry.get("coordinates") or []
        if len(coords) < 2:
            continue
        points = tuple(Point(float(x), float(y)) for x, y in coords)
        roads.append(RoadGeometry(osm_id, points))
        seen.add(osm_id)
    return roads
