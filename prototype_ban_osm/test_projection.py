import unittest
from ban_import import BanAddress
from projection import project_ban_address


class ProjectionTests(unittest.TestCase):
    def test_lambert93_paris_reference(self):
        # Paris near 2.33722917 E, 48.85296667 N; EPSG:2154
        a = BanAddress("1", "voie", "50001", 2.33722917, 48.85296667)
        p = project_ban_address(a)
        self.assertAlmostEqual(p.position.x, 651367, delta=1000)
        self.assertAlmostEqual(p.position.y, 6861640, delta=1000)

    def test_invalid_coordinates_rejected(self):
        with self.assertRaises(ValueError):
            project_ban_address(BanAddress("1", "v", "50001", 200, 49))


if __name__ == "__main__":
    unittest.main()
