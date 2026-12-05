package com.example.safesolo

import android.Manifest
import android.annotation.SuppressLint
import android.content.Context
import android.content.pm.PackageManager
import android.graphics.ImageFormat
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
import android.util.Range
import android.util.Size
import androidx.core.content.ContextCompat
import java.io.ByteArrayOutputStream
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import kotlin.math.abs

/**
 * Nhóm 48 — Ultra-Sharp Native Camera2 Single-Pass HD Streamer (SafeCall Fallback + Field Hero + Blackbox):
 * - Chọn đúng kích thước 16:9 thật từ SCALER_STREAM_CONFIGURATION_MAP theo 3 mức: SD (640x360), HD (960x540), ULTRA (1280x720).
 * - Vá triệt để chuyển đổi YUV_420_888 -> NV21 theo đúng rowStride & pixelStride (không nhòe màu / không sọc xanh).
 * - Xoay trực tiếp mảng byte NV21 trong RAM và chỉ nén JPEG ĐÚNG 1 LẦN (Q=74..84), xóa hoàn toàn lỗi nén đúp Q=60 -> Q=55.
 * - Bật đầy đủ quang học 3A Camera2: TEMPLATE_RECORD, AF_CONTINUOUS_VIDEO, AE_ON, AWB_AUTO, chống rung Video Stabilization,
 *   dải FPS 15..30 chống nhòe chuyển động, cùng đèn Flash Torch và chuyển camera trước/sau bất đồng bộ an toàn.
 */
object FieldCameraStreamer {
    private const val TAG = "FieldCameraStreamer"

    data class QualitySpec(
        val code: String,
        val targetWidth: Int,
        val targetHeight: Int,
        val minFrameIntervalMs: Long,
        val jpegQuality: Int
    )

    private val PRESET_SD = QualitySpec("SD", 640, 360, 66L, 74)
    private val PRESET_HD = QualitySpec("HD", 960, 540, 55L, 80)
    private val PRESET_ULTRA = QualitySpec("ULTRA", 1280, 720, 50L, 84)

    private var cameraThread: HandlerThread? = null
    private var cameraHandler: Handler? = null
    private var cameraDevice: CameraDevice? = null
    private var captureSession: CameraCaptureSession? = null
    private var imageReader: ImageReader? = null
    private var activeCharacteristics: CameraCharacteristics? = null
    @Volatile
    private var closeLatch: CountDownLatch? = null

    @Volatile
    private var isStreaming = false
    @Volatile
    private var lastFrameEmitMs = 0L
    @Volatile
    private var latestEncodedFrameB64: String? = null
    @Volatile
    private var latestEncodedFrameBytes: ByteArray? = null
    @Volatile
    private var currentFacing: String = "back"
    @Volatile
    private var currentSensorOrientation: Int = 90
    @Volatile
    private var currentQuality: QualitySpec = PRESET_HD
    @Volatile
    private var currentTorchEnabled: Boolean = false
    @Volatile
    private var currentIncludeBase64: Boolean = true
    @Volatile
    private var activeWidth: Int = PRESET_HD.targetWidth
    @Volatile
    private var activeHeight: Int = PRESET_HD.targetHeight

    fun hasCameraPermission(context: Context): Boolean {
        return ContextCompat.checkSelfPermission(
            context,
            Manifest.permission.CAMERA
        ) == PackageManager.PERMISSION_GRANTED
    }

    private fun resolveQuality(raw: String?): QualitySpec {
        return when (raw?.trim()?.uppercase()) {
            "SD", "LOW" -> PRESET_SD
            "ULTRA", "FHD", "1080P" -> PRESET_ULTRA
            else -> PRESET_HD
        }
    }

