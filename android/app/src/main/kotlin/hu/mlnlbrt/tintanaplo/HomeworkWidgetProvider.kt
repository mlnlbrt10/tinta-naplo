package hu.mlnlbrt.tintanaplo

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Build
import android.view.View
import android.widget.RemoteViews
import org.json.JSONArray
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Date
import java.util.Locale

/**
 * Native OLED/glass Android Home Screen AppWidget displaying upcoming
 * incomplete homeworks with subject, title preview, and relative due date.
 * Automatically updates on dashboard sync & checkbox toggle and opens the
 * Homework filter tab in [MainActivity] on tap.
 */
class HomeworkWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
    ) {
        runCatching {
            updateWidgets(context, appWidgetManager, appWidgetIds)
        }
    }

    override fun onEnabled(context: Context) {
        runCatching { updateAllWidgets(context) }
    }

    companion object {
        const val KEY_HOMEWORK_WIDGET_JSON = "homework_widget_json"
        const val TAB_HOMEWORK = "homework"
        private const val REQUEST_CODE_OPEN_HOMEWORK = 7304
        private const val URGENT_COLOR_ARGB = 0xFFF59E0B.toInt()
        private const val OVERDUE_COLOR_ARGB = 0xFFEF4444.toInt()

        fun saveAndUpdate(
            context: Context,
            homeworkJson: String,
            accentColorArgb: Int? = null,
        ) {
            val prefs = context.getSharedPreferences(
                TintaLiveLessonResolver.PREFS_NAME,
                Context.MODE_PRIVATE,
            )
            prefs.edit().apply {
                putString(KEY_HOMEWORK_WIDGET_JSON, homeworkJson)
                if (accentColorArgb != null) {
                    putInt(TintaLiveLessonResolver.KEY_ACCENT_COLOR_ARGB, accentColorArgb)
                }
            }.apply()
            updateAllWidgets(context)
        }

        fun updateAllWidgets(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(
                ComponentName(context, HomeworkWidgetProvider::class.java),
            )
            if (ids.isEmpty()) return
            updateWidgets(context, manager, ids)
        }

        private fun updateWidgets(
            context: Context,
            manager: AppWidgetManager,
            appWidgetIds: IntArray,
        ) {
            val prefs = context.getSharedPreferences(
                TintaLiveLessonResolver.PREFS_NAME,
                Context.MODE_PRIVATE,
            )
            val accentColor = prefs.getInt(
                TintaLiveLessonResolver.KEY_ACCENT_COLOR_ARGB,
                0xFF38BDF8.toInt(),
            )
            val rawJson = prefs.getString(KEY_HOMEWORK_WIDGET_JSON, null)
            val items = parseIncompleteHomeworks(rawJson)

            val rowSpecs = arrayOf(
                Triple(R.id.hw_row_1, R.id.hw_row_1_subject, Pair(R.id.hw_row_1_title, R.id.hw_row_1_due)),
                Triple(R.id.hw_row_2, R.id.hw_row_2_subject, Pair(R.id.hw_row_2_title, R.id.hw_row_2_due)),
                Triple(R.id.hw_row_3, R.id.hw_row_3_subject, Pair(R.id.hw_row_3_title, R.id.hw_row_3_due)),
                Triple(R.id.hw_row_4, R.id.hw_row_4_subject, Pair(R.id.hw_row_4_title, R.id.hw_row_4_due)),
            )

            val clickIntent = createOpenHomeworkPendingIntent(context)

            for (widgetId in appWidgetIds) {
                val views = RemoteViews(context.packageName, R.layout.tinta_widget_homework)
                views.setOnClickPendingIntent(R.id.hw_widget_root, clickIntent)
                views.setTextColor(R.id.hw_widget_header, accentColor)
                views.setTextViewText(
                    R.id.hw_widget_count,
                    if (items.isEmpty()) "Kész ✓" else "${items.size} db",
                )

                if (items.isEmpty()) {
                    for ((rowId, _, _) in rowSpecs) {
                        views.setViewVisibility(rowId, View.GONE)
                    }
                    views.setViewVisibility(R.id.hw_empty_state, View.VISIBLE)
                    views.setTextViewText(
                        R.id.hw_empty_state,
                        if (rawJson.isNullOrBlank()) {
                            "Nyisd meg a Tinta Naplót a házik szinkronizálásához"
                        } else {
                            "Minden házi kész! 🎉"
                        },
                    )
                } else {
                    views.setViewVisibility(R.id.hw_empty_state, View.GONE)
                    for (idx in rowSpecs.indices) {
                        val (rowId, subjId, pair) = rowSpecs[idx]
                        val (titleId, dueId) = pair
                        if (idx < items.size) {
                            val item = items[idx]
                            views.setViewVisibility(rowId, View.VISIBLE)
                            views.setTextViewText(subjId, item.subject)
                            views.setTextViewText(titleId, item.title)
                            val (dueLabel, dueColor) = formatRelativeDue(item.dueMs, accentColor)
                            views.setTextViewText(dueId, dueLabel)
                            views.setTextColor(dueId, dueColor)
                        } else {
                            views.setViewVisibility(rowId, View.GONE)
                        }
                    }
                }
                manager.updateAppWidget(widgetId, views)
            }
        }

        private data class HomeworkRowItem(
            val subject: String,
            val title: String,
            val dueMs: Long,
        )

        private fun parseIncompleteHomeworks(rawJson: String?): List<HomeworkRowItem> {
            if (rawJson.isNullOrBlank()) return emptyList()
            val out = mutableListOf<HomeworkRowItem>()
            runCatching {
                val root = JSONObject(rawJson)
                val arr: JSONArray = root.optJSONArray("homeworks") ?: return@runCatching
                for (i in 0 until arr.length()) {
                    val obj = arr.optJSONObject(i) ?: continue
                    val subject = obj.optString("subject", "").trim().ifEmpty { "Házi feladat" }
                    val title = obj.optString("title", "").trim().ifEmpty { "Részletek megtekintése" }
                    val dueMs = obj.optLong("dueMs", 0L)
                    out.add(HomeworkRowItem(subject = subject, title = title, dueMs = dueMs))
                }
            }
            out.sortBy { it.dueMs }
            return out
        }

        private fun formatRelativeDue(dueMs: Long, accentColor: Int): Pair<String, Int> {
            if (dueMs <= 0L) return Pair("", accentColor)
            val nowCal = Calendar.getInstance().apply {
                set(Calendar.HOUR_OF_DAY, 0)
                set(Calendar.MINUTE, 0)
                set(Calendar.SECOND, 0)
                set(Calendar.MILLISECOND, 0)
            }
            val dueCal = Calendar.getInstance().apply {
                timeInMillis = dueMs
                set(Calendar.HOUR_OF_DAY, 0)
                set(Calendar.MINUTE, 0)
                set(Calendar.SECOND, 0)
                set(Calendar.MILLISECOND, 0)
            }
            val diffDays = ((dueCal.timeInMillis - nowCal.timeInMillis) / 86_400_000L).toInt()
            return when {
                diffDays < 0 -> Pair("Lejárt", OVERDUE_COLOR_ARGB)
                diffDays == 0 -> Pair("Ma", OVERDUE_COLOR_ARGB)
                diffDays == 1 -> Pair("Holnap", URGENT_COLOR_ARGB)
                else -> {
                    val fmt = SimpleDateFormat("MM.dd.", Locale.getDefault())
                    Pair(fmt.format(Date(dueMs)), accentColor)
                }
            }
        }

        private fun createOpenHomeworkPendingIntent(context: Context): PendingIntent {
            val intent = Intent(context, MainActivity::class.java).apply {
                action = Intent.ACTION_MAIN
                addCategory(Intent.CATEGORY_LAUNCHER)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
                putExtra(TintaLiveLessonResolver.EXTRA_OPEN_TAB, TAB_HOMEWORK)
            }
            val flags = PendingIntent.FLAG_UPDATE_CURRENT or
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    PendingIntent.FLAG_IMMUTABLE
                } else {
                    0
                }
            return PendingIntent.getActivity(context, REQUEST_CODE_OPEN_HOMEWORK, intent, flags)
        }
    }
}
