import 'package:flutter/material.dart';
import '../main.dart';

class ActivityDetailMetrics extends StatelessWidget {
  final Map activity;

  const ActivityDetailMetrics({
    super.key,
    required this.activity,
  });

  double _toDouble(dynamic value, {double fallback = 0.0}) {
    if (value == null) return fallback;
    if (value is num) {
      return value.isFinite ? value.toDouble() : fallback;
    }
    final parsed = double.tryParse(value.toString().replaceAll(',', '.').trim());
    return (parsed != null && parsed.isFinite) ? parsed : fallback;
  }

  int _toInt(dynamic value, {int fallback = 0}) {
    if (value == null) return fallback;
    if (value is int) return value;
    if (value is num) return value.isFinite ? value.round() : fallback;
    final parsed = int.tryParse(value.toString().trim());
    if (parsed != null) return parsed;
    final asDouble =
        double.tryParse(value.toString().replaceAll(',', '.').trim());
    return (asDouble != null && asDouble.isFinite)
        ? asDouble.round()
        : fallback;
  }

  String _formatPaceSecondsPerKm(double secondsPerKm) {
    if (!secondsPerKm.isFinite || secondsPerKm <= 0) {
      return "0'00\"";
    }
    int totalSeconds = secondsPerKm.round();
    if (totalSeconds < 0) totalSeconds = 0;
    final int paceMins = totalSeconds ~/ 60;
    final int paceSecs = totalSeconds % 60;
    return "$paceMins'${paceSecs.toString().padLeft(2, '0')}\"";
  }

  String _getFormattedDate(Map act, AppStrings strings) {
    try {
      final rawDate = act['start_time']?.toString().trim() ?? '';
      if (rawDate.isEmpty) {
        return strings.isGerman ? 'Unbekannt' : 'Desconocida';
      }
      final dt = DateTime.parse(rawDate).toLocal();
      const esMonths = [
        'ene',
        'feb',
        'mar',
        'abr',
        'may',
        'jun',
        'jul',
        'ago',
        'sep',
        'oct',
        'nov',
        'dic'
      ];
      const deMonths = [
        'Jan',
        'Feb',
        'Mär',
        'Apr',
        'Mai',
        'Jun',
        'Jul',
        'Aug',
        'Sep',
        'Okt',
        'Nov',
        'Dez'
      ];
      final day = dt.day.toString().padLeft(2, '0');
      final month = strings.isGerman
          ? deMonths[dt.month - 1]
          : esMonths[dt.month - 1];
      final year = dt.year;
      final hour = dt.hour.toString().padLeft(2, '0');
      final minute = dt.minute.toString().padLeft(2, '0');
      return strings.isGerman
          ? '$day. $month $year, $hour:$minute'
          : '$day $month $year, $hour:$minute';
    } catch (_) {
      return strings.recentDate;
    }
  }

