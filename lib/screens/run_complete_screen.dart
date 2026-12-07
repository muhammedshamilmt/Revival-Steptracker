import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../run/run_models.dart';
import '../theme/app_colors.dart';
import '../theme/app_typography.dart';
import '../widgets/coverage_map_modal.dart';

/// Celebration run-completion screen with bottom-up slide entrance,
/// party-popper confetti burst, badge emblem, and health-style 3-column
/// activity card in RevivalStep's dark & brand-red theme.
class RunCompleteScreen extends StatefulWidget {
  final double distanceKm;
  final int steps;
  final Duration duration;
  final double averagePaceMinPerKm;
  final int calories;
  final String? destinationName;
  final List<List<double>> coveredCoordinates;
  final List<List<List<double>>> previousRoutes;
  final double? totalCoverageKm;
  final String? locationLabel;
  final double? centerLat;
  final double? centerLng;
  final WalkVisibility visibility;
  final List<WalkNote> notes;
  final ValueChanged<WalkVisibility>? onVisibilityChanged;
  final VoidCallback? onSaveAndContinue;
  final VoidCallback? onGoHome;

  const RunCompleteScreen({
    super.key,
    required this.distanceKm,
    required this.steps,
    required this.duration,
    required this.averagePaceMinPerKm,
    required this.calories,
    this.destinationName,
    this.coveredCoordinates = const [],
    this.previousRoutes = const [],
    this.totalCoverageKm,
    this.locationLabel,
    this.centerLat,
    this.centerLng,
    this.visibility = WalkVisibility.community,
    this.notes = const [],
    this.onVisibilityChanged,
    this.onSaveAndContinue,
    this.onGoHome,
  });

  static Route<void> route({
    required double distanceKm,
    required int steps,
    required Duration duration,
    required double averagePaceMinPerKm,
    required int calories,
    String? destinationName,
    List<List<double>> coveredCoordinates = const [],
    List<List<List<double>>> previousRoutes = const [],
    double? totalCoverageKm,
    String? locationLabel,
    double? centerLat,
    double? centerLng,
    WalkVisibility visibility = WalkVisibility.community,
    List<WalkNote> notes = const [],
    ValueChanged<WalkVisibility>? onVisibilityChanged,
    VoidCallback? onSaveAndContinue,
    VoidCallback? onGoHome,
  }) {
    return PageRouteBuilder<void>(
      pageBuilder: (context, animation, secondaryAnimation) =>
          RunCompleteScreen(
            distanceKm: distanceKm,
            steps: steps,
            duration: duration,
            averagePaceMinPerKm: averagePaceMinPerKm,
            calories: calories,
            destinationName: destinationName,
            coveredCoordinates: coveredCoordinates,
            previousRoutes: previousRoutes,
            totalCoverageKm: totalCoverageKm,
            locationLabel: locationLabel,
            centerLat: centerLat,
            centerLng: centerLng,
            visibility: visibility,
            notes: notes,
            onVisibilityChanged: onVisibilityChanged,
            onSaveAndContinue: onSaveAndContinue,
            onGoHome: onGoHome,
          ),
      transitionsBuilder: (context, animation, secondaryAnimation, child) {
        final slideAnimation =
            Tween<Offset>(
              begin: const Offset(0.0, 1.0),
              end: Offset.zero,
            ).animate(
              CurvedAnimation(
                parent: animation,
                curve: Curves.easeOutCubic,
                reverseCurve: Curves.easeInCubic,
              ),
            );
        return SlideTransition(position: slideAnimation, child: child);
      },
      transitionDuration: const Duration(milliseconds: 360),
      reverseTransitionDuration: const Duration(milliseconds: 240),
    );
  }

  @override
  State<RunCompleteScreen> createState() => _RunCompleteScreenState();
}

