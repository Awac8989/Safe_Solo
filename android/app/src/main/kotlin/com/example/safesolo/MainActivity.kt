package com.example.safesolo

import android.Manifest
import android.app.KeyguardManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.hardware.biometrics.BiometricManager
import android.hardware.biometrics.BiometricPrompt
import android.location.LocationManager
import android.media.RingtoneManager
import android.net.Uri
import android.os.BatteryManager
import android.os.Build
import android.os.Bundle
import android.os.CancellationSignal
import android.os.Handler
import android.os.Looper
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.provider.OpenableColumns
import android.provider.Settings
import android.speech.RecognizerIntent
import android.util.Log
import android.view.InputDevice
import android.view.KeyEvent
import android.view.MotionEvent
import android.view.WindowManager
import android.webkit.MimeTypeMap
import java.io.File
import java.io.FileOutputStream
import java.security.MessageDigest
import java.util.concurrent.Executors
import kotlin.math.abs
import kotlin.math.acos
import kotlin.math.sqrt
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import androidx.wear.tiles.TileService
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.android.RenderMode
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val METHOD_CHANNEL = "com.example.safesolo/watch_native"
    private val EVENT_CHANNEL = "com.example.safesolo/watch_sensors"
    private val CALL_MEDIA_EVENT_CHANNEL = "com.example.safesolo/call_media_stream"
    private val AUTH_METHOD_CHANNEL = "com.example.safesolo/auth_native"
    private val SHARE_METHOD_CHANNEL = "com.example.safesolo/share_native"

    private var sensorManager: SensorManager? = null
    private var heartRateSensor: Sensor? = null
    private var heartBeatSensor: Sensor? = null
    private var stepCounterSensor: Sensor? = null
    private var stepDetectorSensor: Sensor? = null
    private var spo2Sensor: Sensor? = null
    private var offbodySensor: Sensor? = null
    private var accelerometerSensor: Sensor? = null
    private var gyroscopeSensor: Sensor? = null
    private var pressureSensor: Sensor? = null
    private var rotationVectorSensor: Sensor? = null
    private var skinTempSensor: Sensor? = null

    private var sensorEventListener: SensorEventListener? = null
    private var eventSink: EventChannel.EventSink? = null
    private val mainHandler = Handler(Looper.getMainLooper())

    private var batteryReceiver: BroadcastReceiver? = null
    private var isOffWrist = false
    private var lastAccelEmitMs = 0L
    private var lastGyroEmitMs = 0L
    private var lastBaroEmitMs = 0L
    private var lastOrientEmitMs = 0L
    private var lastHeartBeatMs = 0L
    private val rotMatrix = FloatArray(9)
    private val orientAngles = FloatArray(3)

    private var pendingSmsPermissionResult: MethodChannel.Result? = null
    private var pendingCallPermissionResult: MethodChannel.Result? = null
    private var pendingAccountPickerResult: MethodChannel.Result? = null
    private var pendingRingtonePickerResult: MethodChannel.Result? = null
    private var pendingMusicFilePickerResult: MethodChannel.Result? = null
    private var pendingVoiceDictationResult: MethodChannel.Result? = null
    private var pendingDeviceCredentialResult: MethodChannel.Result? = null
    private var authMethodChannel: MethodChannel? = null
    private var alarmMethodChannel: MethodChannel? = null
    private var shareMethodChannel: MethodChannel? = null
    private var pendingAuthMagicLink: Map<String, String>? = null
    private var pendingCheckinAlarmPayload: Map<String, Any?>? = null
    private var pendingEmergencyLaunchPayload: Map<String, Any?>? = null
    private var pendingSharedPayload: Map<String, Any?>? = null
    private val shareCopyExecutor = Executors.newSingleThreadExecutor()

    private val REQ_CODE_PICK_RINGTONE = 2027
    private val REQ_CODE_PICK_MUSIC_FILE = 2028
    private val REQ_CODE_VOICE_DICTATION = 2029
    private val REQ_CODE_DEVICE_CREDENTIAL = 2049
    private val REQ_CODE_CAMERA_STREAM = 1012
    private var pendingCameraFacing: String = "back"
    private var pendingCameraQuality: String? = null
    private var pendingCameraIncludeB64: Boolean = true

    // Nhóm 66: Phím cứng Giảm âm lượng 5 lần liên tiếp trong 2.5s mở màn hình đếm ngược SOS 3s (chống bấm nhầm)
    private val volumeSosTapTimes = ArrayDeque<Long>()
    private var lastHardwareSosEmitMs = 0L

    private fun isHardwareKeySosEnabled(): Boolean {
        return try {
            getSharedPreferences("safesolo_prefs", Context.MODE_PRIVATE)
                .getBoolean("hardware_key_sos_enabled", true)
        } catch (_: Exception) {
            true
        }
    }

    private fun setHardwareKeySosEnabledPref(enabled: Boolean) {
        try {
            getSharedPreferences("safesolo_prefs", Context.MODE_PRIVATE)
                .edit()
                .putBoolean("hardware_key_sos_enabled", enabled)
                .apply()
        } catch (_: Exception) {}
    }

    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        try {
            if (
                event.keyCode == KeyEvent.KEYCODE_VOLUME_DOWN &&
                event.action == KeyEvent.ACTION_DOWN &&
                event.repeatCount == 0 &&
                isHardwareKeySosEnabled()
            ) {
                val now = System.currentTimeMillis()
                if (now - lastHardwareSosEmitMs >= 8000L) {
                    volumeSosTapTimes.addLast(now)
                    while (volumeSosTapTimes.isNotEmpty() && now - volumeSosTapTimes.first() > 2500L) {
                        volumeSosTapTimes.removeFirst()
                    }
                    if (volumeSosTapTimes.size >= 5) {
                        volumeSosTapTimes.clear()
                        lastHardwareSosEmitMs = now
                        try {
                            val vibrator = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                                (getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as? VibratorManager)?.defaultVibrator
                            } else {
                                @Suppress("DEPRECATION")
                                getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
                            }
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                                vibrator?.vibrate(VibrationEffect.createOneShot(80L, VibrationEffect.DEFAULT_AMPLITUDE))
                            } else {
                                @Suppress("DEPRECATION")
                                vibrator?.vibrate(80L)
                            }
                        } catch (_: Exception) {}
                        val payload = mapOf<String, Any?>(
                            "trigger" to "VOLUME_DOWN_5X",
                            "tapCount" to 5,
                            "timestamp" to now
                        )
                        mainHandler.post {
                            try {
                                alarmMethodChannel?.invokeMethod("onHardwareSosKeyTriggered", payload)
                            } catch (_: Exception) {}
                        }
                    }
                }
            }
        } catch (_: Exception) {}
        return super.dispatchKeyEvent(event)
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Không giữ sáng màn hình vĩnh viễn (tiết kiệm pin); chỉ bật khi có SOS thật qua setEmergencyLockScreenMode
        sensorManager = getSystemService(Context.SENSOR_SERVICE) as? SensorManager
        initSensors()
        handleWearLaunchIntent(intent)
        handleAuthDeepLinkIntent(intent)
        handleCheckinAlarmIntent(intent)
        handleIncomingShareIntent(intent)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        val granted = grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED
        if (requestCode == 1002) {
            pendingSmsPermissionResult?.success(granted)
            pendingSmsPermissionResult = null
        } else if (requestCode == 1003) {
            pendingCallPermissionResult?.success(granted)
            pendingCallPermissionResult = null
        } else if (requestCode == REQ_CODE_CAMERA_STREAM && granted) {
            // Nhóm 48: Tự động bật lại Camera HD ngay khi người dùng bấm Cho phép quyền Camera
            FieldCameraStreamer.start(
                this,
                facing = pendingCameraFacing,
                quality = pendingCameraQuality,
                includeBase64 = pendingCameraIncludeB64
            )
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleWearLaunchIntent(intent)
        handleAuthDeepLinkIntent(intent)
        handleCheckinAlarmIntent(intent)
        handleIncomingShareIntent(intent)
    }

    /**
     * Nhóm 50: Bắt Intent ACTION_SEND / ACTION_SEND_MULTIPLE từ TikTok, YouTube,
     * Facebook, Instagram, Chrome hoặc Thư viện ảnh/video (0 KB phình APK).
     */
    private fun handleIncomingShareIntent(incomingIntent: Intent?) {
        if (incomingIntent == null) return
        val action = incomingIntent.action ?: return
        if (action != Intent.ACTION_SEND && action != Intent.ACTION_SEND_MULTIPLE) return
        val mime = incomingIntent.type ?: ""
        val subject = incomingIntent.getStringExtra(Intent.EXTRA_SUBJECT)?.trim() ?: ""
        val extraText = incomingIntent.getStringExtra(Intent.EXTRA_TEXT)?.trim() ?: ""

        if (action == Intent.ACTION_SEND && mime.startsWith("text/")) {
            val urlMatch = Regex("""https?://[^\s<>"'\)\]]+""").find(extraText)
            val extractedUrl = urlMatch?.value?.trimEnd('.', ',', ';') ?: ""
            val payload = mapOf<String, Any?>(
                "kind" to if (extractedUrl.isNotEmpty()) "LINK" else "TEXT",
                "text" to extraText,
                "url" to extractedUrl,
                "subject" to subject,
                "mimeType" to mime,
                "filePaths" to emptyList<String>(),
                "receivedAt" to System.currentTimeMillis()
            )
            deliverIncomingSharePayload(payload)
            return
        }

        if (mime.startsWith("video/") || mime.startsWith("image/")) {
            val uris = mutableListOf<Uri>()
            if (action == Intent.ACTION_SEND) {
                @Suppress("DEPRECATION")
                val singleUri: Uri? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    incomingIntent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
                } else {
                    incomingIntent.getParcelableExtra(Intent.EXTRA_STREAM)
                }
                if (singleUri != null) uris.add(singleUri)
            } else {
                @Suppress("DEPRECATION")
                val multi: ArrayList<Uri>? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    incomingIntent.getParcelableArrayListExtra(Intent.EXTRA_STREAM, Uri::class.java)
                } else {
                    incomingIntent.getParcelableArrayListExtra(Intent.EXTRA_STREAM)
                }
                if (multi != null) uris.addAll(multi.take(3))
            }
            if (uris.isEmpty()) return

            val isVideo = mime.startsWith("video/")
            val defaultExt = if (isVideo) "mp4" else "jpg"
            val maxBytes = 30L * 1024L * 1024L

            shareCopyExecutor.execute {
                try {
                    val outDir = File(cacheDir, "shared_incoming")
                    if (!outDir.exists()) outDir.mkdirs()
                    val cutoff = System.currentTimeMillis() - 6L * 3600L * 1000L
                    outDir.listFiles()?.forEach { f ->
                        if (f.lastModified() < cutoff) runCatching { f.delete() }
                    }

                    val copiedPaths = mutableListOf<String>()
                    for ((idx, uri) in uris.withIndex()) {
                        val ext = resolveExtensionFromUri(uri, mime, defaultExt)
                        val outFile = File(outDir, "share_${System.currentTimeMillis()}_${idx}.$ext")
                        var totalBytes = 0L
                        var exceeded = false
                        contentResolver.openInputStream(uri)?.use { input ->
                            FileOutputStream(outFile).use { output ->
                                val buf = ByteArray(16 * 1024)
                                while (true) {
                                    val read = input.read(buf)
                                    if (read <= 0) break
                                    totalBytes += read
                                    if (totalBytes > maxBytes) {
                                        exceeded = true
                                        break
                                    }
                                    output.write(buf, 0, read)
                                }
                            }
                        }
                        if (exceeded) {
                            runCatching { outFile.delete() }
                        } else if (outFile.exists() && outFile.length() > 0L) {
                            copiedPaths.add(outFile.absolutePath)
                        }
                    }

                    if (copiedPaths.isNotEmpty()) {
                        val payload = mapOf<String, Any?>(
                            "kind" to if (isVideo) "VIDEO" else "IMAGE",
                            "text" to extraText,
                            "url" to "",
                            "subject" to subject,
                            "mimeType" to mime,
                            "filePaths" to copiedPaths,
                            "receivedAt" to System.currentTimeMillis()
                        )
                        deliverIncomingSharePayload(payload)
                    }
                } catch (e: Exception) {
                    Log.w("MainActivity", "handleIncomingShareIntent copy failed: ${e.message}")
                }
            }
        }
    }

    private fun resolveExtensionFromUri(uri: Uri, fallbackMime: String, defaultExt: String): String {
        runCatching {
            contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { c ->
                if (c.moveToFirst()) {
                    val idx = c.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                    if (idx >= 0) {
                        val name = c.getString(idx) ?: ""
                        if (name.contains('.')) {
                            val ext = name.substringAfterLast('.').lowercase().replace(Regex("[^a-z0-9]"), "")
                            if (ext.isNotEmpty() && ext.length <= 6) return ext
                        }
                    }
                }
            }
        }
        val detectedMime = runCatching { contentResolver.getType(uri) }.getOrNull() ?: fallbackMime
        val fromMime = MimeTypeMap.getSingleton().getExtensionFromMimeType(detectedMime)
        return if (!fromMime.isNullOrBlank()) fromMime else defaultExt
    }

    private fun deliverIncomingSharePayload(payload: Map<String, Any?>) {
        pendingSharedPayload = payload
        mainHandler.post {
            runCatching {
                shareMethodChannel?.invokeMethod("onIncomingShare", payload)
            }
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode == REQ_CODE_DEVICE_CREDENTIAL) {
            val cb = pendingDeviceCredentialResult
            pendingDeviceCredentialResult = null
            if (resultCode == android.app.Activity.RESULT_OK) {
                cb?.success(mapOf("authenticated" to true, "method" to "DEVICE_CREDENTIAL"))
            } else {
                cb?.success(mapOf("authenticated" to false, "code" to "CANCELLED"))
            }
            return
        }
        if (requestCode == REQ_CODE_PICK_RINGTONE) {
            val cb = pendingRingtonePickerResult
            pendingRingtonePickerResult = null
            if (resultCode == android.app.Activity.RESULT_OK && data != null) {
                @Suppress("DEPRECATION")
                val pickedUri: Uri? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    data.getParcelableExtra(RingtoneManager.EXTRA_RINGTONE_PICKED_URI, Uri::class.java)
                } else {
                    data.getParcelableExtra(RingtoneManager.EXTRA_RINGTONE_PICKED_URI)
                }
                if (pickedUri != null) {
                    val title = runCatching {
                        RingtoneManager.getRingtone(this, pickedUri)?.getTitle(this)
                    }.getOrNull() ?: "Nhạc chuông đã chọn"
                    cb?.success(mapOf("selected" to true, "uri" to pickedUri.toString(), "title" to title))
                } else {
                    cb?.success(mapOf("selected" to false, "code" to "SILENT_SELECTED"))
                }
            } else {
                cb?.success(mapOf("selected" to false, "code" to "CANCELLED"))
            }
            return
        }
        if (requestCode == REQ_CODE_PICK_MUSIC_FILE) {
            val cb = pendingMusicFilePickerResult
            pendingMusicFilePickerResult = null
            if (resultCode == android.app.Activity.RESULT_OK && data?.data != null) {
                val uri = data.data!!
                try {
                    var displayName = "Nhạc điểm danh của tôi"
                    contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { cursor ->
                        if (cursor.moveToFirst()) {
                            val idx = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                            if (idx >= 0) {
                                val candidate = cursor.getString(idx)?.trim()
                                if (!candidate.isNullOrEmpty()) displayName = candidate
                            }
                        }
                    }
                    val ext = displayName.substringAfterLast('.', "mp3").lowercase().take(8)
                    val destFile = File(filesDir, "safesolo_checkin_custom_music.$ext")
                    filesDir.listFiles { f -> f.name.startsWith("safesolo_checkin_custom_music") && f.name != destFile.name }
                        ?.forEach { runCatching { it.delete() } }
                    contentResolver.openInputStream(uri)?.use { input ->
                        FileOutputStream(destFile).use { output ->
                            input.copyTo(output)
                        }
                    } ?: throw IllegalStateException("Không đọc được file nhạc đã chọn")
                    cb?.success(
                        mapOf(
                            "selected" to true,
                            "uri" to destFile.absolutePath,
                            "title" to displayName
                        )
                    )
                } catch (e: Exception) {
                    cb?.success(mapOf("selected" to false, "code" to "COPY_ERROR", "error" to (e.message ?: "")))
                }
            } else {
                cb?.success(mapOf("selected" to false, "code" to "CANCELLED"))
            }
            return
        }
        if (requestCode == REQ_CODE_VOICE_DICTATION) {
            val cb = pendingVoiceDictationResult
            pendingVoiceDictationResult = null
            if (resultCode == android.app.Activity.RESULT_OK && data != null) {
                val matches = data.getStringArrayListExtra(RecognizerIntent.EXTRA_RESULTS)
                val transcript = matches?.firstOrNull()?.trim() ?: ""
                if (transcript.isNotEmpty()) {
                    cb?.success(mapOf("ok" to true, "text" to transcript))
                } else {
                    cb?.success(mapOf("ok" to false, "code" to "EMPTY_TRANSCRIPT"))
                }
            } else {
                cb?.success(mapOf("ok" to false, "code" to "CANCELLED"))
            }
            return
        }
        if (requestCode == NativeGoogleSignIn.REQ_CODE_PICK_GOOGLE_ACCOUNT) {
            val cb = pendingAccountPickerResult
            pendingAccountPickerResult = null
            if (resultCode == android.app.Activity.RESULT_OK && data != null) {
                val accountName = data.getStringExtra(android.accounts.AccountManager.KEY_ACCOUNT_NAME)?.trim() ?: ""
                if (accountName.isNotEmpty()) {
                    cb?.success(mapOf("selected" to true, "email" to accountName))
                } else {
                    cb?.success(mapOf("selected" to false, "code" to "EMPTY_ACCOUNT"))
                }
            } else {
                cb?.success(mapOf("selected" to false, "code" to "CANCELLED"))
            }
            return
        }
        super.onActivityResult(requestCode, resultCode, data)
    }

    private fun handleAuthDeepLinkIntent(intent: Intent?) {
        val uri = intent?.data ?: return
        if (uri.scheme.equals("safesolo", ignoreCase = true) &&
            uri.host.equals("auth", ignoreCase = true) &&
            (uri.path == "/magic" || uri.path == "/magic/")
        ) {
            val email = uri.getQueryParameter("email")?.trim() ?: ""
            val token = uri.getQueryParameter("token")?.trim() ?: ""
            if (email.isNotEmpty() && token.isNotEmpty()) {
                val payload = mapOf("email" to email, "token" to token)
                pendingAuthMagicLink = payload
                mainHandler.post {
                    try {
                        authMethodChannel?.invokeMethod("onMagicLinkReceived", payload)
                    } catch (_: Exception) {}
                }
            }
        }
    }

    private fun handleCheckinAlarmIntent(intent: Intent?) {
        val action = intent?.getStringExtra("safesolo_checkin_alarm_action") ?: return
        val payloadJson = intent.getStringExtra("safesolo_checkin_alarm_payload") ?: "{}"
        val payload = mapOf(
            "action" to action,
            "payloadJson" to payloadJson,
            "timestamp" to System.currentTimeMillis()
        )
        pendingCheckinAlarmPayload = payload
        mainHandler.post {
            try {
                alarmMethodChannel?.invokeMethod("onCheckinAlarmTriggered", payload)
            } catch (_: Exception) {}
        }
    }

    private fun handleWearLaunchIntent(intent: Intent?) {
        val action = intent?.getStringExtra("safesolo_wear_action") ?: return
        val packet = intent.getStringExtra("safesolo_wear_packet") ?: ""
        WatchNativeBridgeBus.emitToFlutter(
            mapOf(
                "sensorType" to "WEAR_LAUNCH_ACTION",
                "action" to action,
                "payloadJson" to packet,
                "timestamp" to System.currentTimeMillis()
            )
        )
        // Nhóm 29: Chuyển tiếp đáng tin cậy HERO_DISPATCH_ALERT & GUARDIAN_SOS_ALERT qua alarmMethodChannel (hỗ trợ cả cold start!)
        if (action == "HERO_DISPATCH_ALERT" || action == "GUARDIAN_SOS_ALERT") {
            val payload = mapOf(
                "action" to action,
                "payloadJson" to packet,
                "timestamp" to System.currentTimeMillis()
            )
            pendingEmergencyLaunchPayload = payload
            mainHandler.post {
                try {
                    alarmMethodChannel?.invokeMethod("onEmergencyLaunchAction", payload)
                } catch (_: Exception) {}
            }
        }
    }

    override fun getRenderMode(): RenderMode {
        return RenderMode.texture
    }

    private fun initSensors() {
        val sm = sensorManager ?: return

        // 1. Heart Rate (Sensor.TYPE_HEART_RATE = 21)
        heartRateSensor = sm.getDefaultSensor(Sensor.TYPE_HEART_RATE)
        if (heartRateSensor == null) {
            val allSensors = sm.getSensorList(Sensor.TYPE_ALL)
            for (s in allSensors) {
                if (s.type == Sensor.TYPE_HEART_RATE || s.type == 69682 || s.stringType.contains("heart_rate")) {
                    heartRateSensor = s
                    break
                }
            }
        }
        Log.i("MainActivity", "initSensors: heartRateSensor=$heartRateSensor")

        // 2. Step Counter (Sensor.TYPE_STEP_COUNTER = 19) & Detector (18)
        stepCounterSensor = sm.getDefaultSensor(Sensor.TYPE_STEP_COUNTER)
        stepDetectorSensor = sm.getDefaultSensor(Sensor.TYPE_STEP_DETECTOR)

        // 3. SpO2 / Oxygen Saturation
        val allSensors = sm.getSensorList(Sensor.TYPE_ALL)
        for (s in allSensors) {
            val name = s.name.lowercase()
            val stringType = s.stringType.lowercase()
            if (s.type == 65545 || s.type == 38 ||
                name.contains("spo2") || name.contains("oxygen") ||
                name.contains("pulse_ox") || stringType.contains("spo2") ||
                stringType.contains("oxygen") || name.contains("sao2")) {
                spo2Sensor = s
                break
            }
        }

        // 4. Off-body detect (Sensor.TYPE_LOW_LATENCY_OFFBODY_DETECT = 34)
        offbodySensor = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            sm.getDefaultSensor(Sensor.TYPE_LOW_LATENCY_OFFBODY_DETECT)
        } else {
            null
        }

        // 5. Real 3-axis Accelerometer, Gyroscope, Barometer, RotationVector, HeartBeat & SkinTemp
        accelerometerSensor = sm.getDefaultSensor(Sensor.TYPE_ACCELEROMETER)
        gyroscopeSensor = sm.getDefaultSensor(Sensor.TYPE_GYROSCOPE)
        pressureSensor = sm.getDefaultSensor(Sensor.TYPE_PRESSURE)
        rotationVectorSensor = sm.getDefaultSensor(Sensor.TYPE_ROTATION_VECTOR)
        heartBeatSensor = sm.getDefaultSensor(Sensor.TYPE_HEART_BEAT)
        for (s in allSensors) {
            val name = s.name.lowercase()
            val stringType = s.stringType.lowercase()
            if (name.contains("skin_temp") || name.contains("skin temp") ||
                stringType.contains("skin_temp") || s.type == Sensor.TYPE_AMBIENT_TEMPERATURE
            ) {
                skinTempSensor = s
                break
            }
        }
    }

    private fun buildHardwareSensorInventory(): Map<String, Any> {
        val sm = sensorManager
        val allCount = sm?.getSensorList(Sensor.TYPE_ALL)?.size ?: 0
        fun entry(key: String, label: String, s: Sensor?): Map<String, Any> = mapOf(
            "key" to key,
            "label" to label,
            "available" to (s != null),
            "name" to (s?.name ?: "Không khả dụng / ROM hạn chế"),
            "vendor" to (s?.vendor ?: ""),
            "type" to (s?.type ?: -1),
            "maxRange" to (s?.maximumRange?.toDouble() ?: 0.0),
            "minDelayUs" to (s?.minDelay ?: 0)
        )
        return mapOf(
            "deviceModel" to (Build.MODEL ?: "Unknown"),
            "manufacturer" to (Build.MANUFACTURER ?: "Unknown"),
            "sdkInt" to Build.VERSION.SDK_INT,
            "totalSensorsOnDevice" to allCount,
            "sensors" to listOf(
                entry("accelerometer", "Gia tốc kế 3 trục (MEMS)", accelerometerSensor),
                entry("gyroscope", "Con quay hồi chuyển 3 trục", gyroscopeSensor),
                entry("barometer", "Áp kế khí áp (Barometer)", pressureSensor),
                entry("rotationVector", "Cảm biến góc xoay (Pitch/Roll)", rotationVectorSensor),
                entry("heartRate", "Nhịp tim BioActive PPG", heartRateSensor),
                entry("heartBeat", "Nhịp đập Beat-to-Beat (IBI)", heartBeatSensor),
                entry("offBody", "Nhận diện tháo tay (Off-Body)", offbodySensor),
                entry("stepCounter", "Đếm bước chân phần cứng", stepCounterSensor),
                entry("spo2", "Oxy máu SpO2 (Vendor)", spo2Sensor),
                entry("skinTemp", "Nhiệt độ da hồng ngoại", skinTempSensor)
            )
        )
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        // Nhóm 50: Native Cross-App Share Receiver Channel (TikTok, YouTube, FB, IG, Gallery)
        shareMethodChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, SHARE_METHOD_CHANNEL)
        shareMethodChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "consumePendingShare" -> {
                    val payload = pendingSharedPayload
                    pendingSharedPayload = null
                    result.success(payload)
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, METHOD_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getDeviceInfo" -> {
                        val model = Build.MODEL ?: "Unknown"
                        val manufacturer = Build.MANUFACTURER ?: "Unknown"
                        val isWatch = packageManager.hasSystemFeature(PackageManager.FEATURE_WATCH)
                        val isSmR900 = model.contains("SM-R900", ignoreCase = true) ||
                                       model.contains("Watch5", ignoreCase = true)
                        val hardwareDeviceId = buildStableHardwareDeviceId(model, isWatch, isSmR900)
                        if (isWatch || isSmR900) {
                            WatchNativeBridgeBus.saveVitalsSnapshot(
                                context = applicationContext,
                                deviceId = hardwareDeviceId
                            )
                        }
                        val info = mapOf(
                            "model" to model,
                            "manufacturer" to manufacturer,
                            "brand" to (Build.BRAND ?: "Unknown"),
                            "isWatch" to isWatch,
                            "isSmR900" to isSmR900,
                            "hardwareDeviceId" to hardwareDeviceId,
                            "hasHeartRate" to (heartRateSensor != null),
                            "hasStepCounter" to (stepCounterSensor != null),
                            "hasSpO2" to (spo2Sensor != null),
                            "hasOffbody" to (offbodySensor != null),
                            "hasAccelerometer" to (accelerometerSensor != null),
                            "hasTelephony" to EmergencySmsHelper.hasTelephonyFeature(this),
                            "hasSmsPermission" to EmergencySmsHelper.hasSmsPermission(this)
                        )
                        result.success(info)
                    }
                    "getBatteryLevel" -> {
                        result.success(getBatteryLevel())
                    }
                    "requestSensorPermissions" -> {
                        requestPermissionsIfNeeded()
                        result.success(true)
                    }
                    "isOffWrist" -> {
                        result.success(isOffWrist)
                    }
                    "hasSmsPermission" -> {
                        result.success(mapOf(
                            "granted" to EmergencySmsHelper.hasSmsPermission(this),
                            "hasTelephony" to EmergencySmsHelper.hasTelephonyFeature(this)
                        ))
                    }
                    "requestSmsPermission" -> {
                        if (EmergencySmsHelper.hasSmsPermission(this)) {
                            result.success(true)
                        } else {
                            pendingSmsPermissionResult?.success(false)
                            pendingSmsPermissionResult = result
                            ActivityCompat.requestPermissions(this, arrayOf(Manifest.permission.SEND_SMS), 1002)
                        }
                    }
                    "sendDirectSms" -> {
                        val phone = call.argument<String>("phoneNumber") ?: ""
                        val message = call.argument<String>("message") ?: ""
                        val res = EmergencySmsHelper.sendDirectSms(this, phone, message)
                        result.success(res)
                    }
                    "saveEmergencyContactsForBackground" -> {
                        val phones = call.argument<List<String>>("phoneNumbers") ?: emptyList()
                        val victimName = call.argument<String>("victimName")
                        val lat = call.argument<Double>("lat")
                        val lng = call.argument<Double>("lng")
                        WatchNativeBridgeBus.saveEmergencyContacts(this, phones, victimName, lat, lng)
                        result.success(true)
                    }
                    "sendWearMessage" -> {
                        val path = call.argument<String>("path") ?: WearDataLayerHelper.PATH_PACKET
                        val payloadJson = call.argument<String>("payloadJson") ?: "{}"
                        WearDataLayerHelper.sendPacket(this, path, payloadJson) { info ->
                            mainHandler.post { result.success(info) }
                        }
                    }
                    "sendWearHandshake" -> {
                        val payloadJson = call.argument<String>("payloadJson") ?: "{}"
                        WearDataLayerHelper.sendHandshake(this, payloadJson) { info ->
                            mainHandler.post { result.success(info) }
                        }
                    }
                    "getDailyStepsState" -> {
                        result.success(WatchNativeBridgeBus.getDailyStepsState(applicationContext))
                    }
                    "setDailyStepGoal" -> {
                        val goal = call.argument<Int>("goal") ?: 6000
                        WatchNativeBridgeBus.setDailyStepGoal(applicationContext, goal)
                        result.success(true)
                    }
                    "getWearConnectedNodes" -> {
                        WearDataLayerHelper.getConnectedNodes(this) { nodes ->
                            mainHandler.post { result.success(nodes) }
                        }
                    }
                    "isWearOsDevice" -> {
                        val isWatch = packageManager.hasSystemFeature(PackageManager.FEATURE_WATCH)
                        result.success(isWatch)
                    }
                    "syncWatchSnapshotToTile" -> {
                        val heartRate = call.argument<Int>("heartRate")
                        val spO2 = call.argument<Int>("spO2")
                        val battery = call.argument<Int>("battery")
                        val steps = call.argument<Int>("steps")
                        val isOff = call.argument<Boolean>("isOffWrist")
                        val svmG = call.argument<Double>("svmG")
                        val hrvRmssdMs = call.argument<Double>("hrvRmssdMs")
                        val stressScore = call.argument<Int>("stressScore")
                        val skinTempC = call.argument<Double>("skinTempC")
                        val pressureHpa = call.argument<Double>("pressureHpa")
                        val irregularRhythm = call.argument<Boolean>("irregularRhythm")
                        val userName = call.argument<String>("userName")
                        val isPaired = call.argument<Boolean>("isPaired")
                        val nextDeadlineMs = (call.argument<Number>("nextDeadlineMs"))?.toLong()
                        val fusionPhase = call.argument<String>("fusionPhase")
                        val deviceId = call.argument<String>("deviceId")
                        val pairedUserId = call.argument<String>("pairedUserId")

                        WatchNativeBridgeBus.saveVitalsSnapshot(
                            context = applicationContext,
                            heartRate = heartRate,
                            spO2 = spO2,
                            battery = battery,
                            steps = steps,
                            isOffWrist = isOff,
                            svmG = svmG,
                            hrvRmssdMs = hrvRmssdMs,
                            stressScore = stressScore,
                            skinTempC = skinTempC,
                            pressureHpa = pressureHpa,
                            irregularRhythm = irregularRhythm,
                            userName = userName,
                            isPaired = isPaired,
                            nextDeadlineMs = nextDeadlineMs,
                            fusionPhase = fusionPhase,
                            deviceId = deviceId,
                            pairedUserId = pairedUserId
                        )
                        if (deviceId != null) {
                            WearDataLayerHelper.syncVitalsDataItem(
                                context = applicationContext,
                                deviceId = deviceId,
                                heartRate = heartRate ?: 0,
                                spO2 = spO2 ?: 0,
                                battery = battery ?: 0,
                                steps = steps ?: 0,
                                isOffWrist = isOff ?: false,
                                svmG = svmG ?: 1.0,
                                fusionPhase = fusionPhase ?: "IDLE_MONITORING",
                                hrvRmssdMs = hrvRmssdMs ?: 0.0,
                                stressScore = stressScore ?: 0,
                                skinTempC = skinTempC ?: 0.0,
                                pressureHpa = pressureHpa ?: 0.0,
                                irregularRhythm = irregularRhythm ?: false
                            )
                        }
                        try {
                            TileService.getUpdater(applicationContext).requestUpdate(SafeSoloTileService::class.java)
                        } catch (_: Exception) {}
                        result.success(true)
                    }
                    "startWatchBackgroundService" -> {
                        try {
                            val svcIntent = Intent(this, WatchSensorForegroundService::class.java).apply {
                                action = WatchSensorForegroundService.ACTION_START
                            }
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                                startForegroundService(svcIntent)
                            } else {
                                startService(svcIntent)
                            }
                            result.success(true)
                        } catch (e: Exception) {
                            Log.w("MainActivity", "Could not start WatchSensorForegroundService: ${e.message}")
                            result.success(false)
                        }
                    }
                    "stopWatchBackgroundService" -> {
                        try {
                            stopService(Intent(this, WatchSensorForegroundService::class.java))
                            result.success(true)
                        } catch (_: Exception) {
                            result.success(false)
                        }
                    }
                    "startFieldCameraStream" -> {
                        val facing = call.argument<String>("facing") ?: "back"
                        val quality = call.argument<String>("quality")
                        val includeBase64 = call.argument<Boolean>("includeBase64") ?: true
                        if (!FieldCameraStreamer.hasCameraPermission(this)) {
                            pendingCameraFacing = facing
                            pendingCameraQuality = quality
                            pendingCameraIncludeB64 = includeBase64
                            ActivityCompat.requestPermissions(
                                this,
                                arrayOf(Manifest.permission.CAMERA),
                                REQ_CODE_CAMERA_STREAM
                            )
                            result.success(mapOf("started" to false, "code" to "PERMISSION_REQUESTED"))
                        } else {
                            result.success(
                                FieldCameraStreamer.start(
                                    this,
                                    facing = facing,
                                    quality = quality,
                                    includeBase64 = includeBase64
                                )
                            )
                        }
                    }
                    "setFieldCameraQuality" -> {
                        val quality = call.argument<String>("quality") ?: "HD"
                        result.success(FieldCameraStreamer.setQualityPreset(this, quality))
                    }
                    "setFieldCameraTorch" -> {
                        val enabled = call.argument<Boolean>("enabled") ?: false
                        result.success(FieldCameraStreamer.setTorch(enabled))
                    }
                    "setCallKeepScreenOn" -> {
                        val enabled = call.argument<Boolean>("enabled") ?: false
                        runOnUiThread {
                            try {
                                if (enabled) {
                                    window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                                } else {
                                    window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                                }
                            } catch (_: Exception) {}
                        }
                        result.success(true)
                    }
                    "switchFieldCamera" -> {
                        if (!FieldCameraStreamer.hasCameraPermission(this)) {
                            result.success(mapOf("started" to false, "code" to "PERMISSION_DENIED"))
                        } else {
                            result.success(FieldCameraStreamer.switchCamera(this))
                        }
                    }
                    "stopFieldCameraStream" -> {
                        FieldCameraStreamer.stop()
                        result.success(true)
                    }
                    "startVoiceCallEngine" -> {
                        val speakerOn = call.argument<Boolean>("speakerOn") ?: false
                        if (!NativeVoiceCallEngine.hasRecordPermission(this)) {
                            ActivityCompat.requestPermissions(this, arrayOf(Manifest.permission.RECORD_AUDIO), 1004)
                            result.success(mapOf("started" to false, "code" to "PERMISSION_REQUESTED"))
                        } else {
                            result.success(NativeVoiceCallEngine.start(this, speakerOn))
                        }
                    }
                    "stopVoiceCallEngine" -> {
                        NativeVoiceCallEngine.stop(this)
                        result.success(true)
                    }
                    "writeRemoteCallAudio" -> {
                        val pcmBase64 = call.argument<String>("pcmBase64") ?: ""
                        result.success(NativeVoiceCallEngine.writeRemotePcmBase64(pcmBase64))
                    }
                    "setCallMute" -> {
                        val muted = call.argument<Boolean>("muted") ?: false
                        NativeVoiceCallEngine.setMuted(muted)
                        result.success(true)
                    }
                    "setCallSpeaker" -> {
                        val speakerOn = call.argument<Boolean>("speakerOn") ?: false
                        NativeVoiceCallEngine.setSpeaker(this, speakerOn)
                        result.success(true)
                    }
                    "startQrScanner" -> {
                        val torch = call.argument<Boolean>("torch") ?: false
                        if (!NativeQrScanner.hasCameraPermission(this)) {
                            ActivityCompat.requestPermissions(this, arrayOf(Manifest.permission.CAMERA), 1005)
                            result.success(mapOf("started" to false, "code" to "PERMISSION_REQUESTED"))
                        } else {
                            result.success(NativeQrScanner.start(this, torch))
                        }
                    }
                    "stopQrScanner" -> {
                        NativeQrScanner.stop()
                        result.success(true)
                    }
                    "setQrTorch" -> {
                        val enabled = call.argument<Boolean>("enabled") ?: false
                        result.success(NativeQrScanner.setTorch(enabled))
                    }
                    "decodeQrFromImage" -> {
                        val filePath = call.argument<String>("filePath") ?: ""
                        result.success(NativeQrScanner.decodeFromImagePath(filePath))
                    }
                    "captureBlackboxFrame" -> {
                        FieldCameraStreamer.captureSingleJpegBase64(this) { frameB64 ->
                            mainHandler.post { result.success(frameB64) }
                        }
                    }
                    "syncWearServerConfig" -> {
                        val url = call.argument<String>("backendBaseUrl") ?: ""
                        val key = call.argument<String>("apiKey") ?: "android-app-key-abc"
                        val watchAuthToken = call.argument<String>("watchAuthToken")
                        val deviceId = call.argument<String>("deviceId")
                        val userId = call.argument<String>("userId")
                        if (url.isNotBlank()) {
                            WatchNativeBridgeBus.saveServerConfig(applicationContext, url, key)
                            if (!watchAuthToken.isNullOrBlank()) {
                                WatchNativeBridgeBus.saveWatchAuthToken(applicationContext, watchAuthToken)
                                WatchDirectCloudRelay.resetAuthRefreshThrottle()
                            }
                            WearDataLayerHelper.syncServerConfigDataItem(
                                context = applicationContext,
                                backendBaseUrl = url,
                                apiKey = key,
                                watchAuthToken = watchAuthToken,
                                deviceId = deviceId,
                                userId = userId
                            )
                            result.success(true)
                        } else {
                            result.success(false)
                        }
                    }
                    "saveWatchAuthToken" -> {
                        val token = call.argument<String>("token")
                        WatchNativeBridgeBus.saveWatchAuthToken(applicationContext, token)
                        if (!token.isNullOrBlank()) {
                            WatchDirectCloudRelay.resetAuthRefreshThrottle()
                            if (packageManager.hasSystemFeature(PackageManager.FEATURE_WATCH)) {
                                WatchDirectCloudRelay.flushPending(applicationContext)
                            }
                        }
                        result.success(true)
                    }
                    "getWatchAuthToken" -> {
                        result.success(WatchNativeBridgeBus.getWatchAuthToken(applicationContext))
                    }
                    "startBleMeshBroadcast" -> {
                        val victimId = call.argument<String>("victimId") ?: "safesolo_user"
                        val lat = call.argument<Double>("lat") ?: 0.0
                        val lng = call.argument<Double>("lng") ?: 0.0
                        val hr = call.argument<Int>("heartRate") ?: 0
                        val spo2 = call.argument<Int>("spO2") ?: 0
                        val ttl = call.argument<Int>("ttl") ?: 5
                        val incidentCode = call.argument<Int>("incidentCode") ?: 1
                        val fullJson = call.argument<String>("fullPayloadJson") ?: "{}"
                        val res = BleMeshGattManager.startBroadcast(
                            this, victimId, lat, lng, hr, spo2, ttl, incidentCode, fullJson
                        )
                        result.success(res)
                    }
                    "stopBleMeshBroadcast" -> {
                        BleMeshGattManager.stopBroadcast(this)
                        result.success(true)
                    }
                    "getNfcStatus" -> {
                        result.success(NfcHardwareReader.getStatus(this))
                    }
                    "startHardwareNfcScan" -> {
                        val timeoutMs = (call.argument<Number>("timeoutMs"))?.toLong() ?: 20000L
                        result.success(NfcHardwareReader.startReader(this, timeoutMs))
                    }
                    "stopHardwareNfcScan" -> {
                        NfcHardwareReader.stopReader(this)
                        result.success(true)
                    }
                    "getWatchHardwareSensorInventory" -> {
                        result.success(buildHardwareSensorInventory())
                    }
                    "recordWatchVoiceSample" -> {
                        val durationMs = (call.argument<Number>("durationMs"))?.toInt() ?: 4000
                        if (!WatchVoiceCheckHelper.hasRecordPermission(this)) {
                            ActivityCompat.requestPermissions(this, arrayOf(Manifest.permission.RECORD_AUDIO), 1006)
                            result.success(
                                mapOf(
                                    "success" to false,
                                    "code" to "PERMISSION_REQUIRED",
                                    "error" to "Cần cấp quyền Micro để kiểm tra giọng nói BE-FAST.",
                                    "hasVoice" to false
                                )
                            )
                        } else {
                            WatchVoiceCheckHelper.recordAndAnalyze(this, durationMs) { payload ->
                                mainHandler.post { result.success(payload) }
                            }
                        }
                    }
                    "setWatchFallSensitivity" -> {
                        val profile = call.argument<String>("profile") ?: "STANDARD"
                        WatchNativeBridgeBus.saveFallSensitivity(applicationContext, profile)
                        result.success(true)
                    }
                    "syncWatchMedications" -> {
                        val json = call.argument<String>("medicationsJson") ?: "[]"
                        WatchNativeBridgeBus.saveMedicationsJson(applicationContext, json)
                        result.success(true)
                    }
                    "setWatchCprHighRateMode" -> {
                        val enabled = call.argument<Boolean>("enabled") ?: false
                        WatchSensorForegroundService.setCprMode(enabled)
                        result.success(true)
                    }
                    "triggerWatchHapticPattern" -> {
                        val patternName = call.argument<String>("pattern") ?: "cpr_tick"
                        triggerWatchHapticWaveform(patternName)
                        result.success(true)
                    }
                    "getWatchSingleFixLocation" -> {
                        result.success(readSingleWatchLocationMap())
                    }
                    else -> result.notImplemented()
                }
            }

        authMethodChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, AUTH_METHOD_CHANNEL)
        authMethodChannel?.setMethodCallHandler { call, result ->
                when (call.method) {
                    "getDeviceIdentity" -> {
                        val model = Build.MODEL ?: "Android"
                        val manufacturer = Build.MANUFACTURER ?: ""
                        val isWatch = packageManager.hasSystemFeature(PackageManager.FEATURE_WATCH)
                        val isSmR900 = model.contains("SM-R900", ignoreCase = true) ||
                            model.contains("Watch5", ignoreCase = true)
                        val hardwareDeviceId = buildStableHardwareDeviceId(model, isWatch, isSmR900)
                        val displayName = listOf(manufacturer, model)
                            .map { it.trim() }
                            .filter { it.isNotEmpty() }
                            .joinToString(" ")
                        result.success(
                            mapOf(
                                "deviceId" to hardwareDeviceId,
                                "deviceName" to (displayName.ifEmpty { "Thiết bị Android SafeSolo" }),
                                "biometricAvailable" to NativeBiometricAuth.canUseBiometric(this)
                            )
                        )
                    }
                    "authenticateBiometric" -> {
                        val title = call.argument<String>("title") ?: "Mở khóa SafeSolo"
                        val subtitle = call.argument<String>("subtitle")
                            ?: "Dùng vân tay hoặc khuôn mặt để đăng nhập nhanh an toàn"
                        NativeBiometricAuth.authenticate(this, title, subtitle) { payload ->
                            result.success(payload)
                        }
                    }
                    "openGmailApp" -> {
                        result.success(NativeBiometricAuth.openGmailApp(this))
                    }
                    "signInWithGoogle" -> {
                        val webClientId = call.argument<String>("webClientId") ?: ""
                        NativeGoogleSignIn.signInWithCredentialManager(this, webClientId) { payload ->
                            mainHandler.post { result.success(payload) }
                        }
                    }
                    "pickGoogleAccount" -> {
                        pendingAccountPickerResult?.success(mapOf("selected" to false, "code" to "SUPERSEDED"))
                        pendingAccountPickerResult = result
                        val launched = NativeGoogleSignIn.launchGoogleAccountPicker(this)
                        if (!launched) {
                            pendingAccountPickerResult = null
                            result.success(mapOf("selected" to false, "code" to "PICKER_UNAVAILABLE"))
                        }
                    }
                    "consumePendingAuthMagicLink" -> {
                        val payload = pendingAuthMagicLink
                        pendingAuthMagicLink = null
                        result.success(payload)
                    }
                    else -> result.notImplemented()
                }
            }

        // Nhóm 22C + 27 + 44: Native Emergency Alarm, Check-in 3-Tier Alarm, Contextual Clinical TTS & Direct Call
        alarmMethodChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.example.safesolo/alarm_native")
        EmergencyAlarmHelper.setAiTtsEventListener { payload ->
            mainHandler.post {
                try {
                    alarmMethodChannel?.invokeMethod("onAiTtsEvent", payload)
                } catch (_: Exception) {}
            }
        }
        alarmMethodChannel?.setMethodCallHandler { call, result ->
                when (call.method) {
                    "startSiren" -> {
                        val maxVol = call.argument<Boolean>("maxAlarmVolume") ?: true
                        result.success(EmergencyAlarmHelper.startSiren(this, maxVol))
                    }
                    "stopSiren" -> {
                        EmergencyAlarmHelper.stopSiren(this)
                        result.success(true)
                    }
                    "startStrobe" -> {
                        result.success(EmergencyAlarmHelper.startTorchStrobe(this))
                    }
                    "stopStrobe" -> {
                        EmergencyAlarmHelper.stopTorchStrobe(this)
                        result.success(true)
                    }
                    "startBystanderBroadcast" -> {
                        val vi = call.argument<String>("messageVi")
                        val en = call.argument<String>("messageEn")
                        result.success(EmergencyAlarmHelper.startBystanderBroadcast(this, vi, en))
                    }
                    "stopBystanderBroadcast" -> {
                        EmergencyAlarmHelper.stopBystanderBroadcast()
                        result.success(true)
                    }
                    "startRingtone" -> {
                        result.success(EmergencyAlarmHelper.startIncomingCallRingtone(this))
                    }
                    "stopRingtone" -> {
                        EmergencyAlarmHelper.stopIncomingCallRingtone(this)
                        result.success(true)
                    }
                    "setCallRingtone" -> {
                        val uri = call.argument<String>("uri")
                        EmergencyAlarmHelper.setCallRingtoneUri(this, uri)
                        result.success(true)
                    }
                    "getCallRingtone" -> {
                        result.success(EmergencyAlarmHelper.getCallRingtoneUri(this) ?: "")
                    }
                    "setEmergencyLockScreenMode" -> {
                        val enabled = call.argument<Boolean>("enabled") ?: false
                        runOnUiThread {
                            try {
                                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
                                    setShowWhenLocked(enabled)
                                    setTurnScreenOn(enabled)
                                } else {
                                    @Suppress("DEPRECATION")
                                    if (enabled) {
                                        window.addFlags(
                                            WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                                                WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON
                                        )
                                    } else {
                                        window.clearFlags(
                                            WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                                                WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON
                                        )
                                    }
                                }
                                if (enabled) {
                                    window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                                } else {
                                    window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                                }
                            } catch (_: Exception) {}
                        }
                        result.success(true)
                    }
                    "showEmergencyFullScreenNotification" -> {
                        val title = call.argument<String>("title") ?: "🚨 CẢNH BÁO KHẨN CẤP SAFESOLO"
                        val body = call.argument<String>("body") ?: "Có tín hiệu SOS khẩn cấp cần hỗ trợ ngay!"
                        val action = call.argument<String>("action") ?: "GUARDIAN_SOS_ALERT"
                        val payloadJson = call.argument<String>("payloadJson") ?: "{}"
                        EmergencyAlarmHelper.showEmergencyFullScreenNotification(this, title, body, action, payloadJson)
                        result.success(true)
                    }
                    "showHeroDispatchFullScreenAlarm" -> {
                        val title = call.argument<String>("title") ?: "🆘 ĐIỀU PHỐI HIỆP SĨ KHẨN CẤP"
                        val body = call.argument<String>("body") ?: "Có người gặp nạn gần bạn — Mở ngay để nhận ca!"
                        val payloadJson = call.argument<String>("payloadJson") ?: "{}"
                        EmergencyAlarmHelper.showHeroDispatchFullScreenAlarm(this, title, body, payloadJson)
                        result.success(true)
                    }
                    "stopHeroDispatchChime" -> {
                        EmergencyAlarmHelper.stopHeroDispatchChime(this)
                        result.success(true)
                    }
                    "canBypassDnd" -> {
                        result.success(EmergencyAlarmHelper.canBypassDnd(this))
                    }
                    "openDndSettings" -> {
                        result.success(EmergencyAlarmHelper.openDndSettings(this))
                    }
                    "getHardwareKeySosEnabled" -> {
                        result.success(isHardwareKeySosEnabled())
                    }
                    "setHardwareKeySosEnabled" -> {
                        val enabled = call.argument<Boolean>("enabled") ?: true
                        setHardwareKeySosEnabledPref(enabled)
                        result.success(true)
                    }
                    "hasCallPermission" -> {
                        val granted = ContextCompat.checkSelfPermission(
                            this,
                            Manifest.permission.CALL_PHONE
                        ) == PackageManager.PERMISSION_GRANTED
                        result.success(granted)
                    }
                    "requestCallPermission" -> {
                        val granted = ContextCompat.checkSelfPermission(
                            this,
                            Manifest.permission.CALL_PHONE
                        ) == PackageManager.PERMISSION_GRANTED
                        if (granted) {
                            result.success(true)
                        } else {
                            pendingCallPermissionResult?.success(false)
                            pendingCallPermissionResult = result
                            ActivityCompat.requestPermissions(this, arrayOf(Manifest.permission.CALL_PHONE), 1003)
                        }
                    }
                    "placeDirectCall" -> {
                        val phone = (call.argument<String>("phoneNumber") ?: "").replace(Regex("[^0-9+*#]"), "")
                        val directIfAllowed = call.argument<Boolean>("directIfAllowed") ?: false
                        if (phone.isEmpty()) {
                            result.success(mapOf("started" to false, "mode" to "NONE"))
                        } else {
                            val canDirect = directIfAllowed && ContextCompat.checkSelfPermission(
                                this,
                                Manifest.permission.CALL_PHONE
                            ) == PackageManager.PERMISSION_GRANTED
                            val intentAction = if (canDirect) Intent.ACTION_CALL else Intent.ACTION_DIAL
                            val dialIntent = Intent(intentAction, android.net.Uri.parse("tel:$phone")).apply {
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            try {
                                startActivity(dialIntent)
                                result.success(mapOf("started" to true, "mode" to if (canDirect) "DIRECT_CALL" else "DIALER"))
                            } catch (e: Exception) {
                                result.success(mapOf("started" to false, "mode" to "ERROR", "error" to (e.message ?: "")))
                            }
                        }
                    }
                    "scheduleCheckinAlarms" -> {
                        @Suppress("UNCHECKED_CAST")
                        val args = (call.arguments as? Map<String, Any?>) ?: emptyMap()
                        result.success(CheckinAlarmManager.saveAndSchedule(this, args))
                    }
                    "cancelCheckinAlarms" -> {
                        val disableInPrefs = call.argument<Boolean>("disableInPrefs") ?: false
                        CheckinAlarmManager.cancelAllAlarms(this, disableInPrefs)
                        result.success(true)
                    }
                    "previewCheckinSound" -> {
                        val style = call.argument<String>("soundStyle") ?: "GENTLE_CHIME"
                        val uri = call.argument<String>("soundUri")
                        val voicePrompt = call.argument<Boolean>("voicePrompt") ?: false
                        val level = call.argument<Int>("level") ?: 2
                        result.success(
                            EmergencyAlarmHelper.playCheckinReminderSound(
                                context = this,
                                soundStyle = style,
                                customUri = uri,
                                level = level,
                                voicePrompt = voicePrompt,
                                bypassSilent = true,
                                isPreview = true
                            )
                        )
                    }
                    "playCheckinSound" -> {
                        val style = call.argument<String>("soundStyle") ?: "GENTLE_CHIME"
                        val uri = call.argument<String>("soundUri")
                        val voicePrompt = call.argument<Boolean>("voicePrompt") ?: false
                        val bypassSilent = call.argument<Boolean>("bypassSilent") ?: true
                        val level = call.argument<Int>("level") ?: 2
                        result.success(
                            EmergencyAlarmHelper.playCheckinReminderSound(
                                context = this,
                                soundStyle = style,
                                customUri = uri,
                                level = level,
                                voicePrompt = voicePrompt,
                                bypassSilent = bypassSilent,
                                isPreview = false
                            )
                        )
                    }
                    "stopCheckinSound" -> {
                        EmergencyAlarmHelper.stopCheckinReminderSound(this)
                        result.success(true)
                    }
                    "pickCustomMusicFile" -> {
                        pendingMusicFilePickerResult?.success(mapOf("selected" to false, "code" to "SUPERSEDED"))
                        pendingMusicFilePickerResult = result
                        try {
                            val docIntent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                                addCategory(Intent.CATEGORY_OPENABLE)
                                type = "audio/*"
                            }
                            @Suppress("DEPRECATION")
                            startActivityForResult(docIntent, REQ_CODE_PICK_MUSIC_FILE)
                        } catch (e: Exception) {
                            pendingMusicFilePickerResult = null
                            result.success(mapOf("selected" to false, "code" to "PICKER_UNAVAILABLE", "error" to (e.message ?: "")))
                        }
                    }
                    "scheduleTestCheckinAlarm" -> {
                        val delaySeconds = call.argument<Int>("delaySeconds") ?: 10
                        val level = call.argument<Int>("level") ?: 3
                        val existing = CheckinAlarmManager.readConfig(this)
                        val style = call.argument<String>("soundStyle") ?: existing.soundStyle
                        val uri = call.argument<String>("soundUri") ?: existing.soundUri
                        val voicePrompt = call.argument<Boolean>("voicePrompt") ?: existing.voicePrompt
                        val bypassSilent = call.argument<Boolean>("bypassSilent") ?: existing.bypassSilent
                        CheckinAlarmManager.saveAndSchedule(
                            this,
                            mapOf(
                                "enabled" to existing.enabled,
                                "nextDeadlineMs" to existing.nextDeadlineMs,
                                "reminderBeforeMinutes" to existing.reminderBeforeMinutes,
                                "soundStyle" to style,
                                "soundUri" to uri,
                                "voicePrompt" to voicePrompt,
                                "bypassSilent" to bypassSilent,
                                "quietStart" to existing.quietStart,
                                "quietEnd" to existing.quietEnd,
                                "pausedUntilMs" to existing.pausedUntilMs,
                                "slotLabel" to existing.slotLabel,
                                "userId" to existing.userId,
                                "apiBaseUrl" to existing.apiBaseUrl,
                                "authToken" to existing.authToken,
                                "apiKey" to existing.apiKey
                            )
                        )
                        result.success(CheckinAlarmManager.scheduleTestAlarmInSeconds(this, delaySeconds, level))
                    }
                    "pickSystemRingtone" -> {
                        val currentUriStr = call.argument<String>("currentUri")
                        val existingUri = currentUriStr?.takeIf { it.isNotBlank() }?.let {
                            runCatching { Uri.parse(it) }.getOrNull()
                        } ?: RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM)
                        pendingRingtonePickerResult?.success(mapOf("selected" to false, "code" to "SUPERSEDED"))
                        pendingRingtonePickerResult = result
                        try {
                            val pickerIntent = Intent(RingtoneManager.ACTION_RINGTONE_PICKER).apply {
                                putExtra(RingtoneManager.EXTRA_RINGTONE_TYPE, RingtoneManager.TYPE_ALL)
                                putExtra(RingtoneManager.EXTRA_RINGTONE_TITLE, "Chọn nhạc chuông nhắc điểm danh SafeSolo")
                                putExtra(RingtoneManager.EXTRA_RINGTONE_SHOW_SILENT, false)
                                putExtra(RingtoneManager.EXTRA_RINGTONE_SHOW_DEFAULT, true)
                                putExtra(RingtoneManager.EXTRA_RINGTONE_EXISTING_URI, existingUri)
                            }
                            @Suppress("DEPRECATION")
                            startActivityForResult(pickerIntent, REQ_CODE_PICK_RINGTONE)
                        } catch (e: Exception) {
                            pendingRingtonePickerResult = null
                            result.success(mapOf("selected" to false, "code" to "PICKER_UNAVAILABLE", "error" to (e.message ?: "")))
                        }
                    }
                    "consumePendingCheckinAlarm" -> {
                        val payload = pendingCheckinAlarmPayload
                        pendingCheckinAlarmPayload = null
                        result.success(payload)
                    }
                    "consumePendingEmergencyAction" -> {
                        val payload = pendingEmergencyLaunchPayload
                        pendingEmergencyLaunchPayload = null
                        result.success(payload)
                    }
                    "speakAiText" -> {
                        val text = call.argument<String>("text") ?: ""
                        val language = call.argument<String>("language") ?: "vi-VN"
                        val speechRate = (call.argument<Number>("speechRate")?.toFloat()) ?: 0.94f
                        val pitch = (call.argument<Number>("pitch")?.toFloat()) ?: 0.98f
                        val pauseMs = (call.argument<Number>("pauseMs")?.toLong()) ?: 320L
                        val voiceName = call.argument<String>("voiceName")
                        val usageType = call.argument<String>("usageType") ?: "clinical"
                        @Suppress("UNCHECKED_CAST")
                        val chunks = (call.argument<List<*>>("chunks"))?.mapNotNull { it?.toString() }
                        result.success(
                            EmergencyAlarmHelper.speakAiReply(
                                context = this,
                                rawText = text,
                                languageTag = language,
                                speechRate = speechRate,
                                pitch = pitch,
                                pauseMs = pauseMs,
                                voiceName = voiceName,
                                usageType = usageType,
                                preChunkedSegments = chunks
                            )
                        )
                    }
                    "getAvailableAiVoices" -> {
                        val language = call.argument<String>("language") ?: "vi-VN"
                        EmergencyAlarmHelper.getAvailableAiVoices(this, language) { voices ->
                            result.success(voices)
                        }
                    }
                    "stopAiSpeech" -> {
                        EmergencyAlarmHelper.stopAiSpeech()
                        result.success(true)
                    }
                    "startVoiceDictation" -> {
                        val prompt = call.argument<String>("prompt") ?: "Nói câu hỏi cho SoloCare AI..."
                        val language = call.argument<String>("language") ?: "vi-VN"
                        pendingVoiceDictationResult?.success(mapOf("ok" to false, "code" to "SUPERSEDED"))
                        pendingVoiceDictationResult = result
                        try {
                            val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
                                putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                                putExtra(RecognizerIntent.EXTRA_LANGUAGE, language)
                                putExtra(RecognizerIntent.EXTRA_LANGUAGE_PREFERENCE, language)
                                putExtra(RecognizerIntent.EXTRA_PROMPT, prompt)
                                putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 1)
                            }
                            @Suppress("DEPRECATION")
                            startActivityForResult(intent, REQ_CODE_VOICE_DICTATION)
                        } catch (e: Exception) {
                            pendingVoiceDictationResult = null
                            result.success(
                                mapOf(
                                    "ok" to false,
                                    "code" to "UNAVAILABLE",
                                    "error" to (e.message ?: "Thiết bị không hỗ trợ nhận diện giọng nói")
                                )
                            )
                        }
                    }
                    "canAuthenticateDeviceOwner" -> {
                        val km = getSystemService(Context.KEYGUARD_SERVICE) as? KeyguardManager
                        val secured = km?.isDeviceSecure == true
                        result.success(secured)
                    }
                    "authenticateDeviceOwner" -> {
                        val title = call.argument<String>("title") ?: "Xác minh chủ máy SafeSolo"
                        val subtitle = call.argument<String>("subtitle")
                            ?: "Dùng vân tay, khuôn mặt hoặc mật khẩu màn hình để mở khóa & đặt lại PIN"
                        val km = getSystemService(Context.KEYGUARD_SERVICE) as? KeyguardManager
                        if (km == null || !km.isDeviceSecure) {
                            result.success(
                                mapOf(
                                    "authenticated" to false,
                                    "code" to "NO_DEVICE_LOCK",
                                    "error" to "Điện thoại chưa bật khóa màn hình / vân tay. Vui lòng dùng mã OTP Gmail để khôi phục."
                                )
                            )
                        } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                            var replied = false
                            fun replyOnce(payload: Map<String, Any>) {
                                if (replied) return
                                replied = true
                                runOnUiThread {
                                    runCatching { result.success(payload) }
                                }
                            }
                            try {
                                val prompt = BiometricPrompt.Builder(this)
                                    .setTitle(title)
                                    .setSubtitle(subtitle)
                                    .setAllowedAuthenticators(
                                        BiometricManager.Authenticators.BIOMETRIC_STRONG or
                                            BiometricManager.Authenticators.BIOMETRIC_WEAK or
                                            BiometricManager.Authenticators.DEVICE_CREDENTIAL
                                    )
                                    .build()
                                prompt.authenticate(
                                    CancellationSignal(),
                                    mainExecutor,
                                    object : BiometricPrompt.AuthenticationCallback() {
                                        override fun onAuthenticationSucceeded(authResult: BiometricPrompt.AuthenticationResult?) {
                                            replyOnce(mapOf("authenticated" to true, "method" to "BIOMETRIC_OR_DEVICE_LOCK"))
                                        }

                                        override fun onAuthenticationError(errorCode: Int, errString: CharSequence?) {
                                            replyOnce(
                                                mapOf(
                                                    "authenticated" to false,
                                                    "code" to "AUTH_ERROR_$errorCode",
                                                    "error" to (errString?.toString() ?: "Đã hủy xác thực")
                                                )
                                            )
                                        }
                                    }
                                )
                            } catch (e: Exception) {
                                replyOnce(
                                    mapOf(
                                        "authenticated" to false,
                                        "code" to "PROMPT_FAILED",
                                        "error" to (e.message ?: "Không mở được xác thực vân tay")
                                    )
                                )
                            }
                        } else {
                            pendingDeviceCredentialResult?.success(mapOf("authenticated" to false, "code" to "SUPERSEDED"))
                            pendingDeviceCredentialResult = result
                            try {
                                @Suppress("DEPRECATION")
                                val intent = km.createConfirmDeviceCredentialIntent(title, subtitle)
                                if (intent != null) {
                                    @Suppress("DEPRECATION")
                                    startActivityForResult(intent, REQ_CODE_DEVICE_CREDENTIAL)
                                } else {
                                    pendingDeviceCredentialResult = null
                                    result.success(mapOf("authenticated" to false, "code" to "NO_DEVICE_LOCK"))
                                }
                            } catch (e: Exception) {
                                pendingDeviceCredentialResult = null
                                result.success(
                                    mapOf(
                                        "authenticated" to false,
                                        "code" to "UNAVAILABLE",
                                        "error" to (e.message ?: "Không mở được xác thực thiết bị")
                                    )
                                )
                            }
                        }
                    }
                    else -> result.notImplemented()
                }
            }

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, EVENT_CHANNEL)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    eventSink = events
                    WatchNativeBridgeBus.attachEventSink(events)
                    startSensorListening()
                }

                override fun onCancel(arguments: Any?) {
                    stopSensorListening()
                    WatchNativeBridgeBus.attachEventSink(null)
                    eventSink = null
                }
            })

        // Nhóm 48: Kênh EventChannel tách riêng cho luồng Video/Audio SafeCall (chống mất luồng khi sensor/NFC hủy)
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, CALL_MEDIA_EVENT_CHANNEL)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    WatchNativeBridgeBus.attachCallMediaSink(events)
                }

                override fun onCancel(arguments: Any?) {
                    WatchNativeBridgeBus.attachCallMediaSink(null)
                }
            })
    }

    private fun buildStableHardwareDeviceId(model: String, isWatch: Boolean, isSmR900: Boolean): String {
        val rawAndroidId = try {
            Settings.Secure.getString(contentResolver, Settings.Secure.ANDROID_ID) ?: "safesolo"
        } catch (_: Exception) {
            "safesolo"
        }
        val hash6 = try {
            val digest = MessageDigest.getInstance("SHA-256").digest(rawAndroidId.toByteArray(Charsets.UTF_8))
            digest.take(3).joinToString("") { "%02x".format(it) }
        } catch (_: Exception) {
            rawAndroidId.takeLast(6).lowercase()
        }
        val modelSlug = model.lowercase().replace(Regex("[^a-z0-9]+"), "_").trim('_')
        return if (isWatch || isSmR900) {
            if (isSmR900) "watch_r900_$hash6" else "watch_${modelSlug}_$hash6"
        } else {
            "phone_${modelSlug}_$hash6"
        }
    }

    private fun getBatteryLevel(): Int {
        val ifilter = IntentFilter(Intent.ACTION_BATTERY_CHANGED)
        val batteryStatus: Intent? = registerReceiver(null, ifilter)
        val level: Int = batteryStatus?.getIntExtra(BatteryManager.EXTRA_LEVEL, -1) ?: -1
        val scale: Int = batteryStatus?.getIntExtra(BatteryManager.EXTRA_SCALE, -1) ?: -1
        return if (level >= 0 && scale > 0) {
            ((level / scale.toFloat()) * 100).toInt()
        } else {
            -1
        }
    }

    private fun requestPermissionsIfNeeded() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            val permissions = mutableListOf<String>()
            val candidates = arrayOf(
                Manifest.permission.BODY_SENSORS,
                "android.permission.BODY_SENSORS_BACKGROUND",
                "android.permission.health.READ_HEART_RATE",
                "android.permission.health.READ_STEPS",
                "android.permission.health.READ_OXYGEN_SATURATION",
                "com.samsung.permission.SSENSOR"
            )
            for (p in candidates) {
                try {
                    if (ContextCompat.checkSelfPermission(this, p) != PackageManager.PERMISSION_GRANTED) {
                        permissions.add(p)
                    }
                } catch (_: Exception) {}
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                if (ContextCompat.checkSelfPermission(this, Manifest.permission.ACTIVITY_RECOGNITION)
                    != PackageManager.PERMISSION_GRANTED) {
                    permissions.add(Manifest.permission.ACTIVITY_RECOGNITION)
                }
            }
            if (permissions.isNotEmpty()) {
                Log.i("MainActivity", "Requesting permissions: $permissions")
                ActivityCompat.requestPermissions(this, permissions.toTypedArray(), 1001)
            }
        }
    }

    private fun startSensorListening() {
        val sm = sensorManager ?: return
        val bat = getBatteryLevel()
        if (bat >= 0) {
            sendEvent(mapOf(
                "sensorType" to "BATTERY",
                "level" to bat,
                "timestamp" to System.currentTimeMillis()
            ))
        }

        batteryReceiver = object : BroadcastReceiver() {
            override fun onReceive(context: Context?, intent: Intent?) {
                intent?.let {
                    val level = it.getIntExtra(BatteryManager.EXTRA_LEVEL, -1)
                    val scale = it.getIntExtra(BatteryManager.EXTRA_SCALE, -1)
                    if (level >= 0 && scale > 0) {
                        val pct = ((level / scale.toFloat()) * 100).toInt()
                        sendEvent(mapOf(
                            "sensorType" to "BATTERY",
                            "level" to pct,
                            "timestamp" to System.currentTimeMillis()
                        ))
                    }
                }
            }
        }
        try {
            registerReceiver(batteryReceiver, IntentFilter(Intent.ACTION_BATTERY_CHANGED))
        } catch (_: Exception) {}

        // Nhóm 46 Fix: Chỉ đăng ký luồng cảm biến Wear OS trên thiết bị đồng hồ thật; trên điện thoại
        // không đăng ký 10+ sensor cổ tay gây tốn pin & rò rỉ dữ liệu vào FallFusionEngine.
        val isWatch = packageManager.hasSystemFeature(PackageManager.FEATURE_WATCH)
        if (!isWatch) {
            Log.i("MainActivity", "Phone device detected; skipping Watch hardware sensor EventChannel pipeline")
            return
        }
        if (WatchSensorForegroundService.isRunning) {
            Log.i("MainActivity", "WatchSensorForegroundService active; reusing single sensor pipeline")
            return
        }

        sensorEventListener = object : SensorEventListener {
            override fun onSensorChanged(event: SensorEvent?) {
                event ?: return
                val now = System.currentTimeMillis()

                when (event.sensor.type) {
                    Sensor.TYPE_HEART_RATE -> {
                        val bpm = event.values[0].toInt()
                        if (bpm > 0) {
                            WatchNativeBridgeBus.saveVitalsSnapshot(context = applicationContext, heartRate = bpm)
                            sendEvent(mapOf(
                                "sensorType" to "HEART_RATE",
                                "value" to bpm,
                                "accuracy" to event.accuracy,
                                "timestamp" to now
                            ))
                        }
                    }
                    Sensor.TYPE_STEP_COUNTER -> {
                        val raw = event.values[0].toInt()
                        val daily = WatchNativeBridgeBus.recordHardwareStepCounter(applicationContext, raw)
                        sendEvent(mapOf(
                            "sensorType" to "STEP_COUNTER",
                            "value" to daily,
                            "rawValue" to raw,
                            "accuracy" to event.accuracy,
                            "timestamp" to now
                        ))
                    }
                    Sensor.TYPE_STEP_DETECTOR -> {
                        sendEvent(mapOf(
                            "sensorType" to "STEP_DETECTOR",
                            "value" to 1,
                            "timestamp" to now
                        ))
                    }
                    Sensor.TYPE_ACCELEROMETER -> {
                        val axG = event.values[0] / 9.80665
                        val ayG = event.values[1] / 9.80665
                        val azG = event.values[2] / 9.80665
                        val svmG = sqrt(axG * axG + ayG * ayG + azG * azG)
                        val safeSvm = if (svmG > 0.001) svmG else 0.001
                        val tiltDeg = acos((abs(azG) / safeSvm).coerceIn(0.0, 1.0)) * (180.0 / Math.PI)
                        if (svmG >= 2.1 || (now - lastAccelEmitMs >= 80)) {
                            lastAccelEmitMs = now
                            sendEvent(mapOf(
                                "sensorType" to "ACCELEROMETER",
                                "axG" to axG,
                                "ayG" to ayG,
                                "azG" to azG,
                                "svmG" to svmG,
                                "tiltAngle" to tiltDeg,
                                "timestamp" to now
                            ))
                        }
                    }
                    Sensor.TYPE_GYROSCOPE -> {
                        val gx = event.values[0].toDouble()
                        val gy = event.values[1].toDouble()
                        val gz = event.values[2].toDouble()
                        val omegaDeg = sqrt(gx * gx + gy * gy + gz * gz) * (180.0 / Math.PI)
                        if (omegaDeg >= 140.0 || (now - lastGyroEmitMs >= 100)) {
                            lastGyroEmitMs = now
                            sendEvent(mapOf(
                                "sensorType" to "GYROSCOPE",
                                "gxRad" to gx,
                                "gyRad" to gy,
                                "gzRad" to gz,
                                "omegaDegPerSec" to omegaDeg,
                                "timestamp" to now
                            ))
                        }
                    }
                    Sensor.TYPE_PRESSURE -> {
                        val hpa = event.values[0].toDouble()
                        if (hpa in 300.0..1200.0 && (now - lastBaroEmitMs >= 250)) {
                            lastBaroEmitMs = now
                            val altM = SensorManager.getAltitude(
                                SensorManager.PRESSURE_STANDARD_ATMOSPHERE,
                                hpa.toFloat()
                            ).toDouble()
                            WatchNativeBridgeBus.saveVitalsSnapshot(
                                context = applicationContext,
                                pressureHpa = hpa
                            )
                            sendEvent(mapOf(
                                "sensorType" to "BAROMETER",
                                "pressureHpa" to hpa,
                                "altitudeMeters" to altM,
                                "timestamp" to now
                            ))
                        }
                    }
                    Sensor.TYPE_ROTATION_VECTOR -> {
                        if (now - lastOrientEmitMs >= 100) {
                            lastOrientEmitMs = now
                            try {
                                SensorManager.getRotationMatrixFromVector(rotMatrix, event.values)
                                SensorManager.getOrientation(rotMatrix, orientAngles)
                                val yaw = Math.toDegrees(orientAngles[0].toDouble())
                                val pitch = Math.toDegrees(orientAngles[1].toDouble())
                                val roll = Math.toDegrees(orientAngles[2].toDouble())
                                sendEvent(mapOf(
                                    "sensorType" to "ORIENTATION",
                                    "pitchDeg" to pitch,
                                    "rollDeg" to roll,
                                    "yawDeg" to yaw,
                                    "timestamp" to now
                                ))
                            } catch (_: Exception) {}
                        }
                    }
                    Sensor.TYPE_HEART_BEAT -> {
                        val conf = if (event.values.isNotEmpty()) event.values[0] else 0f
                        if (conf > 0.3f && !isOffWrist) {
                            if (lastHeartBeatMs > 0L) {
                                val ibiMs = now - lastHeartBeatMs
                                if (ibiMs in 300L..1800L) {
                                    sendEvent(mapOf(
                                        "sensorType" to "HEART_BEAT",
                                        "ibiMs" to ibiMs.toInt(),
                                        "confidence" to conf.toDouble(),
                                        "timestamp" to now
                                    ))
                                }
                            }
                            lastHeartBeatMs = now
                        }
                    }
                    else -> {
                        if (spo2Sensor != null && event.sensor == spo2Sensor) {
                            val spo2Val = event.values[0].toInt()
                            if (spo2Val > 0) {
                                WatchNativeBridgeBus.saveVitalsSnapshot(context = applicationContext, spO2 = spo2Val)
                            }
                            sendEvent(mapOf(
                                "sensorType" to "SPO2",
                                "value" to spo2Val,
                                "accuracy" to event.accuracy,
                                "timestamp" to now
                            ))
                        } else if (offbodySensor != null && event.sensor == offbodySensor) {
                            isOffWrist = (event.values[0] == 0f)
                            WatchNativeBridgeBus.saveVitalsSnapshot(context = applicationContext, isOffWrist = isOffWrist)
                            sendEvent(mapOf(
                                "sensorType" to "OFFBODY",
                                "isOffWrist" to isOffWrist,
                                "timestamp" to now
                            ))
                        } else if (skinTempSensor != null && event.sensor == skinTempSensor) {
                            val temp = event.values[0].toDouble()
                            if (temp in 24.0..44.0 && !isOffWrist) {
                                WatchNativeBridgeBus.saveVitalsSnapshot(context = applicationContext, skinTempC = temp)
                                sendEvent(mapOf(
                                    "sensorType" to "SKIN_TEMP",
                                    "tempC" to ((temp * 10).toInt() / 10.0),
                                    "timestamp" to now
                                ))
                            }
                        }
                    }
                }
            }

            override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {
                if (sensor?.type == Sensor.TYPE_HEART_RATE) {
                    sendEvent(mapOf(
                        "sensorType" to "HEART_RATE_ACCURACY",
                        "accuracy" to accuracy,
                        "timestamp" to System.currentTimeMillis()
                    ))
                }
            }
        }

        val hrList = sm.getSensorList(Sensor.TYPE_HEART_RATE)
        for (s in hrList) {
            val period = if (s.minDelay > 0) s.minDelay else 1000000
            val reg1 = sm.registerListener(sensorEventListener, s, period)
            if (!reg1) {
                sm.registerListener(sensorEventListener, s, SensorManager.SENSOR_DELAY_NORMAL)
            }
        }
        if (hrList.isEmpty()) {
            heartRateSensor?.let {
                sm.registerListener(sensorEventListener, it, SensorManager.SENSOR_DELAY_NORMAL)
            }
        }
        stepCounterSensor?.let {
            sm.registerListener(sensorEventListener, it, SensorManager.SENSOR_DELAY_NORMAL)
        }
        stepDetectorSensor?.let {
            sm.registerListener(sensorEventListener, it, SensorManager.SENSOR_DELAY_NORMAL)
        }
        spo2Sensor?.let {
            sm.registerListener(sensorEventListener, it, SensorManager.SENSOR_DELAY_NORMAL)
        }
        offbodySensor?.let {
            sm.registerListener(sensorEventListener, it, SensorManager.SENSOR_DELAY_NORMAL)
        }
        accelerometerSensor?.let {
            sm.registerListener(sensorEventListener, it, SensorManager.SENSOR_DELAY_UI)
        }
        gyroscopeSensor?.let {
            sm.registerListener(sensorEventListener, it, SensorManager.SENSOR_DELAY_UI)
        }
        pressureSensor?.let {
            sm.registerListener(sensorEventListener, it, SensorManager.SENSOR_DELAY_NORMAL)
        }
        rotationVectorSensor?.let {
            sm.registerListener(sensorEventListener, it, SensorManager.SENSOR_DELAY_NORMAL)
        }
        heartBeatSensor?.let {
            sm.registerListener(sensorEventListener, it, SensorManager.SENSOR_DELAY_NORMAL)
        }
        skinTempSensor?.let {
            sm.registerListener(sensorEventListener, it, SensorManager.SENSOR_DELAY_NORMAL)
        }
    }

    private fun stopSensorListening() {
        sensorEventListener?.let {
            sensorManager?.unregisterListener(it)
        }
        sensorEventListener = null

        batteryReceiver?.let {
            try {
                unregisterReceiver(it)
            } catch (_: Exception) {}
        }
        batteryReceiver = null
    }

    override fun onGenericMotionEvent(event: MotionEvent?): Boolean {
        if (event != null &&
            event.action == MotionEvent.ACTION_SCROLL &&
            event.isFromSource(InputDevice.SOURCE_ROTARY_ENCODER)
        ) {
            val delta = -event.getAxisValue(MotionEvent.AXIS_SCROLL)
            if (delta != 0f) {
                WatchNativeBridgeBus.emitToFlutter(
                    mapOf(
                        "sensorType" to "ROTARY_SCROLL",
                        "delta" to delta.toDouble(),
                        "timestamp" to System.currentTimeMillis()
                    )
                )
                return true
            }
        }
        return super.onGenericMotionEvent(event)
    }

    private fun triggerWatchHapticWaveform(patternName: String) {
        try {
            val timings: LongArray = when (patternName) {
                "cpr_tick" -> longArrayOf(0, 28)
                "cpr_breathe" -> longArrayOf(0, 120, 90, 120)
                "covert_ack" -> longArrayOf(0, 30)
                "checkin_l1" -> longArrayOf(0, 120, 100, 120)
                "checkin_l3_alarm" -> longArrayOf(0, 350, 120, 350, 120, 450)
                "hero_dispatch" -> longArrayOf(0, 220, 90, 220, 90, 320)
                "hero_arriving" -> longArrayOf(0, 80, 60, 80, 60, 180)
                "disaster_alert" -> longArrayOf(0, 300, 120, 300, 120, 300)
                else -> longArrayOf(0, 80)
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                val vm = getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as? VibratorManager
                vm?.defaultVibrator?.vibrate(VibrationEffect.createWaveform(timings, -1))
            } else {
                @Suppress("DEPRECATION")
                val v = getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    v?.vibrate(VibrationEffect.createWaveform(timings, -1))
                } else {
                    @Suppress("DEPRECATION")
                    v?.vibrate(timings.lastOrNull() ?: 80L)
                }
            }
        } catch (_: Exception) {}
    }

    private fun readSingleWatchLocationMap(): Map<String, Any>? {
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
            val best = candidates.maxByOrNull { it.time } ?: return null
            if (best.latitude == 0.0 && best.longitude == 0.0) return null
            mapOf(
                "lat" to best.latitude,
                "lng" to best.longitude,
                "accuracy" to best.accuracy.toDouble(),
                "timestamp" to best.time
            )
        } catch (_: Exception) {
            null
        }
    }

    private fun sendEvent(data: Map<String, Any>) {
        mainHandler.post {
            eventSink?.success(data)
        }
    }

    override fun onPause() {
        NfcHardwareReader.stopReader(this)
        NativeQrScanner.stop()
        super.onPause()
    }

    override fun onDestroy() {
        EmergencyAlarmHelper.stopSiren(this)
        EmergencyAlarmHelper.stopTorchStrobe(this)
        EmergencyAlarmHelper.stopBystanderBroadcast()
        EmergencyAlarmHelper.stopAiSpeech()
        EmergencyAlarmHelper.setAiTtsEventListener(null)
        EmergencyAlarmHelper.stopIncomingCallRingtone(this)
        BleMeshGattManager.stopBroadcast(this)
        NfcHardwareReader.stopReader(this)
        NativeQrScanner.stop()
        FieldCameraStreamer.stop()
        NativeVoiceCallEngine.stop(this)
        stopSensorListening()
        super.onDestroy()
    }
}
