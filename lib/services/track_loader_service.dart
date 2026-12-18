import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:xml/xml.dart';
import 'route_tracking_service.dart';

class LoadedTrackResult {
  final String title;
  final List<RoutePoint> points;

  const LoadedTrackResult({
    required this.title,
    required this.points,
  });
}

class TrackLoaderService {
  static const double _semicirclesToDegrees = 180.0 / 2147483648.0;
  static const int _invalidInt32 = 0x7FFFFFFF;

  static Future<LoadedTrackResult?> pickAndLoadTrack() async {
    final List<PlatformFile> picked = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['gpx', 'fit'],
    );
    if (picked.isEmpty) return null;

    final file = picked.first;
    final path = file.path;
    if (path == null || path.isEmpty) return null;

    final bytes = await File(path).readAsBytes();
    if (bytes.isEmpty) return null;

    final ext = (file.extension ?? path.split('.').last).toLowerCase();
    final baseName = file.name.replaceAll(RegExp(r'\.(gpx|fit)$', caseSensitive: false), '');

    if (ext == 'gpx') {
      final xmlText = utf8.decode(bytes, allowMalformed: true);
      final pts = parseGpxString(xmlText);
      return LoadedTrackResult(title: baseName, points: pts);
    }

    if (ext == 'fit') {
      final pts = parseFitBytes(bytes);
      return LoadedTrackResult(title: baseName, points: pts);
    }

    return null;
  }

  static List<RoutePoint> parseGpxString(String xmlContent) {
    final doc = XmlDocument.parse(xmlContent);
    final result = <RoutePoint>[];

    // Prioridad: trackpoints (<trkpt>), fallback a routepoints (<rtept>)
    var elements = doc.findAllElements('trkpt').toList();
    if (elements.isEmpty) {
      elements = doc.findAllElements('rtept').toList();
    }

    for (final el in elements) {
      final latStr = el.getAttribute('lat');
      final lonStr = el.getAttribute('lon');
      if (latStr == null || lonStr == null) continue;

      final lat = double.tryParse(latStr);
      final lng = double.tryParse(lonStr);
      if (lat == null || lng == null) continue;
      if (!_isValidLatLng(lat, lng)) continue;

      double? ele;
      final eleEl = el.findElements('ele').firstOrNull;
      if (eleEl != null) {
        ele = double.tryParse(eleEl.innerText.trim());
      }

      result.add(RoutePoint(lat: lat, lng: lng, elevationM: ele));
    }

    return result;
  }

  /// Parser ligero de registros FIT (mensajes de datos tipo record con lat/lng en semicírculos).
  static List<RoutePoint> parseFitBytes(Uint8List bytes) {
    final result = <RoutePoint>[];
    if (bytes.length < 14) return result;

    final headerSize = bytes[0];
    if (headerSize < 12 || bytes.length <= headerSize) {
      return result;
    }

    final int dataSize = bytes[4] |
        (bytes[5] << 8) |
        (bytes[6] << 16) |
        (bytes[7] << 24);
    int endOffset = headerSize + dataSize;
    if (endOffset > bytes.length) {
      endOffset = bytes.length;
    }

    final fieldDefs = <int, List<List<int>>>{};
    final messageNumbers = <int, int>{};

    int offset = headerSize;
    final bd = ByteData.sublistView(bytes);

    while (offset < endOffset) {
      final recHeader = bytes[offset];
      offset += 1;

      final isCompressed = (recHeader & 0x80) != 0;
      if (isCompressed) {
        final localType = (recHeader >> 5) & 0x03;
        final fields = fieldDefs[localType];
        final msgNum = messageNumbers[localType];
        if (fields == null || msgNum == null) break;
        final recLen = _sumFieldSizes(fields);
        if (offset + recLen > endOffset) break;
        if (msgNum == 20) {
          _extractFitRecordPoint(bd, offset, fields, result);
        }
        offset += recLen;
        continue;
      }

      final isDefinition = (recHeader & 0x40) != 0;
      final hasDevFields = (recHeader & 0x20) != 0;
      final localType = recHeader & 0x0F;

      if (isDefinition) {
        if (offset + 5 > endOffset) break;
        final arch = bytes[offset + 1];
        final endian = arch == 1 ? Endian.big : Endian.little;
        final globalMsgNum = bd.getUint16(offset + 2, endian);
        final numFields = bytes[offset + 4];
        offset += 5;

        if (offset + (numFields * 3) > endOffset) break;
        final defs = <List<int>>[];
        for (int i = 0; i < numFields; i++) {
          final fieldNum = bytes[offset];
          final size = bytes[offset + 1];
          defs.add([fieldNum, size, endian == Endian.big ? 1 : 0]);
          offset += 3;
        }

        if (hasDevFields) {
          if (offset >= endOffset) break;
          final numDev = bytes[offset];
          offset += 1;
          final devBytes = numDev * 3;
          if (offset + devBytes > endOffset) break;
          offset += devBytes;
        }

        fieldDefs[localType] = defs;
        messageNumbers[localType] = globalMsgNum;
      } else {
        final fields = fieldDefs[localType];
        final msgNum = messageNumbers[localType];
        if (fields == null || msgNum == null) break;
        final recLen = _sumFieldSizes(fields);
        if (offset + recLen > endOffset) break;

        // Global message 20 = record en protocolo FIT
        if (msgNum == 20) {
          _extractFitRecordPoint(bd, offset, fields, result);
        }
        offset += recLen;
      }
    }

    return result;
  }

  static int _sumFieldSizes(List<List<int>> fields) {
    int total = 0;
    for (final f in fields) {
      total += f[1];
    }
    return total;
  }

  static void _extractFitRecordPoint(
    ByteData bd,
    int startOffset,
    List<List<int>> fields,
    List<RoutePoint> out,
  ) {
    int? rawLat;
    int? rawLng;
    int? rawAlt;

    int cur = startOffset;
    for (final f in fields) {
      final fieldNum = f[0];
      final size = f[1];
      final endian = f[2] == 1 ? Endian.big : Endian.little;

      if (size == 4 && (fieldNum == 0 || fieldNum == 1)) {
        final val = bd.getInt32(cur, endian);
        if (val != _invalidInt32) {
          if (fieldNum == 0) rawLat = val;
          if (fieldNum == 1) rawLng = val;
        }
      } else if (size == 2 && fieldNum == 5) {
        final uVal = bd.getUint16(cur, endian);
        if (uVal != 0xFFFF) {
          rawAlt = uVal;
        }
      }
      cur += size;
    }

    if (rawLat != null && rawLng != null) {
      final lat = rawLat * _semicirclesToDegrees;
      final lng = rawLng * _semicirclesToDegrees;
      if (_isValidLatLng(lat, lng)) {
        final double? ele = rawAlt != null ? (rawAlt / 5.0) - 500.0 : null;
        out.add(RoutePoint(lat: lat, lng: lng, elevationM: ele));
      }
    }
  }

  static bool _isValidLatLng(double lat, double lng) {
    if (!lat.isFinite || !lng.isFinite) return false;
    if (lat < -90.0 || lat > 90.0) return false;
    if (lng < -180.0 || lng > 180.0) return false;
    return true;
  }
}