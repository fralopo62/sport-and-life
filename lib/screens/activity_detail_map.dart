import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart' as gmaps;
import '../main.dart';

class ActivityDetailMap extends StatefulWidget {
  final List routePoints;
  final double arrowIntervalMeters;

  const ActivityDetailMap({
    super.key,
    required this.routePoints,
    this.arrowIntervalMeters = 1000.0,
  });

  @override
  State<ActivityDetailMap> createState() => ActivityDetailMapState();
}

class ActivityDetailMapState extends State<ActivityDetailMap> {
  static const double _earthRadiusMeters = 6371000.0;

  gmaps.GoogleMapController? _mapController;
  Timer? _boundsTimer;
  gmaps.BitmapDescriptor? _startIcon;
  gmaps.BitmapDescriptor? _finishIcon;
  gmaps.BitmapDescriptor? _arrowIcon;
  String _iconBuildSignature = '';

  List<gmaps.LatLng> get _typedPoints {
    return widget.routePoints.whereType<gmaps.LatLng>().toList();
  }

  @override
  void initState() {
    super.initState();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _ensureCustomIcons(context);
  }

  Future<void> _ensureCustomIcons(BuildContext context) async {
    if (!mounted) return;
    final isGerman = AppStrings.of(context).isGerman;
    final startText = isGerman ? 'START' : 'INICIO';
    final finishText = isGerman ? 'ZIEL' : 'FIN';
    final sig = '$startText|$finishText';
    if (_iconBuildSignature == sig &&
        _startIcon != null &&
        _finishIcon != null &&
        _arrowIcon != null) {
      return;
    }

    final startBmp = await _buildStartBadgeIcon(badgeText: startText);
    final finishBmp = await _buildFinishBadgeIcon(badgeText: finishText);
    final arrowBmp = await _buildDirectionTriangleIcon();

    if (!mounted) return;
    setState(() {
      _iconBuildSignature = sig;
      _startIcon = startBmp;
      _finishIcon = finishBmp;
      _arrowIcon = arrowBmp;
    });
  }

  Future<Uint8List?> captureMapSnapshot() async {
    final controller = _mapController;
    if (controller == null) return null;
    try {
      _fitRouteBounds();
      await Future.delayed(const Duration(milliseconds: 550));
      if (!mounted) return null;
      final firstSnap = await controller.takeSnapshot();
      if (firstSnap != null && firstSnap.isNotEmpty) {
        return firstSnap;
      }
      await Future.delayed(const Duration(milliseconds: 450));
      if (!mounted) return null;
      return await controller.takeSnapshot();
    } catch (_) {
      return null;
    }
  }

