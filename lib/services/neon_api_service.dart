import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

class AppProfile {
  final String id;
  final String displayName;
  final String? email;
  final String? avatarUrl;

  const AppProfile({
    required this.id,
    required this.displayName,
    this.email,
    this.avatarUrl,
  });

  AppProfile copyWith({
    String? id,
    String? displayName,
    String? email,
    String? avatarUrl,
  }) {
    return AppProfile(
      id: id ?? this.id,
      displayName: displayName ?? this.displayName,
      email: email ?? this.email,
      avatarUrl: avatarUrl ?? this.avatarUrl,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'displayName': displayName,
        'email': email,
        'avatarUrl': avatarUrl,
      };

  factory AppProfile.fromJson(Map<String, dynamic> json) => AppProfile(
        id: (json['id'] ?? '').toString(),
        displayName:
            (json['displayName'] ?? json['display_name'] ?? 'Deportista')
                .toString(),
        email: json['email']?.toString(),
        avatarUrl:
            (json['avatarUrl'] ?? json['avatar_url'])?.toString(),
      );
}

class NeonApiService {
  static const String _envBaseUrl = String.fromEnvironment(
    'NEON_API_URL',
    defaultValue: '',
  );

  static const String defaultWorkerUrl =
      'https://sport-and-life-api.k2francisco.workers.dev';

  static const String _sessionPrefsKey = 'sport_and_life_active_profile_v1';

  static String get baseUrl {
    final trimmedEnv = _envBaseUrl.trim();
    if (trimmedEnv.isNotEmpty) return trimmedEnv;
    return defaultWorkerUrl;
  }

  static AppProfile? activeProfile;

  /// Caché aislada por deportista: clave = id o nombre normalizado del deportista.
  static final Map<String, String> avatarCache = <String, String>{};

  static String? get currentProfileId {
    final id = activeProfile?.id.trim();
    return (id != null && id.isNotEmpty) ? id : null;
  }

  static const List<AppProfile> familyProfiles = [
    AppProfile(
      id: 'UUID_ANA_MARIA_GIL',
      displayName: 'Ana María Gil',
      email: 'anamariagil@gmail.com',
    ),
    AppProfile(
      id: 'UUID_FRANCISCO_LOPEZ',
      displayName: 'Francisco López',
      email: 'k2francisco@gmail.com',
    ),
    AppProfile(
      id: 'UUID_MARINA_LOPEZ',
      displayName: 'Marina López',
      email: 'marinalopez@gmail.com',
    ),
    AppProfile(
      id: 'UUID_PHILIPP_SINGER',
      displayName: 'Philipp Singer',
      email: 'philippsinger@gmail.com',
    ),
  ];

  static String normalizePersonKey(String raw) {
    return raw
        .trim()
        .toLowerCase()
        .replaceAll('á', 'a')
        .replaceAll('é', 'e')
        .replaceAll('í', 'i')
        .replaceAll('ó', 'o')
        .replaceAll('ú', 'u');
  }

  static String _formatDisplayNameFromEmail(String email) {
    final localPart = email.split('@').first.trim();
    if (localPart.isEmpty) return 'Deportista';

    final normalized = localPart
        .replaceAll(RegExp(r'^[kK]2[._-]?'), '')
        .replaceAll(RegExp(r'[._-]+'), ' ')
        .replaceAll(RegExp(r'\d+$'), '')
        .trim();

    if (normalized.isEmpty) return 'Deportista';

    return normalized
        .split(RegExp(r'\s+'))
        .where((part) => part.isNotEmpty)
        .map((word) => word[0].toUpperCase() + word.substring(1).toLowerCase())
        .join(' ');
  }

