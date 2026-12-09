package com.example.safesolo

import android.content.Intent
import android.util.Log
import com.google.android.gms.wearable.DataEvent
import com.google.android.gms.wearable.DataEventBuffer
import com.google.android.gms.wearable.DataMapItem
import com.google.android.gms.wearable.MessageEvent
import com.google.android.gms.wearable.WearableListenerService
import org.json.JSONObject
import java.nio.charset.StandardCharsets

/**
 * Receives real-time Wear OS Data Layer packets (MessageClient / DataClient) over Bluetooth
 * between Galaxy Watch 5 and Galaxy A53 even when screens are locked or app is backgrounded.
 */
class SafeSoloWearableListenerService : WearableListenerService() {
    companion object {
        private const val TAG = "SafeSoloWearListener"
    }

    override fun onMessageReceived(messageEvent: MessageEvent) {
        super.onMessageReceived(messageEvent)
        val path = messageEvent.path
        val jsonStr = String(messageEvent.data, StandardCharsets.UTF_8)
        Log.i(TAG, "onMessageReceived path=$path from=${messageEvent.sourceNodeId} bytes=${messageEvent.data.size}")

        if (!path.startsWith("/safesolo")) return

        try {
            val obj = JSONObject(jsonStr)
            val action = obj.optString("action", "")
            val payload = obj.optJSONObject("payload")

            // Đồng bộ X-Watch-Token nội bộ qua Bluetooth Wear DataLayer (tuyệt đối không log raw token)
            if (action == "WATCH_AUTH_TOKEN_SYNC" && payload != null) {
                val isWatch = packageManager.hasSystemFeature(android.content.pm.PackageManager.FEATURE_WATCH)
                if (isWatch) {
                    val token = payload.optString("watchAuthToken", "").trim()
                    val uid = payload.optString("userId", "").trim()
                    val devId = payload.optString("deviceId", "").trim()
                    if (token.isNotEmpty()) {
                        WatchNativeBridgeBus.saveWatchAuthToken(applicationContext, token)
                        WatchDirectCloudRelay.resetAuthRefreshThrottle()
                        WatchNativeBridgeBus.saveVitalsSnapshot(
                            context = applicationContext,
                            isPaired = true,
                            pairedUserId = uid.takeIf { it.isNotEmpty() },
                            deviceId = devId.takeIf { it.isNotEmpty() }
                        )
                        Log.i(TAG, "Received WATCH_AUTH_TOKEN_SYNC via Bluetooth DataLayer (paired=${uid.isNotEmpty()})")
                        WatchNativeBridgeBus.emitToFlutter(
                            mapOf(
                                "sensorType" to "WATCH_AUTH_TOKEN_SYNCED",
                                "watchAuthToken" to token,
                                "userId" to uid,
                                "deviceId" to devId,
                                "timestamp" to System.currentTimeMillis()
                            )
                        )
                        WatchDirectCloudRelay.flushPending(applicationContext)
                    }
                }
                return
            }

            // Zero-Touch Bluetooth Handshake between Phone and Watch
            if (path == WearDataLayerHelper.PATH_HANDSHAKE || action == "AUTO_HANDSHAKE_HELLO") {
                val isWatch = packageManager.hasSystemFeature(android.content.pm.PackageManager.FEATURE_WATCH)
                if (isWatch && action == "AUTO_HANDSHAKE_HELLO" && payload != null) {
                    val userId = payload.optString("userId", "").trim()
                    val userName = payload.optString("userName", "").trim()
                    val backendUrl = payload.optString("backendBaseUrl", "").trim()
                    val watchAuthToken = payload.optString("watchAuthToken", "").trim()
                    val stepGoal = if (payload.has("dailyStepGoal")) {
                        payload.optInt("dailyStepGoal", 6000)
                    } else {
                        payload.optInt("stepGoal", 6000)
                    }
                    val nextDeadlineMs = payload.optLong("nextDeadlineMs", 0L)
                    val medsJson = payload.optString("medicationsJson", "")
                    if (backendUrl.isNotEmpty()) {
                        WatchNativeBridgeBus.saveServerConfig(applicationContext, backendUrl)
                    }
                    if (watchAuthToken.isNotEmpty()) {
                        WatchNativeBridgeBus.saveWatchAuthToken(applicationContext, watchAuthToken)
                        WatchDirectCloudRelay.resetAuthRefreshThrottle()
                    }
                    if (stepGoal >= 1000) {
                        WatchNativeBridgeBus.setDailyStepGoal(applicationContext, stepGoal)
                    }
                    if (medsJson.isNotEmpty()) {
                        WatchNativeBridgeBus.saveMedicationsJson(applicationContext, medsJson)
                    }
                    WatchNativeBridgeBus.saveVitalsSnapshot(
                        context = applicationContext,
                        userName = userName.takeIf { it.isNotEmpty() },
                        isPaired = userId.isNotEmpty(),
                        nextDeadlineMs = nextDeadlineMs.takeIf { it > 0L },
                        pairedUserId = userId.takeIf { it.isNotEmpty() }
                    )

                    // Build Watch hardware identity and reply with AUTO_HANDSHAKE_ACK
                    val model = android.os.Build.MODEL ?: "Galaxy Watch 5"
                    val snap = WatchNativeBridgeBus.readSnapshot(applicationContext)
                    val deviceId = snap.optString("deviceId", "").ifBlank {
                        buildFallbackHardwareWatchId(model)
                    }
                    val dailyState = WatchNativeBridgeBus.getDailyStepsState(applicationContext)
                    val ackPacket = JSONObject().apply {
                        put("protocol", "SSWP/1.0")
                        put("messageId", "hs_ack_${System.currentTimeMillis()}")
                        put("timestamp", java.time.Instant.now().toString())
                        put("sender", "watch")
                        put("type", "handshake")
                        put("action", "AUTO_HANDSHAKE_ACK")
                        put("payload", JSONObject().apply {
                            put("deviceId", deviceId)
                            put("deviceModel", model)
                            put("userId", userId)
                            put("heartRate", snap.optInt("heartRate", 0))
                            put("spO2", snap.optInt("spO2", 0))
                            put("battery", snap.optInt("battery", -1))
                            put("steps", dailyState["steps"] ?: 0)
                            put("dailyGoal", dailyState["dailyGoal"] ?: 6000)
                            put("isOffWrist", snap.optBoolean("isOffWrist", false))
                            put("svmG", snap.optDouble("svmG", 1.0))
                            put("fusionPhase", snap.optString("fusionPhase", "IDLE_MONITORING"))
                            val hrv = snap.optDouble("hrvRmssdMs", 0.0)
                            if (hrv > 0.0) put("hrvRmssdMs", hrv)
                            val stress = snap.optInt("stressScore", 0)
                            if (stress > 0) put("stressScore", stress)
                            val tempC = snap.optDouble("skinTempC", 0.0)
                            if (tempC > 20.0) put("skinTempC", tempC)
                            val hpa = snap.optDouble("pressureHpa", 0.0)
                            if (hpa > 0.0) put("pressureHpa", hpa)
                            put("irregularRhythmSuspected", snap.optBoolean("irregularRhythm", false))
                        })
                    }
                    WearDataLayerHelper.sendHandshake(applicationContext, ackPacket.toString())
                    if (watchAuthToken.isNotEmpty()) {
                        WatchNativeBridgeBus.emitToFlutter(
                            mapOf(
                                "sensorType" to "WATCH_AUTH_TOKEN_SYNCED",
                                "watchAuthToken" to watchAuthToken,
                                "userId" to userId,
                                "deviceId" to deviceId,
                                "timestamp" to System.currentTimeMillis()
                            )
                        )
                        WatchDirectCloudRelay.flushPending(applicationContext)
                    }
                    WatchNativeBridgeBus.emitToFlutter(
                        mapOf(
                            "sensorType" to "WEAR_MESSAGE",
                            "path" to path,
                            "payloadJson" to jsonStr,
                            "sourceNodeId" to messageEvent.sourceNodeId,
                            "timestamp" to System.currentTimeMillis()
                        )
                    )
                    return
                }
            }

            if (payload != null) {
                WatchNativeBridgeBus.saveVitalsSnapshot(
                    context = applicationContext,
                    heartRate = payload.optInt("heartRate", 0).takeIf { it > 0 },
                    spO2 = payload.optInt("spO2", 0).takeIf { it > 0 },
                    battery = payload.optInt("battery", -1).takeIf { it >= 0 },
                    steps = payload.optInt("steps", -1).takeIf { it >= 0 },
                    isOffWrist = if (payload.has("isOffWrist")) payload.optBoolean("isOffWrist") else null,
                    svmG = if (payload.has("svmG")) payload.optDouble("svmG") else null,
                    deviceId = payload.optString("deviceId", "").takeIf { it.isNotBlank() },
                    pairedUserId = payload.optString("userId", "").takeIf { it.isNotBlank() }
                )
            }

            // Forward immediately into Dart WatchSyncManager via active EventChannel
            WatchNativeBridgeBus.emitToFlutter(
                mapOf(
                    "sensorType" to "WEAR_MESSAGE",
                    "path" to path,
                    "payloadJson" to jsonStr,
                    "sourceNodeId" to messageEvent.sourceNodeId,
                    "timestamp" to System.currentTimeMillis()
                )
            )

            // Handle critical offline emergencies on Phone even if UI is killed/asleep
            val isPhone = !packageManager.hasSystemFeature(android.content.pm.PackageManager.FEATURE_WATCH)
            if (isPhone && (
                    action == "DURESS_SOS" ||
                    action == "HARDWARE_SOS" ||
                    action == "FALL_DETECTED" ||
                    action == "SOFT_COLLAPSE_DETECTED" ||
                    action == "STROKE_GOLDEN_HOUR_EMERGENCY" ||
                    action == "WEAR_TILE_SOS"
                )
            ) {
                Log.w(TAG, "Critical Wear Data Layer emergency received on phone ($action)")
                // 1. Gửi SMS Native dự phòng cho danh bạ ICE đã lưu (hoạt động cả khi mất mạng & app đã đóng)
                if (EmergencySmsHelper.hasSmsPermission(applicationContext)) {
                    val alertText = payload?.optString("alert", "")?.takeIf { it.isNotBlank() }
                        ?: "Galaxy Watch 5 phát hiện khẩn cấp ($action)"
                    EmergencySmsHelper.dispatchSavedContactsOfflineSms(
                        context = applicationContext,
                        reason = alertText,
                        includeLocation = true
                    )
                }
                // Nhóm 34 Stealth Fix: DURESS_SOS tuyệt đối KHÔNG phát còi/Full-Screen đỏ/mở sáng màn hình điện thoại nạn nhân!
                if (action != "DURESS_SOS") {
                    // 2. Bắn Full-Screen Intent Notification đánh thức màn hình (vượt Android 10-15 BAL)
                    EmergencyAlarmHelper.showEmergencyFullScreenNotification(
                        context = applicationContext,
                        title = "🚨 KHẨN CẤP TỪ GALAXY WATCH 5",
                        body = payload?.optString("alert", "Đã nhận tín hiệu $action từ đồng hồ!") ?: "Đã nhận tín hiệu $action",
                        wearAction = action,
                        payloadJson = jsonStr
                    )
                    // 3. Thử mở thẳng MainActivity nếu thiết bị cho phép
                    val intent = Intent(applicationContext, MainActivity::class.java).apply {
                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
                        putExtra("safesolo_wear_action", action)
                        putExtra("safesolo_wear_packet", jsonStr)
                    }
                    try {
                        startActivity(intent)
                    } catch (_: Exception) {}
                }
            }
        } catch (e: Exception) {
            Log.e(TAG, "Failed parsing Wearable message: ${e.message}")
        }
    }

