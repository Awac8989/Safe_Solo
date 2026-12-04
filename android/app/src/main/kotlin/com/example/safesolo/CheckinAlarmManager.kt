package com.example.safesolo

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import android.util.Log
import java.util.Calendar

/**
 * Nhóm 27: Bộ lập lịch báo thức Check-in 3 cấp độ bằng Android AlarmManager native:
 *  - Level 1 (REMINDER): trước giờ hạn (mặc định 15-20p) — nhắc êm
 *  - Level 2 (DUE): đúng giờ hạn — nhạc chuông người dùng chọn + nút Màn hình khóa
 *  - Level 3 (OVERDUE): quá hạn +15p — Full-Screen Alarm + Voice Prompt Tiếng Việt + Vượt Im lặng (nếu bật)
 * Tôn trọng tuyệt đối Giờ yên tĩnh (Quiet Hours) & Chế độ Tạm nghỉ (Pause Mode), tự phục hồi sau Reboot.
 */
object CheckinAlarmManager {
    private const val TAG = "CheckinAlarmManager"
    private const val PREFS_NAME = "safesolo_checkin_alarm_v27"

    const val REQ_CODE_L1 = 9271
    const val REQ_CODE_L2 = 9272
    const val REQ_CODE_L3 = 9273
    const val REQ_CODE_TEST = 9279

    data class AlarmConfig(
        val enabled: Boolean,
        val nextDeadlineMs: Long,
        val reminderBeforeMinutes: Int,
        val soundStyle: String,
        val soundUri: String,
        val voicePrompt: Boolean,
        val bypassSilent: Boolean,
        val quietStart: String,
        val quietEnd: String,
        val pausedUntilMs: Long,
        val slotLabel: String,
        val userId: String,
        val apiBaseUrl: String,
        val authToken: String,
        val apiKey: String
    )

    fun saveAndSchedule(context: Context, args: Map<String, Any?>): Map<String, Any> {
        val appCtx = context.applicationContext
        val prefs = appCtx.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val enabled = args["enabled"] as? Boolean ?: true
        val nextDeadlineMs = (args["nextDeadlineMs"] as? Number)?.toLong() ?: 0L
        val reminderBeforeMinutes = (args["reminderBeforeMinutes"] as? Number)?.toInt() ?: 15
        val soundStyle = (args["soundStyle"] as? String)?.ifBlank { "GENTLE_CHIME" } ?: "GENTLE_CHIME"
        val soundUri = (args["soundUri"] as? String) ?: ""
        val voicePrompt = args["voicePrompt"] as? Boolean ?: false
        val bypassSilent = args["bypassSilent"] as? Boolean ?: true
        val quietStart = (args["quietStart"] as? String)?.ifBlank { "22:00" } ?: "22:00"
        val quietEnd = (args["quietEnd"] as? String)?.ifBlank { "06:30" } ?: "06:30"
        val pausedUntilMs = (args["pausedUntilMs"] as? Number)?.toLong() ?: 0L
        val slotLabel = (args["slotLabel"] as? String) ?: ""
        val userId = (args["userId"] as? String) ?: prefs.getString("userId", "") ?: ""
        val apiBaseUrl = (args["apiBaseUrl"] as? String) ?: prefs.getString("apiBaseUrl", "") ?: ""
        val authToken = (args["authToken"] as? String) ?: prefs.getString("authToken", "") ?: ""
        val apiKey = (args["apiKey"] as? String) ?: prefs.getString("apiKey", "android-app-key-abc") ?: "android-app-key-abc"

        prefs.edit()
            .putBoolean("enabled", enabled)
            .putLong("nextDeadlineMs", nextDeadlineMs)
            .putInt("reminderBeforeMinutes", reminderBeforeMinutes.coerceIn(5, 60))
            .putString("soundStyle", soundStyle)
            .putString("soundUri", soundUri)
            .putBoolean("voicePrompt", voicePrompt)
            .putBoolean("bypassSilent", bypassSilent)
            .putString("quietStart", quietStart)
            .putString("quietEnd", quietEnd)
            .putLong("pausedUntilMs", pausedUntilMs)
            .putString("slotLabel", slotLabel)
            .putString("userId", userId)
            .putString("apiBaseUrl", apiBaseUrl)
            .putString("authToken", authToken)
            .putString("apiKey", apiKey)
            .apply()

        val cfg = readConfig(appCtx)
        return applySchedule(appCtx, cfg)
    }

