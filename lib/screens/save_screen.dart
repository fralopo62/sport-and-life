import 'dart:convert';
import 'activities_feed_screen.dart';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:sport_and_life/services/sportlife_sync_service.dart';
import '../main.dart';
import '../services/neon_api_service.dart';

class TrackpointData {
  final double latitude;
  final double longitude;
  final double? elevation;
  final DateTime? timestamp;
  final double? distanceFromStart;

  TrackpointData({
    required this.latitude,
    required this.longitude,
    this.elevation,
    this.timestamp,
    this.distanceFromStart,
  });
}

String _sportTitleName(String sport, {required bool isGerman}) {
  final String clean = sport
      .trim()
      .toLowerCase()
      .replaceAll('á', 'a')
      .replaceAll('é', 'e')
      .replaceAll('í', 'i')
      .replaceAll('ó', 'o')
      .replaceAll('ú', 'u');

  if (clean.contains('camin') || clean.contains('andar') || clean.contains('walk')) {
    return isGerman ? 'Gehen' : 'Caminata';
  }
  if (clean.contains('bici') || clean.contains('cicl') || clean.contains('cycl') || clean.contains('mtb') || clean.contains('bike') || clean.contains('rad')) {
    return isGerman ? 'Radfahren' : 'Bicicleta';
  }
  if (clean.contains('run') || clean.contains('corr') || clean.contains('lauf')) {
    return isGerman ? 'Laufen' : 'Carrera';
  }
  if (clean.contains('sender') || clean.contains('trek') || clean.contains('wander')) {
    return isGerman ? 'Wandern' : 'Senderismo';
  }
  if (clean.contains('remo') || clean.contains('ruder')) {
    return isGerman ? 'Rudern' : 'Remo';
  }
  if (clean.contains('gimn') || clean.contains('fit')) {
    return isGerman ? 'Fitnessstudio' : 'Gimnasio';
  }
  if (clean.contains('windsurf')) {
    return isGerman ? 'Windsurfen' : 'Windsurf';
  }
  if (clean.contains('natac') || clean.contains('swim')) {
    return isGerman ? 'Schwimmen' : 'Natación';
  }
  if (clean.contains('eliptic')) {
    return isGerman ? 'Crosstrainer' : 'Elíptica';
  }

  return sport.trim().isEmpty
      ? (isGerman ? 'Aktivität' : 'Actividad')
      : sport.trim();
}

String buildActivityTitleByStartTime(
  DateTime startTime, {
  String sport = 'Caminata',
  required bool isGerman,
}) {
  final DateTime local = startTime.toLocal();
  final int hour = local.hour;
  final String sportName = _sportTitleName(sport, isGerman: isGerman);

  if (hour < 12) return isGerman ? '$sportName am Morgen' : '$sportName por la mañana';
  if (hour < 15) return isGerman ? '$sportName zur Mittagszeit' : '$sportName al mediodía';
  if (hour < 19) return isGerman ? '$sportName am Nachmittag' : '$sportName por la tarde';
  return isGerman ? '$sportName am Abend' : '$sportName por la noche';
}

class SaveActivityScreen extends StatefulWidget {
  final DateTime startTime;
  final String? defaultTitle;
  final String selectedSport;
  final double distanceKm;
  final int movingSeconds;
  final int totalSeconds;
  final double avgSpeed;
  final double maxSpeed;
  final double maxGrade;
  final String encodedRoute;
  final double? startTemp;
  final List<TrackpointData>? trackpoints;
  final VoidCallback onSuccess;
  final VoidCallback onDiscard;

  const SaveActivityScreen({
    super.key,
    required this.startTime,
    this.defaultTitle,
    required this.selectedSport,
    required this.distanceKm,
    required this.movingSeconds,
    required this.totalSeconds,
    required this.avgSpeed,
    required this.maxSpeed,
    required this.maxGrade,
    required this.encodedRoute,
    this.startTemp,
    this.trackpoints,
    required this.onSuccess,
    required this.onDiscard,
  });

  @override
  State<SaveActivityScreen> createState() => _SaveActivityScreenState();
}

