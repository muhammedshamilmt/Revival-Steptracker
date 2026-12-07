import 'package:flutter/material.dart';
import '../screens/running_start_screen.dart';
import 'run_controller.dart';
import 'run_map_controller.dart';

/// Full-screen Google Maps 3D Dusk Run Tracker Screen:
/// - Custom Dark Purple-Dusk Google Map style with native 3D buildings
/// - Custom 3D orange-red directional navigation arrow & warm halo
/// - Tilted 60° heading-up follow camera with glowing split route & road connector
/// - RevivalStep UI: frosted close button, destination route picker, 3-metric row
///   (Range, Steps, Time), radiant glowing Start/Pause button, and completion summary.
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
