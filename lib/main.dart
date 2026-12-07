import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_tts/flutter_tts.dart';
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
  List<LatLng> _route = [];
  List<Map<String, dynamic>> _maneuvers = [];
  int _nextManeuver = 0;
  double? _distanceToTurn;
  double? _remainingMeters;
  double? _speedKmh;
  Timer? _speedTimeout;
  double? _routeLengthMeters;
  double? _routeDurationSeconds;
  bool _routing = false;
  String _message = 'Recherchez une adresse dans la Manche.';
  bool _busy = false;
  Timer? _timer;
  StreamSubscription<Position>? _positionSubscription;
  bool _following = false;
  bool _navigationMode = false;
  double _heading = 0;
  bool _startingNavigation = false;
  int _offRouteFixes = 0;
  DateTime? _lastRecalculation;
  final FlutterTts _tts = FlutterTts();
  bool _voiceEnabled = true;
  int _voiceStep = -1;
  int _voiceStage = 0;
  int _voiceEpoch = 0;
  bool _voiceBusy = false;
  bool _arrived = false;
  bool _departurePending = false;
  bool _arrivalPending = false;
  int _request = 0;

  void _stopVoice() {
    _voiceEpoch++;
    _voiceStep = -1;
    _voiceStage = 0;
    unawaited(_silence());
  }

  Future<void> _silence() async {
    try { await _tts.stop(); } catch (_) {}
  }

  Future<void> _speak(String text) async {
    if (!_voiceEnabled || !_navigationMode || _voiceBusy || !mounted) return;
    final epoch = _voiceEpoch;
    _voiceBusy = true;
    try {
      if (await _tts.setLanguage('fr-FR') != 1) return;
      await _tts.setSpeechRate(0.48);
      await _tts.setVolume(1.0);
      if (!mounted || epoch != _voiceEpoch || !_voiceEnabled || !_navigationMode) return;
      await _tts.awaitSpeakCompletion(true);
      if (!mounted || epoch != _voiceEpoch || !_voiceEnabled || !_navigationMode) return;
      await _tts.speak(text);
    } catch (_) {
      // Visual guidance remains available when the Android voice is unavailable.
    } finally {
      _voiceBusy = false;
      if (mounted) _announceTripEvents();
    }
  }

  void _announceTripEvents() {
    if (!mounted || !_navigationMode || !_following || !_voiceEnabled || _voiceBusy) return;
    if (_departurePending) {
      _departurePending = false;
      unawaited(_speak('C’est parti !'));
    } else if (_arrivalPending) {
      _arrivalPending = false;
      unawaited(_speak('Vous êtes arrivé à destination.'));
    }
  }

  void _announceGuidance() {
    if (!_navigationMode || !_following || _routing ||
        _maneuvers.isEmpty || _distanceToTurn == null) return;
    final meters = _distanceToTurn!;
    final step = _maneuvers[_nextManeuver];
    final arrival = step['type'] == 'arrive';
    if (_voiceStep != _nextManeuver) {
      _voiceStep = _nextManeuver;
      _voiceStage = 0;
    }
    if (arrival && meters <= 20 && (_remainingMeters ?? double.infinity) <= 40 && !_arrived) {
      setState(() => _arrived = true);
      _voiceStage = 3;
      _arrivalPending = _voiceEnabled;
      _announceTripEvents();
      return;
    }
    if (_arrived || !_voiceEnabled || _voiceBusy || _departurePending) return;
    final stage = meters <= 60 ? 2 : (meters <= 300 ? 1 : 0);
    if (stage == 0 || stage <= _voiceStage) return;
    _voiceStage = stage;
    final instruction = arrival ? 'vous arriverez à destination' : step['text'] as String;
    final rounded = (meters / 10).round() * 10;
    final prefix = rounded <= 10 ? '' : 'Dans $rounded mètres, ';
    unawaited(_speak('$prefix$instruction.'));
  }

  void _toggleVoice() {
    setState(() => _voiceEnabled = !_voiceEnabled);
    _departurePending = false;
    _arrivalPending = false;
    _stopVoice();
    // Resume announcements on the next reliable GPS fix.
  }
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
    _departurePending = false;
    _arrivalPending = false;
    _stopVoice();
    _timer?.cancel();
    ++_request;
    setState(() {
      _search.text = (p['label'] ?? '').toString();
      _selected = point;
      _route = [];
      _navigationMode = false;
      _maneuvers = [];
      _distanceToTurn = null;
      _remainingMeters = null;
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
      _departurePending = false;
      _arrivalPending = false;
      _stopVoice();
      setState(() {
        _selected = point;
        _route = [];
        _navigationMode = false;
        _maneuvers = [];
        _distanceToTurn = null;
        _remainingMeters = null;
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
      _updateGuidance(point);
      _controller.move(point, 15);
    } catch (_) {
      setState(() => _message = 'Impossible de lire la position GPS.');
    }
  }


  Future<void> _toggleFollowing() async {
    if (_following) {
      _stopVoice();
      await _positionSubscription?.cancel();
      _positionSubscription = null;
      if (mounted) setState(() {
        _following = false;
        _message = 'Suivi GPS arrêté.';
      });
      return;
    }
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        if (mounted) setState(() => _message = 'Activez la localisation du téléphone.');
        return;
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        if (mounted) setState(() => _message = 'Autorisation GPS refusée.');
        return;
      }
      await _positionSubscription?.cancel();
      _positionSubscription = Geolocator.getPositionStream(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.bestForNavigation,
          distanceFilter: 5,
        ),
      ).listen((fix) {
        if (!mounted || !_following || fix.accuracy > 100) return;
        final point = LatLng(fix.latitude, fix.longitude);
        _speedTimeout?.cancel();
        _speedTimeout = Timer(const Duration(seconds: 10), () {
          if (mounted) setState(() => _speedKmh = null);
        });
        setState(() {
          _speedKmh = fix.accuracy <= 25 && fix.speed.isFinite && fix.speed >= 0
              ? fix.speed * 3.6 : null;
          _position = point;
          if (fix.accuracy <= 25) _updateGuidance(point);
          _message = 'Suivi GPS actif : précision ±${fix.accuracy.round()} m.';
        });
        if (_navigationMode && _route.isNotEmpty) {
          _moveNavigationCamera(point, fix);
          _checkOffRoute(point, fix);
          _announceTripEvents();
          if (fix.accuracy <= 25 && _offRouteFixes == 0) _announceGuidance();
        } else {
          _controller.move(point, _controller.camera.zoom < 15 ? 16 : _controller.camera.zoom);
        }
      }, onError: (Object error) {
        if (mounted) setState(() {
          _following = false;
          _message = 'Suivi GPS interrompu. Réessayez.';
        });
        _positionSubscription?.cancel();
        _positionSubscription = null;
      });
      if (mounted) setState(() {
        _following = true;
        _message = 'Recherche de la position GPS en continu…';
      });
    } catch (_) {
      if (mounted) setState(() => _message = 'Impossible de démarrer le suivi GPS.');
    }
  }

  void _checkOffRoute(LatLng point, Position fix) {
    if (_arrived || _routing || _startingNavigation || _route.length < 2 ||
        fix.accuracy > 25 || !_navigationMode) {
      _offRouteFixes = 0;
      return;
    }
    // Local metric projection onto each route segment, not just its vertices.
    const distance = Distance();
    final latitudeScale = distance.as(LengthUnit.Meter, point,
        LatLng(point.latitude + 0.001, point.longitude)) / 0.001;
    final longitudeScale = distance.as(LengthUnit.Meter, point,
        LatLng(point.latitude, point.longitude + 0.001)) / 0.001;
    var nearestSquared = double.infinity;
    for (var i = 0; i < _route.length - 1; i++) {
      final a = _route[i];
      final b = _route[i + 1];
      final ax = (a.longitude - point.longitude) * longitudeScale;
      final ay = (a.latitude - point.latitude) * latitudeScale;
      final dx = (b.longitude - a.longitude) * longitudeScale;
      final dy = (b.latitude - a.latitude) * latitudeScale;
      final lengthSquared = dx * dx + dy * dy;
      final t = lengthSquared == 0 ? 0.0 :
          (-(ax * dx + ay * dy) / lengthSquared).clamp(0.0, 1.0).toDouble();
      final x = ax + t * dx;
      final y = ay + t * dy;
      final squared = x * x + y * y;
      if (squared < nearestSquared) nearestSquared = squared;
    }
    if (nearestSquared <= 60 * 60) {
      _offRouteFixes = 0;
      return;
    }
    _offRouteFixes++;
    final now = DateTime.now();
    if (_offRouteFixes < 3 || (_lastRecalculation != null &&
        now.difference(_lastRecalculation!).inSeconds < 30)) return;
    _offRouteFixes = 0;
    _lastRecalculation = now;
    unawaited(_calculateRoute(recalculating: true));
  }

  void _moveNavigationCamera(LatLng point, Position fix) {
    // At low speed the compass heading is noisy: retain the previous bearing.
    if (fix.speed >= 2.0 && fix.heading.isFinite && fix.heading >= 0) {
      _heading = fix.heading;
    }
    final turnNear = _distanceToTurn != null && _distanceToTurn! < 180;
    final zoom = turnNear ? 17.5 : (fix.speed >= 17 ? 15.5 : 16.5);
    _controller.move(point, zoom);
    _controller.rotate(-_heading);
  }

  Future<void> _toggleNavigationMode() async {
    if (_navigationMode) {
      _stopVoice();
      _departurePending = false;
      _arrivalPending = false;
      setState(() => _navigationMode = false);
      _controller.rotate(0);
      return;
    }
    if (_route.isEmpty) {
      setState(() => _message = 'Calculez d’abord un trajet avec Y aller.');
      return;
    }
    setState(() => _navigationMode = true);
    if (_position != null) {
      _controller.move(_position!, 17);
      _controller.rotate(-_heading);
    }
    if (!_following) await _toggleFollowing();
  }

  String _instruction(Map<String, dynamic> maneuver) {
    final type = (maneuver['type'] ?? '').toString();
    final modifier = (maneuver['modifier'] ?? '').toString();
    if (type == 'arrive') return 'Destination à venir';
    if (type == 'depart') return 'Prenez la route';
    if (type == 'roundabout' || type == 'rotary') {
      final exit = maneuver['exit'];
      return exit == null ? 'Entrez dans le rond-point' : 'Au rond-point, prenez la sortie $exit';
    }
    if (modifier.contains('left')) return 'Tournez à gauche';
    if (modifier.contains('right')) return 'Tournez à droite';
    if (modifier == 'uturn') return 'Faites demi-tour';
    if (type == 'continue' || type == 'new name') return 'Continuez tout droit';
    if (type == 'merge') return 'Insérez-vous sur la voie';
    if (type == 'fork') return 'Suivez la bifurcation';
    return 'Continuez sur la route';
  }

  String _formatDistance(double meters) => meters >= 1000
      ? '${(meters / 1000).toStringAsFixed(1)} km'
      : '${(meters / 10).round() * 10} m';

  void _updateGuidance(LatLng point) {
    if (_maneuvers.isEmpty || _route.isEmpty) return;
    const distance = Distance();
    // Find the nearest point of the displayed route to estimate remaining distance.
    var nearest = 0;
    var best = double.infinity;
    for (var i = 0; i < _route.length; i++) {
      final d = distance.as(LengthUnit.Meter, point, _route[i]);
      if (d < best) {
        best = d;
        nearest = i;
      }
    }
    var remaining = distance.as(LengthUnit.Meter, point, _route[nearest]);
    for (var i = nearest; i < _route.length - 1; i++) {
      remaining += distance.as(LengthUnit.Meter, _route[i], _route[i + 1]);
    }
    _remainingMeters = remaining;
    // Advance only after reaching a maneuver, never skip based on an inaccurate fix.
    while (_nextManeuver < _maneuvers.length - 1) {
      final location = _maneuvers[_nextManeuver]['point'] as LatLng;
      if (distance.as(LengthUnit.Meter, point, location) > 35) break;
      _nextManeuver++;
    }
    _distanceToTurn = distance.as(
      LengthUnit.Meter, point, _maneuvers[_nextManeuver]['point'] as LatLng);
  }

  Future<void> _calculateRoute({bool recalculating = false}) async {
    if (_startingNavigation) return;
    if (_selected == null) {
      setState(() => _message = 'Choisissez une destination.');
      return;
    }
    if (_position == null) {
      setState(() => _startingNavigation = true);
      await _locate();
      if (mounted) setState(() => _startingNavigation = false);
      if (!mounted || _position == null) {
        if (mounted) setState(() => _message =
            'Position GPS nécessaire : activez la localisation puis réessayez.');
        return;
      }
    }
    if (_routing) return;
    setState(() {
      _routing = true;
      if (recalculating) _message = 'Recalcul de l’itinéraire en cours…';
    });
    if (recalculating) {
      _stopVoice();
      unawaited(_speak('Recalcul de l’itinéraire.'));
    }
    try {
      final start = _position!;
      final end = _selected!;
      // Public OSRM demo endpoint: prototype only, not a production SLA.
      final coordinates =
          '${start.longitude},${start.latitude};${end.longitude},${end.latitude}';
      final uri = Uri.https('router.project-osrm.org',
          '/route/v1/driving/$coordinates',
          {'overview': 'full', 'geometries': 'geojson', 'steps': 'true'});
      final response = await http.get(uri).timeout(const Duration(seconds: 20));
      if (response.statusCode != 200) throw Exception('HTTP');
      final payload = jsonDecode(response.body) as Map<String, dynamic>;
      final routes = payload['routes'] as List<dynamic>? ?? [];
      if (payload['code'] != 'Ok' || routes.isEmpty) throw Exception('No route');
      final route = routes.first as Map<String, dynamic>;
      final geometry = route['geometry'] as Map<String, dynamic>;
      final coordinatesList = geometry['coordinates'] as List<dynamic>;
      final points = coordinatesList.map((raw) {
        final xy = raw as List<dynamic>;
        return LatLng((xy[1] as num).toDouble(), (xy[0] as num).toDouble());
      }).toList();
      if (!mounted || points.isEmpty || _selected != end || (recalculating && !_navigationMode)) return;
      final legs = route['legs'] as List<dynamic>? ?? [];
      final maneuvers = <Map<String, dynamic>>[];
      for (final leg in legs) {
        final steps = (leg as Map<String, dynamic>)['steps'] as List<dynamic>? ?? [];
        for (final raw in steps) {
          final step = raw as Map<String, dynamic>;
          final maneuver = step['maneuver'] as Map<String, dynamic>? ?? {};
          final location = maneuver['location'] as List<dynamic>?;
          if (location == null || location.length < 2) continue;
          maneuvers.add({
            'point': LatLng((location[1] as num).toDouble(), (location[0] as num).toDouble()),
            'text': _instruction(maneuver),
            'type': maneuver['type'],
            'modifier': maneuver['modifier'],
          });
        }
      }
      final distanceKm = (route['distance'] as num).toDouble() / 1000;
      final minutes = ((route['duration'] as num).toDouble() / 60).round();
      _stopVoice();
      _arrived = false;
      _arrivalPending = false;
      _departurePending = !recalculating && _voiceEnabled;
      setState(() {
        _route = points;
        _offRouteFixes = 0;
        _navigationMode = true;
        _maneuvers = maneuvers;
        _nextManeuver = maneuvers.length > 1 ? 1 : 0;
        _routeLengthMeters = (route['distance'] as num).toDouble();
        _routeDurationSeconds = (route['duration'] as num).toDouble();
        _remainingMeters = _routeLengthMeters;
        _distanceToTurn = null;
        _updateGuidance(_position ?? start);
        _message = 'Navigation activée : ${distanceKm.toStringAsFixed(1)} km, environ $minutes min.';
      });
      _controller.move(_position ?? start, 17);
      _controller.rotate(-_heading);
      if (!_following) {
        await _toggleFollowing();
      }
      _announceTripEvents();
    } catch (_) {
      if (mounted) setState(() {
        if (recalculating) {
          _message = 'Recalcul impossible. Nouvel essai si vous restez hors itinéraire.';
          return;
        }
        _route = [];
        _navigationMode = false;
        _maneuvers = [];
        _distanceToTurn = null;
        _remainingMeters = null;
        _message = 'Itinéraire indisponible. Vérifiez la connexion et réessayez.';
      });
    } finally {
      if (mounted) {
        setState(() => _routing = false);
        // Wait for a reliable GPS fix before giving an instruction.
      }
    }
  }

  @override
  void dispose() {
    _stopVoice();
    _timer?.cancel();
    _speedTimeout?.cancel();
    _positionSubscription?.cancel();
    _search.dispose();
    _controller.dispose();
    super.dispose();
  }

  IconData _maneuverIcon() {
    if (_arrived) return Icons.flag;
    if (_maneuvers.isEmpty) return Icons.navigation;
    final step = _maneuvers[_nextManeuver];
    final type = step['type']?.toString() ?? '';
    final modifier = step['modifier']?.toString() ?? '';
    if (type == 'arrive') return Icons.flag_outlined;
    if (type == 'roundabout' || type == 'rotary') return Icons.roundabout_right;
    if (modifier == 'uturn') return Icons.u_turn_left;
    if (modifier.contains('left')) return Icons.turn_left;
    if (modifier.contains('right')) return Icons.turn_right;
    return Icons.straight;
  }

  int? get _etaMinutes {
    final length = _routeLengthMeters;
    final duration = _routeDurationSeconds;
    final remaining = _remainingMeters;
    if (_arrived) return 0;
    if (length == null || duration == null || remaining == null || length <= 0) return null;
    return (duration * (remaining / length).clamp(0.0, 1.0) / 60).ceil();
  }

  String _arrivalTime(int? minutes) {
    if (minutes == null) return '—';
    final time = DateTime.now().add(Duration(minutes: minutes));
    return '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';
  }

  Widget _navigationBanner() {
    final instruction = _arrived ? 'Vous êtes arrivé à destination' :
        (_maneuvers.isEmpty ? 'Suivez l’itinéraire' : _maneuvers[_nextManeuver]['text'] as String);
    return Container(
      color: const Color(0xff174a65),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(children: [
        Icon(_maneuverIcon(), size: 56, color: Colors.white),
        const SizedBox(width: 12),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(_arrived ? 'ARRIVÉE' : (_routing ? 'RECALCUL EN COURS' :
              (_distanceToTurn == null ? 'NAVIGATION ACTIVE' : _formatDistance(_distanceToTurn!))),
              style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.bold)),
          Text(instruction, maxLines: 2, overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white, fontSize: 17)),
        ])),
      ]),
    );
  }

  Widget _tripMetric(String label, String value) => Expanded(child: Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(value, maxLines: 1, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
      Text(label, style: const TextStyle(fontSize: 11)),
    ],
  ));

  Widget _navigationFooter() {
    final minutes = _etaMinutes;
    return SafeArea(top: false, child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          _tripMetric('Vitesse GPS', !_following || _speedKmh == null ? '—' : '${_speedKmh!.round()} km/h'),
          _tripMetric('Restant', _arrived ? '0 m' : (_remainingMeters == null ? '—' : _formatDistance(_remainingMeters!))),
          _tripMetric('Durée estimée', minutes == null ? '—' : '$minutes min'),
          _tripMetric('Arrivée estimée', _arrivalTime(minutes)),
        ]),
        if (!_following)
          TextButton.icon(onPressed: _toggleFollowing, icon: const Icon(Icons.gps_fixed),
            label: const Text('Reprendre le suivi GPS')),
        if (_routing || !_following)
          Text(_message, maxLines: 1, overflow: TextOverflow.ellipsis),
      ]),
    ));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(_navigationMode ? 'Navigation' : 'GPS Manche'), actions: [
        if (_navigationMode)
          IconButton(onPressed: _toggleNavigationMode, icon: const Icon(Icons.close), tooltip: 'Quitter la navigation'),
        IconButton(onPressed: _toggleVoice,
          icon: Icon(_voiceEnabled ? Icons.volume_up : Icons.volume_off),
          tooltip: _voiceEnabled ? 'Couper le guidage vocal' : 'Activer le guidage vocal'),
      ]),
      body: Column(children: [
        if (_navigationMode) _navigationBanner(),
        if (!_navigationMode) Padding(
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
        if (!_navigationMode && _selected != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: FilledButton.icon(
              onPressed: (_routing || _startingNavigation) ? null : _calculateRoute,
              icon: const Icon(Icons.directions_car),
              label: Text(_startingNavigation ? 'Recherche GPS…' : (_routing ? (_navigationMode ? 'Recalcul du trajet…' : 'Calcul du trajet…') : 'Y aller')),
            ),
          ),
        if (!_navigationMode) Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: OutlinedButton.icon(
            onPressed: _toggleFollowing,
            icon: Icon(_following ? Icons.gps_off : Icons.gps_fixed),
            label: Text(_following ? 'Arrêter le suivi GPS' : 'Suivre ma position'),
          ),
        ),
        if (!_navigationMode && _route.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: OutlinedButton.icon(
              onPressed: _toggleNavigationMode,
              icon: Icon(_navigationMode ? Icons.navigation : Icons.map_outlined),
              label: Text(_navigationMode ? 'Navigation ACTIVE · Quitter' : 'Démarrer la navigation'),
            ),
          ),
        if (!_navigationMode && _maneuvers.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(_arrived ? 'Vous êtes arrivé à destination' : _maneuvers[_nextManeuver]['text'] as String,
                    style: Theme.of(context).textTheme.titleMedium),
                  if (_distanceToTurn != null)
                    Text('Dans ${_formatDistance(_distanceToTurn!)}'),
                  if (_remainingMeters != null)
                    Text('Distance restante estimée : ${_formatDistance(_remainingMeters!)}'),
                ]),
              ),
            ),
          ),
        if (!_navigationMode && _suggestions.isNotEmpty)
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
            if (_route.isNotEmpty)
              PolylineLayer(polylines: [
                Polyline(points: _route, strokeWidth: 5, color: Colors.blue),
              ]),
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
        if (_navigationMode) _navigationFooter(),
        if (!_navigationMode) Padding(
          padding: const EdgeInsets.all(12),
          child: Text(_message, maxLines: 2, overflow: TextOverflow.ellipsis),
        ),
      ]),
    );
  }
}
