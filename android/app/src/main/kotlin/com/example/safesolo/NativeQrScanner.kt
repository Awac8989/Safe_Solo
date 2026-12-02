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
import android.hardware.camera2.CameraMetadata
import android.hardware.camera2.CaptureRequest
import android.media.Image
import android.media.ImageReader
import android.os.Handler
import android.os.HandlerThread
import android.util.Base64
import android.util.Log
import androidx.core.content.ContextCompat
import com.google.zxing.BarcodeFormat
import com.google.zxing.BinaryBitmap
import com.google.zxing.DecodeHintType
import com.google.zxing.MultiFormatReader
import com.google.zxing.PlanarYUVLuminanceSource
import com.google.zxing.RGBLuminanceSource
import com.google.zxing.common.GlobalHistogramBinarizer
import com.google.zxing.common.HybridBinarizer
import java.io.ByteArrayOutputStream

/**
 * 100% Offline Native Android Camera2 + ZXing Core QR Scanner.
 * - Live rear Camera2 preview (640x480) with continuous autofocus & flashlight torch toggle.
 * - Real-time Y-plane luminance QR decoding (~15ms/frame) + gallery image QR decoding.
 * - Zero Google Play Services / CameraX conflicts.
 */
object NativeQrScanner {
    private const val TAG = "NativeQrScanner"
    private const val WIDTH = 640
    private const val HEIGHT = 480
    private const val PREVIEW_INTERVAL_MS = 120L

    private var qrThread: HandlerThread? = null
    private var qrHandler: Handler? = null
    private var cameraDevice: CameraDevice? = null
    private var captureSession: CameraCaptureSession? = null
    private var imageReader: ImageReader? = null

    @Volatile
    private var isScanning = false
    @Volatile
    private var torchEnabled = false
    @Volatile
    private var sensorOrientation = 90
    @Volatile
    private var lastPreviewEmitMs = 0L
    @Volatile
    private var hasDetectedInSession = false

    private val zxingReader: MultiFormatReader by lazy {
        MultiFormatReader().apply {
            setHints(
                mapOf(
                    DecodeHintType.POSSIBLE_FORMATS to listOf(BarcodeFormat.QR_CODE),
                    DecodeHintType.TRY_HARDER to true,
                    DecodeHintType.CHARACTER_SET to "UTF-8"
                )
            )
        }
    }

    fun hasCameraPermission(context: Context): Boolean {
        return ContextCompat.checkSelfPermission(
            context,
            Manifest.permission.CAMERA
        ) == PackageManager.PERMISSION_GRANTED
    }

