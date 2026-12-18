// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import '../screens/route_follow_screen.dart';
import '../services/track_loader_service.dart';

class OpenRouteFollowButton extends StatefulWidget {
  final String label;

  const OpenRouteFollowButton({
    super.key,
    this.label = 'Seguir ruta (GPX / FIT)',
  });

  @override
  State<OpenRouteFollowButton> createState() => _OpenRouteFollowButtonState();
}

class _OpenRouteFollowButtonState extends State<OpenRouteFollowButton> {
  bool _loading = false;

  Future<void> _onPressed() async {
    if (_loading) return;
    setState(() => _loading = true);

    try {
      final loaded = await TrackLoaderService.pickAndLoadTrack();
      if (!mounted) return;
      if (loaded == null) return;

      if (loaded.points.length < 2) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('El archivo seleccionado no contiene suficientes puntos GPS.'),
          ),
        );
        return;
      }

      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => RouteFollowScreen(
            routeTitle: loaded.title,
            trackPoints: loaded.points,
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error al cargar la ruta: $e')),
      );
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return ElevatedButton.icon(
      onPressed: _loading ? null : _onPressed,
      icon: _loading
          ? const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(Icons.explore),
      label: Text(_loading ? 'Cargando track...' : widget.label),
    );
  }
}