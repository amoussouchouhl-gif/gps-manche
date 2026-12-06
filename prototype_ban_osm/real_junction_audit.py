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
    # Exercise many real intersection approaches, using synthetic BAN seeds.
    # Sample different junctions rather than several edges of the same node.
    incident = {}
    for edge in graph.edges:
        incident.setdefault(edge.start, []).append(edge.osm_id)
        incident.setdefault(edge.end, []).append(edge.osm_id)
    edges_by_id = {edge.osm_id: edge for edge in graph.edges}
    selected = []
    for node in sorted(junctions):
        selected.append((node, edges_by_id[incident[node][0]]))
        if len(selected) == 50:
            break
    if not selected:
        raise ValueError("No real OSM intersection found")
    total_assigned = 0
    for case_number, (junction, edge) in enumerate(selected):
        matches = [
            AddressMatch("SYNTHETIC", "50000", edge.osm_id,
                         f"test-{case_number}-1", .99),
            AddressMatch("SYNTHETIC", "50000", edge.osm_id,
                         f"test-{case_number}-2", .99),
        ]
        assigned_ids = {
            item.segment_id
            for item in propagate_between_junctions(graph.edges, matches)
        }
        if edge.osm_id not in assigned_ids:
            raise AssertionError(f"Seed not assigned in case {case_number}")
        for other in incident[junction]:
            if other != edge.osm_id and other in assigned_ids:
                raise AssertionError(
                    f"Crossed real OSM junction {junction}, case {case_number}"
                )
        # Also verify every intersection touched by any assigned edge.
        # An assigned stretch must never contain two distinct edges incident
        # to the same junction, except when separately seeded (not here).
        for assigned_id in assigned_ids:
            segment = edges_by_id[assigned_id]
            for endpoint in (segment.start, segment.end):
                if endpoint in junctions:
                    if any(other != assigned_id and other in assigned_ids
                           for other in incident[endpoint]):
                        raise AssertionError(
                            f"Crossed junction {endpoint}, case {case_number}"
                        )
        total_assigned += len(assigned_ids)
    return {"area": "Saint-Lô", "real_osm_edges": len(graph.edges),
            "real_osm_junction_nodes": len(junctions),
            "controlled_junction_cases": len(selected),
            "total_assigned_edges_across_cases": total_assigned,
            "junction_boundary_check": "PASS",
            "warning": "Synthetic seeds; does not prove real BAN street-name assignment"}


if __name__ == "__main__":
    print(json.dumps(audit(), ensure_ascii=False, indent=2))
