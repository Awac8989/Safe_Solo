package com.example.safesolo

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraManager
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioTrack
import android.media.MediaPlayer
import android.media.Ringtone
import android.media.RingtoneManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.provider.Settings
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import android.speech.tts.Voice
import android.util.Log
import androidx.core.app.NotificationCompat
import java.io.File
import java.util.Locale
import kotlin.concurrent.thread
import kotlin.math.PI
import kotlin.math.sin

/**
 * Nhóm 22C: Bộ điều khiển báo động phần cứng 100% thật trên Android (không phụ thuộc file MP3):
 * 1. Còi hú cứu hộ 2 tần số 880Hz <-> 1320Hz phát qua kênh STREAM_ALARM (vượt chế độ tắt tiếng media)
 * 2. Đèn Flash LED sau nháy tín hiệu SOS Morse (... --- ...) qua CameraManager.setTorchMode
 * 3. Loa phát thanh cứu hộ song ngữ Việt - Anh qua Android TextToSpeech
 * 4. Chuông cuộc gọi thật (RingtoneManager.TYPE_RINGTONE) cho SafeCall
 * 5. Full-Screen Intent Notification đánh thức màn hình khi có sự cố khẩn cấp (Android 10-15 BAL safe)
 */
object EmergencyAlarmHelper {
    private const val TAG = "EmergencyAlarmHelper"
    private const val GOOGLE_TTS_ENGINE = "com.google.android.tts"
    private const val FULLSCREEN_CHANNEL_ID = "safesolo_emergency_fullscreen_v66"
    private const val HERO_DISPATCH_CHANNEL_ID = "safesolo_hero_dispatch_alarm_v66"
    private const val CHECKIN_GENTLE_CHANNEL_ID = "safesolo_checkin_gentle_v27"
    private const val CHECKIN_ALARM_CHANNEL_ID = "safesolo_checkin_alarm_v27"
    const val NOTIF_ID_CHECKIN = 9270
    const val NOTIF_ID_HERO_DISPATCH = 9290

    @Volatile
    private var isSirenRunning = false
    @Volatile
    private var isStrobeRunning = false
    @Volatile
    private var isBystanderSpeaking = false
    @Volatile
    private var isCheckinChimeRunning = false
    @Volatile
    private var isHeroDispatchChimeRunning = false
    @Volatile
    private var aiSpeechSessionSeq: Long = 0L
    @Volatile
    private var activeAiTotalChunks: Int = 0
    @Volatile
    private var cheerfulSessionSeq: Long = -1L
    private var cheerfulSegments: List<String> = emptyList()
    private var cheerfulBaseRate: Float = 1.01f
    private var cheerfulBasePitch: Float = 1.12f
    private var cheerfulPauseMs: Long = 190L
    @Volatile
    private var aiAudioFocusRequest: AudioFocusRequest? = null
    @Volatile
    private var aiAudioManagerRef: AudioManager? = null
    private var aiTtsEventListener: ((Map<String, Any?>) -> Unit)? = null
    private var aiUtteranceListenerAttached = false
    @Volatile
    private var ttsEnginePackage: String? = null

    private var sirenThread: Thread? = null
    private var strobeThread: Thread? = null
    private var checkinChimeThread: Thread? = null
    private var heroDispatchChimeThread: Thread? = null
    private var audioTrack: AudioTrack? = null
    private var previousAlarmVolume: Int = -1
    private var previousCheckinAlarmVolume: Int = -1
    private var activeRingtone: Ringtone? = null
    private var activeCallRingtonePlayer: MediaPlayer? = null
    private var checkinMediaPlayer: MediaPlayer? = null
    private var checkinRingtone: Ringtone? = null
    private const val RINGTONE_PREFS_NAME = "safesolo_ringtone_prefs_v49"
    private const val KEY_CALL_RINGTONE_URI = "call_ringtone_uri"

    fun resolveBuiltinRawUri(context: Context, rawUri: String?): Uri? {
        val clean = rawUri?.trim().orEmpty()
        if (!clean.startsWith("builtin://")) return null
        val resName = clean.removePrefix("builtin://").trim().lowercase(Locale.US)
        if (resName.isEmpty() || !resName.matches(Regex("^[a-z0-9_]+$"))) return null
        val resId = when (resName) {
            "ringtone_jazz_brunch", "jazz_brunch" -> R.raw.ringtone_jazz_brunch
            "ringtone_jazz_lounge", "jazz_lounge" -> R.raw.ringtone_jazz_lounge
            "ringtone_jazz_bossa", "jazz_bossa" -> R.raw.ringtone_jazz_bossa
            "ringtone_jazz_heliotrope", "jazz_heliotrope" -> R.raw.ringtone_jazz_heliotrope
            "ringtone_classic_clair_de_lune", "classic_clair_de_lune" -> R.raw.ringtone_classic_clair_de_lune
            "ringtone_classic_nocturne", "classic_nocturne" -> R.raw.ringtone_classic_nocturne
            "ringtone_classic_gymnopedie", "classic_gymnopedie" -> R.raw.ringtone_classic_gymnopedie
            "ringtone_classic_fur_elise", "classic_fur_elise" -> R.raw.ringtone_classic_fur_elise
            else -> context.resources.getIdentifier(resName, "raw", context.packageName)
        }
        if (resId == 0) return null
        return Uri.parse("android.resource://${context.packageName}/$resId")
    }

    fun setCallRingtoneUri(context: Context, uri: String?) {
        val prefs = context.applicationContext.getSharedPreferences(RINGTONE_PREFS_NAME, Context.MODE_PRIVATE)
        val clean = uri?.trim().orEmpty()
        if (clean.isEmpty()) {
            prefs.edit().remove(KEY_CALL_RINGTONE_URI).apply()
        } else {
            prefs.edit().putString(KEY_CALL_RINGTONE_URI, clean).apply()
        }
    }

    fun getCallRingtoneUri(context: Context): String? {
        val prefs = context.applicationContext.getSharedPreferences(RINGTONE_PREFS_NAME, Context.MODE_PRIVATE)
        return prefs.getString(KEY_CALL_RINGTONE_URI, null)?.takeIf { it.isNotBlank() }
    }
    private var checkinStopRunnable: Runnable? = null
    private var checkinFadeRunnable: Runnable? = null
    private var tts: TextToSpeech? = null
    private var ttsReady = false
    private val mainHandler = Handler(Looper.getMainLooper())
    private var bystanderRunnable: Runnable? = null

    fun startSiren(context: Context, maxAlarmVolume: Boolean = true): Boolean {
        if (isSirenRunning) return true
        val appCtx = context.applicationContext
        isSirenRunning = true

        try {
            val am = appCtx.getSystemService(Context.AUDIO_SERVICE) as? AudioManager
            if (am != null && maxAlarmVolume) {
                previousAlarmVolume = am.getStreamVolume(AudioManager.STREAM_ALARM)
                val maxVol = am.getStreamMaxVolume(AudioManager.STREAM_ALARM)
                am.setStreamVolume(AudioManager.STREAM_ALARM, maxVol, 0)
            }
        } catch (e: Exception) {
            Log.w(TAG, "Could not raise alarm volume: ${e.message}")
        }

        startContinuousVibration(appCtx)

        sirenThread = thread(start = true, name = "SafeSoloSirenThread") {
            val sampleRate = 22050
            val chunkSamples = sampleRate / 10 // 100ms chunks
            val buffer = ShortArray(chunkSamples)
            var phase = 0.0
            var step = 0

            try {
                val minBuf = AudioTrack.getMinBufferSize(
                    sampleRate,
                    AudioFormat.CHANNEL_OUT_MONO,
                    AudioFormat.ENCODING_PCM_16BIT
                ).coerceAtLeast(chunkSamples * 2)

                val track = AudioTrack.Builder()
                    .setAudioAttributes(
                        AudioAttributes.Builder()
                            .setUsage(AudioAttributes.USAGE_ALARM)
                            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                            .build()
                    )
                    .setAudioFormat(
                        AudioFormat.Builder()
                            .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                            .setSampleRate(sampleRate)
                            .setChannelMask(AudioFormat.CHANNEL_OUT_MONO)
                            .build()
                    )
                    .setBufferSizeInBytes(minBuf)
                    .setTransferMode(AudioTrack.MODE_STREAM)
                    .build()

                audioTrack = track
                track.play()

                // Two-tone penetrating rescue siren (880Hz <-> 1320Hz sweep)
                while (isSirenRunning) {
                    val freq = if ((step / 4) % 2 == 0) 920.0 else 1380.0
                    val phaseInc = 2.0 * PI * freq / sampleRate
                    for (i in 0 until chunkSamples) {
                        val s = sin(phase)
                        buffer[i] = (s * 28000.0).toInt().coerceIn(Short.MIN_VALUE.toInt(), Short.MAX_VALUE.toInt()).toShort()
                        phase += phaseInc
                        if (phase > 2.0 * PI) phase -= 2.0 * PI
                    }
                    track.write(buffer, 0, buffer.size)
                    step++
                }
            } catch (e: Exception) {
                Log.e(TAG, "AudioTrack siren error: ${e.message}")
            } finally {
                try {
                    audioTrack?.stop()
                    audioTrack?.release()
                } catch (_: Exception) {}
                audioTrack = null
            }
        }
        return true
    }

