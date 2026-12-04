package com.example.safesolo

import android.app.NotificationManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Handler
import android.os.Looper
import android.util.Log
import android.widget.Toast
import org.json.JSONObject
import java.io.OutputStreamWriter
import java.net.HttpURLConnection
import java.net.URL
import java.text.SimpleDateFormat
import java.util.Locale
import java.util.TimeZone
import kotlin.concurrent.thread

/**
 * Nhóm 27: BroadcastReceiver xử lý 3 cấp báo thức Check-in và 2 nút thao tác ngay trên màn hình khóa:
 *  - ✅ Tôi an toàn (ACTION_LOCKSCREEN_SAFE)
 *  - ⏰ Hoãn 30 phút (ACTION_LOCKSCREEN_SNOOZE)
 */
class CheckinAlarmReceiver : BroadcastReceiver() {
    companion object {
        private const val TAG = "CheckinAlarmReceiver"
        const val ACTION_TRIGGER_L1 = "com.example.safesolo.CHECKIN_ALARM_L1"
        const val ACTION_TRIGGER_L2 = "com.example.safesolo.CHECKIN_ALARM_L2"
        const val ACTION_TRIGGER_L3 = "com.example.safesolo.CHECKIN_ALARM_L3"
        const val ACTION_TRIGGER_TEST = "com.example.safesolo.CHECKIN_ALARM_TEST"
        const val ACTION_LOCKSCREEN_SAFE = "com.example.safesolo.CHECKIN_LOCKSCREEN_SAFE"
        const val ACTION_LOCKSCREEN_SNOOZE = "com.example.safesolo.CHECKIN_LOCKSCREEN_SNOOZE"
    }

    override fun onReceive(context: Context, intent: Intent?) {
        val action = intent?.action ?: return
        val appCtx = context.applicationContext
        val cfg = CheckinAlarmManager.readConfig(appCtx)

        when (action) {
            ACTION_TRIGGER_L1, ACTION_TRIGGER_L2, ACTION_TRIGGER_L3 -> {
                val now = System.currentTimeMillis()
                if (!cfg.enabled) return
                if (cfg.pausedUntilMs > now) {
                    Log.i(TAG, "Skipping $action because user is in Pause Mode until ${cfg.pausedUntilMs}")
                    return
                }
                if (CheckinAlarmManager.isTimeInQuietHours(now, cfg.quietStart, cfg.quietEnd)) {
                    Log.i(TAG, "Skipping $action because current time is in Quiet Hours ${cfg.quietStart}-${cfg.quietEnd}")
                    return
                }

                val level = when (action) {
                    ACTION_TRIGGER_L1 -> 1
                    ACTION_TRIGGER_L2 -> 2
                    else -> 3
                }
                val overdueMin = if (cfg.nextDeadlineMs > 0L) {
                    ((now - cfg.nextDeadlineMs) / 60_000L).toInt().coerceAtLeast(0)
                } else 0

                val payloadJson = JSONObject().apply {
                    put("level", level)
                    put("slotLabel", cfg.slotLabel)
                    put("overdueMinutes", overdueMin)
                    put("soundStyle", cfg.soundStyle)
                    put("nextDeadlineMs", cfg.nextDeadlineMs)
                }.toString()

                EmergencyAlarmHelper.playCheckinReminderSound(
                    context = appCtx,
                    soundStyle = cfg.soundStyle,
                    customUri = cfg.soundUri,
                    level = level,
                    voicePrompt = cfg.voicePrompt,
                    bypassSilent = cfg.bypassSilent,
                    isPreview = false
                )

                EmergencyAlarmHelper.showCheckinAlarmNotification(
                    context = appCtx,
                    level = level,
                    slotLabel = cfg.slotLabel,
                    overdueMinutes = overdueMin,
                    payloadJson = payloadJson
                )
            }

            ACTION_TRIGGER_TEST -> {
                val level = intent.getIntExtra("testLevel", 3)
                val payloadJson = JSONObject().apply {
                    put("level", level)
                    put("slotLabel", "Kiểm tra báo thức")
                    put("overdueMinutes", 0)
                    put("soundStyle", cfg.soundStyle)
                    put("alreadyRinging", true)
                }.toString()

                EmergencyAlarmHelper.playCheckinReminderSound(
                    context = appCtx,
                    soundStyle = cfg.soundStyle,
                    customUri = cfg.soundUri,
                    level = level,
                    voicePrompt = cfg.voicePrompt,
                    bypassSilent = cfg.bypassSilent,
                    isPreview = false
                )

                EmergencyAlarmHelper.showCheckinAlarmNotification(
                    context = appCtx,
                    level = level,
                    slotLabel = "Kiểm tra báo thức",
                    overdueMinutes = 0,
                    payloadJson = payloadJson
                )
            }

            ACTION_LOCKSCREEN_SAFE -> {
                EmergencyAlarmHelper.stopCheckinReminderSound(appCtx)
                cancelCheckinNotification(appCtx)
                val pending = goAsync()
                thread(name = "SafeSoloLockscreenCheckin") {
                    try {
                        val ok = postCheckinAction(
                            appCtx,
                            cfg,
                            JSONObject().apply {
                                put("type", "HARD_TAP")
                                put("note", "Điểm danh 1-chạm từ màn hình khóa")
                            }
                        )
                        showToast(
                            appCtx,
                            if (ok) "✅ SafeSolo: Đã xác nhận an toàn!" else "Đã tắt chuông — mở app SafeSolo để đồng bộ."
                        )
                    } finally {
                        pending.finish()
                    }
                }
            }

            ACTION_LOCKSCREEN_SNOOZE -> {
                EmergencyAlarmHelper.stopCheckinReminderSound(appCtx)
                cancelCheckinNotification(appCtx)
                val pending = goAsync()
                thread(name = "SafeSoloLockscreenSnooze") {
                    try {
                        val ok = postCheckinAction(
                            appCtx,
                            cfg,
                            JSONObject().apply {
                                put("type", "SNOOZE")
                                put("snoozeMinutes", 30)
                                put("note", "Hoãn điểm danh 30 phút từ màn hình khóa")
                            }
                        )
                        showToast(
                            appCtx,
                            if (ok) "⏰ SafeSolo: Đã hoãn điểm danh thêm 30 phút." else "Đã hoãn chuông — kiểm tra mạng."
                        )
                    } finally {
                        pending.finish()
                    }
                }
            }
        }
    }

