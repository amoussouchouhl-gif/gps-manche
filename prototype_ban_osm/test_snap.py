import unittest
from snap import Point, RoadGeometry, candidate_roads, point_segment_distance


class SnapTests(unittest.TestCase):
    def test_point_to_segment_distance(self):
        self.assertAlmostEqual(point_segment_distance(Point(5, 3), Point(0, 0), Point(10, 0)), 3)

    def test_nearest_road(self):
        roads = [
            RoadGeometry("main", (Point(0, 0), Point(100, 0))),
            RoadGeometry("other", (Point(0, 40), Point(100, 40))),
        ]
        self.assertEqual(candidate_roads(Point(5, 3), roads)[0].osm_id, "main")

    def test_parallel_roads_ambiguous(self):
        roads = [
            RoadGeometry("a", (Point(0, 0), Point(100, 0))),
            RoadGeometry("b", (Point(0, 6), Point(100, 6))),
        ]
        self.assertEqual(candidate_roads(Point(5, 3), roads), [])

    def test_far_address_not_assigned(self):
        roads = [RoadGeometry("a", (Point(0, 0), Point(10, 0)))]
        self.assertEqual(candidate_roads(Point(5, 100), roads), [])

    def test_degenerate_segment(self):
        self.assertEqual(point_segment_distance(Point(3, 4), Point(0, 0), Point(0, 0)), 5)


if __name__ == "__main__":
    unittest.main()
