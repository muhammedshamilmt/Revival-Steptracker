import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:mapbox_maps_flutter/mapbox_maps_flutter.dart';
import 'screens/onboarding_screen.dart';
import 'steps/steps.dart';
import 'theme/theme.dart';

export 'steps/steps.dart';

/// Long-lived app-wide step controller maintaining daily hardware pedometer count
final StepController appStepController = StepController();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Initialize long-lived native pedometer tracking
  try {
    appStepController.init();
  } catch (_) {}

  // Load environment variables (.env) safely
  try {
    await dotenv.load(fileName: ".env");
  } catch (_) {
    // Graceful fallback if .env is missing or in tests
  }

  // Configure Mapbox Token from --dart-define=MAPBOX_TOKEN or .env
  const defineToken = String.fromEnvironment('MAPBOX_TOKEN');
  final envToken = dotenv.env['MAPBOX_ACCESS_TOKEN'] ?? dotenv.env['MAPBOX_TOKEN'] ?? '';
  final token = defineToken.isNotEmpty ? defineToken : envToken;

  final isTesting = !const bool.fromEnvironment('dart.vm.product') &&
      Platform.environment.containsKey('FLUTTER_TEST');

  if (token.isNotEmpty && !isTesting) {
    MapboxOptions.setAccessToken(token);
  }

  // Set system UI overlay style to dark with transparent bars
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      statusBarBrightness: Brightness.dark,
      systemNavigationBarColor: AppColors.background,
      systemNavigationBarIconBrightness: Brightness.light,
    ),
  );

  runApp(const RevivalStepApp());
}

class RevivalStepApp extends StatelessWidget {
  final Widget? home;
  final StepController? stepController;

  const RevivalStepApp({super.key, this.home, this.stepController});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'RevivalStep Tracker',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.darkTheme,
      home: home ?? const OnboardingScreen(),
      routes: {
        '/steps': (context) => StepScreen(
              controller: stepController ?? appStepController,
            ),
      },
    );
  }
}
