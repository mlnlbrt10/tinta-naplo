package hu.mlnlbrt.tintanaplo

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import org.json.JSONArray
import org.json.JSONObject

/**
 * Fires customizable afternoon homework due-date reminders 1 day before due
 * date (N hours after the student's last class, or 15:00 fallback), verifying
 * at fire time that at least one homework due tomorrow is still unchecked.
 */
class HomeworkReminderReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) {
        if (intent?.action != ACTION_FIRE_HOMEWORK_REMINDER) return
        val slotIndex = intent.getIntExtra(EXTRA_SLOT_INDEX, -1)
        if (slotIndex < 0) return

        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val rawReminders = prefs.getString(KEY_REMINDERS_JSON, null) ?: return
        val completedSet = loadCompletedHomeworkIds(context, prefs)
        val iconPreset = prefs.getString(KEY_ICON_PRESET, null)

        val arr = runCatching { JSONArray(rawReminders) }.getOrNull() ?: return
        if (slotIndex >= arr.length()) return
        val item = arr.optJSONObject(slotIndex) ?: return

        val keysArr = item.optJSONArray("homeworkKeys")
        var remainingUnchecked = 0
        if (keysArr != null && keysArr.length() > 0) {
            for (i in 0 until keysArr.length()) {
                val k = keysArr.optString(i, "").trim()
                if (k.isNotEmpty() && !completedSet.contains(k)) {
                    remainingUnchecked++
                }
            }
            if (remainingUnchecked == 0) {
                // All homeworks due tomorrow have since been checked off.
                return
            }
        }

        val title = item.optString("title", "Házi feladat emlékeztető")
        val body = if (remainingUnchecked > 0 && keysArr != null && remainingUnchecked != keysArr.length()) {
            "Helószia! Még nincs kész minden házid holnapra ($remainingUnchecked db) 📚"
        } else {
            item.optString("body", "Helószia! Még nincs kész minden házid holnapra 📚")
        }
        val payloadJson = item.optString("payloadJson", "").ifBlank { null }

