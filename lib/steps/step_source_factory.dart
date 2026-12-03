import 'dart:io';
import 'package:flutter/foundation.dart';
import 'step_source.dart';
import 'android_step_source.dart';
import 'ios_step_source.dart';

/// Factory providing the platform-specific [StepSource] instance.
class StepSourceFactory {
  static StepSource create() {
    if (!kIsWeb && Platform.isIOS) {
      return IosStepSource();
    }
    // Default to Android source on Android and fallback
    return AndroidStepSource();
  }
}
