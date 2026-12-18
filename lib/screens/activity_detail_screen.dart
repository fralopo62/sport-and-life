import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart' as gmaps;
import '../main.dart';
import '../services/neon_api_service.dart';
import '../features/telemetry/services/elevation_processor.dart';
import '../features/telemetry/widgets/elevation_speed_chart.dart';
import '../services/route_tracking_service.dart';
import 'activity_detail_header.dart';
import 'activity_detail_photos.dart';
import 'activity_detail_metrics.dart';
import 'activity_detail_map.dart';


class ActivityDetailScreen extends StatefulWidget {
  final Map<String, dynamic> activity;
  final List<gmaps.LatLng> routePoints;

  const ActivityDetailScreen({
    super.key,
    required this.activity,
    required this.routePoints,
  });

  @override
  State<ActivityDetailScreen> createState() => _ActivityDetailScreenState();
}

class _ActivityDetailScreenState extends State<ActivityDetailScreen> {
  late String _currentTitle;
  String? _currentSport;

  @override
  void initState() {
    super.initState();
    _currentTitle = _cleanTitle(
      (widget.activity['title'] ?? (WidgetsBinding.instance.platformDispatcher.locale.languageCode.toLowerCase().startsWith('de') ? 'Routendetails' : 'Detalle de Ruta')).toString(),
    );
    _currentSport = _resolveSportType();
  }

  static String _normalizeIdentity(String? value) {
    return (value ?? '')
        .trim()
        .toLowerCase()
        .replaceAll('á', 'a')
        .replaceAll('é', 'e')
        .replaceAll('í', 'i')
        .replaceAll('ó', 'o')
        .replaceAll('ú', 'u')
        .replaceAll('ä', 'a')
        .replaceAll('ö', 'o')
        .replaceAll('ü', 'u')
        .replaceAll(RegExp(r'\s+'), ' ');
  }

  bool get _isOwner {
    final profile = NeonApiService.activeProfile;
    if (profile == null) return false;

    final String activeId = _normalizeIdentity(profile.id);
    final String activeEmail = _normalizeIdentity(profile.email);
    final String activeName = _normalizeIdentity(profile.displayName);

    final String ownerId = _normalizeIdentity(
      (widget.activity['profile_id'] ??
              widget.activity['user_id'] ??
              widget.activity['owner_id'] ??
              widget.activity['athlete_id'] ??
              '')
          .toString(),
    );
    if (ownerId.isNotEmpty) {
      return ownerId == activeId ||
          (activeEmail.isNotEmpty && ownerId == activeEmail);
    }

    final String ownerEmail = _normalizeIdentity(
      (widget.activity['athlete_email'] ??
              widget.activity['user_email'] ??
              widget.activity['email'] ??
              '')
          .toString(),
    );
    if (ownerEmail.isNotEmpty && activeEmail.isNotEmpty) {
      return ownerEmail == activeEmail;
    }

    final String rawAthleteName =
        (widget.activity['athlete_name'] ?? '').toString().trim();
    if (rawAthleteName.isNotEmpty) {
      final matched = NeonApiService.matchFamilyProfile(
        displayName: rawAthleteName,
        email: rawAthleteName.contains('@') ? rawAthleteName : null,
      );
      if (matched != null) {
        return _normalizeIdentity(matched.id) == activeId;
      }

      final String ownerName = _normalizeIdentity(rawAthleteName);
      if (ownerName.isNotEmpty && activeName.isNotEmpty) {
        return ownerName == activeName ||
            ownerName.startsWith('$activeName ') ||
            activeName.startsWith('$ownerName ');
      }
    }

    return false;
  }

  String _cleanTitle(String rawTitle) {
    if (rawTitle.contains('[') && rawTitle.contains(']')) {
      final startIndex = rawTitle.indexOf('[');
      return rawTitle.substring(0, startIndex).trim();
    }
    return rawTitle.trim();
  }

  String? _resolveSportType() {
    final raw = widget.activity['sport'] ??
        widget.activity['sport_type'] ??
        widget.activity['activity_type'] ??
        widget.activity['type'] ??
        widget.activity['deporte'];
    return raw?.toString();
  }

  String? _resolveStartTimeRaw() {
    final candidates = [
      widget.activity['start_time'],
      widget.activity['startTime'],
      widget.activity['started_at'],
      widget.activity['created_at'],
    ];
    for (final val in candidates) {
      if (val != null && val.toString().trim().isNotEmpty) {
        return val.toString().trim();
      }
    }
    return null;
  }

