import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

class GpsPermissionResult {
  final bool granted;
  final bool serviceEnabled;
  final bool permanentlyDenied;
  final String? message;

  const GpsPermissionResult({
    required this.granted,
    required this.serviceEnabled,
    this.permanentlyDenied = false,
    this.message,
  });
}

class GpsTrackingService {
  static Future<GpsPermissionResult> ensureReady() async {
    final serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      return const GpsPermissionResult(
        granted: false,
        serviceEnabled: false,
        message: 'La ubicacion del dispositivo esta desactivada.',
      );
    }

    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }

    if (permission == LocationPermission.denied) {
      return const GpsPermissionResult(
        granted: false,
        serviceEnabled: true,
        message: 'Permiso de ubicacion denegado.',
      );
    }

    if (permission == LocationPermission.deniedForever) {
      return const GpsPermissionResult(
        granted: false,
        serviceEnabled: true,
        permanentlyDenied: true,
        message: 'Permiso de ubicacion denegado permanentemente. Abre los ajustes de la app.',
      );
    }

    return const GpsPermissionResult(
      granted: true,
      serviceEnabled: true,
    );
  }

  static Future<Position?> getCurrentPositionSafe() async {
    final ready = await ensureReady();
    if (!ready.granted) return null;

    return Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
      ),
    );
  }

  static Stream<Position> positionStream({
    LocationAccuracy accuracy = LocationAccuracy.bestForNavigation,
    int distanceFilterMeters = 5,
    String notificationTitle = 'Sport & Life',
    String notificationText = 'Navegación de ruta activa',
  }) {
    final LocationSettings settings;
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      settings = AndroidSettings(
        accuracy: accuracy,
        distanceFilter: distanceFilterMeters,
        intervalDuration: const Duration(seconds: 2),
        foregroundNotificationConfig: ForegroundNotificationConfig(
          notificationTitle: notificationTitle,
          notificationText: notificationText,
          enableWakeLock: true,
        ),
      );
    } else {
      settings = LocationSettings(
        accuracy: accuracy,
        distanceFilter: distanceFilterMeters,
      );
    }
    return Geolocator.getPositionStream(locationSettings: settings);
  }
}
