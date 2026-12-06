"""Independent validation gate for BAN-to-OSM candidate assignments.

The geometric nearest-road candidate is never sufficient on its own.
Human or independently verified evidence must explicitly approve the
address-to-road relationship before a candidate can seed propagation.
"""
from dataclasses import dataclass
from matching import AddressMatch


@dataclass(frozen=True)
class VerifiedLink:
    address_id: str
    osm_id: str
    ban_voie_id: str
    commune_id: str
    evidence: str


def approve_candidates(candidates: list[AddressMatch],
                       verified: list[VerifiedLink]) -> list[AddressMatch]:
    """Only exact, independently verified links are assigned high confidence.

    Conflicting evidence for the same address is discarded; duplicate
    candidates do not create extra proof. Evidence must be nonempty.
    """
    evidence_by_address = {}
    conflicts = set()
    for item in verified:
        if not item.evidence.strip():
            continue
        identity = (item.osm_id, item.ban_voie_id, item.commune_id)
        if item.address_id in evidence_by_address and evidence_by_address[item.address_id] != identity:
            conflicts.add(item.address_id)
        else:
            evidence_by_address[item.address_id] = identity
    result = []
    seen = set()
    for candidate in candidates:
        identity = (candidate.segment_id, candidate.ban_voie_id, candidate.commune_id)
        if (candidate.address_id not in conflicts
                and evidence_by_address.get(candidate.address_id) == identity
                and (candidate.address_id, identity) not in seen):
            result.append(AddressMatch(candidate.ban_voie_id, candidate.commune_id,
                                       candidate.segment_id, candidate.address_id, 1.0))
            seen.add((candidate.address_id, identity))
    return result
