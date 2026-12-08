package com.example.safesolo

import android.content.Context
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.EventChannel
import org.json.JSONArray
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.concurrent.ConcurrentLinkedQueue

/**
 * Shared state + event bus bridging background Android services (WearableListenerService,
 * WatchSensorForegroundService, SafeSoloTileService) and active Flutter EventChannel.
 * Includes persistent daily step counter (midnight rollover + mid-day reboot protection + 24h/7d).
 */
object WatchNativeBridgeBus {
    private const val PREFS_NAME = "safesolo_watch_state"
    private const val KEY_HEART_RATE = "heart_rate"
    private const val KEY_SPO2 = "spo2"
    private const val KEY_BATTERY = "battery"
    private const val KEY_STEPS = "steps"
    private const val KEY_STEP_DAY = "step_day_key"
    private const val KEY_STEP_BASELINE = "step_day_baseline"
    private const val KEY_STEP_CARRIED = "step_day_carried"
    private const val KEY_STEP_DAILY_TOTAL = "step_day_total"
    private const val KEY_STEP_LAST_HOURLY_TOTAL = "step_last_hourly_total"
    private const val KEY_STEP_HOURLY_JSON = "step_hourly_json"
    private const val KEY_STEP_HISTORY_7D = "step_history_7d_json"
    private const val KEY_STEP_GOAL = "step_daily_goal"
    private const val KEY_OFF_WRIST = "is_off_wrist"
    private const val KEY_SVM_G = "svm_g"
    private const val KEY_GYRO_PEAK = "gyro_peak_deg_s"
    private const val KEY_BARO_HPA = "pressure_hpa"
    private const val KEY_BARO_DELTA_M = "baro_alt_delta_m"
    private const val KEY_PITCH_DEG = "pitch_deg"
    private const val KEY_ROLL_DEG = "roll_deg"
    private const val KEY_HRV_RMSSD = "hrv_rmssd_ms"
    private const val KEY_STRESS_SCORE = "stress_score"
    private const val KEY_SKIN_TEMP_C = "skin_temp_c"
    private const val KEY_IRREGULAR_RHYTHM = "irregular_rhythm"
    private const val KEY_SLEEP_SHIELD = "sleep_shield_active"
    private const val KEY_LAST_ACTIVE_MOVE_MS = "last_active_move_ms"
    private const val KEY_FALL_SENSITIVITY = "fall_sensitivity"
    private const val KEY_MEDICATIONS_JSON = "medications_json"
    private const val KEY_USER_NAME = "user_name"
    private const val KEY_IS_PAIRED = "is_paired"
    private const val KEY_NEXT_DEADLINE_MS = "next_deadline_ms"
    private const val KEY_LAST_CHECKIN_MS = "last_checkin_ms"
    private const val KEY_FUSION_PHASE = "fusion_phase"
    private const val KEY_EMERGENCY_PHONES = "emergency_phones"
    private const val KEY_VICTIM_NAME = "victim_name"
    private const val KEY_LAST_LAT = "last_lat"
    private const val KEY_LAST_LNG = "last_lng"
    private const val KEY_DEVICE_ID = "hardware_device_id"
    private const val KEY_PAIRED_USER_ID = "paired_user_id"
    private const val KEY_BACKEND_URL = "backend_base_url"
    private const val KEY_API_KEY = "api_key"

    private val mainHandler = Handler(Looper.getMainLooper())
    @Volatile
    private var eventSink: EventChannel.EventSink? = null
    @Volatile
    private var callMediaEventSink: EventChannel.EventSink? = null
    private val pendingEvents = ConcurrentLinkedQueue<Map<String, Any>>()

    fun attachEventSink(sink: EventChannel.EventSink?) {
        eventSink = sink
        if (sink != null) {
            while (true) {
                val queued = pendingEvents.poll() ?: break
                mainHandler.post { eventSink?.success(queued) }
            }
        }
    }

    /**
     * Nhóm 48: Kênh EventSink riêng cho luồng Video/Audio SafeCall — tách biệt hoàn toàn khỏi
     * cảm biến đồng hồ/NFC để tránh mất luồng media khi dịch vụ khác onCancel().
     */
    fun attachCallMediaSink(sink: EventChannel.EventSink?) {
        callMediaEventSink = sink
    }

