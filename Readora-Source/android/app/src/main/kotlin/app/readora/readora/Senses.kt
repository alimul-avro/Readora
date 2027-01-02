package app.readora.readora

import android.app.Activity
import android.app.NotificationManager
import android.content.Intent
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.media.AudioAttributes
import android.media.MediaPlayer
import android.os.SystemClock
import android.provider.Settings
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import kotlin.math.abs
import kotlin.math.sqrt

/** Light around the phone, shaking, sounds while reading, and quiet notifications. */
internal class Senses(private val activity: Activity, engine: FlutterEngine) : SensorEventListener {
    private val channel = MethodChannel(engine.dartExecutor.binaryMessenger, "app.readora/senses")
    private val sensors = activity.getSystemService(SensorManager::class.java)
    private val notifications = activity.getSystemService(NotificationManager::class.java)
    private var light = false
    private var shake = false
    private var visible = true
    private var lastLux = -1f
    private var lastShake = 0L
    private var shakes = 0
    private var loop: MediaPlayer? = null
    private var quiet = false
    private var filterBefore: Int? = null

    init {
        channel.setMethodCallHandler { call, result ->
            val arguments = call.arguments as? Map<*, *>
            when (call.method) {
                "feel" -> {
                    light = arguments?.get("light") == true
                    shake = arguments?.get("shake") == true
                    lastLux = -1f
                    listen()
                    result.success(null)
                }
                "play" -> {
                    play(arguments?.get("path") as? String ?: "", arguments?.get("loop") == true)
                    result.success(null)
                }
                "stop" -> {
                    stopLoop()
                    result.success(null)
                }
                "quiet" -> {
                    quiet = arguments?.get("on") == true
                    result.success(applyQuiet(ask = arguments?.get("ask") == true))
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun listen() {
        val manager = sensors ?: return
        manager.unregisterListener(this)
        if (!visible) return
        if (light) {
            manager.getDefaultSensor(Sensor.TYPE_LIGHT)?.let {
                manager.registerListener(this, it, SensorManager.SENSOR_DELAY_NORMAL)
            }
        }
        if (shake) {
            manager.getDefaultSensor(Sensor.TYPE_ACCELEROMETER)?.let {
                manager.registerListener(this, it, SensorManager.SENSOR_DELAY_UI)
            }
        }
    }

    override fun onSensorChanged(event: SensorEvent) {
        if (event.sensor.type == Sensor.TYPE_LIGHT) {
            val lux = event.values[0]
            if (lastLux >= 0 && abs(lux - lastLux) < lastLux * .2f + 1) return
            lastLux = lux
            channel.invokeMethod("light", lux.toDouble())
            return
        }
        val (x, y, z) = event.values
        val force = sqrt(x * x + y * y + z * z) / SensorManager.GRAVITY_EARTH
        if (force < 2.4f) return
        val now = SystemClock.elapsedRealtime()
        // One bump isn't a shake. Three within a second are.
        if (now - lastShake < 120) return
        shakes = if (now - lastShake < 600) shakes + 1 else 1
        lastShake = now
        if (shakes < 3) return
        shakes = 0
        lastShake = now + 1200
        channel.invokeMethod("shake", null)
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) = Unit

    private fun play(path: String, again: Boolean) {
        if (again) stopLoop()
        try {
            val player = MediaPlayer()
            player.setAudioAttributes(
                AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_MEDIA)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                    .build(),
            )
            player.setDataSource(path)
            player.isLooping = again
            player.setOnPreparedListener { it.start() }
            player.setOnErrorListener { failed, _, _ ->
                failed.release()
                if (loop === failed) loop = null
                true
            }
            if (again) loop = player else player.setOnCompletionListener { it.release() }
            player.prepareAsync()
        } catch (_: Exception) {
            // Reading goes on without the sound.
        }
    }

    private fun stopLoop() {
        loop?.release()
        loop = null
    }

    /** False when the person has to allow it first. */
    private fun applyQuiet(ask: Boolean): Boolean {
        val manager = notifications ?: return true
        val wanted = quiet && visible
        if (!wanted && filterBefore == null) return true
        if (!manager.isNotificationPolicyAccessGranted) {
            if (ask && quiet) {
                try {
                    activity.startActivity(Intent(Settings.ACTION_NOTIFICATION_POLICY_ACCESS_SETTINGS))
                } catch (_: Exception) {
                    // This phone has no such settings.
                }
            }
            return false
        }
        if (wanted) {
            if (filterBefore == null) filterBefore = manager.currentInterruptionFilter
            manager.setInterruptionFilter(NotificationManager.INTERRUPTION_FILTER_PRIORITY)
        } else {
            manager.setInterruptionFilter(filterBefore ?: NotificationManager.INTERRUPTION_FILTER_ALL)
            filterBefore = null
        }
        return true
    }

    /** Away from Readora the sensors rest and notifications are as before. */
    fun setVisible(next: Boolean) {
        visible = next
        listen()
        applyQuiet(ask = false)
    }

    fun close() {
        setVisible(false)
        stopLoop()
        channel.setMethodCallHandler(null)
    }
}
