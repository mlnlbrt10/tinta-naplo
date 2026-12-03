package hu.mlnlbrt.tintanaplo

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.os.Build
import android.provider.Settings
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import hu.mlnlbrt.tintanaplo.TintaLiveLessonResolver.LiveLessonState
import hu.mlnlbrt.tintanaplo.TintaLiveLessonResolver.LivePhase
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/**
 * Manages Tinta Napló's silent ongoing Live Activity / Samsung Now Bar
 * status notification (status bar pill + lock screen Now Bar + shade).
 *
 * Android 15/16 (API 35/36) & Samsung One UI 7/8 Now Bar require:
 * - A notification channel with `importance >= IMPORTANCE_DEFAULT`
 *   (silent via `setSound(null, null)` and `enableVibration(false)` — never
 *   `IMPORTANCE_LOW` or `IMPORTANCE_MIN`, which One UI suppresses from the
 *   status bar pill and lock screen Now Bar)
 * - `lockscreenVisibility = Notification.VISIBILITY_PUBLIC` on both channel and notification
 * - `POST_PROMOTED_NOTIFICATIONS` permission in AndroidManifest.xml + user opt-in on API 36+
 * - `setOngoing(true)`, `setAutoCancel(false)`, `setOnlyAlertOnce(true)`
 * - `setCategory(NotificationCompat.CATEGORY_PROGRESS)` & `setPriority(PRIORITY_DEFAULT)`
 * - `setWhen(0L)`, `setShowWhen(false)`, `setUsesChronometer(false)`, `setChronometerCountDown(false)`
 *   so Samsung One UI SystemUI NEVER renders an automatic `mm:ss` countdown timer next to the title
 * - `setRequestPromotedOngoing(true)` + concise `setShortCriticalText(...)` (e.g. `"3. óra"` or `"10:45-ig"`)
 * - On API 36+: native `NotificationCompat.ProgressStyle` ONLY (without conflicting legacy `setProgress`)
 * - On API < 36: `setProgress(100, elapsedPercent, false)`
 * - Valid monochrome vector small icon (`R.drawable.ic_stat_tinta`), NO `setColorized(true)`,
 *   NO `setGroupSummary(true)`, NO `RemoteViews`, and NO `setSilent(true)` on the builder.
 */
object TintaLiveActivityManager {
    private const val TAG = "TintaLiveActivity"
    const val CHANNEL_ID = "tinta_live_lesson_v3"
    private val LEGACY_CHANNEL_IDS = arrayOf(
        "tinta_live_lesson",
        "tinta_live_lesson_v2",
    )
    private const val CHANNEL_NAME = "Élő óra és visszaszámláló (Now Bar)"
    private const val NOTIFICATION_ID = 7201
    private const val BREAK_ACCENT_ARGB = 0xFFF59E0B.toInt()

    fun ensureChannel(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        for (legacyId in LEGACY_CHANNEL_IDS) {
            if (nm.getNotificationChannel(legacyId) != null) {
                nm.deleteNotificationChannel(legacyId)
            }
        }
        val existing = nm.getNotificationChannel(CHANNEL_ID)
        if (existing != null && existing.importance >= NotificationManager.IMPORTANCE_DEFAULT) {
            return
        }

        // IMPORTANCE_DEFAULT (never IMPORTANCE_LOW or IMPORTANCE_MIN, which One UI
        // suppresses from the status bar chip and lock screen Now Bar) with null
        // sound & disabled vibration keeps updates completely silent while eligible
        // for Android 16 Live Updates and Samsung One UI Now Bar promotion.
        val channel = NotificationChannel(
            CHANNEL_ID,
            CHANNEL_NAME,
            NotificationManager.IMPORTANCE_DEFAULT,
        ).apply {
            description = "Aktuális óra és visszaszámláló a zárolási képernyőn (Now Bar) és az állapotsoron"
            setShowBadge(false)
            setSound(null, null)
            enableVibration(false)
            enableLights(false)
            lockscreenVisibility = Notification.VISIBILITY_PUBLIC
        }
        nm.createNotificationChannel(channel)
    }

    fun canPostPromotedNotifications(context: Context): Boolean {
        if (Build.VERSION.SDK_INT < 36) return true
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        return runCatching { nm.canPostPromotedNotifications() }.getOrDefault(false)
    }

