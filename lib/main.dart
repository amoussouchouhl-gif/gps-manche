import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb, defaultTargetPlatform, TargetPlatform;
import 'package:flutter_tts/flutter_tts.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'ban_overlay.dart';
import 'ban_geocoding.dart';

void main() => runApp(const GpsMancheApp());

class GpsMancheApp extends StatelessWidget {
  const GpsMancheApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'GPS Libre Manche',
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
  LatLng? _matchedPosition;
  List<double> _routeChainage = [];
  double _progress = 0;
  DateTime? _lastMatchAt;
  DateTime? _offRouteSince;
  bool _guidanceReliable = false;
  _RouteMatch? _lastProjection;
  double? _rawDistanceToEnd;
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
  bool _banOverlayEnabled = true;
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
  bool _voiceReady = false;
  Future<void> _voiceStop = Future<void>.value();
  String? _voiceError;
  DateTime? _lastFixAt;
  DateTime? _voiceRetryAfter;
  LatLng? _displayPosition;
  Timer? _cameraAnimation;
  bool _startingFollow = false;
  bool _arrived = false;
  bool _departurePending = false;
  bool _arrivalPending = false;
  int _request = 0;

  void _stopVoice() {
    _voiceEpoch++;
    _voiceRetryAfter = null;
    _voiceStep = -1;
    _voiceStage = 0;
    _voiceStop = _voiceStop.then((_) => _silence());
  }

  Future<void> _silence() async {
    try { await _tts.stop().timeout(const Duration(seconds: 3)); } catch (_) {}
  }

