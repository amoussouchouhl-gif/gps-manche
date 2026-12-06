"""Conservative real BAN address candidates on the real Saint-Lô OSM graph.

This is an exploratory audit, NOT independent validation or permission
to rename roads. Requires two distinct real BAN IDs on the same bounded
road component, name agreement and an unambiguous nearest segment.
"""
import csv
import gzip
import io
import json
import os
import tempfile
import urllib.request
from collections import Counter, defaultdict

from geofabrik_audit import BAN_URL, GEOFABRIK_URL, PROJECT, download, inside, point_segment_distance
from name_audit import normalize
from real_junction_audit import RealGraph
from matching import Segment


def components(edges):
    incident = defaultdict(list)
    for edge in edges:
        incident[edge.start].append(edge.osm_id)
        incident[edge.end].append(edge.osm_id)
    by_id = {edge.osm_id: edge for edge in edges}
    result = {}
    component = 0
    for edge in edges:
        if edge.osm_id in result:
            continue
        stack = [edge.osm_id]
        while stack:
            sid = stack.pop()
            if sid in result:
                continue
            result[sid] = component
            e = by_id[sid]
            for node in (e.start, e.end):
                if len(incident[node]) == 2:
                    stack.extend(near for near in incident[node] if near != sid)
        component += 1
    return result


class NamedGraph(RealGraph):
    def __init__(self):
        super().__init__()
        self.geometry = {}

    def way(self, way):
        highway = way.tags.get("highway")
        from geofabrik_audit import EXCLUDED
        if not highway or highway in EXCLUDED:
            return
        try:
            nodes = [(str(n.ref), n.lon, n.lat) for n in way.nodes]
        except Exception:
            return
        name = normalize(way.tags.get("name"))
        for index, (a, b) in enumerate(zip(nodes, nodes[1:])):
            if inside(a[1], a[2]) and inside(b[1], b[2]) and a[0] != b[0]:
                sid = f"{way.id}:{index}"
                self.edges.append(Segment(sid, a[0], b[0], name))
                self.geometry[sid] = (PROJECT.transform(a[1], a[2]),
                                      PROJECT.transform(b[1], b[2]))


def audit():
    with urllib.request.urlopen(BAN_URL, timeout=120) as response:
        content = response.read()
    addresses = []
    with gzip.open(io.BytesIO(content), "rt", encoding="utf-8-sig", newline="") as stream:
        for row in csv.DictReader(stream, delimiter=";"):
            try:
                lon, lat = float(row["lon"]), float(row["lat"])
            except (KeyError, TypeError, ValueError):
                continue
            if inside(lon, lat):
                addresses.append((row.get("id", ""), row.get("code_insee", ""),
                                  row.get("id_fantoir", ""), normalize(row.get("nom_voie")),
                                  PROJECT.transform(lon, lat)))
    with tempfile.TemporaryDirectory() as directory:
        path = os.path.join(directory, "roads.osm.pbf")
        download(GEOFABRIK_URL, path)
        graph = NamedGraph()
        graph.apply_file(path, locations=True)
    comp = components(graph.edges)
    outcomes = Counter()
    grouped = defaultdict(set)
    for aid, commune, voie, name, xy in addresses:
        if not aid or not voie or not commune or not name:
            outcomes["missing_stable_identifier_or_name"] += 1
            continue
        nearest = sorted(
            (point_segment_distance(*xy, *a, *b), sid)
            for sid, (a, b) in graph.geometry.items()
        )
        if not nearest or nearest[0][0] > 30:
            outcomes["no_road_within_30m"] += 1
            continue
        distance, sid = nearest[0]
        if len(nearest) > 1 and nearest[1][0] - distance < 5:
            outcomes["ambiguous_nearest_road"] += 1
            continue
        road = next(edge for edge in graph.edges if edge.osm_id == sid)
        if not road.existing_name or road.existing_name != name:
            outcomes["name_missing_or_different"] += 1
            continue
        grouped[(commune, voie, comp[sid])].add(aid)
        outcomes["unambiguous_same_name_candidate"] += 1
    qualified = {key: ids for key, ids in grouped.items() if len(ids) >= 2}
    return {
        "area": "Saint-Lô",
        "real_ban_addresses": len(addresses),
        "real_osm_edges": len(graph.edges),
        "outcomes": dict(outcomes),
        "two_distinct_addresses_same_bounded_component_groups": len(qualified),
        "addresses_in_candidate_groups": sum(len(ids) for ids in qualified.values()),
        "approved_automatic_renamings": 0,
        "warning": "Name and geometry agreement are not independent verification; candidates only"
    }


if __name__ == "__main__":
    print(json.dumps(audit(), ensure_ascii=False, indent=2))