    fun openPromotedNotificationSettings(context: Context): Boolean {
        val intent = if (Build.VERSION.SDK_INT >= 36) {
            Intent(Settings.ACTION_APP_NOTIFICATION_PROMOTION_SETTINGS).apply {
                putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
        } else {
            Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).apply {
                putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
        }
        val started = runCatching {
            context.startActivity(intent)
            true
        }.getOrDefault(false)
        if (started) return true

        val fallback = Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).apply {
            putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        return runCatching {
            context.startActivity(fallback)
            true
        }.getOrDefault(false)
    }

    fun dismiss(context: Context) {
        runCatching {
            NotificationManagerCompat.from(context).cancel(NOTIFICATION_ID)
        }
    }

    fun syncNotification(context: Context, state: LiveLessonState) {
        ensureChannel(context)
        if (!state.liveActivityEnabled || !state.shouldShowLiveActivity) {
            dismiss(context)
            return
        }
        val nmCompat = NotificationManagerCompat.from(context)
        if (!nmCompat.areNotificationsEnabled()) {
            return
        }

        val current = state.currentLesson ?: run {
            dismiss(context)
            return
        }

        val remaining = state.remainingMinutes.coerceAtLeast(1)
        val elapsedPercent = (state.progressFraction * 100f).toInt().coerceIn(0, 100)
        val targetEndMs = if (state.windowEndMs > state.nowMs) {
            state.windowEndMs
        } else {
            state.nowMs + remaining * 60_000L
        }
        val endTimeLabel = runCatching {
            SimpleDateFormat("HH:mm", Locale.getDefault()).format(Date(targetEndMs))
        }.getOrDefault("")

        val title: String
        val contentText: String
        val shortCriticalText: String
        val accentColor: Int

        when (state.phase) {
            LivePhase.ACTIVE_LESSON -> {
                accentColor = state.accentColorArgb
                title = "${current.periodBadgeText} ${current.subject}".trim()
                contentText = if (current.room.isNotEmpty()) {
                    "${current.room} • $remaining perc hátra"
                } else {
                    "$remaining perc hátra"
                }
                shortCriticalText = when {
                    endTimeLabel.isNotEmpty() -> "$endTimeLabel-ig"
                    current.period > 0 -> "${current.period}. óra"
                    else -> "${remaining}p"
                }
            }
            LivePhase.BREAK -> {
                accentColor = BREAK_ACCENT_ARGB
                val nxt = state.nextLesson ?: current
                title = "Szünet • Köv: ${nxt.periodBadgeText} ${nxt.subject}".trim()
                contentText = if (nxt.room.isNotEmpty()) {
                    "${nxt.room} • $remaining perc hátra"
                } else {
                    "$remaining perc hátra"
                }
                shortCriticalText = if (endTimeLabel.isNotEmpty()) {
                    "$endTimeLabel-ig"
                } else {
                    "Szünet"
                }
            }
            LivePhase.BEFORE_SCHOOL -> {
                accentColor = state.accentColorArgb
                title = "${current.periodBadgeText} ${current.subject}".trim()
                contentText = if (current.room.isNotEmpty()) {
                    "${current.room} • $remaining perc múlva"
                } else {
                    "$remaining perc múlva"
                }
                shortCriticalText = when {
                    current.period > 0 -> "${current.period}. óra"
                    endTimeLabel.isNotEmpty() -> endTimeLabel
                    else -> "${remaining}p"
                }
            }
            LivePhase.AFTER_SCHOOL,
            LivePhase.NO_DATA -> {
                dismiss(context)
                return
            }
        }

        val builder = NotificationCompat.Builder(context, CHANNEL_ID)
            .setSmallIcon(KretaNotificationDispatcher.resolveLiveActivitySmallIconRes(context))
            .setColor(accentColor)
            .setContentTitle(title.ifBlank { "Élő óra" })
            .setContentText(contentText.ifBlank { "$remaining perc hátra" })
            .setOngoing(true)
            .setAutoCancel(false)
            .setOnlyAlertOnce(true)
            .setCategory(NotificationCompat.CATEGORY_PROGRESS)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setPriority(NotificationCompat.PRIORITY_DEFAULT)
            .setWhen(0L)
            .setShowWhen(false)
            .setUsesChronometer(false)
            .setChronometerCountDown(false)
            .setRequestPromotedOngoing(true)
            .setShortCriticalText(shortCriticalText)
            .setContentIntent(
                TintaLiveLessonResolver.createOpenTimetablePendingIntent(context, NOTIFICATION_ID),
            )

        if (Build.VERSION.SDK_INT >= 36) {
            // Android 16 / One UI 8 Live Updates: use native ProgressStyle exclusively
            // (do not mix legacy setProgress() which can interfere with promotion).
            val progressStyle = NotificationCompat.ProgressStyle()
                .setProgress(elapsedPercent)
                .setStyledByProgress(true)
                .addProgressSegment(
                    NotificationCompat.ProgressStyle.Segment(100)
                        .setColor(accentColor),
                )
            builder.setStyle(progressStyle)
        } else {
            // Android 15 / One UI 7 and earlier: standard determinate progress bar
            // paired with CATEGORY_PROGRESS + VISIBILITY_PUBLIC (no SystemUI mm:ss timer).
            builder.setProgress(100, elapsedPercent, false)
        }

        val notification = builder.build()
        if (Build.VERSION.SDK_INT >= 36) {
            runCatching {
                if (!notification.hasPromotableCharacteristics()) {
                    Log.w(TAG, "Live Activity notification missing promotable characteristics")
                }
            }
        }

        runCatching {
            nmCompat.notify(NOTIFICATION_ID, notification)
        }
    }
}