    @SuppressLint("MissingPermission")
    fun start(
        context: Context,
        facing: String = "back",
        quality: String? = null,
        includeBase64: Boolean = true
    ): Map<String, Any> {
        val normalizedFacing = if (facing.equals("front", ignoreCase = true)) "front" else "back"
        val requestedSpec = if (quality != null) resolveQuality(quality) else currentQuality
        if (isStreaming) {
            if (currentFacing == normalizedFacing &&
                currentQuality.code == requestedSpec.code &&
                currentIncludeBase64 == includeBase64
            ) {
                return mapOf(
                    "started" to true,
                    "alreadyRunning" to true,
                    "facing" to currentFacing,
                    "quality" to currentQuality.code,
                    "width" to activeWidth,
                    "height" to activeHeight
                )
            }
            stopAndWait()
        }
        if (!hasCameraPermission(context)) {
            return mapOf("started" to false, "code" to "PERMISSION_DENIED")
        }
        val manager = context.getSystemService(Context.CAMERA_SERVICE) as? CameraManager
            ?: return mapOf("started" to false, "code" to "CAMERA_UNAVAILABLE")

        return try {
            val camId = selectCameraId(manager, normalizedFacing)
                ?: return mapOf("started" to false, "code" to "NO_CAMERA")
            val chars = manager.getCameraCharacteristics(camId)
            activeCharacteristics = chars
            currentFacing = normalizedFacing
            currentQuality = requestedSpec
            currentIncludeBase64 = includeBase64
            if (normalizedFacing == "front") currentTorchEnabled = false

            currentSensorOrientation = try {
                chars.get(CameraCharacteristics.SENSOR_ORIENTATION)
                    ?: if (normalizedFacing == "front") 270 else 90
            } catch (_: Exception) {
                if (normalizedFacing == "front") 270 else 90
            }

            val chosenSize = chooseOptimalYuvSize(chars, requestedSpec.targetWidth, requestedSpec.targetHeight)
            activeWidth = chosenSize.width
            activeHeight = chosenSize.height

            val thread = HandlerThread("SafeSoloFieldCamHD").apply { start() }
            cameraThread = thread
            val handler = Handler(thread.looper)
            cameraHandler = handler

            val reader = ImageReader.newInstance(activeWidth, activeHeight, ImageFormat.YUV_420_888, 3)
            imageReader = reader
            reader.setOnImageAvailableListener({ r ->
                val img = r.acquireLatestImage() ?: return@setOnImageAvailableListener
                try {
                    val now = System.currentTimeMillis()
                    val spec = currentQuality
                    if (now - lastFrameEmitMs >= spec.minFrameIntervalMs) {
                        lastFrameEmitMs = now
                        val jpegBytes = yuvToSinglePassJpegBytes(
                            image = img,
                            rotateDegrees = currentSensorOrientation,
                            quality = spec.jpegQuality
                        )
                        if (jpegBytes != null && jpegBytes.isNotEmpty()) {
                            latestEncodedFrameBytes = jpegBytes
                            val rotatedLandscape = currentSensorOrientation == 90 || currentSensorOrientation == 270
                            val outW = if (rotatedLandscape) img.height else img.width
                            val outH = if (rotatedLandscape) img.width else img.height
                            val payload = HashMap<String, Any>(8).apply {
                                put("sensorType", "FIELD_CAMERA_FRAME")
                                put("frameBytes", jpegBytes)
                                put("facing", currentFacing)
                                put("quality", spec.code)
                                put("width", outW)
                                put("height", outH)
                                put("timestamp", now)
                            }
                            if (currentIncludeBase64) {
                                val b64 = Base64.encodeToString(jpegBytes, Base64.NO_WRAP)
                                latestEncodedFrameB64 = b64
                                payload["frameBase64"] = b64
                            }
                            WatchNativeBridgeBus.emitCallMediaToFlutter(payload)
                        }
                    }
                } catch (e: Exception) {
                    Log.w(TAG, "HD frame encode skipped: ${e.message}")
                } finally {
                    img.close()
                }
            }, handler)

            isStreaming = true
            closeLatch = CountDownLatch(1)
            manager.openCamera(camId, object : CameraDevice.StateCallback() {
                override fun onOpened(camera: CameraDevice) {
                    if (!isStreaming) {
                        try { camera.close() } catch (_: Exception) {}
                        closeLatch?.countDown()
                        return
                    }
                    cameraDevice = camera
                    createCaptureSession(camera, reader, chars, handler)
                }

                override fun onClosed(camera: CameraDevice) {
                    closeLatch?.countDown()
                }

                override fun onDisconnected(camera: CameraDevice) {
                    stop()
                    closeLatch?.countDown()
                }

                override fun onError(camera: CameraDevice, error: Int) {
                    Log.e(TAG, "CameraDevice error=$error")
                    stop()
                    closeLatch?.countDown()
                }
            }, handler)

            mapOf(
                "started" to true,
                "width" to activeWidth,
                "height" to activeHeight,
                "quality" to currentQuality.code,
                "cameraId" to camId,
                "facing" to currentFacing
            )
        } catch (e: Exception) {
            Log.e(TAG, "Failed opening HD camera: ${e.message}")
            stop()
            mapOf("started" to false, "code" to "OPEN_FAILED", "error" to (e.message ?: "error"))
        }
    }

