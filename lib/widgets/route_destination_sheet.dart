import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import '../services/route_navigation_service.dart';
import '../theme/app_colors.dart';
import '../theme/app_typography.dart';

enum _PlaceFilter { all, nearby, parks }

/// Location & destination search sheet styled after the clean two-card search UI
/// (floating search bar card + categorized results card with selected-row action button),
/// themed in RevivalStep's dark surface `#1E1F24` and brand red `#FF0050`.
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
  final Map<String, double> _walkingDistancesMeters = {};
  _PlaceFilter _activeFilter = _PlaceFilter.all;
  bool _isSearching = false;
  bool _isCalculating = false;
  Timer? _debounceTimer;
  int _searchRequestId = 0;

  @override
  void initState() {
    super.initState();
    _startLocation = RouteLocation(
      name: 'Current Location',
      address:
          'GPS (${widget.currentLat.toStringAsFixed(4)}, ${widget.currentLng.toStringAsFixed(4)})',
      latitude: widget.currentLat,
      longitude: widget.currentLng,
    );

    if (widget.existingRoute != null) {
      _selectedDestination = widget.existingRoute!.destination;
      _calculatedRoute = widget.existingRoute;
      _searchController.text = _selectedDestination!.name;
      _walkingDistancesMeters[_placeKey(_selectedDestination!)] =
          widget.existingRoute!.distanceMeters;
    }

    _loadInitialPresets();
  }

  String _placeKey(RouteLocation p) =>
      '${p.latitude.toStringAsFixed(5)},${p.longitude.toStringAsFixed(5)}';

  double _distanceMetersFor(RouteLocation p) {
    return _walkingDistancesMeters[_placeKey(p)] ??
        Geolocator.distanceBetween(
          widget.currentLat,
          widget.currentLng,
          p.latitude,
          p.longitude,
        );
  }

  Future<void> _hydrateWalkingDistances(
    List<RouteLocation> places,
    int requestId,
  ) async {
    if (places.isEmpty) return;
    final matrix = await _routeService.computeWalkingDistances(
      originLat: widget.currentLat,
      originLng: widget.currentLng,
      destinations: places,
    );
    if (!mounted || requestId != _searchRequestId || matrix.isEmpty) return;

    setState(() {
      matrix.forEach((index, meters) {
        if (index >= 0 && index < places.length) {
          _walkingDistancesMeters[_placeKey(places[index])] = meters;
        }
      });
    });
  }

  Future<void> _loadInitialPresets() async {
    final reqId = ++_searchRequestId;
    final presets = await _routeService.getNearbyPlaces(
      widget.currentLat,
      widget.currentLng,
    );
    if (!mounted || reqId != _searchRequestId) return;
    setState(() {
      _searchResults = presets;
    });
    _hydrateWalkingDistances(presets, reqId);
  }

  @override
  void dispose() {
    _debounceTimer?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  void _onSearchChanged(String query) {
    _debounceTimer?.cancel();
    _debounceTimer = Timer(const Duration(milliseconds: 320), () {
      _executeSearch(query);
    });
  }

  Future<void> _executeSearch(String query) async {
    if (!mounted) return;
    final reqId = ++_searchRequestId;
    setState(() => _isSearching = true);

    final results = await _routeService.searchPlaces(
      query,
      proximityLat: widget.currentLat,
      proximityLng: widget.currentLng,
    );

    if (!mounted || reqId != _searchRequestId) return;
    setState(() {
      _searchResults = results;
      _isSearching = false;
    });
    _hydrateWalkingDistances(results, reqId);
  }

  Future<void> _selectDestination(RouteLocation dest) async {
    HapticFeedback.lightImpact();
    _debounceTimer?.cancel();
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
        if (route != null) {
          _walkingDistancesMeters[_placeKey(dest)] = route.distanceMeters;
        }
        _isCalculating = false;
      });
    }
  }

  void _confirmAndClose() {
    if (_calculatedRoute == null) return;
    HapticFeedback.mediumImpact();
    widget.onRouteSelected(_calculatedRoute!);
    Navigator.of(context).pop();
  }

  bool _isParkPlace(RouteLocation p) {
    const parkTypes = {'park', 'garden', 'hiking_area', 'plaza', 'playground'};
    if (p.types.any((t) => parkTypes.contains(t))) return true;
    final hay = '${p.name} ${p.address ?? ''}'.toLowerCase();
    return hay.contains('park') ||
        hay.contains('trail') ||
        hay.contains('garden') ||
        hay.contains('waterfront') ||
        hay.contains('plaza') ||
        hay.contains('view');
  }

  List<RouteLocation> get _filteredResults {
    switch (_activeFilter) {
      case _PlaceFilter.all:
        return _searchResults;
      case _PlaceFilter.nearby:
        final sorted = List<RouteLocation>.from(_searchResults);
        sorted.sort(
          (a, b) => _distanceMetersFor(a).compareTo(_distanceMetersFor(b)),
        );
        return sorted;
      case _PlaceFilter.parks:
        final parks = _searchResults.where(_isParkPlace).toList();
        return parks.isNotEmpty ? parks : _searchResults;
    }
  }

  int get _parksCount => _searchResults.where(_isParkPlace).length;

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final visibleResults = _filteredResults;
    final hasQuery = _searchController.text.trim().isNotEmpty;

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.88,
      ),
      padding: EdgeInsets.only(top: 12, bottom: bottomInset),
      decoration: const BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Drag handle
          Center(
            child: Container(
              margin: const EdgeInsets.only(bottom: 12),
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.25),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),

          // Card 1: Full-rounded Floating Search Bar Card
          Container(
            margin: const EdgeInsets.symmetric(horizontal: 20),
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
            decoration: BoxDecoration(
              color: const Color(0xFF121215),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.search_rounded,
                  color: AppColors.textSecondary,
                  size: 22,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    controller: _searchController,
                    onChanged: _onSearchChanged,
                    textInputAction: TextInputAction.search,
                    onSubmitted: (q) {
                      _debounceTimer?.cancel();
                      _executeSearch(q);
                    },
                    style: AppTypography.base.copyWith(
                      color: AppColors.textPrimary,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                    cursorColor: AppColors.primary,
                    decoration: InputDecoration(
                      hintText: 'Start Searching...',
                      hintStyle: AppTypography.base.copyWith(
                        color: AppColors.textMuted,
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                      ),
                      border: InputBorder.none,
                      contentPadding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                  ),
                ),
                if (_isSearching || _isCalculating)
                  const Padding(
                    padding: EdgeInsets.only(right: 10),
                    child: SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: AppColors.primary,
                      ),
                    ),
                  ),
                // Pick Directly on Map icon action
                if (widget.onSelectOnMapRequested != null)
                  GestureDetector(
                    onTap: () {
                      HapticFeedback.lightImpact();
                      Navigator.of(context).pop();
                      widget.onSelectOnMapRequested!();
                    },
                    behavior: HitTestBehavior.opaque,
                    child: const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                      child: Icon(
                        Icons.pin_drop_outlined,
                        color: AppColors.primaryLight,
                        size: 20,
                      ),
                    ),
                  ),
                // Clear query or close sheet
                GestureDetector(
                  onTap: () {
                    HapticFeedback.lightImpact();
                    if (_searchController.text.isNotEmpty) {
                      _searchController.clear();
                      setState(() {
                        _selectedDestination = null;
                        _calculatedRoute = null;
                      });
                      _onSearchChanged('');
                    } else {
                      Navigator.of(context).pop();
                    }
                  },
                  behavior: HitTestBehavior.opaque,
                  child: const Padding(
                    padding: EdgeInsets.only(left: 6, top: 8, bottom: 8),
                    child: Icon(
                      Icons.close_rounded,
                      color: AppColors.textSecondary,
                      size: 20,
                    ),
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 12),

          // Main Categorized Results Section (seamless on pure black)
          Expanded(
            child: SizedBox(
              width: double.infinity,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Filter Chips Row
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 14, 20, 10),
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          _buildFilterChip(
                            label: 'All',
                            isSelected: _activeFilter == _PlaceFilter.all,
                            onTap: () => setState(
                              () => _activeFilter = _PlaceFilter.all,
                            ),
                          ),
                          const SizedBox(width: 8),
                          _buildFilterChip(
                            label: 'Nearby',
                            icon: Icons.my_location_rounded,
                            count: _searchResults.length,
                            isSelected: _activeFilter == _PlaceFilter.nearby,
                            onTap: () => setState(
                              () => _activeFilter = _PlaceFilter.nearby,
                            ),
                          ),
                          const SizedBox(width: 8),
                          _buildFilterChip(
                            label: 'Parks',
                            icon: Icons.park_outlined,
                            count: _parksCount,
                            isSelected: _activeFilter == _PlaceFilter.parks,
                            onTap: () => setState(
                              () => _activeFilter = _PlaceFilter.parks,
                            ),
                          ),
                          if (widget.onSelectOnMapRequested != null) ...[
                            const SizedBox(width: 8),
                            _buildFilterChip(
                              label: 'Pick on Map',
                              icon: Icons.touch_app_rounded,
                              isSelected: false,
                              onTap: () {
                                HapticFeedback.lightImpact();
                                Navigator.of(context).pop();
                                widget.onSelectOnMapRequested!();
                              },
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),

                  // Section Header + Optional Clear Route
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 6, 20, 10),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          hasQuery ? 'Search Results' : 'Nearby Places',
                          style: AppTypography.bodySmall.copyWith(
                            color: AppColors.textMuted,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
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
                              style: AppTypography.bodySmall.copyWith(
                                color: AppColors.primaryLight,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),

                  // Scrollable Place Rows
                  Expanded(
                    child: visibleResults.isEmpty && !_isSearching
                        ? Center(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 32,
                                vertical: 24,
                              ),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(
                                    Icons.location_off_rounded,
                                    color: AppColors.textMuted,
                                    size: 32,
                                  ),
                                  const SizedBox(height: 12),
                                  Text(
                                    'No places found',
                                    style: AppTypography.base.copyWith(
                                      color: AppColors.textPrimary,
                                      fontSize: 15,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    'Try another name or pick directly on the map',
                                    textAlign: TextAlign.center,
                                    style: AppTypography.bodySmall.copyWith(
                                      color: AppColors.textMuted,
                                      fontSize: 12.5,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          )
                        : ListView.separated(
                            padding: const EdgeInsets.symmetric(horizontal: 20),
                            itemCount: visibleResults.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(height: 4),
                            itemBuilder: (context, index) {
                              final place = visibleResults[index];
                              final isSelected =
                                  _selectedDestination?.name == place.name &&
                                  _selectedDestination?.latitude ==
                                      place.latitude;
                              final distLabel =
                                  RouteNavigationService.formatDistance(
                                    _distanceMetersFor(place),
                                  );

                              return GestureDetector(
                                onTap: () => _selectDestination(place),
                                behavior: HitTestBehavior.opaque,
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 180),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 20,
                                    vertical: 14,
                                  ),
                                  decoration: BoxDecoration(
                                    color: isSelected
                                        ? const Color(0xFF141418)
                                        : Colors.transparent,
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Row(
                                    children: [
                                      // Middle title + full-rounded inline distance pill & address
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Row(
                                              children: [
                                                Flexible(
                                                  child: Text(
                                                    place.name,
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: AppTypography.base
                                                        .copyWith(
                                                          color: AppColors
                                                              .textPrimary,
                                                          fontSize: 15,
                                                          fontWeight:
                                                              FontWeight.w700,
                                                        ),
                                                  ),
                                                ),
                                                const SizedBox(width: 8),
                                                Container(
                                                  padding:
                                                      const EdgeInsets.symmetric(
                                                        horizontal: 9,
                                                        vertical: 3,
                                                      ),
                                                  decoration: BoxDecoration(
                                                    color: isSelected
                                                        ? AppColors.primary
                                                              .withValues(
                                                                alpha: 0.20,
                                                              )
                                                        : const Color(
                                                            0xFF1B1B20,
                                                          ),
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                          999,
                                                        ),
                                                  ),
                                                  child: Text(
                                                    distLabel,
                                                    style: AppTypography
                                                        .bodySmall
                                                        .copyWith(
                                                          color: isSelected
                                                              ? AppColors
                                                                    .primaryLight
                                                              : AppColors
                                                                    .textSecondary,
                                                          fontSize: 11,
                                                          fontWeight:
                                                              FontWeight.w700,
                                                        ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                            const SizedBox(height: 4),
                                            Text(
                                              place.address ??
                                                  '${place.latitude.toStringAsFixed(4)}, ${place.longitude.toStringAsFixed(4)}',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: AppTypography.bodySmall
                                                  .copyWith(
                                                    color: AppColors.textMuted,
                                                    fontSize: 12.5,
                                                  ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      // Trailing full-rounded brand-red action button when selected
                                      if (isSelected) ...[
                                        const SizedBox(width: 12),
                                        GestureDetector(
                                          onTap: _confirmAndClose,
                                          child: Container(
                                            width: 36,
                                            height: 36,
                                            decoration: BoxDecoration(
                                              color: AppColors.primary,
                                              borderRadius:
                                                  BorderRadius.circular(999),
                                            ),
                                            child: const Icon(
                                              Icons.chevron_right_rounded,
                                              color: Colors.white,
                                              size: 22,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                  ),

                  // Bottom Route Metrics & Confirm Destination CTA
                  if (_calculatedRoute != null)
                    SafeArea(
                      top: false,
                      child: Container(
                        padding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
                        color: AppColors.background,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceAround,
                              children: [
                                _buildRouteMetric(
                                  label: 'Distance',
                                  value:
                                      '${_calculatedRoute!.distanceKm.toStringAsFixed(2)} km',
                                  icon: Icons.straighten_rounded,
                                ),
                                Container(
                                  height: 26,
                                  width: 1,
                                  color: Colors.white12,
                                ),
                                _buildRouteMetric(
                                  label: 'Est. Run',
                                  value:
                                      '${_calculatedRoute!.estimatedRunningMinutes} min',
                                  icon: Icons.directions_run_rounded,
                                ),
                                Container(
                                  height: 26,
                                  width: 1,
                                  color: Colors.white12,
                                ),
                                _buildRouteMetric(
                                  label: 'Est. Walk',
                                  value:
                                      '${_calculatedRoute!.estimatedWalkingMinutes} min',
                                  icon: Icons.directions_walk_rounded,
                                ),
                              ],
                            ),
                            const SizedBox(height: 14),
                            SizedBox(
                              width: double.infinity,
                              height: 52,
                              child: ElevatedButton(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: AppColors.primary,
                                  foregroundColor: Colors.white,
                                  elevation: 0,
                                  side: BorderSide.none,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                ),
                                onPressed: _confirmAndClose,
                                child: Text(
                                  'Confirm Destination (${_calculatedRoute!.distanceKm.toStringAsFixed(2)} km)',
                                  style: AppTypography.button.copyWith(
                                    color: Colors.white,
                                    fontSize: 15.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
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
        ],
      ),
    );
  }

  Widget _buildFilterChip({
    required String label,
    IconData? icon,
    int? count,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: isSelected ? AppColors.primary : const Color(0xFF141418),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(
                icon,
                size: 15,
                color: isSelected ? Colors.white : AppColors.textSecondary,
              ),
              const SizedBox(width: 6),
            ],
            Text(
              label,
              style: AppTypography.base.copyWith(
                color: isSelected ? Colors.white : AppColors.textSecondary,
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
            if (count != null) ...[
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
                decoration: BoxDecoration(
                  color: isSelected
                      ? Colors.white.withValues(alpha: 0.22)
                      : const Color(0xFF1F1F26),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '$count',
                  style: AppTypography.bodySmall.copyWith(
                    color: isSelected ? Colors.white : AppColors.textMuted,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ],
        ),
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
            Icon(icon, color: AppColors.primary, size: 15),
            const SizedBox(width: 5),
            Text(
              value,
              style: AppTypography.base.copyWith(
                color: AppColors.textPrimary,
                fontSize: 14,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
        const SizedBox(height: 2),
        Text(
          label,
          style: AppTypography.bodySmall.copyWith(
            color: AppColors.textMuted,
            fontSize: 11,
          ),
        ),
      ],
    );
  }
}
