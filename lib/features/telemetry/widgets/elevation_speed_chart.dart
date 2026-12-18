import 'dart:math' as math;
import 'package:flutter/material.dart';

import '../../../services/route_tracking_service.dart';
import '../services/elevation_processor.dart';

enum ElevationChartMode {
  elevation,
  speed,
}

/// Elemento de serie unificado para gráficas de altitud y velocidad.
class TelemetrySeriesItem {
  const TelemetrySeriesItem({
    required this.distanceKm,
    this.elevationM,
    this.speedKmh,
  });

  final double distanceKm;
  final double? elevationM;
  final double? speedKmh;
}

/// Gráfico sincronizado de altitud y velocidad con suavizado adaptativo por distancia.
class ElevationSpeedChart extends StatefulWidget {
  const ElevationSpeedChart({
    super.key,
    required this.items,
    required this.mode,
    this.height = 175,
    this.isGerman = false,
    this.selectedIndex,
    this.onSelectIndex,
  });

  final List<TelemetrySeriesItem> items;
  final ElevationChartMode mode;
  final double height;
  final bool isGerman;
  final int? selectedIndex;
  final ValueChanged<int?>? onSelectIndex;

  factory ElevationSpeedChart.fromRoutePoints(
    List<RoutePoint> points, {
    Key? key,
    ElevationChartMode mode = ElevationChartMode.elevation,
    double height = 175,
    bool isGerman = false,
    int? selectedIndex,
    ValueChanged<int?>? onSelectIndex,
  }) {
    final items = <TelemetrySeriesItem>[];
    double cumKm = 0.0;
    for (int i = 0; i < points.length; i++) {
      if (i > 0) {
        cumKm += _haversineKm(
          points[i - 1].lat,
          points[i - 1].lng,
          points[i].lat,
          points[i].lng,
        );
      }
      items.add(
        TelemetrySeriesItem(
          distanceKm: cumKm,
          elevationM: points[i].elevationM,
        ),
      );
    }
    return ElevationSpeedChart(
      key: key,
      items: items,
      mode: mode,
      height: height,
      isGerman: isGerman,
      selectedIndex: selectedIndex,
      onSelectIndex: onSelectIndex,
    );
  }

  static double _haversineKm(
    double lat1,
    double lon1,
    double lat2,
    double lon2,
  ) {
    const r = 6371.0;
    final dLat = _degToRad(lat2 - lat1);
    final dLon = _degToRad(lon2 - lon1);
    final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(_degToRad(lat1)) *
            math.cos(_degToRad(lat2)) *
            math.sin(dLon / 2) *
            math.sin(dLon / 2);
    return 2 * r * math.atan2(math.sqrt(a), math.sqrt(1 - a));
  }

  static double _degToRad(double deg) => deg * (math.pi / 180.0);

  @override
  State<ElevationSpeedChart> createState() => _ElevationSpeedChartState();
}

class _ElevationSpeedChartState extends State<ElevationSpeedChart> {
  final ElevationProcessor _processor = const ElevationProcessor();

  List<double?> _smoothedElevations = const [];
  ElevationAxisBounds _elevBounds =
      const ElevationAxisBounds(minY: 0.0, maxY: 50.0, stepY: 10.0);

  List<double?> _smoothedSpeeds = const [];
  double _minSpeed = 0.0;
  double _maxSpeed = 10.0;
  double _stepSpeed = 2.0;

  int? _localSelectedIndex;

  int? get _activeIndex => widget.selectedIndex ?? _localSelectedIndex;

  List<double?> _despikeSpeed(List<double?> raw) {
    if (raw.length < 3) return List<double?>.from(raw);
    final out = List<double?>.from(raw);
    for (int i = 1; i < raw.length - 1; i++) {
      final prev = raw[i - 1];
      final curr = raw[i];
      final next = raw[i + 1];
      if (prev == null || curr == null || next == null) continue;
      if (!prev.isFinite || !curr.isFinite || !next.isFinite) continue;
      final neighborAvg = (prev + next) * 0.5;
      if ((curr - neighborAvg).abs() > 3.0 && (prev - next).abs() < 4.5) {
        out[i] = neighborAvg;
      }
    }
    return out;
  }

