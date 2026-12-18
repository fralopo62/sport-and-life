import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart' as gmaps;
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

class ShareCardService {
  static const String _staticMapsApiKey =
      'AIzaSyDfoE6Rp_MZB_CU2DWCITzd0mbIZTCgDn0';

  static IconData resolveSportIcon(String rawSport, String title) {
    final combined = '$rawSport $title'
        .trim()
        .toLowerCase()
        .replaceAll('á', 'a')
        .replaceAll('é', 'e')
        .replaceAll('í', 'i')
        .replaceAll('ó', 'o')
        .replaceAll('ú', 'u')
        .replaceAll('ä', 'a')
        .replaceAll('ö', 'o')
        .replaceAll('ü', 'u');

    if (combined.contains('sender') ||
        combined.contains('trek') ||
        combined.contains('hik') ||
        combined.contains('wander')) {
      return Icons.hiking;
    }
    if (combined.contains('camin') ||
        combined.contains('andar') ||
        combined.contains('walk') ||
        combined.contains('spazier')) {
      return Icons.directions_walk;
    }
    if (combined.contains('run') ||
        combined.contains('corr') ||
        combined.contains('trail') ||
        combined.contains('lauf')) {
      return Icons.directions_run;
    }
    if (combined.contains('natac') ||
        combined.contains('swim') ||
        combined.contains('schwimm')) {
      return Icons.pool;
    }
    if (combined.contains('esqu') || combined.contains('ski')) {
      return Icons.downhill_skiing;
    }
    return Icons.directions_bike;
  }

  static Future<ui.Image?> _fetchStaticMapImage(
    List<gmaps.LatLng> points,
    int targetWidth,
    int targetHeight,
  ) async {
    if (points.length < 2 || _staticMapsApiKey.trim().isEmpty) {
      return null;
    }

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

    final double centerLat = (minLat + maxLat) / 2.0;
    final double centerLng = (minLng + maxLng) / 2.0;
    final double spanLat = math.max(0.004, (maxLat - minLat) * 1.35);
    final double spanLng = math.max(0.004, (maxLng - minLng) * 1.35);
    final double maxSpan = math.max(spanLat, spanLng);

    int zoom = 14;
    if (maxSpan > 0.5) {
      zoom = 9;
    } else if (maxSpan > 0.2) {
      zoom = 11;
    } else if (maxSpan > 0.08) {
      zoom = 12;
    } else if (maxSpan > 0.03) {
      zoom = 13;
    } else if (maxSpan > 0.012) {
      zoom = 14;
    } else {
      zoom = 15;
    }

    const int reqW = 640;
    const int reqH = 640;

    final uri = Uri.https(
      'maps.googleapis.com',
      '/maps/api/staticmap',
      <String, String>{
        'center': '${centerLat.toStringAsFixed(6)},${centerLng.toStringAsFixed(6)}',
        'zoom': '$zoom',
        'size': '${reqW}x$reqH',
        'scale': '2',
        'maptype': 'roadmap',
        'key': _staticMapsApiKey,
      },
    );

    try {
      final response = await http.get(uri).timeout(const Duration(seconds: 6));
      if (response.statusCode != 200 || response.bodyBytes.isEmpty) {
        return null;
      }
      final codec = await ui.instantiateImageCodec(
        response.bodyBytes,
        targetWidth: targetWidth,
      );
      final frame = await codec.getNextFrame();
      return frame.image;
    } catch (_) {
      return null;
    }
  }

