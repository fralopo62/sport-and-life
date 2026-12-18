import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../main.dart';
import '../services/neon_api_service.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart' as gmaps;
import '../services/share_card_service.dart';

String _sportEmojiForShare(String? rawSport, String title) {
  final combined = '${rawSport ?? ''} $title'
      .trim()
      .toLowerCase()
      .replaceAll('á', 'a')
      .replaceAll('é', 'e')
      .replaceAll('í', 'i')
      .replaceAll('ó', 'o')
      .replaceAll('ú', 'u')
      .replaceAll('ä', 'a')
      .replaceAll('ö', 'o')
      .replaceAll('ü', 'u');

  if (combined.contains('sender') ||
      combined.contains('trek') ||
      combined.contains('hik') ||
      combined.contains('wander')) {
    return '🥾';
  }
  if (combined.contains('camin') ||
      combined.contains('andar') ||
      combined.contains('walk') ||
      combined.contains('spazier')) {
    return '🚶‍♂️';
  }
  if (combined.contains('run') ||
      combined.contains('corr') ||
      combined.contains('trail') ||
      combined.contains('lauf')) {
    return '🏃‍♂️';
  }
  if (combined.contains('natac') ||
      combined.contains('swim') ||
      combined.contains('schwimm')) {
    return '🏊‍♂️';
  }
  if (combined.contains('windsurf') || combined.contains('surf')) {
    return '🏄‍♂️';
  }
  if (combined.contains('remo') ||
      combined.contains('row') ||
      combined.contains('ruder')) {
    return '🚣‍♂️';
  }
  if (combined.contains('esqu') ||
      combined.contains('ski')) {
    return '⛷️';
  }
  if (combined.contains('gimnas') ||
      combined.contains('gym') ||
      combined.contains('eliptic') ||
      combined.contains('cross') ||
      combined.contains('fitness')) {
    return '🏋️‍♂️';
  }
  return '🚴‍♂️';
}

