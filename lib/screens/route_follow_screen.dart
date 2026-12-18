import 'dart:async';
import 'package:flutter_tts/flutter_tts.dart';
import 'routes_screen.dart';
import 'package:sport_and_life/main.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import '../services/gps_tracking_service.dart';
import '../services/route_tracking_service.dart';
import 'save_screen.dart';

class RouteFollowScreen extends StatefulWidget {
  final String routeTitle;
  final List<RoutePoint> trackPoints;
  final double offRouteThresholdM;
  final double rejoinLookAheadM;

  const RouteFollowScreen({
    super.key,
    required this.routeTitle,
    required this.trackPoints,
    this.offRouteThresholdM = 35.0,
    this.rejoinLookAheadM = 60.0,
  });

  @override
  State<RouteFollowScreen> createState() => _RouteFollowScreenState();
}

class _RouteFollowScreenState extends State<RouteFollowScreen> {
  GoogleMapController? _mapController;
  StreamSubscription<Position>? _posSub;
  final FlutterTts _tts = FlutterTts();

  LatLng? _currentLatLng;
  double? _currentHeadingDeg;
  RouteTrackingStatus? _status;
  double? _lastProgressM;
  String? _gpsStatusMsg;
  bool _isSimulatingOffRoute = false;
  String _followSport = 'cycling';
  bool _isStarted = false;
  bool _isPaused = false;
  bool _isFinished = false;
  int _elapsedSeconds = 0;
  double _traveledDistanceM = 0.0;
  final List<LatLng> _recordedTrackPoints = [];
  double _currentSpeedKmh = 0.0;
  DateTime? _lastMoveTimestamp;
  DateTime? _routeStartTime;
  int _totalElapsedSeconds = 0;
  double _maxSpeedKmh = 0.0;
  bool _satelliteView = true;
  bool _voiceEnabled = true;
  Timer? _activityTimer;

  int? _spoken100TurnIdx;
  int? _spoken50TurnIdx;
  int? _lastStraightBucketM;
  bool? _lastSpokenOffRoute;

  @override
  void initState() {
    super.initState();
    _initTts();
    _initTracking();
  }

  Future<void> _initTts() async {
    try {
      await _tts.awaitSpeakCompletion(true);
      await _tts.setSpeechRate(0.48);
      await _tts.setVolume(1.0);
      await _tts.setPitch(1.0);
    } catch (_) {}
  }

  Future<void> _speak(String text, {required bool isGerman}) async {
    if (!_voiceEnabled || !mounted) return;
    final clean = text.trim();
    if (clean.isEmpty) return;
    try {
      await _tts.setLanguage(isGerman ? 'de-DE' : 'es-ES');
      await _tts.speak(clean);
    } catch (_) {}
  }

  @override
  void dispose() {
    _posSub?.cancel();
    _activityTimer?.cancel();
    _mapController?.dispose();
    _tts.stop();
    super.dispose();
  }

  Future<void> _initTracking() async {
    if (widget.trackPoints.isEmpty) {
      setState(() {
        _gpsStatusMsg = 'La ruta no tiene puntos cargados.';
      });
      return;
    }

    final ready = await GpsTrackingService.ensureReady();
    if (!ready.granted) {
      setState(() {
        _gpsStatusMsg = ready.message ?? 'GPS no disponible.';
      });
      return;
    }

    final lastKnown = await Geolocator.getLastKnownPosition();
    if (lastKnown != null && mounted) {
      _onNewCoordinate(
        lat: lastKnown.latitude,
        lng: lastKnown.longitude,
        headingDeg: lastKnown.heading.isFinite && lastKnown.heading.compareTo(0.0) >= 0 ? lastKnown.heading : null,
        moveCamera: true,
      );
    }

    final initial = await GpsTrackingService.getCurrentPositionSafe();
    if (initial != null && mounted) {
      _onNewCoordinate(
        lat: initial.latitude,
        lng: initial.longitude,
        headingDeg: initial.heading.isFinite && initial.heading.compareTo(0.0) >= 0 ? initial.heading : null,
        moveCamera: lastKnown == null,
      );
    }

    _posSub = GpsTrackingService.positionStream(
      accuracy: LocationAccuracy.bestForNavigation,
      distanceFilterMeters: 5,
    ).listen(
      (Position pos) {
        if (!mounted || _isSimulatingOffRoute) return;
        _onNewCoordinate(
          lat: pos.latitude,
          lng: pos.longitude,
          headingDeg: pos.heading.isFinite && pos.heading.compareTo(0.0) >= 0 ? pos.heading : null,
          moveCamera: false,
        );
      },
      onError: (Object err) {
        if (!mounted) return;
        setState(() {
          _gpsStatusMsg = 'Error de stream GPS: $err';
        });
      },
    );
  }

