import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_typography.dart';
import '../data/models/prayer_walk.dart';
import '../providers/prayer_walk_provider.dart';
import 'active_walk_screen.dart';
import 'walk_summary_screen.dart';

class WalkHomeScreen extends StatefulWidget {
  final PrayerWalkProvider? provider;

  const WalkHomeScreen({super.key, this.provider});

  @override
  State<WalkHomeScreen> createState() => _WalkHomeScreenState();
}

class _WalkHomeScreenState extends State<WalkHomeScreen> {
  late final PrayerWalkProvider _provider;

  @override
  void initState() {
    super.initState();
    _provider = widget.provider ?? PrayerWalkProvider();
  }

  Future<void> _startWalk() async {
    HapticFeedback.heavyImpact();
    final success = await _provider.startWalk();
    if (success && mounted) {
      Navigator.of(context).push(ActiveWalkScreen.route(_provider));
    }
  }

  String _formatDate(DateTime dt) {
    return '${dt.day}/${dt.month}/${dt.year} ${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
  }

  String _formatDuration(int seconds) {
    final mins = seconds ~/ 60;
    final secs = seconds % 60;
    return '${mins}m ${secs}s';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: ListenableBuilder(
        listenable: _provider,
        builder: (context, _) {
          final history = _provider.historyWalks;
          final totalAllSteps = history.fold<int>(0, (sum, w) => sum + w.totalSteps);
          final totalAllDistanceKm = history.fold<double>(0.0, (sum, w) => sum + w.distanceKm);

          return SafeArea(
            child: CustomScrollView(
              slivers: [
                // Header
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 20, 20, 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'PRAYER WALK',
                                  style: AppTypography.labelSmall.copyWith(
                                    color: AppColors.primaryLight,
                                    letterSpacing: 2.0,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'Step With Purpose',
                                  style: AppTypography.heading1.copyWith(
                                    color: AppColors.textPrimary,
                                    fontSize: 28,
                                  ),
                                ),
                              ],
                            ),
                            // Quick status pill if already active
                            if (_provider.isTracking)
                              GestureDetector(
                                onTap: () {
                                  Navigator.of(context).push(ActiveWalkScreen.route(_provider));
                                },
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                  decoration: BoxDecoration(
                                    color: AppColors.primary.withValues(alpha: 0.2),
                                    borderRadius: BorderRadius.circular(16),
                                    border: Border.all(color: AppColors.primary),
                                  ),
                                  child: Row(
                                    children: [
                                      const Icon(Icons.circle, color: AppColors.primary, size: 8),
                                      const SizedBox(width: 6),
                                      Text(
                                        'Live Walk',
                                        style: AppTypography.bodySmall.copyWith(
                                          color: AppColors.primaryLight,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                          ],
                        ),

                        const SizedBox(height: 20),

                        // Lifetime Stats Banner
                        Container(
                          padding: const EdgeInsets.all(20),
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              colors: [Color(0xFF25262D), Color(0xFF1B1C22)],
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                            ),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: AppColors.cardBorder),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceAround,
                            children: [
                              _buildLifetimeMetric('$totalAllSteps', 'Total Steps', Icons.directions_walk),
                              Container(width: 1, height: 36, color: AppColors.cardBorder),
                              _buildLifetimeMetric(totalAllDistanceKm.toStringAsFixed(1), 'Total Km', Icons.map_outlined),
                              Container(width: 1, height: 36, color: AppColors.cardBorder),
                              _buildLifetimeMetric('${history.length}', 'Walks', Icons.favorite_border),
                            ],
                          ),
                        ),

                        const SizedBox(height: 24),

                        // Giant Start Walk Action Card
                        GestureDetector(
                          onTap: _startWalk,
                          child: Container(
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(vertical: 22, horizontal: 24),
                            decoration: BoxDecoration(
                              gradient: AppColors.primaryGradient,
                              borderRadius: BorderRadius.circular(22),
                              boxShadow: [
                                BoxShadow(
                                  color: AppColors.primary.withValues(alpha: 0.4),
                                  blurRadius: 20,
                                  offset: const Offset(0, 8),
                                ),
                              ],
                            ),
                            child: Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: Colors.white.withValues(alpha: 0.2),
                                    shape: BoxShape.circle,
                                  ),
                                  child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 32),
                                ),
                                const SizedBox(width: 16),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Start Prayer Walk',
                                        style: AppTypography.heading2.copyWith(
                                          color: Colors.white,
                                          fontWeight: FontWeight.bold,
                                          fontSize: 20,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        'Native pedometer · GPS route · Cloud sync',
                                        style: AppTypography.bodySmall.copyWith(
                                          color: Colors.white.withValues(alpha: 0.85),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const Icon(Icons.arrow_forward_ios, color: Colors.white, size: 18),
                              ],
                            ),
                          ),
                        ),

                        const SizedBox(height: 28),

                        Text(
                          'Recent Prayer Walks',
                          style: AppTypography.heading3.copyWith(color: AppColors.textPrimary),
                        ),
                      ],
                    ),
                  ),
                ),

                // History List
                if (history.isEmpty)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 20),
                      child: Center(
                        child: Column(
                          children: [
                            Icon(Icons.directions_walk_outlined, size: 48, color: AppColors.textMuted),
                            const SizedBox(height: 12),
                            Text(
                              'No prayer walks yet',
                              style: AppTypography.bodyMedium.copyWith(color: AppColors.textMuted),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Tap Start Prayer Walk to begin your journey',
                              style: AppTypography.bodySmall.copyWith(color: AppColors.textDisabled),
                            ),
                          ],
                        ),
                      ),
                    ),
                  )
                else
                  SliverPadding(
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                    sliver: SliverList(
                      delegate: SliverChildBuilderDelegate(
                        (context, index) {
                          final walk = history[index];
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: _buildHistoryCard(context, walk),
                          );
                        },
                        childCount: history.length,
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildLifetimeMetric(String value, String label, IconData icon) {
    return Column(
      children: [
        Icon(icon, color: AppColors.primaryLight, size: 20),
        const SizedBox(height: 6),
        Text(
          value,
          style: AppTypography.heading3.copyWith(
            color: AppColors.textPrimary,
            fontWeight: FontWeight.bold,
          ),
        ),
        Text(
          label,
          style: AppTypography.bodySmall.copyWith(color: AppColors.textMuted, fontSize: 11),
        ),
      ],
    );
  }

  Widget _buildHistoryCard(BuildContext context, PrayerWalk walk) {
    return GestureDetector(
      onTap: () {
        Navigator.of(context).push(WalkSummaryScreen.route(walk));
      },
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.cardBorder),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.surfaceLight,
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Icon(Icons.directions_walk, color: AppColors.primary, size: 24),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${walk.totalSteps} steps',
                    style: AppTypography.bodyMedium.copyWith(
                      color: AppColors.textPrimary,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${walk.distanceKm.toStringAsFixed(2)} km · ${_formatDuration(walk.durationSeconds)}',
                    style: AppTypography.bodySmall.copyWith(color: AppColors.textSecondary),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    _formatDate(walk.startedAt),
                    style: AppTypography.labelSmall.copyWith(color: AppColors.textMuted, fontSize: 10),
                  ),
                ],
              ),
            ),
            Icon(
              walk.isSynced ? Icons.cloud_done : Icons.cloud_off,
              size: 16,
              color: walk.isSynced ? Colors.greenAccent : AppColors.textMuted,
            ),
            const SizedBox(width: 8),
            const Icon(Icons.chevron_right, color: AppColors.textMuted, size: 20),
          ],
        ),
      ),
    );
  }
}
