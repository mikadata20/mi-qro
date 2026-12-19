package com.ngabar.app

import android.app.AlarmManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import androidx.core.app.NotificationCompat

/**
 * Lightweight native Android BroadcastReceiver for Program Hafiz reminders.
 * Works with standard AlarmManager.setAndAllowWhileIdle (no exact-alarm Play policy risk).
 */
class HafizReminderReceiver : BroadcastReceiver() {

    companion object {
        const val CHANNEL_ID = "miqro_hafiz_reminder"
        const val EXTRA_ID = "reminder_id"
        const val EXTRA_TITLE = "reminder_title"
        const val EXTRA_BODY = "reminder_body"
        private const val PREF_NAME = "miqro_hafiz_native_alarms"
        private const val KEY_IDS = "scheduled_ids"

        fun ensureChannel(context: Context) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
                    ?: return
                val existing = nm.getNotificationChannel(CHANNEL_ID)
                if (existing != null) return
                val channel = NotificationChannel(
                    CHANNEL_ID,
                    "Pengingat Program Hafiz",
                    NotificationManager.IMPORTANCE_HIGH,
                ).apply {
                    description = "Jadwal pengingat hafalan Al-Qur'an & Streak Rescue harian Mi-Qro"
                    enableVibration(true)
                }
                nm.createNotificationChannel(channel)
            }
        }

        fun showNotificationNow(
            context: Context,
            id: Int,
            title: String,
            body: String,
        ): Boolean {
            return try {
                ensureChannel(context)
                val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
                    ?: return false

                val launchIntent = Intent(context, MainActivity::class.java).apply {
                    flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP
                }
                val piFlags = PendingIntent.FLAG_UPDATE_CURRENT or
                    (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0)
                val contentPi = PendingIntent.getActivity(context, id, launchIntent, piFlags)

                val notif = NotificationCompat.Builder(context, CHANNEL_ID)
                    .setSmallIcon(R.drawable.ic_notification)
                    .setContentTitle(title)
                    .setContentText(body)
                    .setStyle(NotificationCompat.BigTextStyle().bigText(body))
                    .setPriority(NotificationCompat.PRIORITY_HIGH)
                    .setAutoCancel(true)
                    .setContentIntent(contentPi)
                    .build()

                nm.notify(id, notif)
                true
            } catch (_: Throwable) {
                false
            }
        }

        fun cancelAll(context: Context) {
            try {
                val am = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
                val prefs = context.getSharedPreferences(PREF_NAME, Context.MODE_PRIVATE)
                val ids = prefs.getStringSet(KEY_IDS, emptySet()) ?: emptySet()
                val piFlags = PendingIntent.FLAG_NO_CREATE or
                    (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0)
                for (idStr in ids) {
                    val id = idStr.toIntOrNull() ?: continue
                    val intent = Intent(context, HafizReminderReceiver::class.java)
                    val pi = PendingIntent.getBroadcast(context, id, intent, piFlags)
                    if (pi != null) {
                        am.cancel(pi)
                        pi.cancel()
                    }
                }
                prefs.edit().remove(KEY_IDS).apply()
            } catch (_: Throwable) {}
        }

        fun scheduleBatch(context: Context, reminders: List<Map<String, Any?>>) {
            try {
                ensureChannel(context)
                cancelAll(context)
                val am = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
                val piFlags = PendingIntent.FLAG_UPDATE_CURRENT or
                    (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0)
                val savedIds = mutableSetOf<String>()
                val nowMs = System.currentTimeMillis()

                for (item in reminders) {
                    val id = (item["id"] as? Number)?.toInt() ?: continue
                    val triggerAtMs = (item["triggerAtMs"] as? Number)?.toLong() ?: continue
                    if (triggerAtMs <= nowMs + 10_000L) continue
                    val title = (item["title"] as? String) ?: "Pengingat Hafalan Mi-Qro"
                    val body = (item["body"] as? String) ?: "Waktunya melanjutkan misi hafalan hari ini."

                    val intent = Intent(context, HafizReminderReceiver::class.java).apply {
                        putExtra(EXTRA_ID, id)
                        putExtra(EXTRA_TITLE, title)
                        putExtra(EXTRA_BODY, body)
                    }
                    val pi = PendingIntent.getBroadcast(context, id, intent, piFlags)
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                        am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAtMs, pi)
                    } else {
                        am.set(AlarmManager.RTC_WAKEUP, triggerAtMs, pi)
                    }
                    savedIds.add(id.toString())
                }

                context.getSharedPreferences(PREF_NAME, Context.MODE_PRIVATE)
                    .edit()
                    .putStringSet(KEY_IDS, savedIds)
                    .apply()
            } catch (_: Throwable) {}
        }
    }

    override fun onReceive(context: Context, intent: Intent) {
        val id = intent.getIntExtra(EXTRA_ID, 8100)
        val title = intent.getStringExtra(EXTRA_TITLE) ?: "Pengingat Hafalan Mi-Qro"
        val body = intent.getStringExtra(EXTRA_BODY) ?: "Waktunya melanjutkan target hafalan hari ini."
        showNotificationNow(context, id, title, body)
    }
}
