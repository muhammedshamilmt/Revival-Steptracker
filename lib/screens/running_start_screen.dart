import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart' as geo;
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../run/route_progress_tracker.dart';
import '../run/run_controller.dart';
import '../run/run_models.dart';
import '../run/run_map_controller.dart';
import '../services/google_maps_config.dart';
import '../services/route_navigation_service.dart';
import '../theme/app_colors.dart';
import '../theme/app_typography.dart';
import '../widgets/bold_rounded_icons.dart';
import '../widgets/route_destination_sheet.dart';
import '../widgets/walk_note_sheet.dart';
import 'run_complete_screen.dart';

export '../services/google_maps_config.dart';

/// Running Start Screen powered by Google Maps SDK (Android & iOS) + Google Routes API v2:
/// - Custom Dark Purple-Dusk map style with native 3D extruded buildings
/// - Smooth camera fly-in down to street-level 3D tilt (60°) on Start
/// - High-accuracy Kalman-filtered GPS tracking with smooth heading fusion
/// - Custom 3D orange-red directional navigation arrow with warm halo
/// - Forward-navigation split route (muted grey behind, glowing orange-to-red ahead)
///   plus dashed road-connector bridge and automatic Google Routes v2 off-route rerouting
/// - Optional free-run road snapping via Google Roads API
/// - Clean edge-to-edge UI with frosted close button, route planner, metrics row,
///   and radiant glowing circular Start/Pause button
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

  // Radar Animation for headless test fallback
  late final AnimationController _pulseController;

  // Coordinates & State
  double _currentLat = GoogleMapsConfig.fallbackLatitude;
  double _currentLng = GoogleMapsConfig.fallbackLongitude;
  double _currentHeading = 0.0;
  String? _locationStatusMessage;
  bool _isFlyingIn = false;
  PlannedRoute? _plannedRoute;
  RouteProgressSnapshot? _routeProgress;
  bool _isMapSelectionMode = false;
  final RouteNavigationService _routeService = RouteNavigationService();

  // Auto-reroute, auto-follow & free-run road-snapping throttling
  DateTime? _lastRerouteAt;
  bool _isRerouting = false;
  int _lastSnappedPointCount = 0;
  bool _isSnappingRoads = false;
  bool _autoFollowEnabled = true;
  DateTime? _lastProcessedFixTime;

  // Walk visibility (Community vs Private), pinned notes, and area name
  static const String _walkVisibilityPrefKey = 'walk_visibility_pref';
  WalkVisibility _walkVisibility = WalkVisibility.community;
  final List<WalkNote> _walkNotes = [];
  String? _currentAreaName;
  String? _visibilityToast;
  Timer? _visibilityToastTimer;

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
    _controller =
        widget.controller ??
        RunController(
          config: const TrackingConfig(maxAccuracyM: 45.0, distanceFilterM: 2),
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
      _loadWalkVisibilityPref();
      // Do not run 60fps ticker on real devices to keep SurfaceView frame queue clean
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _initLocationSilently();
      });
    }
  }

  @override
  void dispose() {
    _simTimer?.cancel();
    _visibilityToastTimer?.cancel();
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
    final bool hasNewFix =
        lastPt != null && lastPt.timestamp != _lastProcessedFixTime;

    if (hasNewFix) {
      _lastProcessedFixTime = lastPt.timestamp;

      if (_plannedRoute != null) {
        final progress = RouteProgressTracker.computeProgress(
          routeCoords: _plannedRoute!.coordinates,
          userLat: lastPt.latitude,
          userLng: lastPt.longitude,
          fallbackHeadingDeg: lastPt.heading,
          minSegmentIndex: _routeProgress?.activeSegmentIndex,
        );
        _routeProgress = progress;

        if (_mapController.isReady) {
          _mapController.updateRouteProgress(progress);
          if (_autoFollowEnabled && !_isFlyingIn && _controller.isRunning) {
            _mapController.followRouteForward(progress);
          }
        }

        // Live automatic rerouting via Google Routes API v2 if runner goes off-route
        if (progress.isOffRoute && _controller.isRunning) {
          _maybeTriggerAutoReroute(lastPt.latitude, lastPt.longitude);
        }
      } else if (_mapController.isReady) {
        _mapController.updateRoute(_controller.trackPoints);

        // Periodically road-snap free-run trails via Google Roads API when key is set
        if (_controller.isRunning &&
            GoogleMapsConfig.hasApiKey &&
            !_isSnappingRoads &&
            _controller.trackPoints.length - _lastSnappedPointCount >= 20) {
          _snapFreeRunTrailToRoads();
        }

        if (_autoFollowEnabled && !_isFlyingIn && _controller.isRunning) {
          _mapController.manualFollow(lastPt);
        }
      }
    }

    setState(() {});
  }

  Future<void> _maybeTriggerAutoReroute(double lat, double lng) async {
    if (_isRerouting || _plannedRoute == null || !GoogleMapsConfig.hasApiKey) {
      return;
    }
    final now = DateTime.now();
    if (_lastRerouteAt != null &&
        now.difference(_lastRerouteAt!).inSeconds < 10) {
      return;
    }

    _isRerouting = true;
    _lastRerouteAt = now;

    try {
      final refreshed = await _routeService.fetchWalkingRoute(
        start: RouteLocation(
          name: 'Current Location',
          latitude: lat,
          longitude: lng,
        ),
        destination: _plannedRoute!.destination,
      );
      if (refreshed != null && mounted && _plannedRoute != null) {
        final nextProgress = RouteProgressTracker.computeProgress(
          routeCoords: refreshed.coordinates,
          userLat: lat,
          userLng: lng,
          fallbackHeadingDeg: _controller.smoothedHeadingDeg,
        );
        setState(() {
          _plannedRoute = refreshed;
          _routeProgress = nextProgress;
        });
        await _mapController.setPlannedRoute(
          refreshed.coordinates,
          destLat: refreshed.destination.latitude,
          destLng: refreshed.destination.longitude,
          destName: refreshed.destination.name,
          startLat: lat,
          startLng: lng,
        );
      }
    } catch (e) {
      debugPrint('RunningStartScreen auto-reroute error: $e');
    } finally {
      _isRerouting = false;
    }
  }

  Future<void> _snapFreeRunTrailToRoads() async {
    final pts = _controller.trackPoints;
    if (pts.length < 2) return;
    _isSnappingRoads = true;
    _lastSnappedPointCount = pts.length;

    try {
      final rawCoords = pts.map((p) => [p.longitude, p.latitude]).toList();
      final snapped = await _routeService.snapTrackToRoads(rawCoords);
      if (mounted && _plannedRoute == null && snapped.length >= 2) {
        await _mapController.updateSnappedFreeRunCoords(snapped);
      }
    } catch (e) {
      debugPrint('RunningStartScreen road-snap error: $e');
    } finally {
      _isSnappingRoads = false;
    }
  }

  /// Silently resolves user GPS coordinates in the background so the directional
  /// arrow and street-level fly-in are ready as soon as the user taps Start.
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

      geo.Position? accuratePos;
      try {
        accuratePos = await _controller.locationService.getCurrentPosition(
          timeout: const Duration(seconds: 4),
        );
      } catch (_) {}

      final initialPos =
          accuratePos ??
          await _controller.locationService.getLastKnownPosition();

      if (initialPos != null && mounted) {
        setState(() {
          _currentLat = initialPos.latitude;
          _currentLng = initialPos.longitude;
          _currentHeading = initialPos.heading >= 0 ? initialPos.heading : 0.0;
        });

        // Smoothly bring the map to the user's live neighborhood in 3D building perspective
        if (!_controller.isRunning &&
            _plannedRoute == null &&
            _mapController.isReady) {
          await _mapController.flyToCurrent(
            _currentLat,
            _currentLng,
            zoom: 17.2,
            pitch: _mapController.is3DEnabled ? 60.0 : 0.0,
            bearing: _currentHeading,
          );
        }

        _resolveAreaName(_currentLat, _currentLng);
      }
    } catch (e) {
      debugPrint('Location initialization error: $e');
    }
  }

  Future<void> _loadWalkVisibilityPref() async {
    if (_isTesting) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_walkVisibilityPrefKey);
      if (saved != null && mounted) {
        final next = WalkVisibility.values.firstWhere(
          (v) => v.name == saved,
          orElse: () => WalkVisibility.community,
        );
        setState(() => _walkVisibility = next);
      }
    } catch (_) {}
  }

  Future<void> _setWalkVisibility(WalkVisibility next) async {
    if (_walkVisibility == next) return;
    HapticFeedback.selectionClick();
    _visibilityToastTimer?.cancel();
    setState(() {
      _walkVisibility = next;
      _visibilityToast = next.isPrivate
          ? "Private · Others can't see your coverage map"
          : 'Community · Shared on community coverage map';
    });
    _visibilityToastTimer = Timer(const Duration(milliseconds: 2400), () {
      if (mounted) {
        setState(() => _visibilityToast = null);
      }
    });
    if (_isTesting) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_walkVisibilityPrefKey, next.name);
    } catch (_) {}
  }

  Future<void> _resolveAreaName(double lat, double lng) async {
    try {
      final loc = await _routeService.reverseGeocode(lat, lng);
      final raw = loc.address ?? loc.name;
      final parts = raw
          .split(',')
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty && !RegExp(r'^\d+$').hasMatch(s))
          .toList();
      final area = parts.length >= 3
          ? parts[parts.length - 3]
          : (parts.length >= 2 ? parts.first : loc.name);
      if (mounted &&
          area.isNotEmpty &&
          area != 'Selected Pin' &&
          area != 'Selected Location' &&
          !area.startsWith('Lat:') &&
          !area.startsWith('Lng:') &&
          !area.startsWith('GPS')) {
        setState(() => _currentAreaName = area);
      }
    } catch (_) {}
  }

  Future<void> _onMapCreated(GoogleMapController controller) async {
    await _mapController.onMapCreated(controller);

    if (_plannedRoute != null) {
      await _mapController.setPlannedRoute(
        _plannedRoute!.coordinates,
        destLat: _plannedRoute!.destination.latitude,
        destLng: _plannedRoute!.destination.longitude,
        destName: _plannedRoute!.destination.name,
        startLat: _plannedRoute!.start.latitude,
        startLng: _plannedRoute!.start.longitude,
      );
    } else if (!_controller.isRunning) {
      await _mapController.flyToCurrent(
        _currentLat,
        _currentLng,
        zoom: 17.2,
        pitch: _mapController.is3DEnabled ? 60.0 : 0.0,
        bearing: _currentHeading,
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

  void _onMapTapped(LatLng position) {
    if (_isTrackingActive) return;
    _handleMapSelection(position.latitude, position.longitude);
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

  /// Tapping Start triggers the smooth camera zoom-in down to street-level 3D
  /// tilt and begins live high-accuracy GPS tracking.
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
      if (_autoFollowEnabled) {
        await _mapController.enableFollowCamera(
          lat:
              _routeProgress?.snappedLat ??
              _controller.lastAcceptedPoint?.latitude,
          lng:
              _routeProgress?.snappedLng ??
              _controller.lastAcceptedPoint?.longitude,
          heading:
              _routeProgress?.forwardBearingDeg ??
              _controller.lastAcceptedPoint?.heading,
          forwardOffset: _plannedRoute != null,
        );
      }
    } else {
      // START: Begin live tracking and smoothly fly in if auto-follow is enabled
      _isFlyingIn = _autoFollowEnabled;
      _lastSnappedPointCount = 0;
      _lastProcessedFixTime = null;
      setState(() {});

      // 1. Start tracking metrics & native sensors immediately
      await _controller.start();

      // 2. Resolve freshest target coordinates
      final lastPoint = _controller.lastAcceptedPoint;
      final targetLat = lastPoint?.latitude ?? _currentLat;
      final targetLng = lastPoint?.longitude ?? _currentLng;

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

      // 3. Smooth fly-in down to street-level 3D perspective only if auto-follow is enabled
      if (_autoFollowEnabled && _mapController.isReady) {
        await _mapController.flyInToLocation(
          flyLat,
          flyLng,
          heading: targetHeading,
          forwardOffset: hasPlannedRoute,
        );

        // 4. Hand over to forward-facing follow camera after fly-in completes
        Future.delayed(const Duration(milliseconds: 1400), () {
          if (!mounted) return;
          _isFlyingIn = false;
          if (_controller.isRunning && _autoFollowEnabled) {
            _mapController.enableFollowCamera(
              lat:
                  _routeProgress?.snappedLat ??
                  _controller.lastAcceptedPoint?.latitude ??
                  flyLat,
              lng:
                  _routeProgress?.snappedLng ??
                  _controller.lastAcceptedPoint?.longitude ??
                  flyLng,
              heading:
                  _routeProgress?.forwardBearingDeg ??
                  _controller.lastAcceptedPoint?.heading ??
                  targetHeading,
              forwardOffset: _plannedRoute != null,
            );
          }
        });
      } else {
        _isFlyingIn = false;
      }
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

    final completedRouteName = _plannedRoute?.destination.name;
    final distanceKm = _controller.totalDistanceKm;
    final duration = _controller.movingDuration;
    final avgPace = _controller.averagePaceMinPerKm;
    final calories = _controller.estimatedCalories;
    final steps = (_controller.totalDistanceMeters / 0.762).round();
    final walkLat = _controller.lastAcceptedPoint?.latitude ?? _currentLat;
    final walkLng = _controller.lastAcceptedPoint?.longitude ?? _currentLng;
    var coveredCoords = _controller.trackPoints
        .map((p) => [p.longitude, p.latitude])
        .toList();
    if (coveredCoords.length < 2 &&
        _routeProgress != null &&
        _routeProgress!.completedCoordinates.length >= 2) {
      coveredCoords = _routeProgress!.completedCoordinates;
    } else if (coveredCoords.isEmpty) {
      coveredCoords = [
        [walkLng, walkLat],
      ];
    }
    final notesSnapshot = List<WalkNote>.from(_walkNotes);
    final visibilitySnapshot = _walkVisibility;
    final areaLabel = _currentAreaName ?? completedRouteName;

    _isFlyingIn = false;
    _plannedRoute = null;
    _routeProgress = null;
    _lastSnappedPointCount = 0;
    _walkNotes.clear();
    await _controller.finish();
    await _mapController.clearRoute();
    await _mapController.clearPlannedRoute();
    _mapController.clearWalkNotes();
    await _mapController.resetToGlobe(lat: _currentLat, lng: _currentLng);

    final priorWalks = await _controller.storage.loadWalkRecords();
    final previousRoutes = priorWalks
        .where((w) => w.coordinates.length >= 2)
        .map((w) => w.coordinates)
        .toList();
    final totalCoverageKm = priorWalks.fold<double>(
      distanceKm,
      (sum, w) => sum + w.distanceKm,
    );

    final record = SavedWalkRecord(
      id: '${DateTime.now().microsecondsSinceEpoch}',
      completedAt: DateTime.now(),
      distanceKm: distanceKm,
      steps: steps,
      durationSeconds: duration.inSeconds,
      visibility: visibilitySnapshot,
      locationLabel: areaLabel,
      coordinates: coveredCoords,
      notes: notesSnapshot,
    );
    await _controller.storage.saveWalkRecord(record);

    if (mounted) {
      setState(() {});
      await Navigator.of(context).push(
        RunCompleteScreen.route(
          distanceKm: distanceKm,
          steps: steps,
          duration: duration,
          averagePaceMinPerKm: avgPace,
          calories: calories,
          destinationName: completedRouteName,
          coveredCoordinates: coveredCoords,
          previousRoutes: previousRoutes,
          totalCoverageKm: totalCoverageKm,
          locationLabel: areaLabel,
          centerLat: walkLat,
          centerLng: walkLng,
          visibility: visibilitySnapshot,
          notes: notesSnapshot,
          onVisibilityChanged: (next) {
            _controller.storage.updateWalkVisibility(record.id, next);
          },
          onSaveAndContinue: () {
            if (Navigator.of(context).canPop()) {
              Navigator.of(context).pop();
            }
          },
          onGoHome: () {
            // Pop RunCompleteScreen, then close RunningStartScreen back to home
            if (Navigator.of(context).canPop()) {
              Navigator.of(context).pop();
            }
            if (widget.onClose != null) {
              widget.onClose!();
            } else if (Navigator.of(context).canPop()) {
              Navigator.of(context).pop();
            }
          },
        ),
      );
    }
  }

  String _formatTimer(int totalSeconds) {
    final minutes = totalSeconds ~/ 60;
    final seconds = totalSeconds % 60;
    final minsStr = minutes.toString().padLeft(2, '0');
    final secsStr = seconds.toString().padLeft(2, '0');
    return '$minsStr:$secsStr';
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
          // 1. Full-Screen Interactive Google Maps 3D Dusk Canvas
          RepaintBoundary(child: _buildGoogleMapLayer()),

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

          // 3b. Top-Right Route & Destination Picker Button
          Positioned(
            right: 20,
            top: MediaQuery.of(context).padding.top + 12,
            child: _buildRouteDestinationButton(),
          ),

          // 3b-ii. Auto-Follow / Auto-Zoom Toggle Button
          Positioned(
            right: 20,
            top: MediaQuery.of(context).padding.top + 66,
            child: _buildAutoFollowToggleButton(),
          ),

          // 3b-iii. Add Note While Walking Button
          Positioned(
            right: 20,
            top: MediaQuery.of(context).padding.top + 120,
            child: _buildAddNoteButton(),
          ),

          // 3c. Active Destination Pill (shows destination & remaining distance while running)
          if (_plannedRoute != null && _isTrackingActive)
            Positioned(
              top: MediaQuery.of(context).padding.top + 14,
              left: 74,
              right: 74,
              child: Center(child: _buildPlannedRoutePill()),
            ),

          // 3c-ii. Private vs Community Walk Visibility Selector Pill
          Positioned(
            top:
                MediaQuery.of(context).padding.top +
                ((_plannedRoute != null && _isTrackingActive) ? 62 : 14),
            left: 74,
            right: 74,
            child: Center(child: _buildVisibilityTogglePill()),
          ),

          // 3c-iii. Transient Visibility Privacy Toast
          if (_visibilityToast != null &&
              !_isMapSelectionMode &&
              _locationStatusMessage == null)
            Positioned(
              top: MediaQuery.of(context).padding.top + 66,
              left: 48,
              right: 48,
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFF141418).withValues(alpha: 0.92),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    _visibilityToast!,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.bodySmall.copyWith(
                      color: Colors.white,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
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

  /// Builds the Google Maps 3D Dusk layer with custom arrow, split glowing
  /// route, dashed road connector, and 3D buildings.
  Widget _buildGoogleMapLayer() {
    if (!_isTesting) {
      return Listener(
        onPointerDown: (_) {
          if (_autoFollowEnabled) {
            setState(() => _autoFollowEnabled = false);
            _mapController.disableFollowCamera();
          }
        },
        child: ListenableBuilder(
          listenable: _mapController,
          builder: (context, _) {
            return GoogleMap(
              key: const ValueKey('google_maps_3d_dusk_screen'),
              initialCameraPosition: CameraPosition(
                target: LatLng(_currentLat, _currentLng),
                zoom: GoogleMapsConfig.overviewZoom,
                tilt: 0.0,
              ),
              mapType: _mapController.mapType,
              style: _mapController.mapStyle,
              buildingsEnabled: true,
              indoorViewEnabled: false,
              trafficEnabled: false,
              compassEnabled: false,
              mapToolbarEnabled: false,
              zoomControlsEnabled: false,
              myLocationEnabled:
                  true, // Native Google Maps location dot without custom arrow
              myLocationButtonEnabled: false,
              tiltGesturesEnabled: true,
              rotateGesturesEnabled: true,
              padding: _mapController.mapPadding,
              polylines: _mapController.polylines,
              markers: _mapController.markers,
              circles: _mapController.circles,
              onMapCreated: _onMapCreated,
              onCameraMove: _mapController.onCameraMove,
              onTap: _onMapTapped,
            );
          },
        ),
      );
    }

    // Headless test fallback
    return GestureDetector(
      key: const ValueKey('google_maps_test_gesture_detector'),
      onTap: () {
        _handleMapSelection(_currentLat + 0.01, _currentLng + 0.01);
      },
      child: CustomPaint(
        size: const Size(800, 1200),
        painter: _GoogleMapDarkTerrainPainter(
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
          child: BoldCloseIcon(size: 16, strokeWidth: 2.8, color: Colors.white),
        ),
      ),
    );
  }

  /// Top-right Route & Destination Picker Button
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
            if (_mapController.isReady) {
              _mapController.flyToCurrent(
                _controller.lastAcceptedPoint?.latitude ?? _currentLat,
                _controller.lastAcceptedPoint?.longitude ?? _currentLng,
                zoom: 15.8,
                pitch: 0.0,
              );
            }
          },
        );
      },
      child: Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          color: hasRoute ? AppColors.primary : Colors.white,
          borderRadius: BorderRadius.circular(999),
          boxShadow: [
            BoxShadow(
              color: hasRoute
                  ? AppColors.primary.withValues(alpha: 0.35)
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
            color: hasRoute ? Colors.white : const Color(0xFF131D2E),
          ),
        ),
      ),
    );
  }

  /// Auto-Follow / Auto-Zoom Toggle Button (enable or disable camera auto-tracking)
  Widget _buildAutoFollowToggleButton() {
    return GestureDetector(
      onTap: () async {
        HapticFeedback.lightImpact();
        final next = !_autoFollowEnabled;
        setState(() {
          _autoFollowEnabled = next;
        });

        if (next) {
          final targetLat =
              _routeProgress?.snappedLat ??
              _controller.lastAcceptedPoint?.latitude ??
              _currentLat;
          final targetLng =
              _routeProgress?.snappedLng ??
              _controller.lastAcceptedPoint?.longitude ??
              _currentLng;
          final targetHeading =
              _routeProgress?.forwardBearingDeg ??
              _controller.lastAcceptedPoint?.heading ??
              _currentHeading;

          await _mapController.enableFollowCamera(
            lat: targetLat,
            lng: targetLng,
            heading: targetHeading,
            forwardOffset: _plannedRoute != null,
          );
        } else {
          _isFlyingIn = false;
          _mapController.disableFollowCamera();
        }
      },
      child: Tooltip(
        message: _autoFollowEnabled ? 'Auto-Follow: On' : 'Auto-Follow: Off',
        child: Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: _autoFollowEnabled ? AppColors.primary : Colors.black12,
              width: _autoFollowEnabled ? 2.0 : 1.0,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.18),
                blurRadius: 8,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: Center(
            child: Icon(
              _autoFollowEnabled
                  ? Icons.gps_fixed_rounded
                  : Icons.gps_not_fixed_rounded,
              size: 22,
              color: _autoFollowEnabled
                  ? AppColors.primary
                  : const Color(0xFF131D2E),
            ),
          ),
        ),
      ),
    );
  }

  /// Borderless full-rounded Community vs Private walk visibility selector pill
  Widget _buildVisibilityTogglePill() {
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: const Color(0xFF141418).withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildVisibilitySegment(
            label: 'Community',
            icon: Icons.public_rounded,
            selected: !_walkVisibility.isPrivate,
            onTap: () => _setWalkVisibility(WalkVisibility.community),
          ),
          _buildVisibilitySegment(
            label: 'Private',
            icon: Icons.lock_rounded,
            selected: _walkVisibility.isPrivate,
            onTap: () => _setWalkVisibility(WalkVisibility.private),
          ),
        ],
      ),
    );
  }

  Widget _buildVisibilitySegment({
    required String label,
    required IconData icon,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? AppColors.primary : Colors.transparent,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 13,
              color: selected ? Colors.white : Colors.white70,
            ),
            const SizedBox(width: 5),
            Text(
              label,
              style: AppTypography.bodySmall.copyWith(
                color: selected ? Colors.white : Colors.white70,
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Floating borderless full-rounded button for pinning prayer notes while walking
  Widget _buildAddNoteButton() {
    final count = _walkNotes.length;
    return GestureDetector(
      onTap: () {
        HapticFeedback.lightImpact();
        final lat = _controller.lastAcceptedPoint?.latitude ?? _currentLat;
        final lng = _controller.lastAcceptedPoint?.longitude ?? _currentLng;
        WalkNoteSheet.show(
          context: context,
          currentLat: lat,
          currentLng: lng,
          existingNotes: _walkNotes,
          onNoteAdded: (note) {
            if (!mounted) return;
            setState(() => _walkNotes.add(note));
            if (!_isTesting && _mapController.isReady) {
              _mapController.setWalkNotes(_walkNotes);
            }
          },
          onNoteDeleted: (noteId) {
            if (!mounted) return;
            setState(() => _walkNotes.removeWhere((n) => n.id == noteId));
            if (!_isTesting && _mapController.isReady) {
              _mapController.setWalkNotes(_walkNotes);
            }
          },
        );
      },
      child: Tooltip(
        message: 'Add Walk Note',
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(999),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.20),
                    blurRadius: 8,
                    offset: const Offset(0, 3),
                  ),
                ],
              ),
              child: const Center(
                child: Icon(
                  Icons.edit_note_rounded,
                  size: 24,
                  color: Color(0xFF131D2E),
                ),
              ),
            ),
            if (count > 0)
              Positioned(
                top: -4,
                right: -4,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: const BoxDecoration(
                    color: AppColors.primary,
                    shape: BoxShape.circle,
                  ),
                  child: Text(
                    '$count',
                    style: AppTypography.bodySmall.copyWith(
                      color: Colors.white,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
          ],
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
    final bool isArrived =
        _isTrackingActive && (_routeProgress?.isArrived ?? false);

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
          borderRadius: BorderRadius.circular(999),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.35),
              blurRadius: 10,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(
              Icons.navigation_rounded,
              color: AppColors.primaryLight,
              size: 14,
            ),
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
        color: AppColors.primary,
        borderRadius: BorderRadius.circular(999),
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withValues(alpha: 0.40),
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
            child: const Icon(
              Icons.close_rounded,
              color: Colors.white,
              size: 16,
            ),
          ),
        ],
      ),
    );
  }

  /// Full-rounded selected-pin pill card displayed above the metrics before starting a run,
  /// styled in RevivalStep's dark surface & brand-red theme.
  Widget _buildFloatingDestinationCard() {
    if (_plannedRoute == null || _isTrackingActive) {
      return const SizedBox.shrink();
    }

    final dest = _plannedRoute!.destination;
    final rawAddress = dest.address?.trim();
    final hasDistinctAddress =
        rawAddress != null && rawAddress.isNotEmpty && rawAddress != dest.name;
    final subtitleText = hasDistinctAddress
        ? rawAddress
        : '~${_plannedRoute!.estimatedWalkingMinutes} min walk';

    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: GestureDetector(
        onTap: () {
          HapticFeedback.lightImpact();
          if (_mapController.isReady) {
            _mapController.frameRouteBounds(
              _plannedRoute!.start.latitude,
              _plannedRoute!.start.longitude,
              dest.latitude,
              dest.longitude,
            );
          }
        },
        child: Container(
          padding: const EdgeInsets.fromLTRB(8, 8, 12, 8),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(999),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.45),
                blurRadius: 18,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Row(
            children: [
              // Left full-rounded brand-red pin badge
              Container(
                width: 48,
                height: 48,
                decoration: const BoxDecoration(
                  color: AppColors.primary,
                  shape: BoxShape.circle,
                ),
                child: const Center(
                  child: Icon(
                    Icons.location_on_rounded,
                    color: Colors.white,
                    size: 24,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              // Middle 2-line title & subtitle
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      dest.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.base.copyWith(
                        color: AppColors.textPrimary,
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.2,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitleText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.base.copyWith(
                        color: AppColors.textSecondary,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              // Compact brand-red distance readout
              Text(
                '${_plannedRoute!.distanceKm.toStringAsFixed(2)} km',
                style: AppTypography.base.copyWith(
                  color: AppColors.primaryLight,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(width: 10),
              // Full-rounded circular close button
              GestureDetector(
                onTap: () {
                  HapticFeedback.lightImpact();
                  _onRouteCleared();
                },
                behavior: HitTestBehavior.opaque,
                child: Container(
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.10),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.close_rounded,
                    color: Colors.white70,
                    size: 16,
                  ),
                ),
              ),
            ],
          ),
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
        _buildMetricColumn(
          value: _displayRangeKm.toStringAsFixed(2),
          label: 'Range (km)',
        ),
        _buildMetricColumn(value: _displaySteps.toString(), label: 'Steps'),
        _buildMetricColumn(value: _formatTimer(_displaySeconds), label: 'Time'),
      ],
    );
  }

  Widget _buildMetricColumn({required String value, required String label}) {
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
          Container(
            width: 74,
            height: 74,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: const RadialGradient(
                center: Alignment(0.0, -0.25),
                radius: 1.05,
                colors: [
                  Color(0xFFD926B8),
                  Color(0xFFFF0050),
                  Color(0xFFFF8577),
                  Color(0xFFFFD4C7),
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
}

/// Custom dark terrain canvas fallback for headless widget tests
class _GoogleMapDarkTerrainPainter extends CustomPainter {
  final double pulseProgress;

  _GoogleMapDarkTerrainPainter({required this.pulseProgress});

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
  bool shouldRepaint(covariant _GoogleMapDarkTerrainPainter oldDelegate) {
    return oldDelegate.pulseProgress != pulseProgress;
  }
}