    @SuppressLint("MissingPermission")
    fun start(context: Context, enableTorch: Boolean = false): Map<String, Any> {
        if (isScanning) {
            hasDetectedInSession = false
            setTorch(enableTorch)
            return mapOf("started" to true, "alreadyRunning" to true)
        }
        if (!hasCameraPermission(context)) {
            return mapOf("started" to false, "code" to "PERMISSION_DENIED")
        }

        // Stop FieldCameraStreamer if active to avoid Camera2 exclusive resource conflict
        FieldCameraStreamer.stop()

        val manager = context.getSystemService(Context.CAMERA_SERVICE) as? CameraManager
            ?: return mapOf("started" to false, "code" to "CAMERA_UNAVAILABLE")

        return try {
            val camId = selectBackCameraId(manager)
                ?: return mapOf("started" to false, "code" to "NO_CAMERA")
            val chars = manager.getCameraCharacteristics(camId)
            sensorOrientation = chars.get(CameraCharacteristics.SENSOR_ORIENTATION) ?: 90
            val streamMap = chars.get(CameraCharacteristics.SCALER_STREAM_CONFIGURATION_MAP)
            val chosenSize = streamMap
                ?.getOutputSizes(ImageFormat.YUV_420_888)
                ?.filter { it.width >= 480 && it.height >= 360 }
                ?.minByOrNull { kotlin.math.abs(it.width - WIDTH) + kotlin.math.abs(it.height - HEIGHT) }
            val readerW = chosenSize?.width ?: WIDTH
            val readerH = chosenSize?.height ?: HEIGHT

            torchEnabled = enableTorch
            hasDetectedInSession = false

            val thread = HandlerThread("SafeSoloQrScanner").apply { start() }
            qrThread = thread
            val handler = Handler(thread.looper)
            qrHandler = handler

            val reader = ImageReader.newInstance(readerW, readerH, ImageFormat.YUV_420_888, 2)
            imageReader = reader
            reader.setOnImageAvailableListener({ r ->
                val img = r.acquireLatestImage() ?: return@setOnImageAvailableListener
                try {
                    if (!isScanning) return@setOnImageAvailableListener

                    // 1. Decode QR directly from Y luminance plane (ultra-fast)
                    if (!hasDetectedInSession) {
                        val decoded = decodeQrFromYuvImage(img)
                        if (!decoded.isNullOrBlank()) {
                            hasDetectedInSession = true
                            WatchNativeBridgeBus.emitToFlutter(
                                mapOf(
                                    "sensorType" to "QR_CODE_DETECTED",
                                    "rawValue" to decoded,
                                    "timestamp" to System.currentTimeMillis()
                                )
                            )
                        }
                    }

                    // 2. Emit upright preview JPEG for Flutter viewfinder (~8fps)
                    val now = System.currentTimeMillis()
                    if (now - lastPreviewEmitMs >= PREVIEW_INTERVAL_MS) {
                        lastPreviewEmitMs = now
                        val b64 = encodePreviewJpeg(img, sensorOrientation)
                        if (b64 != null) {
                            WatchNativeBridgeBus.emitToFlutter(
                                mapOf(
                                    "sensorType" to "QR_PREVIEW_FRAME",
                                    "frameBase64" to b64,
                                    "timestamp" to now
                                )
                            )
                        }
                    }
                } catch (e: Exception) {
                    Log.w(TAG, "QR frame skipped: ${e.message}")
                } finally {
                    img.close()
                }
            }, handler)

            isScanning = true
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

            mapOf("started" to true, "cameraId" to camId)
        } catch (e: Exception) {
            Log.e(TAG, "Failed starting QR scanner: ${e.message}")
            stop()
            mapOf("started" to false, "code" to "OPEN_FAILED", "error" to (e.message ?: "error"))
        }
    }

    fun setTorch(enabled: Boolean): Boolean {
        torchEnabled = enabled
        val cam = cameraDevice ?: return false
        val session = captureSession ?: return false
        val reader = imageReader ?: return false
        val handler = qrHandler ?: return false
        return try {
            val req = buildPreviewRequest(cam, reader, enabled)
            session.setRepeatingRequest(req, null, handler)
            true
        } catch (e: Exception) {
            Log.w(TAG, "setTorch failed: ${e.message}")
            false
        }
    }

    fun stop() {
        isScanning = false
        torchEnabled = false
        hasDetectedInSession = false
        try { captureSession?.close() } catch (_: Exception) {}
        captureSession = null
        try { cameraDevice?.close() } catch (_: Exception) {}
        cameraDevice = null
        try { imageReader?.close() } catch (_: Exception) {}
        imageReader = null
        try { qrThread?.quitSafely() } catch (_: Exception) {}
        qrThread = null
        qrHandler = null
    }

    /**
     * Decode a QR code from a gallery image / screenshot file path completely offline.
     */
    fun decodeFromImagePath(filePath: String): String? {
        if (filePath.isBlank()) return null
        return try {
            val opts = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeFile(filePath, opts)
            var sampleSize = 1
            while (opts.outWidth / sampleSize > 1200 || opts.outHeight / sampleSize > 1200) {
                sampleSize *= 2
            }
            val decodeOpts = BitmapFactory.Options().apply { inSampleSize = sampleSize }
            val bmp = BitmapFactory.decodeFile(filePath, decodeOpts) ?: return null
            val w = bmp.width
            val h = bmp.height
            val pixels = IntArray(w * h)
            bmp.getPixels(pixels, 0, w, 0, 0, w, h)
            bmp.recycle()

            val source = RGBLuminanceSource(w, h, pixels)
            decodeWithBothBinarizers(source)
        } catch (e: Exception) {
            Log.d(TAG, "No QR found in gallery image: ${e.message}")
            null
        }
    }

    private fun decodeWithBothBinarizers(source: com.google.zxing.LuminanceSource): String? {
        try {
            val res = zxingReader.decodeWithState(BinaryBitmap(HybridBinarizer(source)))
            return res.text
        } catch (_: Exception) {
        } finally {
            zxingReader.reset()
        }
        try {
            val res = zxingReader.decodeWithState(BinaryBitmap(GlobalHistogramBinarizer(source)))
            return res.text
        } catch (_: Exception) {
        } finally {
            zxingReader.reset()
        }
        return null
    }

