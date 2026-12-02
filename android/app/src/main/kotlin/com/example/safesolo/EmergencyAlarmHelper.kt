package com.example.safesolo

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraManager
import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioTrack
import android.media.Ringtone
import android.media.RingtoneManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.speech.tts.TextToSpeech
import android.util.Log
import androidx.core.app.NotificationCompat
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
    private const val FULLSCREEN_CHANNEL_ID = "safesolo_emergency_fullscreen_v22"

    @Volatile
    private var isSirenRunning = false
    @Volatile
    private var isStrobeRunning = false
    @Volatile
    private var isBystanderSpeaking = false

    private var sirenThread: Thread? = null
    private var strobeThread: Thread? = null
    private var audioTrack: AudioTrack? = null
    private var previousAlarmVolume: Int = -1
    private var activeRingtone: Ringtone? = null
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
                            engine.language = Locale("vi", "VN")
                            engine.speak(msgVi, TextToSpeech.QUEUE_FLUSH, null, "safesolo_vi_$toggle")
                        } else {
                            engine.language = Locale.US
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

        if (tts != null && ttsReady) {
            speakLoop()
            return true
        }

        tts = TextToSpeech(appCtx) { status ->
            if (status == TextToSpeech.SUCCESS) {
                ttsReady = true
                tts?.setSpeechRate(0.95f)
                if (isBystanderSpeaking) speakLoop()
            } else {
                Log.w(TAG, "TTS init failed status=$status")
            }
        }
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
        return try {
            val uri = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE)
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
            val channel = NotificationChannel(
                FULLSCREEN_CHANNEL_ID,
                "SafeSolo Báo Động Khẩn Cấp Toàn Màn Hình",
                NotificationManager.IMPORTANCE_HIGH
            ).apply {
                description = "Đánh thức màn hình và báo động ngay khi phát hiện SOS, Té ngã hoặc Đột quỵ"
                enableVibration(true)
                vibrationPattern = longArrayOf(0, 600, 250, 600, 250, 800)
                lockscreenVisibility = android.app.Notification.VISIBILITY_PUBLIC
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
