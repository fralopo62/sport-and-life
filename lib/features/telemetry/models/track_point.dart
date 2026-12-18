class TrackPoint {
  final double latitude;
  final double longitude;
  final double? elevationM;
  final double? smoothedElevationM;
  final double? speedKmh;
  final double? distanceKm;
  final double? gradePercentage;
  final int? heartRate;
  final DateTime? timestamp;

  const TrackPoint({
    required this.latitude,
    required this.longitude,
    this.elevationM,
    this.smoothedElevationM,
    this.speedKmh,
    this.distanceKm,
    this.gradePercentage,
    this.heartRate,
    this.timestamp,
  });

  factory TrackPoint.fromMap(Map<String, dynamic> map) {
    double? toDouble(dynamic v) {
      if (v == null) return null;
      if (v is num) return v.toDouble();
      return double.tryParse(v.toString());
    }

    int? toInt(dynamic v) {
      if (v == null) return null;
      if (v is int) return v;
      if (v is num) return v.toInt();
      return int.tryParse(v.toString());
    }

    DateTime? toDate(dynamic v) {
      if (v == null) return null;
      if (v is DateTime) return v;
      return DateTime.tryParse(v.toString());
    }

    final lat = toDouble(map['latitude'] ?? map['lat']) ?? 0.0;
    final lng = toDouble(map['longitude'] ?? map['lng'] ?? map['lon']) ?? 0.0;

    return TrackPoint(
      latitude: lat,
      longitude: lng,
      elevationM: toDouble(map['elevation_m'] ?? map['elevation'] ?? map['ele']),
      smoothedElevationM: toDouble(map['smoothed_elevation_m']),
      speedKmh: toDouble(map['speed_kmh'] ?? map['speed']),
      distanceKm: toDouble(map['distance_km'] ?? map['distance']),
      gradePercentage: toDouble(map['grade_percentage'] ?? map['grade']),
      heartRate: toInt(map['heart_rate'] ?? map['hr']),
      timestamp: toDate(map['timestamp'] ?? map['time']),
    );
  }

  TrackPoint copyWith({
    double? latitude,
    double? longitude,
    double? elevationM,
    double? smoothedElevationM,
    double? speedKmh,
    double? distanceKm,
    double? gradePercentage,
    int? heartRate,
    DateTime? timestamp,
  }) {
    return TrackPoint(
      latitude: latitude ?? this.latitude,
      longitude: longitude ?? this.longitude,
      elevationM: elevationM ?? this.elevationM,
      smoothedElevationM: smoothedElevationM ?? this.smoothedElevationM,
      speedKmh: speedKmh ?? this.speedKmh,
      distanceKm: distanceKm ?? this.distanceKm,
      gradePercentage: gradePercentage ?? this.gradePercentage,
      heartRate: heartRate ?? this.heartRate,
      timestamp: timestamp ?? this.timestamp,
    );
  }
}
