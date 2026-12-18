import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import '../main.dart';
import '../services/neon_api_service.dart';

class ActivityDetailPhotos extends StatefulWidget {
  final dynamic activityId;
  final List initialPhotos;

  const ActivityDetailPhotos({
    super.key,
    required this.activityId,
    required this.initialPhotos,
  });

  @override
  State<ActivityDetailPhotos> createState() => _ActivityDetailPhotosState();
}

class _ActivityDetailPhotosState extends State<ActivityDetailPhotos> {
  final NeonApiService _neonApi = NeonApiService();
  late List<String> _photos;

  @override
  void initState() {
    super.initState();
    _photos = widget.initialPhotos
        .map((e) => e.toString().trim())
        .where((e) => e.isNotEmpty)
        .toList();
  }

  String? get _resolvedBaseUrl {
    final raw = NeonApiService.baseUrl.trim();
    if (raw.isEmpty || raw.contains('TU-BACKEND')) {
      return null;
    }
    return raw.endsWith('/') ? raw.substring(0, raw.length - 1) : raw;
  }

  Future<String?> _uploadPhotoAndGetUrl(File file) async {
    final baseUrl = _resolvedBaseUrl;
    if (baseUrl == null) {
      return file.path;
    }

    final uri = Uri.parse('$baseUrl/activities/${widget.activityId}/photos');
    final request = http.MultipartRequest('POST', uri);
    request.headers.addAll(_neonApi.authHeaders());
    request.files.add(await http.MultipartFile.fromPath('photo', file.path));

    final streamedResponse = await request.send();
    final responseBody = await streamedResponse.stream.bytesToString();

    if (streamedResponse.statusCode < 200 ||
        streamedResponse.statusCode >= 300) {
      throw Exception('HTTP ${streamedResponse.statusCode}: $responseBody');
    }

    if (responseBody.trim().isEmpty) return file.path;
    final decoded = jsonDecode(responseBody);
    if (decoded is Map<String, dynamic>) {
      final url = decoded['url'] ?? decoded['photo_url'];
      if (url != null && url.toString().trim().isNotEmpty) {
        return url.toString().trim();
      }
    }
    return file.path;
  }

  Future<void> _syncPhotosToApi() async {
    final baseUrl = _resolvedBaseUrl;
    if (widget.activityId == null || baseUrl == null) {
      return;
    }

    final uri = Uri.parse('$baseUrl/activities/${widget.activityId}/photos');
    final headers = <String, String>{
      'Content-Type': 'application/json',
      ..._neonApi.authHeaders(),
    };

    final response = await http.patch(
      uri,
      headers: headers,
      body: jsonEncode({'photos': _photos}),
    );

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('HTTP ${response.statusCode}: ${response.body}');
    }
  }

  Future<void> _pickImage(ImageSource source) async {
    try {
      final ImagePicker picker = ImagePicker();
      final XFile? image =
          await picker.pickImage(source: source, imageQuality: 80);

      if (image != null) {
        if (mounted) {
          final isGerman = AppStrings.of(context).isGerman;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                isGerman ? 'Foto wird hochgeladen...' : 'Subiendo foto...',
              ),
              backgroundColor: Colors.blueAccent,
              duration: const Duration(seconds: 2),
            ),
          );
        }

        final file = File(image.path);
        final String resolvedUrl =
            await _uploadPhotoAndGetUrl(file) ?? file.path;

        if (!mounted) return;
        setState(() {
          _photos.add(resolvedUrl);
        });

        if (widget.activityId != null) {
          await _syncPhotosToApi();
        }

        if (mounted) {
          final isGerman = AppStrings.of(context).isGerman;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                isGerman
                    ? 'Foto erfolgreich hochgeladen!'
                    : '¡Foto subida correctamente!',
              ),
              backgroundColor: const Color(0xFFFC5200),
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        final isGerman = AppStrings.of(context).isGerman;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              isGerman
                  ? 'Fehler beim Hochladen des Fotos: $e'
                  : 'Error al subir foto: $e',
            ),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  void _openFullScreenPhoto(String imagePath) {
    final isNetwork =
        imagePath.startsWith('http://') || imagePath.startsWith('https://');

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => Scaffold(
          backgroundColor: Colors.black,
          appBar: AppBar(
            backgroundColor: Colors.transparent,
            elevation: 0,
            iconTheme: const IconThemeData(color: Colors.white),
          ),
          body: Center(
            child: InteractiveViewer(
              panEnabled: true,
              boundaryMargin: const EdgeInsets.all(20),
              minScale: 0.5,
              maxScale: 4.0,
              child: isNetwork
                  ? Image.network(imagePath)
                  : Image.file(File(imagePath)),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool isGerman = AppStrings.of(context).isGerman;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              isGerman
                  ? 'Routenfotos & Erinnerungen'
                  : 'Fotos y Recuerdos de la Ruta',
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: Colors.white,
              ),
            ),
            Row(
              children: [
                IconButton(
                  onPressed: () => _pickImage(ImageSource.camera),
                  icon: const Icon(Icons.camera_alt, color: Color(0xFFFC5200)),
                  tooltip: isGerman ? 'Foto aufnehmen' : 'Hacer foto',
                ),
                IconButton(
                  onPressed: () => _pickImage(ImageSource.gallery),
                  icon: const Icon(
                    Icons.photo_library,
                    color: Colors.lightBlueAccent,
                  ),
                  tooltip:
                      isGerman ? 'Aus Galerie wählen' : 'Elegir de galería',
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (_photos.isEmpty)
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: const Color(0xFF1A1D24),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
            ),
            child: Center(
              child: Text(
                isGerman
                    ? 'Noch keine Fotos hinzugefügt.\nNutze die Symbole oben zum Aufnehmen oder Hinzufügen.'
                    : 'No hay fotos añadidas todavía.\nUsa los iconos de arriba para capturar o añadir fotos.',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 12, color: Colors.grey),
              ),
            ),
          )
        else
          SizedBox(
            height: 110,
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              itemCount: _photos.length,
              itemBuilder: (context, index) {
                final photoUrl = _photos[index];
                final isNetwork = photoUrl.startsWith('http://') ||
                    photoUrl.startsWith('https://');

                return Padding(
                  padding: const EdgeInsets.only(right: 10),
                  child: GestureDetector(
                    onTap: () => _openFullScreenPhoto(photoUrl),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: isNetwork
                          ? Image.network(
                              photoUrl,
                              width: 110,
                              height: 110,
                              fit: BoxFit.cover,
                              errorBuilder: (context, error, stackTrace) {
                                return Container(
                                  width: 110,
                                  height: 110,
                                  color: Colors.red.withValues(alpha: 0.3),
                                  padding: const EdgeInsets.all(4),
                                  child: Center(
                                    child: Text(
                                      'Err: $error',
                                      style: const TextStyle(
                                        fontSize: 7,
                                        color: Colors.white,
                                      ),
                                      textAlign: TextAlign.center,
                                      maxLines: 6,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                );
                              },
                            )
                          : Image.file(
                              File(photoUrl),
                              width: 110,
                              height: 110,
                              fit: BoxFit.cover,
                            ),
                    ),
                  ),
                );
              },
            ),
          ),
      ],
    );
  }
}