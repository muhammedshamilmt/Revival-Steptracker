package com.example.revivalstep_tracker

import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.hardware.Sensor
import android.hardware.SensorManager
import android.os.Build
import androidx.annotation.NonNull
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {

    private val METHOD_CHANNEL = "com.example.revivalstep_tracker/pedometer"
    private val EVENT_CHANNEL = "com.example.revivalstep_tracker/pedometer_stream"

    private var eventSink: EventChannel.EventSink? = null

    override fun configureFlutterEngine(@NonNull flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        // Step Event Stream Channel
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, EVENT_CHANNEL)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    eventSink = events
                    PrayerWalkForegroundService.stepListener = { data ->
                        runOnUiThread {
                            eventSink?.success(data)
                        }
                    }
                }

                override fun onCancel(arguments: Any?) {
                    eventSink = null
                    PrayerWalkForegroundService.stepListener = null
                }
            })

        // Step Method Channel
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, METHOD_CHANNEL)
            .setMethodCallHandler { call, result ->
                val sensorManager = getSystemService(Context.SENSOR_SERVICE) as SensorManager
                val stepSensor = sensorManager.getDefaultSensor(Sensor.TYPE_STEP_COUNTER)

                when (call.method) {
                    "isStepCountingAvailable" -> {
                        val hasHardwareFeature = packageManager.hasSystemFeature(PackageManager.FEATURE_SENSOR_STEP_COUNTER)
                        val sensorAvailable = (stepSensor != null)
                        result.success(hasHardwareFeature && sensorAvailable)
                    }

                    "startTracking" -> {
                        val walkId = call.argument<String>("walkId") ?: System.currentTimeMillis().toString()
                        val serviceIntent = Intent(this, PrayerWalkForegroundService::class.java).apply {
                            action = PrayerWalkForegroundService.ACTION_START
                            putExtra(PrayerWalkForegroundService.EXTRA_WALK_ID, walkId)
                        }
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            startForegroundService(serviceIntent)
                        } else {
                            startService(serviceIntent)
                        }
                        result.success(true)
                    }

                    "pauseTracking" -> {
                        val serviceIntent = Intent(this, PrayerWalkForegroundService::class.java).apply {
                            action = PrayerWalkForegroundService.ACTION_PAUSE
                        }
                        startService(serviceIntent)
                        result.success(true)
                    }

                    "resumeTracking" -> {
                        val serviceIntent = Intent(this, PrayerWalkForegroundService::class.java).apply {
                            action = PrayerWalkForegroundService.ACTION_RESUME
                        }
                        startService(serviceIntent)
                        result.success(true)
                    }

                    "stopTracking" -> {
                        val serviceIntent = Intent(this, PrayerWalkForegroundService::class.java).apply {
                            action = PrayerWalkForegroundService.ACTION_STOP
                        }
                        startService(serviceIntent)
                        result.success(true)
                    }

                    "getTrackingStatus" -> {
                        val prefs = getSharedPreferences("prayer_walk_sensor_prefs", Context.MODE_PRIVATE)
                        val statusMap = mapOf(
                            "isServiceRunning" to PrayerWalkForegroundService.isServiceRunning,
                            "walkId" to prefs.getString("walk_id", ""),
                            "isTracking" to prefs.getBoolean("is_tracking", false),
                            "isPaused" to prefs.getBoolean("is_paused", false),
                            "steps" to prefs.getLong("session_steps", 0L),
                            "rawSteps" to prefs.getLong("last_raw_sensor", -1L)
                        )
                        result.success(statusMap)
                    }

                    else -> {
                        result.notImplemented()
                    }
                }
            }
    }
}