  @override
  void didUpdateWidget(covariant ActivityDetailMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.routePoints.length != widget.routePoints.length ||
        oldWidget.arrowIntervalMeters != widget.arrowIntervalMeters) {
      _scheduleBoundsFit(delayMs: 180);
    }
  }

  void _scheduleBoundsFit({int delayMs = 300}) {
    _boundsTimer?.cancel();
    _boundsTimer = Timer(Duration(milliseconds: delayMs), () {
      if (mounted) {
        _fitRouteBounds();
      }
    });
  }

  @override
  void dispose() {
    _boundsTimer?.cancel();
    _mapController?.dispose();
    super.dispose();
  }

  void _fitRouteBounds() {
    final controller = _mapController;
    final points = _typedPoints;
    if (controller == null || points.isEmpty) return;

    double minLat = points.first.latitude;
    double maxLat = points.first.latitude;
    double minLng = points.first.longitude;
    double maxLng = points.first.longitude;

    for (final p in points) {
      if (p.latitude < minLat) minLat = p.latitude;
      if (p.latitude > maxLat) maxLat = p.latitude;
      if (p.longitude < minLng) minLng = p.longitude;
      if (p.longitude > maxLng) maxLng = p.longitude;
    }

    if ((maxLat - minLat).abs() < 1e-6 && (maxLng - minLng).abs() < 1e-6) {
      controller.animateCamera(
        gmaps.CameraUpdate.newLatLngZoom(points.first, 15.0),
      );
      return;
    }

    final bounds = gmaps.LatLngBounds(
      southwest: gmaps.LatLng(minLat, minLng),
      northeast: gmaps.LatLng(maxLat, maxLng),
    );

    controller.animateCamera(
      gmaps.CameraUpdate.newLatLngBounds(bounds, 80.0),
    );
  }

  double _degToRad(double deg) => deg * (math.pi / 180.0);
  double _radToDeg(double rad) => rad * (180.0 / math.pi);

  double _distanceMeters(gmaps.LatLng a, gmaps.LatLng b) {
    final dLat = _degToRad(b.latitude - a.latitude);
    final dLng = _degToRad(b.longitude - a.longitude);
    final lat1 = _degToRad(a.latitude);
    final lat2 = _degToRad(b.latitude);

    final sinLat = math.sin(dLat / 2);
    final sinLng = math.sin(dLng / 2);
    final h = sinLat * sinLat + math.cos(lat1) * math.cos(lat2) * sinLng * sinLng;
    final c = 2 * math.atan2(math.sqrt(h), math.sqrt(math.max(0.0, 1.0 - h)));
    return _earthRadiusMeters * c;
  }

  double _bearingDegrees(gmaps.LatLng a, gmaps.LatLng b) {
    final lat1 = _degToRad(a.latitude);
    final lat2 = _degToRad(b.latitude);
    final dLng = _degToRad(b.longitude - a.longitude);

    final y = math.sin(dLng) * math.cos(lat2);
    final x = math.cos(lat1) * math.sin(lat2) -
        math.sin(lat1) * math.cos(lat2) * math.cos(dLng);
    final brng = _radToDeg(math.atan2(y, x));
    return (brng + 360.0) % 360.0;
  }

  List<_KmArrowSample> _sampleEveryDistance(
    List<gmaps.LatLng> points, {
    double intervalMeters = 1000.0,
    int maxArrows = 150,
  }) {
    if (points.length < 2 || intervalMeters <= 0) {
      return const <_KmArrowSample>[];
    }

    final samples = <_KmArrowSample>[];
    double accumulated = 0.0;
    double nextTarget = intervalMeters;
    int kmIndex = 1;

    for (int i = 0; i < points.length - 1; i++) {
      final p1 = points[i];
      final p2 = points[i + 1];
      final segLen = _distanceMeters(p1, p2);
      if (segLen <= 0.5) continue;

      while (accumulated + segLen >= nextTarget && samples.length < maxArrows) {
        final remaining = nextTarget - accumulated;
        final t = (remaining / segLen).clamp(0.0, 1.0);
        final lat = p1.latitude + (p2.latitude - p1.latitude) * t;
        final lng = p1.longitude + (p2.longitude - p1.longitude) * t;
        final brng = _bearingDegrees(p1, p2);

        samples.add(
          _KmArrowSample(
            position: gmaps.LatLng(lat, lng),
            bearingDegrees: brng,
            kmIndex: kmIndex,
          ),
        );

        kmIndex++;
        nextTarget += intervalMeters;
      }

      accumulated += segLen;
    }

    return samples;
  }

  static Future<gmaps.BitmapDescriptor> _buildStartBadgeIcon({
    required String badgeText,
    double sizePx = 88,
  }) async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final center = Offset(sizePx * 0.5, sizePx * 0.42);
    final radius = sizePx * 0.24;

    canvas.drawCircle(
      center.translate(0, 2.5),
      radius,
      Paint()
        ..color = Colors.black.withOpacity(0.45)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
    );

    canvas.drawCircle(
      center,
      radius,
      Paint()..color = const Color(0xFF00C853),
    );

    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = sizePx * 0.045,
    );

    final pillRect = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: Offset(sizePx * 0.5, sizePx * 0.80),
        width: sizePx * 0.86,
        height: sizePx * 0.24,
      ),
      Radius.circular(sizePx * 0.12),
    );
    canvas.drawRRect(
      pillRect,
      Paint()..color = const Color(0xFF0A3D1F),
    );
    canvas.drawRRect(
      pillRect,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0,
    );

    final textPainter = TextPainter(
      text: TextSpan(
        text: badgeText,
        style: TextStyle(
          color: Colors.white,
          fontSize: sizePx * 0.135,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.4,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();

    textPainter.paint(
      canvas,
      Offset(
        sizePx * 0.5 - textPainter.width * 0.5,
        sizePx * 0.80 - textPainter.height * 0.5,
      ),
    );

    final picture = recorder.endRecording();
    final image = await picture.toImage(sizePx.round(), sizePx.round());
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    if (bytes == null) {
      return gmaps.BitmapDescriptor.defaultMarkerWithHue(
        gmaps.BitmapDescriptor.hueGreen,
      );
    }
    return gmaps.BitmapDescriptor.fromBytes(bytes.buffer.asUint8List());
  }

  static Future<gmaps.BitmapDescriptor> _buildFinishBadgeIcon({
    required String badgeText,
    double sizePx = 88,
  }) async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final center = Offset(sizePx * 0.5, sizePx * 0.42);
    final radius = sizePx * 0.24;

    canvas.drawCircle(
      center.translate(0, 2.5),
      radius,
      Paint()
        ..color = Colors.black.withOpacity(0.45)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
    );

    canvas.drawCircle(
      center,
      radius,
      Paint()..color = const Color(0xFF14171D),
    );

    const gridCells = 4;
    final gridSize = radius * 1.25;
    final cellSize = gridSize / gridCells;
    final originX = center.dx - gridSize * 0.5;
    final originY = center.dy - gridSize * 0.5;

    canvas.save();
    canvas.clipPath(
      Path()..addOval(Rect.fromCircle(center: center, radius: radius * 0.88)),
    );
    for (int r = 0; r < gridCells; r++) {
      for (int c = 0; c < gridCells; c++) {
        final white = (r + c) % 2 == 0;
        canvas.drawRect(
          Rect.fromLTWH(
            originX + c * cellSize,
            originY + r * cellSize,
            cellSize + 0.5,
            cellSize + 0.5,
          ),
          Paint()..color = white ? Colors.white : const Color(0xFF14171D),
        );
      }
    }
    canvas.restore();

    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = sizePx * 0.045,
    );

    final pillRect = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: Offset(sizePx * 0.5, sizePx * 0.80),
        width: sizePx * 0.78,
        height: sizePx * 0.24,
      ),
      Radius.circular(sizePx * 0.12),
    );
    canvas.drawRRect(
      pillRect,
      Paint()..color = const Color(0xFF14171D),
    );
    canvas.drawRRect(
      pillRect,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0,
    );

    final textPainter = TextPainter(
      text: TextSpan(
        text: badgeText,
        style: TextStyle(
          color: Colors.white,
          fontSize: sizePx * 0.14,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.4,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();

    textPainter.paint(
      canvas,
      Offset(
        sizePx * 0.5 - textPainter.width * 0.5,
        sizePx * 0.80 - textPainter.height * 0.5,
      ),
    );

    final picture = recorder.endRecording();
    final image = await picture.toImage(sizePx.round(), sizePx.round());
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    if (bytes == null) {
      return gmaps.BitmapDescriptor.defaultMarkerWithHue(
        gmaps.BitmapDescriptor.hueRed,
      );
    }
    return gmaps.BitmapDescriptor.fromBytes(bytes.buffer.asUint8List());
  }

  static Future<gmaps.BitmapDescriptor> _buildDirectionTriangleIcon({
    Color fillColor = const Color(0xFFFFD600),
    Color borderColor = const Color(0xFF14171D),
    double sizePx = 54,
  }) async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);

    final path = Path()
      ..moveTo(sizePx * 0.50, sizePx * 0.10)
      ..lineTo(sizePx * 0.86, sizePx * 0.84)
      ..lineTo(sizePx * 0.14, sizePx * 0.84)
      ..close();

    canvas.drawPath(
      path.shift(const Offset(0, 2.0)),
      Paint()
        ..color = Colors.black.withOpacity(0.45)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
    );

    canvas.drawPath(
      path,
      Paint()
        ..color = fillColor
        ..style = PaintingStyle.fill,
    );

    canvas.drawPath(
      path,
      Paint()
        ..color = borderColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = sizePx * 0.065
        ..strokeJoin = StrokeJoin.round,
    );

    final picture = recorder.endRecording();
    final image = await picture.toImage(sizePx.round(), sizePx.round());
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    if (bytes == null) {
      return gmaps.BitmapDescriptor.defaultMarkerWithHue(
        gmaps.BitmapDescriptor.hueYellow,
      );
    }
    return gmaps.BitmapDescriptor.fromBytes(bytes.buffer.asUint8List());
  }

  Set<gmaps.Marker> _buildMarkers(
    List<gmaps.LatLng> points, {
    required String startLabel,
    required String endLabel,
  }) {
    if (points.isEmpty) return <gmaps.Marker>{};

    final markers = <gmaps.Marker>{};
    final startPos = points.first;
    final rawEndPos = points.last;

    final sameSpot = _distanceMeters(startPos, rawEndPos) < 8.0;
    final endPos = sameSpot
        ? gmaps.LatLng(rawEndPos.latitude + 0.000045, rawEndPos.longitude + 0.000045)
        : rawEndPos;

    markers.add(
      gmaps.Marker(
        markerId: const gmaps.MarkerId('start'),
        position: startPos,
        icon: _startIcon ??
            gmaps.BitmapDescriptor.defaultMarkerWithHue(
              gmaps.BitmapDescriptor.hueGreen,
            ),
        anchor: const Offset(0.5, 0.42),
        zIndex: 10,
        infoWindow: gmaps.InfoWindow(title: startLabel),
      ),
    );

    markers.add(
      gmaps.Marker(
        markerId: const gmaps.MarkerId('end'),
        position: endPos,
        icon: _finishIcon ??
            gmaps.BitmapDescriptor.defaultMarkerWithHue(
              gmaps.BitmapDescriptor.hueRed,
            ),
        anchor: const Offset(0.5, 0.42),
        zIndex: 11,
        infoWindow: gmaps.InfoWindow(title: endLabel),
      ),
    );

    final kmSamples = _sampleEveryDistance(
      points,
      intervalMeters: widget.arrowIntervalMeters,
    );

    for (final sample in kmSamples) {
      markers.add(
        gmaps.Marker(
          markerId: gmaps.MarkerId('km_arrow_${sample.kmIndex}'),
          position: sample.position,
          icon: _arrowIcon ??
              gmaps.BitmapDescriptor.defaultMarkerWithHue(
                gmaps.BitmapDescriptor.hueYellow,
              ),
          rotation: sample.bearingDegrees,
          flat: true,
          anchor: const Offset(0.5, 0.5),
          zIndex: 6,
          infoWindow: gmaps.InfoWindow(
            title: 'Km ${sample.kmIndex}',
            snippet: '${sample.bearingDegrees.round()}°',
          ),
        ),
      );
    }

    return markers;
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    final points = _typedPoints;

    final gmaps.LatLng center = points.isNotEmpty
        ? points.first
        : const gmaps.LatLng(37.3891, -5.9845);

    final startLabel = strings.isGerman ? 'Start' : 'Inicio';
    final endLabel = strings.isGerman ? 'Ziel' : 'Fin';

    final markers = _buildMarkers(
      points,
      startLabel: startLabel,
      endLabel: endLabel,
    );

    final Set<gmaps.Polyline> polylines = {
      if (points.isNotEmpty)
        gmaps.Polyline(
          polylineId: const gmaps.PolylineId('detail_route'),
          points: points,
          color: const Color(0xFFFC5200),
          width: 5,
        ),
    };

    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: SizedBox(
        height: 560,
        width: double.infinity,
        child: gmaps.GoogleMap(
          initialCameraPosition: gmaps.CameraPosition(
            target: center,
            zoom: 14.0,
          ),
          mapType: gmaps.MapType.satellite,
          markers: markers,
          polylines: polylines,
          zoomControlsEnabled: true,
          myLocationButtonEnabled: false,
          scrollGesturesEnabled: true,
          zoomGesturesEnabled: true,
          tiltGesturesEnabled: true,
          rotateGesturesEnabled: true,
          gestureRecognizers: {
            Factory(() => EagerGestureRecognizer()),
          },
          onMapCreated: (gmaps.GoogleMapController controller) {
            _mapController = controller;
            _scheduleBoundsFit(delayMs: 300);
          },
        ),
      ),
    );
  }
}

class _KmArrowSample {
  final gmaps.LatLng position;
  final double bearingDegrees;
  final int kmIndex;

  const _KmArrowSample({
    required this.position,
    required this.bearingDegrees,
    required this.kmIndex,
  });
}

