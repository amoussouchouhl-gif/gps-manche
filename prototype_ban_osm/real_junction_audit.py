"""Test actual OSM junction topology with controlled, synthetic BAN seeds.

This does NOT verify real BAN-to-road links. It checks that the propagation
algorithm respects junctions present in the downloaded OSM road graph.
"""
import json
import os
import tempfile
from collections import Counter

import osmium

from geofabrik_audit import BBOX, EXCLUDED, GEOFABRIK_URL, download, inside
from matching import AddressMatch, Segment, propagate_between_junctions


class RealGraph(osmium.SimpleHandler):
    def __init__(self):
        super().__init__()
        self.edges = []

    def way(self, way):
        highway = way.tags.get("highway")
        if not highway or highway in EXCLUDED:
            return
        try:
            nodes = [(str(n.ref), n.lon, n.lat) for n in way.nodes]
        except osmium.InvalidLocationError:
            return
        for index, (a, b) in enumerate(zip(nodes, nodes[1:])):
            if inside(a[1], a[2]) and inside(b[1], b[2]) and a[0] != b[0]:
                self.edges.append(Segment(f"{way.id}:{index}", a[0], b[0]))


def audit():
    with tempfile.TemporaryDirectory() as directory:
        path = os.path.join(directory, "roads.osm.pbf")
        download(GEOFABRIK_URL, path)
        graph = RealGraph()
        graph.apply_file(path, locations=True)
    if not graph.edges:
        raise ValueError("No OSM road edges")
    degree = Counter()
    for edge in graph.edges:
        degree[edge.start] += 1
        degree[edge.end] += 1
    junctions = {node for node, count in degree.items() if count >= 3}
    # Seed an actual edge touching a real intersection. Two distinct synthetic
    # addresses are used ONLY to exercise the graph algorithm, never to
    # approve a BAN name on real data.
    candidates = [edge for edge in graph.edges
                  if edge.start in junctions or edge.end in junctions]
    if not candidates:
        raise ValueError("No real OSM intersection found")
    edge = candidates[0]
    matches = [
        AddressMatch("SYNTHETIC", "50000", edge.osm_id, "test-1", .99),
        AddressMatch("SYNTHETIC", "50000", edge.osm_id, "test-2", .99),
    ]
    assigned = propagate_between_junctions(graph.edges, matches)
    assigned_ids = {item.segment_id for item in assigned}
    if edge.osm_id not in assigned_ids:
        raise AssertionError("Seeded road not assigned")
    # A junction is a hard boundary. No other incident edge at a seeded
    # junction may be assigned merely by crossing that junction.
    by_id = {item.osm_id: item for item in graph.edges}
    for node in (edge.start, edge.end):
        if node in junctions:
            for neighbor in graph.edges:
                if neighbor.osm_id != edge.osm_id and node in (neighbor.start, neighbor.end):
                    if neighbor.osm_id in assigned_ids:
                        raise AssertionError("Propagation crossed a real OSM junction")
    return {"area": "Saint-Lô", "real_osm_edges": len(graph.edges),
            "real_osm_junction_nodes": len(junctions),
            "controlled_seed_edge": edge.osm_id,
            "assigned_edges_within_intersections": len(assigned_ids),
            "junction_boundary_check": "PASS",
            "warning": "Synthetic seeds; does not prove real BAN street-name assignment"}


if __name__ == "__main__":
    print(json.dumps(audit(), ensure_ascii=False, indent=2))
