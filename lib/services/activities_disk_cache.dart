import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

class ActivitiesDiskCache {
  static Future<File> _cacheFile(String scopeKey) async {
    final dir = await getApplicationDocumentsDirectory();
    final safeKey = scopeKey.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    return File('${dir.path}/neon_activities_$safeKey.json');
  }

  static Future<List<dynamic>?> read(String scopeKey) async {
    try {
      final file = await _cacheFile(scopeKey);
      if (!await file.exists()) return null;
      final raw = await file.readAsString();
      if (raw.trim().isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic> && decoded['items'] is List) {
        return List<dynamic>.from(decoded['items'] as List);
      }
      if (decoded is List) {
        return List<dynamic>.from(decoded);
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  static Future<void> write(String scopeKey, List<dynamic> items) async {
    try {
      final file = await _cacheFile(scopeKey);
      final payload = jsonEncode({
        'saved_at': DateTime.now().toIso8601String(),
        'items': items,
      });
      await file.writeAsString(payload, flush: true);
    } catch (_) {
      // Ignorar fallos de escritura en disco para no bloquear el flujo principal
    }
  }

  static Future<void> clear(String scopeKey) async {
    try {
      final file = await _cacheFile(scopeKey);
      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {}
  }
}
