import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'ban_geocoding.dart';
import 'ban_overlay.dart';

void main() => runApp(const MaterialApp(
  title: 'GPS Manche — Carte',
  debugShowCheckedModeBanner: false,
  home: PublicMap(),
));

class PublicMap extends StatefulWidget {
  const PublicMap({super.key});
  @override
  State<PublicMap> createState() => _PublicMapState();
}

class _PublicMapState extends State<PublicMap> {
  final _controller = MapController();
  final _search = TextEditingController();
  Timer? _debounce;
  int _generation = 0;
  bool _ban = true;
  String? _error;
  LatLng? _selected;
  List<Map<String, dynamic>> _results = [];

  @override
  void dispose() {
    _generation++;
    _debounce?.cancel();
    _search.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _query(String text) {
    _debounce?.cancel();
    final generation = ++_generation;
    if (text.trim().length < 3) {
      setState(() { _results = []; _error = null; });
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 350), () async {
      try {
        final results = await BanGeocoding.search(text, limit: 5);
        if (mounted && generation == _generation) {
          setState(() { _results = results; _error = null; });
        }
      } catch (_) {
        if (mounted && generation == _generation) {
          setState(() { _results = []; _error = 'Recherche BAN indisponible'; });
        }
      }
    });
  }

  void _choose(Map<String, dynamic> result) {
    final coordinates = (result['geometry'] as Map)['coordinates'] as List;
    final point = LatLng((coordinates[1] as num).toDouble(), (coordinates[0] as num).toDouble());
    _debounce?.cancel();
    _generation++;
    setState(() {
      _selected = point;
      _search.text = (result['properties'] as Map)['label'].toString();
      _results = [];
      _error = null;
    });
    FocusManager.instance.primaryFocus?.unfocus();
    _controller.move(point, 17);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('GPS Manche — Carte interactive')),
    body: Stack(children: [
      FlutterMap(
        mapController: _controller,
        options: const MapOptions(initialCenter: LatLng(49.115, -1.09), initialZoom: 10),
        children: [
          TileLayer(
            urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
            userAgentPackageName: 'fr.gpsmanche.web',
          ),
          BanOverlayLayer(enabled: _ban),
          if (_selected != null)
            MarkerLayer(markers: [Marker(
              point: _selected!, width: 46, height: 46,
              child: const Icon(Icons.location_pin, size: 44, color: Colors.red),
            )]),
          const RichAttributionWidget(attributions: [
            TextSourceAttribution('© OpenStreetMap contributors'),
          ]),
        ],
      ),
      Positioned(top: 12, left: 12, right: 12, child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Card(child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(
                controller: _search,
                onChanged: _query,
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  hintText: 'Rechercher une adresse dans la Manche',
                  border: OutlineInputBorder(),
                ),
              ),
              if (_error != null) Text(_error!, style: const TextStyle(color: Colors.red)),
              for (final result in _results)
                ListTile(
                  dense: true,
                  title: Text((result['properties'] as Map)['label'].toString()),
                  onTap: () => _choose(result),
                ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Surcouche BAN des voies'),
                value: _ban,
                onChanged: (value) => setState(() => _ban = value),
              ),
            ]),
          )),
        ),
      )),
    ]),
  );
}
