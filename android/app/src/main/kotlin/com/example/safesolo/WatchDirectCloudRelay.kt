package com.example.safesolo

import android.content.Context
import android.util.Log
import org.json.JSONArray
import org.json.JSONObject
import java.io.BufferedReader
import java.io.InputStreamReader
import java.io.OutputStreamWriter
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.Executors

/**
 * Watch 5 Direct-to-Cloud HTTP fallback + persistent FIFO ring queue.
 * Triggered when Bluetooth WearDataLayer finds no reachable phone node (e.g. phone battery dead
 * or user went running with LTE/Wi-Fi Watch only).
 */
object WatchDirectCloudRelay {
    private const val TAG = "WatchDirectCloudRelay"
    private const val PREFS_NAME = "safesolo_watch_offline_queue"
    private const val KEY_QUEUE = "pending_packets_json"
    private const val MAX_QUEUE_SIZE = 20
    private const val AUTH_REFRESH_THROTTLE_MS = 60_000L

    private val executor = Executors.newSingleThreadExecutor()
    @Volatile
    private var lastAuthRefreshNoticeMs: Long = 0L

    fun resetAuthRefreshThrottle() {
        lastAuthRefreshNoticeMs = 0L
    }

    private fun emitAuthRefreshRequired(context: Context, statusCode: Int, source: String) {
        val now = System.currentTimeMillis()
        if (now - lastAuthRefreshNoticeMs < AUTH_REFRESH_THROTTLE_MS) return
        lastAuthRefreshNoticeMs = now
        Log.w(TAG, "Watch cloud token rejected (HTTP $statusCode from $source) -> signaling WATCH_AUTH_REFRESH_REQUIRED")
        WatchNativeBridgeBus.emitToFlutter(
            mapOf(
                "sensorType" to "WATCH_AUTH_REFRESH_REQUIRED",
                "statusCode" to statusCode,
                "source" to source,
                "timestamp" to now
            )
        )
        // Kể cả khi Flutter UI trên đồng hồ đang tắt nền, chủ động xin lại X-Watch-Token từ Phone qua Bluetooth
        try {
            val snap = WatchNativeBridgeBus.readSnapshot(context)
            val devId = snap.optString("deviceId", "").trim()
            val reqPacket = JSONObject().apply {
                put("protocol", "SAFESOLO_WATCH_V1")
                put("messageId", "auth_req_$now")
                put("timestamp", java.time.Instant.now().toString())
                put("sender", "watch")
                put("type", "command")
                put("action", "WATCH_AUTH_REFRESH_REQ")
                put("payload", JSONObject().apply {
                    if (devId.isNotEmpty()) put("deviceId", devId)
                    put("statusCode", statusCode)
                    put("source", source)
                })
            }
            WearDataLayerHelper.sendPacket(context, WearDataLayerHelper.PATH_COMMAND, reqPacket.toString())
        } catch (_: Exception) {}
    }

    /**
     * Đẩy trực tiếp gói telemetry /watch/vitals khi đồng hồ đã có X-Watch-Token (không chiếm chỗ hàng đợi SOS).
     */
    fun sendVitalsDirectIfTokenReady(context: Context, vitalsPayloadJson: String) {
        val appCtx = context.applicationContext
        if (vitalsPayloadJson.isBlank()) return
        executor.execute {
            val watchToken = WatchNativeBridgeBus.getWatchAuthToken(appCtx)
            if (watchToken.isEmpty()) return@execute
            val (baseUrl, apiKey) = WatchNativeBridgeBus.getServerConfig(appCtx)
            val endpoint = "$baseUrl/watch/vitals"
            var conn: HttpURLConnection? = null
            try {
                conn = (URL(endpoint).openConnection() as HttpURLConnection).apply {
                    requestMethod = "POST"
                    connectTimeout = 3500
                    readTimeout = 4500
                    doOutput = true
                    setRequestProperty("Content-Type", "application/json")
                    setRequestProperty("x-api-key", apiKey)
                    setRequestProperty("X-Watch-Token", watchToken)
                }
                OutputStreamWriter(conn.outputStream, Charsets.UTF_8).use { writer ->
                    writer.write(vitalsPayloadJson)
                    writer.flush()
                }
                val code = conn.responseCode
                if (code in 200..299) {
                    lastAuthRefreshNoticeMs = 0L
                } else if (code == 401 || code == 403) {
                    emitAuthRefreshRequired(appCtx, code, "direct_vitals")
                }
            } catch (e: Exception) {
                Log.d(TAG, "Direct vitals heartbeat deferred: ${e.message}")
            } finally {
                conn?.disconnect()
            }
        }
    }

