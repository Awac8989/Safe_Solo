package com.example.safesolo

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.location.Location
import android.location.LocationManager
import android.os.BatteryManager
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.core.app.ServiceCompat
import androidx.core.content.ContextCompat
import androidx.wear.tiles.TileService
import org.json.JSONArray
import org.json.JSONObject
import java.util.ArrayDeque
import kotlin.math.abs
import kotlin.math.acos
import kotlin.math.sqrt

/**
 * Independent 24/7 Multi-Sensor Foreground Service for Samsung Galaxy Watch 5 (SM-R900).
 * Keeps real Accel + Gyro + Barometer + RotationVector + BioActive PPG + Off-Body + StepDetector
 * running even when the Watch screen sleeps, executing 4-Phase Fall Fusion (Hard Fall + Soft
 * Stroke Collapse), Smart Walk Auto-Cancel, and Resting HR Anomaly detection.
 */
class WatchSensorForegroundService : Service(), SensorEventListener {
    companion object {
        private const val TAG = "WatchSensorFGS"
        private const val CHANNEL_ID = "safesolo_watch_shield_channel"
        private const val NOTIF_ID = 5509
        // Nhóm 60 P0-A8: Lấy mẫu ~33 Hz (25-50 Hz) kết hợp hardware FIFO batch 2.5s để
        // CPU ngủ tiết kiệm pin nhưng không bỏ sót đỉnh va đập té ngã 30-80ms!
        private const val IDLE_MOTION_SAMPLING_US = 30_000
        private const val IDLE_BATCH_LATENCY_US = 2_500_000
        const val ACTION_START = "com.example.safesolo.WATCH_SENSOR_START"
        const val ACTION_STOP = "com.example.safesolo.WATCH_SENSOR_STOP"
        @Volatile
        var isRunning: Boolean = false
        @Volatile
        var activeInstance: WatchSensorForegroundService? = null

        fun setCprMode(enabled: Boolean) {
            activeInstance?.setCprHighRateMode(enabled)
        }
    }

    private var sensorManager: SensorManager? = null
    private var accelSensor: Sensor? = null
    private var gyroSensor: Sensor? = null
    private var pressureSensor: Sensor? = null
    private var rotationSensor: Sensor? = null
    private var hrSensor: Sensor? = null
    private var heartBeatSensor: Sensor? = null
    private var spo2Sensor: Sensor? = null
    private var offbodySensor: Sensor? = null
    private var stepCounterSensor: Sensor? = null
    private var stepDetectorSensor: Sensor? = null
    private var skinTempSensor: Sensor? = null

    @Volatile
    private var cprHighRateMode: Boolean = false
    @Volatile
    private var highRateMotionActive: Boolean = false
    private var biometricSensorsRegistered: Boolean = false
    private var wakeLock: PowerManager.WakeLock? = null
    private var lastTwistSign: Int = 0
    private var lastTwistEdgeMs: Long = 0L
    private var twistTransitions: Int = 0
    private var lastDoubleTwistEmitMs: Long = 0L
    private var cloudPollRunnable: Runnable? = null

    private val handler = Handler(Looper.getMainLooper())
    private val gWaveformBuffer = ArrayDeque<Double>()
    private val baroAltBuffer = ArrayDeque<Pair<Long, Double>>()
    private val orientWindow = ArrayDeque<Triple<Long, Double, Double>>()
    private val rotMatrix = FloatArray(9)
    private val orientAngles = FloatArray(3)

    private var lastAccelEmitMs = 0L
    private var lastGyroEmitMs = 0L
    private var lastBaroEmitMs = 0L
    private var lastOrientEmitMs = 0L
    private var lastSyncMs = 0L
    private var lastTileUpdateMs = 0L

    private var lastHr = 0
    private var baselineHrBeforeImpact = 0
    private var lastHeartBeatMs = 0L
    private var lastSteps = 0
    private var pendingFallConfirmRunnable: Runnable? = null
    private var isOffWrist = false
    private var latestSvmG = 1.0
    private var latestGyroDegPerSec = 0.0
    private var peakGyroWindowDegPerSec = 0.0
    private var peakGyroAtMs = 0L
    private var latestPressureHpa = 0.0
    private var latestBaroAltM = 0.0
    private var latestBaroDeltaM = 0.0
    private var latestPitchDeg = 0.0
    private var latestRollDeg = 0.0
    private var preImpactPitchDeg = 0.0
    private var preImpactRollDeg = 0.0
    private var freeFallSeenAtMs = 0L
    private var latestSkinTempC = 0.0

    // Native 4-Phase Multi-Sensor Fall Fusion state
    private var fusionPhase = "IDLE_MONITORING"
    private var pendingFallType = "HARD_FALL"
    private var impactAtMs = 0L
    private var peakSvmG = 1.0
    private var peakGyroDeg = 0.0
    private var impactBaroDropM = 0.0
    private var orientationDeltaDeg = 0.0
    private var stillMotionSamples = 0
    private var activeMotionSamples = 0
    private var recoveryStepsInCountdown = 0
    private var lastCountdownTriggerMs = 0L

    // Resting HR Anomaly Guard state
    private var abnormalHrStartMs = 0L
    private var lastAbnormalHrAlertMs = 0L

    private fun resolveForegroundServiceTypes(): Int {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return 0
        var types = ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC
        val hasFineLoc = ContextCompat.checkSelfPermission(
            this, Manifest.permission.ACCESS_FINE_LOCATION
        ) == PackageManager.PERMISSION_GRANTED
        val hasCoarseLoc = ContextCompat.checkSelfPermission(
            this, Manifest.permission.ACCESS_COARSE_LOCATION
        ) == PackageManager.PERMISSION_GRANTED
        if (hasFineLoc || hasCoarseLoc) {
            types = types or ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            val hasBodySensors = ContextCompat.checkSelfPermission(
                this, Manifest.permission.BODY_SENSORS
            ) == PackageManager.PERMISSION_GRANTED
            val hasActivityRec = ContextCompat.checkSelfPermission(
                this, Manifest.permission.ACTIVITY_RECOGNITION
            ) == PackageManager.PERMISSION_GRANTED
            if (hasBodySensors || hasActivityRec) {
                types = types or ServiceInfo.FOREGROUND_SERVICE_TYPE_HEALTH
            }
        }
        return types
    }

