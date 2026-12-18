import '../screens/activities_feed_screen.dart';
import 'activities_disk_cache.dart';
import 'neon_api_service.dart';

class DbService {
  static final DbService instance = DbService._init();
  DbService._init();

  final NeonApiService _neonApi = NeonApiService();

  String _scopeKey({String? profileId, String? athleteName}) {
    final explicitId = (profileId ?? '').trim();
    if (explicitId.isNotEmpty) {
      return 'profile_$explicitId';
    }
    final activeId = (NeonApiService.currentProfileId ?? '').trim();
    if (activeId.isNotEmpty) {
      return 'profile_$activeId';
    }
    final explicitAthlete = (athleteName ?? '').trim();
    if (explicitAthlete.isNotEmpty) {
      return 'athlete_${explicitAthlete.toLowerCase()}';
    }
    return 'all';
  }

  /// Lee primero lo que haya en caché (disco o memoria) si se pide y no bloquea
  /// cuando ya existe información local.
  Future<List<dynamic>?> getCachedActivities({
    String? profileId,
    String? athleteName,
  }) async {
    final key = _scopeKey(profileId: profileId, athleteName: athleteName);
    final fromDisk = await ActivitiesDiskCache.read(key);
    if (fromDisk != null && fromDisk.isNotEmpty) {
      return fromDisk;
    }
    if (ActivitiesFeedScreen.cachedActivities != null &&
        ActivitiesFeedScreen.cachedActivities!.isNotEmpty) {
      return List<dynamic>.from(ActivitiesFeedScreen.cachedActivities!);
    }
    return null;
  }

  /// Obtiene las actividades desde Neon y actualiza la caché en disco.
  /// Si no hay red o falla el worker, devuelve la caché en disco/memoria.
  Future<List<dynamic>> fetchActivities({
    String? profileId,
    String? athleteName,
    int limit = 100,
    bool forceRefresh = false,
  }) async {
    final key = _scopeKey(profileId: profileId, athleteName: athleteName);
    final diskCached = await ActivitiesDiskCache.read(key);

    if (!NeonApiService.isConfigured) {
      if (diskCached != null) {
        return diskCached;
      }
      final cached = ActivitiesFeedScreen.cachedActivities;
      return cached != null ? List<dynamic>.from(cached) : <dynamic>[];
    }

    if (!forceRefresh && diskCached != null && diskCached.isNotEmpty) {
      // Si necesitas mostrar al instante antes de esperar a red,
      // puedes usar getCachedActivities() primero y luego fetchActivities(forceRefresh: true).
    }

    try {
      final list = await _neonApi.fetchActivities(
        profileId: profileId,
      );
      await ActivitiesDiskCache.write(key, list);
      return list;
    } catch (_) {
      if (diskCached != null && diskCached.isNotEmpty) {
        return diskCached;
      }
      final cached = ActivitiesFeedScreen.cachedActivities;
      if (cached != null) {
        return List<dynamic>.from(cached);
      }
      rethrow;
    }
  }

  Future<void> saveActivitiesToCache(
    List<dynamic> activities, {
    String? profileId,
    String? athleteName,
  }) async {
    final key = _scopeKey(profileId: profileId, athleteName: athleteName);
    await ActivitiesDiskCache.write(key, activities);
  }

  Future<void> clearActivitiesCache({
    String? profileId,
    String? athleteName,
  }) async {
    final key = _scopeKey(profileId: profileId, athleteName: athleteName);
    await ActivitiesDiskCache.clear(key);
  }
}
