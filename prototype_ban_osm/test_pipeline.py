import unittest
from pipeline import ProjectedBanAddress, candidate_matches, candidate_counts
from snap import Point, RoadGeometry
from matching import Segment, propagate_between_junctions


class PipelineTests(unittest.TestCase):
    def test_candidates_not_automatically_trusted(self):
        roads = [RoadGeometry("r", (Point(0, 0), Point(100, 0)))]
        addresses = [
            ProjectedBanAddress("1", "voie", "50001", Point(10, 3)),
            ProjectedBanAddress("2", "voie", "50001", Point(20, 2)),
        ]
        candidates = candidate_matches(addresses, roads)
        self.assertEqual(len(candidates), 2)
        self.assertEqual(candidate_counts(candidates)[("voie", "50001")], 2)
        self.assertTrue(all(c.confidence == 0 for c in candidates))
        self.assertEqual(
            propagate_between_junctions([Segment("r", "a", "b")], candidates),
            [],
        )

    def test_ambiguous_parallel_roads_not_matched(self):
        roads = [
            RoadGeometry("r1", (Point(0, 0), Point(100, 0))),
            RoadGeometry("r2", (Point(0, 6), Point(100, 6))),
        ]
        address = ProjectedBanAddress("1", "voie", "50001", Point(10, 3))
        self.assertEqual(candidate_matches([address], roads), [])

    def test_distinct_address_count(self):
        from matching import AddressMatch
        matches = [
            AddressMatch("v", "50001", "r", "a", 0),
            AddressMatch("v", "50001", "r", "a", 0),
            AddressMatch("v", "50001", "r", "b", 0),
        ]
        self.assertEqual(candidate_counts(matches)[("v", "50001")], 2)


if __name__ == "__main__":
    unittest.main()
