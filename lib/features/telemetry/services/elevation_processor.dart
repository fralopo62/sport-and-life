import 'dart:math' as math;

import '../../../services/gpx_fit_importer.dart';
import '../../../services/route_tracking_service.dart';

/// Límites calculados para el eje Y de altitud.
class ElevationAxisBounds {
  const ElevationAxisBounds({
    required this.minY,
    required this.maxY,
    required this.stepY,
  });

  final double minY;
  final double maxY;
  final double stepY;
}

/// Procesador de series de altitud y cálculo de rangos para gráficos de relieve.
class ElevationProcessor {
  const ElevationProcessor();

  /// Suavizado adaptativo de altitud según distancia total y densidad de puntos.
  List<double?> smoothElevationSeries(
    List<double?> rawElevations, {
    double distanceKm = 0.0,
  }) {
    if (rawElevations.isEmpty) return const [];
    if (rawElevations.every((e) => e == null || !e.isFinite)) {
      return List<double?>.from(rawElevations);
    }

    final despiked = _despikeElevation(rawElevations);
    final filled = _interpolateNulls(despiked);
    final safeDistKm = distanceKm > 0
        ? distanceKm
        : math.max(filled.length * 0.01, 0.25);

    // Ventana proporcional a la distancia total con límites controlados
    final targetSpanKm = (safeDistKm * 0.04).clamp(0.18, 2.2);
    final avgStepKm =
        math.max(safeDistKm / math.max(filled.length - 1, 1), 0.001);
    final halfWindow = (targetSpanKm / avgStepKm).round().clamp(3, 65);

    final result = List<double?>.filled(filled.length, null);
    for (int i = 0; i < filled.length; i++) {
      if (rawElevations[i] == null || !rawElevations[i]!.isFinite) {
        result[i] = null;
        continue;
      }

      final start = math.max(0, i - halfWindow);
      final end = math.min(filled.length - 1, i + halfWindow);

      double weightedSum = 0.0;
      double weightTotal = 0.0;

      for (int j = start; j <= end; j++) {
        final w = 1.0 / ((j - i).abs() + 1);
        weightedSum += filled[j] * w;
        weightTotal += w;
      }

      result[i] = weightTotal > 0 ? (weightedSum / weightTotal) : filled[i];
    }

    return result;
  }

  /// Devuelve nuevos RoutePoint con `elevationM` suavizado.
  List<RoutePoint> buildAdaptiveRoutePoints(
    List<RoutePoint> points, {
    double distanceKm = 0.0,
  }) {
    if (points.isEmpty) return const [];
    final smoothed = smoothElevationSeries(
      points.map((p) => p.elevationM).toList(),
      distanceKm: distanceKm,
    );
    return [
      for (int i = 0; i < points.length; i++)
        RoutePoint(
          lat: points[i].lat,
          lng: points[i].lng,
          elevationM: smoothed[i] ?? points[i].elevationM,
        ),
    ];
  }

  /// Devuelve nuevos TrackPointData con `altitude` suavizada manteniendo el resto de campos.
  List<TrackPointData> buildAdaptiveTrackPointData(
    List<TrackPointData> points, {
    double distanceKm = 0.0,
  }) {
    if (points.isEmpty) return const [];
    final smoothed = smoothElevationSeries(
      points.map((p) => p.altitude).toList(),
      distanceKm: distanceKm,
    );
    return [
      for (int i = 0; i < points.length; i++)
        TrackPointData(
          lat: points[i].lat,
          lon: points[i].lon,
          altitude: smoothed[i] ?? points[i].altitude,
          distanceM: points[i].distanceM,
          speedMs: points[i].speedMs,
          heartRate: points[i].heartRate,
          cadence: points[i].cadence,
          timestamp: points[i].timestamp,
        ),
    ];
  }

  /// Calcula límites automáticos del eje Y de altitud sin aplastar rutas bajas ni recortar picos.
  ElevationAxisBounds computeElevationAxisBounds(List<double?> elevations) {
    double? minVal;
    double? maxVal;

    for (final v in elevations) {
      if (v != null && v.isFinite) {
        minVal = minVal == null ? v : math.min(minVal, v);
        maxVal = maxVal == null ? v : math.max(maxVal, v);
      }
    }

    if (minVal == null || maxVal == null) {
      return const ElevationAxisBounds(minY: 0.0, maxY: 50.0, stepY: 10.0);
    }

    final span = math.max(maxVal - minVal, 5.0);
    final pad = math.max(2.0, span * 0.15);
    final rawMin = math.max(0.0, minVal - pad);
    final rawMax = maxVal + pad;
    final step = _niceElevationStep((rawMax - rawMin) / 4.0);

    final minY = (rawMin / step).floor() * step;
    final maxY =
        ((rawMax / step).ceil() * step).clamp(minY + step, double.infinity);

    return ElevationAxisBounds(minY: minY, maxY: maxY, stepY: step);
  }

  List<double?> _despikeElevation(List<double?> raw) {
    if (raw.length < 3) return List<double?>.from(raw);
    final out = List<double?>.from(raw);

    for (int i = 1; i < raw.length - 1; i++) {
      final prev = raw[i - 1];
      final curr = raw[i];
      final next = raw[i + 1];
      if (prev == null || curr == null || next == null) continue;
      if (!prev.isFinite || !curr.isFinite || !next.isFinite) continue;

      final neighborAvg = (prev + next) * 0.5;
      if ((curr - neighborAvg).abs() > 4.5 && (prev - next).abs() < 6.0) {
        out[i] = neighborAvg;
      }
    }

    return out;
  }

  List<double> _interpolateNulls(List<double?> values) {
    final out = List<double>.filled(values.length, 0.0);
    int? firstValid;
    for (int i = 0; i < values.length; i++) {
      final v = values[i];
      if (v != null && v.isFinite) {
        firstValid = i;
        break;
      }
    }

    if (firstValid == null) return out;

    for (int i = 0; i < firstValid; i++) {
      out[i] = values[firstValid]!;
    }
    out[firstValid] = values[firstValid]!;

    int lastValid = firstValid;
    for (int i = firstValid + 1; i < values.length; i++) {
      final v = values[i];
      if (v != null && v.isFinite) {
        final gap = i - lastValid;
        if (gap > 1) {
          final startVal = values[lastValid]!;
          for (int k = 1; k < gap; k++) {
            out[lastValid + k] = startVal + ((v - startVal) * k) / gap;
          }
        }
        out[i] = v;
        lastValid = i;
      }
    }

    for (int i = lastValid + 1; i < values.length; i++) {
      out[i] = values[lastValid]!;
    }

    return out;
  }

  double _niceElevationStep(double approxStep) {
    if (approxStep <= 0 || !approxStep.isFinite) return 10.0;
    const candidates = <double>[
      2.0,
      5.0,
      10.0,
      20.0,
      25.0,
      50.0,
      100.0,
      200.0,
      500.0,
    ];
    for (final c in candidates) {
      if (approxStep <= c) return c;
    }
    return (approxStep / 100.0).ceil() * 100.0;
  }
}
