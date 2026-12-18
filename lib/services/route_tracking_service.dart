import 'dart:math' as math;

class RoutePoint {
  final double lat;
  final double lng;
  final double? elevationM;

  const RoutePoint({
    required this.lat,
    required this.lng,
    this.elevationM,
  });
}

class RouteTrackingStatus {
  final double distanceToTrackM;
  final bool isOffRoute;
  final RoutePoint nearestPoint;
  final RoutePoint rejoinTargetPoint;
  final double distanceToRejoinM;
  final double bearingToRejoinDeg;
  final double distanceTraveledM;
  final double distanceRemainingM;
  final double totalDistanceM;

  const RouteTrackingStatus({
    required this.distanceToTrackM,
    required this.isOffRoute,
    required this.nearestPoint,
    required this.rejoinTargetPoint,
    required this.distanceToRejoinM,
    required this.bearingToRejoinDeg,
    required this.distanceTraveledM,
    required this.distanceRemainingM,
    required this.totalDistanceM,
  });
}

class _TrackSegment {
  final int index;
  final RoutePoint start;
  final RoutePoint end;
  final double startCumDistanceM;
  final double lengthM;

  const _TrackSegment({
    required this.index,
    required this.start,
    required this.end,
    required this.startCumDistanceM,
    required this.lengthM,
  });
}

class RouteTrackingService {
  static const double _earthRadiusM = 6371000.0;

  static double distanceMeters(
    double lat1,
    double lng1,
    double lat2,
    double lng2,
  ) {
    final dLat = _degToRad(lat2 - lat1);
    final dLng = _degToRad(lng2 - lng1);
    final rLat1 = _degToRad(lat1);
    final rLat2 = _degToRad(lat2);

    final a = math.pow(math.sin(dLat / 2), 2) +
        math.cos(rLat1) * math.cos(rLat2) * math.pow(math.sin(dLng / 2), 2);
    final c = 2 * math.atan2(math.sqrt(a.toDouble()), math.sqrt(1 - a.toDouble()));
    return _earthRadiusM * c;
  }

  static double bearingDegrees(
    double lat1,
    double lng1,
    double lat2,
    double lng2,
  ) {
    final rLat1 = _degToRad(lat1);
    final rLat2 = _degToRad(lat2);
    final dLng = _degToRad(lng2 - lng1);

    final y = math.sin(dLng) * math.cos(rLat2);
    final x = math.cos(rLat1) * math.sin(rLat2) -
        math.sin(rLat1) * math.cos(rLat2) * math.cos(dLng);
    final brng = _radToDeg(math.atan2(y, x));
    return (brng + 360.0) % 360.0;
  }

  /// Devuelve angulo relativo en [-180, 180]: negativo = izquierda, positivo = derecha.
  static double relativeTurnDegrees(double currentHeadingDeg, double targetBearingDeg) {
    final diff = ((targetBearingDeg - currentHeadingDeg + 540.0) % 360.0) - 180.0;
    return diff;
  }

  static double totalTrackDistanceMeters(List<RoutePoint> track) {
    if (track.length.compareTo(2) < 0) return 0.0;
    double total = 0.0;
    for (int i = 0; i.compareTo(track.length - 1) < 0; i++) {
      total += distanceMeters(
        track[i].lat,
        track[i].lng,
        track[i + 1].lat,
        track[i + 1].lng,
      );
    }
    return total;
  }

