import 'package:flutter/material.dart';

class FeedRouteThumbnail extends StatelessWidget {
  final String? imageUrl;
  final VoidCallback onOpenDetail;

  const FeedRouteThumbnail({
    super.key,
    required this.imageUrl,
    required this.onOpenDetail,
  });

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.sizeOf(context).width;
    // Ajusta el cacheWidth a la resolución real aproximada del hueco de la tarjeta
    final targetCacheWidth = (screenWidth * MediaQuery.devicePixelRatioOf(context)).round();

    return GestureDetector(
      onTap: onOpenDetail,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: AspectRatio(
          aspectRatio: 16 / 9,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (imageUrl != null && imageUrl!.isNotEmpty)
                Image.network(
                  imageUrl!,
                  fit: BoxFit.cover,
                  cacheWidth: targetCacheWidth,
                  gaplessPlayback: true,
                  errorBuilder: (_, __, ___) => const _RoutePlaceholder(),
                  loadingBuilder: (context, child, progress) {
                    if (progress == null) return child;
                    return const _RoutePlaceholder(loading: true);
                  },
                )
              else
                const _RoutePlaceholder(),
              Positioned(
                right: 8,
                bottom: 8,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.65),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.map_outlined, size: 14, color: Colors.white),
                        SizedBox(width: 4),
                        Text(
                          'Ver mapa',
                          style: TextStyle(color: Colors.white, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RoutePlaceholder extends StatelessWidget {
  final bool loading;
  const _RoutePlaceholder({this.loading = false});

  @override
  Widget build(BuildContext context) {
    return Container(
      color: const Color(0xFFE9ECEF),
      alignment: Alignment.center,
      child: loading
          ? const SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(Icons.route, color: Colors.black45, size: 32),
    );
  }
}