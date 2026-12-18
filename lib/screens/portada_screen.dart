import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../main.dart';

class PortadaRemolinoScreen extends StatefulWidget {
  final Widget nextScreen;

  const PortadaRemolinoScreen({
    super.key,
    required this.nextScreen,
  });

  @override
  State<PortadaRemolinoScreen> createState() => _PortadaRemolinoScreenState();
}

class _PortadaRemolinoScreenState extends State<PortadaRemolinoScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _scaleAnimation;
  late final Animation<double> _opacityAnimation;
  Timer? _exitTimer;
  bool _navigated = false;

  @override
  void initState() {
    super.initState();

    // Duración total de 6 segundos: el remolino se despliega durante los primeros ~2.7s
    // y las fotos quedan visibles hasta completar los 6 segundos.
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 6),
    );

    _scaleAnimation = TweenSequence<double>([
      TweenSequenceItem(
        tween: Tween<double>(begin: 0.02, end: 1.0)
            .chain(CurveTween(curve: Curves.easeOutCubic)),
        weight: 45,
      ),
      TweenSequenceItem(
        tween: ConstantTween<double>(1.0),
        weight: 55,
      ),
    ]).animate(_controller);

    _opacityAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Interval(0.0, 0.15, curve: Curves.easeIn),
      ),
    );

    _controller.forward();

    _exitTimer = Timer(const Duration(seconds: 6), _goToNextScreen);
  }

  void _goToNextScreen() {
    if (_navigated || !mounted) return;
    _navigated = true;
    _exitTimer?.cancel();
    _controller.stop();

    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => widget.nextScreen),
    );
  }

  @override
  void dispose() {
    _exitTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  Widget _buildAssetPhoto(
    String assetPath, {
    required double width,
    required double height,
    required double radius,
  }) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: Image.asset(
        assetPath,
        width: width,
        height: height,
        fit: BoxFit.cover,
        errorBuilder: (context, error, stackTrace) {
          return Container(
            width: width,
            height: height,
            decoration: BoxDecoration(
              color: const Color(0xFF1A1D24),
              borderRadius: BorderRadius.circular(radius),
              border: Border.all(color: Colors.white12),
            ),
            child: const Icon(
              Icons.image_not_supported,
              color: Colors.grey,
              size: 28,
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    final screenWidth = MediaQuery.of(context).size.width;
    final topPhotoWidth = screenWidth * 0.75;
    final bottomPhotoWidth = (topPhotoWidth - 12) / 2;

    return Scaffold(
      backgroundColor: const Color(0xFF0F1115),
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _goToNextScreen,
        child: SafeArea(
          child: Stack(
            children: [
              Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      'SPORT & LIFE',
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 2.2,
                        color: Color(0xFFFC5200),
                      ),
                    ),
                    const SizedBox(height: 20),
                    AnimatedBuilder(
                      animation: _controller,
                      builder: (context, child) {
                        final double progress =
                            (_controller.value / 0.45).clamp(0.0, 1.0);
                        final double spinAngle =
                            (1.0 - Curves.easeOutCubic.transform(progress)) *
                                (math.pi * 4);

                        return Opacity(
                          opacity: _opacityAnimation.value,
                          child: Transform.rotate(
                            angle: spinAngle,
                            alignment: Alignment.center,
                            child: Transform.scale(
                              scale: _scaleAnimation.value,
                              alignment: Alignment.center,
                              child: child,
                            ),
                          ),
                        );
                      },
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _buildAssetPhoto(
                            'assets/images/foto1.jpg',
                            width: topPhotoWidth,
                            height: topPhotoWidth * 0.68,
                            radius: 16,
                          ),
                          const SizedBox(height: 12),
                          SizedBox(
                            width: topPhotoWidth,
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                _buildAssetPhoto(
                                  'assets/images/foto2.jpg',
                                  width: bottomPhotoWidth,
                                  height: bottomPhotoWidth * 0.95,
                                  radius: 14,
                                ),
                                _buildAssetPhoto(
                                  'assets/images/foto3.jpg',
                                  width: bottomPhotoWidth,
                                  height: bottomPhotoWidth * 0.95,
                                  radius: 14,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Positioned(
                bottom: 18,
                right: 20,
                child: Text(
                  strings.isGerman ? 'Tippen zum Überspringen' : 'Toca para continuar',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.45),
                    fontSize: 12,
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