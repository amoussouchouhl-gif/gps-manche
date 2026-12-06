import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

void main() => runApp(const GpsMancheApp());

class GpsMancheApp extends StatelessWidget {
  const GpsMancheApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'GPS Manche',
      theme: ThemeData(colorSchemeSeed: Colors.blue, useMaterial3: true),
      home: const MapScreen(),
      debugShowCheckedModeBanner: false,
    );
  }
}

class MapScreen extends StatefulWidget {
  const MapScreen({super.key});

  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> {
  final MapController _controller = MapController();
  final TextEditingController _search = TextEditingController();
  LatLng? _selected;
  LatLng? _position;
  String _message = 'Recherchez une adresse dans la Manche.';
  bool _busy = false;
  Timer? _timer;
  int _request = 0;
  List<Map<String, dynamic>> _suggestions = [];

  void _suggest(String query) {
    _timer?.cancel();
    final id = ++_request;
    if (query.trim().length < 3) {
      setState(() => _suggestions = []);
      return;
    }
    _timer = Timer(const Duration(milliseconds: 350), () async {
      try {
        final uri = Uri.https('data.geopf.fr', '/geocodage/search',
            {'q': query.trim(), 'limit': '10'});
        final response = await http.get(uri).timeout(const Duration(seconds: 8));
        if (response.statusCode != 200) return;
        final features = (jsonDecode(response.body) as Map<String, dynamic>)['features']
            as List<dynamic>? ?? [];
        final matches = features.cast<Map<String, dynamic>>().where((feature) {
          final p = feature['properties'] as Map<String, dynamic>? ?? {};
          return (p['citycode'] ?? '').toString().startsWith('50') ||
              (p['postcode'] ?? '').toString().startsWith('50');
        }).take(5).toList();
        if (mounted && id == _request) setState(() => _suggestions = matches);
      } catch (_) {
        if (mounted && id == _request) setState(() => _suggestions = []);
      }
    });
  }

  void _selectSuggestion(Map<String, dynamic> feature) {
    final p = feature['properties'] as Map<String, dynamic>? ?? {};
    final coords = (feature['geometry'] as Map<String, dynamic>)['coordinates']
        as List<dynamic>;
    final point = LatLng((coords[1] as num).toDouble(), (coords[0] as num).toDouble());
    _timer?.cancel();
    ++_request;
    setState(() {
      _search.text = (p['label'] ?? '').toString();
      _selected = point;
      _suggestions = [];
      _message = _search.text;
    });
    FocusScope.of(context).unfocus();
    _controller.move(point, 16);
  }


  Future<void> _findAddress() async {
    final query = _search.text.trim();
    if (query.isEmpty) return;
    setState(() => _busy = true);
    try {
      final uri = Uri.https('data.geopf.fr', '/geocodage/search',
          {'q': query, 'limit': '5'});
      final response = await http.get(uri).timeout(const Duration(seconds: 12));
      if (response.statusCode != 200) {
        throw Exception('Service de recherche indisponible');
      }
      final decoded = jsonDecode(response.body) as Map<String, dynamic>;
      final features = decoded['features'] as List<dynamic>? ?? [];
      Map<String, dynamic>? match;
      for (final item in features) {
        final candidate = item as Map<String, dynamic>;
        final props = candidate['properties'] as Map<String, dynamic>? ?? {};
        final postcode = (props['postcode'] ?? '').toString();
        final citycode = (props['citycode'] ?? '').toString();
        if (citycode.startsWith('50') || postcode.startsWith('50')) {
          match = candidate;
          break;
        }
      }
      if (match == null) {
        setState(() => _message = 'Aucune adresse trouvée dans la Manche.');
        return;
      }
      final geometry = match['geometry'] as Map<String, dynamic>;
      final coords = geometry['coordinates'] as List<dynamic>;
      final point = LatLng((coords[1] as num).toDouble(), (coords[0] as num).toDouble());
      final props = match['properties'] as Map<String, dynamic>;
      setState(() {
        _selected = point;
        _message = (props['label'] ?? 'Adresse trouvée').toString();
      });
      _controller.move(point, 16);
    } catch (_) {
      setState(() => _message = 'Recherche impossible. Vérifiez la connexion.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _locate() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        setState(() => _message = 'Activez la localisation du téléphone.');
        return;
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        setState(() => _message = 'Autorisation GPS refusée.');
        return;
      }
      Position p = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.best),
      );
      // Refuse an obviously coarse first fix and wait briefly for a better one.
      if (p.accuracy > 50) {
        setState(() => _message = 'Position imprécise (${p.accuracy.round()} m). Recherche GPS en cours…');
        try {
          p = await Geolocator.getPositionStream(
            locationSettings: const LocationSettings(
              accuracy: LocationAccuracy.best,
              distanceFilter: 0,
            ),
          ).firstWhere((fix) => fix.accuracy <= 50)
              .timeout(const Duration(seconds: 15));
        } catch (_) {
          if (mounted) setState(() => _message =
              'Position encore imprécise. Réessayez dans quelques secondes.');
          return;
        }
      }
      final point = LatLng(p.latitude, p.longitude);
      setState(() {
        _position = point;
        _message = 'Position GPS : précision estimée ±${p.accuracy.round()} m.';
      });
      _controller.move(point, 15);
    } catch (_) {
      setState(() => _message = 'Impossible de lire la position GPS.');
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _search.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('GPS Manche')),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: Row(children: [
            Expanded(child: TextField(
              controller: _search,
              onChanged: _suggest,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _findAddress(),
              decoration: const InputDecoration(
                labelText: 'Adresse ou lieu dans la Manche',
                border: OutlineInputBorder(),
              ),
            )),
            IconButton(
              onPressed: _busy ? null : _findAddress,
              icon: const Icon(Icons.search),
              tooltip: 'Rechercher',
            ),
            IconButton(
              onPressed: _locate,
              icon: const Icon(Icons.my_location),
              tooltip: 'Ma position',
            ),
          ]),
        ),
        if (_suggestions.isNotEmpty)
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 210),
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: _suggestions.length,
              itemBuilder: (context, index) {
                final feature = _suggestions[index];
                final p = feature['properties'] as Map<String, dynamic>? ?? {};
                return ListTile(
                  dense: true,
                  leading: const Icon(Icons.place_outlined),
                  title: Text((p['label'] ?? 'Adresse').toString()),
                  onTap: () => _selectSuggestion(feature),
                );
              },
            ),
          ),
        Expanded(child: FlutterMap(
          mapController: _controller,
          options: const MapOptions(
            initialCenter: LatLng(49.116, -1.09),
            initialZoom: 11,
          ),
          children: [
            TileLayer(
              urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
              userAgentPackageName: 'fr.gpsmanche.app',
            ),
            MarkerLayer(markers: [
              if (_selected != null)
                Marker(point: _selected!, width: 44, height: 44,
                  child: const Icon(Icons.place, size: 42, color: Colors.red)),
              if (_position != null)
                Marker(point: _position!, width: 32, height: 32,
                  child: const Icon(Icons.my_location, size: 30, color: Colors.blue)),
            ]),
            const RichAttributionWidget(
              attributions: [
                TextSourceAttribution('© OpenStreetMap contributors'),
              ],
            ),
          ],
        )),
        Padding(
          padding: const EdgeInsets.all(12),
          child: Text(_message, maxLines: 2, overflow: TextOverflow.ellipsis),
        ),
      ]),
    );
  }
}
