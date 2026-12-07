import java.io.File

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Parse .env from the Flutter project root so Google Maps API keys stay out of AndroidManifest.xml
fun loadDotEnv(rootDir: File): Map<String, String> {
    val envFile = File(rootDir, "../.env")
    if (!envFile.exists()) return emptyMap()
    val values = mutableMapOf<String, String>()
    envFile.readLines().forEach { rawLine ->
        val line = rawLine.trim()
        if (line.isEmpty() || line.startsWith("#")) return@forEach
        val idx = line.indexOf('=')
        if (idx > 0) {
            val key = line.substring(0, idx).trim()
            val value = line.substring(idx + 1).trim().removeSurrounding("\"").removeSurrounding("'")
            values[key] = value
        }
    }
    return values
}

val dotEnv = loadDotEnv(rootProject.projectDir)
val googleMapsApiKey: String = listOf(
    dotEnv["GOOGLE_MAPS_ANDROID_API_KEY"],
    dotEnv["GOOGLE_MAPS_API_KEY"],
    System.getenv("GOOGLE_MAPS_ANDROID_API_KEY"),
    System.getenv("GOOGLE_MAPS_API_KEY"),
).firstOrNull { !it.isNullOrBlank() } ?: ""

android {
    namespace = "com.example.revivalstep_tracker"
    compileSdk = 36
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.example.revivalstep_tracker"
        // Google Maps Android SDK requires minSdk >= 21
        minSdk = maxOf(flutter.minSdkVersion, 21)
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        manifestPlaceholders["GOOGLE_MAPS_API_KEY"] = googleMapsApiKey
    }

    buildTypes {
        release {
            // TODO: Add your own signing config for the release build.
            // Signing with the debug keys for now, so `flutter run --release` works.
            signingConfig = signingConfigs.getByName("debug")
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}
