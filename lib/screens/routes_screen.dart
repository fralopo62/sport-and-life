import 'dart:math' as math;
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart' as gmaps;
import '../main.dart';
import '../services/neon_api_service.dart';
import '../widgets/open_route_follow_button.dart';
import 'activity_detail_screen.dart';

class RoutesScreen extends StatefulWidget {
  const RoutesScreen({super.key});

  @override
  State<RoutesScreen> createState() => _RoutesScreenState();
}

class _RoutesScreenState extends State<RoutesScreen> {
  final NeonApiService _neonApi = NeonApiService();

  String _selectedSport = 'Todos';
  final Set<String> _expandedRouteKeys = <String>{};
  Future<List<dynamic>> _routesFuture = Future.value(<dynamic>[]);
  String? _lastObservedProfileId;
  bool _hasObservedSession = false;
  String? _lastFetchedLanguageCode;
  bool _hasInitializedDependencies = false;

  final List<String> _sportFilters = [
    'Todos',
    'Ciclismo',
    'Running',
    'Caminata',
    'Senderismo',
    'Windsurf',
    'Natación',
    'Remo',
    'Elíptica',
    'Gimnasio',
    'Esquí',
  ];

  @override
  void initState() {
    super.initState();
    _hasObservedSession = hasActiveSessionNotifier.value;
    _lastObservedProfileId = NeonApiService.currentProfileId;
    hasActiveSessionNotifier.addListener(_onSessionOrProfileChanged);
    activitiesRefreshNotifier.addListener(_onActivitiesRefresh);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final currentLang = AppStrings.of(context).languageCode;
    if (!_hasInitializedDependencies) {
      _hasInitializedDependencies = true;
      _lastFetchedLanguageCode = currentLang;
      _fetchRoutes(languageCode: currentLang);
    } else if (_lastFetchedLanguageCode != currentLang) {
      _lastFetchedLanguageCode = currentLang;
      _fetchRoutes(languageCode: currentLang);
    }
  }

  @override
  void dispose() {
    hasActiveSessionNotifier.removeListener(_onSessionOrProfileChanged);
    activitiesRefreshNotifier.removeListener(_onActivitiesRefresh);
    super.dispose();
  }

  void _onSessionOrProfileChanged() {
    if (!mounted) return;
    final currentSession = hasActiveSessionNotifier.value;
    final currentId = NeonApiService.currentProfileId;
    if (currentSession != _hasObservedSession ||
        currentId != _lastObservedProfileId) {
      _hasObservedSession = currentSession;
      _lastObservedProfileId = currentId;
      _expandedRouteKeys.clear();
      _fetchRoutes();
    }
  }

  void _onActivitiesRefresh() {
    if (!mounted) return;
    _fetchRoutes();
  }

  void _fetchRoutes({String? languageCode}) {
    final activeId = NeonApiService.currentProfileId;
    if (!NeonApiService.isConfigured ||
        activeId == null ||
        activeId.trim().isEmpty) {
      setState(() {
        _routesFuture = Future.value(<dynamic>[]);
      });
      return;
    }

    final resolvedLang = languageCode ??
        (_hasInitializedDependencies
            ? AppStrings.of(context).languageCode
            : (appLocaleNotifier.value?.languageCode ?? 'es'));

    setState(() {
      _routesFuture = _loadPersonalRoutes(
        activeId.trim(),
        languageCode: resolvedLang,
      );
    });
  }

  Future<List<dynamic>> _loadPersonalRoutes(
    String profileId, {
    required String languageCode,
  }) async {
    final rawList = await _neonApi.fetchActivities(
      profileId: profileId,
      languageCode: languageCode,
    );

    return rawList.where((item) {
      if (item is! Map) return false;
      final map = Map<String, dynamic>.from(item);
      return _belongsToProfile(map, profileId);
    }).toList();
  }

