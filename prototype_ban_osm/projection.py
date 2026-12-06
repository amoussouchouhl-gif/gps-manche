"""Explicit WGS84 longitude/latitude to Lambert-93 conversion."""
from pyproj import Transformer
from snap import Point
from pipeline import ProjectedBanAddress

_TRANSFORMER = Transformer.from_crs("EPSG:4326", "EPSG:2154", always_xy=True)


def project_ban_address(address):
    if not (-180 <= address.longitude <= 180 and -90 <= address.latitude <= 90):
        raise ValueError("Invalid WGS84 coordinates")
    x, y = _TRANSFORMER.transform(address.longitude, address.latitude)
    return ProjectedBanAddress(address.address_id, address.voie_id,
                               address.commune_id, Point(x, y))