    fun setQualityPreset(context: Context, quality: String): Map<String, Any> {
        val next = resolveQuality(quality)
        currentQuality = next
        if (!isStreaming) {
            return mapOf("updated" to true, "quality" to next.code)
        }
        return start(context, currentFacing, next.code, currentIncludeBase64)
    }

    fun setTorch(enabled: Boolean): Boolean {
        if (currentFacing == "front") {
            currentTorchEnabled = false
            return false
        }
        currentTorchEnabled = enabled
        val cam = cameraDevice ?: return false
        val session = captureSession ?: return false
        val surface = imageReader?.surface ?: return false
        val chars = activeCharacteristics ?: return false
        val handler = cameraHandler ?: return false
        return try {
            val req = buildOpticalRequest(cam, surface, chars)
            session.setRepeatingRequest(req, null, handler)
            true
        } catch (e: Exception) {
            Log.w(TAG, "setTorch failed: ${e.message}")
            false
        }
    }

    fun switchCamera(context: Context): Map<String, Any> {
        val nextFacing = if (currentFacing == "front") "back" else "front"
        stopAndWait()
        return start(context, nextFacing, currentQuality.code, currentIncludeBase64)
    }

    private fun stopAndWait() {
        val latch = closeLatch
        val hadDevice = cameraDevice != null
        stop()
        if (hadDevice && latch != null) {
            try {
                latch.await(450L, TimeUnit.MILLISECONDS)
            } catch (_: InterruptedException) {}
        }
    }

    fun stop() {
        isStreaming = false
        currentTorchEnabled = false
        latestEncodedFrameB64 = null
        latestEncodedFrameBytes = null
        try { captureSession?.close() } catch (_: Exception) {}
        captureSession = null
        try { cameraDevice?.close() } catch (_: Exception) {}
        cameraDevice = null
        try { imageReader?.close() } catch (_: Exception) {}
        imageReader = null
        try { cameraThread?.quitSafely() } catch (_: Exception) {}
        cameraThread = null
        cameraHandler = null
        activeCharacteristics = null
    }