  List<double?> _triangularPass(List<double?> src, int halfWin) {
    if (src.isEmpty || halfWin <= 0) return List<double?>.from(src);
    final out = List<double?>.filled(src.length, null);

    for (int i = 0; i < src.length; i++) {
      if (src[i] == null || !src[i]!.isFinite) {
        out[i] = null;
        continue;
      }

      double sumW = 0.0;
      double sumVal = 0.0;
      final start = math.max(0, i - halfWin);
      final end = math.min(src.length - 1, i + halfWin);

      for (int j = start; j <= end; j++) {
        final v = src[j];
        if (v == null || !v.isFinite) continue;
        final w = (halfWin + 1 - (j - i).abs()).toDouble();
        sumW += w;
        sumVal += v * w;
      }

      out[i] = sumW > 0 ? (sumVal / sumW) : src[i];
    }

    return out;
  }

  List<double?> _adaptiveSmooth(
    List<double?> raw, {
    required bool isSpeed,
    required double distanceKm,
  }) {
    if (raw.length < 3) return List<double?>.from(raw);
    final sanitized = raw.map((v) {
      if (v == null || !v.isFinite) return null;
      if (isSpeed && (v < 0 || v > 110)) return null;
      return v;
    }).toList();

    final cleanInput = isSpeed ? _despikeSpeed(sanitized) : sanitized;
    final safeDistKm = distanceKm > 0
        ? distanceKm
        : math.max(cleanInput.length * 0.01, 0.25);

    final spanKm = isSpeed
        ? (safeDistKm * 0.075).clamp(0.25, 3.5)
        : (safeDistKm * 0.03).clamp(0.14, 1.5);

    final avgStepKm =
        math.max(safeDistKm / math.max(cleanInput.length - 1, 1), 0.001);
    final win1 = (spanKm / avgStepKm).round().clamp(3, 60);
    final win2 = math.max(2, (win1 * 0.65).round());

    final p1 = _triangularPass(cleanInput, win1);
    return _triangularPass(p1, win2);
  }

  @override
  void initState() {
    super.initState();
    _recomputeSeries();
  }