  String _resolveLocationDisplay(AppStrings strings) {
    final rawLoc = widget.activity['location'];
    if (rawLoc != null) {
      final cleaned = rawLoc.toString().trim();
      if (cleaned.isNotEmpty && cleaned.toLowerCase() != 'null') {
        return cleaned;
      }
    }
    return strings.defaultLocation;
  }

  void _popWithResult(dynamic result) {
    if (!mounted) return;
    Navigator.of(context).pop(result);
  }


  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    final String athleteName =
        (widget.activity['athlete_name'] ?? strings.defaultAthleteName)
            .toString();
    final String? avatarUrl = widget.activity['avatar_url']?.toString();
    final String locationName = _resolveLocationDisplay(strings);
    final String? rawStartTime = _resolveStartTimeRaw();
    final String formattedDateTime = strings.formatActivityDate(rawStartTime);
    final storedPhotos = widget.activity['photos'];
    final List<dynamic> initialPhotos =
        storedPhotos is List ? storedPhotos : const <dynamic>[];
    final dynamic rawActivityId = widget.activity['id'];
    final String? activityId = rawActivityId?.toString();
    final String? sportType = _currentSport ?? _resolveSportType();
    final bool canManageActivity = _isOwner;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          _popWithResult(true);
        }
      },
      child: Scaffold(
        appBar: ActivityDetailAppBar(
          activity: widget.activity,
          currentTitle: _currentTitle,
          isOwner: canManageActivity,
          onTitleUpdated: (newTitle) {
            if (!canManageActivity) return;
            setState(() {
              _currentTitle = newTitle;
            });
          },
          onSportUpdated: (newSport) {
            if (!canManageActivity) return;
            setState(() {
              _currentSport = newSport;
            });
          },
          onDeleted: () {
            if (!canManageActivity) return;
            if (rawActivityId != null) {
              _popWithResult({'deletedId': rawActivityId});
            } else {
              _popWithResult(true);
            }
          },
          routePoints: widget.routePoints,
        ),
        body: ListView(
          padding: const EdgeInsets.all(14),
          children: [
            ActivityAthleteHeaderCard(
              athleteName: athleteName,
              avatarUrl: avatarUrl,
              locationName: locationName,
              formattedDateTime:
                  formattedDateTime.isNotEmpty ? formattedDateTime : null,
            ),

            ActivityDetailPhotos(
              activityId: widget.activity['id'],
              initialPhotos: initialPhotos,
            ),
            if (widget.routePoints.isNotEmpty) ...[
              const SizedBox(height: 16),
              ActivityDetailMap(routePoints: widget.routePoints),
            ],
            const SizedBox(height: 16),
            _ActivityTelemetrySection(
              activityId: activityId,
              activity: widget.activity,
              fallbackRoutePoints: widget.routePoints,
            ),
            const SizedBox(height: 16),
            ActivityDetailMetrics(activity: widget.activity),
            if (activityId != null) ...[
              const SizedBox(height: 16),
              _KmSplitsSection(
                key: ValueKey('$activityId-$sportType'),
                activityId: activityId,
                sportType: sportType,
                activity: widget.activity,
              ),
            const SizedBox(height: 16),
            ],
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }
}

int _calculateStepsFromSpeed(double distanceKm, double speedKmh) {
  if (distanceKm <= 0 || speedKmh <= 0) return 0;
  final double stepsPerKm;
  if (speedKmh < 4.5) {
    stepsPerKm = 1450.0;
  } else if (speedKmh <= 6.0) {
    stepsPerKm = 1300.0;
  } else {
    stepsPerKm = 1150.0;
  }
  return (distanceKm * stepsPerKm).round();
}

String _formatPaceFromSecondsPerKm(double paceSecPerKm) {
  if (paceSecPerKm <= 0 || paceSecPerKm.isInfinite || paceSecPerKm.isNaN) {
    return '--:-- /km';
  }
  final totalSec = paceSecPerKm.round();
  final mins = totalSec ~/ 60;
  final secs = totalSec % 60;
  return '${mins.toString().padLeft(2, '0')}:${secs.toString().padLeft(2, '0')} /km';
}

String _formatDurationMilliseconds(int totalMs) {
  if (totalMs <= 0) return '--:--';
  final totalSec = (totalMs / 1000.0).round();
  final hours = totalSec ~/ 3600;
  final mins = (totalSec % 3600) ~/ 60;
  final secs = totalSec % 60;
  if (hours > 0) {
    return '$hours:${mins.toString().padLeft(2, '0')}:${secs.toString().padLeft(2, '0')}';
  }
  return '${mins.toString().padLeft(2, '0')}:${secs.toString().padLeft(2, '0')}';
}

double _haversineMeters(
  double lat1,
  double lon1,
  double lat2,
  double lon2,
) {
  const double earthRadius = 6371000.0;
  final double dLat = (lat2 - lat1) * math.pi / 180.0;
  final double dLon = (lon2 - lon1) * math.pi / 180.0;
  final double a = math.sin(dLat / 2) * math.sin(dLat / 2) +
      math.cos(lat1 * math.pi / 180.0) *
          math.cos(lat2 * math.pi / 180.0) *
          math.sin(dLon / 2) *
          math.sin(dLon / 2);
  final double c = 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
  return earthRadius * c;
}

class _KmSplit {
  final int kmNumber;
  final double distanceMeters;
  final Duration duration;
  final double? avgElevationMeters;

  const _KmSplit({
    required this.kmNumber,
    required this.distanceMeters,
    required this.duration,
    this.avgElevationMeters,
  });

  bool get isCompleteKm => distanceMeters >= 995.0;

  double get distanceKm => distanceMeters / 1000.0;

  double get speedKmh {
    final seconds = duration.inMilliseconds / 1000.0;
    if (seconds <= 0 || distanceKm <= 0) return 0;
    return distanceKm / (seconds / 3600.0);
  }

  int get steps => _calculateStepsFromSpeed(distanceKm, speedKmh);

  double get paceSecondsPerKm {
    if (distanceMeters <= 0) return 0;
    return (duration.inMilliseconds / 1000.0) / (distanceMeters / 1000.0);
  }

  String get formattedPace => _formatPaceFromSecondsPerKm(paceSecondsPerKm);

  String get formattedDuration =>
      _formatDurationMilliseconds(duration.inMilliseconds);
}

class _TrackSample {
  final double movingSec;
  final double distanceM;
  final double? elevationM;

  _TrackSample({
    required this.movingSec,
    required this.distanceM,
    this.elevationM,
  });
}

class _KmSplitsSection extends StatefulWidget {
  final String activityId;
  final String? sportType;
  final Map<String, dynamic> activity;

  const _KmSplitsSection({
    super.key,
    required this.activityId,
    required this.sportType,
    required this.activity,
  });

  @override
  State<_KmSplitsSection> createState() => _KmSplitsSectionState();
}

class _KmSplitsSectionState extends State<_KmSplitsSection> {
  late Future<List<_KmSplit>> _splitsFuture;

  @override
  void initState() {
    super.initState();
    _splitsFuture = _loadSplits();
  }

  @override
  void didUpdateWidget(covariant _KmSplitsSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.activityId != widget.activityId ||
        oldWidget.sportType != widget.sportType) {
      _splitsFuture = _loadSplits();
    }
  }

  Future<List<_KmSplit>> _loadSplits() {
    return _fetchSplits(
      activityId: widget.activityId,
      sportType: widget.sportType,
      activity: widget.activity,
    );
  }

  static bool _isWalkingOrHiking(String? sportType) {
    if (sportType == null) return false;
    final normalized = sportType
        .trim()
        .toLowerCase()
        .replaceAll('á', 'a')
        .replaceAll('é', 'e')
        .replaceAll('í', 'i')
        .replaceAll('ó', 'o')
        .replaceAll('ú', 'u');

    return normalized.contains('camin') ||
        normalized.contains('sender') ||
        normalized.contains('trek') ||
        normalized.contains('andar') ||
        normalized.contains('pie') ||
        normalized.contains('walk') ||
        normalized.contains('hik') ||
        normalized.contains('wander');
  }

  static List<_KmSplit> _normalizeSplitsToActivity(
    List<_KmSplit> rawSplits,
    Map<String, dynamic> activity,
  ) {
    if (rawSplits.isEmpty) return const [];

    final double officialDistKm =
        ((activity['distance_km'] ?? activity['distance'] ?? 0) as num)
            .toDouble();
    final double officialDistM = officialDistKm > 0
        ? (officialDistKm > 100 ? officialDistKm : officialDistKm * 1000.0)
        : 0.0;
    final double officialMovingSec =
        ((activity['moving_seconds'] ?? 0) as num).toDouble();

    final trimmed = <_KmSplit>[];
    if (officialDistM > 0) {
      double remainingDist = officialDistM;
      for (int i = 0; i < rawSplits.length; i++) {
        if (remainingDist <= 5.0) break;
        final s = rawSplits[i];
        if (s.distanceMeters <= remainingDist + 5.0) {
          trimmed.add(
            _KmSplit(
              kmNumber: i + 1,
              distanceMeters: s.distanceMeters,
              duration: s.duration,
              avgElevationMeters: s.avgElevationMeters,
            ),
          );
          remainingDist -= s.distanceMeters;
        } else {
          final ratio = (remainingDist / s.distanceMeters).clamp(0.05, 1.0);
          final scaledMs = (s.duration.inMilliseconds * ratio).round();
          trimmed.add(
            _KmSplit(
              kmNumber: i + 1,
              distanceMeters: remainingDist,
              duration: Duration(milliseconds: scaledMs),
              avgElevationMeters: s.avgElevationMeters,
            ),
          );
          remainingDist = 0;
          break;
        }
      }
    } else {
      trimmed.addAll(rawSplits);
    }

    if (trimmed.isEmpty) return const [];

    final paces = trimmed
        .where((s) => s.paceSecondsPerKm > 0)
        .map((s) => s.paceSecondsPerKm)
        .toList()
      ..sort();

    if (paces.isEmpty) return trimmed;

    final double medianPace = paces[paces.length ~/ 2];
    final cleanedDurationsSec = <double>[];

    for (final s in trimmed) {
      double sec = s.duration.inMilliseconds / 1000.0;
      if (s.paceSecondsPerKm > medianPace * 1.6 && s.distanceKm > 0) {
        sec = medianPace * s.distanceKm;
      }
      cleanedDurationsSec.add(sec);
    }

    final double sumCleanedSec =
        cleanedDurationsSec.fold<double>(0.0, (a, b) => a + b);
    final double timeScale = (officialMovingSec > 0 && sumCleanedSec > 0)
        ? (officialMovingSec / sumCleanedSec)
        : 1.0;

    final result = <_KmSplit>[];
    for (int i = 0; i < trimmed.length; i++) {
      final s = trimmed[i];
      final adjustedMs = (cleanedDurationsSec[i] * timeScale * 1000.0).round();
      result.add(
        _KmSplit(
          kmNumber: s.kmNumber,
          distanceMeters: s.distanceMeters,
          duration: Duration(milliseconds: adjustedMs > 0 ? adjustedMs : 1000),
          avgElevationMeters: s.avgElevationMeters,
        ),
      );
    }

    return result;
  }

  static List<_KmSplit> _parseSplitsFromActivityColumn(
      Map<String, dynamic> activity) {
    final rawSplits = activity['splits'];
    if (rawSplits == null) return const [];

    dynamic decoded = rawSplits;
    if (rawSplits is String) {
      final trimmed = rawSplits.trim();
      if (trimmed.isEmpty || trimmed == '[]') return const [];
      try {
        decoded = jsonDecode(trimmed);
      } catch (_) {
        return const [];
      }
    }

    if (decoded is! List || decoded.isEmpty) return const [];

    final totalDistKm =
        ((activity['distance_km'] ?? activity['distance'] ?? 0) as num)
            .toDouble();
    final totalMovingSec =
        ((activity['moving_seconds'] ?? activity['total_seconds'] ?? 0) as num)
            .toInt();
    final avgSpeedKmh =
        ((activity['avg_speed_kmh'] ?? activity['avg_speed'] ?? 0) as num)
            .toDouble();

    final fallbackPaceSecPerKm = (totalDistKm > 0 && totalMovingSec > 0)
        ? totalMovingSec / totalDistKm
        : (avgSpeedKmh > 0 ? 3600.0 / avgSpeedKmh : 0.0);

    final result = <_KmSplit>[];
    for (int i = 0; i < decoded.length; i++) {
      final item = decoded[i];
      if (item is! Map) continue;

      final kmNum =
          ((item['km'] ?? item['km_number'] ?? (i + 1)) as num).toInt();
      final distKmItem =
          ((item['distance_km'] ?? item['km_distance'] ?? 1.0) as num)
              .toDouble();
      final distMeters = (distKmItem > 0 ? distKmItem : 1.0) * 1000.0;

      final secRaw =
          item['duration_seconds'] ?? item['moving_seconds'] ?? item['seconds'];
      int secs = secRaw is num ? secRaw.toInt() : 0;

      if (secs <= 0 && item['pace_seconds_per_km'] is num) {
        secs = ((item['pace_seconds_per_km'] as num).toDouble() *
                (distMeters / 1000.0))
            .round();
      }
      if (secs <= 0 && fallbackPaceSecPerKm > 0) {
        secs = (fallbackPaceSecPerKm * (distMeters / 1000.0)).round();
      }

      if (secs > 0) {
        result.add(
          _KmSplit(
            kmNumber: kmNum > 0 ? kmNum : i + 1,
            distanceMeters: distMeters,
            duration: Duration(seconds: secs),
          ),
        );
      }
    }

    return _normalizeSplitsToActivity(result, activity);
  }

  static Future<List<dynamic>> _fetchTrackpointsFromNeon(
    String activityId,
    Map<String, dynamic> activity,
  ) async {
    final inlineTps = activity['trackpoints'];
    if (inlineTps is List && inlineTps.isNotEmpty) {
      return inlineTps;
    }
    if (inlineTps is String && inlineTps.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(inlineTps);
        if (decoded is List && decoded.isNotEmpty) {
          return decoded;
        }
      } catch (_) {}
    }

    if (!NeonApiService.isConfigured) {
      return const [];
    }

    try {
      final api = NeonApiService();
      final rows = await api.fetchTrackpoints(activityId);
      return rows;
    } catch (_) {
      return const [];
    }
  }

  static Future<List<_KmSplit>> _fetchSplits({
    required String activityId,
    required String? sportType,
    required Map<String, dynamic> activity,
    bool includePartialLastKm = true,
  }) async {
    if (!_isWalkingOrHiking(sportType)) {
      return const [];
    }

    final rows = await _fetchTrackpointsFromNeon(activityId, activity);

    final parsedRows = <Map<String, dynamic>>[];
    for (final row in rows) {
      if (row is! Map) continue;
      final rawTs = row['timestamp'] ?? row['ts'] ?? row['recorded_at'];
      if (rawTs == null) continue;
      final parsedTime = DateTime.tryParse(rawTs.toString());
      if (parsedTime == null) continue;

      parsedRows.add({
        'time': parsedTime.toUtc(),
        'dist':
            ((row['distance_from_start'] ?? row['dist'] ?? row['distance_m'])
                    as num?)
                ?.toDouble(),
        'elev': ((row['elevation'] ?? row['ele'] ?? row['altitude']) as num?)
            ?.toDouble(),
        'lat': ((row['latitude'] ?? row['lat']) as num?)?.toDouble(),
        'lng': ((row['longitude'] ?? row['lng'] ?? row['lon']) as num?)
            ?.toDouble(),
      });
    }

    if (parsedRows.length >= 2) {
      parsedRows.sort(
        (a, b) => (a['time'] as DateTime).compareTo(b['time'] as DateTime),
      );

      final bool hasStoredDist = parsedRows.any((r) {
        final d = r['dist'] as double?;
        return d != null && !d.isNaN && d > 0;
      });

      final rawDistances = <double>[];
      double cumulativeMeters = 0.0;
      double? prevLat;
      double? prevLng;

      for (final r in parsedRows) {
        final lat = r['lat'] as double?;
        final lng = r['lng'] as double?;
        double distM;
        if (hasStoredDist && r['dist'] != null && !(r['dist'] as double).isNaN) {
          distM = r['dist'] as double;
        } else {
          if (lat != null && lng != null && prevLat != null && prevLng != null) {
            cumulativeMeters += _haversineMeters(prevLat, prevLng, lat, lng);
          }
          distM = cumulativeMeters;
        }
        if (lat != null && lng != null) {
          prevLat = lat;
          prevLng = lng;
        }
        rawDistances.add(distM);
      }

      final double rawStartDist = rawDistances.first;
      final double rawTotalDist = rawDistances.last - rawStartDist;

      if (rawTotalDist > 0) {
        final rawMovingTimes = <double>[0.0];
        double accMovingSec = 0.0;

        for (int i = 1; i < parsedRows.length; i++) {
          final prevTime = parsedRows[i - 1]['time'] as DateTime;
          final currTime = parsedRows[i]['time'] as DateTime;
          final double dtSec =
              currTime.difference(prevTime).inMilliseconds / 1000.0;
          final double ddMeters = (rawDistances[i] - rawDistances[i - 1]).abs();

          if (dtSec > 0) {
            final double speedMs = ddMeters / dtSec;
            if (!(dtSec > 20.0 && speedMs < 0.35) &&
                !(speedMs < 0.25 && ddMeters < 1.5)) {
              accMovingSec += dtSec;
            }
          }
          rawMovingTimes.add(accMovingSec);
        }

        final samples = <_TrackSample>[];
        for (int i = 0; i < parsedRows.length; i++) {
          samples.add(
            _TrackSample(
              movingSec: rawMovingTimes[i],
              distanceM: rawDistances[i] - rawStartDist,
              elevationM: parsedRows[i]['elev'] as double?,
            ),
          );
        }

        final double totalMeters = samples.last.distanceM;
        if (totalMeters > 0) {
          final splits = <_KmSplit>[];
          int nextKmIndex = 1;
          double targetDist = 1000.0;
          double splitStartSec = 0.0;
          double splitStartDist = 0.0;

          for (int i = 1; i < samples.length; i++) {
            final prev = samples[i - 1];
            final curr = samples[i];

            while (curr.distanceM >= targetDist) {
              final spanDist = curr.distanceM - prev.distanceM;
              final ratio = spanDist > 0
                  ? ((targetDist - prev.distanceM) / spanDist).clamp(0.0, 1.0)
                  : 0.0;
              final spanSec = curr.movingSec - prev.movingSec;
              final crossingSec = prev.movingSec + (spanSec * ratio);

              splits.add(
                _KmSplit(
                  kmNumber: nextKmIndex,
                  distanceMeters: 1000.0,
                  duration: Duration(
                    milliseconds:
                        ((crossingSec - splitStartSec) * 1000).round(),
                  ),
                  avgElevationMeters:
                      _averageElevation(samples, splitStartDist, targetDist),
                ),
              );

              nextKmIndex++;
              targetDist = nextKmIndex * 1000.0;
              splitStartSec = crossingSec;
              splitStartDist = targetDist - 1000.0;
            }
          }

          final endSample = samples.last;
          final remainingMeters = endSample.distanceM - splitStartDist;
          if (includePartialLastKm && remainingMeters >= 20.0) {
            final remSec = endSample.movingSec - splitStartSec;
            if (remSec > 0) {
              splits.add(
                _KmSplit(
                  kmNumber: nextKmIndex,
                  distanceMeters: remainingMeters,
                  duration: Duration(milliseconds: (remSec * 1000).round()),
                  avgElevationMeters: _averageElevation(
                    samples,
                    splitStartDist,
                    endSample.distanceM,
                  ),
                ),
              );
            }
          }

          if (splits.isNotEmpty) {
            return _normalizeSplitsToActivity(splits, activity);
          }
        }
      }
    }

    return _parseSplitsFromActivityColumn(activity);
  }

  static double? _averageElevation(
    List<_TrackSample> samples,
    double fromDist,
    double toDist,
  ) {
    final values = samples
        .where((s) =>
            s.distanceM >= fromDist &&
            s.distanceM <= toDist &&
            s.elevationM != null)
        .map((s) => s.elevationM!)
        .toList();
    if (values.isEmpty) return null;
    final sum = values.reduce((a, b) => a + b);
    return sum / values.length;
  }

  Color _colorForSplit(_KmSplit split, List<_KmSplit> allSplits) {
    const Color partialYellow = Color(0xFFFACC15);
    const Color fastestGreen = Color(0xFF4ADE80);
    const Color slowestRed = Color(0xFFF87171);
    const Color standardBlue = Color(0xFF60A5FA);

    if (!split.isCompleteKm) {
      return partialYellow;
    }

    final completePaces = allSplits
        .where((s) => s.isCompleteKm && s.paceSecondsPerKm > 0)
        .map((s) => s.paceSecondsPerKm)
        .toList();

    if (completePaces.length < 2) {
      return standardBlue;
    }

    final double minPace = completePaces.reduce(math.min);
    final double maxPace = completePaces.reduce(math.max);

    if ((maxPace - minPace).abs() < 0.01) {
      return standardBlue;
    }

    final double currentPace = split.paceSecondsPerKm;
    if ((currentPace - minPace).abs() < 0.01) {
      return fastestGreen;
    }
    if ((currentPace - maxPace).abs() < 0.01) {
      return slowestRed;
    }

    return standardBlue;
  }

  @override
  Widget build(BuildContext context) {
    if (!_isWalkingOrHiking(widget.sportType)) {
      return const SizedBox.shrink();
    }

    final strings = AppStrings.of(context);

    return FutureBuilder<List<_KmSplit>>(
      future: _splitsFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 10),
            child: Center(
              child: CircularProgressIndicator(color: Color(0xFFFC5200)),
            ),
          );
        }

        final splits = snapshot.data ?? const [];
        if (splits.isEmpty) {
          return const SizedBox.shrink();
        }

        final totalSteps =
            splits.fold<int>(0, (acc, split) => acc + split.steps);

        final sectionTitle =
            strings.isGerman ? 'Kilometer-Tempo' : 'Paso por kilómetro';
        final timeLabel = strings.isGerman ? 'Zeit' : 'Tiempo';
        final stepsLabel = strings.isGerman ? 'Schritte' : 'Pasos';

        return Container(
          decoration: BoxDecoration(
            color: const Color(0xFF1A1D24),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                sectionTitle,
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.bold,
                  color: Colors.white,
                ),
              ),
              const SizedBox(height: 6),
              ...splits.map((split) {
                final isPartial = !split.isCompleteKm;
                final kmPartLabel =
                    (split.distanceMeters / 1000).toStringAsFixed(2);
                final labelKm = isPartial
                    ? (strings.isGerman
                        ? 'Reststrecke ($kmPartLabel km)'
                        : 'Tramo final ($kmPartLabel km)')
                    : 'Km ${split.kmNumber}';

                final Color splitColor = _colorForSplit(split, splits);

                return Container(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  decoration: BoxDecoration(
                    border: Border(
                      bottom: BorderSide(
                        color: Colors.white.withValues(alpha: 0.06),
                      ),
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Row(
                          children: [
                            Text(
                              labelKm,
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.bold,
                                color: splitColor,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Flexible(
                              child: Text(
                                '$timeLabel: ${split.formattedDuration}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 13,
                                  color: Colors.white70,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        split.formattedPace,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: splitColor,
                        ),
                      ),
                    ],
                  ),
                );
              }),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    stepsLabel,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
                  Text(
                    '$totalSteps',
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFFFC5200),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}



class _ActivityTelemetrySection extends StatefulWidget {
  final String? activityId;
  final Map<String, dynamic> activity;
  final List<gmaps.LatLng> fallbackRoutePoints;

  const _ActivityTelemetrySection({
    required this.activityId,
    required this.activity,
    required this.fallbackRoutePoints,
  });

  @override
  State<_ActivityTelemetrySection> createState() => _ActivityTelemetrySectionState();
}

class _ActivityTelemetrySectionState extends State<_ActivityTelemetrySection> {
  final ElevationProcessor _elevationProcessor = const ElevationProcessor();
  int? _selectedIndex;
  bool _loading = true;
  List<RoutePoint> _routePoints = const [];
  List<TelemetrySeriesItem> _seriesItems = const [];

  @override
  void initState() {
    super.initState();
    _loadTelemetry();
  }

  Future<void> _loadTelemetry() async {
    List<dynamic> rows = const [];
    final inlineTps = widget.activity['trackpoints'];
    if (inlineTps is List && inlineTps.isNotEmpty) {
      rows = inlineTps;
    } else if (inlineTps is String && inlineTps.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(inlineTps);
        if (decoded is List && decoded.isNotEmpty) {
          rows = decoded;
        }
      } catch (_) {}
    }

    final id = widget.activityId;
    if (rows.isEmpty && id != null && id.isNotEmpty && NeonApiService.isConfigured) {
      try {
        rows = await NeonApiService().fetchTrackpoints(id);
      } catch (_) {
        rows = const [];
      }
    }

    final parsedPoints = <RoutePoint>[];
    final parsedItems = <TelemetrySeriesItem>[];
    double accKm = 0.0;
    double? prevLat;
    double? prevLng;
    DateTime? prevTime;

    for (int i = 0; i < rows.length; i++) {
      final row = rows[i];
      if (row is! Map) continue;

      final lat = ((row['latitude'] ?? row['lat']) as num?)?.toDouble();
      final lng = ((row['longitude'] ?? row['lng'] ?? row['lon']) as num?)?.toDouble();
      if (lat == null || lng == null || !lat.isFinite || !lng.isFinite) continue;

      final elev = ((row['elevation'] ?? row['ele'] ?? row['altitude']) as num?)
          ?.toDouble();
      final rawDist =
          ((row['distance_from_start'] ?? row['dist'] ?? row['distance_m']) as num?)
              ?.toDouble();
      final rawSpeedMs =
          ((row['speed_ms'] ?? row['speed']) as num?)?.toDouble();
      final rawTs = row['timestamp'] ?? row['ts'] ?? row['recorded_at'];
      final ts = rawTs != null ? DateTime.tryParse(rawTs.toString()) : null;

      if (rawDist != null && rawDist.isFinite && rawDist >= 0) {
        accKm = rawDist / 1000.0;
      } else if (prevLat != null && prevLng != null) {
        accKm += _haversineKm(prevLat, prevLng, lat, lng);
      }

      double? speedKmh;
      if (rawSpeedMs != null && rawSpeedMs.isFinite && rawSpeedMs >= 0) {
        speedKmh = rawSpeedMs * 3.6;
      } else if (prevLat != null &&
          prevLng != null &&
          ts != null &&
          prevTime != null) {
        final dtSec = ts.difference(prevTime).inMilliseconds / 1000.0;
        if (dtSec > 0) {
          final segKm = _haversineKm(prevLat, prevLng, lat, lng);
          speedKmh = (segKm / (dtSec / 3600.0)).clamp(0.0, 140.0);
        }
      }

      parsedPoints.add(RoutePoint(lat: lat, lng: lng, elevationM: elev));
      parsedItems.add(
        TelemetrySeriesItem(
          distanceKm: accKm,
          elevationM: elev,
          speedKmh: speedKmh,
        ),
      );

      prevLat = lat;
      prevLng = lng;
      prevTime = ts;
    }

    if (parsedPoints.isEmpty && widget.fallbackRoutePoints.isNotEmpty) {
      double fallbackKm = 0.0;
      for (int i = 0; i < widget.fallbackRoutePoints.length; i++) {
        final p = widget.fallbackRoutePoints[i];
        if (i > 0) {
          final prev = widget.fallbackRoutePoints[i - 1];
          fallbackKm += _haversineKm(prev.latitude, prev.longitude, p.latitude, p.longitude);
        }
        parsedPoints.add(RoutePoint(lat: p.latitude, lng: p.longitude));
        parsedItems.add(TelemetrySeriesItem(distanceKm: fallbackKm));
      }
    }

    final totalSeriesKm = parsedItems.isNotEmpty ? parsedItems.last.distanceKm : 0.0;
    final smoothedPoints = _elevationProcessor.buildAdaptiveRoutePoints(parsedPoints, distanceKm: totalSeriesKm);
    final smoothedElevs = _elevationProcessor.smoothElevationSeries(
      parsedItems.map((e) => e.elevationM).toList(),
      distanceKm: totalSeriesKm,
    );

    final finalItems = <TelemetrySeriesItem>[
      for (int i = 0; i < parsedItems.length; i++)
        TelemetrySeriesItem(
          distanceKm: parsedItems[i].distanceKm,
          elevationM: smoothedElevs[i] ?? parsedItems[i].elevationM,
          speedKmh: parsedItems[i].speedKmh,
        ),
    ];

    if (!mounted) return;
    setState(() {
      _routePoints = smoothedPoints;
      _seriesItems = finalItems;
      _loading = false;
    });
  }

  static double _haversineKm(
    double lat1,
    double lon1,
    double lat2,
    double lon2,
  ) {
    const r = 6371.0;
    final dLat = (lat2 - lat1) * math.pi / 180.0;
    final dLon = (lon2 - lon1) * math.pi / 180.0;
    final a = math.pow(math.sin(dLat / 2), 2) +
        math.cos(lat1 * math.pi / 180.0) *
            math.cos(lat2 * math.pi / 180.0) *
            math.pow(math.sin(dLon / 2), 2);
    return 2 * r * math.asin(math.sqrt(a.clamp(0.0, 1.0)));
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const SizedBox(
        height: 80,
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (_routePoints.isEmpty && _seriesItems.length < 2) {
      return const SizedBox.shrink();
    }

    final isGerman = Localizations.localeOf(context).languageCode.toLowerCase() == 'de';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_seriesItems.length >= 2) ...[
          ElevationSpeedChart(
            items: _seriesItems,
            selectedIndex: _selectedIndex,
            height: 175,
            mode: ElevationChartMode.elevation,
            isGerman: isGerman,
            onSelectIndex: (idx) => setState(() => _selectedIndex = idx),
          ),
          const SizedBox(height: 12),
          ElevationSpeedChart(
            items: _seriesItems,
            selectedIndex: _selectedIndex,
            height: 175,
            mode: ElevationChartMode.speed,
            isGerman: isGerman,
            onSelectIndex: (idx) => setState(() => _selectedIndex = idx),
          ),
        ],
      ],
    );
  }
}