    private fun decodeQrFromYuvImage(image: Image): String? {
        return try {
            val yPlane = image.planes[0]
            val yBuf = yPlane.buffer
            val rowStride = yPlane.rowStride
            val width = image.width
            val height = image.height
            val data = ByteArray(yBuf.remaining())
            yBuf.get(data)
            yBuf.rewind()

            val dataWidth = if (rowStride >= width) rowStride else width
            if (data.size < dataWidth * (height - 1) + width) return null

            // 1. Try center crop first (where the user aims the QR box - faster & ignores cluttered edges)
            val cropSize = (minOf(width, height) * 0.78f).toInt().coerceAtLeast(160)
            val left = ((width - cropSize) / 2).coerceAtLeast(0)
            val top = ((height - cropSize) / 2).coerceAtLeast(0)
            val centerSource = PlanarYUVLuminanceSource(
                data, dataWidth, height, left, top, cropSize, cropSize, false
            )
            val fromCenter = decodeWithBothBinarizers(centerSource)
            if (!fromCenter.isNullOrBlank()) return fromCenter

            // 2. Fallback to full frame
            val fullSource = PlanarYUVLuminanceSource(
                data, dataWidth, height, 0, 0, width, height, false
            )
            decodeWithBothBinarizers(fullSource)
        } catch (_: Exception) {
            null
        }
    }

    private fun selectBackCameraId(manager: CameraManager): String? {
        for (id in manager.cameraIdList) {
            val chars = manager.getCameraCharacteristics(id)
            if (chars.get(CameraCharacteristics.LENS_FACING) == CameraCharacteristics.LENS_FACING_BACK) {
                return id
            }
        }
        return manager.cameraIdList.firstOrNull()
    }

    private fun buildPreviewRequest(
        camera: CameraDevice,
        reader: ImageReader,
        torch: Boolean
    ): CaptureRequest {
        return camera.createCaptureRequest(CameraDevice.TEMPLATE_PREVIEW).apply {
            addTarget(reader.surface)
            set(CaptureRequest.CONTROL_MODE, CaptureRequest.CONTROL_MODE_AUTO)
            set(CaptureRequest.CONTROL_AF_MODE, CaptureRequest.CONTROL_AF_MODE_CONTINUOUS_PICTURE)
            set(
                CaptureRequest.FLASH_MODE,
                if (torch) CameraMetadata.FLASH_MODE_TORCH else CameraMetadata.FLASH_MODE_OFF
            )
        }.build()
    }

    private fun createCaptureSession(camera: CameraDevice, reader: ImageReader, handler: Handler) {
        try {
            @Suppress("DEPRECATION")
            camera.createCaptureSession(
                listOf(reader.surface),
                object : CameraCaptureSession.StateCallback() {
                    override fun onConfigured(session: CameraCaptureSession) {
                        if (!isScanning) return
                        captureSession = session
                        try {
                            val req = buildPreviewRequest(camera, reader, torchEnabled)
                            session.setRepeatingRequest(req, null, handler)
                        } catch (e: Exception) {
                            Log.w(TAG, "QR repeating request failed: ${e.message}")
                        }
                    }

                    override fun onConfigureFailed(session: CameraCaptureSession) {
                        stop()
                    }
                },
                handler
            )
        } catch (e: Exception) {
            stop()
        }
    }

    private fun encodePreviewJpeg(image: Image, rotateDegrees: Int): String? {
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
        yuv.compressToJpeg(Rect(0, 0, image.width, image.height), 52, rawOut)
        val rawBytes = rawOut.toByteArray()

        val src = BitmapFactory.decodeByteArray(rawBytes, 0, rawBytes.size)
            ?: return Base64.encodeToString(rawBytes, Base64.NO_WRAP)
        val matrix = Matrix().apply {
            if (rotateDegrees != 0) postRotate(rotateDegrees.toFloat())
            postScale(0.55f, 0.55f)
        }
        val scaled = Bitmap.createBitmap(src, 0, 0, src.width, src.height, matrix, true)
        src.recycle()
        val finalOut = ByteArrayOutputStream()
        scaled.compress(Bitmap.CompressFormat.JPEG, 52, finalOut)
        scaled.recycle()
        return Base64.encodeToString(finalOut.toByteArray(), Base64.NO_WRAP)
    }
}