  @override
  void didUpdateWidget(covariant ElevationSpeedChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.items != widget.items || oldWidget.mode != widget.mode) {
      _localSelectedIndex = null;
      _recomputeSeries();
    }
  }

  void _recomputeSeries() {
    final totalKm = widget.items.isNotEmpty ? widget.items.last.distanceKm : 0.0;

    final rawElevs = widget.items.map((e) => e.elevationM).toList();
    final baseElevs =
        _processor.smoothElevationSeries(rawElevs, distanceKm: totalKm);
    _smoothedElevations =
        _adaptiveSmooth(baseElevs, isSpeed: false, distanceKm: totalKm);
    _elevBounds = _processor.computeElevationAxisBounds(_smoothedElevations);

    final rawSpeeds = widget.items.map((e) => e.speedKmh).toList();
    _smoothedSpeeds =
        _adaptiveSmooth(rawSpeeds, isSpeed: true, distanceKm: totalKm);

    double? minSpd;
    double? maxSpd;
    for (final v in _smoothedSpeeds) {
      if (v != null && v.isFinite && v >= 0) {
        minSpd = minSpd == null ? v : math.min(minSpd, v);
        maxSpd = maxSpd == null ? v : math.max(maxSpd, v);
      }
    }

    if (minSpd == null || maxSpd == null) {
      _minSpeed = 0.0;
      _maxSpeed = 10.0;
      _stepSpeed = 2.0;
    } else {
      final spdSpan = math.max(maxSpd - minSpd, 1.0);
      final spdPad = math.max(0.4, spdSpan * 0.15);
      final rawMinSpd = math.max(0.0, minSpd - spdPad);
      final rawMaxSpd = maxSpd + spdPad;
      final step = _niceSpeedStep((rawMaxSpd - rawMinSpd) / 4.0);
      _minSpeed = (rawMinSpd / step).floor() * step;
      _maxSpeed = ((rawMaxSpd / step).ceil() * step)
          .clamp(_minSpeed + step, double.infinity);
      _stepSpeed = step;
    }
  }

  void _handlePointer(Offset localPosition, Size size) {
    if (widget.items.isEmpty || widget.onSelectIndex == null) return;
    const leftPad = 46.0;
    const rightPad = 12.0;
    final plotW = math.max(size.width - leftPad - rightPad, 1.0);
    final relX = (localPosition.dx - leftPad).clamp(0.0, plotW);
    final ratio = relX / plotW;
    final idx = (ratio * (widget.items.length - 1))
        .round()
        .clamp(0, widget.items.length - 1);

    setState(() => _localSelectedIndex = idx);
    widget.onSelectIndex!(idx);
  }

  void _clearPointer() {
    setState(() => _localSelectedIndex = null);
    widget.onSelectIndex?.call(null);
  }

  String _titleText() {
    if (widget.mode == ElevationChartMode.elevation) {
      return widget.isGerman ? 'Höhe und Relief' : 'Altitud y Relieve';
    }
    return widget.isGerman ? 'Geschwindigkeit (km/h)' : 'Velocidad (km/h)';
  }

  String _activeValueText() {
    final idx = _activeIndex;
    if (idx == null || idx < 0 || idx >= widget.items.length) return '';
    final item = widget.items[idx];
    final distStr = '${item.distanceKm.toStringAsFixed(1)} km';

    if (widget.mode == ElevationChartMode.elevation) {
      final val = idx < _smoothedElevations.length
          ? (_smoothedElevations[idx] ?? item.elevationM)
          : item.elevationM;
      final valStr = val != null && val.isFinite ? '${val.round()} m' : '--';
      return '$distStr · $valStr';
    } else {
      final val = idx < _smoothedSpeeds.length
          ? (_smoothedSpeeds[idx] ?? item.speedKmh)
          : item.speedKmh;
      final valStr =
          val != null && val.isFinite ? '${val.toStringAsFixed(1)} km/h' : '--';
      return '$distStr · $valStr';
    }
  }

  @override
  Widget build(BuildContext context) {
    final isElevation = widget.mode == ElevationChartMode.elevation;
    final accentColor =
        isElevation ? const Color(0xFFFF6D00) : const Color(0xFFE91E63);
    final fillColor = isElevation
        ? const Color(0xFFFF6D00).withValues(alpha: 0.38)
        : const Color(0xFFE91E63).withValues(alpha: 0.32);

    final activeText = _activeValueText();

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
      decoration: BoxDecoration(
        color: const Color(0xFF1A1A1A),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: accentColor,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                _titleText(),
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const Spacer(),
              if (activeText.isNotEmpty)
                Text(
                  activeText,
                  style: TextStyle(
                    color: accentColor,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          LayoutBuilder(
            builder: (context, constraints) {
              final chartSize = Size(constraints.maxWidth, widget.height);
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onPanDown: (d) => _handlePointer(d.localPosition, chartSize),
                onPanUpdate: (d) => _handlePointer(d.localPosition, chartSize),
                onPanEnd: (_) => _clearPointer(),
                onPanCancel: _clearPointer,
                onTapDown: (d) => _handlePointer(d.localPosition, chartSize),
                onTapUp: (_) => _clearPointer(),
                child: SizedBox(
                  width: chartSize.width,
                  height: chartSize.height,
                  child: CustomPaint(
                    painter: _SingleSeriesChartPainter(
                      items: widget.items,
                      values: isElevation ? _smoothedElevations : _smoothedSpeeds,
                      minY: isElevation ? _elevBounds.minY : _minSpeed,
                      maxY: isElevation ? _elevBounds.maxY : _maxSpeed,
                      stepY: isElevation ? _elevBounds.stepY : _stepSpeed,
                      unitSuffix: isElevation ? ' m' : ' km/h',
                      decimals: isElevation ? 0 : 0,
                      lineColor: accentColor,
                      fillColor: fillColor,
                      selectedIndex: _activeIndex,
                    ),
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  double _niceSpeedStep(double approxStep) {
    if (approxStep <= 0 || !approxStep.isFinite) return 5.0;
    const candidates = <double>[1.0, 2.0, 5.0, 10.0, 15.0, 20.0, 25.0];
    for (final c in candidates) {
      if (approxStep <= c) return c;
    }
    return (approxStep / 5.0).ceil() * 5.0;
  }
}

class _SingleSeriesChartPainter extends CustomPainter {
  _SingleSeriesChartPainter({
    required this.items,
    required this.values,
    required this.minY,
    required this.maxY,
    required this.stepY,
    required this.unitSuffix,
    required this.decimals,
    required this.lineColor,
    required this.fillColor,
    required this.selectedIndex,
  });

  final List<TelemetrySeriesItem> items;
  final List<double?> values;
  final double minY;
  final double maxY;
  final double stepY;
  final String unitSuffix;
  final int decimals;
  final Color lineColor;
  final Color fillColor;
  final int? selectedIndex;

  @override
  void paint(Canvas canvas, Size size) {
    const leftPad = 46.0;
    const rightPad = 12.0;
    const topPad = 8.0;
    const bottomPad = 34.0;

    final plotW = math.max(size.width - leftPad - rightPad, 1.0);
    final plotH = math.max(size.height - topPad - bottomPad, 1.0);
    final spanY = math.max(maxY - minY, 1.0);

    final gridPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.07)
      ..strokeWidth = 1.0;

    final yLabelStyle = TextStyle(
      color: Colors.white.withValues(alpha: 0.62),
      fontSize: 10.5,
    );

    final effectiveStep = stepY > 0 ? stepY : spanY / 4.0;
    for (double yVal = minY;
        yVal <= maxY + effectiveStep * 0.25;
        yVal += effectiveStep) {
      final clampedYVal = yVal.clamp(minY, maxY);
      final py = topPad + plotH - ((clampedYVal - minY) / spanY) * plotH;

      canvas.drawLine(
        Offset(leftPad, py),
        Offset(leftPad + plotW, py),
        gridPaint,
      );

      final labelStr = decimals == 0
          ? '${clampedYVal.round()}$unitSuffix'
          : '${clampedYVal.toStringAsFixed(decimals)}$unitSuffix';

      final tp = TextPainter(
        text: TextSpan(text: labelStr, style: yLabelStyle),
        textDirection: TextDirection.ltr,
      )..layout();

      tp.paint(
        canvas,
        Offset(leftPad - tp.width - 8, py - tp.height * 0.5),
      );
    }

    final totalDistKm = items.isNotEmpty ? items.last.distanceKm : 0.0;
    if (totalDistKm > 0 && items.length > 1) {
      final kmStep = _niceKmStep(totalDistKm / 5.0);
      final xLabelStyle = TextStyle(
        color: Colors.white.withValues(alpha: 0.62),
        fontSize: 10.5,
      );

      final kmTicks = <double>[];
      for (double k = kmStep; k <= totalDistKm + 1e-6; k += kmStep) {
        final rounded = double.parse(k.toStringAsFixed(2));
        if (rounded <= totalDistKm) kmTicks.add(rounded);
      }

      double lastRightEdge = -1e9;
      for (final km in kmTicks) {
        final ratio = (km / totalDistKm).clamp(0.0, 1.0);
        final px = leftPad + ratio * plotW;
        final label = '${km.toStringAsFixed(km % 1 == 0 ? 0 : 1)} km';

        final tp = TextPainter(
          text: TextSpan(text: label, style: xLabelStyle),
          textDirection: TextDirection.ltr,
        )..layout();

        final xPos =
            (px - tp.width * 0.5).clamp(leftPad, leftPad + plotW - tp.width);
        if (xPos >= lastRightEdge + 8) {
          tp.paint(canvas, Offset(xPos, topPad + plotH + 8));
          lastRightEdge = xPos + tp.width;
        }
      }
    }

    if (items.length < 2 || values.length != items.length) return;

    final linePath = Path();
    final fillPath = Path();
    bool started = false;
    double firstX = leftPad;
    double lastX = leftPad;

    for (int i = 0; i < items.length; i++) {
      final val = values[i];
      if (val == null || !val.isFinite) continue;

      final xRatio = totalDistKm > 0
          ? (items[i].distanceKm / totalDistKm).clamp(0.0, 1.0)
          : (i / (items.length - 1));
      final px = leftPad + xRatio * plotW;
      final py =
          topPad + plotH - ((val.clamp(minY, maxY) - minY) / spanY) * plotH;

      if (!started) {
        linePath.moveTo(px, py);
        fillPath.moveTo(px, topPad + plotH);
        fillPath.lineTo(px, py);
        firstX = px;
        started = true;
      } else {
        linePath.lineTo(px, py);
        fillPath.lineTo(px, py);
      }
      lastX = px;
    }

    if (!started) return;

    fillPath.lineTo(lastX, topPad + plotH);
    fillPath.lineTo(firstX, topPad + plotH);
    fillPath.close();

    canvas.drawPath(
      fillPath,
      Paint()
        ..color = fillColor
        ..style = PaintingStyle.fill,
    );

    canvas.drawPath(
      linePath,
      Paint()
        ..color = lineColor.withValues(alpha: 0.15)
        ..strokeWidth = 0.3
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );

    final sel = selectedIndex;
    if (sel != null && sel >= 0 && sel < items.length && sel < values.length) {
      final selVal = values[sel];
      if (selVal != null && selVal.isFinite) {
        final xRatio = totalDistKm > 0
            ? (items[sel].distanceKm / totalDistKm).clamp(0.0, 1.0)
            : (sel / (items.length - 1));
        final sx = leftPad + xRatio * plotW;
        final sy =
            topPad + plotH - ((selVal.clamp(minY, maxY) - minY) / spanY) * plotH;

        canvas.drawLine(
          Offset(sx, topPad),
          Offset(sx, topPad + plotH),
          Paint()
            ..color = Colors.white.withValues(alpha: 0.35)
            ..strokeWidth = 1.0,
        );
        canvas.drawCircle(Offset(sx, sy), 3.5, Paint()..color = lineColor);
        canvas.drawCircle(
          Offset(sx, sy),
          1.6,
          Paint()..color = Colors.white,
        );
      }
    }
  }

  double _niceKmStep(double approxStep) {
    if (approxStep <= 0 || !approxStep.isFinite) return 1.0;
    const candidates = <double>[0.5, 1.0, 2.0, 5.0, 10.0, 20.0, 50.0];
    for (final c in candidates) {
      if (approxStep <= c) return c;
    }
    return (approxStep / 10.0).ceil() * 10.0;
  }

  @override
  bool shouldRepaint(covariant _SingleSeriesChartPainter oldDelegate) {
    return oldDelegate.items != items ||
        oldDelegate.values != values ||
        oldDelegate.selectedIndex != selectedIndex ||
        oldDelegate.minY != minY ||
        oldDelegate.maxY != maxY ||
        oldDelegate.lineColor != lineColor;
  }
}