class _RunCompleteScreenState extends State<RunCompleteScreen>
    with TickerProviderStateMixin {
  late final AnimationController _entranceController;
  late final AnimationController _confettiController;
  late final Animation<double> _badgeScale;
  late final Animation<double> _fadeIn;
  late final Animation<Offset> _bottomSlide;
  late final List<_ConfettiParticle> _particles;
  late WalkVisibility _visibility;

  bool get _isTesting =>
      !const bool.fromEnvironment('dart.vm.product') &&
      Platform.environment.containsKey('FLUTTER_TEST');

  @override
  void initState() {
    super.initState();
    _visibility = widget.visibility;
    _entranceController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 700),
    );
    _confettiController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2400),
    );

    _badgeScale = CurvedAnimation(
      parent: _entranceController,
      curve: Curves.easeOutBack,
    );
    _fadeIn = CurvedAnimation(
      parent: _entranceController,
      curve: Curves.easeOut,
    );
    _bottomSlide =
        Tween<Offset>(begin: const Offset(0.0, 0.16), end: Offset.zero).animate(
          CurvedAnimation(
            parent: _entranceController,
            curve: Curves.easeOutCubic,
          ),
        );

    _particles = _buildConfettiParticles();

    if (_isTesting) {
      _entranceController.value = 1.0;
      _confettiController.value = 1.0;
    } else {
      _entranceController.forward();
      _confettiController.forward();
    }
  }

  @override
  void dispose() {
    _entranceController.dispose();
    _confettiController.dispose();
    super.dispose();
  }

  List<_ConfettiParticle> _buildConfettiParticles() {
    const palette = [
      AppColors.primary,
      AppColors.primaryLight,
      AppColors.starGold,
      Colors.white,
      Color(0xFF34D399),
      Color(0xFF38BDF8),
    ];

    final rng = math.Random(42);
    final list = <_ConfettiParticle>[];

    // 42 deterministic particles split across bottom-left popper, bottom-right popper, and top badge burst
    for (int i = 0; i < 42; i++) {
      final int group = i % 3;
      final double originX;
      final double originY;
      final double vx;
      final double vy;

      if (group == 0) {
        // Bottom-left party popper arc
        originX = 0.08 + rng.nextDouble() * 0.08;
        originY = 0.88 + rng.nextDouble() * 0.06;
        vx = 0.22 + rng.nextDouble() * 0.42;
        vy = -(0.85 + rng.nextDouble() * 0.55);
      } else if (group == 1) {
        // Bottom-right party popper arc
        originX = 0.84 + rng.nextDouble() * 0.08;
        originY = 0.88 + rng.nextDouble() * 0.06;
        vx = -(0.22 + rng.nextDouble() * 0.42);
        vy = -(0.85 + rng.nextDouble() * 0.55);
      } else {
        // Central badge celebration burst
        originX = 0.45 + rng.nextDouble() * 0.10;
        originY = 0.27 + rng.nextDouble() * 0.04;
        final angle = rng.nextDouble() * math.pi * 2;
        final speed = 0.18 + rng.nextDouble() * 0.34;
        vx = math.cos(angle) * speed;
        vy = math.sin(angle) * speed - 0.32;
      }

      list.add(
        _ConfettiParticle(
          originX: originX,
          originY: originY,
          vx: vx,
          vy: vy,
          gravity: 0.72 + rng.nextDouble() * 0.35,
          swayAmplitude: 0.012 + rng.nextDouble() * 0.022,
          swayFrequency: 3.0 + rng.nextDouble() * 4.0,
          phase: rng.nextDouble() * math.pi * 2,
          spinSpeed: (rng.nextDouble() - 0.5) * 14.0,
          size: 5.5 + rng.nextDouble() * 5.5,
          shape: _ConfettiShape.values[i % _ConfettiShape.values.length],
          color: palette[i % palette.length],
        ),
      );
    }
    return list;
  }

  String _formatDuration(Duration d) {
    final totalSeconds = d.inSeconds;
    final hours = totalSeconds ~/ 3600;
    final minutes = (totalSeconds % 3600) ~/ 60;
    final seconds = totalSeconds % 60;
    final minStr = minutes.toString().padLeft(2, '0');
    final secStr = seconds.toString().padLeft(2, '0');
    if (hours > 0) {
      return '$hours:$minStr:$secStr';
    }
    return '$minStr:$secStr';
  }

  String _formatPace(double paceMinPerKm) {
    if (paceMinPerKm <= 0.0 ||
        paceMinPerKm.isInfinite ||
        paceMinPerKm.isNaN ||
        paceMinPerKm > 60.0) {
      return "--'--\"";
    }
    final mins = paceMinPerKm.floor();
    final secs = ((paceMinPerKm - mins) * 60).round();
    return "$mins'${secs.toString().padLeft(2, '0')}\"";
  }

  String get _badgeCaption {
    final dest = widget.destinationName?.trim();
    if (dest != null && dest.isNotEmpty) return dest;
    if (widget.distanceKm >= 5.0) return '5K Finisher';
    return 'Stride Complete';
  }

  String get _xpLabel {
    final xp = (widget.distanceKm * 100).round().clamp(10, 9999);
    return '+$xp XP';
  }

  void _handleSaveAndContinue() {
    HapticFeedback.mediumImpact();
    if (widget.onSaveAndContinue != null) {
      widget.onSaveAndContinue!();
    } else {
      Navigator.of(context).pop();
    }
  }

  void _handleGoHome() {
    HapticFeedback.lightImpact();
    if (widget.onGoHome != null) {
      widget.onGoHome!();
    } else {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;
    final formattedDuration = _formatDuration(widget.duration);
    final formattedDistance = widget.distanceKm.toStringAsFixed(2);
    final formattedPace = _formatPace(widget.averagePaceMinPerKm);

    return Scaffold(
      backgroundColor: AppColors.background,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // 1. Subtle radial sunburst rays behind the central badge
          Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(
                painter: _SunburstPainter(
                  rayColor: AppColors.primary,
                  centerOffset: Offset(size.width / 2, size.height * 0.27),
                ),
              ),
            ),
          ),

          // 2. Main Foreground Layout (scrollable without IntrinsicHeight for GoogleMap compatibility)
          SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 24, 24, 24),
              child: Column(
                children: [
                  const SizedBox(height: 8),

                  // Celebration sparks + Central Circular Emblem & Hexagonal Badge
                  ScaleTransition(
                    scale: _badgeScale,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: 112,
                          height: 48,
                          child: CustomPaint(
                            painter: _CelebrationSparksPainter(),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Stack(
                          clipBehavior: Clip.none,
                          alignment: Alignment.center,
                          children: [
                            // Outer circular radiant disc
                            Container(
                              width: 116,
                              height: 116,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                gradient: const RadialGradient(
                                  colors: [
                                    AppColors.primaryLight,
                                    AppColors.primary,
                                    AppColors.primaryDark,
                                  ],
                                  stops: [0.0, 0.65, 1.0],
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: AppColors.primary.withValues(
                                      alpha: 0.42,
                                    ),
                                    blurRadius: 32,
                                    spreadRadius: 4,
                                  ),
                                ],
                              ),
                              child: Center(
                                child: SizedBox(
                                  width: 78,
                                  height: 78,
                                  child: CustomPaint(
                                    painter: _HexagonBadgePainter(),
                                    child: Center(
                                      child: Container(
                                        width: 34,
                                        height: 34,
                                        decoration: const BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: Colors.white,
                                        ),
                                        child: const Icon(
                                          Icons.directions_run_rounded,
                                          color: AppColors.primary,
                                          size: 20,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),

                            // Golden XP pill counter overlapping top-right
                            Positioned(
                              top: -2,
                              right: -10,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: AppColors.starGold,
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                    color: AppColors.background,
                                    width: 2.0,
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black.withValues(
                                        alpha: 0.4,
                                      ),
                                      blurRadius: 8,
                                      offset: const Offset(0, 2),
                                    ),
                                  ],
                                ),
                                child: Text(
                                  _xpLabel,
                                  style: AppTypography.base.copyWith(
                                    color: Colors.black,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 0.2,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Text(
                          _badgeCaption,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTypography.bodyMedium.copyWith(
                            color: AppColors.textSecondary,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 22),

                  // 2-Line Bold Centered Headline & Subtitle
                  FadeTransition(
                    opacity: _fadeIn,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'Run\nCompleted!',
                          textAlign: TextAlign.center,
                          style: AppTypography.heading1.copyWith(
                            fontSize: 34,
                            fontWeight: FontWeight.w800,
                            color: AppColors.textPrimary,
                            height: 1.1,
                            letterSpacing: -0.6,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          child: Text(
                            'You covered $formattedDistance km in $formattedDuration. Keep up the great work!',
                            textAlign: TextAlign.center,
                            style: AppTypography.bodyMedium.copyWith(
                              color: AppColors.textSecondary,
                              fontSize: 14.5,
                              height: 1.45,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 24),

                  // Bottom-rising Health-Style 3-Column + Summary Row Data Card & CTAs
                  SlideTransition(
                    position: _bottomSlide,
                    child: FadeTransition(
                      opacity: _fadeIn,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.fromLTRB(18, 18, 18, 14),
                            decoration: BoxDecoration(
                              color: AppColors.background,
                              borderRadius: BorderRadius.circular(22),
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                // Top 3-column metrics row: Calories | Steps | Moving
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Expanded(
                                      child: _buildHealthMetricColumn(
                                        icon:
                                            Icons.local_fire_department_rounded,
                                        iconColor: AppColors.primary,
                                        label: 'Calories',
                                        value: '${widget.calories}',
                                        target: '/400kcal',
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: _buildHealthMetricColumn(
                                        icon: Icons.directions_walk_rounded,
                                        iconColor: AppColors.starGold,
                                        label: 'Steps',
                                        value: '${widget.steps}',
                                        target: '/10000steps',
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: _buildHealthMetricColumn(
                                        icon: Icons.schedule_rounded,
                                        iconColor: const Color(0xFF38BDF8),
                                        label: 'Moving',
                                        value: formattedDuration,
                                        target: '/30mins',
                                      ),
                                    ),
                                  ],
                                ),

                                const SizedBox(height: 14),

                                Container(
                                  height: 1,
                                  color: Colors.white.withValues(alpha: 0.08),
                                ),

                                const SizedBox(height: 14),

                                // Bottom summary row matching "Standing 6hrs   >"
                                Row(
                                  children: [
                                    const Icon(
                                      Icons.directions_run_rounded,
                                      color: Color(0xFF34D399),
                                      size: 18,
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Wrap(
                                        crossAxisAlignment:
                                            WrapCrossAlignment.center,
                                        children: [
                                          Text(
                                            'Distance ',
                                            style: AppTypography.bodyMedium
                                                .copyWith(
                                                  color:
                                                      AppColors.textSecondary,
                                                  fontSize: 14,
                                                  fontWeight: FontWeight.w500,
                                                ),
                                          ),
                                          Text(
                                            '$formattedDistance km',
                                            style: AppTypography.base.copyWith(
                                              color: AppColors.textPrimary,
                                              fontSize: 14,
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                          Text(
                                            '  ·  Pace ',
                                            style: AppTypography.bodyMedium
                                                .copyWith(
                                                  color:
                                                      AppColors.textSecondary,
                                                  fontSize: 14,
                                                  fontWeight: FontWeight.w500,
                                                ),
                                          ),
                                          Text(
                                            formattedPace,
                                            style: AppTypography.base.copyWith(
                                              color: AppColors.textPrimary,
                                              fontSize: 14,
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const Icon(
                                      Icons.chevron_right_rounded,
                                      color: AppColors.textMuted,
                                      size: 18,
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),

                          const SizedBox(height: 16),

                          // Covered Map Preview Card directly below the data card
                          CoverageMapPreviewCard(
                            distanceKm: widget.distanceKm,
                            totalCoverageKm:
                                widget.totalCoverageKm ?? widget.distanceKm,
                            locationLabel:
                                widget.locationLabel ?? widget.destinationName,
                            centerLat: widget.centerLat,
                            centerLng: widget.centerLng,
                            coveredCoordinates: widget.coveredCoordinates,
                            previousRoutes: widget.previousRoutes,
                            visibility: _visibility,
                            notes: widget.notes,
                            onTap: () {
                              CoverageMapModal.show(
                                context: context,
                                distanceKm: widget.distanceKm,
                                totalCoverageKm:
                                    widget.totalCoverageKm ?? widget.distanceKm,
                                locationLabel:
                                    widget.locationLabel ??
                                    widget.destinationName,
                                centerLat: widget.centerLat,
                                centerLng: widget.centerLng,
                                coveredCoordinates: widget.coveredCoordinates,
                                previousRoutes: widget.previousRoutes,
                                visibility: _visibility,
                                notes: widget.notes,
                                onVisibilityChanged: (next) {
                                  if (mounted) {
                                    setState(() => _visibility = next);
                                  }
                                  widget.onVisibilityChanged?.call(next);
                                },
                              );
                            },
                          ),

                          const SizedBox(height: 20),

                          // Full-width Rounded Pill Primary CTA
                          SizedBox(
                            width: double.infinity,
                            height: 56,
                            child: ElevatedButton(
                              onPressed: _handleSaveAndContinue,
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.primary,
                                foregroundColor: Colors.white,
                                elevation: 0,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(28),
                                ),
                              ),
                              child: Text(
                                'Save & Continue',
                                style: AppTypography.button.copyWith(
                                  color: Colors.white,
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),

                          const SizedBox(height: 14),

                          // Secondary Text Action ("Go to Home")
                          GestureDetector(
                            onTap: _handleGoHome,
                            behavior: HitTestBehavior.opaque,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 20,
                                vertical: 10,
                              ),
                              child: Text(
                                'Go to Home',
                                style: AppTypography.button.copyWith(
                                  color: AppColors.textSecondary,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                  const SizedBox(height: 12),
                ],
              ),
            ),
          ),

          // 3. Party-Popper Confetti Burst Overlay
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedBuilder(
                animation: _confettiController,
                builder: (context, _) {
                  if (_confettiController.value >= 1.0) {
                    return const SizedBox.shrink();
                  }
                  return CustomPaint(
                    painter: _PartyPopperPainter(
                      progress: _confettiController.value,
                      particles: _particles,
                    ),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHealthMetricColumn({
    required IconData icon,
    required Color iconColor,
    required String label,
    required String value,
    required String target,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: iconColor, size: 15),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.bodyMedium.copyWith(
                  color: AppColors.textSecondary,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: 2),
            const Icon(
              Icons.chevron_right_rounded,
              color: AppColors.textMuted,
              size: 14,
            ),
          ],
        ),
        const SizedBox(height: 8),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            value,
            style: AppTypography.base.copyWith(
              color: AppColors.textPrimary,
              fontSize: 24,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.5,
              height: 1.05,
            ),
          ),
        ),
        const SizedBox(height: 3),
        Text(
          target,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppTypography.bodySmall.copyWith(
            color: AppColors.textMuted,
            fontSize: 12,
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    );
  }
}

enum _ConfettiShape { ribbon, rect, dot }

class _ConfettiParticle {
  final double originX;
  final double originY;
  final double vx;
  final double vy;
  final double gravity;
  final double swayAmplitude;
  final double swayFrequency;
  final double phase;
  final double spinSpeed;
  final double size;
  final _ConfettiShape shape;
  final Color color;

  const _ConfettiParticle({
    required this.originX,
    required this.originY,
    required this.vx,
    required this.vy,
    required this.gravity,
    required this.swayAmplitude,
    required this.swayFrequency,
    required this.phase,
    required this.spinSpeed,
    required this.size,
    required this.shape,
    required this.color,
  });
}

/// Paints twin bottom party-popper arcs + central confetti burst with gravity and fade.
class _PartyPopperPainter extends CustomPainter {
  final double progress;
  final List<_ConfettiParticle> particles;

  _PartyPopperPainter({required this.progress, required this.particles});

  @override
  void paint(Canvas canvas, Size size) {
    if (progress <= 0.0 || progress >= 1.0) return;

    // Fade out cleanly during the final 30% of the burst
    final double alpha = progress > 0.7
        ? ((1.0 - progress) / 0.3).clamp(0.0, 1.0)
        : 1.0;

    for (final p in particles) {
      final t = progress;
      final sway =
          math.sin(t * p.swayFrequency * math.pi * 2 + p.phase) *
          p.swayAmplitude *
          t;
      final nx = p.originX + p.vx * t + sway;
      final ny = p.originY + p.vy * t + 0.5 * p.gravity * t * t;

      final x = nx * size.width;
      final y = ny * size.height;

      if (x < -20 || x > size.width + 20 || y < -30 || y > size.height + 20) {
        continue;
      }

      final paint = Paint()
        ..color = p.color.withValues(alpha: alpha)
        ..style = PaintingStyle.fill;

      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(p.phase + p.spinSpeed * t);

      switch (p.shape) {
        case _ConfettiShape.ribbon:
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromCenter(
                center: Offset.zero,
                width: p.size * 1.4,
                height: p.size * 0.45,
              ),
              const Radius.circular(1.5),
            ),
            paint,
          );
        case _ConfettiShape.rect:
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromCenter(
                center: Offset.zero,
                width: p.size * 0.85,
                height: p.size * 0.85,
              ),
              const Radius.circular(1.5),
            ),
            paint,
          );
        case _ConfettiShape.dot:
          canvas.drawCircle(Offset.zero, p.size * 0.38, paint);
      }

      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _PartyPopperPainter oldDelegate) =>
      oldDelegate.progress != progress;
}

/// Paints soft alternating radial sunburst rays behind the emblem.
class _SunburstPainter extends CustomPainter {
  final Color rayColor;
  final Offset centerOffset;

  _SunburstPainter({required this.rayColor, required this.centerOffset});

  @override
  void paint(Canvas canvas, Size size) {
    const int rayCount = 12;
    final maxRadius = math.max(size.width, size.height) * 0.72;
    final raySweep = (2 * math.pi) / (rayCount * 2);

    final shader = RadialGradient(
      center: Alignment.center,
      radius: 1.0,
      colors: [
        rayColor.withValues(alpha: 0.22),
        rayColor.withValues(alpha: 0.08),
        Colors.transparent,
      ],
      stops: const [0.0, 0.45, 1.0],
    ).createShader(Rect.fromCircle(center: centerOffset, radius: maxRadius));

    final paint = Paint()
      ..shader = shader
      ..style = PaintingStyle.fill;

    for (int i = 0; i < rayCount; i++) {
      final startAngle = i * 2 * raySweep - math.pi / 2;
      final path = Path()
        ..moveTo(centerOffset.dx, centerOffset.dy)
        ..arcTo(
          Rect.fromCircle(center: centerOffset, radius: maxRadius),
          startAngle,
          raySweep,
          false,
        )
        ..close();
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _SunburstPainter oldDelegate) =>
      oldDelegate.rayColor != rayColor ||
      oldDelegate.centerOffset != centerOffset;
}

/// Paints stylized geometric celebration sparks above the badge.
class _CelebrationSparksPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final cy = size.height;

    final redPaint = Paint()..color = AppColors.primary;
    final pinkPaint = Paint()..color = AppColors.primaryLight;
    final goldPaint = Paint()..color = AppColors.starGold;

    // Central rising burst shard
    final centerShard = Path()
      ..moveTo(cx, cy - 38)
      ..lineTo(cx + 6, cy - 12)
      ..lineTo(cx, cy - 4)
      ..lineTo(cx - 6, cy - 12)
      ..close();
    canvas.drawPath(centerShard, redPaint);

    // Left angled spark
    final leftShard = Path()
      ..moveTo(cx - 26, cy - 24)
      ..lineTo(cx - 12, cy - 14)
      ..lineTo(cx - 18, cy - 4)
      ..lineTo(cx - 30, cy - 14)
      ..close();
    canvas.drawPath(leftShard, pinkPaint);

    // Right angled spark
    final rightShard = Path()
      ..moveTo(cx + 26, cy - 26)
      ..lineTo(cx + 31, cy - 12)
      ..lineTo(cx + 18, cy - 6)
      ..lineTo(cx + 14, cy - 16)
      ..close();
    canvas.drawPath(rightShard, goldPaint);

    // Small floating accent confetti rectangles
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(cx - 14, cy - 34), width: 6, height: 6),
        const Radius.circular(1.5),
      ),
      goldPaint,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(cx + 14, cy - 38), width: 5, height: 8),
        const Radius.circular(1.5),
      ),
      pinkPaint,
    );
    canvas.drawCircle(Offset(cx, cy - 44), 2.5, goldPaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Paints a 3D-faceted hexagonal medallion matching the reference badge silhouette.
class _HexagonBadgePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final cy = size.height / 2;
    final r = size.width * 0.46;

    Path buildHex(double radius) {
      final path = Path();
      for (int i = 0; i < 6; i++) {
        final angle = (math.pi / 3) * i - math.pi / 2;
        final x = cx + radius * math.cos(angle);
        final y = cy + radius * math.sin(angle);
        if (i == 0) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
      }
      path.close();
      return path;
    }

    // Outer deep rim
    final outerPaint = Paint()
      ..color = const Color(0xFF9E0032)
      ..style = PaintingStyle.fill;
    canvas.drawPath(buildHex(r), outerPaint);

    // Inner faceted face
    final innerPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFFFF6696), AppColors.primary, Color(0xFFB8003A)],
      ).createShader(Rect.fromCircle(center: Offset(cx, cy), radius: r * 0.86))
      ..style = PaintingStyle.fill;
    canvas.drawPath(buildHex(r * 0.86), innerPaint);

    // Crisp rim highlight
    final strokePaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.35)
      ..strokeWidth = 1.6
      ..style = PaintingStyle.stroke;
    canvas.drawPath(buildHex(r * 0.86), strokePaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