    fun enqueueAndFlush(context: Context, packetJson: String) {
        val appCtx = context.applicationContext
        executor.execute {
            enqueueInternal(appCtx, packetJson)
            flushInternal(appCtx)
        }
    }

    fun flushPending(context: Context) {
        val appCtx = context.applicationContext
        executor.execute {
            flushInternal(appCtx)
        }
    }

    /**
     * Nhóm 34: Kéo lệnh hai chiều từ Cloud -> Watch khi đồng hồ chạy độc lập qua Wi-Fi/LTE không có điện thoại.
     */
    fun pollPendingCommands(context: Context) {
        val appCtx = context.applicationContext
        executor.execute {
            pollCommandsInternal(appCtx)
        }
    }

    @Synchronized
    private fun isEmergencyPacket(packetJson: String): Boolean {
        return packetJson.contains("HARDWARE_SOS") ||
            packetJson.contains("FALL_DETECTED") ||
            packetJson.contains("CRITICAL_VITALS") ||
            packetJson.contains("COVERT_SOS") ||
            packetJson.contains("SILENT_SOS") ||
            packetJson.contains("PANIC")
    }

    @Synchronized
    private fun enqueueInternal(context: Context, packetJson: String) {
        if (packetJson.isBlank()) return
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val arr = try {
            JSONArray(prefs.getString(KEY_QUEUE, "[]") ?: "[]")
        } catch (_: Exception) {
            JSONArray()
        }
        val list = mutableListOf<String>()
        for (i in 0 until arr.length()) {
            val s = arr.optString(i)
            if (s.isNotBlank()) list.add(s)
        }
        list.add(packetJson)
        while (list.size > MAX_QUEUE_SIZE) {
            // Nhóm 58 P1-4: Không bao giờ đá gói SOS/Té ngã nếu còn gói telemetry thường trong hàng đợi
            val dropIdx = list.indexOfFirst { !isEmergencyPacket(it) }
            list.removeAt(if (dropIdx >= 0) dropIdx else 0)
        }
        val out = JSONArray()
        list.forEach { out.put(it) }
        prefs.edit().putString(KEY_QUEUE, out.toString()).apply()
    }

    @Synchronized
    private fun flushInternal(context: Context) {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val arr = try {
            JSONArray(prefs.getString(KEY_QUEUE, "[]") ?: "[]")
        } catch (_: Exception) {
            return
        }
        if (arr.length() == 0) return

        val items = mutableListOf<String>()
        for (i in 0 until arr.length()) {
            val s = arr.optString(i)
            if (s.isNotBlank()) items.add(s)
        }
        if (items.isEmpty()) return

        val (baseUrl, apiKey) = WatchNativeBridgeBus.getServerConfig(context)
        val watchToken = WatchNativeBridgeBus.getWatchAuthToken(context)
        val endpoint = "$baseUrl/watch/packet"

        val iterator = items.iterator()
        while (iterator.hasNext()) {
            val pkt = iterator.next()
            var conn: HttpURLConnection? = null
            try {
                conn = (URL(endpoint).openConnection() as HttpURLConnection).apply {
                    requestMethod = "POST"
                    connectTimeout = 3500
                    readTimeout = 4500
                    doOutput = true
                    setRequestProperty("Content-Type", "application/json")
                    setRequestProperty("x-api-key", apiKey)
                    if (watchToken.isNotEmpty()) {
                        setRequestProperty("X-Watch-Token", watchToken)
                    }
                }
                OutputStreamWriter(conn.outputStream, Charsets.UTF_8).use { writer ->
                    writer.write(pkt)
                    writer.flush()
                }
                val code = conn.responseCode
                if (code in 200..299 || code == 400 || code == 404) {
                    if (code in 200..299) {
                        lastAuthRefreshNoticeMs = 0L
                    }
                    // Remove delivered or permanently malformed/not-found packet
                    iterator.remove()
                    Log.i(TAG, "Watch direct HTTP packet result HTTP $code ($endpoint)")
                } else if (code == 401 || code == 403) {
                    emitAuthRefreshRequired(context, code, "flush_packet")
                    if (code == 403 && !isEmergencyPacket(pkt)) {
                        // Drop non-emergency telemetry on 403, but NEVER drop SOS/FALL/CRITICAL packets!
                        iterator.remove()
                        Log.w(TAG, "Dropped non-emergency watch packet on HTTP 403")
                    } else {
                        Log.w(TAG, "Preserving watch packet in queue after HTTP $code (waiting for token refresh)")
                        break
                    }
                } else {
                    Log.w(TAG, "Watch direct HTTP retry later: HTTP $code")
                    break
                }
            } catch (e: Exception) {
                Log.d(TAG, "Watch direct HTTP deferred (offline): ${e.message}")
                break
            } finally {
                conn?.disconnect()
            }
        }

        val remaining = JSONArray()
        items.forEach { remaining.put(it) }
        prefs.edit().putString(KEY_QUEUE, remaining.toString()).apply()
    }

