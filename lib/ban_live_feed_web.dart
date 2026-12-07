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
  const BanLiveAddress(this.point, this.id, this.street, this.town, this.commune);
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
  if (response.statusCode != 200) throw StateError('BAN HTTP ${response.statusCode}');
  final bytes = response.bodyBytes;
  if (bytes.length >= 2 && bytes[0] == 31 && bytes[1] == 139) throw StateError('Compressed BAN tile unsupported in browser');
  final decoded = bytes;
  final tile = mvt.VectorTile.fromBuffer(decoded);
  final result = <BanLiveAddress>[];
  for (final layer in tile.layers) {
    if (layer.name != 'adresses' || layer.extent <= 0) continue;
    for (final feature in layer.features) {
      if (feature.type != mvt.VectorTile_GeomType.POINT) continue;
      final tags = <String, String>{};
      for (var i = 0; i + 1 < feature.tags.length; i += 2) {
        final k = feature.tags[i], v = feature.tags[i + 1];
        if (k >= layer.keys.length || v >= layer.values.length) continue;
        final value = layer.values[v];
        if (value.hasStringValue()) tags[layer.keys[k]] = value.stringValue;
      }
      final id = tags['id'], name = tags['nomVoie'], town = tags['nomCommune'], commune = tags['codeCommune'];
      if (id == null || name == null || town == null || commune == null ||
          id.isEmpty || name.isEmpty || !commune.startsWith('50')) continue;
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
      result.add(BanLiveAddress(LatLng(lat, lon), id, name, town, commune));
    }
  }
  return result;
}
