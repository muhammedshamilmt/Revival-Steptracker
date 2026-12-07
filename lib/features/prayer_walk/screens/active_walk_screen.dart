import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import '../../../services/google_maps_config.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_typography.dart';
import '../providers/prayer_walk_provider.dart';
import '../services/pedometer_service.dart';
import 'walk_summary_screen.dart';

class ActiveWalkScreen extends StatefulWidget {
  final PrayerWalkProvider provider;

  const ActiveWalkScreen({super.key, required this.provider});

  static Route<void> route(PrayerWalkProvider provider) {
    return PageRouteBuilder<void>(
      pageBuilder: (context, animation, secondaryAnimation) =>
          ActiveWalkScreen(provider: provider),
      transitionsBuilder: (context, animation, secondaryAnimation, child) {
        final slide = Tween<Offset>(
          begin: const Offset(0.0, 1.0),
          end: Offset.zero,
        ).animate(
          CurvedAnimation(parent: animation, curve: Curves.easeOutCubic),
        );
        return SlideTransition(position: slide, child: child);
      },
      transitionDuration: const Duration(milliseconds: 320),
    );
  }

  @override
  State<ActiveWalkScreen> createState() => _ActiveWalkScreenState();
}

class _ActiveWalkScreenState extends State<ActiveWalkScreen> {
  GoogleMapController? _mapController;
  int _lastFollowedPointCount = 0;
  bool _autoFollowEnabled = true;
  double? _userZoom;
  DateTime? _lastCameraAnimAt;

  @override
  void dispose() {
    _mapController?.dispose();
    super.dispose();
  }

  void _recenterOnPosition(LatLng pos, double heading, {bool force = false}) {
    final now = DateTime.now();
    if (!force &&
        _lastCameraAnimAt != null &&
        now.difference(_lastCameraAnimAt!) <
            const Duration(milliseconds: 1400)) {
      return;
    }
    _lastCameraAnimAt = now;
    _mapController?.animateCamera(
      CameraUpdate.newCameraPosition(
        CameraPosition(
          target: pos,
          zoom: _userZoom ?? 17.2,
          tilt: 60.0,
          bearing: heading,
        ),
      ),
    );
  }

  String _formatDuration(int seconds) {
    final mins = (seconds ~/ 60).toString().padLeft(2, '0');
    final secs = (seconds % 60).toString().padLeft(2, '0');
    return '$mins:$secs';
  }

