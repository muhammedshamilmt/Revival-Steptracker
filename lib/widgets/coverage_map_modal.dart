import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import '../run/nav_map_icons.dart';
import '../run/run_models.dart';
import '../services/google_maps_config.dart';
import '../theme/app_colors.dart';
import '../theme/app_typography.dart';

bool get _isFlutterTest =>
    !const bool.fromEnvironment('dart.vm.product') &&
    Platform.environment.containsKey('FLUTTER_TEST');

const double _kCoverage3DTilt = 60.0;

/// Drops raw GPS/coordinate fallback strings (e.g. `"Lat: 37.7858"`) so only
/// real city, neighborhood, or route names appear in coverage headlines.
String? sanitizeCoverageLocationLabel(String? raw) {
  final trimmed = raw?.trim() ?? '';
  if (trimmed.isEmpty) return null;
  final lower = trimmed.toLowerCase();
  if (lower.startsWith('lat:') ||
      lower.startsWith('lng:') ||
      lower.startsWith('gps') ||
      lower == 'selected pin' ||
      lower == 'selected location') {
    return null;
  }
  return trimmed;
}

/// Computes a 3D tilted camera position (`tilt: 60°`) auto-aligned to the
/// primary direction of [routePoints] and framed cleanly over [allPoints].
CameraPosition computeAligned3DCoverageCamera(
  List<LatLng> routePoints,
  List<LatLng> allPoints,
  LatLng fallbackAnchor,
) {
  final pts = allPoints.isNotEmpty ? allPoints : [fallbackAnchor];
  double minLat = pts.first.latitude;
  double maxLat = pts.first.latitude;
  double minLng = pts.first.longitude;
  double maxLng = pts.first.longitude;
  for (final p in pts) {
    minLat = math.min(minLat, p.latitude);
    maxLat = math.max(maxLat, p.latitude);
    minLng = math.min(minLng, p.longitude);
    maxLng = math.max(maxLng, p.longitude);
  }

  final center = LatLng((minLat + maxLat) / 2.0, (minLng + maxLng) / 2.0);
  final span = math.max(maxLat - minLat, maxLng - minLng);
  final zoom = span < 0.0004
      ? 17.4
      : (16.4 - math.log(span / 0.0035) / math.ln2).clamp(14.8, 17.4);

  double bearing = 0.0;
  if (routePoints.length >= 2) {
    final start = routePoints.first;
    final isClosed =
        (routePoints.first.latitude - routePoints.last.latitude).abs() < 1e-6 &&
        (routePoints.first.longitude - routePoints.last.longitude).abs() < 1e-6;
    final target = (isClosed && routePoints.length > 2)
        ? routePoints[routePoints.length ~/ 2]
        : routePoints.last;
    if ((start.latitude - target.latitude).abs() +
            (start.longitude - target.longitude).abs() >
        1e-6) {
      final lat1 = start.latitude * math.pi / 180.0;
      final lat2 = target.latitude * math.pi / 180.0;
      final dLon = (target.longitude - start.longitude) * math.pi / 180.0;
      final y = math.sin(dLon) * math.cos(lat2);
      final x =
          math.cos(lat1) * math.sin(lat2) -
          math.sin(lat1) * math.cos(lat2) * math.cos(dLon);
      bearing = (math.atan2(y, x) * 180.0 / math.pi + 360.0) % 360.0;
    }
  }

  return CameraPosition(
    target: center,
    zoom: zoom,
    tilt: _kCoverage3DTilt,
    bearing: bearing,
  );
}

/// When true, stationary/simulator walks with fewer than 2 GPS fixes render
/// a realistic neighborhood walking loop around the anchor location for demo
/// previewing. Real walks with >= 2 recorded GPS points always render dynamically.
const bool kEnableDemoCoveragePathFallback = true;