  String _getStartTemperature(Map act) {
    final dbTemp = act['start_temperature'];
    if (dbTemp != null) {
      final parsedTemp =
          double.tryParse(dbTemp.toString().replaceAll(',', '.').trim());
      if (parsedTemp != null && parsedTemp.isFinite) {
        return '${parsedTemp.toStringAsFixed(1)} \u00B0C';
      }
    }

    final String title = act['title']?.toString() ?? '';
    final bracketMatch =
        RegExp(r'\[([^\[\]]*?(?:\u00B0C|Â°C))\]').firstMatch(title);
    if (bracketMatch != null) {
      final rawTag = bracketMatch.group(1)?.trim() ?? '';
      if (rawTag.isNotEmpty) {
        return rawTag.replaceAll('Â°C', '\u00B0C');
      }
    }

    return '--';
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    final bool isDe = strings.isGerman;

    final double distanceKm = activity['distance_km'] != null
        ? _toDouble(activity['distance_km'])
        : _toDouble(activity['distance_m']) / 1000.0;
    final double rawAvgSpeed = _toDouble(activity['avg_speed_kmh']);

    final double ascentM = _toDouble(
      activity['ascent_m'] ?? activity['elevation_gain_m'],
    );
    final double maxAltitude = _toDouble(activity['max_altitude_m']);
    final double maxSpeed = _toDouble(activity['max_speed_kmh']);
    final double maxGrade = _toDouble(activity['max_grade_percentage']);

    final int storedMovingSeconds = _toInt(activity['moving_seconds']);
    final int effectiveMovingSeconds = storedMovingSeconds > 0
        ? storedMovingSeconds
        : (rawAvgSpeed > 0 && distanceKm > 0
            ? ((distanceKm / rawAvgSpeed) * 3600.0).round()
            : 0);

    final int movingMinutes =
        effectiveMovingSeconds > 0 ? (effectiveMovingSeconds / 60).round() : 0;
    final int hoursDisplay = movingMinutes ~/ 60;
    final int minsDisplay = movingMinutes % 60;
    final String movingTimeFormatted = hoursDisplay > 0
        ? '${hoursDisplay}h ${minsDisplay}m'
        : '${minsDisplay}m';

    final int storedTotalSeconds = activity['total_seconds'] != null
        ? _toInt(activity['total_seconds'])
        : effectiveMovingSeconds;
    final int totalHrs = storedTotalSeconds ~/ 3600;
    final int totalMins = (storedTotalSeconds % 3600) ~/ 60;
    final String totalTimeFormatted =
        totalHrs > 0 ? '${totalHrs}h ${totalMins}m' : '${totalMins}m';

    final double effectiveAvgSpeed =
        (effectiveMovingSeconds > 0 && distanceKm > 0)
            ? (distanceKm / (effectiveMovingSeconds / 3600.0))
            : rawAvgSpeed;

    final String paceFormatted =
        (effectiveMovingSeconds > 0 && distanceKm > 0)
            ? _formatPaceSecondsPerKm(effectiveMovingSeconds / distanceKm)
            : (effectiveAvgSpeed > 0
                ? _formatPaceSecondsPerKm(3600.0 / effectiveAvgSpeed)
                : "0'00\"");

    final int estimatedCalories = (distanceKm * 35).round();
    final String tempAtStart = _getStartTemperature(activity);
    final String formattedDate = _getFormattedDate(activity, strings);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          isDe
              ? 'Aktivitätsdaten im Überblick'
              : 'Panel de Métricas de la Actividad',
          style: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.bold,
            color: Colors.white,
          ),
        ),
        const SizedBox(height: 12),
        GridView.count(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          crossAxisCount: 2,
          childAspectRatio: 2.2,
          crossAxisSpacing: 10,
          mainAxisSpacing: 10,
          children: [
            _buildMetricTile(
              isDe ? 'Datum & Uhrzeit' : 'Fecha y Hora',
              formattedDate,
              Icons.calendar_today,
              Colors.cyan,
            ),
            _buildMetricTile(
              strings.distance,
              '${distanceKm.toStringAsFixed(2)} km',
              Icons.straighten,
              Colors.orangeAccent,
            ),
            _buildMetricTile(
              isDe ? 'Bewegungszeit' : 'Tiempo Movimiento',
              movingTimeFormatted,
              Icons.timer,
              Colors.blueAccent,
            ),
            _buildMetricTile(
              isDe ? 'Gesamtzeit' : 'Tiempo Total',
              totalTimeFormatted,
              Icons.hourglass_full,
              Colors.indigoAccent,
            ),
            _buildMetricTile(
              strings.statAvgSpeed,
              '${effectiveAvgSpeed.toStringAsFixed(1)} km/h',
              Icons.speed,
              Colors.greenAccent,
            ),
            _buildMetricTile(
              isDe ? 'Höchsttempo' : 'Velocidad Máxima',
              '${maxSpeed.toStringAsFixed(1)} km/h',
              Icons.bolt,
              Colors.amber,
            ),
            _buildMetricTile(
              isDe ? 'Durchschnittstempo/km' : 'Ritmo Medio',
              '$paceFormatted /km',
              Icons.directions_walk,
              Colors.purpleAccent,
            ),
            _buildMetricTile(
              isDe ? 'Anstieg' : 'Desnivel Positivo',
              '${ascentM.toStringAsFixed(0)} m',
              Icons.terrain,
              Colors.tealAccent,
            ),
            _buildMetricTile(
              isDe ? 'Max. Steigung' : 'Inclinación Máx.',
              '${maxGrade.toStringAsFixed(1)} %',
              Icons.trending_up,
              Colors.pinkAccent,
            ),
            _buildMetricTile(
              isDe ? 'Max. Höhe' : 'Altitud Máxima',
              '${maxAltitude.toStringAsFixed(0)} m',
              Icons.landscape,
              Colors.cyanAccent,
            ),
            _buildMetricTile(
              isDe ? 'Kalorien ca.' : 'Calorías Est.',
              '$estimatedCalories kcal',
              Icons.local_fire_department,
              Colors.redAccent,
            ),
            _buildMetricTile(
              isDe ? 'Starttemperatur' : 'Temp. de Inicio',
              tempAtStart,
              Icons.thermostat,
              Colors.deepOrangeAccent,
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildMetricTile(
      String label, String value, IconData icon, Color color) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF1A1D24),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: color, size: 20),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  label,
                  style: const TextStyle(fontSize: 10, color: Colors.grey),
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}