  static AppProfile? matchFamilyProfile({
    String? id,
    String? email,
    String? displayName,
  }) {
    final cleanId = normalizePersonKey(id ?? '');
    final cleanEmail = normalizePersonKey(email ?? '');
    final cleanName = normalizePersonKey(displayName ?? '');

    if (cleanId.isNotEmpty) {
      for (final p in familyProfiles) {
        if (normalizePersonKey(p.id) == cleanId) return p;
      }
      if (cleanId.contains('ana')) return familyProfiles[0];
      if (cleanId.contains('francisco') || cleanId.contains('k2francisco')) {
        return familyProfiles[1];
      }
      if (cleanId.contains('marina')) return familyProfiles[2];
      if (cleanId.contains('philipp')) return familyProfiles[3];
    }

    if (cleanEmail.isNotEmpty) {
      for (final p in familyProfiles) {
        if (normalizePersonKey(p.email ?? '') == cleanEmail) return p;
      }
      if (cleanEmail.contains('ana')) return familyProfiles[0];
      if (cleanEmail.contains('francisco')) return familyProfiles[1];
      if (cleanEmail.contains('marina')) return familyProfiles[2];
      if (cleanEmail.contains('philipp')) return familyProfiles[3];
    }

    if (cleanName.isNotEmpty) {
      for (final p in familyProfiles) {
        if (normalizePersonKey(p.displayName) == cleanName) return p;
      }
      if (cleanName.contains('ana')) return familyProfiles[0];
      if (cleanName.contains('francisco')) return familyProfiles[1];
      if (cleanName.contains('marina')) return familyProfiles[2];
      if (cleanName.contains('philipp')) return familyProfiles[3];
    }

    return null;
  }

  static bool get isConfigured {
    final trimmed = baseUrl.trim();
    if (trimmed.isEmpty) return false;
    final uri = Uri.tryParse(trimmed);
    return uri != null &&
        (uri.scheme == 'https' || uri.scheme == 'http') &&
        uri.host.isNotEmpty;
  }

  String _normalizeLang(String? languageCode) {
    final code = (languageCode ?? 'es').trim().toLowerCase();
    return code.startsWith('de') ? 'de' : 'es';
  }

  Map<String, String> authHeaders({
    String? profileId,
    String? languageCode,
  }) {
    final effectiveProfileId =
        (profileId != null && profileId.trim().isNotEmpty)
            ? profileId.trim()
            : (activeProfile?.id.trim() ?? '');

    return {
      'Content-Type': 'application/json',
      'Accept': 'application/json',
      'Accept-Language': _normalizeLang(languageCode),
      if (effectiveProfileId.isNotEmpty) 'X-Profile-Id': effectiveProfileId,
    };
  }

  static void _indexAvatar({
    String? id,
    String? email,
    String? displayName,
    String? avatarUrl,
  }) {
    final cleanUrl = avatarUrl?.trim() ?? '';
    if (cleanUrl.isEmpty) return;

    if (id != null && id.trim().isNotEmpty) {
      avatarCache[normalizePersonKey(id)] = cleanUrl;
    }
    if (displayName != null && displayName.trim().isNotEmpty) {
      avatarCache[normalizePersonKey(displayName)] = cleanUrl;
    }
    if (email != null && email.trim().isNotEmpty) {
      avatarCache[normalizePersonKey(email)] = cleanUrl;
    }

    final matched = matchFamilyProfile(
      id: id,
      email: email,
      displayName: displayName,
    );
    if (matched != null) {
      avatarCache[normalizePersonKey(matched.id)] = cleanUrl;
      avatarCache[normalizePersonKey(matched.displayName)] = cleanUrl;
      if (matched.email != null) {
        avatarCache[normalizePersonKey(matched.email!)] = cleanUrl;
      }
    }
  }

  static String? lookupAvatar({
    String? id,
    String? email,
    String? displayName,
  }) {
    for (final candidate in [id, displayName, email]) {
      if (candidate != null && candidate.trim().isNotEmpty) {
        final hit = avatarCache[normalizePersonKey(candidate)];
        if (hit != null && hit.isNotEmpty) return hit;
      }
    }

    final matched = matchFamilyProfile(
      id: id,
      email: email,
      displayName: displayName,
    );
    if (matched != null) {
      return avatarCache[normalizePersonKey(matched.id)] ??
          avatarCache[normalizePersonKey(matched.displayName)] ??
          (matched.email != null
              ? avatarCache[normalizePersonKey(matched.email!)]
              : null);
    }

    return null;
  }