    fun emitCallMediaToFlutter(event: Map<String, Any>) {
        val callSink = callMediaEventSink
        if (callSink != null) {
            mainHandler.post {
                try { callSink.success(event) } catch (_: Exception) {}
            }
        }
        // Giữ tương thích ngược cho FieldWebRtcService/legacy listeners trên kênh watch_sensors
        val legacySink = eventSink
        if (legacySink != null && legacySink !== callSink) {
            mainHandler.post {
                try { legacySink.success(event) } catch (_: Exception) {}
            }
        }
    }

    fun emitToFlutter(event: Map<String, Any>) {
        val sensorType = event["sensorType"]?.toString()
        if (sensorType == "FIELD_CAMERA_FRAME" || sensorType == "VOICE_CALL_AUDIO_CHUNK") {
            emitCallMediaToFlutter(event)
            return
        }
        val sink = eventSink
        if (sink != null) {
            mainHandler.post { sink.success(event) }
        } else {
            if (pendingEvents.size > 40) {
                pendingEvents.poll()
            }
            pendingEvents.offer(event)
        }
    }

    fun saveVitalsSnapshot(
        context: Context,
        heartRate: Int? = null,
        spO2: Int? = null,
        battery: Int? = null,
        steps: Int? = null,
        isOffWrist: Boolean? = null,
        svmG: Double? = null,
        gyroPeakDegPerSec: Double? = null,
        pressureHpa: Double? = null,
        baroAltitudeDeltaM: Double? = null,
        pitchDeg: Double? = null,
        rollDeg: Double? = null,
        hrvRmssdMs: Double? = null,
        stressScore: Int? = null,
        skinTempC: Double? = null,
        irregularRhythm: Boolean? = null,
        sleepShieldActive: Boolean? = null,
        lastActiveMovementMs: Long? = null,
        userName: String? = null,
        isPaired: Boolean? = null,
        nextDeadlineMs: Long? = null,
        lastCheckinMs: Long? = null,
        fusionPhase: String? = null,
        deviceId: String? = null,
        pairedUserId: String? = null
    ) {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val ed = prefs.edit()
        if (heartRate != null && heartRate > 0) ed.putInt(KEY_HEART_RATE, heartRate)
        if (spO2 != null && spO2 > 0) ed.putInt(KEY_SPO2, spO2)
        if (battery != null && battery >= 0) ed.putInt(KEY_BATTERY, battery)
        if (steps != null && steps >= 0) ed.putInt(KEY_STEPS, steps)
        if (isOffWrist != null) ed.putBoolean(KEY_OFF_WRIST, isOffWrist)
        if (svmG != null) ed.putFloat(KEY_SVM_G, svmG.toFloat())
        if (gyroPeakDegPerSec != null) ed.putFloat(KEY_GYRO_PEAK, gyroPeakDegPerSec.toFloat())
        if (pressureHpa != null && pressureHpa > 0) ed.putFloat(KEY_BARO_HPA, pressureHpa.toFloat())
        if (baroAltitudeDeltaM != null) ed.putFloat(KEY_BARO_DELTA_M, baroAltitudeDeltaM.toFloat())
        if (pitchDeg != null) ed.putFloat(KEY_PITCH_DEG, pitchDeg.toFloat())
        if (rollDeg != null) ed.putFloat(KEY_ROLL_DEG, rollDeg.toFloat())
        if (hrvRmssdMs != null && hrvRmssdMs > 0) ed.putFloat(KEY_HRV_RMSSD, hrvRmssdMs.toFloat())
        if (stressScore != null && stressScore >= 0) ed.putInt(KEY_STRESS_SCORE, stressScore)
        if (skinTempC != null && skinTempC > 20.0) ed.putFloat(KEY_SKIN_TEMP_C, skinTempC.toFloat())
        if (irregularRhythm != null) ed.putBoolean(KEY_IRREGULAR_RHYTHM, irregularRhythm)
        if (sleepShieldActive != null) ed.putBoolean(KEY_SLEEP_SHIELD, sleepShieldActive)
        if (lastActiveMovementMs != null && lastActiveMovementMs > 0) {
            ed.putLong(KEY_LAST_ACTIVE_MOVE_MS, lastActiveMovementMs)
        }
        if (!userName.isNullOrBlank()) ed.putString(KEY_USER_NAME, userName)
        if (isPaired != null) ed.putBoolean(KEY_IS_PAIRED, isPaired)
        if (nextDeadlineMs != null && nextDeadlineMs > 0) ed.putLong(KEY_NEXT_DEADLINE_MS, nextDeadlineMs)
        if (lastCheckinMs != null && lastCheckinMs > 0) ed.putLong(KEY_LAST_CHECKIN_MS, lastCheckinMs)
        if (!fusionPhase.isNullOrBlank()) ed.putString(KEY_FUSION_PHASE, fusionPhase)
        if (!deviceId.isNullOrBlank()) ed.putString(KEY_DEVICE_ID, deviceId)
        if (!pairedUserId.isNullOrBlank()) ed.putString(KEY_PAIRED_USER_ID, pairedUserId)
        ed.apply()
    }