  String _formatPace(double distanceKm, int seconds) {
    if (distanceKm <= 0.005 || seconds <= 0) return "--'--\"";
    final paceMin = (seconds / 60.0) / distanceKm;
    if (paceMin.isInfinite || paceMin.isNaN || paceMin > 60.0) return "--'--\"";
    final mins = paceMin.floor();
    final secs = ((paceMin - mins) * 60).round();
    return "$mins'${secs.toString().padLeft(2, '0')}\"";
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.provider,
      builder: (context, _) {
        final provider = widget.provider;
        final routePoints = provider.liveRoutePoints;
        final currentPos = routePoints.isNotEmpty
            ? routePoints.last
            : const LatLng(
                GoogleMapsConfig.defaultLat,
                GoogleMapsConfig.defaultLng,
              );

        // Gently track the walker on each new GPS point only when auto-follow is enabled
        if (_autoFollowEnabled &&
            _mapController != null &&
            routePoints.length > _lastFollowedPointCount &&
            !provider.isPaused) {
          _lastFollowedPointCount = routePoints.length;
          _recenterOnPosition(currentPos, provider.currentHeading);
        } else if (routePoints.length > _lastFollowedPointCount) {
          _lastFollowedPointCount = routePoints.length;
        }

        final polylines = <Polyline>{};
        if (routePoints.length >= 2) {
          polylines.add(
            Polyline(
              polylineId: const PolylineId('walk_core'),
              points: routePoints,
              width: 5,
              color: AppColors.primary,
              startCap: Cap.roundCap,
              endCap: Cap.roundCap,
              jointType: JointType.round,
              zIndex: 2,
            ),
          );
        }

        return Scaffold(
          backgroundColor: AppColors.background,
          body: Stack(
            children: [
              // 1. Live Google Maps Route Layer (3D buildings + native location dot, no arrow marker)
              Listener(
                onPointerDown: (_) {
                  if (_autoFollowEnabled) {
                    setState(() => _autoFollowEnabled = false);
                  }
                },
                child: GoogleMap(
                  initialCameraPosition: CameraPosition(
                    target: currentPos,
                    zoom: 17.2,
                    tilt: 60.0,
                  ),
                  buildingsEnabled: true,
                  compassEnabled: false,
                  mapToolbarEnabled: false,
                  zoomControlsEnabled: false,
                  myLocationEnabled: true,
                  myLocationButtonEnabled: false,
                  padding: const EdgeInsets.only(bottom: 260),
                  polylines: polylines,
                  markers: const {},
                  onCameraMove: (pos) => _userZoom = pos.zoom,
                  onMapCreated: (controller) {
                    _mapController = controller;
                  },
                ),
              ),

              // 2. Top Header Bar with Close/Back and Status Pill
              SafeArea(
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      // Back/Minimize Button
                      GestureDetector(
                        onTap: () => Navigator.of(context).pop(),
                        child: Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.65),
                            shape: BoxShape.circle,
                            border: Border.all(color: AppColors.cardBorder),
                          ),
                          child: const Icon(
                            Icons.arrow_back,
                            color: Colors.white,
                            size: 20,
                          ),
                        ),
                      ),

                      // Status Badge (Pedometer & GPS health)
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 8),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.75),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: AppColors.cardBorder),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 8,
                              height: 8,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: provider.isPaused
                                    ? Colors.amber
                                    : (provider.pedometerStatus ==
                                            PedometerStatus.unavailable
                                        ? Colors.orange
                                        : Colors.greenAccent),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              provider.isPaused
                                  ? 'Paused'
                                  : (provider.pedometerStatus ==
                                          PedometerStatus.unavailable
                                      ? 'Sensor N/A (GPS Only)'
                                      : 'Native Step Sensor Active'),
                              style: AppTypography.bodySmall.copyWith(
                                color: Colors.white,
                                fontWeight: FontWeight.w600,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),

