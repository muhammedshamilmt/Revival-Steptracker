import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

/// Single fiery ember/spark particle data model
class _FlameSpark {
  double x; // normalized 0.0 .. 1.0
  double y; // normalized 0.0 .. 1.0
  double radius;
  double speedY; // upward travel speed
  double swayFrequency;
  double swayAmplitude;
  double swayPhase;
  Color color;
  Color glowColor;
  double lifespan; // in seconds
  double age; // in seconds
  double flickerRate;
  double flickerPhase;

  _FlameSpark({
    required this.x,
    required this.y,
    required this.radius,
    required this.speedY,
    required this.swayFrequency,
    required this.swayAmplitude,
    required this.swayPhase,
    required this.color,
    required this.glowColor,
    required this.lifespan,
    required this.age,
    required this.flickerRate,
    required this.flickerPhase,
  });

  static _FlameSpark random({
    required math.Random random,
    required List<Color> colors,
    required double minRadius,
    required double maxRadius,
    double initialProgress = 0.0,
  }) {
    final lifespan = 3.2 + random.nextDouble() * 3.6; // 3.2s to 6.8s
    final age = initialProgress * lifespan;
    final color = colors[random.nextInt(colors.length)];
    final radius = minRadius + random.nextDouble() * (maxRadius - minRadius);

    // Warm glow color based on the spark core color
    final glowColor = Color.lerp(color, const Color(0xFFFF5722), 0.35) ?? color;

    // Upward speed (faster particles travel higher)
    final speedY = 0.12 + random.nextDouble() * 0.18;

    // Start near bottom with slight vertical jitter
    final startY = 1.05 - (initialProgress * 1.15);

    return _FlameSpark(
      x: random.nextDouble(),
      y: startY.clamp(0.0, 1.05),
      radius: radius,
      speedY: speedY,
      swayFrequency: 1.5 + random.nextDouble() * 2.5,
      swayAmplitude: 0.015 + random.nextDouble() * 0.035,
      swayPhase: random.nextDouble() * 2 * math.pi,
      color: color,
      glowColor: glowColor,
      lifespan: lifespan,
      age: age,
      flickerRate: 6.0 + random.nextDouble() * 8.0,
      flickerPhase: random.nextDouble() * 2 * math.pi,
    );
  }

  void reset({
    required math.Random random,
    required List<Color> colors,
    required double minRadius,
    required double maxRadius,
  }) {
    lifespan = 3.2 + random.nextDouble() * 3.6;
    age = 0.0;
    x = random.nextDouble();
    y = 1.02 + random.nextDouble() * 0.06; // Just below the bottom edge
    radius = minRadius + random.nextDouble() * (maxRadius - minRadius);
    speedY = 0.12 + random.nextDouble() * 0.18;
    color = colors[random.nextInt(colors.length)];
    glowColor = Color.lerp(color, const Color(0xFFFF5722), 0.35) ?? color;
    swayFrequency = 1.5 + random.nextDouble() * 2.5;
    swayAmplitude = 0.015 + random.nextDouble() * 0.035;
    swayPhase = random.nextDouble() * 2 * math.pi;
    flickerRate = 6.0 + random.nextDouble() * 8.0;
    flickerPhase = random.nextDouble() * 2 * math.pi;
  }
}

/// Standalone Canvas or Background Wrapper for realistic floating flame sparks / embers.
///
/// Features:
/// - Organic upward floating embers with sinusoidal turbulence and flickering glow
/// - Multi-tone fiery palette (White-gold, Amber, Flame Orange, Brand Red)
/// - Ambient bottom heat bed glow
/// - High performance (60/120 FPS) with RepaintBoundary and zero unnecessary widget rebuilds
class FlameSparksBackground extends StatefulWidget {
  /// The optional child widget to wrap with this fiery background.
  final Widget? child;

  /// Total number of animated ember sparks. Defaults to 38.
  final int sparkCount;

  /// Maximum radius in logical pixels for embers. Defaults to 3.8.
  final double maxRadius;

  /// Minimum radius in logical pixels for embers. Defaults to 1.2.
  final double minRadius;

  /// Global master opacity multiplier for sparks (0.0 to 1.0). Defaults to 0.90.
  final double opacity;

  /// Whether to render the ambient bottom heat bed glow. Defaults to true.
  final bool showHeatGlow;

  /// Custom color for the bottom ambient heat glow. Defaults to Brand Red (#FF0050).
  final Color? heatGlowColor;

