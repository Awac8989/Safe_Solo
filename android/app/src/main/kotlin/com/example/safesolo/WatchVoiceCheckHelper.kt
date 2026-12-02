package com.example.safesolo

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.media.AudioFormat
import android.media.AudioRecord
import android.media.MediaRecorder
import android.util.Log
import androidx.core.content.ContextCompat
import java.util.concurrent.Executors
import kotlin.math.log10
import kotlin.math.sqrt

/**
 * Offline acoustic voice analyzer for Galaxy Watch 5 BE-FAST Speech & Reaction Check.
 * Uses real Watch microphone (16kHz PCM_16BIT) to measure voice energy (dBFS),
 * active speech ratio, reaction latency, and hesitation pauses with zero cloud dependency.
 */
object WatchVoiceCheckHelper {
    private const val TAG = "WatchVoiceCheck"
    private const val SAMPLE_RATE = 16000
    private val executor = Executors.newSingleThreadExecutor()

    fun hasRecordPermission(context: Context): Boolean {
        return ContextCompat.checkSelfPermission(
            context,
            Manifest.permission.RECORD_AUDIO
        ) == PackageManager.PERMISSION_GRANTED
    }

    fun recordAndAnalyze(
        context: Context,
        durationMs: Int = 4000,
        callback: (Map<String, Any>) -> Unit
    ) {
        if (!hasRecordPermission(context)) {
            callback(
                mapOf(
                    "success" to false,
                    "error" to "PERMISSION_DENIED",
                    "hasVoice" to false,
                    "voiceEnergyDb" to -90.0,
                    "speechRatio" to 0.0,
                    "firstVoiceDelayMs" to -1,
                    "pauseTransitions" to 0
                )
            )
            return
        }

        executor.execute {
            val clampedDuration = durationMs.coerceIn(1500, 8000)
            val minBuf = AudioRecord.getMinBufferSize(
                SAMPLE_RATE,
                AudioFormat.CHANNEL_IN_MONO,
                AudioFormat.ENCODING_PCM_16BIT
            )
            if (minBuf <= 0) {
                callback(mapOf("success" to false, "error" to "UNSUPPORTED_AUDIO", "hasVoice" to false))
                return@execute
            }

            var recorder: AudioRecord? = null
            try {
                recorder = AudioRecord(
                    MediaRecorder.AudioSource.VOICE_RECOGNITION,
                    SAMPLE_RATE,
                    AudioFormat.CHANNEL_IN_MONO,
                    AudioFormat.ENCODING_PCM_16BIT,
                    maxOf(minBuf * 2, SAMPLE_RATE / 2)
                )
                if (recorder.state != AudioRecord.STATE_INITIALIZED) {
                    recorder.release()
                    recorder = AudioRecord(
                        MediaRecorder.AudioSource.MIC,
                        SAMPLE_RATE,
                        AudioFormat.CHANNEL_IN_MONO,
                        AudioFormat.ENCODING_PCM_16BIT,
                        maxOf(minBuf * 2, SAMPLE_RATE / 2)
                    )
                }
                if (recorder.state != AudioRecord.STATE_INITIALIZED) {
                    callback(mapOf("success" to false, "error" to "INIT_FAILED", "hasVoice" to false))
                    return@execute
                }

                recorder.startRecording()
                val frameSamples = SAMPLE_RATE / 20 // 50ms frame = 800 samples
                val buffer = ShortArray(frameSamples)
                val totalFrames = (clampedDuration / 50).coerceAtLeast(10)

                var activeFrames = 0
                var peakDb = -90.0
                var activeDbSum = 0.0
                var firstVoiceDelayMs = -1
                var prevActive = false
                var pauseTransitions = 0
                var readFrames = 0

                val startMs = System.currentTimeMillis()
                while (readFrames < totalFrames) {
                    val count = recorder.read(buffer, 0, frameSamples)
                    if (count <= 0) break
                    var sqSum = 0.0
                    for (i in 0 until count) {
                        val norm = buffer[i] / 32768.0
                        sqSum += norm * norm
                    }
                    val rms = sqrt(sqSum / count.toDouble())
                    val db = if (rms > 1e-6) 20.0 * log10(rms) else -90.0
                    if (db > peakDb) peakDb = db

                    val isActive = db > -38.0
                    if (isActive) {
                        activeFrames++
                        activeDbSum += db
                        if (firstVoiceDelayMs < 0) {
                            firstVoiceDelayMs = (System.currentTimeMillis() - startMs).toInt()
                        }
                    }
                    if (prevActive && !isActive) {
                        pauseTransitions++
                    }
                    prevActive = isActive
                    readFrames++
                }

                val speechRatio = if (readFrames > 0) activeFrames.toDouble() / readFrames else 0.0
                val meanActiveDb = if (activeFrames > 0) activeDbSum / activeFrames else peakDb
                val hasVoice = speechRatio >= 0.12 && peakDb > -38.0

                callback(
                    mapOf(
                        "success" to true,
                        "hasVoice" to hasVoice,
                        "voiceEnergyDb" to ((meanActiveDb * 10).toInt() / 10.0),
                        "peakEnergyDb" to ((peakDb * 10).toInt() / 10.0),
                        "speechRatio" to ((speechRatio * 100).toInt() / 100.0),
                        "firstVoiceDelayMs" to firstVoiceDelayMs,
                        "pauseTransitions" to pauseTransitions,
                        "durationMs" to clampedDuration
                    )
                )
            } catch (e: Exception) {
                Log.e(TAG, "Voice check error", e)
                callback(
                    mapOf(
                        "success" to false,
                        "error" to (e.message ?: "AUDIO_ERROR"),
                        "hasVoice" to false
                    )
                )
            } finally {
                try {
                    recorder?.stop()
                } catch (_: Exception) {}
                try {
                    recorder?.release()
                } catch (_: Exception) {}
            }
        }
    }
}