class _SaveActivityScreenState extends State<SaveActivityScreen> {
  late TextEditingController _titleController;
  late String _selectedSport;
  final List<XFile> _selectedPhotos = [];
  bool _isSaving = false;
  bool _initializedTitle = false;
  bool _userEditedTitle = false;

  final List<String> _availableSports = [
    'Caminar',
    'Bicicleta',
    'Running',
    'Senderismo',
    'Remo',
    'Gimnasio',
    'Esquí',
  ];

  String _normalizeSportKey(String rawSport) {
    final clean = rawSport
        .trim()
        .toLowerCase()
        .replaceAll('á', 'a')
        .replaceAll('é', 'e')
        .replaceAll('í', 'i')
        .replaceAll('ó', 'o')
        .replaceAll('ú', 'u');

    if (clean.contains('camin') || clean.contains('andar') || clean.contains('walk')) return 'Caminar';
    if (clean.contains('bici') || clean.contains('cicl') || clean.contains('mtb') || clean.contains('bike') || clean.contains('rad')) return 'Bicicleta';
    if (clean.contains('run') || clean.contains('corr') || clean.contains('lauf')) return 'Running';
    if (clean.contains('sender') || clean.contains('trek') || clean.contains('wander')) return 'Senderismo';
    if (clean.contains('remo') || clean.contains('ruder')) return 'Remo';
    if (clean.contains('gimn') || clean.contains('fit')) return 'Gimnasio';
    if (clean.contains('esqu') || clean.contains('ski') || clean.contains('alpin') || clean.contains('downhill')) return 'Esquí';
    return rawSport.trim().isEmpty ? 'Caminar' : rawSport.trim();
  }

  String _sportLabel(String sport, bool isGerman) {
    final normalized = _normalizeSportKey(sport);
    if (!isGerman) return normalized;
    switch (normalized) {
      case 'Caminar': return 'Gehen';
      case 'Bicicleta': return 'Radfahren';
      case 'Running': return 'Laufen';
      case 'Senderismo': return 'Wandern';
      case 'Remo': return 'Rudern';
      case 'Gimnasio': return 'Fitnessstudio';
      case 'Esquí': return 'Skifahren';
      default: return normalized;
    }
  }

  void _syncDefaultTitleIfNotEdited({required bool isGerman}) {
    if (_userEditedTitle) return;
    _titleController.text = buildActivityTitleByStartTime(
      widget.startTime,
      sport: _selectedSport,
      isGerman: isGerman,
    );
  }