  /// Custom palette of spark colors. Defaults to authentic flame gradient tones.
  final List<Color>? sparkColors;

  /// Whether the sparks animation is running. Set to false to pause.
  final bool enabled;

  const FlameSparksBackground({
    super.key,
    this.child,
    this.sparkCount = 38,
    this.maxRadius = 3.8,
    this.minRadius = 1.2,
    this.opacity = 0.90,
    this.showHeatGlow = true,
    this.heatGlowColor,
    this.sparkColors,
    this.enabled = true,
  });

  @override
  State<FlameSparksBackground> createState() => _FlameSparksBackgroundState();
}

class _FlameSparksBackgroundState extends State<FlameSparksBackground>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  late final math.Random _random;
  late final List<_FlameSpark> _sparks;
  Duration _lastElapsed = Duration.zero;

  static const List<Color> _defaultFlameColors = [
    Color(0xFFFFF9C4), // White-gold hot core
    Color(0xFFFFE082), // Golden spark
    Color(0xFFFFB300), // Rich amber
    Color(0xFFFF6D00), // Fiery neon orange
    Color(0xFFFF3D00), // Deep orange flame
    Color(0xFFFF0050), // RevivalStep Brand red
    Color(0xFFFF1744), // Vivid crimson ember
  ];

  List<Color> get _effectiveColors =>
      widget.sparkColors ?? _defaultFlameColors;

  static bool debugDisableAnimation = false;

  bool get _shouldAnimate {
    if (!widget.enabled || debugDisableAnimation) return false;
    // Don't run infinite frame ticker in headless widget test environment so pumpAndSettle doesn't time out
    final bindingName = WidgetsBinding.instance.runtimeType.toString();
    if (bindingName.contains('TestWidgetsFlutterBinding') ||
        bindingName.contains('AutomatedTestWidgetsFlutterBinding')) {
      return false;
    }
    return true;
  }

  @override
  void initState() {
    super.initState();
    _random = math.Random();
    _sparks = List.generate(
      widget.sparkCount,
      (index) => _FlameSpark.random(
        random: _random,
        colors: _effectiveColors,
        minRadius: widget.minRadius,
        maxRadius: widget.maxRadius,
        initialProgress: _random.nextDouble(), // Spread naturally across screen
      ),
    );

    _ticker = createTicker(_onTick);
    if (_shouldAnimate) {
      _ticker.start();
    }
  }

  @override
  void didUpdateWidget(covariant FlameSparksBackground oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.enabled != oldWidget.enabled) {
      if (_shouldAnimate) {
        if (!_ticker.isActive) _ticker.start();
      } else {
        if (_ticker.isActive) _ticker.stop();
      }
    }

    if (widget.sparkCount != oldWidget.sparkCount) {
      if (widget.sparkCount > _sparks.length) {
        final diff = widget.sparkCount - _sparks.length;
        for (int i = 0; i < diff; i++) {
          _sparks.add(
            _FlameSpark.random(
              random: _random,
              colors: _effectiveColors,
              minRadius: widget.minRadius,
              maxRadius: widget.maxRadius,
              initialProgress: _random.nextDouble(),
            ),
          );
        }
      } else if (widget.sparkCount < _sparks.length) {
        _sparks.removeRange(widget.sparkCount, _sparks.length);
      }
    }
  }

  void _onTick(Duration elapsed) {
    if (_lastElapsed == Duration.zero) {
      _lastElapsed = elapsed;
      return;
    }

    final double dt =
        ((elapsed - _lastElapsed).inMicroseconds / 1000000.0).clamp(0.001, 0.05);
    _lastElapsed = elapsed;

    for (final spark in _sparks) {
      spark.age += dt;
      spark.y -= spark.speedY * dt;

      if (spark.age >= spark.lifespan || spark.y < -0.05) {
        spark.reset(
          random: _random,
          colors: _effectiveColors,
          minRadius: widget.minRadius,
          maxRadius: widget.maxRadius,
        );
      }
    }

    // Trigger repaint of the custom painter only
    setState(() {});
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sparksLayer = RepaintBoundary(
      child: CustomPaint(
        painter: _FlameSparksPainter(
          sparks: _sparks,
          opacity: widget.opacity,
          showHeatGlow: widget.showHeatGlow,
          heatGlowColor: widget.heatGlowColor ?? const Color(0xFFFF0050),
        ),
        size: Size.infinite,
      ),
    );

    if (widget.child == null) {
      return IgnorePointer(child: sparksLayer);
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        // Background Flame Sparks Animation Layer
        Positioned.fill(
          child: IgnorePointer(
            child: sparksLayer,
          ),
        ),

        // Screen Foreground Content
        widget.child!,
      ],
    );
  }
}