  bool _belongsToProfile(Map<String, dynamic> route, String profileId) {
    final target = profileId.trim().toLowerCase();
    if (target.isEmpty) return false;

    final matchedTarget = NeonApiService.matchFamilyProfile(id: profileId);

    final rawOwnerId = (route['profile_id'] ??
            route['user_id'] ??
            route['userId'] ??
            route['athlete_id'] ??
            route['athleteId'] ??
            route['owner_id'])
        ?.toString()
        .trim();

    if (rawOwnerId != null && rawOwnerId.isNotEmpty) {
      if (rawOwnerId.toLowerCase() == target) return true;
      final matchedOwner = NeonApiService.matchFamilyProfile(
        id: rawOwnerId,
        email: rawOwnerId.contains('@') ? rawOwnerId : null,
        displayName: route['athlete_name']?.toString(),
      );
      if (matchedTarget != null &&
          matchedOwner != null &&
          matchedTarget.id == matchedOwner.id) {
        return true;
      }
      return false;
    }

    final rawAthlete = route['athlete_name']?.toString().trim() ?? '';
    if (rawAthlete.isNotEmpty && matchedTarget != null) {
      final matchedAthlete = NeonApiService.matchFamilyProfile(
        email: rawAthlete.contains('@') ? rawAthlete : null,
        displayName: rawAthlete,
      );
      if (matchedAthlete != null) {
        return matchedAthlete.id == matchedTarget.id;
      }
    }

    return false;
  }

  String _normalizeText(String input) {
    return input
        .trim()
        .toLowerCase()
        .replaceAll('á', 'a')
        .replaceAll('é', 'e')
        .replaceAll('í', 'i')
        .replaceAll('ó', 'o')
        .replaceAll('ú', 'u');
  }

  bool _matchesSportFilter(String rawSport, String selectedFilter) {
    if (selectedFilter == 'Todos') return true;

    final String sport = _normalizeText(rawSport);
    final String filter = _normalizeText(selectedFilter);

    if (filter == 'caminata' || filter == 'caminar') {
      return sport.contains('camin') ||
          sport.contains('andar') ||
          sport.contains('walk');
    }
    if (filter == 'senderismo') {
      return sport.contains('sender') ||
          sport.contains('trek') ||
          sport.contains('hik');
    }
    if (filter == 'ciclismo') {
      return sport.contains('cicl') ||
          sport.contains('bici') ||
          sport.contains('mtb') ||
          sport.contains('bike') ||
          sport.contains('cycling');
    }
    if (filter == 'running') {
      return sport.contains('run') ||
          sport.contains('corr') ||
          sport.contains('trail');
    }
    if (filter == 'natacion') {
      return sport.contains('natac') || sport.contains('swim');
    }

    return sport.contains(filter);
  }

  String _filterDisplayLabel(String filterKey, AppStrings strings) {
    if (filterKey == 'Todos') return strings.filterAll;
    return strings.sportLabel(filterKey);
  }