                      // Toggle Auto-Follow on Location Button
                      GestureDetector(
                        onTap: () {
                          HapticFeedback.lightImpact();
                          final next = !_autoFollowEnabled;
                          setState(() => _autoFollowEnabled = next);
                          if (next) {
                            _recenterOnPosition(
                              currentPos,
                              provider.currentHeading,
                              force: true,
                            );
                          }
                        },
                        child: Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.72),
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: _autoFollowEnabled
                                  ? AppColors.primary
                                  : AppColors.cardBorder,
                              width: _autoFollowEnabled ? 1.8 : 1.0,
                            ),
                          ),
                          child: Icon(
                            _autoFollowEnabled
                                ? Icons.gps_fixed_rounded
                                : Icons.gps_not_fixed_rounded,
                            color: _autoFollowEnabled
                                ? AppColors.primary
                                : Colors.white,
                            size: 20,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              // 3. Error Banner if sensor is unavailable or permission denied
              if (provider.errorMessage != null)
                Positioned(
                  top: 90,
                  left: 16,
                  right: 16,
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.redAccent.withValues(alpha: 0.9),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.warning_amber_rounded,
                          color: Colors.white,
                          size: 20,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            provider.errorMessage!,
                            style: AppTypography.bodySmall
                                .copyWith(color: Colors.white),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

              // 4. Bottom HUD Card with Metrics and Controls
              Positioned(
                bottom: 0,
                left: 0,
                right: 0,
                child: Container(
                  padding: const EdgeInsets.fromLTRB(24, 20, 24, 34),
                  decoration: BoxDecoration(
                    color: AppColors.background.withValues(alpha: 0.94),
                    borderRadius:
                        const BorderRadius.vertical(top: Radius.circular(28)),
                    border: const Border(
                      top: BorderSide(color: AppColors.cardBorder, width: 1.5),
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.8),
                        blurRadius: 30,
                        spreadRadius: 10,
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Big Central Step Counter
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: [
                          Text(
                            '${provider.totalSteps}',
                            style: AppTypography.heading1.copyWith(
                              fontSize: 52,
                              fontWeight: FontWeight.w900,
                              color: AppColors.textPrimary,
                              letterSpacing: -1.0,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            'STEPS',
                            style: AppTypography.labelSmall.copyWith(
                              color: AppColors.primaryLight,
                              fontWeight: FontWeight.bold,
                              letterSpacing: 1.2,
                            ),
                          ),
                        ],
                      ),

                      const SizedBox(height: 18),

                      // Metrics Row: Distance · Duration · Pace
                      Container(
                        padding: const EdgeInsets.symmetric(
                            vertical: 14, horizontal: 16),
                        decoration: BoxDecoration(
                          color: AppColors.surface,
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(color: AppColors.cardBorder),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceAround,
                          children: [
                            _buildStatItem(
                              'DISTANCE',
                              '${provider.distanceKm.toStringAsFixed(2)} km',
                            ),
                            Container(
                              width: 1,
                              height: 28,
                              color: AppColors.cardBorder,
                            ),
                            _buildStatItem(
                              'TIME',
                              _formatDuration(provider.activeDurationSeconds),
                            ),
                            Container(
                              width: 1,
                              height: 28,
                              color: AppColors.cardBorder,
                            ),
                            _buildStatItem(
                              'PACE',
                              _formatPace(
                                provider.distanceKm,
                                provider.activeDurationSeconds,
                              ),
                            ),
                          ],
                        ),
                      ),

                      const SizedBox(height: 24),

                      // Controls: Pause / Resume / Finish
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          GestureDetector(
                            onTap: () {
                              HapticFeedback.heavyImpact();
                              if (provider.isPaused) {
                                provider.resumeWalk();
                              } else {
                                provider.pauseWalk();
                              }
                            },
                            child: Container(
                              width: 68,
                              height: 68,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: provider.isPaused
                                    ? Colors.green
                                    : Colors.amber.shade700,
                                boxShadow: [
                                  BoxShadow(
                                    color: (provider.isPaused
                                            ? Colors.green
                                            : Colors.amber)
                                        .withValues(alpha: 0.4),
                                    blurRadius: 16,
                                  ),
                                ],
                              ),
                              child: Icon(
                                provider.isPaused
                                    ? Icons.play_arrow_rounded
                                    : Icons.pause_rounded,
                                color: Colors.white,
                                size: 36,
                              ),
                            ),
                          ),
                          const SizedBox(width: 24),
                          GestureDetector(
                            onTap: () async {
                              HapticFeedback.heavyImpact();
                              final confirmed =
                                  await _showFinishDialog(context);
                              if (confirmed == true && context.mounted) {
                                final finishedWalk =
                                    await provider.finishWalk();
                                if (finishedWalk != null && context.mounted) {
                                  Navigator.of(context).pushReplacement(
                                    WalkSummaryScreen.route(finishedWalk),
                                  );
                                }
                              }
                            },
                            child: Container(
                              width: 68,
                              height: 68,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: AppColors.primary,
                                boxShadow: [
                                  BoxShadow(
                                    color: AppColors.primary
                                        .withValues(alpha: 0.5),
                                    blurRadius: 20,
                                  ),
                                ],
                              ),
                              child: const Icon(
                                Icons.stop_rounded,
                                color: Colors.white,
                                size: 36,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildStatItem(String label, String value) {
    return Column(
      children: [
        Text(
          value,
          style: AppTypography.heading3.copyWith(
            color: AppColors.textPrimary,
            fontSize: 18,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          style: AppTypography.labelSmall.copyWith(
            color: AppColors.textMuted,
            fontSize: 10,
            letterSpacing: 1.0,
          ),
        ),
      ],
    );
  }

  Future<bool?> _showFinishDialog(BuildContext context) {
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: Text(
          'Finish Prayer Walk?',
          style: AppTypography.heading3.copyWith(color: Colors.white),
        ),
        content: Text(
          'Your total steps, GPS distance, and prayer route will be saved.',
          style:
              AppTypography.bodyMedium.copyWith(color: AppColors.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(
              'Cancel',
              style: AppTypography.button.copyWith(color: AppColors.textMuted),
            ),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary),
            child: Text(
              'Finish',
              style: AppTypography.button.copyWith(color: Colors.white),
            ),
          ),
        ],
      ),
    );
  }
}