/// Builds a realistic closed neighborhood walking loop (~0.45 km perimeter)
/// anchored at ([centerLat], [centerLng]) so notes pinned at the current
/// location sit directly along the demo covered path.
List<List<double>> buildDemoCoverageLoop(double centerLat, double centerLng) {
  return [
    [centerLng, centerLat],
    [centerLng + 0.0014, centerLat + 0.0005],
    [centerLng + 0.0020, centerLat + 0.0016],
    [centerLng + 0.0010, centerLat + 0.0023],
    [centerLng - 0.0006, centerLat + 0.0018],
    [centerLng - 0.0011, centerLat + 0.0008],
    [centerLng, centerLat],
  ];
}

/// Builds a smaller adjacent block loop slightly northwest of
/// ([centerLat], [centerLng]) to preview multi-walk neighborhood coverage.
List<List<double>> buildDemoPreviousLoop(double centerLat, double centerLng) {
  final lat = centerLat + 0.0027;
  final lng = centerLng - 0.0022;
  return [
    [lng, lat],
    [lng + 0.0010, lat + 0.0003],
    [lng + 0.0013, lat + 0.0011],
    [lng + 0.0002, lat + 0.0014],
    [lng - 0.0006, lat + 0.0007],
    [lng, lat],
  ];
}

class _CoverageOverlays {
  final LatLng anchor;
  final List<LatLng> primaryRoutePts;
  final List<LatLng> allPoints;
  final Set<Polyline> polylines;
  final Set<Marker> markers;

  const _CoverageOverlays({
    required this.anchor,
    required this.primaryRoutePts,
    required this.allPoints,
    required this.polylines,
    required this.markers,
  });
}

_CoverageOverlays _buildCoverageOverlays({
  required String prefix,
  required List<List<double>> coveredCoordinates,
  required List<List<List<double>>> previousRoutes,
  required List<WalkNote> notes,
  required double? centerLat,
  required double? centerLng,
  required BitmapDescriptor? noteIcon,
  required bool isDetail,
}) {
  List<LatLng> toLatLngs(List<List<double>> coords) =>
      coords.map((c) => LatLng(c[1], c[0])).toList();

  final currentPts = toLatLngs(coveredCoordinates);
  final prevRoutePts = previousRoutes.map(toLatLngs).toList();
  final notePts = notes.map((n) => LatLng(n.latitude, n.longitude)).toList();

  LatLng anchor;
  if (currentPts.isNotEmpty) {
    anchor = currentPts.first;
  } else if (prevRoutePts.any((r) => r.isNotEmpty)) {
    anchor = prevRoutePts.firstWhere((r) => r.isNotEmpty).first;
  } else if (notePts.isNotEmpty) {
    anchor = notePts.first;
  } else if (centerLat != null && centerLng != null) {
    anchor = LatLng(centerLat, centerLng);
  } else {
    anchor = const LatLng(
      GoogleMapsConfig.fallbackLatitude,
      GoogleMapsConfig.fallbackLongitude,
    );
  }

  final allPoints = <LatLng>[];

  final bool useDemoPath =
      kEnableDemoCoveragePathFallback && currentPts.length < 2;
  final effectiveCurrentPts = useDemoPath
      ? toLatLngs(buildDemoCoverageLoop(anchor.latitude, anchor.longitude))
      : currentPts;
  final effectivePrevRoutePts = (useDemoPath && prevRoutePts.isEmpty)
      ? [toLatLngs(buildDemoPreviousLoop(anchor.latitude, anchor.longitude))]
      : prevRoutePts;

  allPoints
    ..addAll(effectiveCurrentPts)
    ..addAll([for (final r in effectivePrevRoutePts) ...r])
    ..addAll(notePts);
  if (allPoints.isEmpty) {
    allPoints.add(anchor);
  }

  final polylines = <Polyline>{};
  final markers = <Marker>{};

  // Previous covered routes (clean path only, no corridor spread)
  for (int i = 0; i < effectivePrevRoutePts.length; i++) {
    final pts = effectivePrevRoutePts[i];
    if (pts.length >= 2) {
      polylines.add(
        Polyline(
          polylineId: PolylineId('${prefix}_prev_path_$i'),
          points: pts,
          color: AppColors.primary.withValues(alpha: 0.75),
          width: isDetail ? 4 : 3,
          startCap: Cap.roundCap,
          endCap: Cap.roundCap,
          jointType: JointType.round,
          zIndex: 2,
        ),
      );
    }
  }

  // Current covered route (clean solid brand-red path only, matching main map)
  if (effectiveCurrentPts.length >= 2) {
    polylines.add(
      Polyline(
        polylineId: PolylineId('${prefix}_cur_path'),
        points: effectiveCurrentPts,
        color: AppColors.primary,
        width: isDetail ? 6 : 5,
        startCap: Cap.roundCap,
        endCap: Cap.roundCap,
        jointType: JointType.round,
        zIndex: 4,
      ),
    );
  }

  // Pinned walk note markers
  for (final note in notes) {
    markers.add(
      Marker(
        markerId: MarkerId('${prefix}_note_${note.id}'),
        position: LatLng(note.latitude, note.longitude),
        icon:
            noteIcon ??
            BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueYellow),
        anchor: const Offset(0.5, 0.5),
        infoWindow: InfoWindow(title: 'Walk Note', snippet: note.text),
        zIndexInt: 7,
      ),
    );
  }

  return _CoverageOverlays(
    anchor: anchor,
    primaryRoutePts: effectiveCurrentPts,
    allPoints: allPoints,
    polylines: polylines,
    markers: markers,
  );
}