    private fun currentDayKey(): String {
        return SimpleDateFormat("yyyy-MM-dd", Locale.US).format(Date())
    }

    private fun currentHourIndex(): Int {
        return java.util.Calendar.getInstance().get(java.util.Calendar.HOUR_OF_DAY).coerceIn(0, 23)
    }

    @Synchronized
    fun recordHardwareStepCounter(context: Context, rawCounter: Int): Int {
        if (rawCounter < 0) return 0
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val today = currentDayKey()
        val storedDay = prefs.getString(KEY_STEP_DAY, "") ?: ""
        var baseline = prefs.getInt(KEY_STEP_BASELINE, -1)
        var carried = prefs.getInt(KEY_STEP_CARRIED, 0)
        var dailyTotal = prefs.getInt(KEY_STEP_DAILY_TOTAL, 0)
        var lastHourlyTotal = prefs.getInt(KEY_STEP_LAST_HOURLY_TOTAL, 0)
        val hourly = IntArray(24)

        try {
            val hArr = JSONArray(prefs.getString(KEY_STEP_HOURLY_JSON, "[]") ?: "[]")
            for (i in 0 until minOf(24, hArr.length())) {
                hourly[i] = maxOf(0, hArr.optInt(i, 0))
            }
        } catch (_: Exception) {}

        val historyArr = try {
            JSONArray(prefs.getString(KEY_STEP_HISTORY_7D, "[]") ?: "[]")
        } catch (_: Exception) {
            JSONArray()
        }

        if (storedDay != today) {
            // Archive yesterday if present
            if (storedDay.isNotEmpty() && dailyTotal > 0) {
                val archived = JSONObject().apply {
                    put("dayKey", storedDay)
                    put("steps", dailyTotal)
                }
                val nextHist = JSONArray().apply { put(archived) }
                for (i in 0 until minOf(6, historyArr.length())) {
                    val item = historyArr.optJSONObject(i) ?: continue
                    if (item.optString("dayKey") != storedDay) nextHist.put(item)
                }
                prefs.edit().putString(KEY_STEP_HISTORY_7D, nextHist.toString()).apply()
            }
            baseline = rawCounter
            carried = 0
            dailyTotal = 0
            lastHourlyTotal = 0
            for (i in 0 until 24) hourly[i] = 0
        } else if (baseline < 0) {
            baseline = rawCounter
        } else if (rawCounter < baseline) {
            // Device rebooted mid-day: preserve accumulated steps before reboot
            carried = dailyTotal
            baseline = rawCounter
        }

        val computed = maxOf(dailyTotal, carried + maxOf(0, rawCounter - baseline))
        val deltaSteps = maxOf(0, computed - lastHourlyTotal)
        if (deltaSteps > 0) {
            val hIdx = currentHourIndex()
            hourly[hIdx] += deltaSteps
            lastHourlyTotal = computed
        }

        val hourlyJson = JSONArray()
        for (v in hourly) hourlyJson.put(v)

        prefs.edit().apply {
            putString(KEY_STEP_DAY, today)
            putInt(KEY_STEP_BASELINE, baseline)
            putInt(KEY_STEP_CARRIED, carried)
            putInt(KEY_STEP_DAILY_TOTAL, computed)
            putInt(KEY_STEP_LAST_HOURLY_TOTAL, lastHourlyTotal)
            putString(KEY_STEP_HOURLY_JSON, hourlyJson.toString())
            putInt(KEY_STEPS, computed)
            putLong(KEY_LAST_ACTIVE_MOVE_MS, System.currentTimeMillis())
        }.apply()

        return computed
    }

    fun setDailyStepGoal(context: Context, goal: Int) {
        val clean = goal.coerceIn(1000, 50000)
        context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .edit()
            .putInt(KEY_STEP_GOAL, clean)
            .apply()
    }

