"""Prototype déterministe de propagation d'un nom BAN sur un graphe routier.

Les correspondances initiales entre adresses BAN et segments OSM sont fournies
par une étape de rattachement géographique, encore à développer. Ce module ne
déduit PAS une route à partir de la seule proximité de deux adresses.
"""
from dataclasses import dataclass
from collections import defaultdict


@dataclass(frozen=True)
class Segment:
    osm_id: str
    start: str
    end: str
    existing_name: str = ""
    routable: bool = True


@dataclass(frozen=True)
class AddressMatch:
    ban_voie_id: str
    commune_id: str
    segment_id: str
    address_id: str
    confidence: float


@dataclass(frozen=True)
class Assignment:
    segment_id: str
    ban_voie_id: str
    commune_id: str
    confidence: float


def propagate_between_junctions(segments, matches, min_confidence=0.85):
    """Return safe assignments for unambiguous seeded segments.

    A junction is a graph vertex with more than two routable incident
    segments. A dead end also terminates traversal. An edge is traversed
    only if its intermediate vertex has degree exactly two. Conflicting
    BAN seeds block propagation; conflicts remain unassigned.
    """
    by_id = {s.osm_id: s for s in segments}
    if len(by_id) != len(segments):
        raise ValueError("Duplicate OSM segment identifier")
    incident = defaultdict(list)
    for s in segments:
        if s.routable:
            incident[s.start].append(s.osm_id)
            incident[s.end].append(s.osm_id)
    grouped = defaultdict(lambda: defaultdict(set))
    for m in matches:
        if not 0 <= m.confidence <= 1:
            raise ValueError("Confidence must be between zero and one")
        if m.segment_id not in by_id:
            raise ValueError("Unknown OSM segment")
        if m.confidence >= min_confidence and by_id[m.segment_id].routable:
            grouped[(m.ban_voie_id, m.commune_id)][m.segment_id].add(m.address_id)
    # First split the road graph into stretches bounded by intersections.
    # Two BAN addresses must belong to the SAME stretch; otherwise two
    # unrelated addresses could incorrectly authorize two distant roads.
    components = []
    component_of = {}
    for sid, segment in by_id.items():
        if not segment.routable or sid in component_of:
            continue
        component = set()
        stack = [sid]
        while stack:
            current = stack.pop()
            if current in component:
                continue
            component.add(current)
            edge = by_id[current]
            for vertex in (edge.start, edge.end):
                neighbors = incident[vertex]
                if len(neighbors) == 2:
                    stack.extend(n for n in neighbors if n != current)
        index = len(components)
        components.append(component)
        for member in component:
            component_of[member] = index

    candidates = defaultdict(set)
    for key, seeds in grouped.items():
        addresses_by_component = defaultdict(set)
        for sid, address_ids in seeds.items():
            addresses_by_component[component_of[sid]].update(address_ids)
        for index, address_ids in addresses_by_component.items():
            if len(address_ids) >= 2:
                for sid in components[index]:
                    candidates[sid].add(key)
    return [
        Assignment(sid, next(iter(keys))[0], next(iter(keys))[1], min_confidence)
        for sid, keys in sorted(candidates.items())
        if len(keys) == 1
    ]