  static Future<void> saveSession(AppProfile profile) async {
    final matched = matchFamilyProfile(
      id: profile.id,
      email: profile.email,
      displayName: profile.displayName,
    );
    final resolvedName = (matched != null)
        ? matched.displayName
        : (profile.displayName.trim().isNotEmpty &&
                !profile.displayName.trim().toLowerCase().startsWith('k2'))
            ? profile.displayName.trim()
            : _formatDisplayNameFromEmail(profile.email ?? profile.id);

    final cachedAvatar = lookupAvatar(
      id: profile.id,
      email: profile.email,
      displayName: resolvedName,
    );

    final effectiveAvatar =
        (profile.avatarUrl != null && profile.avatarUrl!.trim().isNotEmpty)
            ? profile.avatarUrl!.trim()
            : cachedAvatar;

    final normalizedProfile = AppProfile(
      id: profile.id.trim(),
      displayName: resolvedName,
      email: profile.email,
      avatarUrl: effectiveAvatar,
    );

    _indexAvatar(
      id: normalizedProfile.id,
      email: normalizedProfile.email,
      displayName: normalizedProfile.displayName,
      avatarUrl: normalizedProfile.avatarUrl,
    );

    activeProfile = normalizedProfile;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _sessionPrefsKey,
      jsonEncode(normalizedProfile.toJson()),
    );
  }