  void _onNewCoordinate({
    required double lat,
    required double lng,
    double? headingDeg,
    required bool moveCamera,
  }) {
    if (_isStarted && !_isPaused && !_isFinished && _currentLatLng != null) {
      final stepM = Geolocator.distanceBetween(_currentLatLng!.latitude, _currentLatLng!.longitude, lat, lng);
      if (stepM >= 1.0 && stepM <= 250.0) {
        _traveledDistanceM += stepM;
        final now = DateTime.now();
        if (_lastMoveTimestamp != null) {
          final dtSec = now.difference(_lastMoveTimestamp!).inMilliseconds / 1000.0;
          if (dtSec > 0.2) {
            _currentSpeedKmh = (stepM / dtSec) * 3.6;
            if (_currentSpeedKmh > _maxSpeedKmh) _maxSpeedKmh = _currentSpeedKmh;
          }
        }
        _lastMoveTimestamp = now;
      }
    }
    final eval = RouteTrackingService.evaluatePosition(
      currentLat: lat,
      currentLng: lng,
      track: widget.trackPoints,
      offRouteThresholdM: widget.offRouteThresholdM,
      rejoinLookAheadM: widget.rejoinLookAheadM,
      previousProgressM: _lastProgressM,
    );

    setState(() {
      _currentLatLng = LatLng(lat, lng);
      _currentHeadingDeg = headingDeg;
      _status = eval;
      _lastProgressM = eval.distanceTraveledM;
      _gpsStatusMsg = null;
    });

    _evaluateVoiceGuidance(eval);

    if (moveCamera && _mapController != null) {
      _mapController!.animateCamera(
        CameraUpdate.newLatLngZoom(LatLng(lat, lng), 16.0),
      );
    }
  }