  List<gmaps.LatLng> _decodePolyline(String encoded) {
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

      points.add(gmaps.LatLng(lat / 1E5, lng / 1E5));
    }
    return points;
  }

  String _routeKeyOf(Map<String, dynamic> route, int fallbackIndex) {
    final dynamic id = route['id'] ?? route['activity_id'] ?? route['uuid'];
    if (id != null && id.toString().trim().isNotEmpty) {
      return id.toString().trim();
    }
    final String title = (route['title'] ?? '').toString();
    final String sport = (route['sport'] ?? '').toString();
    final String dist = (route['distance_km'] ?? '').toString();
    return '$title|$sport|$dist|$fallbackIndex';
  }

  void _toggleExpanded(String key) {
    setState(() {
      if (_expandedRouteKeys.contains(key)) {
        _expandedRouteKeys.remove(key);
      } else {
        _expandedRouteKeys.add(key);
      }
    });
  }

  Future<void> _openActivityDetail(
    Map<String, dynamic> route,
    List<gmaps.LatLng> routePoints,
  ) async {
    final bool? refreshNeeded = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (context) => ActivityDetailScreen(
          activity: route,
          routePoints: routePoints,
        ),
      ),
    );
    if (refreshNeeded == true) {
      activitiesRefreshNotifier.value++;
      _fetchRoutes();
    }
  }

  String _cleanTitle(String rawTitle, String fallbackTitle, {bool isGerman = false}) {
    final cleaned = rawTitle.contains('[') && rawTitle.contains(']')
        ? rawTitle.substring(0, rawTitle.indexOf('[')).trim()
        : rawTitle.trim();
    if (cleaned.isEmpty) return fallbackTitle;
    if (!isGerman) return cleaned;

    final lower = cleaned.toLowerCase();
    if (lower.startsWith('caminata por la mañana') || lower.startsWith('caminar por la mañana')) {
      return cleaned.replaceFirst(RegExp(r'^(caminata|caminar)\s+por\s+la\s+mañana', caseSensitive: false), 'Spaziergang am Morgen');
    }
    if (lower.startsWith('caminata al mediodía') || lower.startsWith('caminar al mediodía')) {
      return cleaned.replaceFirst(RegExp(r'^(caminata|caminar)\s+al\s+mediodía', caseSensitive: false), 'Spaziergang zur Mittagszeit');
    }
    if (lower.startsWith('caminata por la tarde') || lower.startsWith('caminar por la tarde')) {
      return cleaned.replaceFirst(RegExp(r'^(caminata|caminar)\s+por\s+la\s+tarde', caseSensitive: false), 'Spaziergang am Nachmittag');
    }
    if (lower.startsWith('caminata por la noche') || lower.startsWith('caminar por la noche')) {
      return cleaned.replaceFirst(RegExp(r'^(caminata|caminar)\s+por\s+la\s+noche', caseSensitive: false), 'Spaziergang am Abend');
    }
    if (lower.startsWith('caminata') || lower.startsWith('caminar')) {
      return cleaned.replaceFirst(RegExp(r'^(caminata|caminar)', caseSensitive: false), 'Spaziergang');
    }
    if (lower.startsWith('ruta de ')) {
      return cleaned.replaceFirst(RegExp(r'^ruta\s+de\s+', caseSensitive: false), 'Strecke: ');
    }
    return cleaned;
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    final activeProfile = NeonApiService.activeProfile;
    final activeId = NeonApiService.currentProfileId;

    return Scaffold(
      backgroundColor: const Color(0xFF0F1115),
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              strings.routesAndMapsTitle,
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            if (activeProfile != null &&
                activeProfile.displayName.trim().isNotEmpty)
              Text(
                activeProfile.displayName.trim(),
                style: const TextStyle(
                  fontSize: 12,
                  color: Colors.white70,
                  fontWeight: FontWeight.normal,
                ),
              ),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Center(
              child: OpenRouteFollowButton(label: AppStrings.of(context).isGerman ? 'Track folgen' : 'Seguir track'),
            ),
          ),
        ],
        backgroundColor: const Color(0xFF1A1D24),
        elevation: 0,
      ),
      body: Column(
        children: [
          Container(
            height: 60,
            padding: const EdgeInsets.symmetric(vertical: 10),
            color: const Color(0xFF1A1D24),
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: _sportFilters.length,
              itemBuilder: (context, index) {
                final sportKey = _sportFilters[index];
                final isSelected = sportKey == _selectedSport;

                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: FilterChip(
                    label: Text(_filterDisplayLabel(sportKey, strings)),
                    selected: isSelected,
                    selectedColor: const Color(0xFFFC5200),
                    backgroundColor: const Color(0xFF252A34),
                    labelStyle: TextStyle(
                      color: isSelected ? Colors.white : Colors.grey,
                      fontWeight:
                          isSelected ? FontWeight.bold : FontWeight.normal,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(20),
                      side: BorderSide(
                        color: isSelected
                            ? const Color(0xFFFC5200)
                            : Colors.white10,
                      ),
                    ),
                    onSelected: (selected) {
                      setState(() {
                        _selectedSport = sportKey;
                      });
                    },
                  ),
                );
              },
            ),
          ),
          Expanded(
            child: (activeId == null || activeId.trim().isEmpty)
                ? Center(
                    child: Text(
                      strings.noRoutesForSport(
                        _filterDisplayLabel(_selectedSport, strings),
                      ),
                      style: const TextStyle(color: Colors.grey),
                    ),
                  )
                : FutureBuilder<List<dynamic>>(
                    future: _routesFuture,
                    builder: (context, snapshot) {
                      if (snapshot.connectionState == ConnectionState.waiting) {
                        return const Center(
                          child: CircularProgressIndicator(
                            color: Color(0xFFFC5200),
                          ),
                        );
                      }
                      if (snapshot.hasError) {
                        return Center(
                          child: Text(
                            strings.routesLoadError(snapshot.error!),
                            style: const TextStyle(color: Colors.red),
                          ),
                        );
                      }

                      final personalRoutes = (snapshot.data ?? [])
                          .whereType()
                          .toList();

                      final filteredRoutes = personalRoutes.where((route) {
                        final String sport =
                            (route['sport'] ?? 'Ciclismo').toString();
                        return _matchesSportFilter(sport, _selectedSport);
                      }).toList();

                      if (filteredRoutes.isEmpty) {
                        return Center(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Icon(
                                Icons.map_outlined,
                                size: 60,
                                color: Colors.grey,
                              ),
                              const SizedBox(height: 12),
                              Text(
                                strings.noRoutesForSport(
                                  _filterDisplayLabel(_selectedSport, strings),
                                ),
                                style: const TextStyle(color: Colors.grey),
                              ),
                            ],
                          ),
                        );
                      }

                      final Map<String, List<Map<String, dynamic>>>
                          groupedBySport =
                              <String, List<Map<String, dynamic>>>{};
                      for (final route in filteredRoutes) {
                        final String rawSport =
                            (route['sport'] ?? 'Ciclismo').toString().trim();
                        final String groupKey =
                            rawSport.isEmpty ? 'Ciclismo' : rawSport;
                        groupedBySport
                            .putIfAbsent(groupKey, () => [])
                            .add(route);
                      }

                      final List<String> sportSections =
                          groupedBySport.keys.toList();
                      int globalRouteCounter = 0;

                      return RefreshIndicator(
                        color: const Color(0xFFFC5200),
                        onRefresh: () async {
                          _fetchRoutes();
                          await _routesFuture;
                        },
                        child: ListView.builder(
                          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                          itemCount: sportSections.length,
                          itemBuilder: (context, sectionIndex) {
                            final String sectionSport =
                                sportSections[sectionIndex];
                            final  sectionRoutes =
                                groupedBySport[sectionSport]!;

                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Padding(
                                  padding: EdgeInsets.only(
                                    top: sectionIndex == 0 ? 2 : 10,
                                    bottom: 10,
                                  ),
                                  child: Row(
                                    children: [
                                      Container(
                                        width: 4,
                                        height: 18,
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFFC5200),
                                          borderRadius:
                                              BorderRadius.circular(2),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Text(
                                        strings.sportLabel(sectionSport),
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontWeight: FontWeight.bold,
                                          fontSize: 15,
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFF252A34),
                                          borderRadius:
                                              BorderRadius.circular(10),
                                        ),
                                        child: Text(
                                          '${sectionRoutes.length}',
                                          style: const TextStyle(
                                            color: Colors.white70,
                                            fontSize: 11,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                ...sectionRoutes.map((route) {
                                  final int currentIndex = globalRouteCounter++;
                                  final String routeKey =
                                      _routeKeyOf(route, currentIndex);
                                  final bool isExpanded =
                                      _expandedRouteKeys.contains(routeKey);

                                  final String title = _cleanTitle(
                                    (route['title'] ?? '').toString(),
                                    strings.noTitleRoute,
                                    isGerman: strings.isGerman,
                                  );
                                  final double distance =
                                      (route['distance_km'] ?? 0).toDouble();
                                  final double ascent =
                                      (route['ascent_m'] ?? 0).toDouble();
                                  final String sportKey =
                                      (route['sport'] ?? 'Ciclismo').toString();

                                  final String? encodedPolyline =
                                      route['route_polyline'];
                                  List<gmaps.LatLng> routePoints = <gmaps.LatLng>[];
                                  if (encodedPolyline != null &&
                                      encodedPolyline.isNotEmpty) {
                                    routePoints =
                                        _decodePolyline(encodedPolyline);
                                  }

                                  return Container(
                                    key: ValueKey(routeKey),
                                    margin: const EdgeInsets.only(bottom: 14),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF1A1D24),
                                      borderRadius: BorderRadius.circular(16),
                                      border: Border.all(
                                        color: isExpanded
                                            ? const Color(0xFFFC5200)
                                                .withOpacity(0.55)
                                            : Colors.white.withOpacity(0.08),
                                      ),
                                    ),
                                    clipBehavior: Clip.antiAlias,
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Padding(
                                          padding: const EdgeInsets.fromLTRB(
                                              12, 12, 12, 10),
                                          child: Row(
                                            children: [
                                              Expanded(
                                                child: InkWell(
                                                  borderRadius:
                                                      BorderRadius.circular(8),
                                                  onTap: () =>
                                                      _toggleExpanded(routeKey),
                                                  child: Padding(
                                                    padding: const EdgeInsets
                                                        .symmetric(
                                                      vertical: 2,
                                                    ),
                                                    child: Row(
                                                      children: [
                                                        const Icon(
                                                          Icons.route,
                                                          color:
                                                              Color(0xFFFC5200),
                                                          size: 20,
                                                        ),
                                                        const SizedBox(width: 8),
                                                        Expanded(
                                                          child: Text(
                                                            title,
                                                            maxLines: 1,
                                                            overflow:
                                                                TextOverflow
                                                                    .ellipsis,
                                                            style:
                                                                const TextStyle(
                                                              color:
                                                                  Colors.white,
                                                              fontWeight:
                                                                  FontWeight
                                                                      .bold,
                                                              fontSize: 16,
                                                            ),
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                                  ),
                                                ),
                                              ),
                                              const SizedBox(width: 8),
                                              Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                  horizontal: 10,
                                                  vertical: 4,
                                                ),
                                                decoration: BoxDecoration(
                                                  color: const Color(0xFFFC5200)
                                                      .withOpacity(0.2),
                                                  borderRadius:
                                                      BorderRadius.circular(12),
                                                ),
                                                child: Text(
                                                  strings.sportLabel(sportKey),
                                                  style: const TextStyle(
                                                    color: Color(0xFFFC5200),
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.bold,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        isExpanded
                                            ? _ExpandedRouteMapCard(
                                                routePoints: routePoints,
                                                onCollapse: () =>
                                                    _toggleExpanded(routeKey),
                                              )
                                            : _RouteThumbnailCard(
                                                routePoints: routePoints,
                                                onTap: () =>
                                                    _toggleExpanded(routeKey),
                                              ),
                                        Padding(
                                          padding: const EdgeInsets.fromLTRB(
                                              12, 10, 12, 12),
                                          child: Row(
                                            children: [
                                              Expanded(
                                                child: Text(
                                                  strings.routeDistanceLabel(
                                                    distance.toStringAsFixed(1),
                                                  ),
                                                  style: const TextStyle(
                                                    color: Colors.grey,
                                                    fontSize: 13,
                                                  ),
                                                ),
                                              ),
                                              Expanded(
                                                child: Text(
                                                  strings.routeAscentLabel(
                                                    ascent.toStringAsFixed(0),
                                                  ),
                                                  textAlign: TextAlign.center,
                                                  style: const TextStyle(
                                                    color: Colors.grey,
                                                    fontSize: 13,
                                                  ),
                                                ),
                                              ),
                                              TextButton.icon(
                                                onPressed: () =>
                                                    _openActivityDetail(
                                                  route,
                                                  routePoints,
                                                ),
                                                style: TextButton.styleFrom(
                                                  foregroundColor:
                                                      const Color(0xFFFC5200),
                                                  backgroundColor:
                                                      const Color(0xFFFC5200)
                                                          .withOpacity(0.12),
                                                  padding:
                                                      const EdgeInsets.symmetric(
                                                    horizontal: 10,
                                                    vertical: 6,
                                                  ),
                                                  shape: RoundedRectangleBorder(
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                            10),
                                                  ),
                                                ),
                                                icon: const Icon(
                                                  Icons.arrow_forward_ios,
                                                  size: 12,
                                                ),
                                                label: Text(
                                                  (AppStrings.of(context).isGerman ? 'Details' : 'Detalle'),
                                                  style: TextStyle(
                                                    fontSize: 12,
                                                    fontWeight: FontWeight.bold,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                  );
                                }),
                              ],
                            );
                          },
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _RouteThumbnailCard extends StatelessWidget {
  final List<gmaps.LatLng> routePoints;
  final VoidCallback onTap;

  const _RouteThumbnailCard({
    required this.routePoints,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);

    return Container(
      height: 170,
      width: double.infinity,
      margin: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: const Color(0xFF12151B),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withOpacity(0.08)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          child: Stack(
            children: [
              Positioned.fill(
                child: CustomPaint(
                  painter: _RouteThumbnailPainter(
                    points: routePoints,
                    emptyLabel: strings.noGpsTrack,
                  ),
                ),
              ),
              Positioned(
                right: 10,
                bottom: 10,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: Colors.black.withOpacity(0.65),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: Colors.white12),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.open_in_full,
                        size: 13,
                        color: Color(0xFFFC5200),
                      ),
                      SizedBox(width: 5),
                      Text(
                        (AppStrings.of(context).isGerman ? 'Karte anzeigen' : 'Ver mapa'),
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ExpandedRouteMapCard extends StatefulWidget {
  final List<gmaps.LatLng> routePoints;
  final VoidCallback onCollapse;

  const _ExpandedRouteMapCard({
    required this.routePoints,
    required this.onCollapse,
  });

  @override
  State<_ExpandedRouteMapCard> createState() => _ExpandedRouteMapCardState();
}

class _ExpandedRouteMapCardState extends State<_ExpandedRouteMapCard> {
  gmaps.GoogleMapController? _mapController;

  gmaps.LatLngBounds _computeBounds(List<gmaps.LatLng> pts) {
    double minLat = pts.first.latitude;
    double maxLat = pts.first.latitude;
    double minLng = pts.first.longitude;
    double maxLng = pts.first.longitude;

    for (final p in pts) {
      if (p.latitude < minLat) minLat = p.latitude;
      if (p.latitude > maxLat) maxLat = p.latitude;
      if (p.longitude < minLng) minLng = p.longitude;
      if (p.longitude > maxLng) maxLng = p.longitude;
    }

    if ((maxLat - minLat).abs() < 0.0005) {
      minLat -= 0.0005;
      maxLat += 0.0005;
    }
    if ((maxLng - minLng).abs() < 0.0005) {
      minLng -= 0.0005;
      maxLng += 0.0005;
    }

    return gmaps.LatLngBounds(
      southwest: gmaps.LatLng(minLat, minLng),
      northeast: gmaps.LatLng(maxLat, maxLng),
    );
  }

  void _fitRouteCamera() {
    if (_mapController == null || widget.routePoints.isEmpty) return;
    if (widget.routePoints.length == 1) {
      _mapController!.animateCamera(
        gmaps.CameraUpdate.newLatLngZoom(widget.routePoints.first, 16.0),
      );
      return;
    }
    final bounds = _computeBounds(widget.routePoints);
    try {
      _mapController!.animateCamera(
        gmaps.CameraUpdate.newLatLngBounds(bounds, 36.0),
      );
    } catch (_) {
      Future.delayed(const Duration(milliseconds: 200), () {
        if (!mounted || _mapController == null) return;
        try {
          _mapController!.animateCamera(
            gmaps.CameraUpdate.newLatLngBounds(bounds, 36.0),
          );
        } catch (_) {}
      });
    }
  }

  @override
  void dispose() {
    _mapController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    final hasTrack = widget.routePoints.isNotEmpty;
    final initialTarget = hasTrack
        ? widget.routePoints.first
        : const gmaps.LatLng(37.3891, -5.9845);

    return Container(
      height: 250,
      width: double.infinity,
      margin: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: const Color(0xFF12151B),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFFC5200).withOpacity(0.45)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          if (hasTrack)
            gmaps.GoogleMap(
              initialCameraPosition: gmaps.CameraPosition(
                target: initialTarget,
                zoom: 15.0,
              ),
              onMapCreated: (controller) {
                _mapController = controller;
                _fitRouteCamera();
              },
              mapType: gmaps.MapType.satellite,
              myLocationEnabled: false,
              myLocationButtonEnabled: false,
              zoomControlsEnabled: true,
              scrollGesturesEnabled: true,
              zoomGesturesEnabled: true,
              tiltGesturesEnabled: true,
              rotateGesturesEnabled: true,
              polylines: {
                gmaps.Polyline(
                  polylineId: const gmaps.PolylineId('expanded_route'),
                  points: widget.routePoints,
                  color: const Color(0xFFFC5200),
                  width: 4,
                ),
              },
              markers: {
                gmaps.Marker(
                  markerId: const gmaps.MarkerId('start_point'),
                  position: widget.routePoints.first,
                  icon: gmaps.BitmapDescriptor.defaultMarkerWithHue(
                    gmaps.BitmapDescriptor.hueGreen,
                  ),
                ),
                if (widget.routePoints.length > 1)
                  gmaps.Marker(
                    markerId: const gmaps.MarkerId('end_point'),
                    position: widget.routePoints.last,
                    icon: gmaps.BitmapDescriptor.defaultMarkerWithHue(
                      gmaps.BitmapDescriptor.hueOrange,
                    ),
                  ),
              },
            )
          else
            Center(
              child: Text(
                strings.noGpsTrack,
                style: const TextStyle(color: Colors.white38, fontSize: 13),
              ),
            ),
          Positioned(
            right: 10,
            top: 10,
            child: Material(
              color: Colors.black.withOpacity(0.72),
              borderRadius: BorderRadius.circular(20),
              child: InkWell(
                borderRadius: BorderRadius.circular(20),
                onTap: widget.onCollapse,
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: const [
                      Icon(
                        Icons.close_fullscreen,
                        size: 14,
                        color: Color(0xFFFC5200),
                      ),
                      SizedBox(width: 5),
                      Text(
                        'Miniatura',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RouteThumbnailPainter extends CustomPainter {
  final List<gmaps.LatLng> points;
  final String emptyLabel;

  _RouteThumbnailPainter({
    required this.points,
    required this.emptyLabel,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final gridPaint = Paint()
      ..color = Colors.white.withOpacity(0.035)
      ..strokeWidth = 1;

    const double step = 28.0;
    for (double x = 0; x <= size.width; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), gridPaint);
    }
    for (double y = 0; y <= size.height; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    if (points.length < 2) {
      final textPainter = TextPainter(
        text: TextSpan(
          text: emptyLabel,
          style: const TextStyle(color: Colors.white38, fontSize: 13),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      textPainter.paint(
        canvas,
        Offset(
          (size.width - textPainter.width) / 2,
          (size.height - textPainter.height) / 2,
        ),
      );
      return;
    }

    double minLat = points.first.latitude;
    double maxLat = points.first.latitude;
    double minLng = points.first.longitude;
    double maxLng = points.first.longitude;

    for (final p in points) {
      if (p.latitude < minLat) minLat = p.latitude;
      if (p.latitude > maxLat) maxLat = p.latitude;
      if (p.longitude < minLng) minLng = p.longitude;
      if (p.longitude > maxLng) maxLng = p.longitude;
    }

    final double midLatRad = ((minLat + maxLat) * 0.5) * math.pi / 180.0;
    final double lngScale = math.cos(midLatRad).abs().clamp(0.2, 1.0);

    final double spanX = math.max((maxLng - minLng) * lngScale, 1e-6);
    final double spanY = math.max(maxLat - minLat, 1e-6);

    const double padX = 24.0;
    const double padY = 20.0;
    final double drawW = math.max(size.width - padX * 2, 10.0);
    final double drawH = math.max(size.height - padY * 2, 10.0);

    final double scale = math.min(drawW / spanX, drawH / spanY);
    final double usedW = spanX * scale;
    final double usedH = spanY * scale;
    final double offsetX = padX + (drawW - usedW) * 0.5;
    final double offsetY = padY + (drawH - usedH) * 0.5;

    Offset toOffset(gmaps.LatLng p) {
      final double dx = offsetX + ((p.longitude - minLng) * lngScale) * scale;
      final double dy = offsetY + (maxLat - p.latitude) * scale;
      return Offset(dx, dy);
    }

    final path = Path();
    final firstOffset = toOffset(points.first);
    path.moveTo(firstOffset.dx, firstOffset.dy);
    for (int i = 1; i < points.length; i++) {
      final pt = toOffset(points[i]);
      path.lineTo(pt.dx, pt.dy);
    }

    final glowPaint = Paint()
      ..color = const Color(0xFFFC5200).withOpacity(0.28)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 8.0
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(path, glowPaint);

    final linePaint = Paint()
      ..color = const Color(0xFFFC5200)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(path, linePaint);

    final startOffset = toOffset(points.first);
    canvas.drawCircle(
      startOffset,
      6.0,
      Paint()..color = const Color(0xFF12151B),
    );
    canvas.drawCircle(
      startOffset,
      4.2,
      Paint()..color = const Color(0xFF22C55E),
    );

    final endOffset = toOffset(points.last);
    canvas.drawCircle(
      endOffset,
      6.0,
      Paint()..color = const Color(0xFF12151B),
    );
    canvas.drawCircle(
      endOffset,
      4.2,
      Paint()..color = Colors.white,
    );
  }

  @override
  bool shouldRepaint(covariant _RouteThumbnailPainter oldDelegate) {
    return oldDelegate.points != points || oldDelegate.emptyLabel != emptyLabel;
  }
}





