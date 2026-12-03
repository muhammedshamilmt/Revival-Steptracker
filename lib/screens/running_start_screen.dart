import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart' as geo;
import 'package:mapbox_maps_flutter/mapbox_maps_flutter.dart' hide Size;
import '../run/route_progress_tracker.dart';
import '../run/run_controller.dart';
import '../run/run_models.dart';
import '../run/run_map_controller.dart';
import '../services/mapbox_config.dart';
import '../services/route_navigation_service.dart';
import '../theme/app_typography.dart';
import '../widgets/bold_rounded_icons.dart';
import '../widgets/route_destination_sheet.dart';

export '../services/mapbox_config.dart';

/// Running Start Screen with Native 3D Dusk Mapbox Engine:
/// - Starts on a 3D Globe overview floating in space
/// - When user taps the glowing Start button, cinematic camera zooms in (flyTo) down to street level
/// - Mapbox Standard 3D Dusk style with extruded 3D buildings, shadows, and purple dusk lighting
/// - High-performance Follow-Puck camera tilted at 62° smoothly following the runner
/// - Fast & accurate real-time GPS location tracking using RunController and native sensors
/// - Location Puck with heading direction chevron and pulsating neon aura
/// - Clean edge-to-edge UI with top-left frosted circular close 'X' button (all extra top buttons removed)
/// - All Mapbox watermarks, scalebars, and attributions completely removed
/// - Deep bottom black gradient overlay
/// - Metrics row displaying: Range (km), Steps, Time (MM:SS)
/// - Radiant glowing circular Start/Pause button with vivid magenta-to-peach gradient matching reference
class RunningStartScreen extends StatefulWidget {
  final VoidCallback? onClose;
  final RunController? controller;
  final RunMapController? mapController;

  const RunningStartScreen({
    super.key,
    this.onClose,
    this.controller,
    this.mapController,
  });

