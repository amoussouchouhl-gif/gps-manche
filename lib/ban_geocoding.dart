import 'dart:convert';

import 'package:http/http.dart' as http;

/// Search the official live IGN BAN index. Never use the packaged map data
/// as a geocoder and never accept a result outside the Manche.
class BanGeocoding {
  static Future<List<Map<String, dynamic>>> search(String query, {int limit = 10}) async {
    final uri = Uri.https('data.geopf.fr', '/geocodage/search', {
      'q': query.trim(), 'limit': limit.toString(), 'index': 'address', 'depcode': '50',
    });
    final response = await http.get(uri, headers: {'Cache-Control': 'no-cache'})
        .timeout(const Duration(seconds: 12));
    if (response.statusCode != 200) throw StateError('Service BAN HTTP ${response.statusCode}');
    final decoded = jsonDecode(response.body) as Map<String, dynamic>;
    final features = decoded['features'] as List<dynamic>? ?? [];
    return features.whereType<Map<String, dynamic>>().where((feature) {
      final p = feature['properties'];
      final g = feature['geometry'];
      if (p is! Map || g is! Map || !RegExp(r'^50[0-9]{3}$').hasMatch('${p['citycode']}') ||
          g['type'] != 'Point' || g['coordinates'] is! List || p['label'] is! String) return false;
      final c = g['coordinates'] as List;
      return c.length >= 2 && c[0] is num && c[1] is num &&
          (c[0] as num).isFinite && (c[1] as num).isFinite &&
          (c[0] as num) >= -2.1 && (c[0] as num) <= -.5 &&
          (c[1] as num) >= 48.3 && (c[1] as num) <= 50;
    }).toList();
  }
}
