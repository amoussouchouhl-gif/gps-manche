import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

/// Independent BAN name anchors and explicitly approved road segments.
/// Neither layer modifies OSM data or replaces the routing graph.
class BanOverlayLayer extends StatefulWidget {
  final bool enabled;
  const BanOverlayLayer({super.key, required this.enabled});

  @override
  State<BanOverlayLayer> createState() => _BanOverlayLayerState();
}

class _BanOverlayLayerState extends State<BanOverlayLayer> {
  late final Future<_OverlayData> _data = _load();

  Future<_OverlayData> _load() async {
    final data = jsonDecode(await rootBundle.loadString('assets/ban_manche.json')) as Map<String, dynamic>;
    if (data['schema'] != 1 || data['kind'] != 'ban_address_anchors') {
      throw const FormatException('Format BAN inconnu');
    }
    final anchors = <_BanAnchor>[];
    for (final raw in data['labels'] as List<dynamic>) {
      if (raw is! List || raw.length != 6 || raw[4] is! int || (raw[4] as int) < 2) continue;
      final point = _coordinate(raw[0], raw[1]);
      if (point == null || raw[2] is! String || raw[3] is! String || raw[5] is! String) continue;
      if ((raw[2] as String).trim().isEmpty) continue;
      anchors.add(_BanAnchor(point, raw[2] as String, raw[3] as String, raw[5] as String));
    }
    final approved = <_ApprovedSegment>[];
    final source = jsonDecode(await rootBundle.loadString('assets/ban_osm_approved.json')) as Map<String, dynamic>;
    if (source['schema'] == 1) {
      final rows = source['segments'] as List<dynamic>;
      final counts = <String, int>{};
      for (final row in rows) {
        if (row is Map<String, dynamic> && row['segment_osm_id'] is String) {
          final id = row['segment_osm_id'] as String;
          counts[id] = (counts[id] ?? 0) + 1;
        }
      }
      for (final row in rows) {
        if (row is! Map<String, dynamic>) continue;
        final segment = _ApprovedSegment.parse(row);
        if (segment != null && counts[segment.id] == 1) approved.add(segment);
      }
    }
    return _OverlayData(anchors, approved);
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return const SizedBox.shrink();
    final camera = MapCamera.of(context);
    if (camera.zoom < 15.5) return const SizedBox.shrink();
    return FutureBuilder<_OverlayData>(
      future: _data,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return const Align(alignment: Alignment.topLeft, child: Padding(
            padding: EdgeInsets.all(8),
            child: Material(color: Colors.white, child: Text('Surcouche BAN indisponible')),
          ));
        }
        if (!snapshot.hasData) return const SizedBox.shrink();
        final data = snapshot.data!;
        final bounds = camera.visibleBounds;
        final center = camera.center;
        final visible = data.anchors.where((entry) => bounds.contains(entry.point)).toList()
          ..sort((a, b) => _square(a.point, center).compareTo(_square(b.point, center)));
        final segments = data.approved.where((entry) =>
            entry.points.any(bounds.contains)).toList();
        final markers = <Marker>[];
        final occupied = <LatLng>[];
        final used = <String>{};
        final metresPerPixel = 156543.03392 * math.cos(center.latitude * math.pi / 180) /
            math.pow(2, camera.zoom);
        final separation = 155 * metresPerPixel;
        const distance = Distance(roundResult: false);
        bool place(LatLng point) {
          if (occupied.any((p) => distance.as(LengthUnit.Meter, p, point) < separation)) return false;
          occupied.add(point);
          return true;
        }
        for (final segment in segments) {
          final point = segment.points[segment.points.length ~/ 2];
          if (markers.length >= 30 || !bounds.contains(point) || !place(point)) continue;
          markers.add(_marker(point, segment.name, verified: true));
        }
        for (final entry in visible) {
          if (markers.length >= 30) break;
          if (used.contains(entry.key) || !place(entry.point)) continue;
          used.add(entry.key);
          markers.add(_marker(entry.point, entry.name, verified: false, town: entry.town));
        }
        return IgnorePointer(child: Stack(fit: StackFit.expand, children: [
          if (segments.isNotEmpty)
            PolylineLayer(polylines: [
              for (final segment in segments)
                Polyline(points: segment.points, strokeWidth: 4, color: const Color(0xff118477)),
            ]),
          MarkerLayer(markers: markers),
        ]));
      },
    );
  }

  Marker _marker(LatLng point, String name, {required bool verified, String? town}) => Marker(
    point: point, width: 146, height: 38, rotate: true,
    child: Semantics(label: town == null ? 'Voie BAN vérifiée : $name' : 'Repère BAN : $name, $town', child: Center(child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
      decoration: BoxDecoration(
        color: verified ? const Color(0xffd8f5e9) : const Color(0xfff1fffa),
        borderRadius: BorderRadius.circular(5),
        border: Border.all(color: const Color(0xff118477)),
      ),
      child: Text(verified ? 'BAN ✓ $name' : 'BAN · $name',
        textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 10, height: 1.1, color: Color(0xff07564e), fontWeight: FontWeight.w600)),
    ))),
  );

  double _square(LatLng a, LatLng b) {
    final x = a.longitude - b.longitude;
    final y = a.latitude - b.latitude;
    return x * x + y * y;
  }
}

LatLng? _coordinate(dynamic lat, dynamic lon) {
  if (lat is! num || lon is! num || !lat.isFinite || !lon.isFinite ||
      lat < 48.3 || lat > 50 || lon < -2.1 || lon > -0.5) return null;
  return LatLng(lat.toDouble(), lon.toDouble());
}

class _BanAnchor {
  final LatLng point;
  final String name, town, key;
  const _BanAnchor(this.point, this.name, this.town, this.key);
}

class _OverlayData {
  final List<_BanAnchor> anchors;
  final List<_ApprovedSegment> approved;
  const _OverlayData(this.anchors, this.approved);
}

class _ApprovedSegment {
  final String id, name;
  final List<LatLng> points;
  const _ApprovedSegment(this.id, this.name, this.points);

  static _ApprovedSegment? parse(Map<String, dynamic> row) {
    // Only the curated approved manifest may authorize a road label.
    if (row['status'] != 'approved' || row['confidence'] is! num ||
        (row['confidence'] as num) < .85 || (row['confidence'] as num) > 1) return null;
    for (final field in ['segment_osm_id', 'ban_voie_id', 'commune_id', 'nom_affiche', 'provenance', 'date']) {
      if (row[field] is! String || (row[field] as String).trim().isEmpty) return null;
    }
    if (!(row['commune_id'] as String).startsWith('50') ||
        DateTime.tryParse(row['date'] as String) == null ||
        row['evidence'] is! List || row['geometry'] is! List) return null;
    final sources = <String>{};
    for (final item in row['evidence'] as List) {
      if (item is Map && item['address_id'] is String && item['verification'] is String &&
          (item['address_id'] as String).trim().isNotEmpty &&
          (item['verification'] as String).trim().isNotEmpty) {
        sources.add(item['address_id'] as String);
      }
    }
    if (sources.length < 2) return null;
    final points = <LatLng>[];
    for (final item in row['geometry'] as List) {
      if (item is! List || item.length != 2) return null;
      final point = _coordinate(item[0], item[1]);
      if (point == null) return null;
      points.add(point);
    }
    if (points.length < 2) return null;
    return _ApprovedSegment(row['segment_osm_id'] as String, row['nom_affiche'] as String, points);
  }
}