class ActivityDetailAppBar extends StatelessWidget
    implements PreferredSizeWidget {
  final Map activity;
  final String currentTitle;
  final bool isOwner;
  final Function(String) onTitleUpdated;
  final Function(String)? onSportUpdated;
  final VoidCallback onDeleted;
  final Future<File?> Function()? onGenerateShareImage;
  final List<gmaps.LatLng> routePoints;
  final IconData sportIcon;

  const ActivityDetailAppBar({
    super.key,
    required this.activity,
    required this.currentTitle,
    required this.isOwner,
    required this.onTitleUpdated,
    this.onSportUpdated,
    required this.onDeleted,
    this.onGenerateShareImage,
    this.routePoints = const [],
    this.sportIcon = Icons.directions_bike,
  });

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  static const List<String> _sportOptions = [
    'Ciclismo',
    'senderismo',
    'caminar',
    'Running',
    'Natación',
    'Windsurf',
    'Remo',
    'Esquí',
    'Gimnasio',
    'Elíptica',
  ];

  String _initialSportValue() {
    final raw = (activity['sport'] ??
            activity['sport_type'] ??
            activity['activity_type'] ??
            activity['type'] ??
            'Ciclismo')
        .toString()
        .trim();
    if (raw.isEmpty) return 'Ciclismo';

    for (final option in _sportOptions) {
      if (option.toLowerCase() == raw.toLowerCase()) {
        return option;
      }
    }
    return raw;
  }

  String _resolveUserId() {
    final activeId = NeonApiService.activeProfile?.id.trim() ?? '';
    if (activeId.isNotEmpty) {
      return activeId;
    }
    final activityUserId = activity['user_id']?.toString().trim() ?? '';
    return activityUserId;
  }

  String? get _resolvedBaseUrl {
    final raw = NeonApiService.baseUrl.trim();
    if (raw.isEmpty || raw.contains('TU-BACKEND')) {
      return null;
    }
    return raw.endsWith('/') ? raw.substring(0, raw.length - 1) : raw;
  }

  Future<void> _shareActivityWithImage(BuildContext context) async {
    if (!isOwner) return;

    try {
      final bool isDe = context.mounted && AppStrings.of(context).isGerman;
      final String currentSportValue = (activity['sport'] ??
              activity['sport_type'] ??
              activity['activity_type'] ??
              activity['type'] ??
              activity['deporte'] ??
              '')
          .toString();
      final String emoji = _sportEmojiForShare(currentSportValue, currentTitle);
      final IconData resolvedIcon =
          ShareCardService.resolveSportIcon(currentSportValue, currentTitle);
      final Map<String, dynamic> activityMap = Map<String, dynamic>.from(activity);

      if (!context.mounted) return;
      await ShareCardService.shareActivity(
        context: context,
        activity: activityMap,
        title: currentTitle,
        sportValue: currentSportValue,
        emoji: emoji,
        routePoints: routePoints,
        isGerman: isDe,
        sportIcon: resolvedIcon,
      );
    } catch (e) {
      if (context.mounted) {
        final isDe = AppStrings.of(context).isGerman;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              isDe ? 'Fehler beim Teilen: ' : 'Error al compartir: ',
            ),
          ),
        );
      }
    }
  }
  Future<void> _editActivityTitle(BuildContext context) async {
    if (!isOwner) return;

    final bool isDe = AppStrings.of(context).isGerman;
    final TextEditingController editController =
        TextEditingController(text: currentTitle);
    String selectedSport = _initialSportValue();

    final List<String> dropdownItems = _sportOptions.contains(selectedSport)
        ? _sportOptions
        : [selectedSport, ..._sportOptions];

    Map<String, String>? editedResult;

    await showDialog(
      context: context,
      builder: (BuildContext dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              backgroundColor: const Color(0xFF1A1D24),
              title: Text(
                isDe ? 'Aktivität bearbeiten' : 'Editar Actividad',
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                ),
              ),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextField(
                      controller: editController,
                      autofocus: true,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                      ),
                      decoration: InputDecoration(
                        filled: true,
                        fillColor: const Color(0xFF252A34),
                        labelText: isDe ? 'Routenname' : 'Nombre de la ruta',
                        labelStyle: const TextStyle(color: Colors.grey),
                        hintText: isDe
                            ? 'Neuen Namen eingeben...'
                            : 'Escribe el nuevo nombre...',
                        hintStyle: const TextStyle(color: Colors.grey),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      isDe ? 'Sportart' : 'Deporte',
                      style: const TextStyle(
                        color: Colors.grey,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 6),
                    DropdownButtonFormField<String>(
                      initialValue: selectedSport,
                      dropdownColor: const Color(0xFF252A34),
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                      ),
                      decoration: InputDecoration(
                        filled: true,
                        fillColor: const Color(0xFF252A34),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide.none,
                        ),
                      ),
                      items: dropdownItems
                          .map(
                            (sport) => DropdownMenuItem<String>(
                              value: sport,
                              child: Text(sport),
                            ),
                          )
                          .toList(),
                      onChanged: (value) {
                        if (value != null) {
                          setDialogState(() {
                            selectedSport = value;
                          });
                        }
                      },
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  child: Text(
                    isDe ? 'ABBRECHEN' : 'CANCELAR',
                    style: const TextStyle(color: Colors.grey),
                  ),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFFC5200),
                  ),
                  onPressed: () {
                    editedResult = {
                      'title': editController.text.trim(),
                      'sport': selectedSport,
                    };
                    Navigator.of(dialogContext).pop();
                  },
                  child: Text(
                    isDe ? 'SPEICHERN' : 'GUARDAR',
                    style: const TextStyle(color: Colors.white),
                  ),
                ),
              ],
            );
          },
        );
      },
    );

    Future.delayed(const Duration(milliseconds: 500), editController.dispose);
    if (editedResult == null) return;

    final String newTitle = (editedResult!['title'] ?? '').trim();
    final String newSport = (editedResult!['sport'] ?? selectedSport).trim();
    final String oldSport = _initialSportValue();

    final bool titleChanged = newTitle.isNotEmpty && newTitle != currentTitle;
    final bool sportChanged = newSport.isNotEmpty && newSport != oldSport;

    if (!titleChanged && !sportChanged) return;

    final Map<String, dynamic> updatePayload = {};
    if (titleChanged) {
      updatePayload['title'] = newTitle;
    }
    if (sportChanged) {
      updatePayload['sport'] = newSport;
    }

    try {
      final String userId = _resolveUserId();
      final activityId = activity['id'];
      final String? baseUrl = _resolvedBaseUrl;

      if (activityId != null) {
        if (baseUrl != null) {
          final query = userId.isNotEmpty ? '?userId=$userId' : '';
          final uri = Uri.parse('$baseUrl/activities/$activityId$query');
          final headers = <String, String>{
            'Content-Type': 'application/json',
            ...NeonApiService().authHeaders(),
          };
          final response = await http.patch(
            uri,
            headers: headers,
            body: jsonEncode(updatePayload),
          );
          if (response.statusCode < 200 || response.statusCode >= 300) {
            throw Exception('HTTP ${response.statusCode}: ${response.body}');
          }
        }

        if (titleChanged) {
          activity['title'] = newTitle;
          onTitleUpdated(newTitle);
        }
        if (sportChanged) {
          activity['sport'] = newSport;
          onSportUpdated?.call(newSport);
        }

        if (context.mounted) {
          final nowDe = AppStrings.of(context).isGerman;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                nowDe
                    ? 'Aktivität erfolgreich aktualisiert.'
                    : 'Actividad actualizada correctamente.',
              ),
              backgroundColor: const Color(0xFFFC5200),
            ),
          );
        }
      }
    } catch (e) {
      if (context.mounted) {
        final nowDe = AppStrings.of(context).isGerman;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              nowDe
                  ? 'Fehler beim Aktualisieren der Aktivität: $e'
                  : 'Error al actualizar actividad: $e',
            ),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  Future<void> _confirmAndDeleteActivity(BuildContext context) async {
    if (!isOwner) return;

    final bool isDe = AppStrings.of(context).isGerman;

    final bool? confirm = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          backgroundColor: const Color(0xFF1A1D24),
          title: Text(
            isDe ? 'Aktivität löschen' : 'Eliminar Actividad',
            style: const TextStyle(color: Colors.white),
          ),
          content: Text(
            isDe
                ? 'Möchtest du diese Route wirklich löschen? Diese Aktion kann nicht rückgängig gemacht werden.'
                : '¿Estás seguro de que deseas eliminar esta ruta? Esta acción no se puede deshacer.',
            style: const TextStyle(color: Colors.grey),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(
                isDe ? 'ABBRECHEN' : 'CANCELAR',
                style: const TextStyle(color: Colors.grey),
              ),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(
                isDe ? 'LÖSCHEN' : 'ELIMINAR',
                style: const TextStyle(color: Colors.white),
              ),
            ),
          ],
        );
      },
    );

    if (confirm == true) {
      try {
        final String userId = _resolveUserId();
        final activityId = activity['id'];
        final String? baseUrl = _resolvedBaseUrl;

        if (activityId != null) {
          if (baseUrl != null) {
            final query = userId.isNotEmpty ? '?userId=$userId' : '';
            final uri = Uri.parse('$baseUrl/activities/$activityId$query');
            final response = await http.delete(
              uri,
              headers: NeonApiService().authHeaders(),
            );
            if (response.statusCode < 200 || response.statusCode >= 300) {
              throw Exception('HTTP ${response.statusCode}: ${response.body}');
            }
          }
        }

        if (context.mounted) {
          final nowDe = AppStrings.of(context).isGerman;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                nowDe
                    ? 'Aktivität erfolgreich gelöscht.'
                    : 'Actividad eliminada correctamente.',
              ),
              backgroundColor: Colors.redAccent,
            ),
          );
          onDeleted();
        }
      } catch (e) {
        if (context.mounted) {
          final nowDe = AppStrings.of(context).isGerman;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                nowDe ? 'Fehler beim Löschen: $e' : 'Error al eliminar: $e',
              ),
              backgroundColor: Colors.red,
            ),
          );
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool isDe = AppStrings.of(context).isGerman;

    return AppBar(
      title: Text(
        currentTitle,
        style: const TextStyle(fontWeight: FontWeight.bold),
      ),
      backgroundColor: const Color(0xFF1A1D24),
      actions: [
        if (isOwner) ...[
          IconButton(
            icon: const Icon(Icons.share, color: Color(0xFFFC5200)),
            tooltip: isDe ? 'Auf WhatsApp teilen' : 'Compartir en WhatsApp',
            onPressed: () => _shareActivityWithImage(context),
          ),
          IconButton(
            icon: const Icon(Icons.edit, color: Colors.grey),
            tooltip: isDe ? 'Aktivität bearbeiten' : 'Editar actividad',
            onPressed: () => _editActivityTitle(context),
          ),
          IconButton(
            icon: const Icon(Icons.delete_outline, color: Colors.redAccent),
            tooltip: isDe ? 'Aktivität löschen' : 'Eliminar actividad',
            onPressed: () => _confirmAndDeleteActivity(context),
          ),
        ],
      ],
    );
  }
}

