package com.example.revivalstep_tracker

import android.app.*
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import androidx.core.app.NotificationCompat

class PrayerWalkForegroundService : Service(), SensorEventListener {

    companion object {
        const val ACTION_START = "ACTION_START"
        const val ACTION_PAUSE = "ACTION_PAUSE"
        const val ACTION_RESUME = "ACTION_RESUME"
        const val ACTION_STOP = "ACTION_STOP"
        const val EXTRA_WALK_ID = "EXTRA_WALK_ID"

        const val CHANNEL_ID = "prayer_walk_tracking_channel"
        const val NOTIFICATION_ID = 1001

        private const val PREFS_NAME = "prayer_walk_sensor_prefs"
        private const val KEY_WALK_ID = "walk_id"
        private const val KEY_IS_TRACKING = "is_tracking"
        private const val KEY_IS_PAUSED = "is_paused"
        private const val KEY_COMPLETED_INTERVAL_STEPS = "completed_interval_steps"
        private const val KEY_INTERVAL_START_RAW = "interval_start_raw"
        private const val KEY_LAST_RAW_SENSOR = "last_raw_sensor"
        private const val KEY_SESSION_STEPS = "session_steps"
        private const val KEY_START_TIME = "start_time"

        var stepListener: ((Map<String, Any>) -> Unit)? = null
        var isServiceRunning = false
            private set
    }

    private lateinit var sensorManager: SensorManager
    private var stepCounterSensor: Sensor? = null
    private var wakeLock: PowerManager.WakeLock? = null
    private lateinit var prefs: SharedPreferences

    private var walkId: String = ""
    private var isTracking = false
    private var isPaused = false

    private var completedIntervalSteps: Long = 0L
    private var intervalStartRawSteps: Long = -1L
    private var lastRawSensorSteps: Long = -1L
    private var currentSessionSteps: Long = 0L

    override fun onCreate() {
        super.onCreate()
        sensorManager = getSystemService(Context.SENSOR_SERVICE) as SensorManager
        stepCounterSensor = sensorManager.getDefaultSensor(Sensor.TYPE_STEP_COUNTER)
        prefs = getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)

