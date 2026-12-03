import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import '../services/route_navigation_service.dart';
import '../theme/app_typography.dart';

/// Modal bottom sheet allowing users to set Start Location and Destination/End Location,
/// search places, pick quick presets, preview distance/time, and visualize the route on the map.
class RouteDestinationSheet extends StatefulWidget {
  final double currentLat;
  final double currentLng;
  final PlannedRoute? existingRoute;
  final Function(PlannedRoute route) onRouteSelected;
  final VoidCallback onRouteCleared;
  final VoidCallback? onSelectOnMapRequested;

  const RouteDestinationSheet({
    super.key,
    required this.currentLat,
    required this.currentLng,
    this.existingRoute,
    required this.onRouteSelected,
    required this.onRouteCleared,
    this.onSelectOnMapRequested,
  });

  static Future<void> show({
    required BuildContext context,
    required double currentLat,
    required double currentLng,
    PlannedRoute? existingRoute,
    required Function(PlannedRoute route) onRouteSelected,
    required VoidCallback onRouteCleared,
    VoidCallback? onSelectOnMapRequested,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => RouteDestinationSheet(
        currentLat: currentLat,
        currentLng: currentLng,
        existingRoute: existingRoute,
        onRouteSelected: onRouteSelected,
        onRouteCleared: onRouteCleared,
        onSelectOnMapRequested: onSelectOnMapRequested,
      ),
    );
  }

  @override
  State<RouteDestinationSheet> createState() => _RouteDestinationSheetState();
}

class _RouteDestinationSheetState extends State<RouteDestinationSheet> {
  final RouteNavigationService _routeService = RouteNavigationService();
  final TextEditingController _searchController = TextEditingController();

  late RouteLocation _startLocation;
  RouteLocation? _selectedDestination;
  PlannedRoute? _calculatedRoute;

  List<RouteLocation> _searchResults = [];
  bool _isSearching = false;
  bool _isCalculating = false;
  Timer? _debounceTimer;

  @override
  void initState() {
    super.initState();
    _startLocation = RouteLocation(
      name: 'Current Location',
      address: 'GPS (${widget.currentLat.toStringAsFixed(4)}, ${widget.currentLng.toStringAsFixed(4)})',
      latitude: widget.currentLat,
      longitude: widget.currentLng,
    );

    if (widget.existingRoute != null) {
      _selectedDestination = widget.existingRoute!.destination;
      _calculatedRoute = widget.existingRoute;
      _searchController.text = _selectedDestination!.name;
    }

    // Preload nearby real landmarks / POIs
    _loadInitialPresets();
  }

  void _loadInitialPresets() async {
    final presets = await _routeService.getNearbyPlaces(
      widget.currentLat,
      widget.currentLng,
    );
    if (mounted && _searchResults.isEmpty) {
      setState(() {
        _searchResults = presets;
      });
    }
  }