/// Compact preview card rendered directly below the completion stats on
/// `RunCompleteScreen`, styled after the uploaded coverage reference in
/// RevivalStep's dark `#1E1F24` & brand-red `#FF0050` theme.
class CoverageMapPreviewCard extends StatefulWidget {
  final double distanceKm;
  final double? totalCoverageKm;
  final String? locationLabel;
  final double? centerLat;
  final double? centerLng;
  final List<List<double>> coveredCoordinates;
  final List<List<List<double>>> previousRoutes;
  final WalkVisibility visibility;
  final List<WalkNote> notes;
  final VoidCallback onTap;

  const CoverageMapPreviewCard({
    super.key,
    required this.distanceKm,
    this.totalCoverageKm,
    this.locationLabel,
    this.centerLat,
    this.centerLng,
    this.coveredCoordinates = const [],
    this.previousRoutes = const [],
    this.visibility = WalkVisibility.community,
    this.notes = const [],
    required this.onTap,
  });

  @override
  State<CoverageMapPreviewCard> createState() => _CoverageMapPreviewCardState();
}

class _CoverageMapPreviewCardState extends State<CoverageMapPreviewCard> {
  BitmapDescriptor? _noteIcon;

  @override
  void initState() {
    super.initState();
    if (!_isFlutterTest) {
      _loadIcons();
    }
  }

  Future<void> _loadIcons() async {
    if (widget.notes.isEmpty) return;
    try {
      final icon = await NavMapIcons.getNotePinDescriptor();
      if (!mounted) return;
      setState(() => _noteIcon = icon);
    } catch (_) {}
  }