        val powerManager = getSystemService(Context.POWER_SERVICE) as PowerManager
        wakeLock = powerManager.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "revivalstep:pedometer_lock")

        createNotificationChannel()
        restoreState()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val action = intent?.action ?: return START_STICKY

        when (action) {
            ACTION_START -> {
                val newWalkId = intent.getStringExtra(EXTRA_WALK_ID) ?: System.currentTimeMillis().toString()
                startSession(newWalkId)
            }
            ACTION_PAUSE -> {
                pauseSession()
            }
            ACTION_RESUME -> {
                resumeSession()
            }
            ACTION_STOP -> {
                stopSession()
            }
        }

        return START_STICKY
    }

    private fun startSession(newWalkId: String) {
        walkId = newWalkId
        isTracking = true
        isPaused = false
        completedIntervalSteps = 0L
        intervalStartRawSteps = -1L
        lastRawSensorSteps = -1L
        currentSessionSteps = 0L

        wakeLock?.acquire(24 * 60 * 60 * 1000L /* 24 hours max */)

        val notification = buildNotification("Active Prayer Walk", "Tracking steps and GPS route...")
        startForeground(NOTIFICATION_ID, notification)
        isServiceRunning = true

        registerSensor()
        saveState()
        emitStepUpdate("active")
    }

    private fun pauseSession() {
        if (!isTracking || isPaused) return

        isPaused = true
        // Freeze steps from current active interval into completed intervals
        if (intervalStartRawSteps >= 0 && lastRawSensorSteps >= intervalStartRawSteps) {
            val delta = lastRawSensorSteps - intervalStartRawSteps
            completedIntervalSteps += delta
        }
        intervalStartRawSteps = -1L

        saveState()
        updateNotification("Prayer Walk Paused", "Steps: $currentSessionSteps (Tracking paused)")
        emitStepUpdate("paused")
    }

    private fun resumeSession() {
        if (!isTracking || !isPaused) return

        isPaused = false
        // Start a fresh interval with current baseline
        if (lastRawSensorSteps >= 0) {
            intervalStartRawSteps = lastRawSensorSteps
        } else {
            intervalStartRawSteps = -1L
        }

        saveState()
        updateNotification("Active Prayer Walk", "Steps: $currentSessionSteps · Tracking resumed")
        emitStepUpdate("active")
    }

    private fun stopSession() {
        isTracking = false
        isPaused = false
        unregisterSensor()

        if (wakeLock?.isHeld == true) {
            wakeLock?.release()
        }

        emitStepUpdate("stopped")
        clearState()
        isServiceRunning = false

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            stopForeground(STOP_FOREGROUND_REMOVE)
        } else {
            @Suppress("DEPRECATION")
            stopForeground(true)
        }
        stopSelf()
    }

    private fun registerSensor() {
        stepCounterSensor?.let { sensor ->
            sensorManager.registerListener(this, sensor, SensorManager.SENSOR_DELAY_UI)
        }
    }

    private fun unregisterSensor() {
        sensorManager.unregisterListener(this)
    }

    override fun onSensorChanged(event: SensorEvent?) {
        if (event == null || event.sensor.type != Sensor.TYPE_STEP_COUNTER) return
        val rawSteps = event.values[0].toLong()

        // Handle reboot / counter reset where rawSteps drops below last seen
        if (lastRawSensorSteps > 0 && rawSteps < lastRawSensorSteps) {
            // Counter reset detected. Reset interval baseline to current raw steps
            intervalStartRawSteps = rawSteps
        }

        lastRawSensorSteps = rawSteps

        if (!isTracking || isPaused) {
            // Do not accumulate steps during pause or when not tracking
            return
        }

        // Initialize baseline for current active interval if not yet set
        if (intervalStartRawSteps < 0) {
            intervalStartRawSteps = rawSteps
        }

        val currentIntervalSteps = Math.max(0L, rawSteps - intervalStartRawSteps)
        currentSessionSteps = completedIntervalSteps + currentIntervalSteps

        saveState()
        updateNotification("Active Prayer Walk", "Steps: $currentSessionSteps · Walking with God")
        emitStepUpdate("active")
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {}

    private fun emitStepUpdate(status: String) {
        val payload = mapOf(
            "walkId" to walkId,
            "steps" to currentSessionSteps,
            "rawSteps" to lastRawSensorSteps,
            "status" to status,
            "timestamp" to System.currentTimeMillis()
        )
        stepListener?.invoke(payload)
    }

    private fun buildNotification(title: String, content: String): Notification {
        val openIntent = packageManager.getLaunchIntentForPackage(packageName)?.apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val pendingOpenIntent = PendingIntent.getActivity(
            this,
            0,
            openIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0)
        )

        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setContentTitle(title)
            .setContentText(content)
            .setSmallIcon(android.R.drawable.ic_dialog_info)
            .setContentIntent(pendingOpenIntent)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setCategory(NotificationCompat.CATEGORY_WORKOUT)
            .build()
    }

    private fun updateNotification(title: String, content: String) {
        val notificationManager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        notificationManager.notify(NOTIFICATION_ID, buildNotification(title, content))
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val name = "Prayer Walk Tracking"
            val descriptionText = "Persistent notification for ongoing prayer walk step and route tracking"
            val importance = NotificationManager.IMPORTANCE_LOW
            val channel = NotificationChannel(CHANNEL_ID, name, importance).apply {
                description = descriptionText
                setShowBadge(false)
            }
            val notificationManager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            notificationManager.createNotificationChannel(channel)
        }
    }

    private fun saveState() {
        prefs.edit()
            .putString(KEY_WALK_ID, walkId)
            .putBoolean(KEY_IS_TRACKING, isTracking)
            .putBoolean(KEY_IS_PAUSED, isPaused)
            .putLong(KEY_COMPLETED_INTERVAL_STEPS, completedIntervalSteps)
            .putLong(KEY_INTERVAL_START_RAW, intervalStartRawSteps)
            .putLong(KEY_LAST_RAW_SENSOR, lastRawSensorSteps)
            .putLong(KEY_SESSION_STEPS, currentSessionSteps)
            .apply()
    }

    private fun restoreState() {
        walkId = prefs.getString(KEY_WALK_ID, "") ?: ""
        isTracking = prefs.getBoolean(KEY_IS_TRACKING, false)
        isPaused = prefs.getBoolean(KEY_IS_PAUSED, false)
        completedIntervalSteps = prefs.getLong(KEY_COMPLETED_INTERVAL_STEPS, 0L)
        intervalStartRawSteps = prefs.getLong(KEY_INTERVAL_START_RAW, -1L)
        lastRawSensorSteps = prefs.getLong(KEY_LAST_RAW_SENSOR, -1L)
        currentSessionSteps = prefs.getLong(KEY_SESSION_STEPS, 0L)

        if (isTracking) {
            registerSensor()
        }
    }

    private fun clearState() {
        prefs.edit().clear().apply()
    }

    override fun onDestroy() {
        unregisterSensor()
        if (wakeLock?.isHeld == true) {
            wakeLock?.release()
        }
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null
}