/// Standalone convenient canvas widget to embed flame sparks into any existing Stack
class FlameSparksCanvas extends StatelessWidget {
  final int sparkCount;
  final double maxRadius;
  final double minRadius;
  final double opacity;
  final bool showHeatGlow;
  final Color? heatGlowColor;
  final List<Color>? sparkColors;
  final bool enabled;

  const FlameSparksCanvas({
    super.key,
    this.sparkCount = 38,
    this.maxRadius = 3.8,
    this.minRadius = 1.2,
    this.opacity = 0.90,
    this.showHeatGlow = true,
    this.heatGlowColor,
    this.sparkColors,
    this.enabled = true,
  });

  @override
  Widget build(BuildContext context) {
    return FlameSparksBackground(
      sparkCount: sparkCount,
      maxRadius: maxRadius,
      minRadius: minRadius,
      opacity: opacity,
      showHeatGlow: showHeatGlow,
      heatGlowColor: heatGlowColor,
      sparkColors: sparkColors,
      enabled: enabled,
    );
  }
}

/// CustomPainter that renders organic glowing flame embers and optional ambient heat glow
class _FlameSparksPainter extends CustomPainter {
  final List<_FlameSpark> sparks;
  final double opacity;
  final bool showHeatGlow;
  final Color heatGlowColor;

  _FlameSparksPainter({
    required this.sparks,
    required this.opacity,
    required this.showHeatGlow,
    required this.heatGlowColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0 || opacity <= 0.01) return;

    // 1. Draw subtle ambient heat bed glow at the bottom
    if (showHeatGlow) {
      final glowRect =
          Rect.fromLTWH(0, size.height * 0.65, size.width, size.height * 0.35);
      final glowPaint = Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.transparent,
            heatGlowColor.withValues(alpha: 0.04 * opacity),
            heatGlowColor.withValues(alpha: 0.12 * opacity),
            heatGlowColor.withValues(alpha: 0.22 * opacity),
          ],
          stops: const [0.0, 0.35, 0.70, 1.0],
        ).createShader(glowRect);

      canvas.drawRect(glowRect, glowPaint);
    }

    // 2. Draw all individual flame spark embers
    final corePaint = Paint()..style = PaintingStyle.fill;
    final glowPaint = Paint()..style = PaintingStyle.fill;
    final hotPaint = Paint()..style = PaintingStyle.fill;

    for (final spark in sparks) {
      final progress = (spark.age / spark.lifespan).clamp(0.0, 1.0);

      // Lifecycle alpha envelope: fade-in at birth, sustained glow, fade-out near top
      double lifeAlpha;
      if (progress < 0.14) {
        lifeAlpha = progress / 0.14;
      } else if (progress < 0.68) {
        lifeAlpha = 1.0;
      } else {
        lifeAlpha = (1.0 - progress) / 0.32;
      }

      // Hot-flicker twinkle factor
      final flicker = 0.80 +
          0.20 * math.sin(spark.age * spark.flickerRate + spark.flickerPhase);
      final double finalAlpha = (lifeAlpha * flicker * opacity).clamp(0.0, 1.0);

      if (finalAlpha <= 0.01) continue;

      // Calculate organic horizontal sway
      final sway = math.sin(spark.age * spark.swayFrequency + spark.swayPhase) *
          spark.swayAmplitude;
      final px = (spark.x + sway).clamp(0.0, 1.0) * size.width;
      final py = spark.y * size.height;

      final center = Offset(px, py);

      // A. Outer soft heat glow/bloom
      glowPaint
        ..color = spark.glowColor.withValues(alpha: finalAlpha * 0.35)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, spark.radius * 2.2);
      canvas.drawCircle(center, spark.radius * 2.2, glowPaint);

      // B. Saturated ember core
      corePaint
        ..color = spark.color.withValues(alpha: finalAlpha * 0.95)
        ..maskFilter = null;
      canvas.drawCircle(center, spark.radius, corePaint);

      // C. White-hot center nucleus for prominent sparks
      if (spark.radius > 2.6) {
        hotPaint
          ..color = Colors.white.withValues(alpha: finalAlpha * 0.85)
          ..maskFilter = null;
        canvas.drawCircle(center, spark.radius * 0.42, hotPaint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _FlameSparksPainter oldDelegate) {
    return true; // Continuously animated by ticker
  }
}