    fun getDailyStepsState(context: Context): Map<String, Any> {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val today = currentDayKey()
        val storedDay = prefs.getString(KEY_STEP_DAY, "") ?: ""
        val isToday = storedDay == today
        val steps = if (isToday) prefs.getInt(KEY_STEP_DAILY_TOTAL, 0) else 0
        val hourlyList = mutableListOf<Int>()
        if (isToday) {
            try {
                val arr = JSONArray(prefs.getString(KEY_STEP_HOURLY_JSON, "[]") ?: "[]")
                for (i in 0 until minOf(24, arr.length())) {
                    hourlyList.add(maxOf(0, arr.optInt(i, 0)))
                }
            } catch (_: Exception) {}
        }
        while (hourlyList.size < 24) hourlyList.add(0)

        return mapOf(
            "dayKey" to today,
            "steps" to steps,
            "dailyGoal" to prefs.getInt(KEY_STEP_GOAL, 6000),
            "hourlyBuckets" to hourlyList,
            "historyJson" to (prefs.getString(KEY_STEP_HISTORY_7D, "[]") ?: "[]"),
            "lastMovementMs" to prefs.getLong(KEY_LAST_ACTIVE_MOVE_MS, 0L)
        )
    }

    fun readSnapshot(context: Context): JSONObject {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val today = currentDayKey()
        val storedDay = prefs.getString(KEY_STEP_DAY, "") ?: ""
        val dailySteps = if (storedDay == today) prefs.getInt(KEY_STEP_DAILY_TOTAL, prefs.getInt(KEY_STEPS, 0)) else 0
        return JSONObject().apply {
            put("heartRate", prefs.getInt(KEY_HEART_RATE, 0))
            put("spO2", prefs.getInt(KEY_SPO2, 0))
            put("battery", prefs.getInt(KEY_BATTERY, -1))
            put("steps", dailySteps)
            put("dailyGoal", prefs.getInt(KEY_STEP_GOAL, 6000))
            put("isOffWrist", prefs.getBoolean(KEY_OFF_WRIST, false))
            put("svmG", prefs.getFloat(KEY_SVM_G, 1.0f).toDouble())
            put("gyroPeakDegPerSec", prefs.getFloat(KEY_GYRO_PEAK, 0.0f).toDouble())
            put("pressureHpa", prefs.getFloat(KEY_BARO_HPA, 0.0f).toDouble())
            put("baroAltitudeDeltaM", prefs.getFloat(KEY_BARO_DELTA_M, 0.0f).toDouble())
            put("pitchDeg", prefs.getFloat(KEY_PITCH_DEG, 0.0f).toDouble())
            put("rollDeg", prefs.getFloat(KEY_ROLL_DEG, 0.0f).toDouble())
            put("hrvRmssdMs", prefs.getFloat(KEY_HRV_RMSSD, 0.0f).toDouble())
            put("stressScore", prefs.getInt(KEY_STRESS_SCORE, 0))
            put("skinTempC", prefs.getFloat(KEY_SKIN_TEMP_C, 0.0f).toDouble())
            put("irregularRhythm", prefs.getBoolean(KEY_IRREGULAR_RHYTHM, false))
            put("sleepShieldActive", prefs.getBoolean(KEY_SLEEP_SHIELD, false))
            put("lastActiveMovementMs", prefs.getLong(KEY_LAST_ACTIVE_MOVE_MS, 0L))
            put("fallSensitivity", prefs.getString(KEY_FALL_SENSITIVITY, "STANDARD") ?: "STANDARD")
            put("userName", prefs.getString(KEY_USER_NAME, "") ?: "")
            put("isPaired", prefs.getBoolean(KEY_IS_PAIRED, false))
            put("nextDeadlineMs", prefs.getLong(KEY_NEXT_DEADLINE_MS, 0L))
            put("lastCheckinMs", prefs.getLong(KEY_LAST_CHECKIN_MS, 0L))
            put("fusionPhase", prefs.getString(KEY_FUSION_PHASE, "IDLE_MONITORING") ?: "IDLE_MONITORING")
            put("deviceId", prefs.getString(KEY_DEVICE_ID, "") ?: "")
            put("pairedUserId", prefs.getString(KEY_PAIRED_USER_ID, "") ?: "")
        }
    }

