"""Glue for projected BAN address points and projected OSM road geometries.

Both inputs must use the same metric CRS. This function deliberately does not
claim that geometric closeness establishes road access or the correct street.
"""
from dataclasses import dataclass
from collections import defaultdict
from snap import Point, RoadGeometry, candidate_roads
from matching import AddressMatch


@dataclass(frozen=True)
class ProjectedBanAddress:
    address_id: str
    voie_id: str
    commune_id: str
    position: Point


def candidate_matches(addresses: list[ProjectedBanAddress],
                      roads: list[RoadGeometry],
                      max_distance_m=30.0,
                      ambiguity_margin_m=5.0) -> list[AddressMatch]:
    """Create conservative candidate matches; confidence is NOT estimated.

    Candidates are intentionally assigned confidence 0.0, below the
    propagation threshold, until an independent validation step verifies
    road access, BAN street identity and road topology.
    """
    matches = []
    for address in addresses:
        if not address.address_id or not address.voie_id or not address.commune_id:
            continue
        options = candidate_roads(address.position, roads, max_distance_m, ambiguity_margin_m)
        if options:
            matches.append(AddressMatch(address.voie_id, address.commune_id,
                                        options[0].osm_id, address.address_id, 0.0))
    return matches


def candidate_counts(matches: list[AddressMatch]) -> dict[tuple[str, str], int]:
    """Count distinct addresses per (BAN street ID, commune) candidate group."""
    grouped = defaultdict(set)
    for match in matches:
        grouped[(match.ban_voie_id, match.commune_id)].add(match.address_id)
    return {key: len(ids) for key, ids in grouped.items()}