    fun readConfig(context: Context): AlarmConfig {
        val prefs = context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        return AlarmConfig(
            enabled = prefs.getBoolean("enabled", false),
            nextDeadlineMs = prefs.getLong("nextDeadlineMs", 0L),
            reminderBeforeMinutes = prefs.getInt("reminderBeforeMinutes", 15),
            soundStyle = prefs.getString("soundStyle", "GENTLE_CHIME") ?: "GENTLE_CHIME",
            soundUri = prefs.getString("soundUri", "") ?: "",
            voicePrompt = prefs.getBoolean("voicePrompt", false),
            bypassSilent = prefs.getBoolean("bypassSilent", true),
            quietStart = prefs.getString("quietStart", "22:00") ?: "22:00",
            quietEnd = prefs.getString("quietEnd", "06:30") ?: "06:30",
            pausedUntilMs = prefs.getLong("pausedUntilMs", 0L),
            slotLabel = prefs.getString("slotLabel", "") ?: "",
            userId = prefs.getString("userId", "") ?: "",
            apiBaseUrl = prefs.getString("apiBaseUrl", "") ?: "",
            authToken = prefs.getString("authToken", "") ?: "",
            apiKey = prefs.getString("apiKey", "android-app-key-abc") ?: "android-app-key-abc"
        )
    }

    fun updateDeadlineAndReschedule(context: Context, newDeadlineMs: Long, slotLabel: String = "") {
        val appCtx = context.applicationContext
        val prefs = appCtx.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        prefs.edit()
            .putLong("nextDeadlineMs", newDeadlineMs)
            .apply {
                if (slotLabel.isNotBlank()) putString("slotLabel", slotLabel)
            }
            .apply()
        val cfg = readConfig(appCtx)
        if (cfg.enabled) {
            applySchedule(appCtx, cfg)
        }
    }

    fun cancelAllAlarms(context: Context, disableInPrefs: Boolean = false) {
        val appCtx = context.applicationContext
        val am = appCtx.getSystemService(Context.ALARM_SERVICE) as? AlarmManager
        if (am != null) {
            cancelOne(appCtx, am, REQ_CODE_L1, CheckinAlarmReceiver.ACTION_TRIGGER_L1)
            cancelOne(appCtx, am, REQ_CODE_L2, CheckinAlarmReceiver.ACTION_TRIGGER_L2)
            cancelOne(appCtx, am, REQ_CODE_L3, CheckinAlarmReceiver.ACTION_TRIGGER_L3)
        }
        if (disableInPrefs) {
            appCtx.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                .edit()
                .putBoolean("enabled", false)
                .apply()
        }
        EmergencyAlarmHelper.stopCheckinReminderSound(appCtx)
    }

    fun restoreAlarmsOnBoot(context: Context) {
        val appCtx = context.applicationContext
        val cfg = readConfig(appCtx)
        if (!cfg.enabled || cfg.nextDeadlineMs <= 0L) return
        Log.i(TAG, "Restoring check-in alarms after boot for deadline=${cfg.nextDeadlineMs}")
        applySchedule(appCtx, cfg)
    }

