import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class SharedFileService {
  static const MethodChannel _channel =
      MethodChannel('com.francisco.sportandlife/shared_file');
  static const MethodChannel _legacyChannel =
      MethodChannel('com.francisco.sportandlife/shared_file');

  static void init({required void Function(String filePath) onFileReceived}) {
    Future<void> handleMethodCall(MethodCall call) async {
      if (call.method == 'onSharedFileReceived') {
        final String? path = call.arguments as String?;
        if (path != null && path.trim().isNotEmpty) {
          final cleanPath = path.trim();
          debugPrint('Archivo compartido recibido (app abierta): $cleanPath');
          onFileReceived(cleanPath);
        }
      }
    }

    _channel.setMethodCallHandler(handleMethodCall);
    _legacyChannel.setMethodCallHandler(handleMethodCall);

    unawaited(
      _channel.invokeMethod<String>('getInitialSharedFile').then<void>((path) async {
        if (path != null && path.trim().isNotEmpty) {
          final cleanPath = path.trim();
          debugPrint('Archivo compartido recibido (arranque): $cleanPath');
          onFileReceived(cleanPath);
          return;
        }

        final String? legacyPath =
            await _legacyChannel.invokeMethod<String>('getInitialSharedFile');
        if (legacyPath != null && legacyPath.trim().isNotEmpty) {
          final cleanPath = legacyPath.trim();
          debugPrint(
            'Archivo compartido recibido en canal legado (arranque): $cleanPath',
          );
          onFileReceived(cleanPath);
        }
      }).catchError((Object e) {
        debugPrint('Error leyendo archivo inicial compartido: $e');
      }),
    );
  }
}