        KretaNotificationDispatcher.showNotification(
            context.applicationContext,
            NOTIFICATION_BASE_ID + slotIndex,
            "newHomework",
            title,
            body,
            payloadJson = payloadJson,
            iconPresetOverride = iconPreset,
        )
    }

    companion object {
        private const val PREFS_NAME = "tinta_hw_reminders_v1"
        private const val KEY_REMINDERS_JSON = "reminders_json"
        private const val KEY_COMPLETED_IDS_JSON = "completed_ids_json"
        private const val KEY_ACCOUNT_KEY = "account_key"
        private const val KEY_ICON_PRESET = "icon_preset"
        const val ACTION_FIRE_HOMEWORK_REMINDER =
            "hu.mlnlbrt.tintanaplo.ACTION_FIRE_HOMEWORK_REMINDER"
        private const val EXTRA_SLOT_INDEX = "extra_slot_index"
        private const val REQUEST_CODE_BASE = 7600
        private const val NOTIFICATION_BASE_ID = 8600
        private const val MAX_SLOTS = 10

        fun scheduleFromDart(
            context: Context,
            accountKey: String,
            completedIds: List<String>,
            iconPreset: String?,
            reminders: List<Map<*, *>>,
        ) {
            cancelAll(context)
            val arr = JSONArray()
            for (entry in reminders.take(MAX_SLOTS)) {
                val triggerAtMs = (entry["triggerAtMs"] as? Number)?.toLong() ?: continue
                if (triggerAtMs <= System.currentTimeMillis()) continue
                val obj = JSONObject()
                obj.put("triggerAtMs", triggerAtMs)
                obj.put("dueDateIso", entry["dueDateIso"]?.toString().orEmpty())
                obj.put("title", entry["title"]?.toString() ?: "Házi feladat emlékeztető")
                obj.put(
                    "body",
                    entry["body"]?.toString()
                        ?: "Helószia! Még nincs kész minden házid holnapra 📚",
                )
                obj.put("payloadJson", entry["payloadJson"]?.toString().orEmpty())
                val keys = JSONArray()
                val rawKeys = entry["homeworkKeys"] as? List<*>
                rawKeys?.forEach { k ->
                    val s = k?.toString()?.trim().orEmpty()
                    if (s.isNotEmpty()) keys.put(s)
                }
                obj.put("homeworkKeys", keys)
                arr.put(obj)
            }

            val completedArr = JSONArray()
            for (id in completedIds) {
                val clean = id.trim()
                if (clean.isNotEmpty()) completedArr.put(clean)
            }

            context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE).edit()
                .putString(KEY_REMINDERS_JSON, arr.toString())
                .putString(KEY_COMPLETED_IDS_JSON, completedArr.toString())
                .putString(KEY_ACCOUNT_KEY, accountKey)
                .putString(KEY_ICON_PRESET, iconPreset)
                .apply()

            scheduleStoredAlarms(context, arr)
        }

        fun rescheduleAll(context: Context) {
            val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            val raw = prefs.getString(KEY_REMINDERS_JSON, null) ?: return
            val arr = runCatching { JSONArray(raw) }.getOrNull() ?: return
            scheduleStoredAlarms(context, arr)
        }

        fun cancelAll(context: Context) {
            val am = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager
            for (i in 0 until MAX_SLOTS) {
                val pi = buildPendingIntent(context, i, PendingIntent.FLAG_NO_CREATE)
                if (pi != null) {
                    am?.cancel(pi)
                    pi.cancel()
                }
            }
            context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE).edit()
                .remove(KEY_REMINDERS_JSON)
                .apply()
        }

        private fun scheduleStoredAlarms(context: Context, arr: JSONArray) {
            val am = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
            val now = System.currentTimeMillis()
            val canExact = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                runCatching { am.canScheduleExactAlarms() }.getOrDefault(false)
            } else {
                true
            }
            for (i in 0 until minOf(arr.length(), MAX_SLOTS)) {
                val obj = arr.optJSONObject(i) ?: continue
                val triggerAtMs = obj.optLong("triggerAtMs", 0L)
                if (triggerAtMs <= now) continue
                val pi = buildPendingIntent(context, i, PendingIntent.FLAG_UPDATE_CURRENT)
                    ?: continue
                runCatching {
                    if (canExact && Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                        am.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAtMs, pi)
                    } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                        am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAtMs, pi)
                    } else {
                        am.set(AlarmManager.RTC_WAKEUP, triggerAtMs, pi)
                    }
                }
            }
        }

        private fun buildPendingIntent(
            context: Context,
            slotIndex: Int,
            baseFlags: Int,
        ): PendingIntent? {
            val intent = Intent(context, HomeworkReminderReceiver::class.java).apply {
                action = ACTION_FIRE_HOMEWORK_REMINDER
                putExtra(EXTRA_SLOT_INDEX, slotIndex)
            }
            val flags = baseFlags or
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    PendingIntent.FLAG_IMMUTABLE
                } else {
                    0
                }
            return PendingIntent.getBroadcast(
                context,
                REQUEST_CODE_BASE + slotIndex,
                intent,
                flags,
            )
        }

        private fun loadCompletedHomeworkIds(
            context: Context,
            reminderPrefs: android.content.SharedPreferences,
        ): Set<String> {
            val out = mutableSetOf<String>()
            val rawCompleted = reminderPrefs.getString(KEY_COMPLETED_IDS_JSON, null)
            if (!rawCompleted.isNullOrBlank()) {
                runCatching {
                    val arr = JSONArray(rawCompleted)
                    for (i in 0 until arr.length()) {
                        val s = arr.optString(i, "").trim()
                        if (s.isNotEmpty()) out.add(s)
                    }
                }
            }
            // Also inspect FlutterSharedPreferences for any newer checkbox toggles.
            val accountKey = reminderPrefs.getString(KEY_ACCOUNT_KEY, "default") ?: "default"
            val spKey = if (accountKey.isBlank() || accountKey == "default") {
                "flutter.completed_homework_ids_v1"
            } else {
                "flutter.completed_homework_ids_v1_$accountKey"
            }
            val flutterSp = context.getSharedPreferences(
                "FlutterSharedPreferences",
                Context.MODE_PRIVATE,
            )
            val rawList = flutterSp.getString(spKey, null)
            val jsonPrefix = "VGhpcyBpcyB0aGUgcHJlZml4IGZvciBhIGxpc3Qu!"
            if (rawList != null && rawList.startsWith(jsonPrefix)) {
                runCatching {
                    val arr = JSONArray(rawList.removePrefix(jsonPrefix))
                    for (i in 0 until arr.length()) {
                        val s = arr.optString(i, "").trim()
                        if (s.isNotEmpty()) out.add(s)
                    }
                }
            }
            return out
        }
    }
}