    fun stopSiren(context: Context) {
        isSirenRunning = false
        stopVibration(context.applicationContext)
        try {
            sirenThread?.interrupt()
        } catch (_: Exception) {}
        sirenThread = null

        if (previousAlarmVolume >= 0) {
            try {
                val am = context.applicationContext.getSystemService(Context.AUDIO_SERVICE) as? AudioManager
                am?.setStreamVolume(AudioManager.STREAM_ALARM, previousAlarmVolume, 0)
            } catch (_: Exception) {}
            previousAlarmVolume = -1
        }
    }

    fun startTorchStrobe(context: Context): Boolean {
        if (isStrobeRunning) return true
        val appCtx = context.applicationContext
        val cameraManager = appCtx.getSystemService(Context.CAMERA_SERVICE) as? CameraManager ?: return false
        val backFlashCameraId = try {
            cameraManager.cameraIdList.firstOrNull { id ->
                val chars = cameraManager.getCameraCharacteristics(id)
                val hasFlash = chars.get(CameraCharacteristics.FLASH_INFO_AVAILABLE) == true
                val facing = chars.get(CameraCharacteristics.LENS_FACING)
                hasFlash && facing == CameraCharacteristics.LENS_FACING_BACK
            } ?: cameraManager.cameraIdList.firstOrNull { id ->
                cameraManager.getCameraCharacteristics(id)
                    .get(CameraCharacteristics.FLASH_INFO_AVAILABLE) == true
            }
        } catch (e: Exception) {
            Log.w(TAG, "Camera flash lookup failed: ${e.message}")
            null
        } ?: return false

        isStrobeRunning = true
        // Morse SOS: 3 short (150ms), 3 long (420ms), 3 short (150ms)
        val pattern = longArrayOf(
            150, 140, 150, 140, 150, 320,
            420, 140, 420, 140, 420, 320,
            150, 140, 150, 140, 150, 650
        )

        strobeThread = thread(start = true, name = "SafeSoloTorchStrobe") {
            var idx = 0
            try {
                while (isStrobeRunning) {
                    val on = idx % 2 == 0
                    try {
                        cameraManager.setTorchMode(backFlashCameraId, on)
                    } catch (e: Exception) {
                        Log.w(TAG, "setTorchMode($on) error: ${e.message}")
                        break
                    }
                    Thread.sleep(pattern[idx % pattern.size])
                    idx++
                }
            } catch (_: InterruptedException) {
            } finally {
                try {
                    cameraManager.setTorchMode(backFlashCameraId, false)
                } catch (_: Exception) {}
            }
        }
        return true
    }

    fun stopTorchStrobe(context: Context) {
        isStrobeRunning = false
        try {
            strobeThread?.interrupt()
        } catch (_: Exception) {}
        strobeThread = null
        try {
            val cm = context.applicationContext.getSystemService(Context.CAMERA_SERVICE) as? CameraManager ?: return
            for (id in cm.cameraIdList) {
                val hasFlash = cm.getCameraCharacteristics(id)
                    .get(CameraCharacteristics.FLASH_INFO_AVAILABLE) == true
                if (hasFlash) {
                    cm.setTorchMode(id, false)
                }
            }
        } catch (_: Exception) {}
    }

    fun startBystanderBroadcast(context: Context, customMessageVi: String?, customMessageEn: String?): Boolean {
        val appCtx = context.applicationContext
        val msgVi = customMessageVi?.takeIf { it.isNotBlank() }
            ?: "Khẩn cấp! Chủ nhân chiếc điện thoại này đang gặp sự cố y tế cần giúp đỡ ngay lập tức! Xin hãy xem thông tin y tế khẩn cấp trên màn hình và gọi cấp cứu 1 1 5!"
        val msgEn = customMessageEn?.takeIf { it.isNotBlank() }
            ?: "Emergency! The owner of this phone needs urgent medical help! Please check the emergency medical ID on screen and call ambulance 1 1 5!"

        isBystanderSpeaking = true
        val speakLoop = {
            var toggle = 0
            bystanderRunnable?.let { mainHandler.removeCallbacks(it) }
            val r = object : Runnable {
                override fun run() {
                    if (!isBystanderSpeaking || !ttsReady) return
                    val engine = tts ?: return
                    try {
                        if (toggle % 2 == 0) {
                            applyLocaleAndVoice(engine, Locale("vi", "VN"), null)
                            engine.speak(msgVi, TextToSpeech.QUEUE_FLUSH, null, "safesolo_vi_$toggle")
                        } else {
                            applyLocaleAndVoice(engine, Locale.US, null)
                            engine.speak(msgEn, TextToSpeech.QUEUE_FLUSH, null, "safesolo_en_$toggle")
                        }
                        toggle++
                    } catch (e: Exception) {
                        Log.w(TAG, "TTS speak error: ${e.message}")
                    }
                    mainHandler.postDelayed(this, 8500L)
                }
            }
            bystanderRunnable = r
            mainHandler.post(r)
        }

        ensureTtsEngineForLocale(
            context = appCtx,
            locale = Locale("vi", "VN"),
            onReady = { engine ->
                engine.setSpeechRate(0.95f)
                if (isBystanderSpeaking) speakLoop()
            },
            onError = { err ->
                Log.w(TAG, "TTS init failed: $err")
            }
        )
        return true
    }

    fun stopBystanderBroadcast() {
        isBystanderSpeaking = false
        bystanderRunnable?.let { mainHandler.removeCallbacks(it) }
        bystanderRunnable = null
        try {
            tts?.stop()
        } catch (_: Exception) {}
    }

