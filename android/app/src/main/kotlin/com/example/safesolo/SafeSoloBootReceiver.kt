package com.example.safesolo

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.util.Log

/**
 * Nhóm 22C: Tự động khởi động lại dịch vụ giám sát bảo vệ sau khi khởi động lại đồng hồ / điện thoại.
 */
class SafeSoloBootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) {
        val action = intent?.action ?: return
        if (action != Intent.ACTION_BOOT_COMPLETED && action != Intent.ACTION_MY_PACKAGE_REPLACED) {
            return
        }
        Log.i("SafeSoloBootReceiver", "Received $action — checking background safety service restore")
        try {
            val isWatch = context.packageManager.hasSystemFeature(PackageManager.FEATURE_WATCH)

            // Nhóm 46 Fix: CHỈ khởi động WatchSensorForegroundService trên đồng hồ Wear OS thật.
            // Tuyệt đối không chạy dịch vụ cảm biến cổ tay trên điện thoại (tránh báo té ngã giả khi lắc điện thoại).
            if (isWatch) {
                val svcIntent = Intent(context, WatchSensorForegroundService::class.java)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    context.startForegroundService(svcIntent)
                } else {
                    context.startService(svcIntent)
                }
            }
        } catch (e: Exception) {
            Log.w("SafeSoloBootReceiver", "Could not auto-start WatchSensorForegroundService: ${e.message}")
        }
        try {
            CheckinAlarmManager.restoreAlarmsOnBoot(context)
        } catch (e: Exception) {
            Log.w("SafeSoloBootReceiver", "Could not restore check-in alarms on boot: ${e.message}")
        }
    }
}
