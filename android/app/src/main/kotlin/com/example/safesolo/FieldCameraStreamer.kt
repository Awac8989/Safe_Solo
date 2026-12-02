package com.example.safesolo

import android.Manifest
import android.annotation.SuppressLint
import android.content.Context
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.ImageFormat
import android.graphics.Matrix
import android.graphics.Rect
import android.graphics.YuvImage
import android.hardware.camera2.CameraCaptureSession
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraDevice
import android.hardware.camera2.CameraManager
import android.hardware.camera2.CaptureRequest
import android.media.Image
import android.media.ImageReader
import android.os.Handler
import android.os.HandlerThread
import android.util.Base64
import android.util.Log
import androidx.core.content.ContextCompat
import java.io.ByteArrayOutputStream

/**
 * Lightweight native Camera2 streamer for Field Hero live video -> WebRTC/Socket.IO relay
 * without pulling heavy native C++ WebRTC AARs. Streams 320x240 JPEG frames (~8 fps) safely.
 */
object FieldCameraStreamer {
    private const val TAG = "FieldCameraStreamer"
    private const val WIDTH = 320
    private const val HEIGHT = 240
    private const val MIN_FRAME_INTERVAL_MS = 125L

    private var cameraThread: HandlerThread? = null
    private var cameraHandler: Handler? = null
    private var cameraDevice: CameraDevice? = null
    private var captureSession: CameraCaptureSession? = null
    private var imageReader: ImageReader? = null
    @Volatile
    private var isStreaming = false
    @Volatile
    private var lastFrameEmitMs = 0L
    @Volatile
    private var latestEncodedFrameB64: String? = null
    @Volatile
    private var currentFacing: String = "back"
    @Volatile
    private var currentSensorOrientation: Int = 90

    fun hasCameraPermission(context: Context): Boolean {
        return ContextCompat.checkSelfPermission(
            context,
            Manifest.permission.CAMERA
        ) == PackageManager.PERMISSION_GRANTED
    }

    @SuppressLint("MissingPermission")
    fun start(context: Context, facing: String = "back"): Map<String, Any> {
        val normalizedFacing = if (facing.equals("front", ignoreCase = true)) "front" else "back"
        if (isStreaming) {
            if (currentFacing == normalizedFacing) {
                return mapOf("started" to true, "alreadyRunning" to true, "facing" to currentFacing)
            }
            stop()
        }
        if (!hasCameraPermission(context)) {
            return mapOf("started" to false, "code" to "PERMISSION_DENIED")
        }
        val manager = context.getSystemService(Context.CAMERA_SERVICE) as? CameraManager
            ?: return mapOf("started" to false, "code" to "CAMERA_UNAVAILABLE")

        return try {
            val camId = selectCameraId(manager, normalizedFacing)
                ?: return mapOf("started" to false, "code" to "NO_CAMERA")
            currentFacing = normalizedFacing
            currentSensorOrientation = try {
                manager.getCameraCharacteristics(camId)
                    .get(CameraCharacteristics.SENSOR_ORIENTATION) ?: if (normalizedFacing == "front") 270 else 90
            } catch (_: Exception) {
                if (normalizedFacing == "front") 270 else 90
            }

            val thread = HandlerThread("SafeSoloFieldCam").apply { start() }
            cameraThread = thread
            val handler = Handler(thread.looper)
            cameraHandler = handler

            val reader = ImageReader.newInstance(WIDTH, HEIGHT, ImageFormat.YUV_420_888, 2)
            imageReader = reader
            reader.setOnImageAvailableListener({ r ->
                val img = r.acquireLatestImage() ?: return@setOnImageAvailableListener
                try {
                    val now = System.currentTimeMillis()
                    if (now - lastFrameEmitMs >= MIN_FRAME_INTERVAL_MS) {
                        lastFrameEmitMs = now
                        val b64 = yuvToBase64Jpeg(
                            img,
                            rotateDegrees = currentSensorOrientation,
                            mirrorHorizontal = currentFacing == "front"
                        )
                        if (b64 != null) {
                            latestEncodedFrameB64 = b64
                            WatchNativeBridgeBus.emitToFlutter(
                                mapOf(
                                    "sensorType" to "FIELD_CAMERA_FRAME",
                                    "frameBase64" to b64,
                                    "facing" to currentFacing,
                                    "width" to img.width,
                                    "height" to img.height,
                                    "timestamp" to now
                                )
                            )
                        }
                    }
                } catch (e: Exception) {
                    Log.w(TAG, "Frame encode skipped: ${e.message}")
                } finally {
                    img.close()
                }
            }, handler)

            isStreaming = true
            manager.openCamera(camId, object : CameraDevice.StateCallback() {
                override fun onOpened(camera: CameraDevice) {
                    cameraDevice = camera
                    createCaptureSession(camera, reader, handler)
                }

                override fun onDisconnected(camera: CameraDevice) {
                    stop()
                }

                override fun onError(camera: CameraDevice, error: Int) {
                    Log.e(TAG, "CameraDevice error=$error")
                    stop()
                }
            }, handler)

            mapOf(
                "started" to true,
                "width" to WIDTH,
                "height" to HEIGHT,
                "cameraId" to camId,
                "facing" to currentFacing
            )
        } catch (e: Exception) {
            Log.e(TAG, "Failed opening camera: ${e.message}")
            stop()
            mapOf("started" to false, "code" to "OPEN_FAILED", "error" to (e.message ?: "error"))
        }
    }

