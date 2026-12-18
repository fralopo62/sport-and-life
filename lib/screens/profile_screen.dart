import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import '../main.dart';
import '../services/neon_api_service.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  static const String _defaultLogoAsset = 'assets/images/logo_sport_and_life.jpg';
  final NeonApiService _neonApi = NeonApiService();

  bool _isLoading = true;
  int _totalActivities = 0;
  double _totalDistanceKm = 0;
  int _totalSeconds = 0;
  double _totalAscentM = 0;
  double _averageSpeedKmh = 0;
  double _maxDistanceKm = 0;
  String _maxDistanceTitle = '';
  String? _avatarUrl;
  String? _displayName;
  String _userEmail = '';
  String? _lastObservedProfileId;
  bool _hasObservedSession = false;

  @override
  void initState() {
    super.initState();
    _hasObservedSession = hasActiveSessionNotifier.value;
    _lastObservedProfileId = NeonApiService.currentProfileId;
    hasActiveSessionNotifier.addListener(_onSessionOrProfileChanged);
    _loadGlobalStatsAndProfile();
  }

  @override
  void dispose() {
    hasActiveSessionNotifier.removeListener(_onSessionOrProfileChanged);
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
      // Limpiar estado visual previo para que nunca se muestre el avatar de otro deportista
      setState(() {
        _avatarUrl = null;
        _displayName = null;
        _userEmail = '';
        _isLoading = true;
      });
      _loadGlobalStatsAndProfile();
    }
  }

  Future<void> _loadGlobalStatsAndProfile() async {
    try {
      final activeProfile = NeonApiService.activeProfile;
      final String fallbackName = activeProfile?.displayName ?? '';
      final String fallbackEmail = activeProfile?.email ?? '';
      String? athleteAvatar = activeProfile?.avatarUrl;

      if (!NeonApiService.isConfigured) {
        if (mounted) {
          setState(() {
            _displayName = fallbackName.isNotEmpty ? fallbackName : null;
            _userEmail = fallbackEmail;
            _avatarUrl = athleteAvatar;
            _isLoading = false;
          });
        }
        return;
      }

      // 1. Cargar perfiles desde Neon y resolver ÚNICAMENTE el avatar de este deportista
      try {
        await _neonApi.fetchProfiles();
        final currentActive = NeonApiService.activeProfile;
        athleteAvatar = NeonApiService.lookupAvatar(
              id: currentActive?.id ?? activeProfile?.id,
              email: currentActive?.email ?? fallbackEmail,
              displayName: currentActive?.displayName ?? fallbackName,
            ) ??
            currentActive?.avatarUrl;
      } catch (e) {
        debugPrint('Aviso cargando perfiles desde Neon: $e');
      }

      // 2. Cargar actividades del deportista activo para calcular sus estadísticas
      final String? activeId = NeonApiService.currentProfileId;
      final List<dynamic> activities = await _neonApi.fetchActivities(
        profileId: activeId,
      );

      int count = 0;
      double totalDist = 0.0;
      int totalSecs = 0;
      double totalAsc = 0.0;
      double weightedSpeedSum = 0.0;
      double speedWeight = 0.0;
      double maxDist = 0.0;
      String maxDistTitle = '';

      for (final raw in activities) {
        if (raw is! Map) continue;
        final Map<String, dynamic> act = Map<String, dynamic>.from(raw);
        count++;

        final double distKm = act['distance_km'] != null
            ? (act['distance_km'] as num).toDouble()
            : ((act['distance_m'] ?? 0) as num).toDouble() / 1000.0;
        final int movingSecs = ((act['moving_seconds'] ??
                act['duration_seconds'] ??
                act['total_seconds'] ??
                0) as num)
            .toInt();
        final double ascentM = ((act['ascent_m'] ??
                act['elevation_gain_m'] ??
                0) as num)
            .toDouble();
        final double avgSpeed = ((act['avg_speed_kmh'] ??
                act['average_speed_kmh'] ??
                0) as num)
            .toDouble();

        totalDist += distKm;
        totalSecs += movingSecs;
        totalAsc += ascentM;

        if (avgSpeed > 0) {
          final double weight = movingSecs > 0 ? movingSecs.toDouble() : 1.0;
          weightedSpeedSum += avgSpeed * weight;
          speedWeight += weight;
        }

        if (distKm > maxDist) {
          maxDist = distKm;
          maxDistTitle = (act['title'] ?? '').toString().trim();
        }
      }

      final double computedAvgSpeed =
          speedWeight > 0 ? (weightedSpeedSum / speedWeight) : 0.0;

      final currentActive = NeonApiService.activeProfile;
      final resolvedName =
          (currentActive?.displayName.trim().isNotEmpty == true)
              ? currentActive!.displayName.trim()
              : fallbackName;
      final resolvedEmail =
          (currentActive?.email?.trim().isNotEmpty == true)
              ? currentActive!.email!.trim()
              : fallbackEmail;

      if (mounted) {
        setState(() {
          _displayName = resolvedName.isNotEmpty ? resolvedName : null;
          _userEmail = resolvedEmail;
          _avatarUrl =
              (athleteAvatar != null && athleteAvatar.isNotEmpty)
                  ? athleteAvatar
                  : null;
          _totalActivities = count;
          _totalDistanceKm = totalDist;
          _totalSeconds = totalSecs;
          _totalAscentM = totalAsc;
          _averageSpeedKmh = computedAvgSpeed;
          _maxDistanceKm = maxDist;
          _maxDistanceTitle = maxDistTitle;
          _isLoading = false;
        });
      }
    } catch (e) {
      debugPrint('Error al cargar perfil y estadísticas: $e');
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _changeAvatarImage(AppStrings strings) async {
    try {
      final ImagePicker picker = ImagePicker();
      final XFile? image = await picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 512,
        maxHeight: 512,
        imageQuality: 75,
      );

      if (image != null) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(strings.uploadingAvatar),
              backgroundColor: Colors.blueAccent,
            ),
          );
        }

        final Uint8List bytes = await image.readAsBytes();
        final String ext = image.path.toLowerCase().endsWith('.png')
            ? 'png'
            : 'jpeg';
        final String dataUri = 'data:image/$ext;base64,${base64Encode(bytes)}';

        final activeProfile = NeonApiService.activeProfile;
        final String persistedUrl = await _neonApi.updateProfileAvatar(
          avatarUrl: dataUri,
          profileId: activeProfile?.id,
          displayName: _displayName ?? activeProfile?.displayName,
          email: activeProfile?.email ?? _userEmail,
          languageCode: strings.languageCode,
        );

        if (!mounted) return;

        setState(() {
          _avatarUrl = persistedUrl;
        });

        activitiesRefreshNotifier.value++;

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(strings.avatarUpdated),
            backgroundColor: const Color(0xFFFC5200),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(strings.avatarError(e)),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  ImageProvider _resolveAvatarProvider(String? rawPath) {
    if (rawPath == null || rawPath.trim().isEmpty) {
      return const AssetImage(_defaultLogoAsset);
    }
    final trimmed = rawPath.trim();
    if (trimmed.startsWith('data:image/')) {
      final commaIdx = trimmed.indexOf(',');
      if (commaIdx > 0) {
        try {
          final bytes = base64Decode(trimmed.substring(commaIdx + 1));
          return MemoryImage(bytes);
        } catch (_) {
          return const AssetImage(_defaultLogoAsset);
        }
      }
    }
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return NetworkImage(trimmed);
    }
    return FileImage(File(trimmed));
  }

  void _setLanguage(String code) {
    appLocaleNotifier.value = Locale(code);
  }

  String _formatTotalTime(int seconds) {
    if (seconds <= 0) return '0m';
    final duration = Duration(seconds: seconds);
    final hours = duration.inHours;
    final minutes = duration.inMinutes.remainder(60);
    if (hours > 0) {
      return '${hours}h ${minutes}m';
    }
    return '${minutes}m';
  }

  Widget _buildStatCard(
    String title,
    String value,
    IconData icon,
    Color iconColor, {
    String? subtitle,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF1A1D24),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Row(
            children: [
              Icon(icon, color: iconColor, size: 22),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(color: Colors.grey, fontSize: 11),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            value,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 16,
              fontWeight: FontWeight.bold,
            ),
          ),
          if (subtitle != null && subtitle.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              subtitle,
              style: const TextStyle(color: Colors.white54, fontSize: 10),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildLanguageChip(String label, String code, bool isSelected) {
    return GestureDetector(
      onTap: () => _setLanguage(code),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: isSelected ? const Color(0xFFFC5200) : const Color(0xFF252A34),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: isSelected
                ? const Color(0xFFFC5200)
                : Colors.white.withValues(alpha: 0.12),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: isSelected ? Colors.white : Colors.grey.shade300,
            fontWeight: FontWeight.bold,
            fontSize: 13,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    final recordSubtitle = _maxDistanceTitle.trim().isEmpty
        ? strings.noTitleRoute
        : _maxDistanceTitle.trim();
    final avatarProvider = _resolveAvatarProvider(_avatarUrl);
    final headerLabel = (_displayName != null && _displayName!.trim().isNotEmpty)
        ? _displayName!.trim()
        : (_userEmail.trim().isNotEmpty
            ? _userEmail.trim()
            : strings.defaultAthleteName);

    return Scaffold(
      backgroundColor: const Color(0xFF0F1115),
      appBar: AppBar(
        title: Text(
          strings.myProfile,
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        backgroundColor: const Color(0xFF1A1D24),
      ),
      body: _isLoading
          ? const Center(
              child: CircularProgressIndicator(color: Color(0xFFFC5200)))
          : RefreshIndicator(
              color: const Color(0xFFFC5200),
              onRefresh: _loadGlobalStatsAndProfile,
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(16.0),
                child: Column(
                  children: [
                    GestureDetector(
                      onTap: () => _changeAvatarImage(strings),
                      child: Stack(
                        children: [
                          Container(
                            width: 100,
                            height: 100,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: const Color(0xFF1A1D24),
                              border: Border.all(
                                color: const Color(0xFFFC5200),
                                width: 2,
                              ),
                              image: DecorationImage(
                                image: avatarProvider,
                                fit: BoxFit.cover,
                              ),
                            ),
                          ),
                          Positioned(
                            bottom: 0,
                            right: 0,
                            child: Container(
                              padding: const EdgeInsets.all(6),
                              decoration: const BoxDecoration(
                                color: Color(0xFFFC5200),
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                Icons.camera_alt,
                                size: 16,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      headerLabel,
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      strings.defaultLocation,
                      style: const TextStyle(color: Colors.grey),
                    ),
                    const SizedBox(height: 16),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 10),
                      decoration: BoxDecoration(
                        color: const Color(0xFF1A1D24),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                            color: Colors.white.withValues(alpha: 0.08)),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(
                            children: [
                              const Icon(Icons.language,
                                  color: Color(0xFFFC5200), size: 20),
                              const SizedBox(width: 8),
                              Text(
                                strings.languageLabel,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w600,
                                  fontSize: 14,
                                ),
                              ),
                            ],
                          ),
                          Row(
                            children: [
                              _buildLanguageChip('ES', 'es', !strings.isGerman),
                              const SizedBox(width: 8),
                              _buildLanguageChip('DE', 'de', strings.isGerman),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 24),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        strings.globalStats,
                        style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                            color: Colors.white),
                      ),
                    ),
                    const SizedBox(height: 12),
                    GridView.count(
                      crossAxisCount: 2,
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      crossAxisSpacing: 12,
                      mainAxisSpacing: 12,
                      childAspectRatio: 1.25,
                      children: [
                        _buildStatCard(
                          strings.statActivities,
                          _totalActivities.toString(),
                          Icons.bolt,
                          Colors.orange,
                        ),
                        _buildStatCard(
                          strings.statTotalDistance,
                          '${_totalDistanceKm.toStringAsFixed(1)} km',
                          Icons.straighten,
                          Colors.blue,
                        ),
                        _buildStatCard(
                          strings.statMovingTime,
                          _formatTotalTime(_totalSeconds),
                          Icons.timer,
                          Colors.green,
                        ),
                        _buildStatCard(
                          strings.statElevationGain,
                          '${_totalAscentM.toStringAsFixed(0)} m',
                          Icons.terrain,
                          Colors.purpleAccent,
                        ),
                        _buildStatCard(
                          strings.statAvgSpeed,
                          '${_averageSpeedKmh.toStringAsFixed(1)} km/h',
                          Icons.speed,
                          Colors.redAccent,
                        ),
                        _buildStatCard(
                          strings.statMaxDistance,
                          '${_maxDistanceKm.toStringAsFixed(1)} km',
                          Icons.emoji_events,
                          Colors.amber,
                          subtitle: recordSubtitle,
                        ),
                      ],
                    ),
                    const SizedBox(height: 32),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        onPressed: () async {
                          await NeonApiService.signOut();
                          hasActiveSessionNotifier.value = false;
                          SystemNavigator.pop();
                        },
                        icon: const Icon(Icons.exit_to_app, color: Colors.white),
                        label: Text(
                          strings.signOutAndExit,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                          ),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.red.shade700,
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 24),
                  ],
                ),
              ),
            ),
    );
  }
}