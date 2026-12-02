package com.example.safesolo

import android.Manifest
import android.annotation.SuppressLint
import android.content.Context
import android.content.pm.PackageManager
import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioRecord
import android.media.AudioTrack
import android.media.MediaRecorder
import android.media.audiofx.AcousticEchoCanceler
import android.media.audiofx.NoiseSuppressor
import android.util.Base64
import android.util.Log
import androidx.core.content.ContextCompat
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Full-duplex Android native 16kHz Mono PCM_16BIT Voice Call Engine.
 * Uses hardware AcousticEchoCanceler + NoiseSuppressor so two phones sitting next to
 * each other (e.g., Galaxy A53 <-> Galaxy A71) can talk cleanly over Socket.IO with zero
 * heavy native C++ WebRTC library bloat.
 */
object NativeVoiceCallEngine {
    private const val TAG = "NativeVoiceCallEngine"
    private const val SAMPLE_RATE = 16000
    // 100ms of 16kHz 16-bit mono PCM = 1600 samples = 3200 bytes
    private const val CHUNK_BYTES = 3200

    private val running = AtomicBoolean(false)
    @Volatile
    private var muted = false
    @Volatile
    private var speakerOn = false

    private var audioRecord: AudioRecord? = null
    private var audioTrack: AudioTrack? = null
    private var echoCanceler: AcousticEchoCanceler? = null
    private var noiseSuppressor: NoiseSuppressor? = null
    private var captureThread: Thread? = null
    private var playbackExecutor = Executors.newSingleThreadExecutor()
    private var appContext: Context? = null

    fun hasRecordPermission(context: Context): Boolean {
        return ContextCompat.checkSelfPermission(
            context,
            Manifest.permission.RECORD_AUDIO
        ) == PackageManager.PERMISSION_GRANTED
    }