    fun saveFallSensitivity(context: Context, profile: String) {
        val clean = profile.trim().uppercase()
        if (clean in setOf("ELDERLY_HIGH", "STANDARD", "SPORT_STRICT")) {
            context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                .edit()
                .putString(KEY_FALL_SENSITIVITY, clean)
                .apply()
        }
    }

    fun getFallSensitivity(context: Context): String {
        return context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .getString(KEY_FALL_SENSITIVITY, "STANDARD") ?: "STANDARD"
    }

    fun saveMedicationsJson(context: Context, json: String) {
        context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .edit()
            .putString(KEY_MEDICATIONS_JSON, json)
            .apply()
    }

    fun getMedicationsJson(context: Context): String {
        return context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .getString(KEY_MEDICATIONS_JSON, "[]") ?: "[]"
    }

    fun saveEmergencyContacts(
        context: Context,
        phoneNumbers: List<String>,
        victimName: String?,
        lat: Double?,
        lng: Double?
    ) {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val arr = JSONArray()
        phoneNumbers.map { it.trim() }.filter { it.isNotEmpty() }.distinct().forEach { arr.put(it) }
        prefs.edit().apply {
            putString(KEY_EMERGENCY_PHONES, arr.toString())
            if (!victimName.isNullOrBlank()) putString(KEY_VICTIM_NAME, victimName)
            if (lat != null) putFloat(KEY_LAST_LAT, lat.toFloat())
            if (lng != null) putFloat(KEY_LAST_LNG, lng.toFloat())
        }.apply()
    }

    fun getSavedEmergencyContext(context: Context): Triple<List<String>, String, Pair<Double, Double>> {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val phones = mutableListOf<String>()
        try {
            val arr = JSONArray(prefs.getString(KEY_EMERGENCY_PHONES, "[]") ?: "[]")
            for (i in 0 until arr.length()) {
                val p = arr.optString(i).trim()
                if (p.isNotEmpty()) phones.add(p)
            }
        } catch (_: Exception) {}
        val name = prefs.getString(KEY_VICTIM_NAME, "SafeSolo User") ?: "SafeSolo User"
        val hasLat = prefs.contains(KEY_LAST_LAT) && prefs.contains(KEY_LAST_LNG)
        val lat = if (hasLat) prefs.getFloat(KEY_LAST_LAT, Float.NaN).toDouble() else Double.NaN
        val lng = if (hasLat) prefs.getFloat(KEY_LAST_LNG, Float.NaN).toDouble() else Double.NaN
        return Triple(phones, name, Pair(lat, lng))
    }

    fun saveServerConfig(context: Context, backendBaseUrl: String, apiKey: String = "android-app-key-abc") {
        val clean = backendBaseUrl.trim().trimEnd('/')
        if (clean.isEmpty()) return
        context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE).edit().apply {
            putString(KEY_BACKEND_URL, clean)
            if (apiKey.isNotBlank()) putString(KEY_API_KEY, apiKey.trim())
        }.apply()
    }

    fun getServerConfig(context: Context): Pair<String, String> {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val rawUrl = prefs.getString(KEY_BACKEND_URL, "https://safesolo-102342.eastasia.cloudapp.azure.com/api")
            ?: "https://safesolo-102342.eastasia.cloudapp.azure.com/api"
        val url = if (rawUrl.trim().trimEnd('/') == "http://192.168.1.10:4000/api" ||
            rawUrl.trim().trimEnd('/') == "http://127.0.0.1:4000/api") {
            "https://safesolo-102342.eastasia.cloudapp.azure.com/api"
        } else {
            rawUrl
        }
        val key = prefs.getString(KEY_API_KEY, "android-app-key-abc") ?: "android-app-key-abc"
        return Pair(url.trimEnd('/'), key)
    }

    fun saveWatchAuthToken(context: Context, token: String?) {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val clean = token?.trim() ?: ""
        if (clean.isEmpty()) {
            prefs.edit().remove("watch_auth_token").apply()
        } else {
            prefs.edit().putString("watch_auth_token", clean).apply()
        }
    }

    fun getWatchAuthToken(context: Context): String {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val nativeToken = prefs.getString("watch_auth_token", "")?.trim() ?: ""
        if (nativeToken.isNotEmpty()) return nativeToken
        val flutterPrefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        return flutterPrefs.getString("flutter.safesolo_watch_auth_token", "")?.trim() ?: ""
    }
}