  @override
  void dispose() {
    _debounceTimer?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  void _onSearchChanged(String query) {
    _debounceTimer?.cancel();
    _debounceTimer = Timer(const Duration(milliseconds: 320), () async {
      if (!mounted) return;
      setState(() => _isSearching = true);

      final results = await _routeService.searchPlaces(
        query,
        proximityLat: widget.currentLat,
        proximityLng: widget.currentLng,
      );

      if (mounted) {
        setState(() {
          _searchResults = results;
          _isSearching = false;
        });
      }
    });
  }

  Future<void> _selectDestination(RouteLocation dest) async {
    HapticFeedback.lightImpact();
    setState(() {
      _selectedDestination = dest;
      _searchController.text = dest.name;
      _isCalculating = true;
    });

    final route = await _routeService.fetchWalkingRoute(
      start: _startLocation,
      destination: dest,
    );

    if (mounted) {
      setState(() {
        _calculatedRoute = route;
        _isCalculating = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.85,
      ),
      decoration: const BoxDecoration(
        color: Color(0xFF131D2E),
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        border: Border(
          top: BorderSide(color: Color(0xFF223652), width: 1.0),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Drag handle
          Center(
            child: Container(
              margin: const EdgeInsets.only(top: 12, bottom: 8),
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.25),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),

          // Header
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Plan Running Route',
                  style: AppTypography.base.copyWith(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (_calculatedRoute != null)
                  GestureDetector(
                    onTap: () {
                      HapticFeedback.lightImpact();
                      setState(() {
                        _selectedDestination = null;
                        _calculatedRoute = null;
                        _searchController.clear();
                      });
                      widget.onRouteCleared();
                    },
                    child: Text(
                      'Clear Route',
                      style: AppTypography.base.copyWith(
                        color: const Color(0xFFFF0050),
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  )
                else
                  GestureDetector(
                    onTap: () => Navigator.of(context).pop(),
                    child: const Icon(Icons.close_rounded, color: Colors.white70, size: 22),
                  ),
              ],
            ),
          ),

          const SizedBox(height: 8),

          // Start & End Location Inputs
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: const Color(0xFF1A263B),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
              ),
              child: Column(
                children: [
                  // 1. Start Location (Current GPS Position)
                  Row(
                    children: [
                      Container(
                        width: 24,
                        height: 24,
                        decoration: BoxDecoration(
                          color: const Color(0xFF007AFF).withValues(alpha: 0.2),
                          shape: BoxShape.circle,
                          border: Border.all(color: const Color(0xFF007AFF), width: 2),
                        ),
                        child: const Center(
                          child: Icon(Icons.my_location_rounded, color: Color(0xFF007AFF), size: 12),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Start Point',
                              style: AppTypography.base.copyWith(
                                color: Colors.white54,
                                fontSize: 11,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            Text(
                              _startLocation.name,
                              style: AppTypography.base.copyWith(
                                color: Colors.white,
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: const Color(0xFF007AFF).withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          'LIVE GPS',
                          style: AppTypography.base.copyWith(
                            color: const Color(0xFF007AFF),
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),

                  Padding(
                    padding: const EdgeInsets.only(left: 11, top: 4, bottom: 4),
                    child: Row(
                      children: [
                        Container(
                          width: 2,
                          height: 18,
                          color: Colors.white.withValues(alpha: 0.15),
                        ),
                      ],
                    ),
                  ),

                  // 2. Destination Input
                  Row(
                    children: [
                      Container(
                        width: 24,
                        height: 24,
                        decoration: BoxDecoration(
                          color: const Color(0xFFFF0050).withValues(alpha: 0.2),
                          shape: BoxShape.circle,
                          border: Border.all(color: const Color(0xFFFF0050), width: 2),
                        ),
                        child: const Center(
                          child: Icon(Icons.location_on_rounded, color: Color(0xFFFF0050), size: 14),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: TextField(
                          controller: _searchController,
                          onChanged: _onSearchChanged,
                          style: AppTypography.base.copyWith(
                            color: Colors.white,
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                          decoration: InputDecoration(
                            hintText: 'Search or tap on map to pick...',
                            hintStyle: AppTypography.base.copyWith(
                              color: Colors.white38,
                              fontSize: 14,
                              fontWeight: FontWeight.w400,
                            ),
                            border: InputBorder.none,
                            isDense: true,
                            contentPadding: EdgeInsets.zero,
                          ),
                        ),
                      ),
                      if (_isSearching || _isCalculating)
                        const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF007AFF)),
                        )
                      else if (_searchController.text.isNotEmpty)
                        GestureDetector(
                          onTap: () {
                            _searchController.clear();
                            setState(() {
                              _selectedDestination = null;
                              _calculatedRoute = null;
                            });
                          },
                          child: const Icon(Icons.close_rounded, color: Colors.white54, size: 18),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 12),

          // Interactive "Select Directly on Map" Action Button
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: GestureDetector(
              onTap: () {
                HapticFeedback.lightImpact();
                Navigator.of(context).pop();
                if (widget.onSelectOnMapRequested != null) {
                  widget.onSelectOnMapRequested!();
                }
              },
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                decoration: BoxDecoration(
                  color: const Color(0xFF1E2D45),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: const Color(0xFF007AFF).withValues(alpha: 0.4),
                    width: 1.0,
                  ),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        color: const Color(0xFF007AFF).withValues(alpha: 0.2),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.touch_app_rounded, color: Color(0xFF007AFF), size: 18),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Select Destination on Map',
                            style: AppTypography.base.copyWith(
                              color: Colors.white,
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            'Tap anywhere on the 3D map to drop a pin',
                            style: AppTypography.base.copyWith(
                              color: Colors.white54,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Icon(Icons.arrow_forward_ios_rounded, color: Colors.white38, size: 14),
                  ],
                ),
              ),
            ),
          ),

          // Route Preview Card (Distance & Estimated Time)
          if (_calculatedRoute != null) ...[
            const SizedBox(height: 14),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFF0055B3), Color(0xFF007AFF)],
                  ),
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF007AFF).withValues(alpha: 0.35),
                      blurRadius: 14,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    _buildRouteMetric(
                      label: 'Distance',
                      value: '${_calculatedRoute!.distanceKm.toStringAsFixed(2)} km',
                      icon: Icons.straighten_rounded,
                    ),
                    Container(height: 30, width: 1, color: Colors.white30),
                    _buildRouteMetric(
                      label: 'Est. Run',
                      value: '${_calculatedRoute!.estimatedRunningMinutes} min',
                      icon: Icons.directions_run_rounded,
                    ),
                    Container(height: 30, width: 1, color: Colors.white30),
                    _buildRouteMetric(
                      label: 'Est. Walk',
                      value: '${_calculatedRoute!.estimatedWalkingMinutes} min',
                      icon: Icons.directions_walk_rounded,
                    ),
                  ],
                ),
              ),
            ),
          ],

          const SizedBox(height: 12),

          // Search Suggestions & Nearby Places List
          Expanded(
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              itemCount: _searchResults.length,
              separatorBuilder: (_, _) => Divider(color: Colors.white.withValues(alpha: 0.06), height: 1),
              itemBuilder: (context, index) {
                final place = _searchResults[index];
                final isSelected = _selectedDestination?.name == place.name;
                final distM = Geolocator.distanceBetween(
                  widget.currentLat,
                  widget.currentLng,
                  place.latitude,
                  place.longitude,
                );
                final distKm = (distM / 1000.0).toStringAsFixed(1);

                return ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  leading: Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: isSelected
                          ? const Color(0xFF007AFF)
                          : Colors.white.withValues(alpha: 0.08),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.place_rounded,
                      color: isSelected ? Colors.white : Colors.white70,
                      size: 20,
                    ),
                  ),
                  title: Text(
                    place.name,
                    style: AppTypography.base.copyWith(
                      color: Colors.white,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  subtitle: Text(
                    place.address ?? '${place.latitude.toStringAsFixed(4)}, ${place.longitude.toStringAsFixed(4)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.base.copyWith(
                      color: Colors.white54,
                      fontSize: 12,
                    ),
                  ),
                  trailing: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      '$distKm km',
                      style: AppTypography.base.copyWith(
                        color: Colors.white70,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  onTap: () => _selectDestination(place),
                );
              },
            ),
          ),

          // Bottom Confirmation Action Bar
          if (_calculatedRoute != null)
            SafeArea(
              top: false,
              child: Padding(
                padding: EdgeInsets.fromLTRB(20, 10, 20, 16 + bottomInset),
                child: SizedBox(
                  width: double.infinity,
                  height: 52,
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF007AFF),
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                      elevation: 4,
                    ),
                    onPressed: () {
                      HapticFeedback.mediumImpact();
                      widget.onRouteSelected(_calculatedRoute!);
                      Navigator.of(context).pop();
                    },
                    child: Text(
                      'Confirm Destination (${_calculatedRoute!.distanceKm.toStringAsFixed(2)} km)',
                      style: AppTypography.base.copyWith(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildRouteMetric({
    required String label,
    required String value,
    required IconData icon,
  }) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: Colors.white, size: 14),
            const SizedBox(width: 4),
            Text(
              value,
              style: AppTypography.base.copyWith(
                color: Colors.white,
                fontSize: 14,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
        const SizedBox(height: 2),
        Text(
          label,
          style: AppTypography.base.copyWith(
            color: Colors.white70,
            fontSize: 11,
          ),
        ),
      ],
    );
  }
}