    @SuppressLint("MissingPermission")
    fun start(context: Context, enableSpeaker: Boolean = false): Map<String, Any> {
        if (running.get()) {
            setSpeaker(context, enableSpeaker)
            return mapOf("started" to true, "alreadyRunning" to true, "sampleRate" to SAMPLE_RATE)
        }
        if (!hasRecordPermission(context)) {
            return mapOf("started" to false, "code" to "PERMISSION_DENIED")
        }

        appContext = context.applicationContext
        muted = false
        speakerOn = enableSpeaker

        return try {
            val audioManager = context.getSystemService(Context.AUDIO_SERVICE) as? AudioManager
            if (audioManager != null) {
                audioManager.mode = AudioManager.MODE_IN_COMMUNICATION
                @Suppress("DEPRECATION")
                audioManager.isSpeakerphoneOn = enableSpeaker
            }

            val minRecBuf = AudioRecord.getMinBufferSize(
                SAMPLE_RATE,
                AudioFormat.CHANNEL_IN_MONO,
                AudioFormat.ENCODING_PCM_16BIT
            )
            val recBufSize = maxOf(minRecBuf * 2, CHUNK_BYTES * 2)

            val record = AudioRecord(
                MediaRecorder.AudioSource.VOICE_COMMUNICATION,
                SAMPLE_RATE,
                AudioFormat.CHANNEL_IN_MONO,
                AudioFormat.ENCODING_PCM_16BIT,
                recBufSize
            )

            if (record.state != AudioRecord.STATE_INITIALIZED) {
                record.release()
                return mapOf("started" to false, "code" to "AUDIO_RECORD_INIT_FAILED")
            }

            val sessionId = record.audioSessionId
            try {
                if (AcousticEchoCanceler.isAvailable()) {
                    echoCanceler = AcousticEchoCanceler.create(sessionId)?.apply { enabled = true }
                }
            } catch (e: Exception) {
                Log.w(TAG, "AEC unavailable: ${e.message}")
            }
            try {
                if (NoiseSuppressor.isAvailable()) {
                    noiseSuppressor = NoiseSuppressor.create(sessionId)?.apply { enabled = true }
                }
            } catch (e: Exception) {
                Log.w(TAG, "NS unavailable: ${e.message}")
            }

            val minPlayBuf = AudioTrack.getMinBufferSize(
                SAMPLE_RATE,
                AudioFormat.CHANNEL_OUT_MONO,
                AudioFormat.ENCODING_PCM_16BIT
            )
            val playBufSize = maxOf(minPlayBuf * 2, CHUNK_BYTES * 2)

            val track = AudioTrack.Builder()
                .setAudioAttributes(
                    AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_VOICE_COMMUNICATION)
                        .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                        .build()
                )
                .setAudioFormat(
                    AudioFormat.Builder()
                        .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                        .setSampleRate(SAMPLE_RATE)
                        .setChannelMask(AudioFormat.CHANNEL_OUT_MONO)
                        .build()
                )
                .setBufferSizeInBytes(playBufSize)
                .setTransferMode(AudioTrack.MODE_STREAM)
                .build()

            if (track.state != AudioTrack.STATE_INITIALIZED) {
                track.release()
                record.release()
                return mapOf("started" to false, "code" to "AUDIO_TRACK_INIT_FAILED")
            }

            audioRecord = record
            audioTrack = track
            if (playbackExecutor.isShutdown) {
                playbackExecutor = Executors.newSingleThreadExecutor()
            }

            running.set(true)
            track.play()
            record.startRecording()

            captureThread = Thread({
                val buffer = ByteArray(CHUNK_BYTES)
                while (running.get()) {
                    try {
                        val readBytes = record.read(buffer, 0, buffer.size)
                        if (readBytes > 0 && !muted && running.get()) {
                            val slice = if (readBytes == buffer.size) buffer else buffer.copyOf(readBytes)
                            val b64 = Base64.encodeToString(slice, Base64.NO_WRAP)
                            WatchNativeBridgeBus.emitToFlutter(
                                mapOf(
                                    "sensorType" to "VOICE_CALL_AUDIO_CHUNK",
                                    "pcmBase64" to b64,
                                    "sampleRate" to SAMPLE_RATE,
                                    "timestamp" to System.currentTimeMillis()
                                )
                            )
                        }
                    } catch (e: Exception) {
                        if (running.get()) {
                            Log.w(TAG, "Audio capture loop error: ${e.message}")
                        }
                        break
                    }
                }
            }, "SafeSoloVoiceCapture").apply { start() }

            mapOf(
                "started" to true,
                "sampleRate" to SAMPLE_RATE,
                "aecEnabled" to (echoCanceler?.enabled == true),
                "nsEnabled" to (noiseSuppressor?.enabled == true)
            )
        } catch (e: Exception) {
            Log.e(TAG, "Failed starting NativeVoiceCallEngine: ${e.message}")
            stop(context)
            mapOf("started" to false, "code" to "START_EXCEPTION", "error" to (e.message ?: "error"))
        }
    }

    fun writeRemotePcmBase64(pcmBase64: String): Boolean {
        if (!running.get() || pcmBase64.isBlank()) return false
        val track = audioTrack ?: return false
        return try {
            val bytes = Base64.decode(pcmBase64, Base64.DEFAULT)
            if (bytes.isEmpty()) return false
            playbackExecutor.execute {
                try {
                    if (running.get() && track.playState == AudioTrack.PLAYSTATE_PLAYING) {
                        track.write(bytes, 0, bytes.size)
                    }
                } catch (e: Exception) {
                    Log.w(TAG, "AudioTrack write skipped: ${e.message}")
                }
            }
            true
        } catch (e: Exception) {
            Log.w(TAG, "Decode remote PCM failed: ${e.message}")
            false
        }
    }

    fun setMuted(isMuted: Boolean) {
        muted = isMuted
    }

    fun setSpeaker(context: Context?, enableSpeaker: Boolean) {
        speakerOn = enableSpeaker
        val ctx = context ?: appContext ?: return
        try {
            val audioManager = ctx.getSystemService(Context.AUDIO_SERVICE) as? AudioManager
            if (audioManager != null) {
                audioManager.mode = AudioManager.MODE_IN_COMMUNICATION
                @Suppress("DEPRECATION")
                audioManager.isSpeakerphoneOn = enableSpeaker
            }
        } catch (e: Exception) {
            Log.w(TAG, "setSpeaker failed: ${e.message}")
        }
    }

    fun stop(context: Context? = null) {
        running.set(false)
        muted = false
        try { captureThread?.interrupt() } catch (_: Exception) {}
        captureThread = null

        try { echoCanceler?.release() } catch (_: Exception) {}
        echoCanceler = null
        try { noiseSuppressor?.release() } catch (_: Exception) {}
        noiseSuppressor = null

        try { audioRecord?.stop() } catch (_: Exception) {}
        try { audioRecord?.release() } catch (_: Exception) {}
        audioRecord = null

        try { audioTrack?.pause() } catch (_: Exception) {}
        try { audioTrack?.flush() } catch (_: Exception) {}
        try { audioTrack?.stop() } catch (_: Exception) {}
        try { audioTrack?.release() } catch (_: Exception) {}
        audioTrack = null

        val ctx = context ?: appContext
        try {
            val audioManager = ctx?.getSystemService(Context.AUDIO_SERVICE) as? AudioManager
            if (audioManager != null) {
                @Suppress("DEPRECATION")
                audioManager.isSpeakerphoneOn = false
                audioManager.mode = AudioManager.MODE_NORMAL
            }
        } catch (_: Exception) {}
    }
}
