import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import '../../../services/mapbox_config.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_typography.dart';
import '../data/models/prayer_walk.dart';
import '../data/models/walk_segment.dart';
import '../data/repositories/prayer_walk_repository.dart';

class WalkSummaryScreen extends StatefulWidget {
  final PrayerWalk walk;

  const WalkSummaryScreen({super.key, required this.walk});

  static Route<void> route(PrayerWalk walk) {
    return CupertinoPageRoute(
      builder: (_) => WalkSummaryScreen(walk: walk),
    );
  }

  @override
  State<WalkSummaryScreen> createState() => _WalkSummaryScreenState();
}

class _WalkSummaryScreenState extends State<WalkSummaryScreen> {
  final PrayerWalkRepository _repository = PrayerWalkRepository();
  List<LatLng> _routeCoordinates = [];
  List<WalkSegment> _segments = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadWalkDetails();
  }

  Future<void> _loadWalkDetails() async {
    final locations = await _repository.getLocations(widget.walk.id);
    final segments = await _repository.getSegments(widget.walk.id);

    if (mounted) {
      setState(() {
        _routeCoordinates = locations.map((l) => LatLng(l.latitude, l.longitude)).toList();
        _segments = segments;
        _isLoading = false;
      });
    }
  }

  String _formatDuration(int seconds) {
    final hrs = seconds ~/ 3600;
    final mins = (seconds % 3600) ~/ 60;
    final secs = seconds % 60;
    if (hrs > 0) {
      return '${hrs}h ${mins}m ${secs}s';
    }
    return '${mins}m ${secs}s';
  }

  String _formatPace(double paceMinPerKm) {
    if (paceMinPerKm <= 0.0 || paceMinPerKm.isInfinite || paceMinPerKm.isNaN) {
      return "--'--\"";
    }
    final mins = paceMinPerKm.floor();
    final secs = ((paceMinPerKm - mins) * 60).round();
    return "$mins'${secs.toString().padLeft(2, '0')}\"";
  }

  @override
  Widget build(BuildContext context) {
    final walk = widget.walk;
    final initialCenter = _routeCoordinates.isNotEmpty
        ? _routeCoordinates.first
        : const LatLng(MapboxConfig.defaultLat, MapboxConfig.defaultLng);

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.close, color: Colors.white),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text(
          'Prayer Walk Summary',
          style: AppTypography.heading3.copyWith(color: AppColors.textPrimary),
        ),
        centerTitle: true,
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator(color: AppColors.primary))
          : SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Map Route Preview
                  ClipRRect(
                    borderRadius: BorderRadius.circular(20),
                    child: Container(
                      height: 240,
                      decoration: BoxDecoration(
                        color: AppColors.surface,
                        border: Border.all(color: AppColors.cardBorder),
                      ),
                      child: Stack(
                        children: [
                          FlutterMap(
                            options: MapOptions(
                              initialCenter: initialCenter,
                              initialZoom: 15.0,
                              interactionOptions: const InteractionOptions(
                                flags: InteractiveFlag.pinchZoom | InteractiveFlag.drag,
                              ),
                            ),
                            children: [
                              TileLayer(
                                urlTemplate: MapboxConfig.getTileUrl(styleId: MapboxConfig.customStyle),
                                additionalOptions: {
                                  'accessToken': MapboxConfig.accessToken,
                                },
                              ),
                              if (_routeCoordinates.isNotEmpty)
                                PolylineLayer(
                                  polylines: [
                                    Polyline(
                                      points: _routeCoordinates,
                                      strokeWidth: 4.5,
                                      color: AppColors.primary,
                                    ),
                                  ],
                                ),
                              if (_routeCoordinates.isNotEmpty)
                                MarkerLayer(
                                  markers: [
                                    Marker(
                                      point: _routeCoordinates.first,
                                      child: const Icon(Icons.trip_origin, color: Colors.green, size: 24),
                                    ),
                                    Marker(
                                      point: _routeCoordinates.last,
                                      child: const Icon(Icons.location_on, color: AppColors.primary, size: 28),
                                    ),
                                  ],
                                ),
                            ],
                          ),
                          Positioned(
                            top: 12,
                            right: 12,
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.7),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: AppColors.cardBorder),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    walk.isSynced ? Icons.cloud_done : Icons.cloud_off,
                                    size: 14,
                                    color: walk.isSynced ? Colors.greenAccent : AppColors.textMuted,
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    walk.isSynced ? 'Synced to Cloud' : 'Saved Locally',
                                    style: AppTypography.bodySmall.copyWith(
                                      color: walk.isSynced ? Colors.greenAccent : AppColors.textMuted,
                                      fontSize: 11,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                  const SizedBox(height: 24),

                  // Big Stats Cards
                  Row(
                    children: [
                      Expanded(
                        child: _buildMetricCard(
                          title: 'STEPS',
                          value: '${walk.totalSteps}',
                          unit: 'steps',
                          icon: Icons.directions_walk,
                          accentColor: AppColors.primary,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: _buildMetricCard(
                          title: 'DISTANCE',
                          value: walk.distanceKm.toStringAsFixed(2),
                          unit: 'km',
                          icon: Icons.straighten,
                          accentColor: Colors.cyanAccent,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: _buildMetricCard(
                          title: 'DURATION',
                          value: _formatDuration(walk.durationSeconds),
                          unit: 'active time',
                          icon: Icons.timer_outlined,
                          accentColor: Colors.amberAccent,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: _buildMetricCard(
                          title: 'AVG PACE',
                          value: _formatPace(walk.averagePaceMinPerKm),
                          unit: '/km',
                          icon: Icons.speed,
                          accentColor: Colors.greenAccent,
                        ),
                      ),
                    ],
                  ),

                  const SizedBox(height: 24),

                  // Tracking Integrity & Metadata Box
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: AppColors.cardBorder),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Sensing & Accuracy Safeguards',
                          style: AppTypography.bodyMedium.copyWith(
                            color: AppColors.textPrimary,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 10),
                        _buildIntegrityRow('Authoritative Pedometer', walk.platform == 'iOS' ? 'Apple CMPedometer' : 'Android TYPE_STEP_COUNTER'),
                        _buildIntegrityRow('GPS Route Distance', '${walk.distanceMeters.toStringAsFixed(1)} m'),
                        _buildIntegrityRow('Step Length (Est.)', '${walk.estimatedStepLengthMeters.toStringAsFixed(2)} m/step'),
                        _buildIntegrityRow('Tracking Intervals', '${_segments.isEmpty ? 1 : _segments.length} segment(s) recorded'),
                      ],
                    ),
                  ),

                  const SizedBox(height: 32),

                  // Done Button
                  ElevatedButton(
                    onPressed: () => Navigator.of(context).pop(),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    ),
                    child: Text(
                      'Done',
                      style: AppTypography.button.copyWith(color: Colors.white, fontSize: 16),
                    ),
                  ),
                  const SizedBox(height: 20),
                ],
              ),
            ),
    );
  }

  Widget _buildMetricCard({
    required String title,
    required String value,
    required String unit,
    required IconData icon,
    required Color accentColor,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 18, color: accentColor),
              const SizedBox(width: 8),
              Text(
                title,
                style: AppTypography.labelSmall.copyWith(
                  color: AppColors.textMuted,
                  letterSpacing: 1.1,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            value,
            style: AppTypography.heading2.copyWith(
              color: AppColors.textPrimary,
              fontWeight: FontWeight.bold,
            ),
          ),
          Text(
            unit,
            style: AppTypography.bodySmall.copyWith(color: AppColors.textSecondary),
          ),
        ],
      ),
    );
  }

  Widget _buildIntegrityRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: AppTypography.bodySmall.copyWith(color: AppColors.textMuted)),
          Text(value, style: AppTypography.bodySmall.copyWith(color: AppColors.textPrimary, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}
