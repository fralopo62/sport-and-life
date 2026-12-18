import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../main.dart';
import 'activities_feed_screen.dart';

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
    with TickerProviderStateMixin {
  static const String _brandLogoAsset = 'assets/images/logo_sport_and_life.png';
  static const List<String> _assetPaths = [
    'assets/images/foto1.jpg',
    'assets/images/foto2.jpg',
    'assets/images/foto3.jpg',
  ];

  late final AnimationController _swirlController;
  late final AnimationController _bgController;
  late final Animation<double> _scaleAnimation;
  late final Animation<double> _swirlAngleAnimation;
  late final Animation<double> _opacityAnimation;

  Timer? _exitTimer;
  bool _navigated = false;

  @override
  void initState() {
    super.initState();

    _swirlController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 6),
    );

    _bgController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 8),
    )..repeat();

    _scaleAnimation = TweenSequence<double>([
      TweenSequenceItem(
        tween: Tween<double>(begin: 0.12, end: 1.0)
            .chain(CurveTween(curve: Curves.easeOutCubic)),
        weight: 40,
      ),
      TweenSequenceItem(
        tween: ConstantTween<double>(1.0),
        weight: 60,
      ),
    ]).animate(_swirlController);

    _swirlAngleAnimation = TweenSequence<double>([
      TweenSequenceItem(
        tween: Tween<double>(begin: -math.pi * 1.25, end: 0.0)
            .chain(CurveTween(curve: Curves.easeOutCubic)),
        weight: 40,
      ),
      TweenSequenceItem(
        tween: ConstantTween<double>(0.0),
        weight: 60,
      ),
    ]).animate(_swirlController);

    _opacityAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _swirlController,
        curve: const Interval(0.0, 0.18, curve: Curves.easeIn),
      ),
    );

    _swirlController.forward();
    _exitTimer = Timer(const Duration(seconds: 6), _goToNextScreen);

    // Precarga actividades en segundo plano durante los 6 segundos de portada
    ActivitiesFeedScreen.preloadActivities();
  }

  Widget _buildSwirlAnimated({
    required Widget child,
    double maxOpacity = 1.0,
    bool reverseAngle = false,
  }) {
    return AnimatedBuilder(
      animation: _swirlController,
      builder: (context, builtChild) {
        final double s = _scaleAnimation.value;
        final double angle = reverseAngle
            ? -_swirlAngleAnimation.value
            : _swirlAngleAnimation.value;
        final matrix = Matrix4.diagonal3Values(s, s, 1.0)..rotateZ(angle);

        return Opacity(
          opacity: (_opacityAnimation.value * maxOpacity).clamp(0.0, 1.0),
          child: Transform(
            alignment: Alignment.center,
            transform: matrix,
            child: builtChild,
          ),
        );
      },
      child: child,
    );
  }

  Widget _buildPhotoWidget({
    required int index,
    required double width,
    required double height,
    required double radius,
  }) {
    final String assetPath = _assetPaths[index];

    final Widget imageChild = Image.asset(
      assetPath,
      width: width,
      height: height,
      fit: BoxFit.cover,
      alignment: Alignment.topCenter,
      errorBuilder: (_, __, ___) => Container(
        width: width,
        height: height,
        color: const Color(0xFF1A1D24),
        alignment: Alignment.center,
        child: Text(
          assetPath,
          style: const TextStyle(color: Colors.white54, fontSize: 11),
          textAlign: TextAlign.center,
        ),
      ),
    );

    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: imageChild,
    );
  }

  void _goToNextScreen() {
    if (_navigated || !mounted) return;
    _navigated = true;
    _exitTimer?.cancel();
    _swirlController.stop();
    _bgController.stop();

    Navigator.of(context).pushReplacement(
      PageRouteBuilder(
        transitionDuration: Duration.zero,
        reverseTransitionDuration: Duration.zero,
        pageBuilder: (_, __, ___) => ColoredBox(
          color: const Color(0xFF0F1115),
          child: widget.nextScreen,
        ),
      ),
    );
  }

  @override
  void dispose() {
    _exitTimer?.cancel();
    _swirlController.dispose();
    _bgController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    final size = MediaQuery.sizeOf(context);
    final screenWidth = size.width;
    final logoSize = math.min(screenWidth * 0.86, size.height * 0.34);
    final topPhotoWidth = screenWidth * 0.68;
    final bottomPhotoWidth = (topPhotoWidth - 10) / 2;

    return Scaffold(
      backgroundColor: const Color(0xFF090A0D),
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _goToNextScreen,
        child: SizedBox.expand(
          child: Stack(
            alignment: Alignment.center,
            children: [
              // 1. Fondo animado con puntos, bicicletas y zapatillas
              Positioned.fill(
                child: RepaintBoundary(
                  child: AnimatedBuilder(
                    animation: _bgController,
                    builder: (context, _) {
                      return CustomPaint(
                        painter: _NeonSportsBackgroundPainter(
                          phase: _bgController.value,
                        ),
                      );
                    },
                  ),
                ),
              ),

              // 2. Logo arriba con remolino en sentido contrario y transparencia suave
              Align(
                alignment: const Alignment(0, -0.56),
                child: IgnorePointer(
                  child: _buildSwirlAnimated(
                    maxOpacity: 1.0,
                    reverseAngle: true,
                    child: SizedBox(
                      width: logoSize,
                      height: logoSize,
                      child: Image.asset(
                        _brandLogoAsset,
                        fit: BoxFit.contain,
                      ),
                    ),
                  ),
                ),
              ),

              // 3. Fotos desplazadas hacia abajo con su remolino
              Align(
                alignment: const Alignment(0, 0.44),
                child: _buildSwirlAnimated(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      _buildPhotoWidget(
                        index: 0,
                        width: topPhotoWidth,
                        height: topPhotoWidth * 0.56,
                        radius: 16,
                      ),
                      const SizedBox(height: 10),
                      SizedBox(
                        width: topPhotoWidth,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            _buildPhotoWidget(
                              index: 1,
                              width: bottomPhotoWidth,
                              height: bottomPhotoWidth * 0.92,
                              radius: 14,
                            ),
                            _buildPhotoWidget(
                              index: 2,
                              width: bottomPhotoWidth,
                              height: bottomPhotoWidth * 0.92,
                              radius: 14,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              // 4. Indicación inferior para avanzar
              Positioned(
                bottom: 24,
                right: 20,
                child: Text(
                  strings.isGerman
                      ? 'Tippen zum Fortfahren'
                      : 'Toca para continuar',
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

class _BgDotSpec {
  final double relX;
  final double relY;
  final double radius;
  final double speed;
  final double offset;
  final bool isEven;

  const _BgDotSpec({
    required this.relX,
    required this.relY,
    required this.radius,
    required this.speed,
    required this.offset,
    required this.isEven,
  });
}

class _BgIconSpec {
  final double relX;
  final double relY;
  final double angle;
  final double scale;
  final bool isMtb;

  const _BgIconSpec({
    required this.relX,
    required this.relY,
    required this.angle,
    required this.scale,
    required this.isMtb,
  });
}

class _NeonSportsBackgroundPainter extends CustomPainter {
  final double phase;

  _NeonSportsBackgroundPainter({required this.phase});

  static const Color _neonOrange = Color(0xFFFF6A00);
  static const Color _neonAmber = Color(0xFFFF9E2C);

  static final List<_BgDotSpec> _dots = _generateDots();
  static final List<_BgIconSpec> _icons = _generateIcons();

  static List<_BgDotSpec> _generateDots() {
    final rng = math.Random(404);
    return List<_BgDotSpec>.generate(52, (i) {
      return _BgDotSpec(
        relX: rng.nextDouble(),
        relY: rng.nextDouble(),
        radius: 1.5 + rng.nextDouble() * 2.3,
        speed: 1.0 + rng.nextInt(3),
        offset: rng.nextDouble() * math.pi * 2,
        isEven: i.isEven,
      );
    });
  }

  static List<_BgIconSpec> _generateIcons() {
    final rng = math.Random(808);
    final List<Offset> placedNormalized = [];
    final List<_BgIconSpec> result = [];
    const double minNormDist = 0.11;
    int attempts = 0;

    while (result.length < 30 && attempts < 600) {
      attempts++;
      final rx = 0.05 + rng.nextDouble() * 0.90;
      final ry = 0.05 + rng.nextDouble() * 0.90;
      final candidate = Offset(rx, ry);

      final tooClose = placedNormalized.any(
        (existing) => (existing - candidate).distance < minNormDist,
      );
      if (tooClose) continue;

      placedNormalized.add(candidate);
      result.add(
        _BgIconSpec(
          relX: rx,
          relY: ry,
          angle: (rng.nextDouble() - 0.5) * 1.2,
          scale: 0.88 + rng.nextDouble() * 0.24,
          isMtb: rng.nextBool(),
        ),
      );
    }
    return result;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final haloPaint = Paint()..style = PaintingStyle.fill;
    final corePaint = Paint()..style = PaintingStyle.fill;

    for (final dot in _dots) {
      final dx = dot.relX * size.width;
      final dy = dot.relY * size.height;
      final blink =
          0.5 + 0.5 * math.sin(phase * math.pi * 2 * dot.speed + dot.offset);
      final alpha = (0.2 + blink * 0.75).clamp(0.0, 1.0);

      haloPaint.color =
          _neonAmber.withValues(alpha: (alpha * 0.22).clamp(0.0, 1.0));
      corePaint.color =
          (dot.isEven ? _neonOrange : _neonAmber).withValues(alpha: alpha);

      canvas.drawCircle(Offset(dx, dy), dot.radius * 2.4, haloPaint);
      canvas.drawCircle(Offset(dx, dy), dot.radius, corePaint);
    }

    for (int idx = 0; idx < _icons.length; idx++) {
      final icon = _icons[idx];
      final driftX = math.cos(phase * math.pi * 2 + idx * 1.3) * 3.5;
      final driftY = math.sin(phase * math.pi * 2 + idx * 1.9) * 3.5;
      final center = Offset(
        icon.relX * size.width + driftX,
        icon.relY * size.height + driftY,
      );

      if (icon.isMtb) {
        _drawSmallMtb(canvas, center, angle: icon.angle, scale: icon.scale);
      } else {
        _drawSmallSneaker(canvas, center, angle: icon.angle, scale: icon.scale);
      }
    }
  }

  void _drawSmallMtb(
    Canvas canvas,
    Offset center, {
    required double angle,
    required double scale,
  }) {
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(angle);
    canvas.scale(scale);

    const double w = 34;
    const double wheelR = 7.2;
    const Offset rearWheel = Offset(-w * 0.34, 4.5);
    const Offset frontWheel = Offset(w * 0.34, 4.5);
    const Offset bb = Offset(-w * 0.04, 4.5);
    const Offset seatTop = Offset(-w * 0.16, -6.5);
    const Offset headTop = Offset(w * 0.22, -5.5);

    final glow = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.4
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = _neonOrange.withValues(alpha: 0.18);

    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.65
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = _neonOrange.withValues(alpha: 0.68);

    for (final paint in [glow, stroke]) {
      canvas.drawCircle(rearWheel, wheelR, paint);
      canvas.drawCircle(frontWheel, wheelR, paint);

      final frame = Path()
        ..moveTo(rearWheel.dx, rearWheel.dy)
        ..lineTo(bb.dx, bb.dy)
        ..lineTo(headTop.dx, headTop.dy)
        ..lineTo(seatTop.dx, seatTop.dy)
        ..close();
      canvas.drawPath(frame, paint);

      canvas.drawLine(bb, Offset(-w * 0.19, -9.2), paint);
      canvas.drawLine(
        Offset(-w * 0.26, -9.5),
        Offset(-w * 0.11, -9.5),
        paint,
      );

      canvas.drawLine(headTop, frontWheel, paint);
      canvas.drawLine(
        Offset(w * 0.17, -8.8),
        Offset(w * 0.28, -8.5),
        paint,
      );
    }

    canvas.restore();
  }

  void _drawSmallSneaker(
    Canvas canvas,
    Offset center, {
    required double angle,
    required double scale,
  }) {
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(angle);
    canvas.scale(scale);

    final glow = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.4
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = _neonAmber.withValues(alpha: 0.18);

    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.65
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = _neonAmber.withValues(alpha: 0.68);

    final upperAndSole = Path()
      ..moveTo(-14, 5)
      ..lineTo(11, 5)
      ..quadraticBezierTo(15, 5, 15, 2)
      ..lineTo(13, 0)
      ..lineTo(4, -2)
      ..lineTo(-2, -8)
      ..lineTo(-11, -8)
      ..lineTo(-14, 1)
      ..close();

    for (final paint in [glow, stroke]) {
      canvas.drawPath(upperAndSole, paint);
      canvas.drawLine(const Offset(-14, 2.5), const Offset(13.5, 2.5), paint);
      canvas.drawLine(const Offset(-2, -5.5), const Offset(1, -2.5), paint);
      canvas.drawLine(const Offset(1.5, -4.2), const Offset(4.5, -1.5), paint);
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _NeonSportsBackgroundPainter oldDelegate) {
    return oldDelegate.phase != phase;
  }
}