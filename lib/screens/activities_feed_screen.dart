import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart' as gmaps;
import '../main.dart';
import 'activity_detail_screen.dart';
import '../services/activities_disk_cache.dart';
import '../services/gpx_fit_importer.dart';
import '../services/neon_api_service.dart';
import '../services/sportlife_sync_service.dart';

class _PreparedRouteData {
  final List<gmaps.LatLng> points;

  const _PreparedRouteData({
    required this.points,
  });
}

class ActivitiesFeedScreen extends StatefulWidget {
  const ActivitiesFeedScreen({super.key});

  static const String _defaultCacheScope = 'all';
  static List<dynamic>? cachedActivities;
  static double? lastKnownTemperature;

  static void removeFromCache(dynamic activityId) {
    if (cachedActivities == null || activityId == null) return;
    final target = activityId.toString();
    cachedActivities = cachedActivities!
        .where((item) =>
            item is Map<String, dynamic> && item['id']?.toString() != target)
        .toList();
    unawaited(ActivitiesDiskCache.write(_defaultCacheScope, cachedActivities!));
  }

  static Future<List<dynamic>?> preloadActivities() async {
    if (cachedActivities == null || cachedActivities!.isEmpty) {
      final diskItems = await ActivitiesDiskCache.read(_defaultCacheScope);
      if (diskItems != null && diskItems.isNotEmpty) {
        cachedActivities = diskItems;
      }
    }

    try {
      final api = NeonApiService();
      if (!NeonApiService.isConfigured) return cachedActivities;
      final list = await api.fetchActivities();
      cachedActivities = list;
      await ActivitiesDiskCache.write(_defaultCacheScope, list);
      return cachedActivities;
    } catch (_) {
      return cachedActivities;
    }
  }

  @override
  State<ActivitiesFeedScreen> createState() => _ActivitiesFeedScreenState();
}

class _ActivitiesFeedScreenState extends State<ActivitiesFeedScreen> {
  static const String _brandLogoAsset = 'assets/images/logo_sport_and_life.png';
  static const Color _launcherIconBgColor = Color(0xFF090A0D);
  static const MethodChannel _appLauncherChannel =
      MethodChannel('com.sportandlife/app_launcher');
  static const String _coospoRidePackage = 'com.onecoder.coosporide';
  static const double _mapCardHeight = 340.0;

  final NeonApiService _neonApi = NeonApiService();
  List<dynamic> _activities = [];
  Map<String, Map<String, dynamic>> _profilesById = {};
  final Map<String, _PreparedRouteData> _routeCache = {};
  bool _isLoading = true;
  bool _hasInitializedDependencies = false;
  String? _errorMessage;
  bool _isOpeningDetail = false;
  double? _feedTemperature;

  static bool _isValidCoord(double lat, double lng) {
    if (lat.isNaN || lng.isNaN || lat.isInfinite || lng.isInfinite) {
      return false;
    }
    if (lat.abs() > 90.0 || lng.abs() > 180.0) return false;
    if (lat == 0.0 && lng == 0.0) return false;
    return true;
  }

  static List<gmaps.LatLng> _decodePolyline(String encoded) {
    final List<gmaps.LatLng> points = <gmaps.LatLng>[];
    int index = 0;
    final int len = encoded.length;
    int lat = 0;
    int lng = 0;

    while (index < len) {
      int b;
      int shift = 0;
      int result = 0;
      do {
        b = encoded.codeUnitAt(index++) - 63;
        result |= (b & 0x1f) << shift;
        shift += 5;
      } while (b >= 0x20);
      final int dlat = ((result & 1) != 0 ? ~(result >> 1) : (result >> 1));
      lat += dlat;

      shift = 0;
      result = 0;
      do {
        b = encoded.codeUnitAt(index++) - 63;
        result |= (b & 0x1f) << shift;
        shift += 5;
      } while (b >= 0x20);
      final int dlng = ((result & 1) != 0 ? ~(result >> 1) : (result >> 1));
      lng += dlng;

      final double dLatVal = lat / 1E5;
      final double dLngVal = lng / 1E5;
      if (_isValidCoord(dLatVal, dLngVal)) {
        points.add(gmaps.LatLng(dLatVal, dLngVal));
      }
    }
    return points;
  }