  @override
  void initState() {
    super.initState();
    _titleController = TextEditingController();
    final mappedSport = _normalizeSportKey(widget.selectedSport);
    if (!_availableSports.contains(mappedSport)) {
      _availableSports.add(mappedSport);
    }
    _selectedSport = mappedSport;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initializedTitle) {
      final bool isGerman = AppStrings.of(context).isGerman;
      _syncDefaultTitleIfNotEdited(isGerman: isGerman);
      _initializedTitle = true;
    }
  }

  @override
  void dispose() {
    _titleController.dispose();
    super.dispose();
  }

  Future<void> _pickImage(ImageSource source) async {
    final ImagePicker picker = ImagePicker();
    final XFile? image = await picker.pickImage(source: source, imageQuality: 80);
    if (image != null) {
      setState(() {
        _selectedPhotos.add(image);
      });
    }
  }

  ({double ascentM, double maxAltitudeM, double maxGradePct}) _calculateElevationMetrics() {
    final points = widget.trackpoints;
    if (points == null || points.isEmpty) {
      return (ascentM: 0.0, maxAltitudeM: 0.0, maxGradePct: 0.0);
    }

    final List<({double distM, double elevM})> cleanPoints = [];
    for (int i = 0; i < points.length; i++) {
      final tp = points[i];
      final double? elev = tp.elevation;
      if (elev == null || elev.isNaN || elev.isInfinite) continue;

      final double dist = tp.distanceFromStart ?? (i * 5.0);
      if (cleanPoints.isNotEmpty) {
        final double dDist = dist - cleanPoints.last.distM;
        final double dElev = (elev - cleanPoints.last.elevM).abs();
        if (dDist > 0 && (dElev / dDist) > 0.45 && dElev > 5.0) {
          continue;
        }
      }
      cleanPoints.add((distM: dist, elevM: elev));
    }

    if (cleanPoints.isEmpty) {
      return (ascentM: 0.0, maxAltitudeM: 0.0, maxGradePct: 0.0);
    }

    const double bucketSizeMeters = 50.0;
    const double minHysteresisMeters = 7.0;

    final List<({double distM, double elevM})> rawBuckets = [];
    double currentBucketSum = 0.0;
    int currentBucketCount = 0;
    double bucketStartDist = cleanPoints.first.distM;

    for (final pt in cleanPoints) {
      if (currentBucketCount > 0 && (pt.distM - bucketStartDist) >= bucketSizeMeters) {
        rawBuckets.add((
          distM: bucketStartDist + bucketSizeMeters * 0.5,
          elevM: currentBucketSum / currentBucketCount,
        ));
        currentBucketSum = 0.0;
        currentBucketCount = 0;
        bucketStartDist = pt.distM;
      }
      currentBucketSum += pt.elevM;
      currentBucketCount++;
    }
    if (currentBucketCount > 0) {
      rawBuckets.add((
        distM: bucketStartDist,
        elevM: currentBucketSum / currentBucketCount,
      ));
    }

    final List<({double distM, double elevM})> smoothedBuckets = [];
    for (int i = 0; i < rawBuckets.length; i++) {
      if (i == 0 || i == rawBuckets.length - 1) {
        smoothedBuckets.add(rawBuckets[i]);
      } else {
        final double smoothElev = (rawBuckets[i - 1].elevM + 2.0 * rawBuckets[i].elevM + rawBuckets[i + 1].elevM) / 4.0;
        smoothedBuckets.add((distM: rawBuckets[i].distM, elevM: smoothElev));
      }
    }

    double maxAlt = smoothedBuckets.first.elevM;
    for (final b in smoothedBuckets) {
      if (b.elevM > maxAlt) maxAlt = b.elevM;
    }

    if (smoothedBuckets.length < 2) {
      return (
        ascentM: 0.0,
        maxAltitudeM: double.parse(maxAlt.toStringAsFixed(0)),
        maxGradePct: 0.0,
      );
    }

    double ascent = 0.0;
    double valleyElev = smoothedBuckets.first.elevM;
    double peakElev = valleyElev;
    bool climbing = false;

    for (int i = 1; i < smoothedBuckets.length; i++) {
      final double elev = smoothedBuckets[i].elevM;
      if (!climbing) {
        if (elev < valleyElev) {
          valleyElev = elev;
        } else if ((elev - valleyElev) >= minHysteresisMeters) {
          climbing = true;
          peakElev = elev;
        }
      } else {
        if (elev > peakElev) {
          peakElev = elev;
        } else if ((peakElev - elev) >= minHysteresisMeters) {
          ascent += (peakElev - valleyElev);
          climbing = false;
          valleyElev = elev;
        }
      }
    }

    if (climbing && peakElev > valleyElev) {
      ascent += (peakElev - valleyElev);
    }

    double maxGrade = 0.0;
    for (int i = 0; i < smoothedBuckets.length - 1; i++) {
      for (int j = i + 1; j < smoothedBuckets.length; j++) {
        final double dDist = smoothedBuckets[j].distM - smoothedBuckets[i].distM;
        if (dDist >= 80.0) {
          final double dElev = smoothedBuckets[j].elevM - smoothedBuckets[i].elevM;
          final double grade = (dElev / dDist) * 100.0;
          if (grade > maxGrade && grade <= 25.0) maxGrade = grade;
          break;
        }
      }
    }

    return (
      ascentM: double.parse(ascent.toStringAsFixed(0)),
      maxAltitudeM: double.parse(maxAlt.toStringAsFixed(0)),
      maxGradePct: double.parse(maxGrade.toStringAsFixed(1)),
    );
  }

  String _resolveAthleteName(AppStrings strings) {
    final active = NeonApiService.activeProfile;
    if (active != null && active.displayName.trim().isNotEmpty) {
      return active.displayName.trim();
    }
    return strings.defaultAthleteName;
  }

  String _resolveProfileId() {
    final currentId = (NeonApiService.currentProfileId ?? '').trim();
    if (currentId.isNotEmpty) return currentId;
    if (NeonApiService.familyProfiles.isNotEmpty) return NeonApiService.familyProfiles.first.id;
    return 'default_athlete';
  }

  Future<String> _resolveStartLocation({
    required double? lat,
    required double? lng,
    required String languageCode,
  }) async {
    if (lat == null || lng == null || (lat == 0.0 && lng == 0.0)) {
      return '';
    }
    try {
      final uri = Uri.parse(
        'https://nominatim.openstreetmap.org/reverse'
        '?format=jsonv2&lat=$lat&lon=$lng&zoom=14&addressdetails=1',
      );
      final response = await http.get(
        uri,
        headers: {
          'User-Agent': 'SportAndLifeApp/1.0',
          'Accept-Language': languageCode == 'de' ? 'de,es' : 'es,en',
        },
      ).timeout(const Duration(seconds: 5));

      if (response.statusCode >= 200 && response.statusCode < 300) {
        final decoded = jsonDecode(response.body);
        if (decoded is Map<String, dynamic> && decoded['address'] is Map) {
          final addr = Map<String, dynamic>.from(decoded['address'] as Map);
          final localArea = (addr['park'] ??
                  addr['suburb'] ??
                  addr['neighbourhood'] ??
                  addr['quarter'] ??
                  addr['village'] ??
                  addr['town'] ??
                  addr['city'] ??
                  addr['municipality'] ??
                  '')
              .toString()
              .trim();
          final cityOrProvince = (addr['city'] ??
                  addr['town'] ??
                  addr['municipality'] ??
                  addr['province'] ??
                  addr['state'] ??
                  '')
              .toString()
              .trim();

          if (localArea.isNotEmpty &&
              cityOrProvince.isNotEmpty &&
              localArea.toLowerCase() != cityOrProvince.toLowerCase()) {
            return '$localArea, $cityOrProvince';
          }
          if (localArea.isNotEmpty) return localArea;
          if (cityOrProvince.isNotEmpty) return cityOrProvince;
        }
      }
    } catch (e) {
      debugPrint('Error resolviendo ubicación inversa: $e');
    }
    return '';
  }

  Future<List<String>> _uploadSelectedPhotos() async {
    final List<String> uploadedPhotoUrls = [];
    for (final imageFile in _selectedPhotos) {
      debugPrint('Foto seleccionada pendiente de subir: ${imageFile.path}');
    }
    return uploadedPhotoUrls;
  }

  Future<void> _saveToNeon() async {
    final strings = AppStrings.of(context);
    final bool isGerman = strings.isGerman;
    setState(() {
      _isSaving = true;
    });

    final messenger = ScaffoldMessenger.of(context);
    final List<String> uploadedPhotoUrls = await _uploadSelectedPhotos();

    final String fallbackTitle = buildActivityTitleByStartTime(
      widget.startTime,
      sport: _selectedSport,
      isGerman: isGerman,
    );
    final String typedTitle = _titleController.text.trim();
    const Set<String> genericTitles = {
      'ruta en bici',
      'ruta de ciclismo',
      'ruta ciclismo',
    };
    final String finalTitle =
        (typedTitle.isEmpty || genericTitles.contains(typedTitle.toLowerCase()))
            ? fallbackTitle
            : typedTitle;

    final String profileId = _resolveProfileId();
    final String resolvedAthleteName = _resolveAthleteName(strings);
    final elevationMetrics = _calculateElevationMetrics();

    final double safeMaxGrade = elevationMetrics.maxGradePct > 0
        ? elevationMetrics.maxGradePct
        : double.parse(widget.maxGrade.clamp(0.0, 25.0).toStringAsFixed(1));

    final double? startLat =
        (widget.trackpoints != null && widget.trackpoints!.isNotEmpty)
            ? widget.trackpoints!.first.latitude
            : null;
    final double? startLng =
        (widget.trackpoints != null && widget.trackpoints!.isNotEmpty)
            ? widget.trackpoints!.first.longitude
            : null;

    final String resolvedLocation = await _resolveStartLocation(
      lat: startLat,
      lng: startLng,
      languageCode: strings.languageCode,
    );

    final String clientId = 'sl_${DateTime.now().microsecondsSinceEpoch}';

    final Map<String, dynamic> activityPayload = {
      'client_id': clientId,
      'profile_id': profileId,
      'user_id': profileId,
      'title': finalTitle,
      'sport': _selectedSport,
      'distance_km': double.parse(widget.distanceKm.toStringAsFixed(2)),
      'ascent_m': elevationMetrics.ascentM,
      'max_altitude_m': elevationMetrics.maxAltitudeM,
      'avg_speed_kmh': double.parse(widget.avgSpeed.toStringAsFixed(1)),
      'max_speed_kmh': double.parse(widget.maxSpeed.toStringAsFixed(1)),
      'max_grade_percentage': safeMaxGrade,
      'route_polyline': widget.encodedRoute,
      'start_time': widget.startTime.toUtc().toIso8601String(),
      'start_temperature': (widget.startTemp ?? ActivitiesFeedScreen.lastKnownTemperature) != null && (widget.startTemp ?? ActivitiesFeedScreen.lastKnownTemperature)!.isFinite ? double.parse((widget.startTemp ?? ActivitiesFeedScreen.lastKnownTemperature)!.toStringAsFixed(1)) : null,
      'file_hash': 'manual_${DateTime.now().millisecondsSinceEpoch}',
      'photos': uploadedPhotoUrls,
      'moving_seconds': widget.movingSeconds,
      'total_seconds': widget.totalSeconds,
      'athlete_name': resolvedAthleteName,
      if (startLat != null) 'start_lat': startLat,
      if (startLng != null) 'start_lng': startLng,
      if (resolvedLocation.isNotEmpty) 'location': resolvedLocation,
    };

    final List<Map<String, dynamic>> trackpointsPayload =
        (widget.trackpoints != null && widget.trackpoints!.isNotEmpty)
            ? widget.trackpoints!.asMap().entries.map((entry) {
                final int idx = entry.key;
                final tp = entry.value;
                return {
                  'seq': idx,
                  'latitude': tp.latitude,
                  'longitude': tp.longitude,
                  'elevation': tp.elevation,
                  'recorded_at': tp.timestamp?.toUtc().toIso8601String(),
                  'distance_from_start': tp.distanceFromStart,
                };
              }).toList()
            : const <Map<String, dynamic>>[];

    if (!NeonApiService.isConfigured || NeonApiService.baseUrl.trim().isEmpty) {
      setState(() {
        _isSaving = false;
      });
      if (mounted) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              isGerman
                  ? 'Fehler beim Speichern: NeonApiService nicht konfiguriert'
                  : 'Error al guardar: NeonApiService no configurado',
            ),
            backgroundColor: Colors.red,
          ),
        );
      }
      return;
    }

    final syncService = SportLifeSyncService(
      workerBaseUrl: NeonApiService.baseUrl,
    );

    final fullPayload = <String, dynamic>{
      'client_id': clientId,
      'profile_id': profileId,
      'activity': activityPayload,
      'trackpoints': trackpointsPayload,
    };

    final bool syncedNow = await syncService.saveOrSyncActivity(fullPayload);

    if (!mounted) return;

    activitiesRefreshNotifier.value++;
    widget.onSuccess();
    Navigator.pop(context);

    messenger.showSnackBar(
      SnackBar(
        content: Text(
          syncedNow
              ? (isGerman ? 'Aktivität gespeichert' : 'Ruta guardada')
              : (isGerman
                  ? 'Keine Verbindung: Aktivität lokal gespeichert'
                  : 'Sin conexión: ruta guardada en el móvil para subir después'),
        ),
        backgroundColor: syncedNow ? const Color(0xFFFC5200) : Colors.amber[800],
      ),
    );
  }

  void _confirmAndDiscard() async {
    final bool isGerman = AppStrings.of(context).isGerman;
    final bool? confirm = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          backgroundColor: const Color(0xFF1A1D24),
          title: Text(
            isGerman ? 'Aktivität verwerfen' : 'Descartar Actividad',
            style: const TextStyle(color: Colors.white),
          ),
          content: Text(
            isGerman
                ? 'Möchtest du diese Aktivität wirklich verwerfen? Alle aufgezeichneten Daten gehen verloren.'
                : '¿Estás seguro de que deseas descartar esta ruta? Se perderán todos los datos registrados.',
            style: const TextStyle(color: Colors.grey),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(isGerman ? 'ABBRECHEN' : 'CANCELAR', style: const TextStyle(color: Colors.grey)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(isGerman ? 'VERWERFEN' : 'DESCARTAR', style: const TextStyle(color: Colors.white)),
            ),
          ],
        );
      },
    );

    if (confirm == true) {
      widget.onDiscard();
      if (!mounted) return;
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(isGerman ? 'Aktivität erfolgreich verworfen.' : 'Ruta descartada correctamente.'),
          backgroundColor: Colors.grey,
        ),
      );
    }
  }

  String _formatTimer(int seconds) {
    final int h = seconds ~/ 3600;
    final int m = (seconds % 3600) ~/ 60;
    final int s = seconds % 60;
    if (h > 0) return '${h}h ${m}m';
    return '${m}m ${s}s';
  }

  @override
  Widget build(BuildContext context) {
    final bool isGerman = AppStrings.of(context).isGerman;

    if (_isSaving) {
      return PremiumSavingScreen(isGerman: isGerman);
    }

    final double bottomSystemInset = MediaQuery.of(context).padding.bottom;
    final elevationPreview = _calculateElevationMetrics();
    final double displayMaxGrade = elevationPreview.maxGradePct > 0
        ? elevationPreview.maxGradePct
        : widget.maxGrade.clamp(0.0, 25.0);

    return Scaffold(
      backgroundColor: const Color(0xFF0F1115),
      appBar: AppBar(
        title: Text(
          isGerman ? 'Aktivität abschließen' : 'Finalizar Ruta',
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        backgroundColor: const Color(0xFF1A1D24),
      ),
      body: SafeArea(
        top: false,
        bottom: true,
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(20, 20, 20, 28 + bottomSystemInset),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(isGerman ? 'Sportart' : 'Tipo de Deporte', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: Colors.grey)),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                initialValue: _selectedSport,
                dropdownColor: const Color(0xFF1A1D24),
                style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
                decoration: InputDecoration(
                  filled: true,
                  fillColor: const Color(0xFF1A1D24),
                  prefixIcon: const Icon(Icons.sports_score, color: Color(0xFFFC5200)),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
                ),
                items: _availableSports.map((String sport) {
                  return DropdownMenuItem<String>(value: sport, child: Text(_sportLabel(sport, isGerman)));
                }).toList(),
                onChanged: (String? newValue) {
                  if (newValue != null) {
                    setState(() {
                      _selectedSport = newValue;
                      _syncDefaultTitleIfNotEdited(isGerman: isGerman);
                    });
                  }
                },
              ),
              const SizedBox(height: 24),
              Text(isGerman ? 'Titel / Name der Strecke' : 'Título / Nombre de la Ruta', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: Colors.grey)),
              const SizedBox(height: 8),
              TextField(
                controller: _titleController,
                onChanged: (_) => _userEditedTitle = true,
                style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
                decoration: InputDecoration(
                  filled: true,
                  fillColor: const Color(0xFF1A1D24),
                  hintText: isGerman ? 'z. B. Runde im Park, Training...' : 'Ej. Vuelta por el parque, Entrenamiento...',
                  hintStyle: const TextStyle(color: Colors.grey),
                  prefixIcon: const Icon(Icons.edit, color: Color(0xFFFC5200)),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
                ),
              ),
              const SizedBox(height: 24),
              Text(isGerman ? 'Fotos der Strecke' : 'Fotos de la Ruta', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: Colors.grey)),
              const SizedBox(height: 10),
              Row(
                children: [
                  ElevatedButton.icon(
                    onPressed: () => _pickImage(ImageSource.camera),
                    style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF1A1D24), foregroundColor: const Color(0xFFFC5200), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
                    icon: const Icon(Icons.camera_alt),
                    label: Text(isGerman ? 'Kamera' : 'Cámara'),
                  ),
                  const SizedBox(width: 10),
                  ElevatedButton.icon(
                    onPressed: () => _pickImage(ImageSource.gallery),
                    style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF1A1D24), foregroundColor: Colors.lightBlueAccent, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
                    icon: const Icon(Icons.photo_library),
                    label: Text(isGerman ? 'Galerie' : 'Galería'),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (_selectedPhotos.isNotEmpty)
                SizedBox(
                  height: 90,
                  child: ListView.builder(
                    scrollDirection: Axis.horizontal,
                    itemCount: _selectedPhotos.length,
                    itemBuilder: (context, index) {
                      return Padding(
                        padding: const EdgeInsets.only(right: 10),
                        child: Stack(
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(12),
                              child: Image.file(File(_selectedPhotos[index].path), width: 90, height: 90, fit: BoxFit.cover),
                            ),
                            Positioned(
                              top: 2,
                              right: 2,
                              child: GestureDetector(
                                onTap: () => setState(() => _selectedPhotos.removeAt(index)),
                                child: Container(
                                  decoration: const BoxDecoration(color: Colors.black54, shape: BoxShape.circle),
                                  child: const Icon(Icons.close, size: 18, color: Colors.redAccent),
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              const SizedBox(height: 24),
              Text(isGerman ? 'Zusammenfassung der Werte' : 'Resumen de Métricas', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: Colors.grey)),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(color: const Color(0xFF1A1D24), borderRadius: BorderRadius.circular(16)),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(isGerman ? 'Distanz:' : 'Distancia:', style: const TextStyle(color: Colors.grey)),
                        Text('${widget.distanceKm.toStringAsFixed(2)} km', style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.white)),
                      ],
                    ),
                    const Divider(color: Colors.white10, height: 20),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(isGerman ? 'Bewegungszeit:' : 'Tiempo Movimiento:', style: const TextStyle(color: Colors.grey)),
                        Text(_formatTimer(widget.movingSeconds), style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.white)),
                      ],
                    ),
                    const Divider(color: Colors.white10, height: 20),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(isGerman ? 'Gesamtzeit:' : 'Tiempo Total:', style: const TextStyle(color: Colors.grey)),
                        Text(_formatTimer(widget.totalSeconds), style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.white)),
                      ],
                    ),
                    const Divider(color: Colors.white10, height: 20),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(isGerman ? 'Durchschnittsgeschwindigkeit:' : 'Velocidad Media:', style: const TextStyle(color: Colors.grey)),
                        Text('${widget.avgSpeed.toStringAsFixed(1)} km/h', style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.white)),
                      ],
                    ),
                    const Divider(color: Colors.white10, height: 20),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(isGerman ? 'Höhenmeter:' : 'Desnivel Positivo:', style: const TextStyle(color: Colors.grey)),
                        Text('${elevationPreview.ascentM.toStringAsFixed(0)} m', style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.white)),
                      ],
                    ),
                    const Divider(color: Colors.white10, height: 20),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(isGerman ? 'Max. Steigung:' : 'Inclinación Máxima:', style: const TextStyle(color: Colors.grey)),
                        Text('${displayMaxGrade.toStringAsFixed(1)} %', style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.amber)),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 32),
              ElevatedButton(
                onPressed: _saveToNeon,
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFFC5200),
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  minimumSize: const Size(double.infinity, 54),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                ),
                child: Text(
                  isGerman ? 'AKTIVITÄT SPEICHERN' : 'GUARDAR ACTIVIDAD',
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, letterSpacing: 1.0, color: Colors.white),
                ),
              ),
              const SizedBox(height: 14),
              OutlinedButton(
                onPressed: _confirmAndDiscard,
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.redAccent,
                  side: const BorderSide(color: Colors.redAccent, width: 1.5),
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  minimumSize: const Size(double.infinity, 48),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                ),
                child: Text(
                  isGerman ? 'VERWERFEN' : 'DESCARTAR',
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold, letterSpacing: 1.0),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class PremiumSavingScreen extends StatelessWidget {
  final bool isGerman;

  const PremiumSavingScreen({super.key, this.isGerman = false});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0F1115),
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const CircularProgressIndicator(color: Color(0xFFFC5200)),
            const SizedBox(height: 20),
            Text(
              isGerman ? 'Aktivität und Trackpoints werden gespeichert...' : 'Guardando actividad y trackpoints...',
              style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
            ),
          ],
        ),
      ),
    );
  }
}