  static RouteTrackingStatus evaluatePosition({
    required double currentLat,
    required double currentLng,
    required List<RoutePoint> track,
    double offRouteThresholdM = 35.0,
    double rejoinLookAheadM = 60.0,
    double? previousProgressM,
    double searchWindowBackM = 150.0,
    double searchWindowForwardM = 400.0,
  }) {
    if (track.isEmpty) {
      final fallback = RoutePoint(lat: currentLat, lng: currentLng);
      return RouteTrackingStatus(
        distanceToTrackM: 0.0,
        isOffRoute: false,
        nearestPoint: fallback,
        rejoinTargetPoint: fallback,
        distanceToRejoinM: 0.0,
        bearingToRejoinDeg: 0.0,
        distanceTraveledM: 0.0,
        distanceRemainingM: 0.0,
        totalDistanceM: 0.0,
      );
    }

    if (track.length == 1) {
      final single = track.first;
      final dSingle = distanceMeters(currentLat, currentLng, single.lat, single.lng);
      return RouteTrackingStatus(
        distanceToTrackM: dSingle,
        isOffRoute: dSingle.compareTo(offRouteThresholdM) == 1,
        nearestPoint: single,
        rejoinTargetPoint: single,
        distanceToRejoinM: dSingle,
        bearingToRejoinDeg: bearingDegrees(currentLat, currentLng, single.lat, single.lng),
        distanceTraveledM: 0.0,
        distanceRemainingM: 0.0,
        totalDistanceM: 0.0,
      );
    }

    final segments = _buildSegments(track);
    final totalDist = segments.last.startCumDistanceM + segments.last.lengthM;

    final bool hasWindow = previousProgressM != null && previousProgressM.isFinite;
    final double minSearchM = hasWindow ? math.max(0.0, previousProgressM - searchWindowBackM) : 0.0;
    final double maxSearchM = hasWindow ? math.min(totalDist, previousProgressM + searchWindowForwardM) : totalDist;

    double bestDistM = double.infinity;
    RoutePoint bestPoint = track.first;
    double bestProgressM = 0.0;

    for (final seg in segments) {
      final segEndM = seg.startCumDistanceM + seg.lengthM;
      final bool inWindow = !hasWindow || (segEndM.compareTo(minSearchM) >= 0 && seg.startCumDistanceM.compareTo(maxSearchM) <= 0);
      if (!inWindow) continue;

      final proj = _closestPointOnSegment(
        lat: currentLat,
        lng: currentLng,
        a: seg.start,
        b: seg.end,
      );
      final d = distanceMeters(currentLat, currentLng, proj.point.lat, proj.point.lng);
      if (d.compareTo(bestDistM) < 0) {
        bestDistM = d;
        bestPoint = proj.point;
        bestProgressM = seg.startCumDistanceM + (seg.lengthM * proj.t);
      }
    }

    // Si dentro de la ventana no habia segmentos o estamos muy lejos, fallback a todo el track
    if (bestDistM.isInfinite) {
      for (final seg in segments) {
        final proj = _closestPointOnSegment(
          lat: currentLat,
          lng: currentLng,
          a: seg.start,
          b: seg.end,
        );
        final d = distanceMeters(currentLat, currentLng, proj.point.lat, proj.point.lng);
        if (d.compareTo(bestDistM) < 0) {
          bestDistM = d;
          bestPoint = proj.point;
          bestProgressM = seg.startCumDistanceM + (seg.lengthM * proj.t);
        }
      }
    }

    final targetProgressM = math.min(totalDist, bestProgressM + rejoinLookAheadM);
    final rejoinPoint = _pointAtDistance(segments, targetProgressM) ?? bestPoint;
    final distToRejoinM = distanceMeters(
      currentLat,
      currentLng,
      rejoinPoint.lat,
      rejoinPoint.lng,
    );
    final bearingToRejoinDeg = bearingDegrees(
      currentLat,
      currentLng,
      rejoinPoint.lat,
      rejoinPoint.lng,
    );

    final clampedTraveled = bestProgressM.clamp(0.0, totalDist);
    final remaining = math.max(0.0, totalDist - clampedTraveled);

    return RouteTrackingStatus(
      distanceToTrackM: bestDistM,
      isOffRoute: bestDistM.compareTo(offRouteThresholdM) == 1,
      nearestPoint: bestPoint,
      rejoinTargetPoint: rejoinPoint,
      distanceToRejoinM: distToRejoinM,
      bearingToRejoinDeg: bearingToRejoinDeg,
      distanceTraveledM: clampedTraveled,
      distanceRemainingM: remaining,
      totalDistanceM: totalDist,
    );
  }

  static List<_TrackSegment> _buildSegments(List<RoutePoint> track) {
    final result = <_TrackSegment>[];
    double cum = 0.0;
    for (int i = 0; i.compareTo(track.length - 1) < 0; i++) {
      final a = track[i];
      final b = track[i + 1];
      final len = distanceMeters(a.lat, a.lng, b.lat, b.lng);
      result.add(_TrackSegment(
        index: i,
        start: a,
        end: b,
        startCumDistanceM: cum,
        lengthM: len,
      ));
      cum += len;
    }
    return result;
  }

  static _SegmentProjection _closestPointOnSegment({
    required double lat,
    required double lng,
    required RoutePoint a,
    required RoutePoint b,
  }) {
    final cosLat = math.cos(_degToRad(lat));
    final ax = a.lng * cosLat;
    final ay = a.lat;
    final bx = b.lng * cosLat;
    final by = b.lat;
    final px = lng * cosLat;
    final py = lat;

    final dx = bx - ax;
    final dy = by - ay;
    final lenSq = dx * dx + dy * dy;
    if (lenSq == 0.0) {
      return _SegmentProjection(point: a, t: 0.0);
    }

    final rawT = ((px - ax) * dx + (py - ay) * dy) / lenSq;
    final t = rawT.clamp(0.0, 1.0);
    final projLat = a.lat + (b.lat - a.lat) * t;
    final projLng = a.lng + (b.lng - a.lng) * t;
    return _SegmentProjection(
      point: RoutePoint(lat: projLat, lng: projLng),
      t: t,
    );
  }

  static RoutePoint? _pointAtDistance(
    List<_TrackSegment> segments,
    double targetDistanceM,
  ) {
    if (segments.isEmpty) return null;
    for (final seg in segments) {
      final segEndDist = seg.startCumDistanceM + seg.lengthM;
      if (targetDistanceM.compareTo(segEndDist) <= 0) {
        if (seg.lengthM == 0.0) return seg.start;
        final ratio = ((targetDistanceM - seg.startCumDistanceM) / seg.lengthM)
            .clamp(0.0, 1.0);
        return RoutePoint(
          lat: seg.start.lat + (seg.end.lat - seg.start.lat) * ratio,
          lng: seg.start.lng + (seg.end.lng - seg.start.lng) * ratio,
        );
      }
    }
    return segments.last.end;
  }

  static double _degToRad(double deg) => deg * (math.pi / 180.0);
  static double _radToDeg(double rad) => rad * (180.0 / math.pi);
}

class _SegmentProjection {
  final RoutePoint point;
  final double t;

  const _SegmentProjection({
    required this.point,
    required this.t,
  });
}