    /**
     * Silent one-shot Camera2 HD JPEG capture for Blackbox emergency evidence.
     * Reuses active live stream frame when streaming is already running; otherwise warms up 3 frames for 3A focus/exposure.
     */
    @SuppressLint("MissingPermission")
    fun captureSingleJpegBase64(context: Context, onComplete: (String?) -> Unit) {
        val activeB64 = latestEncodedFrameB64
        if (isStreaming && !activeB64.isNullOrBlank()) {
            onComplete(activeB64)
            return
        }
        val activeBytes = latestEncodedFrameBytes
        if (isStreaming && activeBytes != null && activeBytes.isNotEmpty()) {
            onComplete(Base64.encodeToString(activeBytes, Base64.NO_WRAP))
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

        val chars = try { manager.getCameraCharacteristics(camId) } catch (_: Exception) { null }
        val sensorOri = chars?.get(CameraCharacteristics.SENSOR_ORIENTATION) ?: 90
        val snapSize = if (chars != null) chooseOptimalYuvSize(chars, 960, 540) else Size(640, 480)

        val snapThread = HandlerThread("SafeSoloBlackboxSnapHD").apply { start() }
        val snapHandler = Handler(snapThread.looper)
        val done = java.util.concurrent.atomic.AtomicBoolean(false)
        val frameCount = java.util.concurrent.atomic.AtomicInteger(0)
        var snapDevice: CameraDevice? = null
        var snapSession: CameraCaptureSession? = null
        val snapReader = ImageReader.newInstance(snapSize.width, snapSize.height, ImageFormat.YUV_420_888, 3)

        fun finish(resultB64: String?) {
            if (!done.compareAndSet(false, true)) return
            try { snapSession?.close() } catch (_: Exception) {}
            try { snapDevice?.close() } catch (_: Exception) {}
            try { snapReader.close() } catch (_: Exception) {}
            try { snapThread.quitSafely() } catch (_: Exception) {}
            onComplete(resultB64)
        }

        snapHandler.postDelayed({ finish(null) }, 3000L)

        snapReader.setOnImageAvailableListener({ r ->
            val img = r.acquireLatestImage() ?: return@setOnImageAvailableListener
            try {
                // Skip first 2 frames so auto-exposure/focus converges instead of dark blurry frame 0
                if (frameCount.incrementAndGet() < 3) return@setOnImageAvailableListener
                val bytes = yuvToSinglePassJpegBytes(img, rotateDegrees = sensorOri, quality = 82)
                if (bytes != null && bytes.isNotEmpty()) {
                    finish(Base64.encodeToString(bytes, Base64.NO_WRAP))
                }
            } catch (e: Exception) {
                Log.w(TAG, "Blackbox HD snap failed: ${e.message}")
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
                                        val req = camera.createCaptureRequest(CameraDevice.TEMPLATE_PREVIEW).apply {
                                            addTarget(surface)
                                            set(CaptureRequest.CONTROL_MODE, CaptureRequest.CONTROL_MODE_AUTO)
                                            set(CaptureRequest.CONTROL_AE_MODE, CaptureRequest.CONTROL_AE_MODE_ON)
                                            set(CaptureRequest.CONTROL_AWB_MODE, CaptureRequest.CONTROL_AWB_MODE_AUTO)
                                            set(CaptureRequest.CONTROL_AF_MODE, CaptureRequest.CONTROL_AF_MODE_CONTINUOUS_PICTURE)
                                        }.build()
                                        session.setRepeatingRequest(req, null, snapHandler)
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

                override fun onDisconnected(camera: CameraDevice) { finish(null) }
                override fun onError(camera: CameraDevice, error: Int) { finish(null) }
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

    /**
     * Chọn kích thước YUV_420_888 thật từ HAL gần nhất với mục tiêu 16:9 (tránh phóng to 7.5x từ 320x240).
     */
    private fun chooseOptimalYuvSize(
        chars: CameraCharacteristics,
        targetW: Int,
        targetH: Int
    ): Size {
        val map = chars.get(CameraCharacteristics.SCALER_STREAM_CONFIGURATION_MAP)
            ?: return Size(targetW, targetH)
        val supported = map.getOutputSizes(ImageFormat.YUV_420_888)
        if (supported.isNullOrEmpty()) return Size(targetW, targetH)

        val targetRatio = targetW.toDouble() / targetH.toDouble()
        val candidates = supported.filter { it.width in 480..1280 && it.height in 320..960 }
            .ifEmpty { supported.toList() }

        return candidates.minByOrNull { s ->
            val ratioPenalty = abs((s.width.toDouble() / s.height.toDouble()) - targetRatio) * 1500.0
            val sizeDiff = abs(s.width - targetW) + abs(s.height - targetH)
            ratioPenalty + sizeDiff
        } ?: Size(targetW, targetH)
    }

    private fun buildOpticalRequest(
        camera: CameraDevice,
        surface: android.view.Surface,
        chars: CameraCharacteristics
    ): CaptureRequest {
        val afModes = chars.get(CameraCharacteristics.CONTROL_AF_AVAILABLE_MODES) ?: intArrayOf()
        val bestAfMode = when {
            afModes.contains(CaptureRequest.CONTROL_AF_MODE_CONTINUOUS_VIDEO) ->
                CaptureRequest.CONTROL_AF_MODE_CONTINUOUS_VIDEO
            afModes.contains(CaptureRequest.CONTROL_AF_MODE_CONTINUOUS_PICTURE) ->
                CaptureRequest.CONTROL_AF_MODE_CONTINUOUS_PICTURE
            afModes.contains(CaptureRequest.CONTROL_AF_MODE_AUTO) ->
                CaptureRequest.CONTROL_AF_MODE_AUTO
            else -> CaptureRequest.CONTROL_AF_MODE_OFF
        }

        val fpsRanges = chars.get(CameraCharacteristics.CONTROL_AE_AVAILABLE_TARGET_FPS_RANGES)
        val bestFpsRange: Range<Int>? = fpsRanges?.filter { it.upper >= 24 && it.lower >= 12 }
            ?.minByOrNull { abs(it.upper - 30) * 10 + abs(it.lower - 15) }
            ?: fpsRanges?.maxByOrNull { it.upper }

        val stabModes = chars.get(CameraCharacteristics.CONTROL_AVAILABLE_VIDEO_STABILIZATION_MODES) ?: intArrayOf()
        val supportsStab = stabModes.contains(CaptureRequest.CONTROL_VIDEO_STABILIZATION_MODE_ON)

        val edgeModes = chars.get(CameraCharacteristics.EDGE_AVAILABLE_EDGE_MODES) ?: intArrayOf()
        val nrModes = chars.get(CameraCharacteristics.NOISE_REDUCTION_AVAILABLE_NOISE_REDUCTION_MODES) ?: intArrayOf()

        return camera.createCaptureRequest(CameraDevice.TEMPLATE_RECORD).apply {
            addTarget(surface)
            set(CaptureRequest.CONTROL_MODE, CaptureRequest.CONTROL_MODE_AUTO)
            set(CaptureRequest.CONTROL_AF_MODE, bestAfMode)
            set(CaptureRequest.CONTROL_AE_MODE, CaptureRequest.CONTROL_AE_MODE_ON)
            set(CaptureRequest.CONTROL_AWB_MODE, CaptureRequest.CONTROL_AWB_MODE_AUTO)
            set(CaptureRequest.CONTROL_AE_ANTIBANDING_MODE, CaptureRequest.CONTROL_AE_ANTIBANDING_MODE_AUTO)
            bestFpsRange?.let { set(CaptureRequest.CONTROL_AE_TARGET_FPS_RANGE, it) }
            if (supportsStab) {
                set(CaptureRequest.CONTROL_VIDEO_STABILIZATION_MODE, CaptureRequest.CONTROL_VIDEO_STABILIZATION_MODE_ON)
            }
            if (edgeModes.contains(CaptureRequest.EDGE_MODE_FAST)) {
                set(CaptureRequest.EDGE_MODE, CaptureRequest.EDGE_MODE_FAST)
            }
            if (nrModes.contains(CaptureRequest.NOISE_REDUCTION_MODE_FAST)) {
                set(CaptureRequest.NOISE_REDUCTION_MODE, CaptureRequest.NOISE_REDUCTION_MODE_FAST)
            }
            if (currentTorchEnabled && currentFacing == "back") {
                set(CaptureRequest.FLASH_MODE, CaptureRequest.FLASH_MODE_TORCH)
            } else {
                set(CaptureRequest.FLASH_MODE, CaptureRequest.FLASH_MODE_OFF)
            }
        }.build()
    }

    private fun createCaptureSession(
        camera: CameraDevice,
        reader: ImageReader,
        chars: CameraCharacteristics,
        handler: Handler
    ) {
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
                            val req = buildOpticalRequest(camera, surface, chars)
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

    /**
     * Chuyển YUV_420_888 -> NV21 đúng chuẩn theo rowStride & pixelStride (không bỏ qua padding HAL).
     */
    private fun yuv420888ToNv21(image: Image): ByteArray {
        val width = image.width
        val height = image.height
        val ySize = width * height
        val uvSize = ySize / 2
        val nv21 = ByteArray(ySize + uvSize)

        val yPlane = image.planes[0]
        val uPlane = image.planes[1]
        val vPlane = image.planes[2]

        val yBuffer = yPlane.buffer
        val uBuffer = uPlane.buffer
        val vBuffer = vPlane.buffer

        val yRowStride = yPlane.rowStride
        val yPixelStride = yPlane.pixelStride
        var dstPos = 0

        if (yPixelStride == 1 && yRowStride == width) {
            yBuffer.get(nv21, 0, ySize)
            dstPos = ySize
        } else {
            val rowData = ByteArray(yRowStride)
            for (row in 0 until height) {
                val len = minOf(yRowStride, yBuffer.remaining())
                yBuffer.get(rowData, 0, len)
                if (yPixelStride == 1) {
                    System.arraycopy(rowData, 0, nv21, dstPos, width)
                    dstPos += width
                } else {
                    for (col in 0 until width) {
                        nv21[dstPos++] = rowData[col * yPixelStride]
                    }
                }
            }
        }

        val chromaHeight = height / 2
        val chromaWidth = width / 2
        val uRowStride = uPlane.rowStride
        val vRowStride = vPlane.rowStride
        val uPixelStride = uPlane.pixelStride
        val vPixelStride = vPlane.pixelStride

        val uRow = ByteArray(uRowStride)
        val vRow = ByteArray(vRowStride)
        for (row in 0 until chromaHeight) {
            val uLen = minOf(uRowStride, uBuffer.remaining())
            val vLen = minOf(vRowStride, vBuffer.remaining())
            if (uLen > 0) uBuffer.get(uRow, 0, uLen)
            if (vLen > 0) vBuffer.get(vRow, 0, vLen)
            for (col in 0 until chromaWidth) {
                val vIdx = col * vPixelStride
                val uIdx = col * uPixelStride
                if (dstPos + 1 < nv21.size) {
                    nv21[dstPos++] = if (vIdx < vLen) vRow[vIdx] else 128.toByte()
                    nv21[dstPos++] = if (uIdx < uLen) uRow[uIdx] else 128.toByte()
                }
            }
        }

        return nv21
    }

    /**
     * Xoay trực tiếp mảng byte NV21 (0 / 90 / 180 / 270 độ) không giải nén Bitmap -> giữ 100% độ sắc nét!
     */
    private fun rotateNv21(data: ByteArray, width: Int, height: Int, degrees: Int): Triple<ByteArray, Int, Int> {
        val norm = ((degrees % 360) + 360) % 360
        if (norm == 0) return Triple(data, width, height)

        val frameSize = width * height
        if (norm == 180) {
            val out = ByteArray(data.size)
            for (i in 0 until frameSize) {
                out[frameSize - 1 - i] = data[i]
            }
            var dst = frameSize
            var src = data.size - 2
            while (src >= frameSize && dst + 1 < out.size) {
                out[dst++] = data[src]
                out[dst++] = data[src + 1]
                src -= 2
            }
            return Triple(out, width, height)
        }

        val out = ByteArray(data.size)
        val newW = height
        val newH = width

        if (norm == 90) {
            var idx = 0
            for (x in 0 until width) {
                for (y in height - 1 downTo 0) {
                    out[idx++] = data[y * width + x]
                }
            }
            var uvIdx = frameSize
            for (x in 0 until width step 2) {
                for (y in height / 2 - 1 downTo 0) {
                    val srcPos = frameSize + y * width + x
                    out[uvIdx++] = data[srcPos]
                    out[uvIdx++] = data[srcPos + 1]
                }
            }
        } else { // 270
            var idx = 0
            for (x in width - 1 downTo 0) {
                for (y in 0 until height) {
                    out[idx++] = data[y * width + x]
                }
            }
            var uvIdx = frameSize
            for (x in width - 2 downTo 0 step 2) {
                for (y in 0 until height / 2) {
                    val srcPos = frameSize + y * width + x
                    out[uvIdx++] = data[srcPos]
                    out[uvIdx++] = data[srcPos + 1]
                }
            }
        }
        return Triple(out, newW, newH)
    }

    /**
     * Nén JPEG ĐÚNG 1 LẦN DUY NHẤT (Single-Pass) sau khi xoay trực tiếp NV21.
     */
    private fun yuvToSinglePassJpegBytes(
        image: Image,
        rotateDegrees: Int = 90,
        quality: Int = 80
    ): ByteArray? {
        val nv21 = yuv420888ToNv21(image)
        val (rotated, outW, outH) = rotateNv21(nv21, image.width, image.height, rotateDegrees)
        val out = ByteArrayOutputStream(32 * 1024)
        val yuv = YuvImage(rotated, ImageFormat.NV21, outW, outH, null)
        yuv.compressToJpeg(Rect(0, 0, outW, outH), quality.coerceIn(60, 92), out)
        return out.toByteArray()
    }
}
