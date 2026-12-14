import 'dart:io';
import 'dart:math' as math;

import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:vector_tile/raw/proto/vector_tile.pb.dart' as mvt;

/// The BAN publication feed serves z10–14. Read z14 and overzoom locally.
const banTileZoom = 14;
const _n = 1 << banTileZoom;

class BanLiveAddress {
  final LatLng point;
  final String id, street, town, commune;
  final bool isToponym;
  const BanLiveAddress(this.point, this.id, this.street, this.town, this.commune,
      {this.isToponym = false});
}

int _tileX(double lon) => ((lon + 180) / 360 * _n).floor().clamp(0, _n - 1).toInt();
int _tileY(double lat) {
  final r = lat.clamp(-85.0, 85.0) * math.pi / 180;
  return ((1 - math.log(math.tan(r) + 1 / math.cos(r)) / math.pi) / 2 * _n)
      .floor().clamp(0, _n - 1).toInt();
}

/// No coordinates beyond the visible map are requested.
List<String> banTiles(double south, double west, double north, double east) {
  if (north < 48.3 || south > 50 || east < -2.1 || west > -.5) return [];
  final left = _tileX(math.max(west, -2.1)), right = _tileX(math.min(east, -.5));
  final top = _tileY(math.min(north, 50)), bottom = _tileY(math.max(south, 48.3));
  final tiles = <String>[];
  for (var y = top; y <= bottom; y++) {
    for (var x = left; x <= right; x++) {
      tiles.add('$x/$y');
    }
  }
  // A large screen or unusual map extent must not trigger a bulk download.
  if (tiles.length > 25) return [];
  return tiles;
}

Future<List<BanLiveAddress>> fetchBanTile(http.Client client, String key) async {
  final parts = key.split('/').map(int.parse).toList();
  final x = parts[0], y = parts[1];
  final uri = Uri.https('plateforme.adresse.data.gouv.fr', '/tiles/ban/$banTileZoom/$x/$y.pbf');
  final response = await client.get(uri, headers: {'Cache-Control': 'no-cache'})
      .timeout(const Duration(seconds: 12));
  if (response.statusCode != 200) throw HttpException('BAN HTTP ${response.statusCode}');
  final bytes = response.bodyBytes;
  final decoded = bytes.length >= 2 && bytes[0] == 31 && bytes[1] == 139 ? gzip.decode(bytes) : bytes;
  return decodeBanTile(decoded, x, y);
}

/// Decode both official layers from the same response, without extra requests.
List<BanLiveAddress> decodeBanTile(List<int> decoded, int x, int y) {
  final tile = mvt.VectorTile.fromBuffer(decoded);
  final result = <BanLiveAddress>[];
  for (final layer in tile.layers) {
    final isToponym = layer.name == 'toponymes';
    if ((!isToponym && layer.name != 'adresses') || layer.extent <= 0) continue;
    for (final feature in layer.features) {
      if (feature.type != mvt.VectorTile_GeomType.POINT) continue;
      final tags = <String, String>{};
      for (var i = 0; i + 1 < feature.tags.length; i += 2) {
        final k = feature.tags[i], v = feature.tags[i + 1];
        if (k >= layer.keys.length || v >= layer.values.length) continue;
        final value = layer.values[v];
        final key = layer.keys[k];
        if (value.hasStringValue()) {
          tags[key] = value.stringValue;
        } else if (key == 'nbNumeros') {
          if (value.hasUintValue()) {
            tags[key] = value.uintValue.toString();
          } else if (value.hasIntValue()) {
            tags[key] = value.intValue.toString();
          } else if (value.hasSintValue()) {
            tags[key] = value.sintValue.toString();
          } else if (value.hasDoubleValue()) {
            tags[key] = value.doubleValue.toString();
          } else if (value.hasFloatValue()) {
            tags[key] = value.floatValue.toString();
          }
        }
      }
      final name = tags['nomVoie'], commune = tags['codeCommune'];
      if (name == null || commune == null ||
          name.trim().isEmpty || !commune.startsWith('50')) continue;
      final town = tags['nomCommune'] ?? (isToponym ? commune : null);
      final id = tags['id'] ?? (isToponym ? '$commune|$name' : null);
      if (id == null || town == null || id.isEmpty) continue;
      if (isToponym) {
        final count = num.tryParse(tags['nbNumeros'] ?? '');
        final type = tags['type'];
        // Missing counts are retained, as on the public map. The official
        // toponym is a point, not an inferred link to an OSM road segment.
        if (count != null && count > 0 && type != 'lieu-dit' && type != 'lieudit') continue;
      }
      final g = feature.geometry;
      // Point geometry starts with MoveTo (command id 1); first point only.
      if (g.length < 3 || (g[0] & 7) != 1 || (g[0] >> 3) < 1) continue;
      int zigzag(int v) => (v >> 1) ^ -(v & 1);
      final px = x + zigzag(g[1]) / layer.extent;
      final py = y + zigzag(g[2]) / layer.extent;
      final lon = px / _n * 360 - 180;
      final v = math.pi * (1 - 2 * py / _n);
      final lat = math.atan((math.exp(v) - math.exp(-v)) / 2) * 180 / math.pi;
      if (lat < 48.3 || lat > 50 || lon < -2.1 || lon > -.5) continue;
      result.add(BanLiveAddress(LatLng(lat, lon), id, name, town, commune,
          isToponym: isToponym));
    }
  }
  return result;
}