    override fun onDataChanged(dataEvents: DataEventBuffer) {
        super.onDataChanged(dataEvents)
        for (event in dataEvents) {
            if (event.type == DataEvent.TYPE_CHANGED && event.dataItem.uri.path == WearDataLayerHelper.PATH_VITALS_DATA) {
                try {
                    val dataMap = DataMapItem.fromDataItem(event.dataItem).dataMap
                    val hr = dataMap.getInt("heartRate", 0)
                    val spo2 = dataMap.getInt("spO2", 0)
                    val bat = dataMap.getInt("battery", -1)
                    val steps = dataMap.getInt("steps", -1)
                    val isOff = dataMap.getBoolean("isOffWrist", false)
                    val svm = dataMap.getDouble("svmG", 1.0)
                    val phase = dataMap.getString("fusionPhase", "IDLE_MONITORING")
                    val devId = dataMap.getString("deviceId", "")
                    val hrvRmssd = dataMap.getDouble("hrvRmssdMs", 0.0)
                    val stress = dataMap.getInt("stressScore", 0)
                    val skinTemp = dataMap.getDouble("skinTempC", 0.0)
                    val hpa = dataMap.getDouble("pressureHpa", 0.0)
                    val irregular = dataMap.getBoolean("irregularRhythm", false)
                    WatchNativeBridgeBus.saveVitalsSnapshot(
                        context = applicationContext,
                        heartRate = hr.takeIf { it > 0 },
                        spO2 = spo2.takeIf { it > 0 },
                        battery = bat.takeIf { it >= 0 },
                        steps = steps.takeIf { it >= 0 },
                        isOffWrist = isOff,
                        svmG = svm,
                        hrvRmssdMs = hrvRmssd.takeIf { it > 0.0 },
                        stressScore = stress.takeIf { it > 0 },
                        skinTempC = skinTemp.takeIf { it > 20.0 },
                        pressureHpa = hpa.takeIf { it > 0.0 },
                        irregularRhythm = irregular,
                        fusionPhase = phase,
                        deviceId = devId.takeIf { it.isNotBlank() }
                    )
                    val vitalsPacket = JSONObject().apply {
                        put("protocol", "SSWP/1.0")
                        put("messageId", "di_${System.currentTimeMillis()}")
                        put("timestamp", java.time.Instant.now().toString())
                        put("sender", "watch")
                        put("type", "telemetry")
                        put("action", "VITALS_UPDATE")
                        put("payload", JSONObject().apply {
                            put("deviceId", devId)
                            put("heartRate", hr)
                            put("spO2", spo2)
                            put("battery", if (bat >= 0) bat else 0)
                            put("steps", maxOf(0, steps))
                            put("isOffWrist", isOff)
                            put("svmG", svm)
                            put("fusionPhase", phase)
                            if (hrvRmssd > 0.0) put("hrvRmssdMs", hrvRmssd)
                            if (stress > 0) put("stressScore", stress)
                            if (skinTemp > 20.0) put("skinTempC", skinTemp)
                            if (hpa > 0.0) put("pressureHpa", hpa)
                            put("irregularRhythmSuspected", irregular)
                        })
                    }
                    WatchNativeBridgeBus.emitToFlutter(
                        mapOf(
                            "sensorType" to "WEAR_MESSAGE",
                            "path" to WearDataLayerHelper.PATH_VITALS_DATA,
                            "payloadJson" to vitalsPacket.toString(),
                            "timestamp" to System.currentTimeMillis()
                        )
                    )
                } catch (_: Exception) {}
            } else if (event.type == DataEvent.TYPE_CHANGED && event.dataItem.uri.path == WearDataLayerHelper.PATH_SERVER_CONFIG) {
                try {
                    val dataMap = DataMapItem.fromDataItem(event.dataItem).dataMap
                    val url = dataMap.getString("backendBaseUrl", "")
                    val key = dataMap.getString("apiKey", "android-app-key-abc")
                    if (url.isNotBlank()) {
                        WatchNativeBridgeBus.saveServerConfig(applicationContext, url, key)
                    }
                    val isWatch = packageManager.hasSystemFeature(android.content.pm.PackageManager.FEATURE_WATCH)
                    if (isWatch) {
                        val token = dataMap.getString("watchAuthToken", "")?.trim() ?: ""
                        val devId = dataMap.getString("deviceId", "")?.trim() ?: ""
                        val uid = dataMap.getString("userId", "")?.trim() ?: ""
                        if (token.isNotEmpty()) {
                            WatchNativeBridgeBus.saveWatchAuthToken(applicationContext, token)
                            WatchDirectCloudRelay.resetAuthRefreshThrottle()
                            WatchNativeBridgeBus.saveVitalsSnapshot(
                                context = applicationContext,
                                isPaired = true,
                                pairedUserId = uid.takeIf { it.isNotEmpty() },
                                deviceId = devId.takeIf { it.isNotEmpty() }
                            )
                            Log.i(TAG, "Applied watchAuthToken from persistent PATH_SERVER_CONFIG DataItem")
                            WatchNativeBridgeBus.emitToFlutter(
                                mapOf(
                                    "sensorType" to "WATCH_AUTH_TOKEN_SYNCED",
                                    "watchAuthToken" to token,
                                    "userId" to uid,
                                    "deviceId" to devId,
                                    "timestamp" to System.currentTimeMillis()
                                )
                            )
                            WatchDirectCloudRelay.flushPending(applicationContext)
                        }
                    }
                } catch (_: Exception) {}
            }
        }
    }

    private fun buildFallbackHardwareWatchId(model: String): String {
        val rawAndroidId = try {
            android.provider.Settings.Secure.getString(
                applicationContext.contentResolver,
                android.provider.Settings.Secure.ANDROID_ID
            ) ?: "safesolo"
        } catch (_: Exception) {
            "safesolo"
        }
        val hash6 = try {
            val digest = java.security.MessageDigest.getInstance("SHA-256")
                .digest(rawAndroidId.toByteArray(Charsets.UTF_8))
            digest.take(3).joinToString("") { "%02x".format(it) }
        } catch (_: Exception) {
            rawAndroidId.takeLast(6).lowercase()
        }
        val isSmR900 = model.contains("SM-R900", ignoreCase = true) ||
            model.contains("Watch5", ignoreCase = true)
        val slug = model.lowercase().replace(Regex("[^a-z0-9]+"), "_").trim('_')
        return if (isSmR900) "watch_r900_$hash6" else "watch_${slug}_$hash6"
    }
}
