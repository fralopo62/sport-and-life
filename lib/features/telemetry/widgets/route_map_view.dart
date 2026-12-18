import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart' as gmaps;
import '../../../services/route_tracking_service.dart';

class RouteMapView extends StatefulWidget {
  final List<RoutePoint> points;
  final int? highlightedIndex;
  final double height;
  final ValueChanged<int>? onPointTap;

  const RouteMapView({
    super.key,
    required this.points,
    this.highlightedIndex,
    this.height = 240,
    this.onPointTap,
  });

  @override
  State<RouteMapView> createState() => _RouteMapViewState();
}

class _RouteMapViewState extends State<RouteMapView> {
  gmaps.GoogleMapController? _controller;
  bool _hasNetwork = true;
  bool _mapError = false;
  Timer? _netTimer;

  List<RoutePoint> get _validPoints {
    return widget.points
        .where((p) =>
            p.lat.isFinite &&
            p.lng.isFinite &&
            p.lat >= -90 &&
            p.lat <= 90 &&
            p.lng >= -180 &&
            p.lng <= 180)
        .toList();
  }

  @override
  void initState() {
    super.initState();
    _checkConnectivity();
    _netTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      _checkConnectivity();
    });
  }

  @override
  void didUpdateWidget(covariant RouteMapView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.points.length != widget.points.length && _validPoints.isNotEmpty) {
      _fitBounds();
    }
    if (oldWidget.highlightedIndex != widget.highlightedIndex &&
        widget.highlightedIndex != null &&
        _hasNetwork &&
        !_mapError) {
      final idx = widget.highlightedIndex!;
      final pts = _validPoints;
      if (idx >= 0 && idx < pts.length) {
        _controller?.animateCamera(
          gmaps.CameraUpdate.newLatLng(
            gmaps.LatLng(pts[idx].lat, pts[idx].lng),
          ),
        );
      }
    }
  }

  @override
  void dispose() {
    _netTimer?.cancel();
    _controller?.dispose();
    super.dispose();
  }

  Future<void> _checkConnectivity() async {
    try {
      final res = await InternetAddress.lookup('dns.google')
          .timeout(const Duration(seconds: 3));
      final online = res.isNotEmpty && res.first.rawAddress.isNotEmpty;
      if (mounted && online != _hasNetwork) {
        setState(() {
          _hasNetwork = online;
          if (online) _mapError = false;
        });
      }
    } catch (_) {
      if (mounted && _hasNetwork) {
        setState(() => _hasNetwork = false);
      }
    }
  }

  Future<void> _fitBounds() async {
    final pts = _validPoints;
    final ctrl = _controller;
    if (pts.isEmpty || ctrl == null) return;

    double minLat = pts.first.lat;
    double maxLat = pts.first.lat;
    double minLng = pts.first.lng;
    double maxLng = pts.first.lng;

    for (final p in pts) {
      minLat = math.min(minLat, p.lat);
      maxLat = math.max(maxLat, p.lat);
      minLng = math.min(minLng, p.lng);
      maxLng = math.max(maxLng, p.lng);
    }

    if ((maxLat - minLat).abs() < 1e-5 && (maxLng - minLng).abs() < 1e-5) {
      await ctrl.animateCamera(
        gmaps.CameraUpdate.newLatLngZoom(
          gmaps.LatLng(pts.first.lat, pts.first.lng),
          15,
        ),
      );
      return;
    }

    try {
      await ctrl.animateCamera(
        gmaps.CameraUpdate.newLatLngBounds(
          gmaps.LatLngBounds(
            southwest: gmaps.LatLng(minLat, minLng),
            northeast: gmaps.LatLng(maxLat, maxLng),
          ),
          40,
        ),
      );
    } catch (_) {
      // Evita fallos antes de que el mapa termine su layout inicial.
    }
  }

  @override
  Widget build(BuildContext context) {
    final pts = _validPoints;

    return SizedBox(
      height: widget.height,
      width: double.infinity,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: pts.isEmpty
            ? _EmptyRouteFallback(height: widget.height)
            : (!_hasNetwork || _mapError)
                ? _OfflineCanvasMapFallback(
                    points: pts,
                    highlightedIndex: widget.highlightedIndex,
                    onTapIndex: widget.onPointTap,
                  )
                : _buildGoogleMap(pts),
      ),
    );
  }

  Widget _buildGoogleMap(List<RoutePoint> pts) {
    final latLngs = pts.map((p) => gmaps.LatLng(p.lat, p.lng)).toList();
    final markers = <gmaps.Marker>{
      gmaps.Marker(
        markerId: const gmaps.MarkerId('start'),
        position: latLngs.first,
        icon: gmaps.BitmapDescriptor.defaultMarkerWithHue(
          gmaps.BitmapDescriptor.hueGreen,
        ),
      ),
      if (latLngs.length > 1)
        gmaps.Marker(
          markerId: const gmaps.MarkerId('end'),
          position: latLngs.last,
          icon: gmaps.BitmapDescriptor.defaultMarkerWithHue(
            gmaps.BitmapDescriptor.hueRed,
          ),
        ),
      if (widget.highlightedIndex != null &&
          widget.highlightedIndex! >= 0 &&
          widget.highlightedIndex! < latLngs.length)
        gmaps.Marker(
          markerId: const gmaps.MarkerId('cursor'),
          position: latLngs[widget.highlightedIndex!],
          icon: gmaps.BitmapDescriptor.defaultMarkerWithHue(
            gmaps.BitmapDescriptor.hueAzure,
          ),
        ),
    };

    return Stack(
      children: [
        gmaps.GoogleMap(
          initialCameraPosition: gmaps.CameraPosition(
            target: latLngs.first,
            zoom: 14,
          ),
          myLocationButtonEnabled: false,
          zoomControlsEnabled: false,
          mapToolbarEnabled: false,
          polylines: {
            gmaps.Polyline(
              polylineId: const gmaps.PolylineId('route'),
              points: latLngs,
              width: 4,
              color: Theme.of(context).colorScheme.primary,
            ),
          },
          markers: markers,
          onMapCreated: (ctrl) {
            _controller = ctrl;
            _fitBounds();
          },
        ),
        Positioned(
          top: 8,
          right: 8,
          child: Material(
            color: Colors.black54,
            borderRadius: BorderRadius.circular(8),
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => setState(() => _mapError = true),
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                child: Text(
                  'Canvas',
                  style: TextStyle(color: Colors.white, fontSize: 11),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _EmptyRouteFallback extends StatelessWidget {
  final double height;
  const _EmptyRouteFallback({required this.height});

  @override
  Widget build(BuildContext context) {
    return Container(
      height: height,
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      alignment: Alignment.center,
      child: const Text('Sin coordenadas GPS disponibles'),
    );
  }
}

class _OfflineCanvasMapFallback extends StatelessWidget {
  final List<RoutePoint> points;
  final int? highlightedIndex;
  final ValueChanged<int>? onTapIndex;

  const _OfflineCanvasMapFallback({
    required this.points,
    this.highlightedIndex,
    this.onTapIndex,
  });

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    return GestureDetector(
      onTapDown: (details) {
        if (onTapIndex == null || points.isEmpty) return;
        final box = context.findRenderObject() as RenderBox?;
        if (box == null) return;
        final local = details.localPosition;
        final mapped = _RouteCanvasPainter.findNearestPointIndex(
          local,
          box.size,
          points,
        );
        if (mapped != null) onTapIndex!(mapped);
      },
      child: Container(
        color: const Color(0xFF12161F),
        child: Stack(
          children: [
            Positioned.fill(
              child: CustomPaint(
                painter: _RouteCanvasPainter(
                  points: points,
                  strokeColor: primary,
                  highlightedIndex: highlightedIndex,
                ),
              ),
            ),
            Positioned(
              top: 8,
              left: 8,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.black54,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Text(
                  'Mapa local (sin red / fallback)',
                  style: TextStyle(color: Colors.white70, fontSize: 11),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RouteCanvasPainter extends CustomPainter {
  final List<RoutePoint> points;
  final Color strokeColor;
  final int? highlightedIndex;

  _RouteCanvasPainter({
    required this.points,
    required this.strokeColor,
    this.highlightedIndex,
  });

  static List<Offset> projectPoints(Size size, List<RoutePoint> pts) {
    if (pts.isEmpty || size.width <= 0 || size.height <= 0) return const [];

    double minLat = pts.first.lat;
    double maxLat = pts.first.lat;
    double minLng = pts.first.lng;
    double maxLng = pts.first.lng;

    for (final p in pts) {
      minLat = math.min(minLat, p.lat);
      maxLat = math.max(maxLat, p.lat);
      minLng = math.min(minLng, p.lng);
      maxLng = math.max(maxLng, p.lng);
    }

    final midLatRad = ((minLat + maxLat) * 0.5) * (math.pi / 180.0);
    final lngScale = math.cos(midLatRad).abs().clamp(0.2, 1.0);

    final spanX = math.max((maxLng - minLng) * lngScale, 1e-6);
    final spanY = math.max(maxLat - minLat, 1e-6);

    const pad = 24.0;
    final drawW = math.max(size.width - pad * 2, 10.0);
    final drawH = math.max(size.height - pad * 2, 10.0);
    final scale = math.min(drawW / spanX, drawH / spanY);

    final usedW = spanX * scale;
    final usedH = spanY * scale;
    final offsetX = pad + (drawW - usedW) * 0.5;
    final offsetY = pad + (drawH - usedH) * 0.5;

    return [
      for (final p in pts)
        Offset(
          offsetX + ((p.lng - minLng) * lngScale) * scale,
          offsetY + (maxLat - p.lat) * scale,
        ),
    ];
  }

  static int? findNearestPointIndex(
    Offset tap,
    Size size,
    List<RoutePoint> pts,
  ) {
    final offsets = projectPoints(size, pts);
    if (offsets.isEmpty) return null;

    int bestIdx = 0;
    double bestDistSq = double.infinity;

    for (int i = 0; i < offsets.length; i++) {
      final dx = offsets[i].dx - tap.dx;
      final dy = offsets[i].dy - tap.dy;
      final dSq = dx * dx + dy * dy;
      if (dSq < bestDistSq) {
        bestDistSq = dSq;
        bestIdx = i;
      }
    }
    return bestIdx;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final offsets = projectPoints(size, points);
    if (offsets.isEmpty) return;

    // Cuadrícula ligera de referencia
    final gridPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.06)
      ..strokeWidth = 1;
    const step = 32.0;
    for (double x = 0; x < size.width; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), gridPaint);
    }
    for (double y = 0; y < size.height; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    final path = Path()..moveTo(offsets.first.dx, offsets.first.dy);
    for (int i = 1; i < offsets.length; i++) {
      path.lineTo(offsets[i].dx, offsets[i].dy);
    }

    final routePaint = Paint()
      ..color = strokeColor
      ..strokeWidth = 3.5
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    canvas.drawPath(path, routePaint);

    // Inicio (verde) y fin (rojo)
    canvas.drawCircle(
      offsets.first,
      5.5,
      Paint()..color = Colors.greenAccent,
    );
    if (offsets.length > 1) {
      canvas.drawCircle(
        offsets.last,
        5.5,
        Paint()..color = Colors.redAccent,
      );
    }

    // Punto resaltado sincronizado con la gráfica
    if (highlightedIndex != null &&
        highlightedIndex! >= 0 &&
        highlightedIndex! < offsets.length) {
      final hp = offsets[highlightedIndex!];
      canvas.drawCircle(hp, 8, Paint()..color = Colors.white.withValues(alpha: 0.3));
      canvas.drawCircle(hp, 5, Paint()..color = Colors.lightBlueAccent);
    }
  }

  @override
  bool shouldRepaint(covariant _RouteCanvasPainter oldDelegate) {
    return oldDelegate.points != points ||
        oldDelegate.strokeColor != strokeColor ||
        oldDelegate.highlightedIndex != highlightedIndex;
  }
}

