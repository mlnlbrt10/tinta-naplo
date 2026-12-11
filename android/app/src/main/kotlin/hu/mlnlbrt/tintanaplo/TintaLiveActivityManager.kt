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

/**
 * Manages Tinta Napló's silent ongoing Live Activity / Samsung Now Bar /
 * Honor MagicOS & generic Android live-progress status notification.
 *
 * Compatibility across Android OEMs:
 * - Samsung One UI 7/8 & Android 16 promoted Live Updates: uses
 *   `IMPORTANCE_DEFAULT` silent channel, `VISIBILITY_PUBLIC`,
 *   `setRequestPromotedOngoing(true)`, `setShortCriticalText("${remaining}p")`,
 *   and API 36+ `NotificationCompat.ProgressStyle` when promoted notifications
 *   are enabled.
 * - Honor (MagicOS) & non-Samsung / API < 36 / non-promoted Android devices:
 *   automatically uses standard `NotificationCompat` ongoing live progress
 *   (`setProgress(100, elapsedPercent, false)`) with concise `"30p"` subtext
 *   and `FOREGROUND_SERVICE_IMMEDIATE` so ongoing lesson progress always stays
 *   visible on the lock screen and notification shade.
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

    private fun isSamsungDevice(): Boolean =
        Build.MANUFACTURER.equals("samsung", ignoreCase = true)

    private fun isHonorOrHuaweiDevice(): Boolean =
        Build.MANUFACTURER.equals("honor", ignoreCase = true) ||
            Build.BRAND.equals("honor", ignoreCase = true) ||
            Build.MANUFACTURER.equals("huawei", ignoreCase = true)

    private fun supportsPromotionSettingsScreen(context: Context): Boolean {
        if (Build.VERSION.SDK_INT < 36) return false
        val intent = Intent(Settings.ACTION_APP_NOTIFICATION_PROMOTION_SETTINGS).apply {
            putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName)
        }
        return runCatching {
            intent.resolveActivity(context.packageManager) != null
        }.getOrDefault(false)
    }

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
        // and MagicOS suppress from the status bar chip and lock screen) with null
        // sound & disabled vibration keeps updates silent while eligible everywhere.
        val channel = NotificationChannel(
            CHANNEL_ID,
            CHANNEL_NAME,
            NotificationManager.IMPORTANCE_DEFAULT,
        ).apply {
            description = "Aktuális óra és visszaszámláló a zárolási képernyőn (Now Bar / Élő értesítés) és az állapotsoron"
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
        val systemAllowed = runCatching { nm.canPostPromotedNotifications() }.getOrDefault(false)
        if (systemAllowed) return true
        // On Honor MagicOS and generic non-Samsung ROMs that do not expose the
        // Android 16 promotion toggle, standard ongoing live-progress fallback
        // works out-of-the-box without blocking on Samsung Now Bar settings.
        if (!isSamsungDevice() && (isHonorOrHuaweiDevice() || !supportsPromotionSettingsScreen(context))) {
            return true
        }
        return false
    }

    fun openPromotedNotificationSettings(context: Context): Boolean {
        val intent = if (Build.VERSION.SDK_INT >= 36 && supportsPromotionSettingsScreen(context)) {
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
        val remainingShort = "${remaining}p"

        val title: String
        val contentText: String
        val shortCriticalText = remainingShort
        val accentColor: Int

        when (state.phase) {
            LivePhase.ACTIVE_LESSON -> {
                accentColor = state.accentColorArgb
                title = "${current.periodBadgeText} ${current.subject}".trim()
                contentText = if (current.room.isNotEmpty()) {
                    "${current.room} • $remainingShort"
                } else {
                    remainingShort
                }
            }
            LivePhase.BREAK -> {
                accentColor = BREAK_ACCENT_ARGB
                val nxt = state.nextLesson ?: current
                title = "Szünet • ${nxt.periodBadgeText} ${nxt.subject}".trim()
                contentText = if (nxt.room.isNotEmpty()) {
                    "${nxt.room} • $remainingShort"
                } else {
                    remainingShort
                }
            }
            LivePhase.BEFORE_SCHOOL -> {
                accentColor = state.accentColorArgb
                title = "${current.periodBadgeText} ${current.subject}".trim()
                contentText = if (current.room.isNotEmpty()) {
                    "${current.room} • $remainingShort"
                } else {
                    remainingShort
                }
            }
            LivePhase.AFTER_SCHOOL,
            LivePhase.NO_DATA -> {
                dismiss(context)
                return
            }
        }

        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val systemPromotedGranted = Build.VERSION.SDK_INT >= 36 &&
            runCatching { nm.canPostPromotedNotifications() }.getOrDefault(false)
        // Use Android 16 ProgressStyle when promoted Live Updates are supported
        // and granted (e.g. Samsung One UI 8 / Pixel Android 16); fall back to
        // standard NotificationCompat ongoing determinate progress on Honor
        // MagicOS, non-promoted Android 16 ROMs, and Android <= 15.
        val useApi36ProgressStyle = Build.VERSION.SDK_INT >= 36 &&
            systemPromotedGranted &&
            !isHonorOrHuaweiDevice()

        val builder = NotificationCompat.Builder(context, CHANNEL_ID)
            .setSmallIcon(KretaNotificationDispatcher.resolveLiveActivitySmallIconRes(context))
            .setColor(accentColor)
            .setContentTitle(title.ifBlank { "Élő óra" })
            .setContentText(contentText.ifBlank { remainingShort })
            .setSubText(remainingShort)
            .setOngoing(true)
            .setAutoCancel(false)
            .setOnlyAlertOnce(true)
            .setLocalOnly(true)
            .setCategory(NotificationCompat.CATEGORY_PROGRESS)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setPriority(NotificationCompat.PRIORITY_DEFAULT)
            .setForegroundServiceBehavior(NotificationCompat.FOREGROUND_SERVICE_IMMEDIATE)
            .setWhen(0L)
            .setShowWhen(false)
            .setUsesChronometer(false)
            .setChronometerCountDown(false)
            .setRequestPromotedOngoing(true)
            .setShortCriticalText(shortCriticalText)
            .setContentIntent(
                TintaLiveLessonResolver.createOpenTimetablePendingIntent(context, NOTIFICATION_ID),
            )

        if (useApi36ProgressStyle) {
            val progressStyle = NotificationCompat.ProgressStyle()
                .setProgress(elapsedPercent)
                .setStyledByProgress(true)
                .addProgressSegment(
                    NotificationCompat.ProgressStyle.Segment(100)
                        .setColor(accentColor),
                )
            builder.setStyle(progressStyle)
        } else {
            // Honor (MagicOS), generic Android & Android <= 15 ongoing progress bar
            // paired with CATEGORY_PROGRESS + VISIBILITY_PUBLIC + short "30p" badge.
            builder.setProgress(100, elapsedPercent, false)
        }

        val notification = builder.build()
        if (useApi36ProgressStyle) {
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