  Future<void> _fitBounds(
    GoogleMapController controller,
    _CoverageOverlays overlays,
  ) async {
    final allPoints = overlays.allPoints;
    if (allPoints.isEmpty) {
      try {
        await controller.moveCamera(
          CameraUpdate.newLatLngZoom(overlays.anchor, 16.0),
        );
      } catch (_) {}
      return;
    }

    double minLat = allPoints.first.latitude;
    double maxLat = allPoints.first.latitude;
    double minLng = allPoints.first.longitude;
    double maxLng = allPoints.first.longitude;
    for (final p in allPoints) {
      minLat = math.min(minLat, p.latitude);
      maxLat = math.max(maxLat, p.latitude);
      minLng = math.min(minLng, p.longitude);
      maxLng = math.max(maxLng, p.longitude);
    }

    try {
      if ((maxLat - minLat).abs() < 0.0002 &&
          (maxLng - minLng).abs() < 0.0002) {
        await controller.moveCamera(
          CameraUpdate.newLatLngZoom(overlays.anchor, 16.0),
        );
      } else {
        await controller.moveCamera(
          CameraUpdate.newLatLngBounds(
            LatLngBounds(
              southwest: LatLng(minLat, minLng),
              northeast: LatLng(maxLat, maxLng),
            ),
            36.0,
          ),
        );
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final displayKm = widget.totalCoverageKm ?? widget.distanceKm;
    final cleanLoc = sanitizeCoverageLocationLabel(widget.locationLabel);
    final areaSuffix = cleanLoc != null ? ' of $cleanLoc' : '';
    final isPrivate = widget.visibility.isPrivate;

    final overlays = _buildCoverageOverlays(
      prefix: 'cov',
      coveredCoordinates: widget.coveredCoordinates,
      previousRoutes: widget.previousRoutes,
      notes: widget.notes,
      centerLat: widget.centerLat,
      centerLng: widget.centerLng,
      noteIcon: _noteIcon,
      isDetail: false,
    );

    return GestureDetector(
      onTap: () {
        HapticFeedback.lightImpact();
        widget.onTap();
      },
      child: Container(
        width: double.infinity,
        decoration: BoxDecoration(
          color: AppColors.background,
          borderRadius: BorderRadius.circular(22),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              // Top real Google Map canvas with visibility pill badge
              SizedBox(
                height: 168,
                width: double.infinity,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (!_isFlutterTest)
                      AbsorbPointer(
                        child: GoogleMap(
                          initialCameraPosition: CameraPosition(
                            target: overlays.anchor,
                            zoom: 16.0,
                          ),
                          mapType: MapType.normal,
                          buildingsEnabled: false,
                          scrollGesturesEnabled: false,
                          zoomGesturesEnabled: false,
                          rotateGesturesEnabled: false,
                          tiltGesturesEnabled: false,
                          myLocationEnabled: false,
                          myLocationButtonEnabled: false,
                          zoomControlsEnabled: false,
                          mapToolbarEnabled: false,
                          compassEnabled: false,
                          polylines: overlays.polylines,
                          markers: overlays.markers,
                          onMapCreated: (c) => _fitBounds(c, overlays),
                        ),
                      )
                    else
                      CustomPaint(
                        painter: _CoverageMapFallbackPainter(
                          noteCount: widget.notes.length,
                        ),
                      ),

                    // Top-right full-rounded borderless visibility pill
                    Positioned(
                      top: 12,
                      right: 12,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 11,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: isPrivate
                              ? AppColors.background
                              : AppColors.primary,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              isPrivate
                                  ? Icons.lock_rounded
                                  : Icons.public_rounded,
                              color: Colors.white,
                              size: 13,
                            ),
                            const SizedBox(width: 5),
                            Text(
                              isPrivate ? 'Private' : 'Community',
                              style: AppTypography.bodySmall.copyWith(
                                color: Colors.white,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              // Bottom Footer matching reference coverage card
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      "You've prayed over ${displayKm.toStringAsFixed(2)} km$areaSuffix",
                      style: AppTypography.base.copyWith(
                        color: AppColors.textPrimary,
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.2,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Text(
                          'Tap to open your coverage map',
                          style: AppTypography.bodyMedium.copyWith(
                            color: AppColors.primaryLight,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(width: 6),
                        const Icon(
                          Icons.arrow_forward_rounded,
                          color: AppColors.primaryLight,
                          size: 16,
                        ),
                      ],
                    ),
                    if (widget.notes.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          const Icon(
                            Icons.edit_note_rounded,
                            color: AppColors.starGold,
                            size: 16,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            '${widget.notes.length} ${widget.notes.length == 1 ? 'note' : 'notes'} pinned along route',
                            style: AppTypography.bodySmall.copyWith(
                              color: AppColors.textSecondary,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Full-screen interactive coverage map modal showing all covered routes,
/// highlighted covered area in brand red, pinned notes (tap to focus camera),
/// and live Private / Community visibility toggle.
class CoverageMapModal extends StatefulWidget {
  final double distanceKm;
  final double? totalCoverageKm;
  final String? locationLabel;
  final double? centerLat;
  final double? centerLng;
  final List<List<double>> coveredCoordinates;
  final List<List<List<double>>> previousRoutes;
  final WalkVisibility visibility;
  final List<WalkNote> notes;
  final ValueChanged<WalkVisibility>? onVisibilityChanged;
  final String? headerBadgeText;
  final String? summaryTitle;
  final String? summarySubtitle;

  const CoverageMapModal({
    super.key,
    required this.distanceKm,
    this.totalCoverageKm,
    this.locationLabel,
    this.centerLat,
    this.centerLng,
    this.coveredCoordinates = const [],
    this.previousRoutes = const [],
    this.visibility = WalkVisibility.community,
    this.notes = const [],
    this.onVisibilityChanged,
    this.headerBadgeText,
    this.summaryTitle,
    this.summarySubtitle,
  });

  static Future<void> show({
    required BuildContext context,
    required double distanceKm,
    double? totalCoverageKm,
    String? locationLabel,
    double? centerLat,
    double? centerLng,
    required List<List<double>> coveredCoordinates,
    List<List<List<double>>> previousRoutes = const [],
    required WalkVisibility visibility,
    List<WalkNote> notes = const [],
    ValueChanged<WalkVisibility>? onVisibilityChanged,
    String? headerBadgeText,
    String? summaryTitle,
    String? summarySubtitle,
  }) {
    return Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => CoverageMapModal(
          distanceKm: distanceKm,
          totalCoverageKm: totalCoverageKm,
          locationLabel: locationLabel,
          centerLat: centerLat,
          centerLng: centerLng,
          coveredCoordinates: coveredCoordinates,
          previousRoutes: previousRoutes,
          visibility: visibility,
          notes: notes,
          onVisibilityChanged: onVisibilityChanged,
          headerBadgeText: headerBadgeText,
          summaryTitle: summaryTitle,
          summarySubtitle: summarySubtitle,
        ),
      ),
    );
  }

  @override
  State<CoverageMapModal> createState() => _CoverageMapModalState();
}

class _CoverageMapModalState extends State<CoverageMapModal> {
  late WalkVisibility _visibility;
  bool _autoAlignEnabled = true;
  GoogleMapController? _mapController;
  BitmapDescriptor? _noteIcon;
  late CameraPosition _alignedCamera;

  @override
  void initState() {
    super.initState();
    _visibility = widget.visibility;
    if (!_isFlutterTest) {
      _loadIcons();
    }
  }

  Future<void> _loadIcons() async {
    if (widget.notes.isEmpty) return;
    try {
      final icon = await NavMapIcons.getNotePinDescriptor();
      if (!mounted) return;
      setState(() => _noteIcon = icon);
    } catch (_) {}
  }

  void _toggleVisibility() {
    HapticFeedback.lightImpact();
    final next = _visibility.isPrivate
        ? WalkVisibility.community
        : WalkVisibility.private;
    setState(() => _visibility = next);
    widget.onVisibilityChanged?.call(next);
  }

  Future<void> _toggleAutoAlign() async {
    HapticFeedback.lightImpact();
    final next = !_autoAlignEnabled;
    setState(() => _autoAlignEnabled = next);
    if (next && _mapController != null) {
      try {
        await _mapController!.animateCamera(
          CameraUpdate.newCameraPosition(_alignedCamera),
        );
      } catch (_) {}
    }
  }

  Future<void> _onMapCreated(
    GoogleMapController controller,
    CameraPosition alignedCamera,
  ) async {
    _mapController = controller;
    try {
      await controller.animateCamera(
        CameraUpdate.newCameraPosition(alignedCamera),
      );
    } catch (_) {}
  }

  Future<void> _focusNote(WalkNote note) async {
    HapticFeedback.selectionClick();
    if (_mapController == null) return;
    try {
      await _mapController!.animateCamera(
        CameraUpdate.newCameraPosition(
          CameraPosition(
            target: LatLng(note.latitude, note.longitude),
            zoom: 17.5,
            tilt: _kCoverage3DTilt,
            bearing: _alignedCamera.bearing,
          ),
        ),
      );
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final displayKm = widget.totalCoverageKm ?? widget.distanceKm;
    final cleanLoc = sanitizeCoverageLocationLabel(widget.locationLabel);
    final areaSuffix = cleanLoc != null ? ' of $cleanLoc' : '';
    final isPrivate = _visibility.isPrivate;

    final overlays = _buildCoverageOverlays(
      prefix: 'modal',
      coveredCoordinates: widget.coveredCoordinates,
      previousRoutes: widget.previousRoutes,
      notes: widget.notes,
      centerLat: widget.centerLat,
      centerLng: widget.centerLng,
      noteIcon: _noteIcon,
      isDetail: true,
    );
    _alignedCamera = computeAligned3DCoverageCamera(
      overlays.primaryRoutePts,
      overlays.allPoints,
      overlays.anchor,
    );

    return Scaffold(
      backgroundColor: AppColors.background,
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (!_isFlutterTest)
            Listener(
              onPointerDown: (_) {
                if (_autoAlignEnabled) {
                  setState(() => _autoAlignEnabled = false);
                }
              },
              child: GoogleMap(
                initialCameraPosition: _alignedCamera,
                mapType: MapType.normal,
                buildingsEnabled: true,
                tiltGesturesEnabled: true,
                rotateGesturesEnabled: true,
                myLocationEnabled: false,
                myLocationButtonEnabled: false,
                compassEnabled: false,
                mapToolbarEnabled: false,
                zoomControlsEnabled: false,
                padding: EdgeInsets.only(
                  top: 84,
                  bottom: widget.notes.isNotEmpty ? 200 : 120,
                ),
                polylines: overlays.polylines,
                markers: overlays.markers,
                onMapCreated: (c) => _onMapCreated(c, _alignedCamera),
              ),
            )
          else
            CustomPaint(
              painter: _CoverageMapFallbackPainter(
                noteCount: widget.notes.length,
              ),
            ),

          // Top bar: Circular Close Button + Borderless Community / Private Toggle Pill
          Positioned(
            top: MediaQuery.of(context).padding.top + 12,
            left: 20,
            right: 20,
            child: Row(
              children: [
                GestureDetector(
                  onTap: () {
                    HapticFeedback.lightImpact();
                    Navigator.of(context).pop();
                  },
                  child: Container(
                    width: 44,
                    height: 44,
                    decoration: const BoxDecoration(
                      color: AppColors.background,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.close_rounded,
                      color: Colors.white,
                      size: 20,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: GestureDetector(
                    onTap: widget.headerBadgeText != null
                        ? null
                        : _toggleVisibility,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 11,
                      ),
                      decoration: BoxDecoration(
                        color: widget.headerBadgeText != null
                            ? AppColors.primary
                            : (isPrivate
                                  ? AppColors.background
                                  : AppColors.primary),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            widget.headerBadgeText != null
                                ? Icons.map_rounded
                                : (isPrivate
                                      ? Icons.lock_rounded
                                      : Icons.public_rounded),
                            color: Colors.white,
                            size: 15,
                          ),
                          const SizedBox(width: 7),
                          Flexible(
                            child: Text(
                              widget.headerBadgeText ??
                                  (isPrivate
                                      ? 'Private · Only you can see your coverage map'
                                      : 'Community · Visible on community coverage map'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTypography.bodySmall.copyWith(
                                color: Colors.white,
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),

          // Floating 3D Auto-Align toggle button
          Positioned(
            top: MediaQuery.of(context).padding.top + 68,
            right: 20,
            child: Tooltip(
              message: _autoAlignEnabled
                  ? 'Auto-Align 3D: On'
                  : 'Auto-Align 3D: Off',
              child: GestureDetector(
                onTap: _toggleAutoAlign,
                child: Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: _autoAlignEnabled
                        ? AppColors.primary
                        : AppColors.background,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    _autoAlignEnabled
                        ? Icons.gps_fixed_rounded
                        : Icons.gps_not_fixed_rounded,
                    color: Colors.white,
                    size: 21,
                  ),
                ),
              ),
            ),
          ),

          // Bottom Summary + Pinned Notes Strip
          Positioned(
            left: 16,
            right: 16,
            bottom: 16,
            child: SafeArea(
              top: false,
              child: Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: AppColors.background,
                  borderRadius: BorderRadius.circular(22),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.summaryTitle ??
                          "You've prayed over ${displayKm.toStringAsFixed(2)} km$areaSuffix",
                      style: AppTypography.base.copyWith(
                        color: AppColors.textPrimary,
                        fontSize: 16.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      widget.summarySubtitle ??
                          (isPrivate
                              ? 'Hidden from community walkers. Tap pill above to share.'
                              : 'Included in your community prayer coverage map.'),
                      style: AppTypography.bodySmall.copyWith(
                        color: AppColors.textSecondary,
                        fontSize: 12.5,
                      ),
                    ),
                    if (widget.notes.isNotEmpty) ...[
                      const SizedBox(height: 14),
                      SizedBox(
                        height: 68,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: widget.notes.length,
                          separatorBuilder: (_, _) => const SizedBox(width: 10),
                          itemBuilder: (context, index) {
                            final note = widget.notes[index];
                            return GestureDetector(
                              onTap: () => _focusNote(note),
                              child: Container(
                                width: 200,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 10,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF141418),
                                  borderRadius: BorderRadius.circular(16),
                                ),
                                child: Row(
                                  children: [
                                    const Icon(
                                      Icons.location_on_rounded,
                                      color: AppColors.starGold,
                                      size: 18,
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        note.text,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: AppTypography.bodySmall.copyWith(
                                          color: AppColors.textPrimary,
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Clean light-grey map grid fallback used ONLY in headless `FLUTTER_TEST`
/// environments where platform `GoogleMap` views are unsupported.
class _CoverageMapFallbackPainter extends CustomPainter {
  final int noteCount;

  const _CoverageMapFallbackPainter({this.noteCount = 0});

  @override
  void paint(Canvas canvas, Size size) {
    final bg = Paint()..color = const Color(0xFFE7EAEF);
    canvas.drawRect(Offset.zero & size, bg);

    final streetPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.9)
      ..strokeWidth = 6.0
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    final minorStreetPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.55)
      ..strokeWidth = 3.0
      ..style = PaintingStyle.stroke;

    for (double y = 0.2; y < 1.0; y += 0.25) {
      canvas.drawLine(
        Offset(0, size.height * y),
        Offset(size.width, size.height * (y + 0.06)),
        minorStreetPaint,
      );
    }
    for (double x = 0.18; x < 1.0; x += 0.24) {
      canvas.drawLine(
        Offset(size.width * x, 0),
        Offset(size.width * (x - 0.05), size.height),
        minorStreetPaint,
      );
    }

    canvas.drawLine(
      Offset(0, size.height * 0.55),
      Offset(size.width, size.height * 0.42),
      streetPaint,
    );
    canvas.drawLine(
      Offset(size.width * 0.36, 0),
      Offset(size.width * 0.48, size.height),
      streetPaint,
    );

    final routePath = Path()
      ..moveTo(size.width * 0.28, size.height * 0.62)
      ..lineTo(size.width * 0.56, size.height * 0.26)
      ..lineTo(size.width * 0.78, size.height * 0.34)
      ..lineTo(size.width * 0.68, size.height * 0.74)
      ..close();

    final routePaint = Paint()
      ..color = AppColors.primary
      ..strokeWidth = 5.0
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
    canvas.drawPath(routePath, routePaint);

    if (noteCount > 0) {
      final dotFill = Paint()..color = AppColors.starGold;
      final dotStroke = Paint()
        ..color = Colors.white
        ..strokeWidth = 2.0
        ..style = PaintingStyle.stroke;
      final spots = [
        Offset(size.width * 0.56, size.height * 0.26),
        Offset(size.width * 0.73, size.height * 0.52),
        Offset(size.width * 0.42, size.height * 0.68),
      ];
      final visible = noteCount.clamp(1, spots.length);
      for (int i = 0; i < visible; i++) {
        canvas.drawCircle(spots[i], 5.5, dotFill);
        canvas.drawCircle(spots[i], 5.5, dotStroke);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _CoverageMapFallbackPainter oldDelegate) =>
      oldDelegate.noteCount != noteCount;
}