class ActivityAthleteHeaderCard extends StatelessWidget {
  final String athleteName;
  final String? avatarUrl;
  final String locationName;
  final String? formattedDateTime;

  const ActivityAthleteHeaderCard({
    super.key,
    required this.athleteName,
    required this.avatarUrl,
    required this.locationName,
    this.formattedDateTime,
  });

  ImageProvider? _resolveAvatar(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    final trimmed = raw.trim();
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return NetworkImage(trimmed);
    }
    return FileImage(File(trimmed));
  }

  @override
  Widget build(BuildContext context) {
    final avatarProvider = _resolveAvatar(avatarUrl);
    final hasDate =
        formattedDateTime != null && formattedDateTime!.trim().isNotEmpty;

    return Container(
      padding: const EdgeInsets.all(14),
      margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        color: const Color(0xFF1A1D24),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 24,
            backgroundColor: const Color(0xFF252A34),
            backgroundImage: avatarProvider,
            child: avatarProvider == null
                ? const Icon(Icons.person, color: Color(0xFFFC5200), size: 26)
                : null,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  athleteName,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
                if (hasDate) ...[
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      const Icon(
                        Icons.schedule,
                        size: 12,
                        color: Colors.grey,
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          formattedDateTime!,
                          style: const TextStyle(
                            fontSize: 11,
                            color: Colors.grey,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 2),
                Row(
                  children: [
                    const Icon(
                      Icons.location_on,
                      size: 12,
                      color: Color(0xFFFC5200),
                    ),
                    const SizedBox(width: 3),
                    Expanded(
                      child: Text(
                        locationName,
                        style:
                            const TextStyle(fontSize: 11, color: Colors.grey),
                        overflow: TextOverflow.ellipsis,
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