  Future<void> _prepareVoice() async {
    if (_voiceReady) return;
    // The Android engine can still be initializing after app launch.
    for (var attempt = 0; attempt < 3; attempt++) {
      try {
        final available = await _tts.isLanguageAvailable('fr-FR')
            .timeout(const Duration(seconds: 4));
        if (available != true) throw StateError('Voix française indisponible');
        await _tts.setLanguage('fr-FR');
        if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
          await _tts.setAudioAttributesForNavigation();
          // Prefer a female French voice when the engine exposes its gender.
          try {
            final voices = await _tts.getVoices;
            if (voices is List) {
              for (final voice in voices) {
                if (voice is! Map) continue;
                final locale = (voice['locale'] ?? '').toString().toLowerCase().replaceAll('_', '-');
                if (locale == 'fr-fr' && voice['gender'].toString().toLowerCase() == 'female'
                    && voice['name'] != null) {
                  await _tts.setVoice({'name': voice['name'].toString(), 'locale': voice['locale'].toString()});
                  break;
                }
              }
            }
          } catch (_) { /* Keep the device's French voice. */ }
        }
        await _tts.setSpeechRate(0.48);
        await _tts.setVolume(1.0);
        await _tts.awaitSpeakCompletion(true);
        _voiceReady = true;
        return;
      } catch (_) {
        if (attempt == 2) rethrow;
        await Future<void>.delayed(const Duration(milliseconds: 400));
      }
    }
  }

  Future<bool> _speak(String text, {bool test = false}) async {
    if ((!test && (!_voiceEnabled || !_navigationMode)) || _voiceBusy || !mounted) return false;
    final epoch = _voiceEpoch;
    _voiceBusy = true;
    bool success = false;
    try {
      await _voiceStop;
      await _prepareVoice().timeout(const Duration(seconds: 18));
      if (!mounted || epoch != _voiceEpoch || (!test && (!_voiceEnabled || !_navigationMode))) return false;
      // Ask for transient audio focus so guidance is audible over other media.
      final result = await _tts.speak(text, focus: true).timeout(const Duration(seconds: 18));
      if (!mounted || epoch != _voiceEpoch) return false;
      if (result == 0 || result == false || result == -1) throw StateError('Lecture vocale refusée');
      success = true;
      _voiceRetryAfter = null;
      if (_voiceError != null) setState(() => _voiceError = null);
      return true;
    } catch (_) {
      _voiceReady = false;
      await _silence();
      if (mounted && epoch == _voiceEpoch) {
        _voiceRetryAfter = DateTime.now().add(const Duration(seconds: 5));
        setState(() => _voiceError = 'Audio indisponible : vérifiez la voix française et le volume multimédia, puis testez la voix.');
      }
      return false;
    } finally {
      _voiceBusy = false;
      if (mounted && (success || epoch != _voiceEpoch)) _announceTripEvents();
    }
  }

  Future<void> _testVoice() async {
    final played = await _speak('C’est parti ! Vous êtes arrivé à destination.', test: true);
    if (mounted && played) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Test vocal terminé.')));
    }
  }

  void _announceTripEvents() {
    if (!mounted || !_navigationMode || !_voiceEnabled || _voiceBusy ||
        (_voiceRetryAfter?.isAfter(DateTime.now()) ?? false)) return;
    if (_departurePending) {
      _departurePending = false;
      final epoch = _voiceEpoch;
      unawaited(_speak('C’est parti !').then((played) {
        if (!played && mounted && epoch == _voiceEpoch && !_arrived) _departurePending = true;
      }));
    } else if (_arrivalPending) {
      _arrivalPending = false;
      final epoch = _voiceEpoch;
      unawaited(_speak('Vous êtes arrivé à destination.').then((played) {
        if (!played && mounted && epoch == _voiceEpoch && _arrived) _arrivalPending = true;
      }));
    }
  }

  void _announceGuidance() {
    if (!_navigationMode || !_following || _routing || !_guidanceReliable ||
        _maneuvers.isEmpty || _distanceToTurn == null) return;
    final meters = _distanceToTurn!;
    final step = _maneuvers[_nextManeuver];
    final arrival = step['type'] == 'arrive';
    if (_voiceStep != _nextManeuver) {
      _voiceStep = _nextManeuver;
      _voiceStage = 0;
    }
    if (arrival && meters <= 20 && (_rawDistanceToEnd ?? double.infinity) <= 25 && !_arrived) {
      setState(() => _arrived = true);
      _voiceStage = 3;
      _departurePending = false;
      _arrivalPending = _voiceEnabled;
      _announceTripEvents();
      return;
    }
    if (_arrived || !_voiceEnabled || _voiceBusy || _departurePending ||
        (_voiceRetryAfter?.isAfter(DateTime.now()) ?? false)) return;
    // Give earlier notice at higher speeds, using distances along the route.
    final speed = (_speedKmh ?? 0) / 3.6;
    final near = (speed * 4).clamp(45.0, 150.0);
    final advance = (speed * 14).clamp(200.0, 500.0);
    final stage = meters <= near ? 2 : (meters <= advance ? 1 : 0);
    if (stage == 0 || stage <= _voiceStage) return;
    final instruction = arrival ? 'vous arriverez à destination' : step['text'] as String;
    final rounded = (meters / 10).round() * 10;
    final prefix = rounded <= 10 ? '' : 'Dans $rounded mètres, ';
    final epoch = _voiceEpoch;
    final maneuver = _nextManeuver;
    unawaited(_speak('$prefix$instruction.').then((played) {
      if (played && mounted && epoch == _voiceEpoch && maneuver == _nextManeuver) {
        _voiceStage = stage;
      }
    }));
  }

  void _toggleVoice() {
    setState(() => _voiceEnabled = !_voiceEnabled);
    _departurePending = false;
    _arrivalPending = false;
    _stopVoice();
    if (_voiceEnabled) unawaited(_speak('Guidage vocal activé.', test: true));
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
        final matches = (await BanGeocoding.search(query)).take(5).toList();
        if (mounted && id == _request) setState(() => _suggestions = matches);
      } catch (_) {
        if (mounted && id == _request) setState(() {
          _suggestions = [];
          _message = 'Service BAN indisponible. Vérifiez la connexion.';
        });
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
      final matches = await BanGeocoding.search(query, limit: 5);
      if (!mounted) return;
      final match = matches.isEmpty ? null : matches.first;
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
      if (mounted) setState(() => _message = 'Service BAN indisponible. Vérifiez la connexion.');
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
        locationSettings: _trackingSettings,
      );
      // Refuse an obviously coarse first fix and wait briefly for a better one.
      if (p.accuracy > 50 || DateTime.now().difference(p.timestamp) > const Duration(seconds: 4)) {
        setState(() => _message = 'Position imprécise (${p.accuracy.round()} m). Recherche GPS en cours…');
        try {
          p = await Geolocator.getPositionStream(
            locationSettings: _trackingSettings,
          ).firstWhere((fix) => fix.accuracy <= 50 &&
              DateTime.now().difference(fix.timestamp) <= const Duration(seconds: 4))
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


  LocationSettings get _trackingSettings => !kIsWeb && defaultTargetPlatform == TargetPlatform.android
      ? AndroidSettings(accuracy: LocationAccuracy.bestForNavigation,
          distanceFilter: 0, intervalDuration: const Duration(seconds: 1))
      : const LocationSettings(accuracy: LocationAccuracy.bestForNavigation, distanceFilter: 0);

  bool _freshFix(Position fix) {
    final age = DateTime.now().difference(fix.timestamp);
    return age <= const Duration(seconds: 4) && age >= const Duration(seconds: -2)
        && (_lastFixAt == null || fix.timestamp.isAfter(_lastFixAt!));
  }

  Future<void> _toggleFollowing() async {
    if (_startingFollow) return;
    if (_following) {
      _stopVoice();
      await _positionSubscription?.cancel();
      _positionSubscription = null;
      _speedTimeout?.cancel();
      _cameraAnimation?.cancel();
      _displayPosition = null;
      _lastFixAt = null;
      if (mounted) setState(() {
        _guidanceReliable = false;
        _matchedPosition = null;
        _following = false;
        _message = 'Suivi GPS arrêté.';
      });
      return;
    }
    _startingFollow = true;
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
      if (!mounted) return;
      _lastFixAt = null;
      setState(() {
        _following = true;
        _message = 'Recherche de la position GPS en continu…';
      });
      _positionSubscription = Geolocator.getPositionStream(
        locationSettings: _trackingSettings,
      ).listen((fix) {
        if (!mounted || !_following || !_freshFix(fix) || !fix.accuracy.isFinite || fix.accuracy <= 0) return;
        _lastFixAt = fix.timestamp;
        if (fix.accuracy > 100) {
          _cameraAnimation?.cancel();
          setState(() { _guidanceReliable = false; _matchedPosition = null; _speedKmh = null; _displayPosition = null; });
          _offRouteFixes = 0;
          _offRouteSince = null;
          return;
        }
        final point = LatLng(fix.latitude, fix.longitude);
        _speedTimeout?.cancel();
        _speedTimeout = Timer(const Duration(seconds: 4), () {
          if (mounted) setState(() { _speedKmh = null; _guidanceReliable = false; _message = 'Signal GPS momentanément indisponible.'; });
        });
        setState(() {
          _speedKmh = fix.accuracy <= 25 && fix.speed.isFinite && fix.speed >= 0
              ? fix.speed * 3.6 : null;
          _position = point;
          if (_navigationMode && !_arrived) _updateGuidance(point, fix);
          else { _matchedPosition = null; _guidanceReliable = false; }
          _message = 'Suivi GPS actif : précision ±${fix.accuracy.round()} m.';
        });
        if (_navigationMode && _route.isNotEmpty) {
          _moveNavigationCamera(_matchedPosition ?? point, fix);
          _checkOffRoute(fix);
          _announceTripEvents();
          if (_guidanceReliable) _announceGuidance();
        } else {
          _controller.move(point, _controller.camera.zoom < 15 ? 16 : _controller.camera.zoom);
        }
      }, onError: (Object error) {
        _cameraAnimation?.cancel();
        _displayPosition = null;
        _speedTimeout?.cancel();
        if (mounted) setState(() {
          _following = false;
          _guidanceReliable = false;
          _matchedPosition = null;
          _message = 'Suivi GPS interrompu. Réessayez.';
        });
        _positionSubscription?.cancel();
        _positionSubscription = null;
      });
    } catch (_) {
      if (mounted) setState(() { _following = false; _message = 'Impossible de démarrer le suivi GPS.'; });
    } finally {
      _startingFollow = false;
    }
  }

  void _checkOffRoute(Position fix) {
    if (_arrived || _routing || _startingNavigation || _route.length < 2 ||
        fix.accuracy > 25 || !_navigationMode) {
      _offRouteFixes = 0;
      _offRouteSince = null;
      return;
    }
    final match = _lastProjection;
    final threshold = math.max(35.0, fix.accuracy * 2.0);
    // Hysteresis: uncertain fixes neither trigger a recalculation nor voice prompts.
    if (match != null && match.offset <= threshold &&
        !match.wrongDirection) {
      _offRouteFixes = 0;
      _offRouteSince = null;
      return;
    }
    final now = DateTime.now();
    _offRouteSince ??= now;
    _offRouteFixes++;
    // Confirm departure with consecutive reliable fixes; avoid overlapping requests.
    if (_offRouteFixes < 2 || now.difference(_offRouteSince!) < const Duration(seconds: 2) ||
        (_lastRecalculation != null &&
        now.difference(_lastRecalculation!) < const Duration(seconds: 8))) return;
    _offRouteFixes = 0;
    _offRouteSince = null;
    _lastRecalculation = now;
    unawaited(_calculateRoute(recalculating: true));
  }

  void _moveNavigationCamera(LatLng point, Position fix) {
    // At low speed the compass heading is noisy: retain the previous bearing.
    if (fix.speed >= 2.0 && fix.heading.isFinite && fix.heading >= 0) {
      final delta = (fix.heading - _heading + 540) % 360 - 180;
      _heading = (_heading + delta * 0.8 + 360) % 360;
    }
    final turnNear = _distanceToTurn != null && _distanceToTurn! < 180;
    final zoom = turnNear ? 17.5 : (fix.speed >= 17 ? 15.5 : 16.5);
    // Interpolate only between actual received fixes, never extrapolate.
    // Three short frames add at most 150 ms of display latency.
    _cameraAnimation?.cancel();
    final from = _displayPosition;
    if (from == null) {
      setState(() => _displayPosition = point);
      _controller.moveAndRotate(point, zoom, -_heading);
      return;
    }
    final initialRotation = _controller.camera.rotation;
    final targetRotation = -_heading;
    final rotationDelta = (targetRotation - initialRotation + 540) % 360 - 180;
    final initialZoom = _controller.camera.zoom;
    var frame = 0;
    _cameraAnimation = Timer.periodic(const Duration(milliseconds: 50), (timer) {
      if (!mounted || !_navigationMode || !_following) {
        timer.cancel();
        return;
      }
      final t = ++frame / 3;
      final current = LatLng(
        from.latitude + (point.latitude - from.latitude) * t,
        from.longitude + (point.longitude - from.longitude) * t,
      );
      setState(() => _displayPosition = current);
      _controller.moveAndRotate(current, initialZoom + (zoom - initialZoom) * t,
          initialRotation + rotationDelta * t);
      if (frame >= 3) timer.cancel();
    });
  }

  Future<void> _toggleNavigationMode() async {
    if (_navigationMode) {
      _stopVoice();
      _cameraAnimation?.cancel();
      _displayPosition = null;
      _departurePending = false;
      _arrivalPending = false;
      setState(() { _navigationMode = false; _matchedPosition = null; _guidanceReliable = false; });
      _controller.rotate(0);
      return;
    }
    if (_route.isEmpty) {
      setState(() => _message = 'Calculez d’abord un trajet avec Y aller.');
      return;
    }
    _arrived = false;
    _departurePending = _voiceEnabled;
    setState(() => _navigationMode = true);
    _announceTripEvents();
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

  // Route chainage is measured along its geometry, not between GPS and junction.
  List<double> _buildChainage(List<LatLng> points) {
    const distance = Distance();
    final chainage = <double>[0];
    for (var i = 1; i < points.length; i++) {
      chainage.add(chainage.last + distance.as(LengthUnit.Meter, points[i - 1], points[i]));
    }
    return chainage;
  }

  _RouteMatch? _project(LatLng point, Position fix) {
    if (_route.length < 2 || _routeChainage.length != _route.length) return null;
    const distance = Distance();
    final latitudeScale = distance.as(LengthUnit.Meter, point,
        LatLng(point.latitude + 0.001, point.longitude)) / 0.001;
    final longitudeScale = distance.as(LengthUnit.Meter, point,
        LatLng(point.latitude, point.longitude + 0.001)) / 0.001;
    final elapsed = _lastMatchAt == null ? 10.0 :
        DateTime.now().difference(_lastMatchAt!).inMilliseconds / 1000.0;
    final speed = fix.speed.isFinite && fix.speed >= 0 ? fix.speed : 0.0;
    // Restrict candidates to plausible progress around the last reliable match:
    // crossings and return loops must not jump the cursor kilometres forward.
    final forward = (speed * elapsed + 85).clamp(100.0, 1500.0);
    final backward = (speed * elapsed + 50).clamp(60.0, 500.0);
    final lower = math.max(0.0, _progress - backward);
    final upper = math.min(_routeChainage.last, _progress + forward);
    final hasHeading = speed >= 3 && fix.heading.isFinite &&
        fix.heading >= 0 && fix.heading < 360;
    _RouteMatch? best;
    var bestScore = double.infinity;
    for (var i = 0; i < _route.length - 1; i++) {
      final from = _routeChainage[i];
      final to = _routeChainage[i + 1];
      if (to < lower || from > upper || to <= from) continue;
      final a = _route[i];
      final b = _route[i + 1];
      final ax = (a.longitude - point.longitude) * longitudeScale;
      final ay = (a.latitude - point.latitude) * latitudeScale;
      final dx = (b.longitude - a.longitude) * longitudeScale;
      final dy = (b.latitude - a.latitude) * latitudeScale;
      final lengthSquared = dx * dx + dy * dy;
      if (lengthSquared < 0.01) continue;
      final t = (-(ax * dx + ay * dy) / lengthSquared).clamp(0.0, 1.0).toDouble();
      final along = from + (to - from) * t;
      if (along < lower || along > upper) continue;
      final x = ax + t * dx;
      final y = ay + t * dy;
      final offset = math.sqrt(x * x + y * y);
      final bearing = (math.atan2(dx, dy) * 180 / math.pi + 360) % 360;
      final angle = hasHeading ? ((bearing - fix.heading + 540) % 360 - 180).abs() : 0.0;
      final score = offset + angle * 0.20 + (along - _progress).abs() * 0.035;
      if (score >= bestScore) continue;
      bestScore = score;
      best = _RouteMatch(
        LatLng(a.latitude + (b.latitude - a.latitude) * t,
            a.longitude + (b.longitude - a.longitude) * t),
        along, offset, hasHeading && angle > 110,
      );
    }
    return best;
  }

  void _updateGuidance(LatLng point, Position fix) {
    _matchedPosition = null;
    _guidanceReliable = false;
    _lastProjection = null;
    if (fix.accuracy > 25 || _routeChainage.length < 2 || _maneuvers.isEmpty) return;
    final match = _project(point, fix);
    _lastProjection = match;
    final snapRadius = (fix.accuracy * 1.5).clamp(12.0, 28.0);
    if (match == null || match.offset > snapRadius || match.wrongDirection) return;

    _guidanceReliable = true;
    _lastMatchAt = DateTime.now();
    // Suppress tiny stationary oscillations, without lagging behind a moving car.
    final stationary = fix.speed.isFinite && fix.speed >= 0 && fix.speed < 1.0;
    final delta = match.along - _progress;
    if ((!stationary && (delta >= 0 || delta < -8)) || (stationary && delta.abs() > 6)) {
      _progress = match.along;
    }
    _matchedPosition = (match.along - _progress).abs() > 0.1
        ? _pointAt(_progress) : match.point;
    _remainingMeters = math.max(0.0, _routeChainage.last - _progress);
    _rawDistanceToEnd = const Distance(roundResult: false).as(LengthUnit.Meter, point, _route.last);
    // Keep the current instruction until the intersection has actually been passed.
    while (_nextManeuver < _maneuvers.length - 1 &&
        _progress >= (_maneuvers[_nextManeuver]['along'] as double) + 8) {
      _nextManeuver++;
    }
    _distanceToTurn = math.max(0.0, (_maneuvers[_nextManeuver]['along'] as double) - _progress);
  }

  LatLng _pointAt(double along) {
    for (var i = 1; i < _routeChainage.length; i++) {
      if (_routeChainage[i] < along) continue;
      final length = _routeChainage[i] - _routeChainage[i - 1];
      if (length <= 0) continue;
      final t = ((along - _routeChainage[i - 1]) / length).clamp(0.0, 1.0);
      final a = _route[i - 1];
      final b = _route[i];
      return LatLng(a.latitude + (b.latitude - a.latitude) * t,
          a.longitude + (b.longitude - a.longitude) * t);
    }
    return _route.last;
  }

  Future<void> _calculateRoute({bool recalculating = false}) async {
    if (_startingNavigation) return;
    if (_selected == null) {
      setState(() => _message = 'Choisissez une destination.');
      return;
    }
    if (_position == null || (!_following && !recalculating)) {
      _position = null;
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
      final requestedAt = DateTime.now();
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
      final chainage = _buildChainage(points);
      final osrmLength = (route['distance'] as num).toDouble();
      double stepDistance = 0;
      double previousAlong = 0;
      for (final leg in legs) {
        final steps = (leg as Map<String, dynamic>)['steps'] as List<dynamic>? ?? [];
        for (final raw in steps) {
          final step = raw as Map<String, dynamic>;
          final maneuver = step['maneuver'] as Map<String, dynamic>? ?? {};
          final location = maneuver['location'] as List<dynamic>?;
          final expectedAlong = osrmLength > 0 ? (stepDistance / osrmLength * chainage.last).clamp(0.0, chainage.last).toDouble() : 0.0;
          stepDistance += (step['distance'] as num?)?.toDouble() ?? 0.0;
          if (location == null || location.length < 2) continue;
          final junction = LatLng((location[1] as num).toDouble(), (location[0] as num).toDouble());
          double along = math.max(previousAlong, expectedAlong);
          var bestJunction = double.infinity;
          // OSRM maneuver coordinates normally coincide with a full-route vertex.
          // Prefer that vertex near the cumulative step distance, in route order.
          for (var i = 0; i < points.length; i++) {
            if (chainage[i] < previousAlong || (chainage[i] - expectedAlong).abs() > 120) continue;
            final offset = const Distance(roundResult: false).as(LengthUnit.Meter, junction, points[i]);
            if (offset > 4) continue;
            final score = offset + (chainage[i] - expectedAlong).abs() * 0.1;
            if (score < bestJunction) {
              bestJunction = score;
              along = chainage[i];
            }
          }
          if (maneuver['type'] == 'arrive') along = chainage.last;
          previousAlong = along;
          maneuvers.add({
            'point': junction,
            'text': _instruction(maneuver),
            'type': maneuver['type'],
            'along': along,
            'modifier': maneuver['modifier'],
          });
        }
      }
      final distanceKm = (route['distance'] as num).toDouble() / 1000;
      final minutes = ((route['duration'] as num).toDouble() / 60).round();
      _stopVoice();
      _cameraAnimation?.cancel();
      _displayPosition = null;
      _arrived = false;
      _arrivalPending = false;
      _departurePending = !recalculating && _voiceEnabled;
      setState(() {
        _route = points;
        _routeChainage = chainage;
        _progress = 0;
        _lastMatchAt = requestedAt;
        _matchedPosition = null;
        _guidanceReliable = false;
        _rawDistanceToEnd = null;
        _offRouteSince = null;
        _offRouteFixes = 0;
        if (!recalculating) _lastRecalculation = null;
        _navigationMode = true;
        _maneuvers = maneuvers;
        _nextManeuver = maneuvers.length > 1 ? 1 : 0;
        _routeLengthMeters = chainage.last;
        _routeDurationSeconds = (route['duration'] as num).toDouble();
        _remainingMeters = _routeLengthMeters;
        _distanceToTurn = maneuvers.isEmpty ? null : maneuvers[_nextManeuver]['along'] as double;
        _message = 'Navigation activée : ${distanceKm.toStringAsFixed(1)} km, environ $minutes min.';
      });
      _controller.moveAndRotate(_position ?? start, 17, -_heading);
      _announceTripEvents();
      if (!_following) {
        await _toggleFollowing();
      }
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
    _cameraAnimation?.cancel();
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
        (!_guidanceReliable && !_routing ? 'Position GPS en cours de confirmation' :
        (_maneuvers.isEmpty ? 'Suivez l’itinéraire' : _maneuvers[_nextManeuver]['text'] as String));
    return Container(
      color: const Color(0xff174a65),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(children: [
        Icon(!_guidanceReliable && !_arrived ? Icons.gps_not_fixed : _maneuverIcon(), size: 56, color: Colors.white),
        const SizedBox(width: 12),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(_arrived ? 'ARRIVÉE' : (_routing ? 'RECALCUL EN COURS' :
              (!_guidanceReliable ? 'GPS EN COURS' : (_distanceToTurn == null ? 'NAVIGATION ACTIVE' : _formatDistance(_distanceToTurn!)))),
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
        if (_routing || !_following || (!_guidanceReliable && !_arrived))
          Text(_message, maxLines: 1, overflow: TextOverflow.ellipsis),
      ]),
    ));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(_navigationMode ? 'Navigation' : 'GPS Libre Manche'), actions: [
        TextButton.icon(
          onPressed: () => setState(() => _banOverlayEnabled = !_banOverlayEnabled),
          icon: Icon(_banOverlayEnabled ? Icons.layers : Icons.layers_clear),
          label: const Text('BAN'),
        ),
        if (_navigationMode)
          IconButton(onPressed: _toggleNavigationMode, icon: const Icon(Icons.close), tooltip: 'Quitter la navigation'),
        if (!_navigationMode)
          IconButton(onPressed: _testVoice, icon: const Icon(Icons.record_voice_over), tooltip: 'Tester la voix'),
        IconButton(onPressed: _toggleVoice,
          icon: Icon(_voiceEnabled ? Icons.volume_up : Icons.volume_off),
          tooltip: _voiceEnabled ? 'Couper le guidage vocal' : 'Activer le guidage vocal'),
      ]),
      body: Column(children: [
        if (_navigationMode) _navigationBanner(),
        if (_voiceError != null) Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: Text(_voiceError!, style: const TextStyle(color: Colors.deepOrange), maxLines: 3),
        ),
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
            BanOverlayLayer(enabled: _banOverlayEnabled),
            if (_route.isNotEmpty)
              PolylineLayer(polylines: [
                Polyline(points: _route, strokeWidth: 5, color: Colors.blue),
              ]),
            MarkerLayer(markers: [
              if (_selected != null)
                Marker(point: _selected!, width: 44, height: 44,
                  child: const Icon(Icons.place, size: 42, color: Colors.red)),
              if (_position != null)
                Marker(point: _navigationMode ? (_displayPosition ?? _matchedPosition ?? _position!) : _position!, width: 32, height: 32,
                  child: const Icon(Icons.my_location, size: 30, color: Colors.blue)),
            ]),
            RichAttributionWidget(
              attributions: [
                const TextSourceAttribution('© OpenStreetMap contributors'),
                if (_banOverlayEnabled) const TextSourceAttribution('Base Adresse Nationale · Licence Ouverte 2.0'),
              ],
            ),
          ],
        )),
        if (!_navigationMode && _banOverlayEnabled) const Padding(
          padding: EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          child: Text('BAN : données en ligne au zoom 16+ · OSM inchangé',
            style: TextStyle(fontSize: 11), textAlign: TextAlign.center),
        ),
        if (_navigationMode) _navigationFooter(),
        if (!_navigationMode) Padding(
          padding: const EdgeInsets.all(12),
          child: Text(_message, maxLines: 2, overflow: TextOverflow.ellipsis),
        ),
      ]),
    );
  }
}

class _RouteMatch {
  final LatLng point;
  final double along;
  final double offset;
  final bool wrongDirection;
  const _RouteMatch(this.point, this.along, this.offset, this.wrongDirection);
}