  void _evaluateVoiceGuidance(RouteTrackingStatus st) {
    if (!_voiceEnabled || !mounted || widget.trackPoints.length < 3) return;
    final isGerman = AppStrings.of(context).isGerman;

    if (_lastSpokenOffRoute != st.isOffRoute) {
      _lastSpokenOffRoute = st.isOffRoute;
      if (st.isOffRoute) {
        _speak(
          isGerman
              ? 'Achtung, du bist von der Strecke abgekommen.'
              : 'Atención, te has desviado de la ruta.',
          isGerman: isGerman,
        );
      } else {
        _speak(
          isGerman
              ? 'Du bist wieder auf der Strecke.'
              : 'Has vuelto a la ruta.',
          isGerman: isGerman,
        );
      }
    }

    if (st.isOffRoute) return;

    final pts = widget.trackPoints;
    int startIdx = 0;
    double minD = double.infinity;
    for (int i = 0; i < pts.length; i++) {
      final d = RouteTrackingService.distanceMeters(
        st.nearestPoint.lat,
        st.nearestPoint.lng,
        pts[i].lat,
        pts[i].lng,
      );
      if (d < minD) {
        minD = d;
        startIdx = i;
      }
    }

    double accDistM = RouteTrackingService.distanceMeters(
      _currentLatLng?.latitude ?? st.nearestPoint.lat,
      _currentLatLng?.longitude ?? st.nearestPoint.lng,
      pts[startIdx].lat,
      pts[startIdx].lng,
    );

    for (int i = startIdx; i < pts.length - 2; i++) {
      final seg1M = RouteTrackingService.distanceMeters(
        pts[i].lat,
        pts[i].lng,
        pts[i + 1].lat,
        pts[i + 1].lng,
      );
      if (seg1M < 5.0) continue;
      accDistM += seg1M;

      final brng1 = RouteTrackingService.bearingDegrees(
        pts[i].lat,
        pts[i].lng,
        pts[i + 1].lat,
        pts[i + 1].lng,
      );
      final brng2 = RouteTrackingService.bearingDegrees(
        pts[i + 1].lat,
        pts[i + 1].lng,
        pts[i + 2].lat,
        pts[i + 2].lng,
      );
      final delta = RouteTrackingService.relativeTurnDegrees(brng1, brng2);
      if (delta.abs() >= 22.0) {
        final turnIdx = i + 1;
        final isRight = delta >= 0;
        _lastStraightBucketM = null;

        if (accDistM <= 115.0 && accDistM > 65.0 && _spoken100TurnIdx != turnIdx) {
          _spoken100TurnIdx = turnIdx;
          _speak(
            isGerman
                ? (isRight ? 'In 100 Metern rechts abbiegen.' : 'In 100 Metern links abbiegen.')
                : (isRight ? 'En 100 metros, gira a la derecha.' : 'En 100 metros, gira a la izquierda.'),
            isGerman: isGerman,
          );
        } else if (accDistM <= 65.0 && _spoken50TurnIdx != turnIdx) {
          _spoken50TurnIdx = turnIdx;
          _speak(
            isGerman
                ? (isRight ? 'In 50 Metern rechts abbiegen.' : 'In 50 Metern links abbiegen.')
                : (isRight ? 'En 50 metros, gira a la derecha.' : 'En 50 metros, gira a la izquierda.'),
            isGerman: isGerman,
          );
        }
        return;
      }
    }

    if (accDistM >= 300.0) {
      final bucketM = accDistM >= 1000.0
          ? ((accDistM / 500.0).round() * 500)
          : ((accDistM / 100.0).round() * 100);
      if (_lastStraightBucketM != bucketM) {
        _lastStraightBucketM = bucketM;
        if (bucketM >= 1000) {
          final km = (bucketM / 1000.0);
          final kmText = (km % 1 == 0)
              ? km.toStringAsFixed(0)
              : km.toStringAsFixed(1).replaceAll('.', isGerman ? ',' : '.');
          final pluralKm = (km == 1.0)
              ? (isGerman ? 'Kilometer' : 'kilómetro')
              : (isGerman ? 'Kilometern' : 'kilómetros');
          _speak(
            isGerman
                ? 'Auf den nächsten $kmText $pluralKm bleib geradeaus.'
                : 'Durante los próximos $kmText $pluralKm, sigue todo recto.',
            isGerman: isGerman,
          );
        } else {
          _speak(
            isGerman
                ? 'Auf den nächsten $bucketM Metern bleib geradeaus.'
                : 'Durante los próximos $bucketM metros, sigue todo recto.',
            isGerman: isGerman,
          );
        }
      }
    }
  }

  void _toggleSimulateOffRoute() {
    if (widget.trackPoints.isEmpty && _currentLatLng == null) return;
    final fallbackAnchor = widget.trackPoints.first;
    final baseLat = _currentLatLng?.latitude ?? fallbackAnchor.lat;
    final baseLng = _currentLatLng?.longitude ?? fallbackAnchor.lng;

    if (!_isSimulatingOffRoute) {
      _isSimulatingOffRoute = true;
      _onNewCoordinate(
        lat: baseLat + 0.0005,
        lng: baseLng + 0.0003,
        headingDeg: _currentHeadingDeg ?? 0.0,
        moveCamera: true,
      );
    } else {
      _isSimulatingOffRoute = false;
      _onNewCoordinate(
        lat: baseLat,
        lng: baseLng,
        headingDeg: _currentHeadingDeg ?? 0.0,
        moveCamera: true,
      );
    }
  }

