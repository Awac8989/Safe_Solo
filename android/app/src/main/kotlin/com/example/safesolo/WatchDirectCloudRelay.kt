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

    private val executor = Executors.newSingleThreadExecutor()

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
            list.removeAt(0)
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
                if (code in 200..299 || code == 400 || code == 403 || code == 404) {
                    // Remove delivered or permanently malformed/unauthorized packet so queue stays healthy
                    iterator.remove()
                    Log.i(TAG, "Watch direct HTTP packet result HTTP $code ($endpoint)")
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
        val endpoint = "$baseUrl/watch/commands/$deviceId?target=watch"
        var conn: HttpURLConnection? = null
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
            if (conn.responseCode !in 200..299) return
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
            }
        } catch (e: Exception) {
            Log.d(TAG, "Watch direct command poll deferred: ${e.message}")
        } finally {
            conn?.disconnect()
        }
    }
}