    fun startIncomingCallRingtone(context: Context): Boolean {
        stopIncomingCallRingtone(context)
        val appCtx = context.applicationContext
        startContinuousVibration(appCtx)

        val savedCallUri = getCallRingtoneUri(appCtx)
        if (!savedCallUri.isNullOrBlank()) {
            val builtinUri = resolveBuiltinRawUri(appCtx, savedCallUri)
            val isLocalFile = File(savedCallUri).exists()
            if (builtinUri != null || isLocalFile) {
                try {
                    val mp = MediaPlayer().apply {
                        setAudioAttributes(
                            AudioAttributes.Builder()
                                .setUsage(AudioAttributes.USAGE_NOTIFICATION_RINGTONE)
                                .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
                                .build()
                        )
                        if (builtinUri != null) {
                            setDataSource(appCtx, builtinUri)
                        } else {
                            setDataSource(savedCallUri)
                        }
                        isLooping = true
                        prepare()
                        setVolume(0.95f, 0.95f)
                        start()
                    }
                    activeCallRingtonePlayer = mp
                    return true
                } catch (e: Exception) {
                    Log.w(TAG, "Custom/Builtin call ringtone failed, falling back to system ringtone: ${e.message}")
                }
            }
        }

        return try {
            val uri = savedCallUri?.takeIf { !it.startsWith("builtin://") }?.let { runCatching { Uri.parse(it) }.getOrNull() }
                ?: RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE)
                ?: RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM)
            val ringtone = RingtoneManager.getRingtone(appCtx, uri)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                ringtone.isLooping = true
            }
            ringtone.play()
            activeRingtone = ringtone
            true
        } catch (e: Exception) {
            Log.w(TAG, "Ringtone play error: ${e.message}")
            false
        }
    }

    fun stopIncomingCallRingtone(context: Context) {
        stopVibration(context.applicationContext)
        try {
            activeCallRingtonePlayer?.stop()
        } catch (_: Exception) {}
        try {
            activeCallRingtonePlayer?.release()
        } catch (_: Exception) {}
        activeCallRingtonePlayer = null
        try {
            activeRingtone?.stop()
        } catch (_: Exception) {}
        activeRingtone = null
    }

    fun showEmergencyFullScreenNotification(
        context: Context,
        title: String,
        body: String,
        wearAction: String = "EMERGENCY_SOS",
        payloadJson: String = "{}"
    ) {
        val appCtx = context.applicationContext
        val nm = appCtx.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val alarmAudioAttrs = AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_ALARM)
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                .build()
            val alarmUri = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM)
                ?: RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE)
            val channel = NotificationChannel(
                FULLSCREEN_CHANNEL_ID,
                "SafeSolo Báo Động Khẩn Cấp Toàn Màn Hình",
                NotificationManager.IMPORTANCE_HIGH
            ).apply {
                description = "Đánh thức màn hình, xuyên Không Làm Phiền (DND) và báo động ngay khi có SOS"
                enableVibration(true)
                vibrationPattern = longArrayOf(0, 450, 180, 450, 180, 700)
                lockscreenVisibility = android.app.Notification.VISIBILITY_PUBLIC
                setBypassDnd(true)
                if (alarmUri != null) {
                    setSound(alarmUri, alarmAudioAttrs)
                }
            }
            nm.createNotificationChannel(channel)
        }

        val launchIntent = Intent(appCtx, MainActivity::class.java).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
            putExtra("safesolo_wear_action", wearAction)
            putExtra("safesolo_wear_packet", payloadJson)
        }
        val pi = PendingIntent.getActivity(
            appCtx,
            9220,
            launchIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val notification = NotificationCompat.Builder(appCtx, FULLSCREEN_CHANNEL_ID)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(title)
            .setContentText(body)
            .setPriority(NotificationCompat.PRIORITY_MAX)
            .setCategory(NotificationCompat.CATEGORY_ALARM)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setAutoCancel(true)
            .setOngoing(false)
            .setContentIntent(pi)
            .setFullScreenIntent(pi, true)
            .build()

        nm.notify(9220, notification)
    }

    /**
     * Nhóm 66: Kiểm tra quyền bỏ qua chế độ Không Làm Phiền (DND) và mở trang cấp quyền Android.
     */
    fun canBypassDnd(context: Context): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return true
        return try {
            val nm = context.applicationContext.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
            nm?.isNotificationPolicyAccessGranted == true
        } catch (_: Exception) {
            false
        }
    }

    fun openDndSettings(context: Context): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return true
        return try {
            val intent = Intent(Settings.ACTION_NOTIFICATION_POLICY_ACCESS_SETTINGS).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            context.startActivity(intent)
            true
        } catch (_: Exception) {
            false
        }
    }

    /**
     * Nhóm 29: Báo động đánh thức toàn màn hình dành riêng cho Hiệp sĩ khi nhận lệnh HERO_DISPATCH_REQUEST.
     * Phát chuông điều phối 2 tông (C6-E6-G6) qua kênh USAGE_ALARM vượt chế độ im lặng + Full-Screen Intent.
     */
    fun showHeroDispatchFullScreenAlarm(
        context: Context,
        title: String,
        body: String,
        payloadJson: String = "{}"
    ) {
        val appCtx = context.applicationContext
        val nm = appCtx.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val alarmAudioAttrs = AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_ALARM)
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                .build()
            val alarmUri = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM)
                ?: RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE)
            val channel = NotificationChannel(
                HERO_DISPATCH_CHANNEL_ID,
                "SafeSolo Điều Phối Hiệp Sĩ Khẩn Cấp",
                NotificationManager.IMPORTANCE_HIGH
            ).apply {
                description = "Đánh thức màn hình khóa, xuyên Không Làm Phiền và đổ chuông khi có người gặp nạn gần Hiệp sĩ"
                enableVibration(true)
                vibrationPattern = longArrayOf(0, 450, 180, 450, 180, 700)
                lockscreenVisibility = android.app.Notification.VISIBILITY_PUBLIC
                setBypassDnd(true)
                if (alarmUri != null) {
                    setSound(alarmUri, alarmAudioAttrs)
                }
            }
            nm.createNotificationChannel(channel)
        }

        val launchIntent = Intent(appCtx, MainActivity::class.java).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
            putExtra("safesolo_wear_action", "HERO_DISPATCH_ALERT")
            putExtra("safesolo_wear_packet", payloadJson)
        }
        val pi = PendingIntent.getActivity(
            appCtx,
            NOTIF_ID_HERO_DISPATCH,
            launchIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val notification = NotificationCompat.Builder(appCtx, HERO_DISPATCH_CHANNEL_ID)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(NotificationCompat.BigTextStyle().bigText(body))
            .setPriority(NotificationCompat.PRIORITY_MAX)
            .setCategory(NotificationCompat.CATEGORY_ALARM)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setAutoCancel(true)
            .setTimeoutAfter(30_000L)
            .setContentIntent(pi)
            .setFullScreenIntent(pi, true)
            .build()

        nm.notify(NOTIF_ID_HERO_DISPATCH, notification)
        playHeroDispatchChime(appCtx)
    }

    fun playHeroDispatchChime(context: Context) {
        if (isHeroDispatchChimeRunning) return
        val appCtx = context.applicationContext
        isHeroDispatchChimeRunning = true

        try {
            val am = appCtx.getSystemService(Context.AUDIO_SERVICE) as? AudioManager
            if (am != null) {
                val maxVol = am.getStreamMaxVolume(AudioManager.STREAM_ALARM)
                val targetVol = (maxVol * 0.85).toInt().coerceAtLeast(1)
                if (am.getStreamVolume(AudioManager.STREAM_ALARM) < targetVol) {
                    am.setStreamVolume(AudioManager.STREAM_ALARM, targetVol, 0)
                }
            }
        } catch (_: Exception) {}

        startContinuousVibration(appCtx)

        heroDispatchChimeThread = thread(start = true, name = "SafeSoloHeroDispatchChime") {
            val sampleRate = 22050
            val chunkSamples = sampleRate / 10 // 100ms
            val buffer = ShortArray(chunkSamples)
            val tones = doubleArrayOf(1046.5, 1318.5, 1568.0, 0.0, 1046.5, 1568.0, 0.0, 0.0)
            var step = 0
            var phase = 0.0
            var track: AudioTrack? = null
            try {
                val minBuf = AudioTrack.getMinBufferSize(
                    sampleRate,
                    AudioFormat.CHANNEL_OUT_MONO,
                    AudioFormat.ENCODING_PCM_16BIT
                ).coerceAtLeast(chunkSamples * 2)

                track = AudioTrack.Builder()
                    .setAudioAttributes(
                        AudioAttributes.Builder()
                            .setUsage(AudioAttributes.USAGE_ALARM)
                            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                            .build()
                    )
                    .setAudioFormat(
                        AudioFormat.Builder()
                            .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                            .setSampleRate(sampleRate)
                            .setChannelMask(AudioFormat.CHANNEL_OUT_MONO)
                            .build()
                    )
                    .setBufferSizeInBytes(minBuf)
                    .setTransferMode(AudioTrack.MODE_STREAM)
                    .build()

                track.play()
                val maxSteps = 300 // tự dừng sau 30 giây nếu Hiệp sĩ không phản hồi
                while (isHeroDispatchChimeRunning && step < maxSteps) {
                    val freq = tones[step % tones.size]
                    if (freq <= 0.0) {
                        buffer.fill(0)
                    } else {
                        val inc = 2.0 * PI * freq / sampleRate
                        for (i in buffer.indices) {
                            buffer[i] = (sin(phase) * 24000.0).toInt().toShort()
                            phase += inc
                            if (phase >= 2.0 * PI) phase -= 2.0 * PI
                        }
                    }
                    track.write(buffer, 0, buffer.size)
                    step++
                }
            } catch (e: Exception) {
                Log.w(TAG, "Hero dispatch chime error: ${e.message}")
            } finally {
                isHeroDispatchChimeRunning = false
                try {
                    track?.stop()
                    track?.release()
                } catch (_: Exception) {}
                stopVibration(appCtx)
            }
        }
    }

    fun stopHeroDispatchChime(context: Context) {
        isHeroDispatchChimeRunning = false
        try {
            heroDispatchChimeThread?.interrupt()
        } catch (_: Exception) {}
        heroDispatchChimeThread = null
        stopVibration(context.applicationContext)
        try {
            val nm = context.applicationContext.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
            nm?.cancel(NOTIF_ID_HERO_DISPATCH)
        } catch (_: Exception) {}
    }

    /**
     * Nhóm 27: Chuông nhắc / báo thức điểm danh 3 cấp độ (KHÔNG dùng còi hú SOS 920/1380Hz!).
     * Hỗ trợ âm lượng tăng dần êm ái, nhạc chuông hệ thống, file nhạc MP3 tự chọn trong máy,
     * kênh USAGE_ALARM chống im lặng, harmonic chime fallback & giọng nói Tiếng Việt TTS.
     */
    fun playCheckinReminderSound(
        context: Context,
        soundStyle: String = "GENTLE_CHIME",
        customUri: String? = null,
        level: Int = 2,
        voicePrompt: Boolean = false,
        bypassSilent: Boolean = true,
        isPreview: Boolean = false
    ): Boolean {
        stopCheckinReminderSound(context)
        val appCtx = context.applicationContext

        fun defaultUri(type: Int): Uri? =
            RingtoneManager.getActualDefaultRingtoneUri(appCtx, type)
                ?: RingtoneManager.getDefaultUri(type)

        val trimmedCustom = customUri?.trim().orEmpty()
        val builtinRawUri = resolveBuiltinRawUri(appCtx, trimmedCustom)
        val isLocalCustomFile = builtinRawUri == null && trimmedCustom.isNotEmpty() && File(trimmedCustom).exists()

        val soundUri: Uri? = if (builtinRawUri != null) {
            builtinRawUri
        } else {
            when (soundStyle.uppercase(Locale.US)) {
                "CUSTOM_SYSTEM_RINGTONE", "BUILTIN_MELODY" -> {
                    if (isLocalCustomFile) {
                        Uri.fromFile(File(trimmedCustom))
                    } else {
                        trimmedCustom.takeIf { it.isNotEmpty() && !it.startsWith("builtin://") }
                            ?.let { runCatching { Uri.parse(it) }.getOrNull() }
                            ?: defaultUri(RingtoneManager.TYPE_ALARM)
                            ?: defaultUri(RingtoneManager.TYPE_RINGTONE)
                    }
                }
                "PHONE_RINGTONE" -> {
                    defaultUri(RingtoneManager.TYPE_RINGTONE)
                        ?: defaultUri(RingtoneManager.TYPE_ALARM)
                        ?: defaultUri(RingtoneManager.TYPE_NOTIFICATION)
                }
                "CLASSIC_ALARM" -> {
                    defaultUri(RingtoneManager.TYPE_ALARM)
                        ?: defaultUri(RingtoneManager.TYPE_RINGTONE)
                        ?: defaultUri(RingtoneManager.TYPE_NOTIFICATION)
                }
                else -> {
                    if (level >= 3) {
                        defaultUri(RingtoneManager.TYPE_ALARM)
                            ?: defaultUri(RingtoneManager.TYPE_NOTIFICATION)
                            ?: defaultUri(RingtoneManager.TYPE_RINGTONE)
                    } else {
                        defaultUri(RingtoneManager.TYPE_NOTIFICATION)
                            ?: defaultUri(RingtoneManager.TYPE_ALARM)
                            ?: defaultUri(RingtoneManager.TYPE_RINGTONE)
                    }
                }
            }
        }

        // Luôn dùng USAGE_ALARM cho Nghe thử, Cấp >= 2 hoặc khi bật Vượt Im lặng để đảm bảo nghe thấy chuông kể cả khi máy bật Rung/Im lặng
        val useAlarmStream = isPreview || level >= 2 || bypassSilent
        val shouldLoop = isPreview || level >= 2
        val autoStopMs = when {
            isPreview -> if (builtinRawUri != null) 12_000L else 5500L
            level <= 1 -> 5500L
            level == 2 -> 24_000L
            else -> 45_000L
        }

        if (useAlarmStream) {
            try {
                val am = appCtx.getSystemService(Context.AUDIO_SERVICE) as? AudioManager
                if (am != null) {
                    val curVol = am.getStreamVolume(AudioManager.STREAM_ALARM)
                    val maxVol = am.getStreamMaxVolume(AudioManager.STREAM_ALARM)
                    if (curVol <= 0 && maxVol > 0) {
                        previousCheckinAlarmVolume = curVol
                        val targetVol = (maxVol * 0.55).toInt().coerceAtLeast(1)
                        am.setStreamVolume(AudioManager.STREAM_ALARM, targetVol, 0)
                    }
                }
            } catch (e: Exception) {
                Log.w(TAG, "Could not adjust check-in alarm volume: ${e.message}")
            }
        }

        if (!isPreview) {
            startCheckinVibration(appCtx, urgent = level >= 3)
        }

        var started = false
        if (isLocalCustomFile || soundUri != null) {
            try {
                val mp = MediaPlayer().apply {
                    setAudioAttributes(
                        AudioAttributes.Builder()
                            .setUsage(
                                if (useAlarmStream) AudioAttributes.USAGE_ALARM
                                else AudioAttributes.USAGE_NOTIFICATION_RINGTONE
                            )
                            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                            .build()
                    )
                    if (isLocalCustomFile) {
                        setDataSource(trimmedCustom)
                    } else {
                        setDataSource(appCtx, soundUri!!)
                    }
                    isLooping = shouldLoop
                    prepare()
                    val initialVol = if (level >= 2 && !isPreview) 0.35f else 0.85f
                    setVolume(initialVol, initialVol)
                    start()
                }
                checkinMediaPlayer = mp
                started = true

                // Tăng dần âm lượng êm ái để không gây giật mình cho người lớn tuổi
                if (level >= 2 && !isPreview) {
                    val steps = floatArrayOf(0.55f, 0.80f, 1.0f)
                    var stepIdx = 0
                    val fade = object : Runnable {
                        override fun run() {
                            val player = checkinMediaPlayer ?: return
                            if (stepIdx < steps.size) {
                                val v = steps[stepIdx++]
                                runCatching { player.setVolume(v, v) }
                                mainHandler.postDelayed(this, 2200L)
                            }
                        }
                    }
                    checkinFadeRunnable = fade
                    mainHandler.postDelayed(fade, 2200L)
                }
            } catch (e: Exception) {
                Log.w(TAG, "MediaPlayer check-in sound fallback to Ringtone: ${e.message}")
                if (soundUri != null) {
                    try {
                        val rt = RingtoneManager.getRingtone(appCtx, soundUri)
                        if (rt != null) {
                            rt.audioAttributes = AudioAttributes.Builder()
                                .setUsage(
                                    if (useAlarmStream) AudioAttributes.USAGE_ALARM
                                    else AudioAttributes.USAGE_NOTIFICATION_RINGTONE
                                )
                                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                                .build()
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P && shouldLoop) {
                                rt.isLooping = true
                            }
                            rt.play()
                            checkinRingtone = rt
                            started = true
                        }
                    } catch (e2: Exception) {
                        Log.w(TAG, "Ringtone fallback failed: ${e2.message}")
                    }
                }
            }
        }

        // Bảo đảm KHÔNG BAO GIỜ câm lặng nếu thiết bị để chuông hệ thống = Silent hoặc lỗi giải mã
        if (!started) {
            started = startGentleCheckinChimeFallback(shouldLoop)
        }

        if (voicePrompt && (level >= 2 || isPreview)) {
            val speechText = if (level >= 3) {
                "SafeSolo nhắc điểm danh khẩn. Bạn đã quá hạn điểm danh. Vui lòng chạm nút Tôi an toàn hoặc hoãn 30 phút."
            } else {
                "Đã đến giờ điểm danh an toàn SafeSolo. Vui lòng chạm nút Tôi an toàn trên màn hình."
            }
            speakCheckinVietnameseOnce(appCtx, speechText)
        }

        val stopTask = Runnable { stopCheckinReminderSound(appCtx) }
        checkinStopRunnable = stopTask
        mainHandler.postDelayed(stopTask, autoStopMs)

        return started
    }

    /**
     * Hợp âm chuông gió 3 nốt dịu nhẹ (C5 -> E5 -> G5) phát qua USAGE_ALARM làm lưới an toàn cuối cùng
     * nếu người dùng đặt chuông hệ thống im lặng; khác hoàn toàn còi hú SOS 920/1380Hz.
     */
    private fun startGentleCheckinChimeFallback(loop: Boolean): Boolean {
        isCheckinChimeRunning = true
        checkinChimeThread = thread(start = true, name = "SafeSoloCheckinChime") {
            val sampleRate = 22050
            val notes = doubleArrayOf(523.25, 659.25, 783.99, 659.25) // C5 - E5 - G5 - E5
            val noteDurationSamples = sampleRate / 3 // ~333ms mỗi nốt
            val pauseSamples = sampleRate / 2
            var track: AudioTrack? = null
            try {
                val minBuf = AudioTrack.getMinBufferSize(
                    sampleRate,
                    AudioFormat.CHANNEL_OUT_MONO,
                    AudioFormat.ENCODING_PCM_16BIT
                ).coerceAtLeast(noteDurationSamples * 2)

                track = AudioTrack.Builder()
                    .setAudioAttributes(
                        AudioAttributes.Builder()
                            .setUsage(AudioAttributes.USAGE_ALARM)
                            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                            .build()
                    )
                    .setAudioFormat(
                        AudioFormat.Builder()
                            .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                            .setSampleRate(sampleRate)
                            .setChannelMask(AudioFormat.CHANNEL_OUT_MONO)
                            .build()
                    )
                    .setBufferSizeInBytes(minBuf)
                    .setTransferMode(AudioTrack.MODE_STREAM)
                    .build()
                track.play()

                do {
                    for (freq in notes) {
                        if (!isCheckinChimeRunning) break
                        val buf = ShortArray(noteDurationSamples)
                        for (i in 0 until noteDurationSamples) {
                            val env = sin(PI * i.toDouble() / noteDurationSamples.toDouble())
                            val wave = sin(2.0 * PI * freq * i.toDouble() / sampleRate.toDouble())
                            buf[i] = (wave * env * 18000.0).toInt().toShort()
                        }
                        track.write(buf, 0, buf.size)
                    }
                    if (isCheckinChimeRunning && loop) {
                        val silence = ShortArray(pauseSamples)
                        track.write(silence, 0, silence.size)
                    }
                } while (isCheckinChimeRunning && loop)
            } catch (e: Exception) {
                Log.w(TAG, "Gentle check-in chime fallback error: ${e.message}")
            } finally {
                try {
                    track?.stop()
                    track?.release()
                } catch (_: Exception) {}
            }
        }
        return true
    }

    fun stopCheckinReminderSound(context: Context) {
        isCheckinChimeRunning = false
        try {
            checkinChimeThread?.interrupt()
        } catch (_: Exception) {}
        checkinChimeThread = null

        checkinStopRunnable?.let { mainHandler.removeCallbacks(it) }
        checkinStopRunnable = null
        checkinFadeRunnable?.let { mainHandler.removeCallbacks(it) }
        checkinFadeRunnable = null
        stopVibration(context.applicationContext)
        try {
            checkinMediaPlayer?.stop()
            checkinMediaPlayer?.release()
        } catch (_: Exception) {}
        checkinMediaPlayer = null
        try {
            checkinRingtone?.stop()
        } catch (_: Exception) {}
        checkinRingtone = null
        if (previousCheckinAlarmVolume >= 0) {
            try {
                val am = context.applicationContext.getSystemService(Context.AUDIO_SERVICE) as? AudioManager
                am?.setStreamVolume(AudioManager.STREAM_ALARM, previousCheckinAlarmVolume, 0)
            } catch (_: Exception) {}
            previousCheckinAlarmVolume = -1
        }
        if (!isBystanderSpeaking) {
            try {
                tts?.stop()
            } catch (_: Exception) {}
        }
    }

    private fun speakCheckinVietnameseOnce(context: Context, text: String) {
        val viLocale = Locale("vi", "VN")
        ensureTtsEngineForLocale(
            context = context,
            locale = viLocale,
            onReady = { engine ->
                mainHandler.postDelayed({
                    try {
                        applyLocaleAndVoice(engine, viLocale, null)
                        engine.setSpeechRate(0.92f)
                        engine.speak(text, TextToSpeech.QUEUE_FLUSH, null, "safesolo_checkin_voice")
                    } catch (e: Exception) {
                        Log.w(TAG, "Checkin TTS speak error: ${e.message}")
                    }
                }, 900L)
            },
            onError = { err ->
                Log.w(TAG, "Checkin TTS init failed: $err")
            }
        )
    }

    fun setAiTtsEventListener(listener: ((Map<String, Any?>) -> Unit)?) {
        aiTtsEventListener = listener
    }

    private fun emitAiTtsEvent(
        state: String,
        chunkIndex: Int = 0,
        totalChunks: Int = activeAiTotalChunks,
        error: String? = null
    ) {
        val cb = aiTtsEventListener ?: return
        mainHandler.post {
            try {
                cb(
                    mapOf(
                        "state" to state,
                        "chunkIndex" to chunkIndex,
                        "totalChunks" to totalChunks,
                        "sessionId" to aiSpeechSessionSeq,
                        "error" to error
                    )
                )
            } catch (_: Exception) {}
        }
    }

    private fun requestAiAudioFocus(context: Context) {
        try {
            val am = context.applicationContext.getSystemService(Context.AUDIO_SERVICE) as? AudioManager ?: return
            aiAudioManagerRef = am
            val attrs = AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_ASSISTANCE_ACCESSIBILITY)
                .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                .build()
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                val req = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_MAY_DUCK)
                    .setAudioAttributes(attrs)
                    .setAcceptsDelayedFocusGain(false)
                    .build()
                aiAudioFocusRequest = req
                am.requestAudioFocus(req)
            } else {
                @Suppress("DEPRECATION")
                am.requestAudioFocus(null, AudioManager.STREAM_MUSIC, AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_MAY_DUCK)
            }
        } catch (_: Exception) {}
    }

    private fun abandonAiAudioFocus() {
        try {
            val am = aiAudioManagerRef ?: return
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                aiAudioFocusRequest?.let { am.abandonAudioFocusRequest(it) }
                aiAudioFocusRequest = null
            } else {
                @Suppress("DEPRECATION")
                am.abandonAudioFocus(null)
            }
        } catch (_: Exception) {}
    }

    private fun ensureAiUtteranceListener(engine: TextToSpeech) {
        if (aiUtteranceListenerAttached) return
        aiUtteranceListenerAttached = true
        engine.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
            override fun onStart(utteranceId: String?) {
                val id = utteranceId ?: return
                if (!id.startsWith("safesolo_ai_")) return
                val parts = id.split("_")
                // Format: safesolo_ai_<sessionSeq>_<chunkIndex>_<totalChunks>
                if (parts.size >= 5) {
                    val seq = parts[2].toLongOrNull() ?: return
                    if (seq != aiSpeechSessionSeq) return
                    val idx = parts[3].toIntOrNull() ?: 0
                    val total = parts[4].toIntOrNull() ?: activeAiTotalChunks
                    emitAiTtsEvent("chunk_started", idx, total)
                }
            }

            override fun onDone(utteranceId: String?) {
                val id = utteranceId ?: return
                if (!id.startsWith("safesolo_ai_")) return
                val parts = id.split("_")
                if (parts.size >= 5) {
                    val seq = parts[2].toLongOrNull() ?: return
                    if (seq != aiSpeechSessionSeq) return
                    val idx = parts[3].toIntOrNull() ?: 0
                    val total = parts[4].toIntOrNull() ?: activeAiTotalChunks
                    if (idx + 1 >= total) {
                        cheerfulSessionSeq = -1L
                        cheerfulSegments = emptyList()
                        abandonAiAudioFocus()
                        emitAiTtsEvent("completed", idx, total)
                    } else if (seq == cheerfulSessionSeq) {
                        // Nhóm 47: Nối câu tuần tự cho giọng Vui vẻ để áp dụng micro-prosody chuẩn cho từng câu (! / ?)
                        val nextIdx = idx + 1
                        mainHandler.postDelayed({
                            if (seq == aiSpeechSessionSeq && seq == cheerfulSessionSeq) {
                                val engine = tts
                                if (engine != null) {
                                    speakCheerfulChunk(engine, seq, nextIdx)
                                }
                            }
                        }, cheerfulPauseMs)
                    }
                }
            }

            @Deprecated("Deprecated in Java")
            override fun onError(utteranceId: String?) {
                if (utteranceId?.startsWith("safesolo_ai_") == true) {
                    cheerfulSessionSeq = -1L
                    cheerfulSegments = emptyList()
                    abandonAiAudioFocus()
                    emitAiTtsEvent("error", 0, activeAiTotalChunks, "TTS_ENGINE_ERROR")
                }
            }

            override fun onError(utteranceId: String?, errorCode: Int) {
                if (utteranceId?.startsWith("safesolo_ai_") == true) {
                    cheerfulSessionSeq = -1L
                    cheerfulSegments = emptyList()
                    abandonAiAudioFocus()
                    emitAiTtsEvent("error", 0, activeAiTotalChunks, "TTS_ERROR_$errorCode")
                }
            }
        })
    }

    private fun stripTextForSpeech(rawText: String): String {
        return rawText
            .replace(Regex("```[\\s\\S]*?```"), " ")
            .replace(Regex("https?://\\S+"), " ")
            .replace(Regex("[*_`#~>|\\[\\]•▪►]+"), " ")
            // Strip surrogate-pair emojis & pictographs so TTS never reads emoji names
            .replace(Regex("[\\uD83C-\\uDBFF\\uDC00-\\uDFFF]+"), " ")
            .replace(Regex("[\\u2600-\\u27BF\\uFE0F]"), " ")
            .replace(Regex("\\s+"), " ")
            .trim()
    }

    private fun splitIntoSpeechChunks(cleanText: String, maxChunkLen: Int = 260): List<String> {
        if (cleanText.length <= maxChunkLen) return listOf(cleanText)
        val sentences = cleanText.split(Regex("(?<=[.!?;:\\n])\\s+"))
        val chunks = mutableListOf<String>()
        val current = StringBuilder()
        for (sentence in sentences) {
            val s = sentence.trim()
            if (s.isEmpty()) continue
            if (current.isNotEmpty() && current.length + s.length + 1 > maxChunkLen) {
                chunks.add(current.toString().trim())
                current.clear()
            }
            if (s.length > maxChunkLen) {
                // Split overlong sentence on commas/spaces cleanly
                var start = 0
                while (start < s.length) {
                    val end = minOf(start + maxChunkLen, s.length)
                    chunks.add(s.substring(start, end).trim())
                    start = end
                }
            } else {
                if (current.isNotEmpty()) current.append(' ')
                current.append(s)
            }
        }
        if (current.isNotEmpty()) chunks.add(current.toString().trim())
        return chunks.filter { it.isNotEmpty() }
    }

    private fun isPackageInstalled(context: Context, packageName: String): Boolean {
        return try {
            @Suppress("DEPRECATION")
            context.packageManager.getPackageInfo(packageName, 0)
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun isVoiceInstalled(voice: Voice): Boolean {
        val features = try {
            voice.features
        } catch (_: Exception) {
            null
        }
        return features?.contains(TextToSpeech.Engine.KEY_FEATURE_NOT_INSTALLED) != true
    }

    private fun isLocaleSupported(engine: TextToSpeech, locale: Locale): Boolean {
        return try {
            val availability = engine.isLanguageAvailable(locale)
            if (availability >= TextToSpeech.LANG_AVAILABLE) {
                true
            } else {
                val targetLang = locale.language.lowercase(Locale.US)
                engine.voices?.any {
                    it.locale?.language?.lowercase(Locale.US) == targetLang && isVoiceInstalled(it)
                } == true
            }
        } catch (_: Exception) {
            false
        }
    }

    private fun applyLocaleAndVoice(engine: TextToSpeech, locale: Locale, requestedVoiceName: String? = null) {
        var langRes = try {
            engine.setLanguage(locale)
        } catch (_: Exception) {
            TextToSpeech.LANG_NOT_SUPPORTED
        }
        if (langRes < TextToSpeech.LANG_AVAILABLE && locale.language.equals("vi", ignoreCase = true)) {
            langRes = try {
                engine.setLanguage(Locale.forLanguageTag("vi-VN"))
            } catch (_: Exception) {
                langRes
            }
            if (langRes < TextToSpeech.LANG_AVAILABLE) {
                langRes = try {
                    engine.setLanguage(Locale("vi"))
                } catch (_: Exception) {
                    langRes
                }
            }
        }
        val bestVoice = selectBestVoice(engine, locale, requestedVoiceName)
        if (bestVoice != null) {
            try {
                engine.voice = bestVoice
            } catch (_: Exception) {}
        }
        Log.i(
            TAG,
            "TTS configured engine=${ttsEnginePackage ?: "default"} lang=${locale.toLanguageTag()} langRes=$langRes voice=${bestVoice?.name ?: "default"}"
        )
    }

    /**
     * Nhóm 70: Tự động ưu tiên Google Speech Services (`com.google.android.tts`) cho tiếng Việt trên máy Samsung
     * (vì Samsung SMT mặc định thường thiếu gói giọng `vi-VN`), fallback an toàn về engine mặc định nếu cần.
     */
    private fun ensureTtsEngineForLocale(
        context: Context,
        locale: Locale,
        onReady: (TextToSpeech) -> Unit,
        onError: (String) -> Unit
    ) {
        val appCtx = context.applicationContext
        val wantsVi = locale.language.equals("vi", ignoreCase = true)
        val hasGoogleTts = wantsVi && isPackageInstalled(appCtx, GOOGLE_TTS_ENGINE)

        val current = tts
        if (current != null && ttsReady) {
            if (!hasGoogleTts || ttsEnginePackage == GOOGLE_TTS_ENGINE || isLocaleSupported(current, locale)) {
                onReady(current)
                return
            }
            Log.i(TAG, "Switching TTS engine from ${ttsEnginePackage ?: "default"} to $GOOGLE_TTS_ENGINE for vi-VN")
            try {
                current.stop()
                current.shutdown()
            } catch (_: Exception) {}
            tts = null
            ttsReady = false
            ttsEnginePackage = null
            aiUtteranceListenerAttached = false
        }

        fun initDefaultEngine() {
            aiUtteranceListenerAttached = false
            ttsEnginePackage = null
            tts = TextToSpeech(appCtx) { status ->
                if (status == TextToSpeech.SUCCESS) {
                    ttsReady = true
                    ttsEnginePackage = "default"
                    val eng = tts
                    if (eng != null) onReady(eng) else onError("TTS_NULL_AFTER_INIT")
                } else {
                    onError("TTS_INIT_FAILED_$status")
                }
            }
        }

        if (hasGoogleTts) {
            aiUtteranceListenerAttached = false
            ttsEnginePackage = null
            tts = TextToSpeech(
                appCtx,
                { status ->
                    if (status == TextToSpeech.SUCCESS) {
                        ttsReady = true
                        ttsEnginePackage = GOOGLE_TTS_ENGINE
                        val eng = tts
                        if (eng != null) onReady(eng) else initDefaultEngine()
                    } else {
                        Log.w(TAG, "Google TTS init failed status=$status, falling back to default engine")
                        try {
                            tts?.shutdown()
                        } catch (_: Exception) {}
                        tts = null
                        ttsReady = false
                        initDefaultEngine()
                    }
                },
                GOOGLE_TTS_ENGINE
            )
        } else {
            initDefaultEngine()
        }
    }

    private fun selectBestVoice(engine: TextToSpeech, locale: Locale, requestedVoiceName: String?): Voice? {
        val voices = try {
            engine.voices
        } catch (_: Exception) {
            null
        } ?: return null

        val installedVoices = voices.filter { isVoiceInstalled(it) }

        if (!requestedVoiceName.isNullOrBlank()) {
            val exact = installedVoices.firstOrNull { it.name.equals(requestedVoiceName, ignoreCase = true) }
            if (exact != null) return exact
        }

        val targetLang = locale.language.lowercase(Locale.US)
        val matching = installedVoices.filter {
            it.locale?.language?.lowercase(Locale.US) == targetLang && !it.isNetworkConnectionRequired
        }.ifEmpty {
            installedVoices.filter { it.locale?.language?.lowercase(Locale.US) == targetLang }
        }
        if (matching.isEmpty()) return null

        // Prefer highest quality local/neural voice (ưu tiên giọng đọc tự nhiên, ít trễ)
        return matching.sortedWith(
            compareByDescending<Voice> { it.quality }
                .thenByDescending { v ->
                    val n = v.name.lowercase(Locale.US)
                    if (n.contains("network") || n.contains("neural") || n.contains("wavenet")) 1 else 0
                }
                .thenBy { it.latency }
                .thenBy { it.isNetworkConnectionRequired }
        ).firstOrNull()
    }

    /**
     * Nhóm 47: Phát từng câu với nhấn nhá ngữ điệu tự nhiên (Micro-Prosody) cho giọng Vui vẻ · Tươi sáng:
     * - Câu cảm thán (!): nâng cao độ (+0.04) và nhịp hứng khởi (+0.02)
     * - Câu hỏi (?): nâng nhẹ cao độ cuối câu (+0.03) tạo cảm giác thân thiện
     */
    private fun speakCheerfulChunk(engine: TextToSpeech, sessionSeq: Long, idx: Int) {
        if (sessionSeq != aiSpeechSessionSeq || sessionSeq != cheerfulSessionSeq) return
        val list = cheerfulSegments
        if (idx < 0 || idx >= list.size) return
        val chunk = list[idx]
        val trimmed = chunk.trim()
        val (chunkRate, chunkPitch) = when {
            trimmed.endsWith("!") -> Pair(
                (cheerfulBaseRate + 0.02f).coerceIn(0.65f, 1.35f),
                (cheerfulBasePitch + 0.04f).coerceIn(0.75f, 1.30f)
            )
            trimmed.endsWith("?") -> Pair(
                cheerfulBaseRate.coerceIn(0.65f, 1.35f),
                (cheerfulBasePitch + 0.03f).coerceIn(0.75f, 1.30f)
            )
            else -> Pair(cheerfulBaseRate, cheerfulBasePitch)
        }
        try {
            engine.setSpeechRate(chunkRate)
            engine.setPitch(chunkPitch)
            val uttId = "safesolo_ai_${sessionSeq}_${idx}_${list.size}"
            engine.speak(chunk, TextToSpeech.QUEUE_FLUSH, null, uttId)
        } catch (e: Exception) {
            Log.w(TAG, "Cheerful chunk speak error: ${e.message}")
            cheerfulSessionSeq = -1L
            cheerfulSegments = emptyList()
            abandonAiAudioFocus()
            emitAiTtsEvent("error", idx, list.size, e.message)
        }
    }

    fun getAvailableAiVoices(context: Context, languageTag: String = "vi-VN", callback: (List<Map<String, Any>>) -> Unit) {
        val targetLang = if (languageTag.lowercase(Locale.US).startsWith("en")) "en" else "vi"
        val targetLocale = if (targetLang == "en") Locale.US else Locale("vi", "VN")
        val readVoices = { engine: TextToSpeech ->
            mainHandler.post {
                val result = mutableListOf<Map<String, Any>>()
                try {
                    val voices = engine.voices?.filter {
                        it.locale?.language?.lowercase(Locale.US) == targetLang && isVoiceInstalled(it)
                    }?.sortedWith(
                        compareByDescending<Voice> { it.quality }
                            .thenBy { it.isNetworkConnectionRequired }
                            .thenBy { it.name }
                    ) ?: emptyList()

                    voices.forEachIndexed { idx, v ->
                        val qualityLabel = when {
                            v.quality >= Voice.QUALITY_VERY_HIGH -> "Rất cao"
                            v.quality >= Voice.QUALITY_HIGH -> "Cao"
                            else -> "Tiêu chuẩn"
                        }
                        val offlineLabel = if (v.isNetworkConnectionRequired) "Online" else "Offline"
                        result.add(
                            mapOf(
                                "name" to v.name,
                                "locale" to (v.locale?.toLanguageTag() ?: languageTag),
                                "quality" to v.quality,
                                "isNetwork" to v.isNetworkConnectionRequired,
                                "label" to "Giọng ${targetLang.uppercase(Locale.US)} #${idx + 1} ($qualityLabel · $offlineLabel)"
                            )
                        )
                    }
                } catch (e: Exception) {
                    Log.w(TAG, "getAvailableAiVoices error: ${e.message}")
                }
                callback(result)
            }
        }

        ensureTtsEngineForLocale(
            context = context,
            locale = targetLocale,
            onReady = { engine -> readVoices(engine) },
            onError = { mainHandler.post { callback(emptyList()) } }
        )
    }

    /**
     * Nhóm 44: Giọng đọc ngữ cảnh chuyên môn SoloCare AI (Android TextToSpeech).
     * Hỗ trợ cấu hình tốc độ/cao độ/nhịp nghỉ theo ngữ cảnh lâm sàng, đọc nối câu không cắt cụt,
     * UtteranceProgressListener phản hồi trạng thái thời gian thực và AudioFocus ducking.
     */
    fun speakAiReply(
        context: Context,
        rawText: String,
        languageTag: String = "vi-VN",
        speechRate: Float = 0.94f,
        pitch: Float = 0.98f,
        pauseMs: Long = 320L,
        voiceName: String? = null,
        usageType: String = "clinical",
        preChunkedSegments: List<String>? = null
    ): Boolean {
        if (isBystanderSpeaking) return false

        val segments = if (!preChunkedSegments.isNullOrEmpty()) {
            preChunkedSegments.map { stripTextForSpeech(it) }.filter { it.isNotEmpty() }
        } else {
            val cleaned = stripTextForSpeech(rawText)
            if (cleaned.isEmpty()) emptyList() else splitIntoSpeechChunks(cleaned)
        }
        if (segments.isEmpty()) return false

        val locale = if (languageTag.lowercase(Locale.US).startsWith("en")) {
            Locale.US
        } else {
            Locale("vi", "VN")
        }
        val clampedRate = speechRate.coerceIn(0.65f, 1.35f)
        val clampedPitch = pitch.coerceIn(0.75f, 1.30f)
        val clampedPause = pauseMs.coerceIn(120L, 1200L)
        val sessionSeq = ++aiSpeechSessionSeq
        activeAiTotalChunks = segments.size

        val speakNow = { engine: TextToSpeech ->
            mainHandler.post {
                try {
                    ensureAiUtteranceListener(engine)
                    requestAiAudioFocus(context)
                    engine.setAudioAttributes(
                        AudioAttributes.Builder()
                            .setUsage(
                                if (usageType == "emergency") AudioAttributes.USAGE_ASSISTANCE_SONIFICATION
                                else AudioAttributes.USAGE_ASSISTANCE_ACCESSIBILITY
                            )
                            .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                            .build()
                    )
                    applyLocaleAndVoice(engine, locale, voiceName)
                    val total = segments.size
                    if (usageType == "cheerful") {
                        // Chế độ Vui vẻ: chia nhỏ theo câu và phát tuần tự có nhấn nhá pitch/rate từng câu
                        val fineSegments = segments.flatMap { seg ->
                            seg.split(Regex("(?<=[.!?])\\s+")).map { it.trim() }.filter { it.isNotEmpty() }
                        }.ifEmpty { segments }
                        activeAiTotalChunks = fineSegments.size
                        cheerfulSegments = fineSegments
                        cheerfulBaseRate = clampedRate
                        cheerfulBasePitch = clampedPitch
                        cheerfulPauseMs = clampedPause
                        cheerfulSessionSeq = sessionSeq
                        speakCheerfulChunk(engine, sessionSeq, 0)
                    } else {
                        cheerfulSessionSeq = -1L
                        cheerfulSegments = emptyList()
                        engine.setSpeechRate(clampedRate)
                        engine.setPitch(clampedPitch)
                        segments.forEachIndexed { idx, chunk ->
                            val queueMode = if (idx == 0) TextToSpeech.QUEUE_FLUSH else TextToSpeech.QUEUE_ADD
                            val uttId = "safesolo_ai_${sessionSeq}_${idx}_${total}"
                            engine.speak(chunk, queueMode, null, uttId)
                            if (idx + 1 < total && clampedPause > 0L) {
                                engine.playSilentUtterance(
                                    clampedPause,
                                    TextToSpeech.QUEUE_ADD,
                                    "safesolo_pause_${sessionSeq}_${idx}"
                                )
                            }
                        }
                    }
                } catch (e: Exception) {
                    Log.w(TAG, "AI TTS speak error: ${e.message}")
                    abandonAiAudioFocus()
                    emitAiTtsEvent("error", 0, segments.size, e.message)
                }
            }
        }

        ensureTtsEngineForLocale(
            context = context,
            locale = locale,
            onReady = { engine -> speakNow(engine) },
            onError = { err -> emitAiTtsEvent("error", 0, segments.size, err) }
        )
        return true
    }

    fun stopAiSpeech() {
        if (isBystanderSpeaking) return
        aiSpeechSessionSeq++
        cheerfulSessionSeq = -1L
        cheerfulSegments = emptyList()
        try {
            tts?.stop()
        } catch (_: Exception) {}
        abandonAiAudioFocus()
        emitAiTtsEvent("stopped", 0, 0)
    }

    fun showCheckinAlarmNotification(
        context: Context,
        level: Int,
        slotLabel: String = "",
        overdueMinutes: Int = 0,
        payloadJson: String = "{}"
    ) {
        val appCtx = context.applicationContext
        val nm = appCtx.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val gentleChannel = NotificationChannel(
                CHECKIN_GENTLE_CHANNEL_ID,
                "SafeSolo Nhắc Điểm Danh Nhẹ",
                NotificationManager.IMPORTANCE_DEFAULT
            ).apply {
                description = "Thông báo nhắc trước giờ điểm danh an toàn"
                setSound(null, null)
            }
            val alarmChannel = NotificationChannel(
                CHECKIN_ALARM_CHANNEL_ID,
                "SafeSolo Báo Thức Điểm Danh An Toàn",
                NotificationManager.IMPORTANCE_HIGH
            ).apply {
                description = "Đánh thức màn hình và nhắc điểm danh khi đến giờ hoặc quá hạn"
                setSound(null, null) // Âm thanh do MediaPlayer kiểm soát (tăng dần + chọn nhạc chuông riêng)
                lockscreenVisibility = android.app.Notification.VISIBILITY_PUBLIC
            }
            nm.createNotificationChannel(gentleChannel)
            nm.createNotificationChannel(alarmChannel)
        }

        val slotText = if (slotLabel.isNotBlank()) " ($slotLabel)" else ""
        val title = when {
            level <= 1 -> "⏰ Sắp đến giờ điểm danh an toàn$slotText"
            level == 2 -> "🔔 Đến giờ điểm danh an toàn$slotText"
            else -> "⚠️ Quá hạn điểm danh ${if (overdueMinutes > 0) "$overdueMinutes phút" else ""}$slotText"
        }
        val body = when {
            level <= 1 -> "Chạm 'Tôi an toàn' ngay trên thông báo hoặc mở SafeSolo để xác nhận."
            level == 2 -> "Chạm 'Tôi an toàn' ngay trên màn hình khóa hoặc 'Hoãn 30 phút' nếu bạn đang bận."
            else -> "Nếu không phản hồi, SafeSolo sẽ gửi lời hỏi thăm tới người thân của bạn."
        }

        val launchIntent = Intent(appCtx, MainActivity::class.java).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
            putExtra("safesolo_checkin_alarm_action", "CHECKIN_OVERDUE_ALARM")
            putExtra("safesolo_checkin_alarm_payload", payloadJson)
        }
        val launchPi = PendingIntent.getActivity(
            appCtx,
            9274,
            launchIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val safePi = PendingIntent.getBroadcast(
            appCtx,
            9275,
            Intent(appCtx, CheckinAlarmReceiver::class.java).apply {
                action = CheckinAlarmReceiver.ACTION_LOCKSCREEN_SAFE
            },
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val snoozePi = PendingIntent.getBroadcast(
            appCtx,
            9276,
            Intent(appCtx, CheckinAlarmReceiver::class.java).apply {
                action = CheckinAlarmReceiver.ACTION_LOCKSCREEN_SNOOZE
            },
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val channelId = if (level <= 1) CHECKIN_GENTLE_CHANNEL_ID else CHECKIN_ALARM_CHANNEL_ID
        val builder = NotificationCompat.Builder(appCtx, channelId)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(NotificationCompat.BigTextStyle().bigText(body))
            .setPriority(if (level >= 3) NotificationCompat.PRIORITY_MAX else NotificationCompat.PRIORITY_HIGH)
            .setCategory(if (level >= 2) NotificationCompat.CATEGORY_ALARM else NotificationCompat.CATEGORY_REMINDER)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setAutoCancel(true)
            .setContentIntent(launchPi)
            .addAction(0, "✅ Tôi an toàn", safePi)
            .addAction(0, "⏰ Hoãn 30p", snoozePi)

        if (level >= 3) {
            builder.setFullScreenIntent(launchPi, true)
        }

        nm.notify(NOTIF_ID_CHECKIN, builder.build())
    }

    private fun startCheckinVibration(context: Context, urgent: Boolean) {
        try {
            val pattern = if (urgent) {
                longArrayOf(0, 400, 300, 400, 300, 500, 600)
            } else {
                longArrayOf(0, 220, 180, 220)
            }
            val repeat = if (urgent) 0 else -1
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                val vm = context.getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as? VibratorManager
                vm?.defaultVibrator?.vibrate(VibrationEffect.createWaveform(pattern, repeat))
            } else {
                @Suppress("DEPRECATION")
                val v = context.getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    v?.vibrate(VibrationEffect.createWaveform(pattern, repeat))
                } else {
                    @Suppress("DEPRECATION")
                    v?.vibrate(pattern, repeat)
                }
            }
        } catch (_: Exception) {}
    }

    private fun startContinuousVibration(context: Context) {
        try {
            val pattern = longArrayOf(0, 500, 250, 500, 250, 700, 400)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                val vm = context.getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as? VibratorManager
                vm?.defaultVibrator?.vibrate(VibrationEffect.createWaveform(pattern, 0))
            } else {
                @Suppress("DEPRECATION")
                val v = context.getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    v?.vibrate(VibrationEffect.createWaveform(pattern, 0))
                } else {
                    @Suppress("DEPRECATION")
                    v?.vibrate(pattern, 0)
                }
            }
        } catch (_: Exception) {}
    }

    private fun stopVibration(context: Context) {
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                val vm = context.getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as? VibratorManager
                vm?.defaultVibrator?.cancel()
            } else {
                @Suppress("DEPRECATION")
                val v = context.getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
                v?.cancel()
            }
        } catch (_: Exception) {}
    }
}