    fun switchCamera(context: Context): Map<String, Any> {
        val nextFacing = if (currentFacing == "front") "back" else "front"
        stop()
        return start(context, nextFacing)
    }

    fun stop() {
        isStreaming = false
        latestEncodedFrameB64 = null
        try { captureSession?.close() } catch (_: Exception) {}
        captureSession = null
        try { cameraDevice?.close() } catch (_: Exception) {}
        cameraDevice = null
        try { imageReader?.close() } catch (_: Exception) {}
        imageReader = null
        try { cameraThread?.quitSafely() } catch (_: Exception) {}
        cameraThread = null
        cameraHandler = null
    }

    /**
     * Silent one-shot Camera2 JPEG capture for Blackbox emergency evidence.
     * Reuses active live stream frame when WebRTC streaming is already running.
     */
    @SuppressLint("MissingPermission")
    fun captureSingleJpegBase64(context: Context, onComplete: (String?) -> Unit) {
        val activeFrame = latestEncodedFrameB64
        if (isStreaming && !activeFrame.isNullOrBlank()) {
            onComplete(activeFrame)
            return
        }
        if (isStreaming || !hasCameraPermission(context)) {
            onComplete(null)
            return
        }
        val manager = context.getSystemService(Context.CAMERA_SERVICE) as? CameraManager
        val camId = if (manager != null) selectCameraId(manager) else null
        if (manager == null || camId == null) {
            onComplete(null)
            return
        }

        val snapThread = HandlerThread("SafeSoloBlackboxSnap").apply { start() }
        val snapHandler = Handler(snapThread.looper)
        val done = java.util.concurrent.atomic.AtomicBoolean(false)
        var snapDevice: CameraDevice? = null
        var snapSession: CameraCaptureSession? = null
        val snapReader = ImageReader.newInstance(WIDTH, HEIGHT, ImageFormat.YUV_420_888, 2)

        fun finish(resultB64: String?) {
            if (!done.compareAndSet(false, true)) return
            try { snapSession?.close() } catch (_: Exception) {}
            try { snapDevice?.close() } catch (_: Exception) {}
            try { snapReader.close() } catch (_: Exception) {}
            try { snapThread.quitSafely() } catch (_: Exception) {}
            onComplete(resultB64)
        }

        snapHandler.postDelayed({ finish(null) }, 2500L)

        snapReader.setOnImageAvailableListener({ r ->
            val img = r.acquireLatestImage() ?: return@setOnImageAvailableListener
            try {
                val b64 = yuvToBase64Jpeg(img)
                if (!b64.isNullOrBlank()) {
                    finish(b64)
                }
            } catch (e: Exception) {
                Log.w(TAG, "Blackbox snap encode failed: ${e.message}")
            } finally {
                img.close()
            }
        }, snapHandler)

        try {
            manager.openCamera(camId, object : CameraDevice.StateCallback() {
                override fun onOpened(camera: CameraDevice) {
                    snapDevice = camera
                    try {
                        val surface = snapReader.surface
                        @Suppress("DEPRECATION")
                        camera.createCaptureSession(
                            listOf(surface),
                            object : CameraCaptureSession.StateCallback() {
                                override fun onConfigured(session: CameraCaptureSession) {
                                    if (done.get()) return
                                    snapSession = session
                                    try {
                                        val req = camera.createCaptureRequest(CameraDevice.TEMPLATE_STILL_CAPTURE).apply {
                                            addTarget(surface)
                                            set(CaptureRequest.CONTROL_MODE, CaptureRequest.CONTROL_MODE_AUTO)
                                        }.build()
                                        session.capture(req, null, snapHandler)
                                    } catch (e: Exception) {
                                        finish(null)
                                    }
                                }

                                override fun onConfigureFailed(session: CameraCaptureSession) {
                                    finish(null)
                                }
                            },
                            snapHandler
                        )
                    } catch (e: Exception) {
                        finish(null)
                    }
                }

                override fun onDisconnected(camera: CameraDevice) {
                    finish(null)
                }

                override fun onError(camera: CameraDevice, error: Int) {
                    finish(null)
                }
            }, snapHandler)
        } catch (e: Exception) {
            finish(null)
        }
    }

