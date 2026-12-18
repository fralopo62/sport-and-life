import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

class PendingSportLifeActivity {
  final String clientId;
  final Map<String, dynamic> payload;
  final String createdAtIso;
  final int attempts;

  PendingSportLifeActivity({
    required this.clientId,
    required this.payload,
    required this.createdAtIso,
    this.attempts = 0,
  });

  PendingSportLifeActivity copyWith({int? attempts}) => PendingSportLifeActivity(
        clientId: clientId,
        payload: payload,
        createdAtIso: createdAtIso,
        attempts: attempts ?? this.attempts,
      );

  Map<String, dynamic> toJson() => {
        'client_id': clientId,
        'payload': payload,
        'created_at': createdAtIso,
        'attempts': attempts,
      };

  factory PendingSportLifeActivity.fromJson(Map<String, dynamic> json) =>
      PendingSportLifeActivity(
        clientId: json['client_id'] as String,
        payload: Map<String, dynamic>.from(json['payload'] as Map),
        createdAtIso: (json['created_at'] as String?) ??
            DateTime.now().toIso8601String(),
        attempts: (json['attempts'] as int?) ?? 0,
      );
}

class SportLifeSyncService {
  static const _storageKey = 'sportlife_pending_activities_v1';

  final Uri activitiesUri;
  final String? bearerToken;

  SportLifeSyncService({
    required String workerBaseUrl,
    this.bearerToken,
  }) : activitiesUri = Uri.parse(
          '${workerBaseUrl.replaceAll(RegExp(r'/+$'), '')}/activities',
        );

  Future<List<PendingSportLifeActivity>> getPendingActivities() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_storageKey);
    if (raw == null || raw.isEmpty) return [];

    final list = jsonDecode(raw) as List<dynamic>;
    return list
        .map((e) => PendingSportLifeActivity.fromJson(
              Map<String, dynamic>.from(e as Map),
            ))
        .toList();
  }

  Future<void> _savePendingActivities(
    List<PendingSportLifeActivity> items,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _storageKey,
      jsonEncode(items.map((e) => e.toJson()).toList()),
    );
  }

  Future<int> getPendingCount() async {
    final items = await getPendingActivities();
    return items.length;
  }

  /// Intenta subir la actividad; si falla la red o el servidor, la guarda en local.
  /// Devuelve `true` si se subió al momento o `false` si quedó pendiente en el móvil.
  Future<bool> saveOrSyncActivity(Map<String, dynamic> activityData) async {
    final clientId = (activityData['client_id'] as String?) ??
        'sl_${DateTime.now().microsecondsSinceEpoch}';

    final body = <String, dynamic>{
      ...activityData,
      'client_id': clientId,
    };

    if (await _postActivity(body)) {
      return true;
    }

    final current = await getPendingActivities();
    final alreadyExists = current.any((item) => item.clientId == clientId);
    if (!alreadyExists) {
      current.add(
        PendingSportLifeActivity(
          clientId: clientId,
          payload: body,
          createdAtIso: DateTime.now().toIso8601String(),
          attempts: 1,
        ),
      );
      await _savePendingActivities(current);
    }

    return false;
  }

  /// Reintenta subir todas las actividades guardadas en local.
  Future<SportLifeSyncReport> syncPending() async {
    final current = await getPendingActivities();
    if (current.isEmpty) {
      return const SportLifeSyncReport(syncedCount: 0, pendingCount: 0);
    }

    final remaining = <PendingSportLifeActivity>[];
    var synced = 0;

    for (final item in current) {
      final ok = await _postActivity(item.payload);
      if (ok) {
        synced++;
      } else {
        remaining.add(item.copyWith(attempts: item.attempts + 1));
      }
    }

    await _savePendingActivities(remaining);
    return SportLifeSyncReport(
      syncedCount: synced,
      pendingCount: remaining.length,
    );
  }

  Future<bool> _postActivity(Map<String, dynamic> payload) async {
    try {
      final headers = <String, String>{
        'Content-Type': 'application/json',
        if (bearerToken != null && bearerToken!.isNotEmpty)
          'Authorization': 'Bearer $bearerToken',
      };

      final response = await http
          .post(
            activitiesUri,
            headers: headers,
            body: jsonEncode(payload),
          )
          .timeout(const Duration(seconds: 10));

      return (response.statusCode >= 200 && response.statusCode < 300) ||
          response.statusCode == 409;
    } catch (_) {
      return false;
    }
  }
}

class SportLifeSyncReport {
  final int syncedCount;
  final int pendingCount;

  const SportLifeSyncReport({
    required this.syncedCount,
    required this.pendingCount,
  });
}