  _PreparedRouteData _getOrPrepareRoute(
    String key,
    Map<String, dynamic> act,
  ) {
    final existing = _routeCache[key];
    if (existing != null) return existing;

    final String? encodedPolyline = act['route_polyline'] as String?;
    final List<gmaps.LatLng> pts =
        (encodedPolyline != null && encodedPolyline.isNotEmpty)
            ? _decodePolyline(encodedPolyline)
            : const <gmaps.LatLng>[];

    final prepared = _PreparedRouteData(points: pts);
    _routeCache[key] = prepared;
    return prepared;
  }

  static String _normalizeAthleteLabel(
    String raw,
    AppStrings strings, {
    String? idOrEmail,
  }) {
    final clean = raw.trim();
    final lowerClean = clean.toLowerCase();
    final lowerRef = (idOrEmail ?? '').trim().toLowerCase();

    final matched = NeonApiService.matchFamilyProfile(
      id: idOrEmail,
      email: clean.contains('@') ? clean : idOrEmail,
      displayName: clean,
    );
    if (matched != null) {
      return matched.displayName;
    }

    if (lowerClean == 'k2francisco' ||
        lowerClean.startsWith('k2francisco@') ||
        lowerClean.contains('francisco') ||
        lowerRef.contains('k2francisco') ||
        lowerRef.contains('francisco')) {
      return 'Francisco López';
    }

    if (clean.isEmpty) {
      return strings.defaultAthleteName;
    }

    if (clean.contains('@')) {
      final local = clean.split('@').first.trim();
      if (local.toLowerCase().contains('francisco')) {
        return 'Francisco López';
      }
      if (local.isNotEmpty) return local;
    }

    return clean;
  }

  static Future<Map<String, Map<String, dynamic>>> _loadProfilesMap(
    List<dynamic> activities,
    AppStrings strings,
  ) async {
    final map = <String, Map<String, dynamic>>{};
    for (final profile in NeonApiService.familyProfiles) {
      map[profile.id] = {
        'id': profile.id,
        'display_name': profile.displayName,
      };
    }
    for (final item in activities) {
      if (item is Map<String, dynamic>) {
        final uid = (item['profile_id'] ?? item['user_id'])?.toString().trim();
        final rawName = item['athlete_name']?.toString().trim() ?? '';
        if (uid != null && uid.isNotEmpty) {
          final normalized = _normalizeAthleteLabel(
            rawName.isNotEmpty ? rawName : uid,
            strings,
            idOrEmail: uid,
          );
          map[uid] = {
            'id': uid,
            'display_name': normalized,
            if (item['avatar_url'] != null) 'avatar_url': item['avatar_url'],
          };
        }
      }
    }
    return map;
  }

  Future<List<Map<String, dynamic>>> _loadPendingFeedItems() async {
    try {
      final syncService = SportLifeSyncService(
        workerBaseUrl: NeonApiService.baseUrl,
      );
      final pendingList = await syncService.getPendingActivities();
      final result = <Map<String, dynamic>>[];

      for (int i = 0; i < pendingList.length; i++) {
        final pendingItem = pendingList[i];
        final payload = pendingItem.payload;
        final rawActivity = payload['activity'] is Map
            ? Map<String, dynamic>.from(payload['activity'] as Map)
            : Map<String, dynamic>.from(payload);

        final clientId = pendingItem.clientId.trim().isNotEmpty
            ? pendingItem.clientId.trim()
            : (rawActivity['client_id'] ?? rawActivity['id'] ?? 'pending_$i')
                .toString();

        rawActivity['id'] = 'pending_$clientId';
        rawActivity['client_id'] = clientId;
        rawActivity['_is_pending_sync'] = true;
        if (payload['trackpoints'] is List) {
          rawActivity['_pending_trackpoints'] = payload['trackpoints'];
        }
        result.add(rawActivity);
      }

      return result.reversed.toList();
    } catch (e) {
      debugPrint('Error leyendo actividades pendientes para el feed: $e');
      return const <Map<String, dynamic>>[];
    }
  }

