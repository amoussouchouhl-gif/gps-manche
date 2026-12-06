import json
import unittest
from geojson_import import read_roads_geojson


class GeoJsonImportTests(unittest.TestCase):
    def test_reads_projected_road(self):
        data = {
            "type": "FeatureCollection",
            "metadata": {"crs": "EPSG:2154"},
            "features": [{"type": "Feature", "properties": {"osm_id": "123"},
                          "geometry": {"type": "LineString", "coordinates": [[360000, 6900000], [360100, 6900000]]}}],
        }
        self.assertEqual(read_roads_geojson(json.dumps(data))[0].osm_id, "123")

    def test_rejects_unprojected_geojson(self):
        data = {"type": "FeatureCollection", "features": []}
        with self.assertRaises(ValueError):
            read_roads_geojson(json.dumps(data))

    def test_rejects_duplicate_osm_id(self):
        feature = {"type": "Feature", "properties": {"osm_id": "1"},
                   "geometry": {"type": "LineString", "coordinates": [[0, 0], [1, 1]]}}
        data = {"type": "FeatureCollection", "metadata": {"crs": "EPSG:2154"},
                "features": [feature, feature]}
        with self.assertRaises(ValueError):
            read_roads_geojson(json.dumps(data))


if __name__ == "__main__":
    unittest.main()