    @Synchronized
    private fun pollCommandsInternal(context: Context) {
        val snap = WatchNativeBridgeBus.readSnapshot(context)
        val deviceId = snap.optString("deviceId", "").trim()
        if (deviceId.isBlank()) return

        val (baseUrl, apiKey) = WatchNativeBridgeBus.getServerConfig(context)
        val watchToken = WatchNativeBridgeBus.getWatchAuthToken(context)
        val endpoint = "$baseUrl/watch/commands/$deviceId?target=watch&mode=peek"
        var conn: HttpURLConnection? = null
        val deliveredIds = mutableListOf<String>()
        try {
            conn = (URL(endpoint).openConnection() as HttpURLConnection).apply {
                requestMethod = "GET"
                connectTimeout = 3500
                readTimeout = 4500
                setRequestProperty("x-api-key", apiKey)
                if (watchToken.isNotEmpty()) {
                    setRequestProperty("X-Watch-Token", watchToken)
                }
            }
            val code = conn.responseCode
            if (code == 401 || code == 403) {
                emitAuthRefreshRequired(context, code, "poll_commands")
                return
            }
            if (code !in 200..299) return
            lastAuthRefreshNoticeMs = 0L
            val body = BufferedReader(InputStreamReader(conn.inputStream, Charsets.UTF_8)).use { it.readText() }
            val json = JSONObject(body)
            val cmds = json.optJSONArray("commands") ?: return
            for (i in 0 until cmds.length()) {
                val cmdObj = cmds.optJSONObject(i) ?: continue
                WatchNativeBridgeBus.emitToFlutter(
                    mapOf(
                        "sensorType" to "WEAR_MESSAGE",
                        "path" to WearDataLayerHelper.PATH_COMMAND,
                        "payloadJson" to cmdObj.toString(),
                        "sourceNodeId" to "cloud_direct_relay",
                        "timestamp" to System.currentTimeMillis()
                    )
                )
                val cid = cmdObj.optString("messageId", "")
                    .ifBlank { cmdObj.optString("commandId", "") }
                    .ifBlank { cmdObj.optString("id", "") }
                if (cid.isNotBlank()) deliveredIds.add(cid)
            }
        } catch (e: Exception) {
            Log.d(TAG, "Watch direct command poll deferred: ${e.message}")
        } finally {
            conn?.disconnect()
        }

        if (deliveredIds.isNotEmpty()) {
            var ackConn: HttpURLConnection? = null
            try {
                val ackEndpoint = "$baseUrl/watch/commands/$deviceId?target=watch&mode=peek&ackIds=${deliveredIds.joinToString(",")}"
                ackConn = (URL(ackEndpoint).openConnection() as HttpURLConnection).apply {
                    requestMethod = "GET"
                    connectTimeout = 3000
                    readTimeout = 3500
                    setRequestProperty("x-api-key", apiKey)
                    if (watchToken.isNotEmpty()) {
                        setRequestProperty("X-Watch-Token", watchToken)
                    }
                }
                ackConn.responseCode
            } catch (_: Exception) {
                // ACK will be retried on next poll cycle
            } finally {
                ackConn?.disconnect()
            }
        }
    }
}