    fun scheduleTestAlarmInSeconds(
        context: Context,
        delaySeconds: Int = 10,
        level: Int = 3
    ): Map<String, Any> {
        val appCtx = context.applicationContext
        val am = appCtx.getSystemService(Context.ALARM_SERVICE) as? AlarmManager
            ?: return mapOf("scheduled" to false, "reason" to "NO_ALARM_MANAGER")
        val clampedSec = delaySeconds.coerceIn(3, 120)
        val triggerAtMs = System.currentTimeMillis() + clampedSec * 1000L
        val intent = Intent(appCtx, CheckinAlarmReceiver::class.java).apply {
            action = CheckinAlarmReceiver.ACTION_TRIGGER_TEST
            putExtra("testLevel", level)
        }
        val pi = PendingIntent.getBroadcast(
            appCtx,
            REQ_CODE_TEST,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        try {
            val canExact = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                am.canScheduleExactAlarms()
            } else {
                true
            }
            if (canExact) {
                val showIntent = PendingIntent.getActivity(
                    appCtx,
                    REQ_CODE_TEST + 100,
                    Intent(appCtx, MainActivity::class.java),
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                )
                am.setAlarmClock(AlarmManager.AlarmClockInfo(triggerAtMs, showIntent), pi)
            } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAtMs, pi)
            } else {
                am.set(AlarmManager.RTC_WAKEUP, triggerAtMs, pi)
            }
        } catch (e: SecurityException) {
            Log.w(TAG, "Test exact alarm denied, falling back: ${e.message}")
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAtMs, pi)
            } else {
                am.set(AlarmManager.RTC_WAKEUP, triggerAtMs, pi)
            }
        }
        Log.i(TAG, "Scheduled test check-in alarm in ${clampedSec}s (at $triggerAtMs)")
        return mapOf(
            "scheduled" to true,
            "delaySeconds" to clampedSec,
            "triggerAtMs" to triggerAtMs
        )
    }

    private fun applySchedule(context: Context, cfg: AlarmConfig): Map<String, Any> {
        cancelAllAlarms(context, disableInPrefs = false)
        val now = System.currentTimeMillis()
        if (!cfg.enabled || cfg.nextDeadlineMs <= 0L) {
            return mapOf("scheduled" to false, "reason" to "DISABLED_OR_NO_DEADLINE")
        }
        if (cfg.pausedUntilMs > now && cfg.nextDeadlineMs <= cfg.pausedUntilMs) {
            return mapOf("scheduled" to false, "reason" to "PAUSED")
        }

        val am = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager
            ?: return mapOf("scheduled" to false, "reason" to "NO_ALARM_MANAGER")

        val l1Ms = cfg.nextDeadlineMs - cfg.reminderBeforeMinutes * 60_000L
        val l2Ms = cfg.nextDeadlineMs
        val l3Ms = cfg.nextDeadlineMs + 15 * 60_000L

        var scheduledCount = 0
        if (l1Ms > now + 5_000L && !isTimeInQuietHours(l1Ms, cfg.quietStart, cfg.quietEnd)) {
            scheduleOne(context, am, REQ_CODE_L1, CheckinAlarmReceiver.ACTION_TRIGGER_L1, l1Ms, useAlarmClock = false)
            scheduledCount++
        }
        if (l2Ms > now + 5_000L && !isTimeInQuietHours(l2Ms, cfg.quietStart, cfg.quietEnd)) {
            scheduleOne(context, am, REQ_CODE_L2, CheckinAlarmReceiver.ACTION_TRIGGER_L2, l2Ms, useAlarmClock = true)
            scheduledCount++
        }
        if (l3Ms > now + 5_000L && !isTimeInQuietHours(l3Ms, cfg.quietStart, cfg.quietEnd)) {
            scheduleOne(context, am, REQ_CODE_L3, CheckinAlarmReceiver.ACTION_TRIGGER_L3, l3Ms, useAlarmClock = true)
            scheduledCount++
        }

        Log.i(TAG, "Scheduled $scheduledCount check-in alarms (L1=$l1Ms, L2=$l2Ms, L3=$l3Ms)")
        return mapOf(
            "scheduled" to (scheduledCount > 0),
            "scheduledCount" to scheduledCount,
            "l1Ms" to l1Ms,
            "l2Ms" to l2Ms,
            "l3Ms" to l3Ms
        )
    }

    private fun scheduleOne(
        context: Context,
        am: AlarmManager,
        reqCode: Int,
        action: String,
        triggerAtMs: Long,
        useAlarmClock: Boolean
    ) {
        val intent = Intent(context, CheckinAlarmReceiver::class.java).apply {
            this.action = action
        }
        val pi = PendingIntent.getBroadcast(
            context,
            reqCode,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        try {
            val canExact = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                am.canScheduleExactAlarms()
            } else {
                true
            }
            if (useAlarmClock && canExact) {
                val showIntent = PendingIntent.getActivity(
                    context,
                    reqCode + 100,
                    Intent(context, MainActivity::class.java),
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                )
                am.setAlarmClock(AlarmManager.AlarmClockInfo(triggerAtMs, showIntent), pi)
            } else if (canExact && Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                am.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAtMs, pi)
            } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAtMs, pi)
            } else {
                am.set(AlarmManager.RTC_WAKEUP, triggerAtMs, pi)
            }
        } catch (e: SecurityException) {
            Log.w(TAG, "Exact alarm permission denied, falling back to setAndAllowWhileIdle: ${e.message}")
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAtMs, pi)
            } else {
                am.set(AlarmManager.RTC_WAKEUP, triggerAtMs, pi)
            }
        }
    }

    private fun cancelOne(context: Context, am: AlarmManager, reqCode: Int, action: String) {
        val intent = Intent(context, CheckinAlarmReceiver::class.java).apply {
            this.action = action
        }
        val pi = PendingIntent.getBroadcast(
            context,
            reqCode,
            intent,
            PendingIntent.FLAG_NO_CREATE or PendingIntent.FLAG_IMMUTABLE
        )
        if (pi != null) {
            am.cancel(pi)
            pi.cancel()
        }
    }

    fun isTimeInQuietHours(timeMs: Long, quietStart: String, quietEnd: String): Boolean {
        val startMin = parseHHmm(quietStart) ?: return false
        val endMin = parseHHmm(quietEnd) ?: return false
        if (startMin == endMin) return false
        val cal = Calendar.getInstance().apply { timeInMillis = timeMs }
        val curMin = cal.get(Calendar.HOUR_OF_DAY) * 60 + cal.get(Calendar.MINUTE)
        return if (startMin < endMin) {
            curMin in startMin until endMin
        } else {
            curMin >= startMin || curMin < endMin
        }
    }

    private fun parseHHmm(hhmm: String): Int? {
        val parts = hhmm.trim().split(":")
        if (parts.size != 2) return null
        val h = parts[0].toIntOrNull() ?: return null
        val m = parts[1].toIntOrNull() ?: return null
        if (h !in 0..23 || m !in 0..59) return null
        return h * 60 + m
    }
}
