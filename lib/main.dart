import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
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

  // Load environment variables (.env) safely (includes GOOGLE_MAPS_API_KEY)
  try {
    await dotenv.load(fileName: ".env");
  } catch (_) {
    // Graceful fallback if .env is missing or in tests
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