    private fun cancelCheckinNotification(context: Context) {
        try {
            val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
            nm?.cancel(EmergencyAlarmHelper.NOTIF_ID_CHECKIN)
        } catch (_: Exception) {}
    }

    private fun showToast(context: Context, message: String) {
        Handler(Looper.getMainLooper()).post {
            try {
                Toast.makeText(context, message, Toast.LENGTH_SHORT).show()
            } catch (_: Exception) {}
        }
    }

    private fun postCheckinAction(
        context: Context,
        cfg: CheckinAlarmManager.AlarmConfig,
        body: JSONObject
    ): Boolean {
        if (cfg.userId.isBlank() || cfg.apiBaseUrl.isBlank()) return false
        var conn: HttpURLConnection? = null
        return try {
            val base = cfg.apiBaseUrl.trimEnd('/')
            val url = URL("$base/users/${cfg.userId}/checkin")
            conn = (url.openConnection() as HttpURLConnection).apply {
                requestMethod = "POST"
                connectTimeout = 8000
                readTimeout = 8000
                doOutput = true
                setRequestProperty("Content-Type", "application/json")
                setRequestProperty("x-api-key", cfg.apiKey.ifBlank { "android-app-key-abc" })
                if (cfg.authToken.isNotBlank()) {
                    setRequestProperty("Authorization", "Bearer ${cfg.authToken}")
                }
            }
            OutputStreamWriter(conn.outputStream, Charsets.UTF_8).use { writer ->
                writer.write(body.toString())
            }
            val code = conn.responseCode
            if (code in 200..299) {
                val respText = conn.inputStream.bufferedReader(Charsets.UTF_8).use { it.readText() }
                val json = JSONObject(respText)
                val nextIso = json.optString("nextDeadline", "")
                    .ifBlank { json.optJSONObject("user")?.optString("nextDeadline", "") ?: "" }
                val nextMs = parseIsoToMillis(nextIso)
                if (nextMs > System.currentTimeMillis()) {
                    CheckinAlarmManager.updateDeadlineAndReschedule(context, nextMs)
                }
                true
            } else {
                Log.w(TAG, "Lockscreen checkin HTTP $code")
                false
            }
        } catch (e: Exception) {
            Log.w(TAG, "Lockscreen checkin failed: ${e.message}")
            false
        } finally {
            conn?.disconnect()
        }
    }

    private fun parseIsoToMillis(iso: String): Long {
        if (iso.isBlank()) return 0L
        val patterns = listOf(
            "yyyy-MM-dd'T'HH:mm:ss.SSS'Z'",
            "yyyy-MM-dd'T'HH:mm:ss'Z'",
            "yyyy-MM-dd'T'HH:mm:ss.SSSXXX",
            "yyyy-MM-dd'T'HH:mm:ssXXX"
        )
        for (p in patterns) {
            try {
                val sdf = SimpleDateFormat(p, Locale.US)
                sdf.timeZone = TimeZone.getTimeZone("UTC")
                val d = sdf.parse(iso)
                if (d != null) return d.time
            } catch (_: Exception) {}
        }
        return 0L
    }
}
