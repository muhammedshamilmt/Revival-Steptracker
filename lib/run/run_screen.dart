import 'package:flutter/material.dart';
import '../screens/running_start_screen.dart';
import 'run_controller.dart';
import 'run_map_controller.dart';

/// Full-screen 3D Dusk Run Tracker Screen matching RevivalStep design:
/// - Starts on a 3D globe, then flies down to the user's street over ~7s
/// - Purple "dusk" look with 3D extruded buildings and shadows
/// - Blue location puck with heading direction chevron
/// - Camera tilted at 62° smoothly following runner with 2D/3D tilt toggle
/// - Glowing dual-layer route line behind runner
/// - RevivalStep UI: frosted close button, 3-metric row (Range, Steps, Time),
///   radiant glowing circular Start/Pause button, and completion summary sheet.
class RunScreen extends StatelessWidget {
  final RunController? controller;
  final RunMapController? mapController;

  const RunScreen({
    super.key,
    this.controller,
    this.mapController,
  });

  static Route<void> route({
    RunController? controller,
    RunMapController? mapController,
  }) {
    return RunningStartScreen.route(
      controller: controller,
      mapController: mapController,
    );
  }

  @override
  Widget build(BuildContext context) {
    return RunningStartScreen(
      controller: controller,
      mapController: mapController,
    );
  }
}