  Set<Polyline> _buildPolylines() {
    final trackLatLngs = widget.trackPoints
        .map((p) => LatLng(p.lat, p.lng))
        .toList();

    final polys = <Polyline>{
      Polyline(
        polylineId: const PolylineId('route_track'),
        points: trackLatLngs,
        color: Colors.blueAccent,
        width: 6,
      ),
    };

    if (_recordedTrackPoints.length >= 2) {
      polys.add(
        Polyline(
          polylineId: const PolylineId('user_track'),
          points: List<LatLng>.from(_recordedTrackPoints),
          color: Colors.amberAccent,
          width: 6,
          zIndex: 2,
        ),
      );
    }

    if (_status != null && _status!.isOffRoute && _status!.distanceToTrackM <= 500.0 && _currentLatLng != null) {
      polys.add(
        Polyline(
          polylineId: const PolylineId('rejoin_guide'),
          points: [
            _currentLatLng!,
            LatLng(_status!.rejoinTargetPoint.lat, _status!.rejoinTargetPoint.lng),
          ],
          color: Colors.orangeAccent,
          width: 4,
        ),
      );
    }

    return polys;
  }

  Set<Marker> _buildMarkers() {
    final markers = <Marker>{};
    if (widget.trackPoints.isNotEmpty) {
      final start = widget.trackPoints.first;
      final end = widget.trackPoints.last;
      markers.add(
        Marker(
          markerId: const MarkerId('route_start'),
          position: LatLng(start.lat, start.lng),
          infoWindow: const InfoWindow(title: 'Inicio de ruta'),
          icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueGreen),
        ),
      );
      markers.add(
        Marker(
          markerId: const MarkerId('route_end'),
          position: LatLng(end.lat, end.lng),
          infoWindow: const InfoWindow(title: 'Fin de ruta'),
          icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueRed),
        ),
      );
    }

    if (_currentLatLng != null) {
      markers.add(
        Marker(
          markerId: const MarkerId('current_pos'),
          position: _currentLatLng!,
          infoWindow: const InfoWindow(title: 'Tu posición'),
          icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueAzure),
        ),
      );
    }
    return markers;
  }

  String _formatDistance(double meters) {
    if (meters >= 1000.0) {
      return '${(meters / 1000.0).toStringAsFixed(2)} km';
    }
    return '${meters.toStringAsFixed(0)} m';
  }

  String _turnHintText(RouteTrackingStatus st) {
    final isGerman = AppStrings.of(context).isGerman;
    final heading = _currentHeadingDeg;
    if (heading == null) {
      return isGerman
          ? 'Anschlusskurs: ${st.bearingToRejoinDeg.toStringAsFixed(0)}°'
          : 'Rumbo reenganche: ${st.bearingToRejoinDeg.toStringAsFixed(0)} deg';
    }
    final rel = RouteTrackingService.relativeTurnDegrees(heading, st.bearingToRejoinDeg);
    if (rel.abs().compareTo(15.0) <= 0) {
      return isGerman
          ? 'Geradeaus Richtung Strecke (${st.bearingToRejoinDeg.toStringAsFixed(0)}°)'
          : 'Sigue recto hacia reenganche (${st.bearingToRejoinDeg.toStringAsFixed(0)} deg)';
    }
    final side = isGerman
        ? (rel > 0 ? 'rechts' : 'links')
        : (rel > 0 ? 'derecha' : 'izquierda');
    return isGerman
        ? 'Drehe nach $side (${rel.abs().toStringAsFixed(0)}°)'
        : 'Gira a la $side (${rel.abs().toStringAsFixed(0)} deg)';
  }

  void _startActivityTimer() {
    _activityTimer?.cancel();
    _setFollowActive(true);
    _isStarted = true;

    _routeStartTime = DateTime.now();
    _totalElapsedSeconds = 0;
    _maxSpeedKmh = 0.0;
    _elapsedSeconds = 0;
    _traveledDistanceM = 0.0;
    _currentSpeedKmh = 0.0;
    _lastMoveTimestamp = DateTime.now();

    _activityTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || !_isStarted || _isFinished) return;
      setState(() {
        _totalElapsedSeconds++;
        if (!_isPaused) _elapsedSeconds++;
      });
    });
  }

  void _togglePauseActivity() {
    if (!_isStarted || _isFinished) return;
    setState(() {
      _isPaused = !_isPaused;
      if (!_isPaused) {
        _lastMoveTimestamp = DateTime.now();
      } else {
        _currentSpeedKmh = 0.0;
      }
    });
  }

  Future<void> _finishAndSaveActivity() async {
    if (!_isStarted) return;
    _activityTimer?.cancel();
    _setFollowActive(false);
    setState(() {
      _isPaused = true;
      _isFinished = true;
      _currentSpeedKmh = 0.0;
    });

    final distanceKm = _traveledDistanceM / 1000.0;
    final avgSpeedKmh = _elapsedSeconds > 0 ? (distanceKm / (_elapsedSeconds / 3600.0)) : 0.0;
    final maxSpeedKmh = _maxSpeedKmh > avgSpeedKmh ? _maxSpeedKmh : avgSpeedKmh;

    if (!mounted) return;
    final encodedPoints = widget.trackPoints
        .map((p) => '${p.lat.toStringAsFixed(6)},${p.lng.toStringAsFixed(6)}')
        .join(';');

    await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => SaveActivityScreen(
          startTime: _routeStartTime ?? DateTime.now(),
          defaultTitle: widget.routeTitle,
          selectedSport: _followSport,
          distanceKm: distanceKm,
          movingSeconds: _elapsedSeconds,
          totalSeconds: _totalElapsedSeconds > 0 ? _totalElapsedSeconds : _elapsedSeconds,
          avgSpeed: avgSpeedKmh,
          maxSpeed: maxSpeedKmh,
          maxGrade: 0.0,
          encodedRoute: encodedPoints,
          onSuccess: () {
            if (!mounted) return;
            Navigator.of(context).pushAndRemoveUntil(
              MaterialPageRoute(builder: (_) => const RoutesScreen()),
              (route) => false,
            );
          },
          onDiscard: () {
            if (!mounted) return;
            Navigator.of(context).pop();
          },
        ),
      ),
    );
  }

  String _formatDuration(int totalSeconds) {
    final hours = totalSeconds ~/ 3600;
    final minutes = (totalSeconds % 3600) ~/ 60;
    final seconds = totalSeconds % 60;
    final mm = minutes.toString().padLeft(2, '0');
    final ss = seconds.toString().padLeft(2, '0');
    if (hours > 0) {
      return '$hours:$mm:$ss';
    }
    return '$mm:$ss';
  }

  String _upcomingTurnGuide(RouteTrackingStatus st) {
    final isGerman = AppStrings.of(context).isGerman;
    final pts = widget.trackPoints;
    if (pts.length < 3) {
      return isGerman ? 'Folge dem Track der Route' : 'Sigue el track de la ruta';
    }

    int startIdx = 0;
    double minD = double.infinity;
    for (int i = 0; i < pts.length; i++) {
      final d = RouteTrackingService.distanceMeters(
        st.nearestPoint.lat,
        st.nearestPoint.lng,
        pts[i].lat,
        pts[i].lng,
      );
      if (d < minD) {
        minD = d;
        startIdx = i;
      }
    }

    double accDistM = RouteTrackingService.distanceMeters(
      _currentLatLng?.latitude ?? st.nearestPoint.lat,
      _currentLatLng?.longitude ?? st.nearestPoint.lng,
      pts[startIdx].lat,
      pts[startIdx].lng,
    );

    for (int i = startIdx; i < pts.length - 2; i++) {
      final seg1M = RouteTrackingService.distanceMeters(
        pts[i].lat,
        pts[i].lng,
        pts[i + 1].lat,
        pts[i + 1].lng,
      );
      if (seg1M < 5.0) continue;

      accDistM += seg1M;

      final brng1 = RouteTrackingService.bearingDegrees(
        pts[i].lat,
        pts[i].lng,
        pts[i + 1].lat,
        pts[i + 1].lng,
      );
      final brng2 = RouteTrackingService.bearingDegrees(
        pts[i + 1].lat,
        pts[i + 1].lng,
        pts[i + 2].lat,
        pts[i + 2].lng,
      );
      final delta = RouteTrackingService.relativeTurnDegrees(brng1, brng2);
      if (delta.abs() >= 22.0) {
        final dir = isGerman
            ? (delta < 0 ? 'links' : 'rechts')
            : (delta < 0 ? 'izquierda' : 'derecha');
        return isGerman
            ? 'In ${_formatDistance(accDistM)} nach $dir abbiegen'
            : 'A ${_formatDistance(accDistM)} gira a la $dir';
      }
    }

    if (accDistM >= 1000.0) {
      final km = (accDistM / 1000.0).toStringAsFixed(1);
      return isGerman
          ? 'Auf den nächsten $km km geradeaus'
          : 'Durante los próximos $km km todo recto';
    }
    return isGerman ? 'Bleib geradeaus auf der Strecke' : 'Sigue recto por la ruta';
  }

  @override
  Widget build(BuildContext context) {
    final initialTarget = widget.trackPoints.isNotEmpty
        ? LatLng(widget.trackPoints.first.lat, widget.trackPoints.first.lng)
        : const LatLng(37.3891, -5.9845);

    final status = _status;
    final offRoute = status?.isOffRoute ?? false;
    final isGerman = AppStrings.of(context).isGerman;

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.routeTitle),
        actions: [
          IconButton(
            tooltip: isGerman
                ? (_voiceEnabled ? 'Sprachansage aus' : 'Sprachansage an')
                : (_voiceEnabled ? 'Silenciar voz' : 'Activar voz'),
            icon: Icon(_voiceEnabled ? Icons.volume_up : Icons.volume_off),
            onPressed: () {
              setState(() => _voiceEnabled = !_voiceEnabled);
              if (!_voiceEnabled) {
                _tts.stop();
              } else {
                _speak(
                  isGerman ? 'Sprachansage aktiviert.' : 'Guía de voz activada.',
                  isGerman: isGerman,
                );
              }
            },
          ),
          IconButton(
            tooltip: _satelliteView
                ? (isGerman ? 'Kartenansicht' : 'Vista mapa')
                : (isGerman ? 'Satellitenansicht' : 'Vista satélite'),
            icon: Icon(_satelliteView ? Icons.map : Icons.satellite_alt),
            onPressed: () => setState(() => _satelliteView = !_satelliteView),
          ),
          IconButton(
            tooltip: _isSimulatingOffRoute
                ? (isGerman ? 'Abweichung beenden' : 'Detener desvío')
                : (isGerman ? 'Abweichung simulieren' : 'Simular desvío'),
            icon: Icon(_isSimulatingOffRoute ? Icons.gps_fixed : Icons.alt_route),
            onPressed: _toggleSimulateOffRoute,
          ),
        ],
      ),
      body: Column(
        children: [
          if (_gpsStatusMsg != null)
            Container(
              width: double.infinity,
              color: Colors.amber.shade900,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Text(
                _gpsStatusMsg!,
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
              ),
            ),
          if (status != null)
            Container(
              width: double.infinity,
              color: offRoute
                  ? (status.distanceToTrackM > 500.0 ? Colors.red.shade900 : Colors.deepOrange.shade800)
                  : Colors.green.shade800,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Text(
                _upcomingTurnGuide(status),
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                ),
              ),
            ),
          Expanded(
            child: GoogleMap(
              initialCameraPosition: CameraPosition(target: initialTarget, zoom: 15.0),
              mapType: _satelliteView ? MapType.satellite : MapType.normal,
              myLocationEnabled: true,
              myLocationButtonEnabled: true,
              polylines: _buildPolylines(),
              markers: _buildMarkers(),
              onMapCreated: (controller) {
                _mapController = controller;
                if (_currentLatLng != null) {
                  controller.animateCamera(
                    CameraUpdate.newLatLngZoom(_currentLatLng!, 16.0),
                  );
                }
              },
            ),
          ),
          Container(
            width: double.infinity,
            padding: EdgeInsets.fromLTRB(12, 12, 12, 16 + MediaQuery.of(context).viewPadding.bottom),
            color: Theme.of(context).colorScheme.surface,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (status != null) ...[
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        offRoute
                            ? (status.distanceToTrackM > 500.0
                                ? (isGerman ? 'WEIT VON DER STRECKE' : 'LEJOS DE LA RUTA')
                                : (isGerman ? 'VON DER STRECKE ABGEKOMMEN' : 'DESVIADO DE LA RUTA'))
                            : (isGerman ? 'AUF DER STRECKE' : 'EN RUTA'),
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: offRoute ? Colors.redAccent : Colors.greenAccent,
                        ),
                      ),
                      Text(
                        (isGerman ? 'Zur Strecke: ' : 'A ruta: ') + _formatDistance(status.distanceToTrackM),
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
                  if (offRoute && status.distanceToTrackM <= 500.0) ...[
                    const SizedBox(height: 4),
                    Text(
                      (isGerman ? 'Wiederanschluss in ' : 'Reenganche a ') +
                          _formatDistance(status.distanceToRejoinM) +
                          ' | ' +
                          _turnHintText(status),
                      style: TextStyle(
                        fontSize: 12,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                  const SizedBox(height: 8),
                ],
                Row(
                  children: [
                    ChoiceChip(
                      label: Text(isGerman ? 'Radfahren' : 'Ciclismo'),
                      selected: _followSport == 'cycling',
                      onSelected: (selected) {
                        if (selected) setState(() => _followSport = 'cycling');
                      },
                    ),
                    const SizedBox(width: 8),
                    ChoiceChip(
                      label: Text(isGerman ? 'Gehen' : 'Caminata'),
                      selected: _followSport == 'walking',
                      onSelected: (selected) {
                        if (selected) setState(() => _followSport = 'walking');
                      },
                    ),                    ChoiceChip(
                      label: Text(isGerman ? 'Skifahren' : 'Esquí'),
                      selected: _followSport == 'skiing',
                      onSelected: (selected) {
                        if (selected) setState(() => _followSport = 'skiing');
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      (isGerman ? 'Zeit: ' : 'Tiempo: ') + _formatDuration(_elapsedSeconds),
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    Text(
                      (isGerman ? 'Tempo: ' : 'Velocidad: ') + '${_currentSpeedKmh.toStringAsFixed(1)} km/h',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    Text(
                      (isGerman ? 'Distanz: ' : 'Distancia: ') + _formatDistance(_traveledDistanceM),
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                if (!_isStarted || _isFinished)
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: _startActivityTimer,
                      icon: const Icon(Icons.play_arrow),
                      label: Text(isGerman ? 'Aktivität starten' : 'Iniciar actividad'),
                    ),
                  )
                else
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _togglePauseActivity,
                          icon: Icon(_isPaused ? Icons.play_arrow : Icons.pause),
                          label: Text(_isPaused
                              ? (isGerman ? 'Fortsetzen' : 'Reanudar')
                              : (isGerman ? 'Pause' : 'Pausar')),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: _finishAndSaveActivity,
                          icon: const Icon(Icons.stop),
                          label: Text(isGerman ? 'Beenden' : 'Finalizar'),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

void _setFollowActive(bool active) {
  try {
    // Hook opcional si existe estado global de seguimiento
  } catch (_) {}
}