  /// Opens this screen with a seamless bottom-to-top slide animation
  static Route<void> route({
    RunController? controller,
    RunMapController? mapController,
  }) {
    return PageRouteBuilder<void>(
      pageBuilder: (context, animation, secondaryAnimation) =>
          RunningStartScreen(
            controller: controller,
            mapController: mapController,
          ),
      transitionsBuilder: (context, animation, secondaryAnimation, child) {
        final slideAnimation = Tween<Offset>(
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
      transitionDuration: const Duration(milliseconds: 300),
      reverseTransitionDuration: const Duration(milliseconds: 220),
    );
  }

  @override
  State<RunningStartScreen> createState() => _RunningStartScreenState();
}

class _RunningStartScreenState extends State<RunningStartScreen>
    with TickerProviderStateMixin {
  // Tracking & Map Controllers
  late final RunController _controller;
  late final RunMapController _mapController;

  // Radar Animation for GPS Puck
  late final AnimationController _pulseController;

  // Coordinates & State
  double _currentLat = MapboxConfig.fallbackLatitude;
  double _currentLng = MapboxConfig.fallbackLongitude;
  double _currentHeading = 0.0;
  String? _locationStatusMessage;
  bool _isFlyingIn = false;
  PlannedRoute? _plannedRoute;
  RouteProgressSnapshot? _routeProgress;
  bool _isMapSelectionMode = false;
  final RouteNavigationService _routeService = RouteNavigationService();

  // Headless test simulation state
  Timer? _simTimer;
  int _simSeconds = 0;
  int _simSteps = 0;
  double _simRangeKm = 0.0;
  bool _simIsTracking = false;

  bool get _isTesting =>
      !const bool.fromEnvironment('dart.vm.product') &&
      Platform.environment.containsKey('FLUTTER_TEST');

  @override
  void initState() {
    super.initState();
    _controller = widget.controller ??
        RunController(
          config: const TrackingConfig(
            maxAccuracyM: 45.0,
            distanceFilterM: 2,
          ),
        );
    _mapController = widget.mapController ?? RunMapController();

    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    );

    _controller.addListener(_onControllerUpdate);

    if (_isTesting) {
      _pulseController.value = 0.5;
    } else {
      _pulseController.repeat();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        // Silently resolve coordinates in background so they're ready when user taps Start
        _initLocationSilently();
      });
    }
  }

  @override
  void dispose() {
    _simTimer?.cancel();
    _pulseController.dispose();
    _controller.removeListener(_onControllerUpdate);
    if (widget.controller == null) {
      _controller.dispose();
    }
    if (widget.mapController == null) {
      _mapController.dispose();
    }
    super.dispose();
  }

  void _onControllerUpdate() {
    if (!mounted) return;

    final lastPt = _controller.lastAcceptedPoint;
    if (_plannedRoute != null && lastPt != null) {
      final progress = RouteProgressTracker.computeProgress(
        routeCoords: _plannedRoute!.coordinates,
        userLat: lastPt.latitude,
        userLng: lastPt.longitude,
        fallbackHeadingDeg: lastPt.heading,
      );
      _routeProgress = progress;

      if (_mapController.isReady) {
        _mapController.updateRouteProgress(progress);
        if (!_isFlyingIn && _controller.isRunning) {
          _mapController.followRouteForward(progress);
        }
      }
    } else if (_mapController.isReady) {
      _mapController.updateRoute(_controller.trackPoints);

      // Smoothly follow runner ONLY after the initial dramatic globe fly-in has finished!
      if (!_isFlyingIn && _controller.isRunning && lastPt != null) {
        _mapController.manualFollow(lastPt);
      }
    }

    setState(() {});
  }

  /// Silently fetch user's GPS position in the background without triggering camera movement.
  /// The camera stays locked on the 3D globe overview until the user taps Start!
  Future<void> _initLocationSilently() async {
    if (_isTesting) return;

    try {
      final hasPerm = await _controller.locationService.hasPermission();
      if (!hasPerm) {
        final granted = await _controller.locationService.requestPermission();
        if (!granted && mounted) {
          setState(() {
            _locationStatusMessage =
                'Location permission required for run tracking.';
          });
          return;
        }
      }

      if (mounted) {
        setState(() {
          _locationStatusMessage = null;
        });
      }

      // Fetch fresh, high-accuracy GPS position first with a quick timeout
      geo.Position? accuratePos;
      try {
        accuratePos = await _controller.locationService.getCurrentPosition(
          timeout: const Duration(seconds: 4),
        );
      } catch (_) {}

      // Fall back to cached lastKnown only if fresh fix unavailable
      final initialPos = accuratePos ??
          await _controller.locationService.getLastKnownPosition();

      if (initialPos != null && mounted) {
        setState(() {
          _currentLat = initialPos.latitude;
          _currentLng = initialPos.longitude;
          _currentHeading = initialPos.heading;
        });
      }
    } catch (e) {
      debugPrint('Location initialization error: $e');
    }
  }

  void _onMapCreated(MapboxMap mapboxMap) {
    _mapController.onMapCreated(mapboxMap);
  }

  Future<void> _onStyleLoaded(StyleLoadedEventData data) async {
    await _mapController.onStyleLoaded(data);
    // If a planned route was selected, display it on style load
    if (_plannedRoute != null) {
      await _mapController.setPlannedRoute(
        _plannedRoute!.coordinates,
        destLat: _plannedRoute!.destination.latitude,
        destLng: _plannedRoute!.destination.longitude,
        destName: _plannedRoute!.destination.name,
        startLat: _plannedRoute!.start.latitude,
        startLng: _plannedRoute!.start.longitude,
      );
    }
  }

  void _onRouteSelected(PlannedRoute route) {
    final initialProgress = RouteProgressTracker.computeProgress(
      routeCoords: route.coordinates,
      userLat: route.start.latitude,
      userLng: route.start.longitude,
    );

    setState(() {
      _plannedRoute = route;
      _routeProgress = initialProgress;
    });

    if (_mapController.isReady) {
      _mapController.clearRoute();
      _mapController.setPlannedRoute(
        route.coordinates,
        destLat: route.destination.latitude,
        destLng: route.destination.longitude,
        destName: route.destination.name,
        startLat: route.start.latitude,
        startLng: route.start.longitude,
      );

      _mapController.frameRouteBounds(
        route.start.latitude,
        route.start.longitude,
        route.destination.latitude,
        route.destination.longitude,
      );
    }
  }

  void _onRouteCleared() {
    setState(() {
      _plannedRoute = null;
      _routeProgress = null;
    });
    if (_mapController.isReady) {
      _mapController.clearPlannedRoute();
    }
  }

  void _onMapTapped(MapContentGestureContext context) {
    if (_isTrackingActive) return;
    final lat = context.point.coordinates.lat.toDouble();
    final lng = context.point.coordinates.lng.toDouble();
    _handleMapSelection(lat, lng);
  }

  Future<void> _handleMapSelection(double lat, double lng) async {
    HapticFeedback.lightImpact();

    final userLat = _controller.lastAcceptedPoint?.latitude ?? _currentLat;
    final userLng = _controller.lastAcceptedPoint?.longitude ?? _currentLng;

    final destLoc = await _routeService.reverseGeocode(lat, lng);
    final startLoc = RouteLocation(
      name: 'Current Location',
      latitude: userLat,
      longitude: userLng,
    );

    final route = await _routeService.fetchWalkingRoute(
      start: startLoc,
      destination: destLoc,
    );

    if (route != null && mounted) {
      _onRouteSelected(route);
      setState(() {
        _isMapSelectionMode = false;
      });
    }
  }

  /// Tapping the Start button triggers the dramatic globe zooming animation
  /// down to the runner's street location and begins tracking!
  void _toggleTracking() async {
    HapticFeedback.heavyImpact();

    if (_isTesting) {
      setState(() {
        _simIsTracking = !_simIsTracking;
      });
      if (_simIsTracking) {
        _simTimer?.cancel();
        _simTimer = Timer.periodic(const Duration(seconds: 1), (_) {
          if (!mounted) return;
          setState(() {
            _simSeconds++;
            _simSteps += 2;
            _simRangeKm += 0.0015;
          });
        });
      } else {
        _simTimer?.cancel();
      }
      return;
    }

    if (_controller.isRunning) {
      // Pause
      _isFlyingIn = false;
      _controller.pause();
      _mapController.disableFollowCamera();
    } else if (_controller.isPaused) {
      // Resume
      _controller.resume();
      await _mapController.enableFollowCamera(
        lat: _routeProgress?.snappedLat ?? _controller.lastAcceptedPoint?.latitude,
        lng: _routeProgress?.snappedLng ?? _controller.lastAcceptedPoint?.longitude,
        heading: _routeProgress?.forwardBearingDeg ?? _controller.lastAcceptedPoint?.heading,
        forwardOffset: _plannedRoute != null,
      );
    } else {
      // START: Trigger dramatic Globe-to-Location Zooming Animation!
      _isFlyingIn = true;
      setState(() {});

      // 1. Start tracking metrics & native sensors immediately
      await _controller.start();

      // 2. Resolve freshest target coordinates (GPS or silently cached position)
      final lastPoint = _controller.lastAcceptedPoint;
      final targetLat = lastPoint?.latitude ?? _currentLat;
      final targetLng = lastPoint?.longitude ?? _currentLng;

      // Align camera & navigation arrow forward along the planned route when active
      double targetHeading = lastPoint?.heading ?? _currentHeading;
      double flyLat = targetLat;
      double flyLng = targetLng;
      final bool hasPlannedRoute = _plannedRoute != null;

      if (hasPlannedRoute) {
        final progress = RouteProgressTracker.computeProgress(
          routeCoords: _plannedRoute!.coordinates,
          userLat: targetLat,
          userLng: targetLng,
          fallbackHeadingDeg: targetHeading,
        );
        _routeProgress = progress;
        flyLat = progress.snappedLat;
        flyLng = progress.snappedLng;
        targetHeading = progress.forwardBearingDeg;
        if (_mapController.isReady) {
          await _mapController.updateRouteProgress(progress);
        }
      }

      // 3. Trigger cinematic fly-in from Globe down to street-level at 62° pitch facing forward
      if (_mapController.isReady) {
        await _mapController.flyInToLocation(
          flyLat,
          flyLng,
          heading: targetHeading,
          durationMs: hasPlannedRoute ? 2400 : 4500,
          forwardOffset: hasPlannedRoute,
        );
      }

      // 4. Once camera arrives at street level, hand over to forward-facing follow camera
      Future.delayed(Duration(milliseconds: hasPlannedRoute ? 2500 : 4600), () {
        if (!mounted) return;
        _isFlyingIn = false;
        if (_controller.isRunning) {
          _mapController.enableFollowCamera(
            lat: _routeProgress?.snappedLat ?? _controller.lastAcceptedPoint?.latitude ?? flyLat,
            lng: _routeProgress?.snappedLng ?? _controller.lastAcceptedPoint?.longitude ?? flyLng,
            heading: _routeProgress?.forwardBearingDeg ?? _controller.lastAcceptedPoint?.heading ?? targetHeading,
            forwardOffset: _plannedRoute != null,
          );
        }
      });
    }
    setState(() {});
  }

  Future<void> _resetTracking() async {
    HapticFeedback.mediumImpact();

    if (_isTesting) {
      _simTimer?.cancel();
      setState(() {
        _simIsTracking = false;
        _simSeconds = 0;
        _simSteps = 0;
        _simRangeKm = 0.0;
      });
      return;
    }

    _isFlyingIn = false;
    _plannedRoute = null;
    _routeProgress = null;
    await _controller.finish();
    await _mapController.clearRoute();
    await _mapController.clearPlannedRoute();
    // Smoothly return camera to globe overview
    await _mapController.resetToGlobe(durationMs: 2500);

    if (mounted) {
      _showSummarySheet();
      setState(() {});
    }
  }

  String _formatTimer(int totalSeconds) {
    final minutes = totalSeconds ~/ 60;
    final seconds = totalSeconds % 60;
    final minsStr = minutes.toString().padLeft(2, '0');
    final secsStr = seconds.toString().padLeft(2, '0');
    return '$minsStr:$secsStr';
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

  // Display getters
  bool get _isTrackingActive =>
      _isTesting ? _simIsTracking : _controller.isRunning;

  double get _displayRangeKm {
    if (_isTesting) return _simRangeKm;
    if (!_isTrackingActive && _plannedRoute != null) {
      return _plannedRoute!.distanceKm;
    }
    return _controller.totalDistanceKm;
  }

  int get _displaySteps => _isTesting
      ? _simSteps
      : (_controller.totalDistanceMeters / 0.762).round();

  int get _displaySeconds =>
      _isTesting ? _simSeconds : _controller.movingTimeSeconds;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0C1929),
      body: Stack(
        fit: StackFit.expand,
        children: [
          // 1. Full-Screen Interactive 3D Dusk Mapbox Canvas (starts on Globe)
          RepaintBoundary(
            child: _buildMapboxLayer(),
          ),

          // 2. Bottom Deep Black Gradient Overlay
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: 420,
            child: IgnorePointer(
              child: Container(
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.transparent,
                      Color(0x33000000),
                      Color(0x99000000),
                      Color(0xE6000000),
                      Colors.black,
                      Colors.black,
                    ],
                    stops: [0.0, 0.22, 0.50, 0.72, 0.88, 1.0],
                  ),
                ),
              ),
            ),
          ),

          // 3. Top-Left Frosted Circular Close 'X' Button
          Positioned(
            left: 20,
            top: MediaQuery.of(context).padding.top + 12,
            child: _buildCloseButton(),
          ),

          // 3b. Top-Right Route & Destination Picker Button (Matching Reference Image)
          Positioned(
            right: 20,
            top: MediaQuery.of(context).padding.top + 12,
            child: _buildRouteDestinationButton(),
          ),

          // 3c. Active Destination Pill (shows destination & remaining distance)
          if (_plannedRoute != null)
            Positioned(
              top: MediaQuery.of(context).padding.top + 14,
              left: 74,
              right: 74,
              child: Center(child: _buildPlannedRoutePill()),
            ),

          // 3d. Interactive Map Selection Hint Banner
          if (_isMapSelectionMode)
            Positioned(
              top: MediaQuery.of(context).padding.top + 68,
              left: 20,
              right: 20,
              child: Center(child: _buildMapSelectionBanner()),
            ),

          // 4. Optional Location Alert Banner
          if (_locationStatusMessage != null)
            Positioned(
              top: MediaQuery.of(context).padding.top + 68,
              left: 20,
              right: 20,
              child: Center(child: _buildLocationAlertBanner()),
            ),

          // 5. Bottom Section: Metrics Row + Glowing Start Button
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 24.0,
                  vertical: 16.0,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Floating destination card preview when a destination is selected
                    _buildFloatingDestinationCard(),

                    // Three Metrics: Range (km), Steps, Time
                    _buildMetricsRow(),

                    const SizedBox(height: 32),

                    // Radiant Glowing Circular Start/Pause Button
                    _buildGlowingActionButton(),

                    const SizedBox(height: 10),

                    // Button Action Label ("Start" / "Pause")
                    Text(
                      _isTrackingActive ? 'Pause' : 'Start',
                      style: AppTypography.base.copyWith(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.2,
                      ),
                    ),

                    // Secondary Finish / Reset control if tracking active
                    if (_isTrackingActive || _displaySeconds > 0) ...[
                      const SizedBox(height: 10),
                      GestureDetector(
                        onTap: _resetTracking,
                        child: Text(
                          'Finish & Save',
                          style: AppTypography.base.copyWith(
                            color: const Color(0xFF8E8F96),
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            letterSpacing: -0.1,
                          ),
                        ),
                      ),
                    ],

                    const SizedBox(height: 12),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Builds the 3D Dusk Mapbox layer with Standard style & 3D buildings starting on Globe
  Widget _buildMapboxLayer() {
    if (!_isTesting) {
      return MapWidget(
        key: const ValueKey('mapbox_3d_dusk_map_screen'),
        textureView: true,
        onMapCreated: _onMapCreated,
        onStyleLoadedListener: _onStyleLoaded,
        // ignore: deprecated_member_use
        onTapListener: _onMapTapped,
        // ignore: deprecated_member_use
        cameraOptions: CameraOptions(
          center: Point(
            coordinates: Position(_currentLng, _currentLat),
          ),
          zoom: 1.5, // 3D Globe overview
          pitch: 0.0,
        ),
        styleUri: MapboxStyles.STANDARD,
      );
    }

    // Headless test fallback
    return GestureDetector(
      key: const ValueKey('mapbox_test_gesture_detector'),
      onTap: () {
        _handleMapSelection(_currentLat + 0.01, _currentLng + 0.01);
      },
      child: CustomPaint(
        size: const Size(800, 1200),
        painter: _MapboxDarkTerrainPainter(
          pulseProgress: _pulseController.value,
        ),
      ),
    );
  }

  /// High-performance top-left circular close button
  Widget _buildCloseButton() {
    return GestureDetector(
      onTap: () {
        HapticFeedback.lightImpact();
        if (widget.onClose != null) {
          widget.onClose!();
        } else {
          Navigator.of(context).pop();
        }
      },
      child: Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: const Color(0xFF1E2028).withValues(alpha: 0.88),
          border: Border.all(
            color: Colors.white.withValues(alpha: 0.14),
            width: 1.0,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.35),
              blurRadius: 10,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: const Center(
          child: BoldCloseIcon(
            size: 16,
            strokeWidth: 2.8,
            color: Colors.white,
          ),
        ),
      ),
    );
  }

  /// Top-right Route & Destination Picker Button matching user reference design
  Widget _buildRouteDestinationButton() {
    final hasRoute = _plannedRoute != null;

    return GestureDetector(
      onTap: () {
        HapticFeedback.lightImpact();
        RouteDestinationSheet.show(
          context: context,
          currentLat: _controller.lastAcceptedPoint?.latitude ?? _currentLat,
          currentLng: _controller.lastAcceptedPoint?.longitude ?? _currentLng,
          existingRoute: _plannedRoute,
          onRouteSelected: _onRouteSelected,
          onRouteCleared: _onRouteCleared,
          onSelectOnMapRequested: () {
            setState(() {
              _isMapSelectionMode = true;
            });
          },
        );
      },
      child: Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: hasRoute ? const Color(0xFF007AFF) : Colors.black12,
            width: hasRoute ? 2.0 : 1.0,
          ),
          boxShadow: [
            BoxShadow(
              color: hasRoute
                  ? const Color(0xFF007AFF).withValues(alpha: 0.45)
                  : Colors.black.withValues(alpha: 0.20),
              blurRadius: hasRoute ? 12 : 8,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Center(
          child: Icon(
            Icons.alt_route_rounded,
            size: 24,
            color: hasRoute ? const Color(0xFF007AFF) : const Color(0xFF131D2E),
          ),
        ),
      ),
    );
  }

  /// Active Destination Pill displayed along the top bar
  Widget _buildPlannedRoutePill() {
    if (_plannedRoute == null) return const SizedBox.shrink();

    final remainingKm = _isTrackingActive && _routeProgress != null
        ? _routeProgress!.remainingDistanceKm
        : _plannedRoute!.distanceKm;
    final bool isArrived = _isTrackingActive && (_routeProgress?.isArrived ?? false);

    return GestureDetector(
      onTap: () {
        if (_plannedRoute != null && _mapController.isReady) {
          _mapController.frameRouteBounds(
            _plannedRoute!.start.latitude,
            _plannedRoute!.start.longitude,
            _plannedRoute!.destination.latitude,
            _plannedRoute!.destination.longitude,
          );
        }
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: const Color(0xFF131D2E).withValues(alpha: 0.92),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: const Color(0xFFFF5518).withValues(alpha: 0.65)),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFFFF4500).withValues(alpha: 0.25),
              blurRadius: 10,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.navigation_rounded, color: Color(0xFFFF6B1A), size: 14),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                isArrived
                    ? '${_plannedRoute!.destination.name} · Arrived'
                    : _isTrackingActive
                        ? '${_plannedRoute!.destination.name} · ${remainingKm.toStringAsFixed(2)}km left'
                        : '${_plannedRoute!.destination.name} · ${remainingKm.toStringAsFixed(2)}km',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.base.copyWith(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: 8),
            GestureDetector(
              onTap: () {
                HapticFeedback.lightImpact();
                _onRouteCleared();
              },
              child: const Icon(
                Icons.close_rounded,
                size: 14,
                color: Colors.white70,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Banner displayed when Map Selection mode is active
  Widget _buildMapSelectionBanner() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFF007AFF),
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF007AFF).withValues(alpha: 0.45),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.touch_app_rounded, color: Colors.white, size: 16),
          const SizedBox(width: 8),
          Text(
            'Tap anywhere on map to set destination',
            style: AppTypography.base.copyWith(
              color: Colors.white,
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(width: 10),
          GestureDetector(
            onTap: () {
              setState(() {
                _isMapSelectionMode = false;
              });
            },
            child: const Icon(Icons.close_rounded, color: Colors.white, size: 16),
          ),
        ],
      ),
    );
  }

  /// Floating destination card displayed above the metrics before starting a run
  Widget _buildFloatingDestinationCard() {
    if (_plannedRoute == null || _isTrackingActive) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: const Color(0xFF131D2E).withValues(alpha: 0.95),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: const Color(0xFF007AFF).withValues(alpha: 0.6),
            width: 1.2,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.45),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: const Color(0xFFFF0050).withValues(alpha: 0.2),
                shape: BoxShape.circle,
                border: Border.all(color: const Color(0xFFFF0050), width: 2),
              ),
              child: const Icon(Icons.location_on_rounded, color: Color(0xFFFF0050), size: 18),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    _plannedRoute!.destination.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.base.copyWith(
                      color: Colors.white,
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    '${_plannedRoute!.distanceKm.toStringAsFixed(2)} km · ~${_plannedRoute!.estimatedWalkingMinutes} min walk',
                    style: AppTypography.base.copyWith(
                      color: const Color(0xFF007AFF),
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
            GestureDetector(
              onTap: () {
                HapticFeedback.lightImpact();
                _onRouteCleared();
              },
              child: Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.1),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.close_rounded, color: Colors.white70, size: 16),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Banner displayed when location services or permissions need attention
  Widget _buildLocationAlertBanner() {
    return GestureDetector(
      onTap: () async {
        await geo.Geolocator.openAppSettings();
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: const Color(0xFF1B1C22).withValues(alpha: 0.94),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: const Color(0xFFFF0050).withValues(alpha: 0.65),
            width: 1.0,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.45),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.location_off_rounded,
              size: 14,
              color: Color(0xFFFF0050),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                _locationStatusMessage!,
                style: AppTypography.base.copyWith(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Metrics Row: Range (km), Steps, Time
  Widget _buildMetricsRow() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        // 1. Range (km)
        _buildMetricColumn(
          value: _displayRangeKm.toStringAsFixed(2),
          label: 'Range (km)',
        ),

        // 2. Steps
        _buildMetricColumn(
          value: _displaySteps.toString(),
          label: 'Steps',
        ),

        // 3. Time
        _buildMetricColumn(
          value: _formatTimer(_displaySeconds),
          label: 'Time',
        ),
      ],
    );
  }

  Widget _buildMetricColumn({
    required String value,
    required String label,
  }) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          value,
          style: AppTypography.base.copyWith(
            color: Colors.white,
            fontSize: 34,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.6,
            height: 1.1,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          label,
          style: AppTypography.base.copyWith(
            color: const Color(0xFF8E8F96),
            fontSize: 13,
            fontWeight: FontWeight.w500,
            letterSpacing: -0.1,
          ),
        ),
      ],
    );
  }

  /// Glowing Circular Action Button with vibrant magenta-to-coral gradient
  Widget _buildGlowingActionButton() {
    return GestureDetector(
      onTap: _toggleTracking,
      child: Stack(
        alignment: Alignment.center,
        children: [
          // Outer Radiant Ambient Aura Glow
          Container(
            width: 78,
            height: 78,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFFFF0050).withValues(alpha: 0.55),
                  blurRadius: 36,
                  spreadRadius: 6,
                  offset: const Offset(0, 4),
                ),
                BoxShadow(
                  color: const Color(0xFFD926B8).withValues(alpha: 0.35),
                  blurRadius: 28,
                  spreadRadius: 2,
                  offset: const Offset(0, -2),
                ),
              ],
            ),
          ),

          // Main Button Circle with Radiant Radial Gradient
          Container(
            width: 74,
            height: 74,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: const RadialGradient(
                center: Alignment(0.0, -0.25),
                radius: 1.05,
                colors: [
                  Color(0xFFD926B8), // Neon magenta violet
                  Color(0xFFFF0050), // Vivid brand red
                  Color(0xFFFF8577), // Warm peach coral
                  Color(0xFFFFD4C7), // Luminous peach rim
                ],
                stops: [0.0, 0.45, 0.82, 1.0],
              ),
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.35),
                width: 1.2,
              ),
            ),
            child: Center(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                child: Icon(
                  _isTrackingActive
                      ? Icons.pause_rounded
                      : Icons.play_arrow_rounded,
                  key: ValueKey<bool>(_isTrackingActive),
                  color: Colors.white,
                  size: 38,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Summary Sheet presented upon finishing the run
  void _showSummarySheet() {
    final distanceKm = _controller.totalDistanceKm;
    final duration = _controller.movingDuration;
    final pace = _formatPace(_controller.averagePaceMinPerKm);
    final calories = _controller.estimatedCalories;
    final steps = (_controller.totalDistanceMeters / 0.762).round();

    showModalBottomSheet(
      context: context,
      isDismissible: true,
      enableDrag: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return Container(
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 36),
          decoration: const BoxDecoration(
            color: Color(0xFF141519),
            borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
            border: Border(
              top: BorderSide(color: Color(0x33FFFFFF), width: 1.0),
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 44,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.white24,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 18),
              const Text(
                'Run Completed! 🏁',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 20),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  _buildSummaryItem(
                    'DISTANCE',
                    '${distanceKm.toStringAsFixed(2)} km',
                    Icons.straighten,
                  ),
                  _buildSummaryItem(
                    'STEPS',
                    '$steps',
                    Icons.directions_walk_rounded,
                  ),
                  _buildSummaryItem(
                    'TIME',
                    _formatTimer(duration.inSeconds),
                    Icons.timer_outlined,
                  ),
                  _buildSummaryItem(
                    'AVG PACE',
                    pace,
                    Icons.speed,
                  ),
                  _buildSummaryItem(
                    'CALORIES',
                    '$calories kcal',
                    Icons.local_fire_department_outlined,
                  ),
                ],
              ),
              const SizedBox(height: 24),
              ElevatedButton(
                onPressed: () => Navigator.of(ctx).pop(),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFFF0050),
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
                child: const Text(
                  'Done',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildSummaryItem(String label, String value, IconData icon) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, color: const Color(0xFFFF0050), size: 18),
        const SizedBox(height: 6),
        Text(
          value,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 14,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          label,
          style: const TextStyle(
            color: Colors.white54,
            fontSize: 10,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}

/// Custom dark terrain canvas fallback for offline/test environments
class _MapboxDarkTerrainPainter extends CustomPainter {
  final double pulseProgress;

  _MapboxDarkTerrainPainter({required this.pulseProgress});

  @override
  void paint(Canvas canvas, Size size) {
    final oceanPaint = Paint()..color = const Color(0xFF0D1B2A);
    canvas.drawRect(Rect.fromLTWH(0, 0, size.width, size.height), oceanPaint);

    final landPaint = Paint()
      ..color = const Color(0xFF1B2838)
      ..style = PaintingStyle.fill;

    final coastPath = Path()
      ..moveTo(size.width * 0.45, 0)
      ..cubicTo(
        size.width * 0.48,
        size.height * 0.2,
        size.width * 0.55,
        size.height * 0.35,
        size.width * 0.62,
        size.height * 0.5,
      )
      ..cubicTo(
        size.width * 0.7,
        size.height * 0.65,
        size.width * 0.78,
        size.height * 0.8,
        size.width * 0.82,
        size.height,
      )
      ..lineTo(size.width, size.height)
      ..lineTo(size.width, 0)
      ..close();

    canvas.drawPath(coastPath, landPaint);
  }

  @override
  bool shouldRepaint(covariant _MapboxDarkTerrainPainter oldDelegate) {
    return oldDelegate.pulseProgress != pulseProgress;
  }
}