  static Future<bool> restoreSession() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_sessionPrefsKey);
    if (raw == null || raw.trim().isEmpty) {
      activeProfile = null;
      return false;
    }

    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        final profile = AppProfile.fromJson(decoded);
        if (profile.id.trim().isNotEmpty) {
          await saveSession(profile);
          return true;
        }
      }
    } catch (_) {}

    activeProfile = null;
    return false;
  }

  static Future<void> signOut() async {
    activeProfile = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_sessionPrefsKey);
  }

  AppProfile _resolveProfileFromResponse(
    Map<String, dynamic> decoded, {
    required String fallbackEmail,
    String? fallbackDisplayName,
  }) {
    final rawUser = (decoded['user'] is Map)
        ? Map<String, dynamic>.from(decoded['user'] as Map)
        : (decoded['profile'] is Map)
            ? Map<String, dynamic>.from(decoded['profile'] as Map)
            : decoded;

    final id = (rawUser['id'] ??
            rawUser['user_id'] ??
            rawUser['profile_id'] ??
            fallbackEmail)
        .toString()
        .trim();

    final rawName = (rawUser['display_name'] ??
            rawUser['displayName'] ??
            rawUser['athlete_name'] ??
            rawUser['name'] ??
            fallbackDisplayName ??
            '')
        .toString()
        .trim();

    final email = (rawUser['email'] ?? fallbackEmail).toString().trim();
    final avatarUrl =
        (rawUser['avatar_url'] ?? rawUser['avatarUrl'])?.toString().trim();

    final matched = matchFamilyProfile(
      id: id,
      email: email,
      displayName: rawName,
    );

    final displayName = (matched != null)
        ? matched.displayName
        : (rawName.isNotEmpty && !rawName.toLowerCase().startsWith('k2'))
            ? rawName
            : _formatDisplayNameFromEmail(email.isNotEmpty ? email : id);

    return AppProfile(
      id: id.isNotEmpty ? id : fallbackEmail,
      displayName: displayName.isNotEmpty ? displayName : 'Deportista',
      email: email.isNotEmpty ? email : null,
      avatarUrl: (avatarUrl != null && avatarUrl.isNotEmpty) ? avatarUrl : null,
    );
  }

  Future<List<AppProfile>> fetchProfiles({String? languageCode}) async {
    if (!isConfigured) return <AppProfile>[];

    final lang = _normalizeLang(languageCode);
    final cleanBase = baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    final uri = Uri.parse('$cleanBase/profiles');

    final response = await http.get(
      uri,
      headers: authHeaders(languageCode: lang),
    );

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('Error leyendo perfiles (${response.statusCode})');
    }

    final decoded = jsonDecode(response.body);
    final List<dynamic> rawList = (decoded is Map<String, dynamic> &&
            decoded['profiles'] is List)
        ? List<dynamic>.from(decoded['profiles'] as List)
        : (decoded is List ? List<dynamic>.from(decoded) : <dynamic>[]);

    final List<AppProfile> profiles = <AppProfile>[];
    for (final item in rawList) {
      if (item is! Map) continue;
      final map = Map<String, dynamic>.from(item);
      final profile = AppProfile.fromJson(map);
      profiles.add(profile);

      _indexAvatar(
        id: profile.id,
        email: profile.email,
        displayName: profile.displayName,
        avatarUrl: profile.avatarUrl,
      );
    }

    if (activeProfile != null) {
      final refreshedAvatar = lookupAvatar(
        id: activeProfile!.id,
        email: activeProfile!.email,
        displayName: activeProfile!.displayName,
      );
      if (refreshedAvatar != null &&
          refreshedAvatar.isNotEmpty &&
          refreshedAvatar != activeProfile!.avatarUrl) {
        await saveSession(
          activeProfile!.copyWith(avatarUrl: refreshedAvatar),
        );
      }
    }

    return profiles;
  }

  Future<String> updateProfileAvatar({
    required String avatarUrl,
    String? profileId,
    String? displayName,
    String? email,
    String? languageCode,
  }) async {
    final lang = _normalizeLang(languageCode);
    if (!isConfigured) {
      throw Exception('No hay endpoint online configurado.');
    }

    final effectiveId = (profileId != null && profileId.trim().isNotEmpty)
        ? profileId.trim()
        : (activeProfile?.id.trim() ?? '');
    final effectiveName =
        (displayName != null && displayName.trim().isNotEmpty)
            ? displayName.trim()
            : (activeProfile?.displayName.trim() ?? '');
    final effectiveEmail =
        (email != null && email.trim().isNotEmpty)
            ? email.trim()
            : (activeProfile?.email?.trim() ?? '');

    final cleanBase = baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    final uri = Uri.parse('$cleanBase/profiles/avatar');

    final response = await http.post(
      uri,
      headers: authHeaders(profileId: effectiveId, languageCode: lang),
      body: jsonEncode({
        'profile_id': effectiveId,
        'display_name': effectiveName,
        'email': effectiveEmail,
        'avatar_url': avatarUrl.trim(),
      }),
    );

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('HTTP ${response.statusCode}: ${response.body}');
    }

    String persistedUrl = avatarUrl.trim();
    String serverId = effectiveId;
    String serverName = effectiveName;

    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic> && decoded['profile'] is Map) {
        final p = Map<String, dynamic>.from(decoded['profile'] as Map);
        final serverUrl = (p['avatar_url'] ?? '').toString().trim();
        final fetchedId = (p['id'] ?? '').toString().trim();
        final fetchedName = (p['display_name'] ?? '').toString().trim();
        if (serverUrl.isNotEmpty) persistedUrl = serverUrl;
        if (fetchedId.isNotEmpty) serverId = fetchedId;
        if (fetchedName.isNotEmpty) serverName = fetchedName;
      }
    } catch (_) {}

    _indexAvatar(
      id: serverId,
      email: effectiveEmail,
      displayName: serverName,
      avatarUrl: persistedUrl,
    );

    if (activeProfile != null) {
      final isSameAthlete =
          normalizePersonKey(activeProfile!.id) == normalizePersonKey(effectiveId) ||
          (serverId.isNotEmpty &&
              normalizePersonKey(activeProfile!.id) == normalizePersonKey(serverId)) ||
          normalizePersonKey(activeProfile!.displayName) ==
              normalizePersonKey(effectiveName);

      if (isSameAthlete) {
        await saveSession(
          activeProfile!.copyWith(
            id: serverId.isNotEmpty ? serverId : activeProfile!.id,
            displayName:
                serverName.isNotEmpty ? serverName : activeProfile!.displayName,
            avatarUrl: persistedUrl,
          ),
        );
      }
    }

    return persistedUrl;
  }

  Future<void> register({
    required String email,
    required String password,
    String? displayName,
    String? languageCode,
  }) async {
    final lang = _normalizeLang(languageCode);
    if (!isConfigured) {
      throw Exception(
        lang == 'de'
            ? 'Kein Online-Endpunkt für Registrierung konfiguriert.'
            : 'No hay endpoint online configurado para el registro.',
      );
    }
    final cleanEmail = email.trim();
    final matched = matchFamilyProfile(
      email: cleanEmail,
      displayName: displayName,
    );
    final resolvedName = (displayName != null && displayName.trim().isNotEmpty)
        ? displayName.trim()
        : (matched?.displayName ?? _formatDisplayNameFromEmail(cleanEmail));

    final cleanBase = baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    final uri = Uri.parse('$cleanBase/auth/register');
    final response = await http.post(
      uri,
      headers: authHeaders(languageCode: lang),
      body: jsonEncode({
        'email': cleanEmail,
        'password': password,
        'display_name': resolvedName,
      }),
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('HTTP ${response.statusCode}: ${response.body}');
    }
  }

  Future<AppProfile> signIn({
    required String email,
    required String password,
    String? displayName,
    String? languageCode,
  }) async {
    final lang = _normalizeLang(languageCode);
    if (!isConfigured) {
      throw Exception(
        lang == 'de'
            ? 'Kein Online-Endpunkt für Anmeldung konfiguriert.'
            : 'No hay endpoint online configurado para iniciar sesión.',
      );
    }
    final cleanEmail = email.trim();
    final matched = matchFamilyProfile(
      email: cleanEmail,
      displayName: displayName,
    );
    final resolvedName = (displayName != null && displayName.trim().isNotEmpty)
        ? displayName.trim()
        : (matched?.displayName ?? _formatDisplayNameFromEmail(cleanEmail));

    final cleanBase = baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    final uri = Uri.parse('$cleanBase/auth/login');
    final response = await http.post(
      uri,
      headers: authHeaders(languageCode: lang),
      body: jsonEncode({
        'email': cleanEmail,
        'password': password,
        'display_name': resolvedName,
      }),
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('HTTP ${response.statusCode}: ${response.body}');
    }

    Map<String, dynamic> decoded = <String, dynamic>{};
    if (response.body.trim().isNotEmpty) {
      final parsed = jsonDecode(response.body);
      if (parsed is Map<String, dynamic>) {
        decoded = parsed;
      }
    }

    final profile = _resolveProfileFromResponse(
      decoded,
      fallbackEmail: cleanEmail,
      fallbackDisplayName: resolvedName,
    );
    await saveSession(profile);
    try {
      await fetchProfiles(languageCode: lang);
    } catch (_) {}
    return activeProfile ?? profile;
  }

  Future<void> requestPasswordReset({
    required String email,
    String? languageCode,
  }) async {
    final lang = _normalizeLang(languageCode);
    if (!isConfigured) {
      throw Exception(
        lang == 'de'
            ? 'Kein Online-Endpunkt für Passwort-Reset konfiguriert.'
            : 'No hay endpoint online configurado para restablecer contraseña.',
      );
    }
    final cleanBase = baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    final uri = Uri.parse('$cleanBase/auth/reset-password');
    final response = await http.post(
      uri,
      headers: authHeaders(languageCode: lang),
      body: jsonEncode({'email': email.trim()}),
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('HTTP ${response.statusCode}: ${response.body}');
    }
  }

  /// Si [profileId] es null o vacío, devuelve TODAS las actividades (muro general).
  /// Si [profileId] se indica (ej. en Rutas o Perfil), filtra por ese deportista.
  Future<List<dynamic>> fetchActivities({
    String? profileId,
    String? languageCode,
  }) async {
    if (!isConfigured) return <dynamic>[];

    final effectiveProfileId = profileId?.trim() ?? '';
    final lang = _normalizeLang(languageCode);

    final cleanBase = baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    final uri = Uri.parse('$cleanBase/activities').replace(
      queryParameters: {
        if (effectiveProfileId.isNotEmpty)
          'profile_id': effectiveProfileId
        else
          'scope': 'all',
        'lang': lang,
      },
    );

    final response = await http.get(
      uri,
      headers: authHeaders(profileId: effectiveProfileId, languageCode: lang),
    );

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(
        lang == 'de'
            ? 'Fehler beim Laden der Aktivitäten (${response.statusCode})'
            : 'Error al leer actividades (${response.statusCode})',
      );
    }

    final decoded = jsonDecode(response.body);
    if (decoded is Map<String, dynamic> && decoded['activities'] is List) {
      return List<dynamic>.from(decoded['activities'] as List);
    }
    if (decoded is List) {
      return List<dynamic>.from(decoded);
    }
    return <dynamic>[];
  }

  Future<List<dynamic>> fetchTrackpoints(
    dynamic activityId, {
    String? languageCode,
  }) async {
    if (!isConfigured) return <dynamic>[];

    final lang = _normalizeLang(languageCode);
    final cleanBase = baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    final uri = Uri.parse('$cleanBase/activities/$activityId/trackpoints');

    final response = await http.get(
      uri,
      headers: authHeaders(languageCode: lang),
    );

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(
        lang == 'de'
            ? 'Fehler beim Laden der Trackpoints (${response.statusCode})'
            : 'Error al leer trackpoints (${response.statusCode})',
      );
    }

    final decoded = jsonDecode(response.body);
    if (decoded is Map<String, dynamic> && decoded['trackpoints'] is List) {
      return List<dynamic>.from(decoded['trackpoints'] as List);
    }
    if (decoded is List) {
      return List<dynamic>.from(decoded);
    }
    return <dynamic>[];
  }

  Future<Map<String, dynamic>> createActivity(
    Map<String, dynamic> payload, {
    String? languageCode,
  }) async {
    final lang = _normalizeLang(languageCode);
    if (!isConfigured) {
      throw Exception(
        lang == 'de'
            ? 'Kein Online-Endpunkt konfiguriert; Vorgang lokal halten.'
            : 'No hay endpoint online configurado; mantener en local.',
      );
    }

    final effectiveProfileId =
        (payload['profile_id']?.toString().trim().isNotEmpty == true)
            ? payload['profile_id'].toString().trim()
            : (activeProfile?.id.trim() ?? '');

    final resolvedAthleteName = (() {
      final rawPayloadName = payload['athlete_name']?.toString().trim() ?? '';
      if (rawPayloadName.isNotEmpty &&
          !rawPayloadName.toLowerCase().startsWith('k2')) {
        return rawPayloadName;
      }
      final activeName = activeProfile?.displayName.trim() ?? '';
      if (activeName.isNotEmpty && !activeName.toLowerCase().startsWith('k2')) {
        return activeName;
      }
      final matched = matchFamilyProfile(
        id: effectiveProfileId,
        email: activeProfile?.email,
        displayName: activeName.isNotEmpty ? activeName : rawPayloadName,
      );
      if (matched != null) return matched.displayName;
      return _formatDisplayNameFromEmail(
        activeProfile?.email ?? effectiveProfileId,
      );
    })();

    final enrichedPayload = <String, dynamic>{
      ...payload,
      if (effectiveProfileId.isNotEmpty) 'profile_id': effectiveProfileId,
      if (effectiveProfileId.isNotEmpty && payload['user_id'] == null)
        'user_id': effectiveProfileId,
      'athlete_name': resolvedAthleteName,
    };

    final cleanBase = baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    final uri = Uri.parse('$cleanBase/activities');

    final response = await http.post(
      uri,
      headers: authHeaders(profileId: effectiveProfileId, languageCode: lang),
      body: jsonEncode(enrichedPayload),
    );

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(
        lang == 'de'
            ? 'Fehler beim Speichern der Aktivität (${response.statusCode})'
            : 'Error al guardar actividad (${response.statusCode})',
      );
    }

    final decoded = jsonDecode(response.body);
    if (decoded is Map<String, dynamic> && decoded['activity'] is Map) {
      return Map<String, dynamic>.from(decoded['activity'] as Map);
    }
    if (decoded is Map<String, dynamic>) {
      return decoded;
    }
    return <String, dynamic>{};
  }
}
