import unittest
from matching import Segment, AddressMatch, propagate_between_junctions


class MatchingTests(unittest.TestCase):
    def test_stops_at_junctions_both_sides(self):
        edges = [
            Segment("left", "L", "A"),
            Segment("a", "A", "B"),
            Segment("b", "B", "C"),
            Segment("c", "C", "D"),
            Segment("right", "D", "R"),
            Segment("side_a", "A", "X"),
            Segment("side_d", "D", "Y"),
        ]
        points = [
            AddressMatch("voie1", "50001", "b", "addr1", 0.99),
            AddressMatch("voie1", "50001", "b", "addr2", 0.98),
        ]
        result = propagate_between_junctions(edges, points)
        self.assertEqual({x.segment_id for x in result}, {"a", "b", "c"})

    def test_requires_two_distinct_addresses(self):
        edges = [Segment("a", "A", "B")]
        matches = [AddressMatch("v", "50", "a", "1", 0.99)]
        self.assertEqual(propagate_between_junctions(edges, matches), [])

    def test_low_confidence_is_ignored(self):
        edges = [Segment("a", "A", "B")]
        matches = [
            AddressMatch("v", "50", "a", "1", 0.99),
            AddressMatch("v", "50", "a", "2", 0.50),
        ]
        self.assertEqual(propagate_between_junctions(edges, matches), [])

    def test_conflicting_names_are_not_assigned(self):
        edges = [Segment("a", "A", "B")]
        matches = [
            AddressMatch("v1", "50", "a", "1", 0.99),
            AddressMatch("v1", "50", "a", "2", 0.99),
            AddressMatch("v2", "50", "a", "3", 0.99),
            AddressMatch("v2", "50", "a", "4", 0.99),
        ]
        self.assertEqual(propagate_between_junctions(edges, matches), [])


    def test_no_propagation_past_first_junction(self):
        edges = [
            Segment("a", "A", "B"),
            Segment("b", "B", "C"),
            Segment("branch", "B", "D"),
            Segment("c", "C", "E"),
        ]
        matches = [
            AddressMatch("v", "50", "a", "1", 0.99),
            AddressMatch("v", "50", "a", "2", 0.99),
        ]
        result = propagate_between_junctions(edges, matches)
        self.assertEqual({x.segment_id for x in result}, {"a"})

    def test_duplicate_address_does_not_count_twice(self):
        edges = [Segment("a", "A", "B")]
        matches = [
            AddressMatch("v", "50", "a", "1", 0.99),
            AddressMatch("v", "50", "a", "1", 0.99),
        ]
        self.assertEqual(propagate_between_junctions(edges, matches), [])

    def test_two_addresses_on_opposite_sides_of_junction_do_not_qualify(self):
        edges = [
            Segment("left", "A", "J"),
            Segment("right", "J", "B"),
            Segment("branch", "J", "C"),
        ]
        matches = [
            AddressMatch("same_voie", "50001", "left", "addr1", 0.99),
            AddressMatch("same_voie", "50001", "right", "addr2", 0.99),
        ]
        self.assertEqual(propagate_between_junctions(edges, matches), [])

    def test_two_addresses_on_disconnected_roads_do_not_qualify(self):
        edges = [Segment("a", "A", "B"), Segment("b", "X", "Y")]
        matches = [
            AddressMatch("same_voie", "50001", "a", "addr1", 0.99),
            AddressMatch("same_voie", "50001", "b", "addr2", 0.99),
        ]
        self.assertEqual(propagate_between_junctions(edges, matches), [])

    def test_unknown_segment_is_rejected(self):
        with self.assertRaises(ValueError):
            propagate_between_junctions(
                [Segment("a", "A", "B")],
                [AddressMatch("v", "50", "missing", "1", 0.99)],
            )


if __name__ == "__main__":
    unittest.main()