  List<dynamic> _mergePendingWithRemote(
    List<Map<String, dynamic>> pendingItems,
    List<dynamic> remoteItems,
  ) {
    final pendingClientIds = <String>{};
    for (final p in pendingItems) {
      final cid = (p['client_id'] ?? '').toString().trim();
      if (cid.isNotEmpty) {
        pendingClientIds.add(cid);
      }
    }

    final filteredRemote = remoteItems.where((item) {
      if (item is! Map<String, dynamic>) return true;
      final cid = (item['client_id'] ?? '').toString().trim();
      if (cid.isNotEmpty && pendingClientIds.contains(cid)) {
        return false;
      }
      return true;
    }).toList();

    return <dynamic>[...pendingItems, ...filteredRemote];
  }

  String _resolveDisplayName(
    Map<String, dynamic> act,
    AppStrings strings,
  ) {
    final String actName = act['athlete_name']?.toString().trim() ?? '';
    final String? uid =
        (act['profile_id'] ?? act['user_id'])?.toString().trim();
    final Map<String, dynamic>? profile =
        (uid != null && uid.isNotEmpty) ? _profilesById[uid] : null;

    final String profileName =
        profile?['display_name']?.toString().trim() ?? '';
    if (profileName.isNotEmpty) {
      return _normalizeAthleteLabel(
        profileName,
        strings,
        idOrEmail: uid,
      );
    }

    if (actName.isNotEmpty) {
      return _normalizeAthleteLabel(
        actName,
        strings,
        idOrEmail: uid,
      );
    }

    final activeName = NeonApiService.activeProfile?.displayName.trim() ?? '';
    if (activeName.isNotEmpty) {
      return _normalizeAthleteLabel(
        activeName,
        strings,
        idOrEmail: NeonApiService.activeProfile?.email ??
            NeonApiService.activeProfile?.id,
      );
    }

    return strings.defaultAthleteName;
  }

  String? _resolveAvatarUrl(Map<String, dynamic> act) {
    final String? uid =
        (act['profile_id'] ?? act['user_id'])?.toString().trim();
    final Map<String, dynamic>? profile =
        (uid != null && uid.isNotEmpty) ? _profilesById[uid] : null;

    final String profileAvatar =
        profile?['avatar_url']?.toString().trim() ?? '';
    if (profileAvatar.isNotEmpty) {
      return profileAvatar;
    }

    final String actAvatar = act['avatar_url']?.toString().trim() ?? '';
    if (actAvatar.isNotEmpty) {
      return actAvatar;
    }

    return null;
  }

  String _resolveLocationName(Map<String, dynamic> act, AppStrings strings) {
    final rawLoc = act['location'];
    if (rawLoc != null) {
      final cleaned = rawLoc.toString().trim();
      if (cleaned.isNotEmpty && cleaned.toLowerCase() != 'null') {
        return cleaned;
      }
    }
    return strings.defaultLocation;
  }

  String _resolveFormattedDate(Map<String, dynamic> act, AppStrings strings) {
    final candidates = [
      act['start_time'],
      act['startTime'],
      act['started_at'],
      act['created_at'],
    ];
    for (final val in candidates) {
      if (val != null && val.toString().trim().isNotEmpty) {
        final formatted = strings.formatActivityDate(val.toString().trim());
        if (formatted.trim().isNotEmpty) {
          return formatted;
        }
      }
    }
    return '';
  }

  Future<void> _fetchFeedTemperature() async {
    double lat = 37.5514;
    double lng = -5.8736;

    for (final item in _activities) {
      if (item is Map) {
        final String? poly = item['route_polyline']?.toString();
        if (poly != null && poly.isNotEmpty) {
          final pts = _decodePolyline(poly);
          if (pts.isNotEmpty) {
            lat = pts.first.latitude;
            lng = pts.first.longitude;
            break;
          }
        }
      }
    }

    try {
      final uri = Uri.parse(
        'https://api.open-meteo.com/v1/forecast?latitude=$lat&longitude=$lng&current_weather=true',
      );
      final client = HttpClient();
      client.connectionTimeout = const Duration(seconds: 5);
      final request = await client.getUrl(uri);
      final response = await request.close();
      if (response.statusCode == 200) {
        final jsonString = await response.transform(utf8.decoder).join();
        final data = jsonDecode(jsonString);
        final currentWeather = data['current_weather'];
        if (currentWeather is Map && currentWeather['temperature'] is num) {
          final double temp = (currentWeather['temperature'] as num).toDouble();
          if (temp.isFinite && mounted) {
            ActivitiesFeedScreen.lastKnownTemperature = temp;
            setState(() {
              _feedTemperature = temp;
            });
          }
        }
      }
      client.close();
    } catch (_) {}
  }