    override fun onCreate() {
        super.onCreate()
        isRunning = true
        activeInstance = this
        createNotificationChannel()
        val notif = buildNotification("Bảo vệ Watch 5 · Cảm biến 4 pha hoạt động")
        try {
            ServiceCompat.startForeground(this, NOTIF_ID, notif, resolveForegroundServiceTypes())
        } catch (e: SecurityException) {
            val fallbackType = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC
            } else {
                0
            }
            Log.w(TAG, "Falling back to DATA_SYNC FGS type due to permission state: ${e.message}")
            ServiceCompat.startForeground(this, NOTIF_ID, notif, fallbackType)
        }
        registerWatchSensors()
        startCloudMaintenanceLoop()
    }

    private fun acquireShortWakeLock(durationMs: Long) {
        try {
            val pm = getSystemService(Context.POWER_SERVICE) as? PowerManager ?: return
            if (wakeLock == null) {
                wakeLock = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "SafeSolo:WatchShieldWakeLock")
                wakeLock?.setReferenceCounted(false)
            }
            wakeLock?.acquire(durationMs.coerceIn(5_000L, 180_000L))
        } catch (_: Exception) {}
    }

    private fun startCloudMaintenanceLoop() {
        cloudPollRunnable?.let { handler.removeCallbacks(it) }
        val r = object : Runnable {
            override fun run() {
                if (!isRunning) return
                try {
                    syncPeriodicBackgroundVitals()
                    WatchDirectCloudRelay.flushPending(applicationContext)
                    WatchDirectCloudRelay.pollPendingCommands(applicationContext)
                } catch (_: Exception) {}
                handler.postDelayed(this, 30_000L)
            }
        }
        cloudPollRunnable = r
        handler.postDelayed(r, 10_000L)
    }

    /**
     * Đẩy nhịp sinh tồn nền (30s/lần) sang cả Bluetooth DataLayer lẫn Cloud Azure khi đã ghép / có X-Watch-Token.
     * Hoạt động cả khi màn hình Watch tắt hoặc đang tháo sạc (không đánh thức thêm cảm biến PPG khi off-wrist).
     */
    private fun syncPeriodicBackgroundVitals() {
        val snap = WatchNativeBridgeBus.readSnapshot(applicationContext)
        val resolvedDev = snap.optString("deviceId", "").trim()
        if (resolvedDev.isEmpty()) return

        val bm = getSystemService(Context.BATTERY_SERVICE) as? BatteryManager
        val bat = bm?.getIntProperty(BatteryManager.BATTERY_PROPERTY_CAPACITY)?.takeIf { it in 1..100 }
            ?: snap.optInt("battery", 0).coerceAtLeast(0)
        if (bat > 0) {
            WatchNativeBridgeBus.saveVitalsSnapshot(context = applicationContext, battery = bat)
        }
        val hrVal = if (isOffWrist) 0 else (if (lastHr > 0) lastHr else snap.optInt("heartRate", 0))
        val spo2Val = if (isOffWrist) 0 else snap.optInt("spO2", 0)
        val stepsVal = maxOf(lastSteps, snap.optInt("steps", 0))
        val hrvVal = snap.optDouble("hrvRmssdMs", 0.0)
        val stressVal = snap.optInt("stressScore", 0)
        val skinTempVal = if (latestSkinTempC > 20.0) latestSkinTempC else snap.optDouble("skinTempC", 0.0)
        val hpaVal = if (latestPressureHpa > 0.0) latestPressureHpa else snap.optDouble("pressureHpa", 0.0)
        val irregularVal = snap.optBoolean("irregularRhythm", false)
        val pairedUid = snap.optString("pairedUserId", "").trim()

        WearDataLayerHelper.syncVitalsDataItem(
            context = applicationContext,
            deviceId = resolvedDev,
            heartRate = hrVal,
            spO2 = spo2Val,
            battery = bat,
            steps = stepsVal,
            isOffWrist = isOffWrist,
            svmG = latestSvmG,
            fusionPhase = fusionPhase,
            hrvRmssdMs = hrvVal,
            stressScore = stressVal,
            skinTempC = skinTempVal,
            pressureHpa = hpaVal,
            irregularRhythm = irregularVal
        )

        val hasToken = WatchNativeBridgeBus.getWatchAuthToken(applicationContext).isNotEmpty()
        val isPaired = snap.optBoolean("isPaired", false) || hasToken
        if (!isPaired) return

        val vitalsBody = JSONObject().apply {
            put("deviceId", resolvedDev)
            if (pairedUid.isNotEmpty()) put("userId", pairedUid)
            put("heartRate", hrVal)
            put("spO2", spo2Val)
            put("battery", bat)
            put("steps", stepsVal)
            put("isOffWrist", isOffWrist)
            put("svmG", (latestSvmG * 100).toInt() / 100.0)
            put("fusionPhase", fusionPhase)
            if (hrvVal > 0.0) put("hrvRmssdMs", hrvVal)
            if (stressVal > 0) put("stressScore", stressVal)
            if (skinTempVal > 20.0) put("skinTempC", (skinTempVal * 10).toInt() / 10.0)
            if (hpaVal > 0.0) put("pressureHpa", (hpaVal * 10).toInt() / 10.0)
            put("irregularRhythmSuspected", irregularVal)
        }

        val packet = JSONObject().apply {
            put("protocol", "SAFESOLO_WATCH_V1")
            put("messageId", "bg_vitals_${System.currentTimeMillis()}")
            put("timestamp", java.time.Instant.now().toString())
            put("sender", "watch")
            put("type", "telemetry")
            put("action", "VITALS_UPDATE")
            put("payload", vitalsBody)
        }

        // Gửi tức thời qua Bluetooth DataLayer (nếu có Phone cạnh bên)
        WearDataLayerHelper.sendPacket(applicationContext, WearDataLayerHelper.PATH_PACKET, packet.toString())
        // Đồng thời đẩy trực tiếp /watch/vitals lên Azure nếu đã có X-Watch-Token (để mọi máy cùng tài khoản nhận live)
        if (hasToken) {
            WatchDirectCloudRelay.sendVitalsDirectIfTokenReady(applicationContext, vitalsBody.toString())
        }
    }

    private fun applyAccelSamplingRate() {
        val sm = sensorManager ?: return
        val accel = accelSensor ?: return
        val highRate = cprHighRateMode || highRateMotionActive
        handler.post {
            try {
                sm.unregisterListener(this, accel)
                if (highRate) {
                    sm.registerListener(this, accel, SensorManager.SENSOR_DELAY_GAME, 0)
                } else {
                    sm.registerListener(this, accel, IDLE_MOTION_SAMPLING_US, IDLE_BATCH_LATENCY_US)
                }
                Log.i(TAG, "Watch accel sampling updated: highRate=$highRate (cpr=$cprHighRateMode, fusion=$highRateMotionActive)")
            } catch (e: Exception) {
                Log.w(TAG, "applyAccelSamplingRate error: ${e.message}")
            }
        }
    }

    private fun setHighRateMotionMode(enabled: Boolean) {
        if (highRateMotionActive == enabled) return
        highRateMotionActive = enabled
        applyAccelSamplingRate()
    }

    fun setCprHighRateMode(enabled: Boolean) {
        if (cprHighRateMode == enabled) return
        cprHighRateMode = enabled
        if (enabled) {
            acquireShortWakeLock(180_000L)
        }
        applyAccelSamplingRate()
    }

    private fun readBestWatchLocation(): Pair<Double, Double>? {
        val hasFine = ContextCompat.checkSelfPermission(this, Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED
        val hasCoarse = ContextCompat.checkSelfPermission(this, Manifest.permission.ACCESS_COARSE_LOCATION) == PackageManager.PERMISSION_GRANTED
        if (!hasFine && !hasCoarse) return null
        return try {
            val lm = getSystemService(Context.LOCATION_SERVICE) as? LocationManager ?: return null
            val candidates = listOfNotNull(
                runCatching { lm.getLastKnownLocation(LocationManager.GPS_PROVIDER) }.getOrNull(),
                runCatching { lm.getLastKnownLocation(LocationManager.NETWORK_PROVIDER) }.getOrNull(),
                runCatching { lm.getLastKnownLocation(LocationManager.PASSIVE_PROVIDER) }.getOrNull()
            )
            val best: Location = candidates.maxByOrNull { it.time } ?: return null
            if (best.latitude == 0.0 && best.longitude == 0.0) null else Pair(best.latitude, best.longitude)
        } catch (_: Exception) {
            null
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP) {
            stopSelf()
            return START_NOT_STICKY
        }
        return START_STICKY
    }

    override fun onBind(intent: Intent?): IBinder? = null

    private fun registerWatchSensors() {
        val sm = getSystemService(Context.SENSOR_SERVICE) as? SensorManager ?: return
        sensorManager = sm
        accelSensor = sm.getDefaultSensor(Sensor.TYPE_ACCELEROMETER)
        gyroSensor = sm.getDefaultSensor(Sensor.TYPE_GYROSCOPE)
        pressureSensor = sm.getDefaultSensor(Sensor.TYPE_PRESSURE)
        rotationSensor = sm.getDefaultSensor(Sensor.TYPE_ROTATION_VECTOR)
        hrSensor = sm.getDefaultSensor(Sensor.TYPE_HEART_RATE)
        heartBeatSensor = sm.getDefaultSensor(Sensor.TYPE_HEART_BEAT)
        stepCounterSensor = sm.getDefaultSensor(Sensor.TYPE_STEP_COUNTER)
        stepDetectorSensor = sm.getDefaultSensor(Sensor.TYPE_STEP_DETECTOR)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            offbodySensor = sm.getDefaultSensor(Sensor.TYPE_LOW_LATENCY_OFFBODY_DETECT)
        }
        // Auto-probe Samsung Watch 5 Skin Temperature & SpO2 vendor sensors (if exposed by ROM)
        for (s in sm.getSensorList(Sensor.TYPE_ALL)) {
            val n = s.name.lowercase()
            val st = s.stringType.lowercase()
            if (skinTempSensor == null && (n.contains("skin_temp") || n.contains("skin temp") || st.contains("skin_temp") ||
                s.type == Sensor.TYPE_AMBIENT_TEMPERATURE)
            ) {
                skinTempSensor = s
            }
            if (spo2Sensor == null && (s.type == 65545 || s.type == 38 || n.contains("spo2") || st.contains("spo2") || n.contains("oxygen"))) {
                spo2Sensor = s
            }
        }

        val highRate = cprHighRateMode || highRateMotionActive
        accelSensor?.let {
            if (highRate) {
                sm.registerListener(this, it, SensorManager.SENSOR_DELAY_GAME, 0)
            } else {
                sm.registerListener(this, it, IDLE_MOTION_SAMPLING_US, IDLE_BATCH_LATENCY_US)
            }
        }
        gyroSensor?.let { sm.registerListener(this, it, IDLE_MOTION_SAMPLING_US, IDLE_BATCH_LATENCY_US) }
        pressureSensor?.let { sm.registerListener(this, it, SensorManager.SENSOR_DELAY_NORMAL, IDLE_BATCH_LATENCY_US) }
        rotationSensor?.let { sm.registerListener(this, it, SensorManager.SENSOR_DELAY_NORMAL, IDLE_BATCH_LATENCY_US) }
        stepCounterSensor?.let { sm.registerListener(this, it, SensorManager.SENSOR_DELAY_NORMAL, IDLE_BATCH_LATENCY_US) }
        stepDetectorSensor?.let { sm.registerListener(this, it, SensorManager.SENSOR_DELAY_NORMAL, IDLE_BATCH_LATENCY_US) }
        offbodySensor?.let { sm.registerListener(this, it, SensorManager.SENSOR_DELAY_NORMAL) }
        if (!isOffWrist) {
            registerBiometricSensors(sm)
        }

        Log.i(
            TAG,
            "WatchSensorFGS registered (~33Hz motion batched 2.5s idle): accel=${accelSensor != null}, gyro=${gyroSensor != null}, " +
                "baro=${pressureSensor != null}, rot=${rotationSensor != null}, hr=${hrSensor != null}, " +
                "hb=${heartBeatSensor != null}, spo2=${spo2Sensor != null}, offbody=${offbodySensor != null}, skinTemp=${skinTempSensor != null}"
        )
    }

    private fun registerBiometricSensors(sm: SensorManager) {
        if (biometricSensorsRegistered) return
        hrSensor?.let { sm.registerListener(this, it, SensorManager.SENSOR_DELAY_NORMAL, IDLE_BATCH_LATENCY_US) }
        heartBeatSensor?.let { sm.registerListener(this, it, SensorManager.SENSOR_DELAY_NORMAL, IDLE_BATCH_LATENCY_US) }
        spo2Sensor?.let { sm.registerListener(this, it, SensorManager.SENSOR_DELAY_NORMAL, IDLE_BATCH_LATENCY_US) }
        skinTempSensor?.let { sm.registerListener(this, it, SensorManager.SENSOR_DELAY_NORMAL, IDLE_BATCH_LATENCY_US) }
        biometricSensorsRegistered = true
    }

    private fun unregisterBiometricSensors(sm: SensorManager) {
        if (!biometricSensorsRegistered) return
        hrSensor?.let { sm.unregisterListener(this, it) }
        heartBeatSensor?.let { sm.unregisterListener(this, it) }
        spo2Sensor?.let { sm.unregisterListener(this, it) }
        skinTempSensor?.let { sm.unregisterListener(this, it) }
        biometricSensorsRegistered = false
        Log.i(TAG, "PPG/SpO2 biometric sensors paused while off-wrist for battery saving")
    }

    override fun onSensorChanged(event: SensorEvent?) {
        event ?: return
        val now = System.currentTimeMillis()
        when (event.sensor.type) {
            Sensor.TYPE_ACCELEROMETER -> {
                val ax = event.values[0] / 9.80665
                val ay = event.values[1] / 9.80665
                val az = event.values[2] / 9.80665
                val svm = sqrt(ax * ax + ay * ay + az * az)
                latestSvmG = svm
                val safeSvm = if (svm > 0.001) svm else 0.001
                val tiltDeg = acos((abs(az) / safeSvm).coerceIn(0.0, 1.0)) * (180.0 / Math.PI)

                if (svm < 0.60) {
                    freeFallSeenAtMs = now
                }
                if (!isOffWrist && abs(svm - 1.0) in 0.14..1.4) {
                    // Normal conscious wrist activity -> refresh Time Last Known Well (TLKW)
                    WatchNativeBridgeBus.saveVitalsSnapshot(
                        context = applicationContext,
                        lastActiveMovementMs = now
                    )
                }

                if (gWaveformBuffer.size >= 32) gWaveformBuffer.removeFirst()
                gWaveformBuffer.addLast((svm * 100.0).toInt() / 100.0)

                evaluateNative4PhaseFusion(now, svm, tiltDeg)

                // Nhóm 34: Khi Hiệp sĩ bật chế độ CPR 50Hz -> phát mẫu trục Z không bóp tần số cho WatchCprDspEngine
                if (cprHighRateMode) {
                    WatchNativeBridgeBus.emitToFlutter(
                        mapOf(
                            "sensorType" to "CPR_ACCEL_Z",
                            "axG" to ax,
                            "ayG" to ay,
                            "azG" to az,
                            "svmG" to svm,
                            "timestamp" to now
                        )
                    )
                } else if (svm >= 2.1 || now - lastAccelEmitMs >= 120) {
                    lastAccelEmitMs = now
                    WatchNativeBridgeBus.emitToFlutter(
                        mapOf(
                            "sensorType" to "ACCELEROMETER",
                            "axG" to ax,
                            "ayG" to ay,
                            "azG" to az,
                            "svmG" to svm,
                            "tiltAngle" to tiltDeg,
                            "timestamp" to now
                        )
                    )
                }
            }
            Sensor.TYPE_GYROSCOPE -> {
                val gx = event.values[0].toDouble()
                val gy = event.values[1].toDouble()
                val gz = event.values[2].toDouble()
                val omegaDeg = sqrt(gx * gx + gy * gy + gz * gz) * (180.0 / Math.PI)
                latestGyroDegPerSec = omegaDeg
                if (omegaDeg > peakGyroWindowDegPerSec || (now - peakGyroAtMs > 1800L)) {
                    peakGyroWindowDegPerSec = omegaDeg
                    peakGyroAtMs = now
                }
                // Nhóm 34: Nhận diện cử chỉ lắc cổ tay kép (DOUBLE_TWIST) bằng trục X Gyroscope thật
                if (!isOffWrist && fusionPhase == "IDLE_MONITORING" && !cprHighRateMode && latestSvmG < 2.1) {
                    val sign = when {
                        gx > 3.2 -> 1
                        gx < -3.2 -> -1
                        else -> 0
                    }
                    if (sign != 0) {
                        if (now - lastTwistEdgeMs > 1400L) {
                            twistTransitions = 1
                            lastTwistSign = sign
                            lastTwistEdgeMs = now
                        } else if (sign != lastTwistSign && now - lastTwistEdgeMs >= 140L) {
                            twistTransitions += 1
                            lastTwistSign = sign
                            lastTwistEdgeMs = now
                            if (twistTransitions >= 3 && now - lastDoubleTwistEmitMs > 4000L) {
                                lastDoubleTwistEmitMs = now
                                twistTransitions = 0
                                WatchNativeBridgeBus.emitToFlutter(
                                    mapOf(
                                        "sensorType" to "WRIST_DOUBLE_TWIST",
                                        "omegaDegPerSec" to omegaDeg,
                                        "timestamp" to now
                                    )
                                )
                            }
                        }
                    }
                }
                if (omegaDeg >= 140.0 || now - lastGyroEmitMs >= 150) {
                    lastGyroEmitMs = now
                    WatchNativeBridgeBus.emitToFlutter(
                        mapOf(
                            "sensorType" to "GYROSCOPE",
                            "gxRad" to gx,
                            "gyRad" to gy,
                            "gzRad" to gz,
                            "omegaDegPerSec" to omegaDeg,
                            "timestamp" to now
                        )
                    )
                }
            }
            Sensor.TYPE_PRESSURE -> {
                val hpa = event.values[0].toDouble()
                if (hpa in 300.0..1200.0) {
                    latestPressureHpa = hpa
                    val altM = SensorManager.getAltitude(SensorManager.PRESSURE_STANDARD_ATMOSPHERE, hpa.toFloat()).toDouble()
                    latestBaroAltM = altM
                    baroAltBuffer.addLast(Pair(now, altM))
                    while (baroAltBuffer.isNotEmpty() && now - baroAltBuffer.first().first > 2500L) {
                        baroAltBuffer.removeFirst()
                    }
                    val maxAlt = baroAltBuffer.maxOfOrNull { it.second } ?: altM
                    latestBaroDeltaM = altM - maxAlt // Negative when falling downward
                    if (now - lastBaroEmitMs >= 350) {
                        lastBaroEmitMs = now
                        WatchNativeBridgeBus.saveVitalsSnapshot(
                            context = applicationContext,
                            pressureHpa = hpa,
                            baroAltitudeDeltaM = latestBaroDeltaM
                        )
                        WatchNativeBridgeBus.emitToFlutter(
                            mapOf(
                                "sensorType" to "BAROMETER",
                                "pressureHpa" to hpa,
                                "altitudeMeters" to altM,
                                "altitudeDeltaM" to latestBaroDeltaM,
                                "timestamp" to now
                            )
                        )
                    }
                }
            }
            Sensor.TYPE_ROTATION_VECTOR -> {
                try {
                    SensorManager.getRotationMatrixFromVector(rotMatrix, event.values)
                    SensorManager.getOrientation(rotMatrix, orientAngles)
                    val pitch = Math.toDegrees(orientAngles[1].toDouble())
                    val roll = Math.toDegrees(orientAngles[2].toDouble())
                    if (fusionPhase == "IDLE_MONITORING") {
                        orientWindow.addLast(Triple(now, pitch, roll))
                        while (orientWindow.size > 1 && now - orientWindow.first().first > 2500L) {
                            orientWindow.removeFirst()
                        }
                        preImpactPitchDeg = orientWindow.first().second
                        preImpactRollDeg = orientWindow.first().third
                    }
                    latestPitchDeg = pitch
                    latestRollDeg = roll
                    if (now - lastOrientEmitMs >= 140) {
                        lastOrientEmitMs = now
                        WatchNativeBridgeBus.saveVitalsSnapshot(
                            context = applicationContext,
                            pitchDeg = pitch,
                            rollDeg = roll
                        )
                        WatchNativeBridgeBus.emitToFlutter(
                            mapOf(
                                "sensorType" to "ORIENTATION",
                                "pitchDeg" to pitch,
                                "rollDeg" to roll,
                                "yawDeg" to Math.toDegrees(orientAngles[0].toDouble()),
                                "timestamp" to now
                            )
                        )
                    }
                } catch (_: Exception) {}
            }
            Sensor.TYPE_HEART_RATE -> {
                val bpm = event.values[0].toInt()
                if (bpm in 30..230 && !isOffWrist) {
                    if (fusionPhase == "IDLE_MONITORING") {
                        baselineHrBeforeImpact = bpm
                    }
                    lastHr = bpm
                    WatchNativeBridgeBus.saveVitalsSnapshot(context = applicationContext, heartRate = bpm)
                    WatchNativeBridgeBus.emitToFlutter(
                        mapOf(
                            "sensorType" to "HEART_RATE",
                            "value" to bpm,
                            "accuracy" to event.accuracy,
                            "timestamp" to now
                        )
                    )
                    evaluateRestingHrAnomaly(now, bpm)
                    maybeSyncStateAndTile(now)
                }
            }
            Sensor.TYPE_HEART_BEAT -> {
                val conf = if (event.values.isNotEmpty()) event.values[0] else 0f
                if (conf > 0.3f && !isOffWrist) {
                    if (lastHeartBeatMs > 0L) {
                        val ibiMs = now - lastHeartBeatMs
                        if (ibiMs in 300L..1800L) {
                            WatchNativeBridgeBus.emitToFlutter(
                                mapOf(
                                    "sensorType" to "HEART_BEAT",
                                    "ibiMs" to ibiMs.toInt(),
                                    "confidence" to conf.toDouble(),
                                    "timestamp" to now
                                )
                            )
                        }
                    }
                    lastHeartBeatMs = now
                }
            }
            Sensor.TYPE_STEP_COUNTER -> {
                val raw = event.values[0].toInt()
                if (raw >= 0) {
                    val daily = WatchNativeBridgeBus.recordHardwareStepCounter(applicationContext, raw)
                    lastSteps = daily
                    WatchNativeBridgeBus.emitToFlutter(
                        mapOf(
                            "sensorType" to "STEP_COUNTER",
                            "value" to daily,
                            "rawValue" to raw,
                            "accuracy" to event.accuracy,
                            "timestamp" to now
                        )
                    )
                }
            }
            Sensor.TYPE_STEP_DETECTOR -> {
                WatchNativeBridgeBus.saveVitalsSnapshot(
                    context = applicationContext,
                    lastActiveMovementMs = now
                )
                WatchNativeBridgeBus.emitToFlutter(
                    mapOf(
                        "sensorType" to "STEP_DETECTOR",
                        "value" to 1,
                        "timestamp" to now
                    )
                )
                if (fusionPhase == "PPG_AND_COUNTDOWN") {
                    recoveryStepsInCountdown++
                    if (recoveryStepsInCountdown >= 5) {
                        pendingFallConfirmRunnable?.let { handler.removeCallbacks(it) }
                        pendingFallConfirmRunnable = null
                        fusionPhase = "CANCELLED_RECOVERY_WALK"
                        setHighRateMotionMode(false)
                        recoveryStepsInCountdown = 0
                        WatchNativeBridgeBus.saveVitalsSnapshot(
                            context = applicationContext,
                            fusionPhase = fusionPhase
                        )
                        WatchNativeBridgeBus.emitToFlutter(
                            mapOf(
                                "sensorType" to "FALL_FUSION_CANCELLED",
                                "reason" to "RECOVERY_WALK_5_STEPS",
                                "timestamp" to now
                            )
                        )
                        Log.i(TAG, "4-Phase Fusion AUTO-CANCELLED: wearer stood up and walked >= 5 steps")
                    }
                }
            }
            else -> {
                if (offbodySensor != null && event.sensor == offbodySensor) {
                    val wasOffWrist = isOffWrist
                    isOffWrist = (event.values[0] == 0f)
                    if (isOffWrist && !wasOffWrist) {
                        sensorManager?.let { unregisterBiometricSensors(it) }
                    } else if (!isOffWrist && wasOffWrist) {
                        sensorManager?.let { registerBiometricSensors(it) }
                    }
                    WatchNativeBridgeBus.saveVitalsSnapshot(context = applicationContext, isOffWrist = isOffWrist)
                    WatchNativeBridgeBus.emitToFlutter(
                        mapOf(
                            "sensorType" to "OFFBODY",
                            "isOffWrist" to isOffWrist,
                            "timestamp" to now
                        )
                    )
                    if (isOffWrist && fusionPhase != "IDLE_MONITORING") {
                        pendingFallConfirmRunnable?.let { handler.removeCallbacks(it) }
                        pendingFallConfirmRunnable = null
                        fusionPhase = "REJECTED_OFF_WRIST"
                        setHighRateMotionMode(false)
                        impactAtMs = 0L
                        Log.i(TAG, "4-Phase Fusion REJECTED: off-body == true (watch on table)")
                    }
                    maybeSyncStateAndTile(now)
                } else if (spo2Sensor != null && event.sensor == spo2Sensor) {
                    val spo2Val = event.values[0].toInt()
                    if (spo2Val in 70..100 && !isOffWrist) {
                        WatchNativeBridgeBus.saveVitalsSnapshot(context = applicationContext, spO2 = spo2Val)
                        WatchNativeBridgeBus.emitToFlutter(
                            mapOf(
                                "sensorType" to "SPO2",
                                "value" to spo2Val,
                                "accuracy" to event.accuracy,
                                "timestamp" to now
                            )
                        )
                    }
                } else if (skinTempSensor != null && event.sensor == skinTempSensor) {
                    val temp = event.values[0].toDouble()
                    if (temp in 24.0..44.0 && !isOffWrist) {
                        latestSkinTempC = temp
                        WatchNativeBridgeBus.saveVitalsSnapshot(context = applicationContext, skinTempC = temp)
                        WatchNativeBridgeBus.emitToFlutter(
                            mapOf(
                                "sensorType" to "SKIN_TEMP",
                                "tempC" to ((temp * 10).toInt() / 10.0),
                                "timestamp" to now
                            )
                        )
                    }
                }
            }
        }
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {}

    private fun getThresholdsForProfile(): Triple<Double, Double, Long> {
        return when (WatchNativeBridgeBus.getFallSensitivity(applicationContext)) {
            "ELDERLY_HIGH" -> Triple(2.2, 145.0, 3000L)
            "SPORT_STRICT" -> Triple(3.2, 220.0, 5000L)
            else -> Triple(2.6, 180.0, 4000L)
        }
    }

    private val recentAccelPeakTimesMs = ArrayDeque<Long>()
    private var lastAccelPeakRecordMs = 0L

    private fun isRhythmicWristShake(nowMs: Long, svm: Double): Boolean {
        if (svm >= 1.85 && nowMs - lastAccelPeakRecordMs >= 120L) {
            lastAccelPeakRecordMs = nowMs
            recentAccelPeakTimesMs.addLast(nowMs)
        }
        while (recentAccelPeakTimesMs.isNotEmpty() && nowMs - recentAccelPeakTimesMs.first() > 1200L) {
            recentAccelPeakTimesMs.removeFirst()
        }
        return recentAccelPeakTimesMs.size >= 3
    }

    private fun shortestAngleDeltaDeg(a: Double, b: Double): Double {
        val diff = abs(a - b) % 360.0
        return if (diff > 180.0) 360.0 - diff else diff
    }

    private fun evaluateNative4PhaseFusion(nowMs: Long, svm: Double, tiltDeg: Double) {
        if (isOffWrist) return
        val (impactG, gyroThreshold, stillnessMs) = getThresholdsForProfile()
        val isWristShaking = isRhythmicWristShake(nowMs, svm)

        if (fusionPhase == "IDLE_MONITORING" ||
            fusionPhase == "REJECTED_OFF_WRIST" ||
            fusionPhase == "REJECTED_POST_IMPACT_MOTION" ||
            fusionPhase == "CANCELLED_RECOVERY_WALK"
        ) {
            if (nowMs - lastCountdownTriggerMs <= 20_000L) return

            val recentGyroPeak = if (nowMs - peakGyroAtMs <= 1800L) peakGyroWindowDegPerSec else latestGyroDegPerSec
            val deltaOrient = maxOf(
                shortestAngleDeltaDeg(latestPitchDeg, preImpactPitchDeg),
                shortestAngleDeltaDeg(latestRollDeg, preImpactRollDeg)
            )
            val hadFreeFall = (nowMs - freeFallSeenAtMs) in 50L..900L
            val hasBaroDrop = pressureSensor != null && latestBaroDeltaM <= -0.40

            // Nhóm 46 Fix: Lắc cổ tay nhịp điệu (>=3 đỉnh trong 1.2s) không có rơi tự do/sụt áp -> chặn báo giả
            if (isWristShaking && !hadFreeFall && !hasBaroDrop) {
                return
            }

            // Branch A: Hard Fall (Impact + Gyro rotation or Free-Fall or Baro drop)
            val isHardFallCandidate = svm >= impactG &&
                (recentGyroPeak >= gyroThreshold || hadFreeFall || hasBaroDrop || deltaOrient >= 55.0)
            // Branch B: Soft Slump / Stroke Collapse (Moderate bump + sharp orientation flip)
            val isSoftSlumpCandidate = !isWristShaking && svm in 1.6..impactG && deltaOrient >= 60.0 && tiltDeg >= 58.0

            if (isHardFallCandidate || isSoftSlumpCandidate) {
                pendingFallType = if (isHardFallCandidate) "HARD_FALL" else "SOFT_SLUMP_STROKE_SUSPECT"
                fusionPhase = "STILLNESS_OFFBODY_CHECK"
                setHighRateMotionMode(true)
                impactAtMs = nowMs
                peakSvmG = svm
                peakGyroDeg = recentGyroPeak
                impactBaroDropM = latestBaroDeltaM
                orientationDeltaDeg = deltaOrient
                stillMotionSamples = 0
                activeMotionSamples = 0
                recoveryStepsInCountdown = 0
                WatchNativeBridgeBus.saveVitalsSnapshot(
                    context = applicationContext,
                    svmG = svm,
                    gyroPeakDegPerSec = peakGyroDeg,
                    baroAltitudeDeltaM = impactBaroDropM,
                    fusionPhase = fusionPhase
                )
                Log.i(
                    TAG,
                    "4-Phase Fusion Phase 1 ($pendingFallType): peak=${"%.2f".format(svm)}g, " +
                        "gyro=${"%.0f".format(peakGyroDeg)}deg/s, baroΔ=${"%.2f".format(impactBaroDropM)}m"
                )
            }
            return
        }

        if (fusionPhase == "STILLNESS_OFFBODY_CHECK") {
            if (svm > peakSvmG) peakSvmG = svm
            if (latestGyroDegPerSec > peakGyroDeg) peakGyroDeg = latestGyroDegPerSec
            if (latestBaroDeltaM < impactBaroDropM) impactBaroDropM = latestBaroDeltaM

            val elapsed = nowMs - impactAtMs
            val requiredWindow = if (pendingFallType == "SOFT_SLUMP_STROKE_SUSPECT") 12_000L else stillnessMs

            if (elapsed >= 1000L) {
                val dev = abs(svm - 1.0)
                if (dev < 0.42 && latestGyroDegPerSec < 45.0) {
                    stillMotionSamples++
                } else {
                    activeMotionSamples++
                }
            }
            if (elapsed >= requiredWindow) {
                if (isOffWrist) {
                    fusionPhase = "REJECTED_OFF_WRIST"
                    setHighRateMotionMode(false)
                    WatchNativeBridgeBus.saveVitalsSnapshot(context = applicationContext, fusionPhase = fusionPhase)
                    return
                }
                val total = stillMotionSamples + activeMotionSamples
                val stillRatio = if (total > 0) stillMotionSamples.toDouble() / total else 1.0
                if (stillRatio < 0.65) {
                    fusionPhase = "REJECTED_POST_IMPACT_MOTION"
                    setHighRateMotionMode(false)
                    WatchNativeBridgeBus.saveVitalsSnapshot(context = applicationContext, fusionPhase = fusionPhase)
                    Log.i(TAG, "4-Phase Fusion REJECTED: post-impact motion (stillRatio=${"%.2f".format(stillRatio)})")
                    return
                }

                // Soft slump additionally requires valid HR anomaly (ignoring 0 = sensor absent) or sustained immobility
                if (pendingFallType == "SOFT_SLUMP_STROKE_SUSPECT") {
                    val hasValidHr = lastHr > 0
                    val hrDelta = if (hasValidHr && baselineHrBeforeImpact > 0) abs(lastHr - baselineHrBeforeImpact) else 0
                    val hrAbnormal = hasValidHr && (lastHr in 1..47 || lastHr > 130 || hrDelta >= 20)
                    if (!hrAbnormal && stillRatio < 0.85) {
                        fusionPhase = "REJECTED_POST_IMPACT_MOTION"
                        setHighRateMotionMode(false)
                        WatchNativeBridgeBus.saveVitalsSnapshot(context = applicationContext, fusionPhase = fusionPhase)
                        return
                    }
                }

                val now = System.currentTimeMillis()
                fusionPhase = "PPG_AND_COUNTDOWN"
                lastCountdownTriggerMs = now
                recoveryStepsInCountdown = 0
                WatchNativeBridgeBus.saveVitalsSnapshot(
                    context = applicationContext,
                    svmG = peakSvmG,
                    gyroPeakDegPerSec = peakGyroDeg,
                    baroAltitudeDeltaM = impactBaroDropM,
                    fusionPhase = fusionPhase
                )
                vibrateAlertPattern()
                // Phase 1 countdown (15s local alert before Cloud SOS so user/5-step walk can cancel safely)
                val countdownPayload = mapOf(
                    "sensorType" to "FALL_COUNTDOWN_STARTED",
                    "fallType" to pendingFallType,
                    "svmG" to peakSvmG,
                    "tiltAngle" to tiltDeg,
                    "gyroPeakDegPerSec" to peakGyroDeg,
                    "baroAltitudeDeltaM" to impactBaroDropM,
                    "heartRate" to lastHr,
                    "timestamp" to now
                )
                WatchNativeBridgeBus.emitToFlutter(countdownPayload)
                EmergencyAlarmHelper.showEmergencyFullScreenNotification(
                    context = applicationContext,
                    title = if (pendingFallType == "SOFT_SLUMP_STROKE_SUSPECT") "⚠️ NGHI GỤC MỀM · XÁC NHẬN AN TOÀN" else "⚠️ PHÁT HIỆN TÉ NGÃ · ĐẾM NGƯỢC 15S",
                    body = "Chạm Tôi Ổn hoặc đứng dậy đi bộ 5 bước để hủy báo động (${"%.2f".format(peakSvmG)}g)",
                    wearAction = "FALL_COUNTDOWN_STARTED",
                    payloadJson = JSONObject(countdownPayload).toString()
                )
                val wakeIntent = Intent(applicationContext, MainActivity::class.java).apply {
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
                    putExtra("safesolo_wear_action", "FALL_COUNTDOWN_STARTED")
                    putExtra("safesolo_wear_packet", JSONObject(countdownPayload).toString())
                }
                try { startActivity(wakeIntent) } catch (_: Exception) {}

                val capturedSvm = peakSvmG
                val capturedTilt = tiltDeg
                val capturedFallType = pendingFallType
                pendingFallConfirmRunnable?.let { handler.removeCallbacks(it) }
                val confirmRunnable = Runnable {
                    pendingFallConfirmRunnable = null
                    if (fusionPhase == "PPG_AND_COUNTDOWN" && !isOffWrist) {
                        dispatchBackgroundFallPacket(capturedSvm, capturedTilt, capturedFallType)
                        fusionPhase = "IDLE_MONITORING"
                        setHighRateMotionMode(false)
                        WatchNativeBridgeBus.saveVitalsSnapshot(context = applicationContext, fusionPhase = fusionPhase)
                    }
                }
                pendingFallConfirmRunnable = confirmRunnable
                handler.postDelayed(confirmRunnable, 15_000L)
            }
        }
    }

    private fun evaluateRestingHrAnomaly(nowMs: Long, bpm: Int) {
        val isWristStill = abs(latestSvmG - 1.0) < 0.14 && latestGyroDegPerSec < 20.0
        val isAbnormal = bpm >= 122 || bpm <= 44
        if (isWristStill && isAbnormal) {
            if (abnormalHrStartMs == 0L) {
                abnormalHrStartMs = nowMs
            } else if (nowMs - abnormalHrStartMs >= 60_000L && nowMs - lastAbnormalHrAlertMs >= 300_000L) {
                lastAbnormalHrAlertMs = nowMs
                abnormalHrStartMs = 0L
                vibrateAlertPattern()
                val snap = WatchNativeBridgeBus.readSnapshot(applicationContext)
                val spo2 = snap.optInt("spO2", 0)
                val resolvedDev = snap.optString("deviceId", "").ifBlank { "watch_r900_local" }
                val packet = JSONObject().apply {
                    put("protocol", "SAFESOLO_WATCH_V1")
                    put("messageId", "bg_hr_${System.currentTimeMillis()}")
                    put("timestamp", java.time.Instant.now().toString())
                    put("sender", "watch")
                    put("type", "emergency")
                    put("action", "RESTING_HR_ANOMALY")
                    put("payload", JSONObject().apply {
                        put("deviceId", resolvedDev)
                        put("userId", snap.optString("pairedUserId", ""))
                        put("heartRate", bpm)
                        if (spo2 > 0) put("spO2", spo2)
                        put("isOffWrist", isOffWrist)
                        put("alert", "Nhịp tim khi nghỉ bất thường ($bpm BPM kéo dài >60s trên Galaxy Watch 5)")
                    })
                }
                sendPacketWithCloudFallback(packet.toString())
            }
        } else {
            abnormalHrStartMs = 0L
        }
    }

    private fun dispatchBackgroundFallPacket(peakG: Double, tiltDeg: Double, fallType: String) {
        acquireShortWakeLock(25_000L)
        val snap = WatchNativeBridgeBus.readSnapshot(applicationContext)
        val action = if (fallType == "SOFT_SLUMP_STROKE_SUSPECT") "SOFT_COLLAPSE_DETECTED" else "FALL_DETECTED"
        val resolvedDev = snap.optString("deviceId", "").ifBlank { "watch_r900_local" }
        val spo2 = snap.optInt("spO2", 0)
        val watchGps = readBestWatchLocation()
        val packet = JSONObject().apply {
            put("protocol", "SSWP/1.0")
            put("messageId", "bg_fall_${System.currentTimeMillis()}")
            put("timestamp", java.time.Instant.now().toString())
            put("sender", "watch")
            put("type", "emergency")
            put("action", action)
            put("payload", JSONObject().apply {
                put("deviceId", resolvedDev)
                put("userId", snap.optString("pairedUserId", ""))
                if (watchGps != null) {
                    put("lat", watchGps.first)
                    put("lng", watchGps.second)
                    put("locationSource", "WATCH_GNSS")
                }
                put("fallType", fallType)
                put("svmG", (peakG * 100).toInt() / 100.0)
                put("gyroPeakDegPerSec", (peakGyroDeg * 10).toInt() / 10.0)
                put("baroAltitudeDeltaM", (impactBaroDropM * 100).toInt() / 100.0)
                put("orientationDeltaDeg", (orientationDeltaDeg * 10).toInt() / 10.0)
                put("tiltAngle", (tiltDeg * 10).toInt() / 10.0)
                if (lastHr > 0) put("heartRate", lastHr)
                if (spo2 > 0) put("spO2", spo2)
                put("isOffWrist", isOffWrist)
                put("fusionPhase", "ESCALATED_AFTER_15S")
                put("gForceWaveform", JSONArray(gWaveformBuffer.toList()))
                put(
                    "alert",
                    if (fallType == "SOFT_SLUMP_STROKE_SUSPECT")
                        "Phát hiện khuỵu ngã bất động nghi đột quỵ (${"%.2f".format(peakG)}g, HR=$lastHr BPM)"
                    else
                        "Fusion 4 pha phát hiện té ngã (${"%.2f".format(peakG)}g · Gyro ${"%.0f".format(peakGyroDeg)}°/s · Baro ${"%.2f".format(impactBaroDropM)}m)"
                )
            })
        }
        sendPacketWithCloudFallback(packet.toString())

        EmergencyAlarmHelper.showEmergencyFullScreenNotification(
            context = applicationContext,
            title = if (fallType == "SOFT_SLUMP_STROKE_SUSPECT") "🚨 PHÁT HIỆN GỤC MỀM / NGHI ĐỘT QUỴ" else "🚨 ĐÃ PHÁT TÍN HIỆU TÉ NGÃ",
            body = "Đã gửi cảnh báo khẩn cấp sau 15s không phản hồi (${"%.2f".format(peakG)}g)",
            wearAction = action,
            payloadJson = packet.toString()
        )
    }

    private fun sendPacketWithCloudFallback(packetJson: String) {
        WearDataLayerHelper.sendPacket(applicationContext, WearDataLayerHelper.PATH_PACKET, packetJson) { res ->
            val sent = (res["sent"] as? Boolean) == true
            if (!sent) {
                Log.w(TAG, "Bluetooth WearDataLayer unreachable (${res["reason"]}) -> Watch Direct Cloud HTTP fallback")
                WatchDirectCloudRelay.enqueueAndFlush(applicationContext, packetJson)
            }
        }
    }

    private fun maybeSyncStateAndTile(nowMs: Long) {
        if (nowMs - lastTileUpdateMs >= 15_000L) {
            lastTileUpdateMs = nowMs
            try {
                TileService.getUpdater(applicationContext).requestUpdate(SafeSoloTileService::class.java)
            } catch (_: Exception) {}
        }
        if (nowMs - lastSyncMs >= 10_000L) {
            lastSyncMs = nowMs
            val snap = WatchNativeBridgeBus.readSnapshot(applicationContext)
            val bm = getSystemService(Context.BATTERY_SERVICE) as? BatteryManager
            val bat = bm?.getIntProperty(BatteryManager.BATTERY_PROPERTY_CAPACITY)?.takeIf { it in 1..100 } ?: 0
            val resolvedDev = snap.optString("deviceId", "").ifBlank { "watch_r900_local" }
            if (bat > 0) {
                WatchNativeBridgeBus.saveVitalsSnapshot(context = applicationContext, battery = bat)
            }
            WearDataLayerHelper.syncVitalsDataItem(
                context = applicationContext,
                deviceId = resolvedDev,
                heartRate = lastHr,
                spO2 = snap.optInt("spO2", 0),
                battery = bat,
                steps = lastSteps,
                isOffWrist = isOffWrist,
                svmG = latestSvmG,
                fusionPhase = fusionPhase,
                hrvRmssdMs = snap.optDouble("hrvRmssdMs", 0.0),
                stressScore = snap.optInt("stressScore", 0),
                skinTempC = if (latestSkinTempC > 20.0) latestSkinTempC else snap.optDouble("skinTempC", 0.0),
                pressureHpa = if (latestPressureHpa > 0.0) latestPressureHpa else snap.optDouble("pressureHpa", 0.0),
                irregularRhythm = snap.optBoolean("irregularRhythm", false)
            )
            WatchDirectCloudRelay.flushPending(applicationContext)
        }
    }

    private fun vibrateAlertPattern() {
        try {
            val pattern = longArrayOf(0, 350, 150, 350, 150, 500)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                val vm = getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as? VibratorManager
                vm?.defaultVibrator?.vibrate(VibrationEffect.createWaveform(pattern, -1))
            } else {
                @Suppress("DEPRECATION")
                val v = getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    v?.vibrate(VibrationEffect.createWaveform(pattern, -1))
                } else {
                    @Suppress("DEPRECATION")
                    v?.vibrate(650)
                }
            }
        } catch (_: Exception) {}
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            val ch = NotificationChannel(
                CHANNEL_ID,
                "SafeSolo Watch Shield 24/7",
                NotificationManager.IMPORTANCE_LOW
            )
            nm.createNotificationChannel(ch)
        }
    }

    private fun buildNotification(text: String): Notification {
        val openIntent = Intent(this, MainActivity::class.java)
        val pi = PendingIntent.getActivity(
            this,
            0,
            openIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle("SafeSolo Watch 5 Shield")
            .setContentText(text)
            .setContentIntent(pi)
            .setOngoing(true)
            .build()
    }

    override fun onDestroy() {
        isRunning = false
        if (activeInstance === this) activeInstance = null
        cloudPollRunnable?.let { handler.removeCallbacks(it) }
        cloudPollRunnable = null
        pendingFallConfirmRunnable?.let { handler.removeCallbacks(it) }
        pendingFallConfirmRunnable = null
        try {
            if (wakeLock?.isHeld == true) wakeLock?.release()
        } catch (_: Exception) {}
        sensorManager?.unregisterListener(this)
        super.onDestroy()
    }
}
