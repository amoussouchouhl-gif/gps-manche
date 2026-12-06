"""Conservative BAN address -> OSM segment geometric candidates.

Input coordinates must be projected in a local metric CRS (e.g. Lambert-93),
not latitude/longitude degrees. This is candidate generation only: proximity
does not prove road access or a correct road name.
"""
from dataclasses import dataclass
from math import hypot


@dataclass(frozen=True)
class Point:
    x: float
    y: float


@dataclass(frozen=True)
class RoadGeometry:
    osm_id: str
    points: tuple[Point, ...]


@dataclass(frozen=True)
class Candidate:
    osm_id: str
    distance_m: float


def point_segment_distance(p: Point, a: Point, b: Point) -> float:
    dx, dy = b.x - a.x, b.y - a.y
    squared = dx * dx + dy * dy
    if squared == 0:
        return hypot(p.x - a.x, p.y - a.y)
    t = max(0.0, min(1.0, ((p.x - a.x) * dx + (p.y - a.y) * dy) / squared))
    return hypot(p.x - (a.x + t * dx), p.y - (a.y + t * dy))


def candidate_roads(point: Point, roads: list[RoadGeometry], max_distance_m=30.0, ambiguity_margin_m=5.0) -> list[Candidate]:
    """Return [] if the closest road is too far or insufficiently distinct.

    These thresholds are provisional and must be calibrated on real Manche data.
    """
    if max_distance_m <= 0 or ambiguity_margin_m < 0:
        raise ValueError("Invalid distance threshold")
    distances = []
    for road in roads:
        if len(road.points) < 2:
            continue
        d = min(point_segment_distance(point, a, b) for a, b in zip(road.points, road.points[1:]))
        distances.append(Candidate(road.osm_id, d))
    distances.sort(key=lambda c: (c.distance_m, c.osm_id))
    if not distances or distances[0].distance_m > max_distance_m:
        return []
    if len(distances) > 1 and distances[1].distance_m - distances[0].distance_m < ambiguity_margin_m:
        return []
    return distances[:1]
