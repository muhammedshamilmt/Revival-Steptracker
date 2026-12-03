import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import '../theme/app_typography.dart';
import 'step_controller.dart';
import 'step_models.dart';

/// Screen displaying accurate daily step counts with progress ring, metrics,
/// and proactive permission & battery optimization notices.
class StepScreen extends StatefulWidget {
  final StepController? controller;

  const StepScreen({super.key, this.controller});

  @override
  State<StepScreen> createState() => _StepScreenState();
}

class _StepScreenState extends State<StepScreen>
    with SingleTickerProviderStateMixin {
  late final StepController _controller;
  late final AnimationController _animController;
  late final Animation<double> _progressAnim;

  @override
  void initState() {
    super.initState();
    _controller = widget.controller ?? StepController();

    _animController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );

    _progressAnim = CurvedAnimation(
      parent: _animController,
      curve: Curves.easeOutCubic,
    );

    _controller.addListener(_onControllerChange);
    _controller.init().then((_) {
      if (mounted) {
        _animController.forward(from: 0.0);
      }
    });
  }

  void _onControllerChange() {
    if (!mounted) return;
    setState(() {});
    _animController.animateTo(
      _controller.progress,
      duration: const Duration(milliseconds: 500),
      curve: Curves.easeOutQuad,
    );
  }

  @override
  void dispose() {
    _controller.removeListener(_onControllerChange);
    if (widget.controller == null) {
      _controller.dispose();
    }
    _animController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0C1929),
      body: SafeArea(
        child: Column(
          children: [
            // Top Navigation Bar
            _buildTopBar(context),

            Expanded(
              child: SingleChildScrollView(
                physics: const BouncingScrollPhysics(),
                padding: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 12.0),
                child: Column(
                  children: [
                    const SizedBox(height: 12),

                    // Notice: Permission Denied
                    if (_controller.permissionDenied) ...[
                      _buildPermissionCard(),
                      const SizedBox(height: 16),
                    ],

                    // Notice: Battery Optimization active on Android
                    if (_controller.isBatteryOptimized) ...[
                      _buildBatteryWarningCard(),
                      const SizedBox(height: 16),
                    ],

                    // Notice: Low Accuracy Sensor / No Hardware Counter
                    if (_controller.availability == StepAvailability.lowAccuracySensor) ...[
                      _buildLowAccuracyCard(),
                      const SizedBox(height: 16),
                    ],

                    // Central Step Progress Ring
                    _buildStepProgressRing(),

                    const SizedBox(height: 36),

                    // Quick Stats Row (Distance, Calories, Goal %)
                    _buildMetricsRow(),

                    const SizedBox(height: 32),

                    // Info / Target Pill
                    _buildGoalInfoCard(),

                    const SizedBox(height: 24),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTopBar(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 8.0),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          IconButton(
            icon: const Icon(Icons.arrow_back_ios_new_rounded, color: Colors.white, size: 20),
            onPressed: () => Navigator.of(context).maybePop(),
          ),
          Text(
            'Daily Pedometer',
            style: AppTypography.base.copyWith(
              color: Colors.white,
              fontSize: 18,
              fontWeight: FontWeight.w700,
            ),
          ),
          IconButton(
            icon: const Icon(Icons.refresh_rounded, color: Colors.white70, size: 22),
            onPressed: () {
              HapticFeedback.lightImpact();
              _controller.refresh();
            },
          ),
        ],
      ),
    );
  }

  Widget _buildStepProgressRing() {
    return AnimatedBuilder(
      animation: _progressAnim,
      builder: (context, _) {
        final progress = _progressAnim.value;
        return Stack(
          alignment: Alignment.center,
          children: [
            // Outer Ring Custom Paint
            CustomPaint(
              size: const Size(260, 260),
              painter: _StepRingPainter(
                progress: progress,
                trackColor: Colors.white.withValues(alpha: 0.08),
                gradientColors: const [
                  Color(0xFF00F0FF),
                  Color(0xFF8A2BE2),
                  Color(0xFFFF007A),
                ],
              ),
            ),

            // Inner Content
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.directions_walk_rounded,
                  color: Color(0xFF00F0FF),
                  size: 32,
                ),
                const SizedBox(height: 8),
                Text(
                  _formatNumber(_controller.stepsToday),
                  style: AppTypography.base.copyWith(
                    color: Colors.white,
                    fontSize: 48,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -1.0,
                  ),
                ),
                Text(
                  'Steps Today',
                  style: AppTypography.base.copyWith(
                    color: const Color(0xFF8E8F96),
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Text(
                    'Goal: ${_formatNumber(_controller.dailyGoal)}',
                    style: AppTypography.base.copyWith(
                      color: const Color(0xFF00F0FF),
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }

  Widget _buildMetricsRow() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      decoration: BoxDecoration(
        color: const Color(0xFF132235),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.08),
          width: 1.0,
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: [
          _buildMetricItem(
            value: _controller.distanceKm.toStringAsFixed(2),
            unit: 'km',
            label: 'Distance',
            icon: Icons.route_rounded,
            color: const Color(0xFF00F0FF),
          ),
          Container(height: 36, width: 1, color: Colors.white12),
          _buildMetricItem(
            value: '${_controller.estimatedCalories}',
            unit: 'kcal',
            label: 'Calories',
            icon: Icons.local_fire_department_rounded,
            color: const Color(0xFFFF5252),
          ),
          Container(height: 36, width: 1, color: Colors.white12),
          _buildMetricItem(
            value: '${(_controller.progress * 100).round()}',
            unit: '%',
            label: 'Goal',
            icon: Icons.stars_rounded,
            color: const Color(0xFFFFB300),
          ),
        ],
      ),
    );
  }

  Widget _buildMetricItem({
    required String value,
    required String unit,
    required String label,
    required IconData icon,
    required Color color,
  }) {
    return Column(
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text(
              value,
              style: AppTypography.base.copyWith(
                color: Colors.white,
                fontSize: 22,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(width: 2),
            Text(
              unit,
              style: AppTypography.base.copyWith(
                color: Colors.white54,
                fontSize: 12,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 12, color: color),
            const SizedBox(width: 4),
            Text(
              label,
              style: AppTypography.base.copyWith(
                color: const Color(0xFF8E8F96),
                fontSize: 11,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildGoalInfoCard() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF0F1E30),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.05),
        ),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: const Color(0xFF00F0FF).withValues(alpha: 0.12),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.health_and_safety_rounded,
              color: Color(0xFF00F0FF),
              size: 24,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Native Hardware Accuracy',
                  style: AppTypography.base.copyWith(
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Steps are directly counted by your phone motion coprocessor in the background with zero battery drain.',
                  style: AppTypography.base.copyWith(
                    color: const Color(0xFF8E8F96),
                    fontSize: 12,
                    fontWeight: FontWeight.w400,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPermissionCard() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF2A151C),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFFF0050).withValues(alpha: 0.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.warning_amber_rounded, color: Color(0xFFFF0050), size: 20),
              const SizedBox(width: 8),
              Text(
                'Permission Required',
                style: AppTypography.base.copyWith(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                  fontSize: 14,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Activity Recognition permission is needed to access your phone step sensor.',
            style: AppTypography.base.copyWith(
              color: Colors.white70,
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              TextButton(
                onPressed: () => openAppSettings(),
                child: const Text('Open Settings', style: TextStyle(color: Color(0xFFFF0050))),
              ),
              const Spacer(),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFFF0050),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                ),
                onPressed: () => _controller.retryPermission(),
                child: const Text('Try Again'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildBatteryWarningCard() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF2B2211),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFFFB300).withValues(alpha: 0.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.battery_alert_rounded, color: Color(0xFFFFB300), size: 20),
              const SizedBox(width: 8),
              Text(
                'Battery Optimization Notice',
                style: AppTypography.base.copyWith(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                  fontSize: 14,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Aggressive battery savers may suspend step counting while the phone is locked. Tap Fix to grant background exemption.',
            style: AppTypography.base.copyWith(
              color: Colors.white70,
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerRight,
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFFFB300),
                foregroundColor: Colors.black,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              ),
              onPressed: () => _controller.requestBatteryExemption(),
              child: const Text('Fix Exemption'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLowAccuracyCard() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF1E2028),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white12),
      ),
      child: Row(
        children: [
          const Icon(Icons.info_outline_rounded, color: Colors.white54, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'No hardware step counter detected on this device. Using accelerometer fallback (may be less accurate).',
              style: AppTypography.base.copyWith(
                color: Colors.white70,
                fontSize: 12,
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _formatNumber(int n) {
    return n.toString().replaceAllMapped(
      RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'),
      (Match m) => '${m[1]},',
    );
  }
}

class _StepRingPainter extends CustomPainter {
  final double progress;
  final Color trackColor;
  final List<Color> gradientColors;

  _StepRingPainter({
    required this.progress,
    required this.trackColor,
    required this.gradientColors,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (size.width - 24) / 2;
    const strokeWidth = 14.0;

    // 1. Background Track
    final trackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth;

    canvas.drawCircle(center, radius, trackPaint);

    if (progress <= 0.0) return;

    // 2. Active Gradient Arc
    final sweepAngle = 2 * math.pi * progress.clamp(0.0, 1.0);
    const startAngle = -math.pi / 2;

    final rect = Rect.fromCircle(center: center, radius: radius);
    final gradient = SweepGradient(
      startAngle: 0.0,
      endAngle: 2 * math.pi,
      colors: gradientColors,
      transform: const GradientRotation(-math.pi / 2),
    );

    final activePaint = Paint()
      ..shader = gradient.createShader(rect)
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = strokeWidth;

    canvas.drawArc(rect, startAngle, sweepAngle, false, activePaint);
  }

  @override
  bool shouldRepaint(covariant _StepRingPainter oldDelegate) =>
      oldDelegate.progress != progress;
}