    private fun selectCameraId(manager: CameraManager, facing: String = "back"): String? {
        val target = if (facing == "front") {
            CameraCharacteristics.LENS_FACING_FRONT
        } else {
            CameraCharacteristics.LENS_FACING_BACK
        }
        for (id in manager.cameraIdList) {
            val chars = manager.getCameraCharacteristics(id)
            val lensFacing = chars.get(CameraCharacteristics.LENS_FACING)
            if (lensFacing == target) return id
        }
        return manager.cameraIdList.firstOrNull()
    }

    private fun createCaptureSession(camera: CameraDevice, reader: ImageReader, handler: Handler) {
        try {
            val surface = reader.surface
            @Suppress("DEPRECATION")
            camera.createCaptureSession(
                listOf(surface),
                object : CameraCaptureSession.StateCallback() {
                    override fun onConfigured(session: CameraCaptureSession) {
                        if (!isStreaming) return
                        captureSession = session
                        try {
                            val req = camera.createCaptureRequest(CameraDevice.TEMPLATE_PREVIEW).apply {
                                addTarget(surface)
                                set(CaptureRequest.CONTROL_MODE, CaptureRequest.CONTROL_MODE_AUTO)
                            }.build()
                            session.setRepeatingRequest(req, null, handler)
                        } catch (e: Exception) {
                            Log.w(TAG, "setRepeatingRequest failed: ${e.message}")
                        }
                    }

                    override fun onConfigureFailed(session: CameraCaptureSession) {
                        Log.e(TAG, "CaptureSession configure failed")
                        stop()
                    }
                },
                handler
            )
        } catch (e: Exception) {
            Log.e(TAG, "createCaptureSession failed: ${e.message}")
            stop()
        }
    }

    private fun yuvToBase64Jpeg(
        image: Image,
        rotateDegrees: Int = 90,
        mirrorHorizontal: Boolean = false
    ): String? {
        val yPlane = image.planes[0]
        val uPlane = image.planes[1]
        val vPlane = image.planes[2]

        val ySize = yPlane.buffer.remaining()
        val uSize = uPlane.buffer.remaining()
        val vSize = vPlane.buffer.remaining()

        val nv21 = ByteArray(ySize + uSize + vSize)
        yPlane.buffer.get(nv21, 0, ySize)
        vPlane.buffer.get(nv21, ySize, vSize)
        uPlane.buffer.get(nv21, ySize + vSize, uSize)

        val rawOut = ByteArrayOutputStream()
        val yuv = YuvImage(nv21, ImageFormat.NV21, image.width, image.height, null)
        yuv.compressToJpeg(Rect(0, 0, image.width, image.height), 60, rawOut)
        val rawBytes = rawOut.toByteArray()

        if (rotateDegrees == 0 && !mirrorHorizontal) {
            return Base64.encodeToString(rawBytes, Base64.NO_WRAP)
        }

        val srcBitmap = BitmapFactory.decodeByteArray(rawBytes, 0, rawBytes.size)
            ?: return Base64.encodeToString(rawBytes, Base64.NO_WRAP)
        val matrix = Matrix().apply {
            if (rotateDegrees != 0) postRotate(rotateDegrees.toFloat())
            if (mirrorHorizontal) postScale(-1f, 1f)
        }
        val rotated = Bitmap.createBitmap(
            srcBitmap, 0, 0, srcBitmap.width, srcBitmap.height, matrix, true
        )
        srcBitmap.recycle()
        val finalOut = ByteArrayOutputStream()
        rotated.compress(Bitmap.CompressFormat.JPEG, 55, finalOut)
        rotated.recycle()
        return Base64.encodeToString(finalOut.toByteArray(), Base64.NO_WRAP)
    }
}