  static Future<File?> generateCardImage({
    required Map<String, dynamic> activity,
    required String title,
    required String sportValue,
    required List<gmaps.LatLng> routePoints,
    required bool isGerman,
    IconData? sportIcon,
  }) async {
    const double width = 1080;
    const double mapBoxHeight = 1180;
    const double footerHeight = 320;
    const double totalHeight = mapBoxHeight + footerHeight;

    final IconData effectiveIcon =
        sportIcon ?? resolveSportIcon(sportValue, title);

    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(
      recorder,
      const Rect.fromLTWH(0, 0, width, totalHeight),
    );

    canvas.drawRect(
      const Rect.fromLTWH(0, 0, width, totalHeight),
      Paint()..color = const Color(0xFF1A1D24),
    );

    if (routePoints.length >= 2) {
      final ui.Image? baseMap = await _fetchStaticMapImage(
        routePoints,
        width.toInt(),
        mapBoxHeight.toInt(),
      );
      _drawRouteOnCanvas(
        canvas,
        routePoints,
        width,
        mapBoxHeight,
        baseMap: baseMap,
      );
    } else {
      _drawBrandHeader(canvas, width, mapBoxHeight, sportValue, isGerman);
    }

    canvas.drawRect(
      const Rect.fromLTWH(0, mapBoxHeight, width, 4),
      Paint()..color = const Color(0xFFFC5200),
    );

    const double iconSize = 54;
    const double iconGap = 16;

    final iconPainter = TextPainter(
      text: TextSpan(
        text: String.fromCharCode(effectiveIcon.codePoint),
        style: TextStyle(
          fontFamily: effectiveIcon.fontFamily,
          package: effectiveIcon.fontPackage,
          fontSize: iconSize,
          color: const Color(0xFFFC5200),
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();

    final double titleMaxWidth = width - 72 - iconSize - iconGap;

    final titlePainter = TextPainter(
      text: TextSpan(
        text: title,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 58,
          fontWeight: FontWeight.bold,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
      ellipsis: '...',
    )..layout(maxWidth: titleMaxWidth);

    final double headerTop = mapBoxHeight + 34;
    iconPainter.paint(
      canvas,
      Offset(36, headerTop + ((titlePainter.height - iconPainter.height) / 2)),
    );
    titlePainter.paint(
      canvas,
      Offset(36 + iconSize + iconGap, headerTop),
    );

    final double distanceKm =
        ((activity['distance_km'] ?? activity['distance'] ?? 0) as num)
            .toDouble();
    final double ascentM =
        ((activity['ascent_m'] ?? activity['elevation_gain'] ?? 0) as num)
            .toDouble();
    final double avgSpeed =
        ((activity['avg_speed_kmh'] ?? activity['avg_speed'] ?? 0) as num)
            .toDouble();

    final stats = [
      (
        isGerman ? 'Distanz' : 'Distancia',
        '${distanceKm.toStringAsFixed(2)} km',
        const Color(0xFFFFAB40),
      ),
      (
        isGerman ? 'Höhenmeter' : 'Desnivel',
        '${ascentM.toStringAsFixed(0)} m',
        const Color(0xFF64FFDA),
      ),
      (
        isGerman ? 'Ø Tempo' : 'Vel. Media',
        '${avgSpeed.toStringAsFixed(1)} km/h',
        const Color(0xFF69F0AE),
      ),
    ];

    final double colWidth = (width - 72) / 3;
    for (int i = 0; i < stats.length; i++) {
      final (label, value, color) = stats[i];
      final double x = 36 + (i * colWidth);
      const double y = mapBoxHeight + 124;

      final labelPainter = TextPainter(
        text: TextSpan(
          text: label,
          style: const TextStyle(
            color: Colors.white70,
            fontSize: 34,
            fontWeight: FontWeight.w500,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: colWidth - 10);
      labelPainter.paint(canvas, Offset(x, y));

      final valuePainter = TextPainter(
        text: TextSpan(
          text: value,
          style: TextStyle(
            color: color,
            fontSize: 52,
            fontWeight: FontWeight.bold,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: colWidth - 10);
      valuePainter.paint(canvas, Offset(x, y + 48));
    }

    final ui.Picture picture = recorder.endRecording();
    final ui.Image finalImage =
        await picture.toImage(width.toInt(), totalHeight.toInt());
    final ByteData? pngBytes =
        await finalImage.toByteData(format: ui.ImageByteFormat.png);
    if (pngBytes == null) return null;

    final tempDir = await getTemporaryDirectory();
    final file = File('${tempDir.path}/sport_and_life_share_ruta.png');
    await file.writeAsBytes(pngBytes.buffer.asUint8List());
    return file;
  }

  static void _drawRouteOnCanvas(
    Canvas canvas,
    List<gmaps.LatLng> points,
    double width,
    double height, {
    ui.Image? baseMap,
  }) {
    if (baseMap != null) {
      final double srcW = baseMap.width.toDouble();
      final double srcH = baseMap.height.toDouble();
      final double targetRatio = width / height;
      final double srcRatio = srcW / srcH;

      late Rect srcRect;
      if (srcRatio > targetRatio) {
        final double cropW = srcH * targetRatio;
        final double offsetX = (srcW - cropW) / 2.0;
        srcRect = Rect.fromLTWH(offsetX, 0, cropW, srcH);
      } else {
        final double cropH = srcW / targetRatio;
        final double offsetY = (srcH - cropH) / 2.0;
        srcRect = Rect.fromLTWH(0, offsetY, srcW, cropH);
      }

      canvas.drawImageRect(
        baseMap,
        srcRect,
        Rect.fromLTWH(0, 0, width, height),
        Paint(),
      );

      canvas.drawRect(
        Rect.fromLTWH(0, 0, width, height),
        Paint()..color = const Color(0x331A1D24),
      );
    } else {
      final gridPaint = Paint()
        ..color = const Color(0xFF252A34)
        ..strokeWidth = 2;
      const double step = 120;
      for (double x = 0; x <= width; x += step) {
        canvas.drawLine(Offset(x, 0), Offset(x, height), gridPaint);
      }
      for (double y = 0; y <= height; y += step) {
        canvas.drawLine(Offset(0, y), Offset(width, y), gridPaint);
      }
    }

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

    final double midLatRad = ((minLat + maxLat) / 2.0) * (math.pi / 180.0);
    final double cosLat = math.max(0.1, math.cos(midLatRad));

    final double spanX = math.max(1e-6, (maxLng - minLng) * cosLat);
    final double spanY = math.max(1e-6, maxLat - minLat);

    const double pad = 110;
    final double availW = width - (pad * 2);
    final double availH = height - (pad * 2);
    final double scale = math.min(availW / spanX, availH / spanY);

    final double drawnW = spanX * scale;
    final double drawnH = spanY * scale;
    final double offsetX = pad + ((availW - drawnW) / 2.0);
    final double offsetY = pad + ((availH - drawnH) / 2.0);

    Offset toOffset(gmaps.LatLng p) {
      final double dx = (p.longitude - minLng) * cosLat * scale;
      final double dy = (maxLat - p.latitude) * scale;
      return Offset(offsetX + dx, offsetY + dy);
    }

    final path = Path();
    for (int i = 0; i < points.length; i++) {
      final pt = toOffset(points[i]);
      if (i == 0) {
        path.moveTo(pt.dx, pt.dy);
      } else {
        path.lineTo(pt.dx, pt.dy);
      }
    }

    canvas.drawPath(
      path,
      Paint()
        ..color = Colors.black54
        ..strokeWidth = 18
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );

    canvas.drawPath(
      path,
      Paint()
        ..color = const Color(0xFFFC5200)
        ..strokeWidth = 11
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );

    final startPt = toOffset(points.first);
    final endPt = toOffset(points.last);

    canvas.drawCircle(startPt, 18, Paint()..color = const Color(0xFF00E676));
    canvas.drawCircle(
      startPt,
      18,
      Paint()
        ..color = Colors.white
        ..strokeWidth = 4
        ..style = PaintingStyle.stroke,
    );

    canvas.drawCircle(endPt, 18, Paint()..color = const Color(0xFFFF5252));
    canvas.drawCircle(
      endPt,
      18,
      Paint()
        ..color = Colors.white
        ..strokeWidth = 4
        ..style = PaintingStyle.stroke,
    );
  }

  static void _drawBrandHeader(
    Canvas canvas,
    double width,
    double height,
    String sportValue,
    bool isGerman,
  ) {
    final brandPainter = TextPainter(
      text: const TextSpan(
        text: 'SPORT & LIFE',
        style: TextStyle(
          color: Color(0xFFFC5200),
          fontSize: 64,
          fontWeight: FontWeight.w800,
          letterSpacing: 3,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: width - 72);

    brandPainter.paint(
      canvas,
      Offset((width - brandPainter.width) / 2, (height / 2) - 50),
    );

    if (sportValue.trim().isNotEmpty) {
      final sportPainter = TextPainter(
        text: TextSpan(
          text: sportValue.trim().toUpperCase(),
          style: const TextStyle(
            color: Colors.white54,
            fontSize: 32,
            fontWeight: FontWeight.w600,
            letterSpacing: 2,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: width - 72);

      sportPainter.paint(
        canvas,
        Offset((width - sportPainter.width) / 2, (height / 2) + 32),
      );
    }
  }

  static String? _buildActivityDeepLink(Map<String, dynamic> activity) {
    final dynamic rawId = activity['id'] ?? activity['activity_id'];
    if (rawId == null) return null;
    final String idStr = rawId.toString().trim();
    if (idStr.isEmpty || idStr == 'null') return null;
    return 'https://fralopo62.github.io/sport-and-life/activity?id=${Uri.encodeComponent(idStr)}';
  }

  static Future<void> shareActivity({
    required BuildContext context,
    required Map<String, dynamic> activity,
    required String title,
    required String sportValue,
    required String emoji,
    required List<gmaps.LatLng> routePoints,
    required bool isGerman,
    IconData? sportIcon,
  }) async {
    final String? deepLink = _buildActivityDeepLink(activity);

    final List<String> textLines = <String>[
      '$emoji *$title*',
      if (deepLink != null) deepLink,
    ];
    final String shareText = textLines.join('\n');

    final File? cardFile = await generateCardImage(
      activity: activity,
      title: title,
      sportValue: sportValue,
      routePoints: routePoints,
      isGerman: isGerman,
      sportIcon: sportIcon,
    );

    if (cardFile != null && await cardFile.exists()) {
      await Share.shareXFiles(
        [XFile(cardFile.path)],
        text: shareText,
      );
      return;
    }

    await Share.share(shareText);
  }
}