  Widget _buildFeedTemperatureBadge() {
    final String label = (_feedTemperature != null && _feedTemperature!.isFinite)
        ? '${_feedTemperature!.toStringAsFixed(1)} \u00B0C'
        : '--';

    return Container(
      margin: const EdgeInsets.symmetric(vertical: 11, horizontal: 2),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      decoration: BoxDecoration(
        color: const Color(0xFF0F1115),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.thermostat,
            color: Colors.deepOrangeAccent,
            size: 14,
          ),
          const SizedBox(width: 2),
          Text(
            label,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.bold,
              color: Colors.white,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBrandLogoBadge({double size = 32, double padding = 0}) {
    return Container(
      width: size,
      height: size,
      padding: EdgeInsets.all(padding),
      decoration: BoxDecoration(
        color: _launcherIconBgColor,
        shape: BoxShape.circle,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.35),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Image.asset(
        _brandLogoAsset,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => Icon(
          Icons.directions_bike,
          color: const Color(0xFFFC5200),
          size: size * 0.58,
        ),
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    final preloaded = ActivitiesFeedScreen.cachedActivities;
    if (preloaded != null && preloaded.isNotEmpty) {
      _activities = List<dynamic>.from(preloaded);
      _isLoading = false;
    } else {
      unawaited(_hydrateInitialFromDisk());
    }
    activitiesRefreshNotifier.addListener(_onExternalRefresh);
    _fetchFeedTemperature();
  }

  Future<void> _hydrateInitialFromDisk() async {
    final diskItems =
        await ActivitiesDiskCache.read(ActivitiesFeedScreen._defaultCacheScope);
    if (!mounted || diskItems == null || diskItems.isEmpty) return;
    if (_activities.isEmpty) {
      ActivitiesFeedScreen.cachedActivities = diskItems;
      setState(() {
        _activities = List<dynamic>.from(diskItems);
        _isLoading = false;
      });
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_hasInitializedDependencies) {
      _hasInitializedDependencies = true;
      final bool hasPreloaded = _activities.isNotEmpty;
      _cargarActividades(
        showSpinnerIfEmpty: !hasPreloaded,
        clearCacheFirst: false,
      );
    }
  }

  @override
  void dispose() {
    _routeCache.clear();
    activitiesRefreshNotifier.removeListener(_onExternalRefresh);
    super.dispose();
  }

  void _onExternalRefresh() {
    if (!mounted) return;
    _cargarActividades(showSpinnerIfEmpty: false, clearCacheFirst: true);
    _fetchFeedTemperature();
  }

  void _removeActivityInstantly(dynamic activityId) {
    if (activityId == null) return;
    final target = activityId.toString();
    ActivitiesFeedScreen.removeFromCache(target);
    if (!mounted) return;
    setState(() {
      _activities = _activities
          .where((item) =>
              item is Map<String, dynamic> && item['id']?.toString() != target)
          .toList();
    });
  }

  Future<void> _cargarActividades({
    bool showSpinnerIfEmpty = true,
    bool clearCacheFirst = false,
  }) async {
    if (clearCacheFirst) {
      ActivitiesFeedScreen.cachedActivities = null;
      _routeCache.clear();
    }

    if (_activities.isEmpty && !clearCacheFirst) {
      final diskItems = await ActivitiesDiskCache.read(
        ActivitiesFeedScreen._defaultCacheScope,
      );
      if (diskItems != null && diskItems.isNotEmpty && mounted) {
        setState(() {
          _activities = List<dynamic>.from(diskItems);
          _isLoading = false;
          _errorMessage = null;
        });
      }
    }

    final pendingItems = await _loadPendingFeedItems();
    if (pendingItems.isNotEmpty && mounted) {
      setState(() {
        _activities = _mergePendingWithRemote(pendingItems, _activities);
        _isLoading = false;
        _errorMessage = null;
      });
    }

    if (showSpinnerIfEmpty && _activities.isEmpty) {
      setState(() {
        _isLoading = true;
        _errorMessage = null;
      });
    }

    try {
      if (!mounted) return;
      final strings = AppStrings.of(context);
      final List<dynamic> remoteList = NeonApiService.isConfigured
          ? await _neonApi.fetchActivities()
          : (ActivitiesFeedScreen.cachedActivities != null
              ? List<dynamic>.from(ActivitiesFeedScreen.cachedActivities!)
              : <dynamic>[]);

      final latestPending = await _loadPendingFeedItems();
      final mergedList = _mergePendingWithRemote(latestPending, remoteList);
      final profilesMap = await _loadProfilesMap(mergedList, strings);
      ActivitiesFeedScreen.cachedActivities = mergedList;
      await ActivitiesDiskCache.write(ActivitiesFeedScreen._defaultCacheScope, mergedList);
      await ActivitiesDiskCache.write(
        ActivitiesFeedScreen._defaultCacheScope,
        mergedList,
      );

      if (!mounted) return;
      setState(() {
        _activities = mergedList;
        _profilesById = profilesMap;
        _isLoading = false;
        _errorMessage = null;
      });
      _fetchFeedTemperature();
    } catch (e) {
      if (!mounted) return;
      final strings = AppStrings.of(context);
      final latestPending = await _loadPendingFeedItems();
      final fallbackList = _mergePendingWithRemote(
        latestPending,
        _activities.where((item) {
          if (item is! Map<String, dynamic>) return false;
          return item['_is_pending_sync'] != true;
        }).toList(),
      );
      final profilesMap = await _loadProfilesMap(fallbackList, strings);

      setState(() {
        _activities = fallbackList;
        _profilesById = profilesMap;
        _isLoading = false;
        if (_activities.isEmpty) {
          _errorMessage = '${strings.loadingErrorPrefix}$e';
        } else {
          _errorMessage = null;
        }
      });
    }
  }

  Future<void> _abrirCoospoRide(AppStrings strings) async {
    try {
      final bool opened = await _appLauncherChannel.invokeMethod<bool>(
            'openApp',
            {'packageName': _coospoRidePackage},
          ) ??
          false;

      if (!mounted) return;
      if (!opened) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(strings.coospoRideNotOpened),
            backgroundColor: const Color(0xFF1A1D24),
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(strings.coospoRideError(e)),
          backgroundColor: Colors.red.shade900,
        ),
      );
    }
  }

  String _cleanTitle(String rawTitle) {
    if (rawTitle.contains('[') && rawTitle.contains(']')) {
      final startIndex = rawTitle.indexOf('[');
      return rawTitle.substring(0, startIndex).trim();
    }
    return rawTitle.trim();
  }

  static const String _staticMapsApiKey = 'AIzaSyBVAMlOUgY6LcBMXMrrlwTbVezfxK6HmW0';

  static const bool _workerStaticMapEnabled = false;

  String? _resolveStaticMapUrl(
    Map<String, dynamic> act,
    _PreparedRouteData prepared,
    int widthPx,
    int heightPx,
  ) {
    for (final field in [
      'route_image_url',
      'map_image_url',
      'thumbnail_url',
      'static_map_url',
    ]) {
      final raw = act[field]?.toString().trim();
      if (raw != null && raw.isNotEmpty && raw.toLowerCase() != 'null') {
        return raw;
      }
    }

    final int safeW = widthPx.clamp(200, 640);
    final int safeH = heightPx.clamp(150, 640);
    final String? encodedPolyline = act['route_polyline']?.toString().trim();

    if (_workerStaticMapEnabled &&
        NeonApiService.isConfigured &&
        encodedPolyline != null &&
        encodedPolyline.isNotEmpty) {
      final String cleanBase =
          NeonApiService.baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
      final String? actId = act['id']?.toString().trim();
      final uri = Uri.parse('$cleanBase/maps/static').replace(
        queryParameters: {
          if (actId != null && actId.isNotEmpty && !actId.startsWith('pending_'))
            'activity_id': actId,
          'polyline': encodedPolyline,
          'w': '$safeW',
          'h': '$safeH',
        },
      );
      return uri.toString();
    }

    if (_staticMapsApiKey.isNotEmpty &&
        encodedPolyline != null &&
        encodedPolyline.isNotEmpty) {
      final encPath = Uri.encodeComponent('enc:$encodedPolyline');

      final buf = StringBuffer(
        'https://maps.googleapis.com/maps/api/staticmap'
        '?size=${safeW}x$safeH'
        '&scale=2'
        '&maptype=roadmap'
        '&style=feature:poi|visibility:off'
        '&style=feature:transit|visibility:off'
        '&style=feature:road|element:labels.icon|visibility:off'
        '&path=color:0xFC5200FF|weight:4|$encPath',
      );

      if (prepared.points.isNotEmpty) {
        final start = prepared.points.first;
        final end = prepared.points.last;
        buf.write(
          '&markers=color:0x16A34A|size:tiny|${start.latitude},${start.longitude}',
        );
        if (prepared.points.length >= 2) {
          buf.write(
            '&markers=color:0xDC2626|size:tiny|${end.latitude},${end.longitude}',
          );
        }
      }

      buf.write('&key=$_staticMapsApiKey');
      return buf.toString();
    }

    if (_staticMapsApiKey.isNotEmpty && prepared.points.isNotEmpty) {
      final pt = prepared.points.first;
      return 'https://maps.googleapis.com/maps/api/staticmap'
          '?size=${safeW}x$safeH'
          '&scale=2'
          '&maptype=roadmap'
          '&center=${pt.latitude},${pt.longitude}'
          '&zoom=15'
          '&style=feature:poi|visibility:off'
          '&style=feature:transit|visibility:off'
          '&style=feature:road|element:labels.icon|visibility:off'
          '&markers=color:0xFC5200FF|size:mid|${pt.latitude},${pt.longitude}'
          '&key=$_staticMapsApiKey';
    }

    return null;
  }

  Widget _buildRealMapCardPreview(
    String itemKey,
    Map<String, dynamic> act,
    _PreparedRouteData prepared,
    double height,
    double widthDp,
    VoidCallback onOpenDetail,
  ) {
    final double dpr = MediaQuery.devicePixelRatioOf(context);
    final int cacheW = (widthDp * dpr).round().clamp(240, 1400);
    final String? imageUrl =
        _resolveStaticMapUrl(act, prepared, widthDp.round(), height.round());

    return RepaintBoundary(
      key: ValueKey('static_map_$itemKey'),
      child: GestureDetector(
        onTap: onOpenDetail,
        child: SizedBox(
          height: height,
          width: double.infinity,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (imageUrl != null)
                Image.network(
                  imageUrl,
                  fit: BoxFit.cover,
                  cacheWidth: cacheW,
                  gaplessPlayback: true,
                  errorBuilder: (_, __, ___) => _buildFallbackRouteCard(prepared),
                  loadingBuilder: (context, child, progress) {
                    if (progress == null) return child;
                    return _buildFallbackRouteCard(prepared, loading: true);
                  },
                )
              else
                _buildFallbackRouteCard(prepared),
              Positioned(
                right: 10,
                bottom: 10,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.70),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.map_outlined, size: 14, color: Colors.white),
                        const SizedBox(width: 5),
                        Text(
                          AppStrings.of(context).isGerman ? 'Karte anzeigen' : 'Ver mapa',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFallbackRouteCard(
    _PreparedRouteData prepared, {
    bool loading = false,
  }) {
    return Container(
      color: const Color(0xFF14171D),
      alignment: Alignment.center,
      child: loading
          ? const SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(
                strokeWidth: 2.2,
                color: Color(0xFFFC5200),
              ),
            )
          : Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.route, color: Color(0xFFFC5200), size: 32),
                const SizedBox(height: 6),
                Text(
                  prepared.points.length >= 2
                      ? (AppStrings.of(context).isGerman ? 'Tippen, um die interaktive Karte zu öffnen' : 'Toca para abrir el mapa interactivo')
                      : (AppStrings.of(context).isGerman ? 'Kein GPS-Track' : 'Sin trazado GPS'),
                  style: const TextStyle(color: Colors.white70, fontSize: 12),
                ),
              ],
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    final double screenWidthDp = MediaQuery.sizeOf(context).width;
    final double cardMapWidthDp = math.max(screenWidthDp - 34.0, 200.0);

    Widget bodyContent;

    if (_isLoading && _activities.isEmpty) {
      bodyContent = const ColoredBox(
        color: Color(0xFF0F1115),
        child: Center(
          child: CircularProgressIndicator(color: Color(0xFFFC5200)),
        ),
      );
    } else if (_errorMessage != null && _activities.isEmpty) {
      bodyContent = ColoredBox(
        color: const Color(0xFF0F1115),
        child: Center(
          child: Text(_errorMessage!),
        ),
      );
    } else if (_activities.isEmpty) {
      bodyContent = ColoredBox(
        color: const Color(0xFF0F1115),
        child: Center(
          child: Text(strings.noActivities),
        ),
      );
    } else {
      bodyContent = ColoredBox(
        color: const Color(0xFF0F1115),
        child: RefreshIndicator(
          color: const Color(0xFFFC5200),
          onRefresh: () =>
              _cargarActividades(showSpinnerIfEmpty: false, clearCacheFirst: true),
          child: ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: _activities.length + 1,
            itemBuilder: (context, index) {
              if (index == 0) {
                return Container(
                  key: const ValueKey('hero_banner'),
                  margin: const EdgeInsets.only(bottom: 16),
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFFFC5200), Color(0xFFFF8C00)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              strings.heroGreeting,
                              style: const TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.bold,
                                color: Colors.white,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              strings.heroSubtitle,
                              style: const TextStyle(
                                fontSize: 13,
                                color: Colors.white70,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      _buildBrandLogoBadge(size: 52, padding: 0),
                    ],
                  ),
                );
              }

              final act = _activities[index - 1] as Map<String, dynamic>;
              final bool isPendingSync = act['_is_pending_sync'] == true;
              final activityId = act['id'];
              final String itemKey = '${activityId ?? (index - 1)}';
              final title = _cleanTitle(
                act['title'] ?? strings.defaultActivityTitle,
              );

              final double distKm = act['distance_km'] != null
                  ? (act['distance_km'] as num).toDouble()
                  : ((act['distance_m'] ?? 0) as num).toDouble() / 1000.0;
              final distance = distKm.toStringAsFixed(2);

              final double rawAscent =
                  ((act['ascent_m'] ?? act['elevation_gain_m'] ?? 0) as num)
                      .toDouble();
              final ascent = rawAscent.toStringAsFixed(0);

              final speed = act['avg_speed_kmh']?.toString() ?? '0';

              final String athleteName = _resolveDisplayName(act, strings);
              final String? avatarUrl = _resolveAvatarUrl(act);
              final String locationName = _resolveLocationName(act, strings);
              final String formattedDate = _resolveFormattedDate(act, strings);

              final _PreparedRouteData prepared = _getOrPrepareRoute(itemKey, act);

              Future<void> openDetail() async {
                if (_isOpeningDetail) return;
                _isOpeningDetail = true;
                try {
                  final Map<String, dynamic> detailActivity =
                      Map<String, dynamic>.from(act)
                        ..['athlete_name'] = athleteName
                        ..['location'] = locationName;

                  final dynamic result = await Navigator.push<dynamic>(
                    context,
                    MaterialPageRoute(
                      builder: (context) => ActivityDetailScreen(
                        activity: detailActivity,
                        routePoints: prepared.points,
                      ),
                    ),
                  );

                  if (!mounted) return;
                  if (result is Map && result['deletedId'] != null) {
                    _removeActivityInstantly(result['deletedId']);
                    _cargarActividades(
                        showSpinnerIfEmpty: false, clearCacheFirst: true);
                  } else if (result == true) {
                    _cargarActividades(
                        showSpinnerIfEmpty: false, clearCacheFirst: true);
                  }
                } finally {
                  _isOpeningDetail = false;
                }
              }

              return RepaintBoundary(
                key: ValueKey('activity_$itemKey'),
                child: Container(
                  margin: const EdgeInsets.only(bottom: 16),
                  decoration: BoxDecoration(
                    color: const Color(0xFF1A1D24),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: isPendingSync
                          ? Colors.amber.withValues(alpha: 0.45)
                          : Colors.white.withValues(alpha: 0.05),
                    ),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      onTap: openDetail,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.all(14),
                            child: Row(
                              children: [
                                CircleAvatar(
                                  radius: 22,
                                  backgroundColor: _launcherIconBgColor,
                                  backgroundImage: avatarUrl != null &&
                                          avatarUrl.isNotEmpty
                                      ? ResizeImage(
                                          NetworkImage(avatarUrl),
                                          width: 132,
                                        )
                                      : const AssetImage(_brandLogoAsset)
                                          as ImageProvider,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        athleteName,
                                        style: const TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.bold,
                                          color: Colors.white,
                                        ),
                                      ),
                                      if (formattedDate.isNotEmpty) ...[
                                        const SizedBox(height: 2),
                                        Text(
                                          formattedDate,
                                          style: const TextStyle(
                                            fontSize: 11,
                                            color: Colors.grey,
                                          ),
                                        ),
                                      ],
                                      const SizedBox(height: 2),
                                      Row(
                                        children: [
                                          const Icon(Icons.location_on,
                                              size: 12,
                                              color: Color(0xFFFC5200)),
                                          const SizedBox(width: 3),
                                          Expanded(
                                            child: Text(
                                              locationName,
                                              style: const TextStyle(
                                                fontSize: 11,
                                                color: Colors.grey,
                                                fontWeight: FontWeight.w500,
                                              ),
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                                if (isPendingSync) ...[
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 4,
                                    ),
                                    decoration: BoxDecoration(
                                      color:
                                          Colors.amber.withValues(alpha: 0.16),
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(
                                        color:
                                            Colors.amber.withValues(alpha: 0.5),
                                      ),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          Icons.cloud_off,
                                          size: 13,
                                          color: Colors.amber[300],
                                        ),
                                        const SizedBox(width: 4),
                                        Text(
                                          strings.isGerman
                                              ? 'Ausstehend'
                                              : 'Pendiente',
                                          style: TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.bold,
                                            color: Colors.amber[200],
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                ],
                                const Icon(Icons.arrow_forward_ios,
                                    size: 14, color: Colors.grey),
                              ],
                            ),
                          ),
                          _buildRealMapCardPreview(
                            itemKey,
                            act,
                            prepared,
                            _mapCardHeight,
                            cardMapWidthDp,
                            openDetail,
                          ),
                          Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  title,
                                  style: const TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.bold,
                                    color: Colors.white,
                                  ),
                                ),
                                const SizedBox(height: 16),
                                Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    _buildMetricWithIcon(Icons.straighten,
                                        strings.distance, distance, 'km'),
                                    _buildMetricWithIcon(Icons.terrain,
                                        strings.ascent, ascent, 'm'),
                                    _buildMetricWithIcon(Icons.speed,
                                        strings.avgSpeed, speed, 'km/h'),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: const Color(0xFF0F1115),
      appBar: AppBar(
        titleSpacing: 12,
        title: Row(
          children: [
            _buildBrandLogoBadge(size: 30, padding: 0),
            const SizedBox(width: 8),
            const Flexible(
              child: Text(
                'Sport & Life',
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  letterSpacing: 0.5,
                ),
              ),
            ),
          ],
        ),
        backgroundColor: const Color(0xFF1A1D24),
        elevation: 0,
        actions: [
          _buildFeedTemperatureBadge(),
          IconButton(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
            icon: const Icon(
              Icons.directions_bike,
              color: Color(0xFFFC5200),
              size: 24,
            ),
            tooltip: strings.openCoospoRide,
            onPressed: () => _abrirCoospoRide(strings),
          ),
          IconButton(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
            icon: const Icon(Icons.file_upload_outlined,
                color: Color(0xFFFC5200), size: 24),
            tooltip: strings.importGpxFit,
            onPressed: () async {
              final bool imported = await GpxFitImporter.importFile(context);
              if (imported) {
                _cargarActividades(
                    showSpinnerIfEmpty: true, clearCacheFirst: true);
              }
            },
          ),
        ],
      ),
      body: bodyContent,
    );
  }

  Widget _buildMetricWithIcon(
      IconData icon, String label, String value, String unit) {
    return Row(
      children: [
        Icon(icon, size: 18, color: const Color(0xFFFC5200)),
        const SizedBox(width: 8),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: const TextStyle(
                fontSize: 10,
                color: Colors.grey,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(height: 2),
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(
                  value,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(width: 2),
                Text(
                  unit,
                  style: const TextStyle(fontSize: 10, color: Colors.grey),
                ),
              ],
            ),
          ],
        ),
      ],
    );
  }
}






