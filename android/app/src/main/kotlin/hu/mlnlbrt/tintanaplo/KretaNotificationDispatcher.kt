package hu.mlnlbrt.tintanaplo

import android.Manifest
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.BitmapShader
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Path
import android.graphics.Shader
import android.graphics.drawable.AdaptiveIconDrawable
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.core.app.Person
import androidx.core.content.ContextCompat
import androidx.core.graphics.drawable.IconCompat
import androidx.work.BackoffPolicy
import androidx.work.Constraints
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.ExistingWorkPolicy
import androidx.work.NetworkType
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.WorkManager
import org.json.JSONObject
import java.util.concurrent.TimeUnit

object KretaNotificationDispatcher {
    const val CHANNEL_ID = "tinta_kreta_alerts"
    const val CHANNEL_NAME = "KRÉTA Értesítések"
    const val WORK_NAME = "tinta_kreta_bg_sync"
    const val IMMEDIATE_WORK_NAME = "tinta_kreta_immediate_sync"
    const val FLUTTER_PREFS_NAME = "FlutterSharedPreferences"
    const val KEY_NOTIFICATION_CONFIG = "flutter.kreta_notification_config_v1"
    const val KEY_PROFILE_PREFS = "flutter.tinta_profile_prefs_v1"
    const val KEY_LAST_SYNC_INTERVAL = "tinta_bg_sync_last_interval_min"
    const val EXTRA_NOTIFICATION_PAYLOAD = "extra_notification_payload"

    fun isChristmasModeEnabled(context: Context): Boolean {
        return runCatching {
            val prefs = context.getSharedPreferences(FLUTTER_PREFS_NAME, Context.MODE_PRIVATE)
            val raw = prefs.getString(KEY_PROFILE_PREFS, null) ?: return false
            JSONObject(raw).optBoolean("christmasModeEnabled", false)
        }.getOrDefault(false)
    }

    fun isSurpriseGradesEnabled(context: Context): Boolean {
        return runCatching {
            val prefs = context.getSharedPreferences(FLUTTER_PREFS_NAME, Context.MODE_PRIVATE)
            val raw = prefs.getString(KEY_PROFILE_PREFS, null) ?: return false
            val obj = JSONObject(raw)
            val extras = obj.optJSONObject("extras") ?: return false
            extras.optBoolean("surpriseGradesEnabled", false)
        }.getOrDefault(false)
    }

    fun isMommyModeEnabled(context: Context): Boolean {
        return runCatching {
            val prefs = context.getSharedPreferences(FLUTTER_PREFS_NAME, Context.MODE_PRIVATE)
            if (!prefs.getBoolean("flutter.mommy_mode_unlocked", false)) return false
            val raw = prefs.getString(KEY_PROFILE_PREFS, null) ?: return false
            val obj = JSONObject(raw)
            if (obj.optBoolean("uwuModeEnabled", false)) return false
            val extras = obj.optJSONObject("extras") ?: return false
            extras.optBoolean("mommy_mode_unlocked", false) &&
                extras.optBoolean("devMommyModeEnabled", false)
        }.getOrDefault(false)
    }

    @Volatile
    private var cachedLargeIconResId: Int = 0
    @Volatile
    private var cachedLargeIconBitmap: Bitmap? = null

    /**
     * Strictly returns the clean monochrome status-bar silhouette icon (`R.drawable.ic_notification`)
     * for standard notifications so the status bar badge stays consistent.
     */
    fun resolveSmallIconRes(@Suppress("UNUSED_PARAMETER") context: Context): Int {
        return R.drawable.ic_notification
    }

    /**
     * Returns the monochrome silhouette icon for Now Bar / Live Updates.
     */
    fun resolveLiveActivitySmallIconRes(context: Context): Int {
        return if (isChristmasModeEnabled(context)) {
            R.drawable.ic_notification_christmas
        } else {
            R.drawable.ic_notification
        }
    }

    private fun isGenericDefaultIconKey(rawKey: String?): Boolean {
        val clean = rawKey?.trim().orEmpty()
        return clean.isEmpty() ||
            clean == "default" ||
            clean == "icon_normal" ||
            clean == "normal" ||
            clean == ".MainActivityNormal" ||
            clean == "MainActivityNormal"
    }

    private fun mipmapForIconKey(rawKey: String?): Int? {
        val clean = rawKey?.trim().orEmpty()
        return when (clean) {
            "classic", "icon_classic", ".MainActivityClassic", "MainActivityClassic" ->
                R.mipmap.ic_launcher_classic
            "oled", "icon_oled", "minimal_oled", ".MainActivityOled", "MainActivityOled" ->
                R.mipmap.ic_launcher_oled
            "icon_christmas_cookies_oled", "christmas_cookies_oled",
            "icon_christmas_oled", "christmas_oled",
            ".MainActivityIconChristmasCookiesOled", "MainActivityIconChristmasCookiesOled" ->
                R.mipmap.icon_christmas_cookies_oled
            "icon_christmas_cookies_red", "christmas_cookies_red",
            "icon_christmas", "christmas",
            ".MainActivityIconChristmasCookiesRed", "MainActivityIconChristmasCookiesRed" ->
                R.mipmap.icon_christmas_cookies_red
            "fityma", "icon_fityma", ".MainActivityFityma", "MainActivityFityma" ->
                R.mipmap.ic_launcher_fityma
            "default", "icon_normal", "normal", ".MainActivityNormal", "MainActivityNormal" ->
                R.mipmap.ic_launcher
            else -> null
        }
    }

    fun resolveActiveLauncherIconRes(
        context: Context,
        iconPresetOverride: String? = null,
    ): Int {
        val trimmedOverride = iconPresetOverride?.trim().orEmpty()
        if (!isGenericDefaultIconKey(trimmedOverride)) {
            mipmapForIconKey(trimmedOverride)?.let { return it }
        }

        runCatching {
            val iconPrefs = context.getSharedPreferences("tinta_icon_prefs", Context.MODE_PRIVATE)
            val savedAlias = iconPrefs.getString("active_icon_alias", null)
            if (!isGenericDefaultIconKey(savedAlias)) {
                mipmapForIconKey(savedAlias)?.let { return it }
            }
        }

        runCatching {
            val pm = context.packageManager
            val pkg = context.packageName
            val aliases = listOf(
                ".MainActivityClassic" to R.mipmap.ic_launcher_classic,
                ".MainActivityOled" to R.mipmap.ic_launcher_oled,
                ".MainActivityIconChristmasCookiesOled" to R.mipmap.icon_christmas_cookies_oled,
                ".MainActivityIconChristmasCookiesRed" to R.mipmap.icon_christmas_cookies_red,
                ".MainActivityFityma" to R.mipmap.ic_launcher_fityma,
                ".MainActivityNormal" to R.mipmap.ic_launcher,
            )
            for ((alias, resId) in aliases) {
                val state = pm.getComponentEnabledSetting(ComponentName(pkg, "$pkg$alias"))
                if (state == PackageManager.COMPONENT_ENABLED_STATE_ENABLED) {
                    return resId
                }
            }
        }

        runCatching {
            val flutterPrefs = context.getSharedPreferences(FLUTTER_PREFS_NAME, Context.MODE_PRIVATE)
            val raw = flutterPrefs.getString(KEY_PROFILE_PREFS, null)
            if (!raw.isNullOrBlank()) {
                val json = JSONObject(raw)
                val extras = json.optJSONObject("extras")
                if (extras?.optBoolean("fitymaModeEnabled", false) == true) {
                    return R.mipmap.ic_launcher_fityma
                }
                val preset = json.optString("appIconPreset", "")
                if (!isGenericDefaultIconKey(preset)) {
                    mipmapForIconKey(preset)?.let { return it }
                }
                if (json.optBoolean("christmasModeEnabled", false)) {
                    val themeStyle = json.optString("themeStyle", "")
                    return if (themeStyle.contains("oled", ignoreCase = true)) {
                        R.mipmap.icon_christmas_cookies_oled
                    } else {
                        R.mipmap.icon_christmas_cookies_red
                    }
                }
                mipmapForIconKey(preset)?.let { return it }
            }
        }

        return R.mipmap.ic_launcher
    }

    /**
     * Resolves an accent tint matching the currently active launcher icon.
     */
    fun resolveAccentTintColor(
        context: Context,
        iconPresetOverride: String? = null,
    ): Int {
        return when (resolveActiveLauncherIconRes(context, iconPresetOverride)) {
            R.mipmap.icon_christmas_cookies_red -> 0xFF901D0A.toInt()
            R.mipmap.icon_christmas_cookies_oled -> 0xFFB91C1C.toInt()
            R.mipmap.ic_launcher_fityma -> 0xFFD97706.toInt()
            else -> 0xFF1E293B.toInt()
        }
    }

    /**
     * Renders ONLY a single adaptive-squircle active launcher icon on the LEFT
     * side of the notification (via [NotificationCompat.MessagingStyle] + [Person])
     * and explicitly clears `.setLargeIcon(null)` so Android 12+ / One UI never
     * displays duplicate left (default black) + right (Christmas) app icons.
     */
    fun applySingleLeftIconStyle(
        context: Context,
        builder: NotificationCompat.Builder,
        title: String,
        body: String,
        iconPresetOverride: String? = null,
    ) {
        val squircleBitmap = renderLargeIconBitmap(context, iconPresetOverride)
        builder.setLargeIcon(null as Bitmap?)
        builder.setColor(resolveAccentTintColor(context, iconPresetOverride))
        if (squircleBitmap != null) {
            val sender = Person.Builder()
                .setName(title.ifBlank { "Tinta Napló" })
                .setKey("tinta_active_app_icon")
                .setIcon(IconCompat.createWithBitmap(squircleBitmap))
                .build()
            val msgStyle = NotificationCompat.MessagingStyle(sender)
                .setGroupConversation(false)
                .addMessage(body, System.currentTimeMillis(), sender)
            builder.setStyle(msgStyle)
        } else {
            builder.setStyle(NotificationCompat.BigTextStyle().bigText(body))
        }
    }

    /**
     * Builds a smooth continuous adaptive squircle (superellipse) path so the
     * notification large icon never appears as a raw sharp-cornered square.
     */
    private fun buildAdaptiveSquirclePath(size: Float): Path {
        val c = size * 0.28f
        val k = c * 0.44f
        return Path().apply {
            moveTo(c, 0f)
            lineTo(size - c, 0f)
            cubicTo(size - k, 0f, size, k, size, c)
            lineTo(size, size - c)
            cubicTo(size, size - k, size - k, size, size - c, size)
            lineTo(c, size)
            cubicTo(k, size, 0f, size - k, 0f, size - c)
            lineTo(0f, c)
            cubicTo(0f, k, k, 0f, c, 0f)
            close()
        }
    }

    fun renderLargeIconBitmap(
        context: Context,
        iconPresetOverride: String? = null,
    ): Bitmap? {
        val resId = resolveActiveLauncherIconRes(context, iconPresetOverride)
        val cached = cachedLargeIconBitmap
        if (cached != null && !cached.isRecycled && cachedLargeIconResId == resId) {
            return cached
        }
        return runCatching {
            val drawable = ContextCompat.getDrawable(context, resId) ?: return null
            val size = 192
            // Render the raw icon full-bleed first (expanding AdaptiveIconDrawable
            // layers by 108/72 = 1.5x so the safe zone fills the squircle cleanly).
            val rawBitmap = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
            val rawCanvas = Canvas(rawBitmap)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && drawable is AdaptiveIconDrawable) {
                val bleed = size / 4
                drawable.background?.let { bg ->
                    bg.setBounds(-bleed, -bleed, size + bleed, size + bleed)
                    bg.draw(rawCanvas)
                }
                drawable.foreground?.let { fg ->
                    fg.setBounds(-bleed, -bleed, size + bleed, size + bleed)
                    fg.draw(rawCanvas)
                }
            } else {
                drawable.setBounds(0, 0, size, size)
                drawable.draw(rawCanvas)
            }

            // Apply smooth anti-aliased squircle mask using BitmapShader.
            val maskedBitmap = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
            val maskedCanvas = Canvas(maskedBitmap)
            val shaderPaint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG).apply {
                shader = BitmapShader(rawBitmap, Shader.TileMode.CLAMP, Shader.TileMode.CLAMP)
            }
            maskedCanvas.drawPath(buildAdaptiveSquirclePath(size.toFloat()), shaderPaint)
            rawBitmap.recycle()

            cachedLargeIconResId = resId
            cachedLargeIconBitmap = maskedBitmap
            maskedBitmap
        }.getOrNull()
    }

    private fun sanitizeKeyPart(raw: String): String {
        return raw.trim().replace(Regex("[^A-Za-z0-9._-]"), "_").ifEmpty { "default" }
    }

    /**
     * Shared deduplication key matching Dart's `notified_<account>_<type>_<uid>`
     * inside `FlutterSharedPreferences` so background [KretaSyncWorker] and
     * foreground Flutter sync NEVER fire duplicate alerts for the same item.
     */
    fun dedupPrefsKey(accountKey: String, type: String, itemUid: String): String {
        return "flutter.notified_${sanitizeKeyPart(accountKey)}_${sanitizeKeyPart(type)}_${sanitizeKeyPart(itemUid)}"
    }

    fun isAlreadyNotified(
        prefs: android.content.SharedPreferences,
        accountKey: String,
        type: String,
        itemUid: String,
    ): Boolean {
        if (itemUid.isBlank()) return false
        return prefs.getBoolean(dedupPrefsKey(accountKey, type, itemUid), false)
    }

    fun markNotified(
        prefs: android.content.SharedPreferences,
        accountKey: String,
        type: String,
        itemUid: String,
    ) {
        if (itemUid.isBlank()) return
        prefs.edit().putBoolean(dedupPrefsKey(accountKey, type, itemUid), true).apply()
    }

    fun stableNotificationId(type: String, itemUid: String): Int {
        val hash = ("$type::$itemUid").hashCode() and 0x7fffffff
        return 8200 + (hash % 100_000)
    }

    fun buildDeepLinkPayloadJson(
        type: String,
        id: String = "",
        date: String = "",
        extra: Map<String, Any?> = emptyMap(),
    ): String {
        return JSONObject().apply {
            put("type", type)
            if (id.isNotBlank()) put("id", id)
            if (date.isNotBlank()) put("date", date)
            if (extra.isNotEmpty()) {
                val extraObj = JSONObject()
                for ((k, v) in extra) {
                    if (v != null && v.toString().isNotBlank()) {
                        extraObj.put(k, v)
                    }
                }
                if (extraObj.length() > 0) {
                    put("extra", extraObj)
                }
            }
        }.toString()
    }

    fun applyMommyNotificationCopy(
        category: String,
        title: String,
        body: String,
        gradeValue: Int? = null,
        subject: String = "",
        isExplicit: Boolean = false,
    ): Pair<String, String> {
        val subjPrefix = if (subject.isNotBlank()) "$subject: " else ""
        if (isExplicit) {
            return when (category) {
                "newGrade" -> when (gradeValue) {
                    5 -> "Mommy meglátta az 5-ösödet ⛓️🔥" to
                        (if (body.isNotBlank()) "$body • Tökéletes, engedelmes kiskutyám, este külön jutalmat kapsz!" else "${subjPrefix}Tökéletes, engedelmes kiskutyám, este külön jutalmat kapsz!")
                    4 -> "Mommy meglátta a 4-esedet 💋" to
                        (if (body.isNotBlank()) "$body • Legközelebb 5-öst követel Mommy, különben nincs jutalom!" else "${subjPrefix}Legközelebb 5-öst követel Mommy, különben nincs jutalom!")
                    3 -> "3-as?! Ez gyenge ⛓️" to
                        (if (body.isNotBlank()) "$body • Magyarázd meg Mommynak, miért nem voltál jobb!" else "${subjPrefix}Magyarázd meg Mommynak, miért nem voltál jobb!")
                    2 -> "2-es?! Szigorú fegyelmezés lesz 🔥🖤" to
                        (if (body.isNotBlank()) "$body • Ma este Mommy keményen számonkér rajtad!" else "${subjPrefix}Ma este Mommy keményen számonkér rajtad!")
                    1 -> "EGYES?! Térdre és kérj bocsánatot ⛓️🔥" to
                        (if (body.isNotBlank()) "$body • Ma este nincs kegyelem, kemény büntetést kapsz!" else "${subjPrefix}Ma este nincs kegyelem, kemény büntetést kapsz!")
                    else -> "Mommy leellenőrizte az új jegyedet ⛓️" to body
                }
                "newExam" -> "Új számonkérés! Nincs kifogás ⛓️🔥" to
                    (if (body.isNotBlank()) "$body • Ha nem 5-ös lesz, Mommy megbüntet!" else "Ha nem 5-ös lesz, Mommy megbüntet!")
                "newHomework" -> "Új házi feladat, azonnal láss neki ⛓️" to
                    (if (body.isNotBlank()) "$body • Határidőre kész legyen, különben baj lesz!" else "Határidőre kész legyen, különben baj lesz!")
                "cancelledLesson" -> "Elmarad az órád, de ne lazíts 💋" to
                    (if (body.isNotBlank()) "$body • Használd ki okosan, Mommy ellenőrzi!" else "Használd ki okosan, Mommy ellenőrzi!")
                "substitution" -> "Helyettesítés! Viselkedj rendesen ⛓️" to
                    (if (body.isNotBlank()) "$body • Ne merj rosszalkodni Mommy háta mögött!" else "Ne merj rosszalkodni Mommy háta mögött!")
                "lateArrival" -> "ELKÉSTÉL?! Azonnal magyarázatot kérek 🔥🖤" to
                    (if (body.isNotBlank()) "$body • Még egy késés, és Mommy keményen megbüntet!" else "Még egy késés, és Mommy keményen megbüntet!")
                "absence" -> "HIÁNYZÁS?! Engedély nélkül lógtál?! ⛓️🔥" to
                    (if (body.isNotBlank()) "$body • Este elszámolsz Mommynak minden perccel!" else "Este elszámolsz Mommynak minden perccel!")
                "newMessage" -> "Üzeneted jött, azonnal nyisd meg 💋🖤" to body
                else -> "$title ⛓️🔥" to body
            }
        }

        return when (category) {
            "newGrade" -> when (gradeValue) {
                5 -> "Ügyes kisfiú, új ötös! ♡" to
                    (if (body.isNotBlank()) "$body • Mommy nagyon büszke rád!" else "${subjPrefix}Mommy nagyon büszke rád!")
                4 -> "Szép négyes, drágám ♡" to
                    (if (body.isNotBlank()) "$body • Legközelebb ötöst várok!" else "${subjPrefix}Legközelebb ötöst várok!")
                3 -> "Hármas? Gyere ide, beszéljük meg." to
                    (if (body.isNotBlank()) "$body • Ennél sokkal többet várok tőled." else "${subjPrefix}Ennél sokkal többet várok tőled.")
                2 -> "Kettes... Mommy nem örül." to
                    (if (body.isNotBlank()) "$body • Ma este komoly tanulás lesz!" else "${subjPrefix}Ma este komoly tanulás lesz!")
                1 -> "EGYES?! Azonnal a sarokba!" to
                    (if (body.isNotBlank()) "$body • Ma nincs játék, amíg ki nem javítod!" else "${subjPrefix}Ma nincs játék, amíg ki nem javítod!")
                else -> "Új jegyed jött, gyere mutasd ♡" to body
            }
            "newExam" -> "Új számonkérés, felkészülünk ♡" to
                (if (body.isNotBlank()) "$body • Mommy átnézi veled!" else "Mommy átnézi veled!")
            "newHomework" -> "Új házid jött, kicsim ♡" to
                (if (body.isNotBlank()) "$body • Csináld meg ügyesen Mommy kedvéért!" else "Csináld meg ügyesen Mommy kedvéért!")
            "cancelledLesson" -> "Elmarad egy órád, kicsim ♡" to
                (if (body.isNotBlank()) "$body • Pihenj egyet, megérdemled!" else "Pihenj egyet, megérdemled!")
            "substitution" -> "Helyettesítésed lesz, jó fiú ♡" to
                (if (body.isNotBlank()) "$body • Légy ügyes az órán!" else "Légy ügyes az órán!")
            "absence", "lateArrival" -> "Késés vagy hiányzás?! Jelentkezz!" to
                (if (body.isNotBlank()) "$body • Magyarázatot kérek." else "Magyarázatot kérek.")
            "newMessage" -> "Üzeneted jött, drágám ♡" to body
            else -> title to body
        }
    }

    private val PLACEHOLDER_KEYS = listOf(
        "{subject}",
        "{grade}",
        "{weight}",
        "{teacher}",
        "{room}",
        "{date}",
        "{due_date}",
        "{topic}",
        "{substitute_teacher}",
        "{lesson_number}",
        "{minutes}",
        "{excused_status}",
        "{type}",
        "{sender}",
        "{title}",
        "{preview}",
    )

    fun ensureChannel(context: Context) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val manager =
                context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            val channel = NotificationChannel(
                CHANNEL_ID,
                CHANNEL_NAME,
                NotificationManager.IMPORTANCE_HIGH,
            ).apply {
                description = "Azonnali értesítések új jegyekről, számonkérésekről, házi feladatokról, óraváltozásokról, késésekről, hiányzásokról és üzenetekről"
                enableVibration(true)
            }
            manager.createNotificationChannel(channel)
        }
    }

    fun hasNotificationPermission(context: Context): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return true
        return ContextCompat.checkSelfPermission(
            context,
            Manifest.permission.POST_NOTIFICATIONS,
        ) == PackageManager.PERMISSION_GRANTED
    }

    fun showNotification(
        context: Context,
        notificationId: Int,
        category: String,
        title: String,
        body: String,
        payloadJson: String? = null,
        iconPresetOverride: String? = null,
    ) {
        ensureChannel(context)
        if (!hasNotificationPermission(context)) return
        val manager =
            context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

        val openAppIntent = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP
            putExtra("from_kreta_notification", true)
            putExtra("kreta_notification_category", category)
            if (!payloadJson.isNullOrBlank()) {
                putExtra(EXTRA_NOTIFICATION_PAYLOAD, payloadJson)
            }
        }
        val pending = PendingIntent.getActivity(
            context,
            notificationId,
            openAppIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        val builder = NotificationCompat.Builder(context, CHANNEL_ID)
            .setSmallIcon(resolveSmallIconRes(context))
            .setContentTitle(title)
            .setContentText(body)
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setCategory(NotificationCompat.CATEGORY_EVENT)
            .setAutoCancel(true)
            .setContentIntent(pending)
        applySingleLeftIconStyle(
            context = context,
            builder = builder,
            title = title,
            body = body,
            iconPresetOverride = iconPresetOverride,
        )

        runCatching {
            manager.notify(notificationId, builder.build())
        }
    }

    fun schedulePeriodicSync(
        context: Context,
        enabled: Boolean,
        intervalMinutes: Int = 15,
    ) {
        val wm = WorkManager.getInstance(context.applicationContext)
        val prefs = context.getSharedPreferences(FLUTTER_PREFS_NAME, Context.MODE_PRIVATE)
        if (!enabled) {
            wm.cancelUniqueWork(WORK_NAME)
            prefs.edit().remove(KEY_LAST_SYNC_INTERVAL).apply()
            return
        }
        val safeMinutes = intervalMinutes.coerceAtLeast(15)
        val lastInterval = prefs.getInt(KEY_LAST_SYNC_INTERVAL, -1)
        val policy = if (lastInterval == safeMinutes) {
            // Preserve the active periodic timer so opening the app never
            // resets or delays scheduled background sync runs!
            ExistingPeriodicWorkPolicy.KEEP
        } else {
            prefs.edit().putInt(KEY_LAST_SYNC_INTERVAL, safeMinutes).apply()
            ExistingPeriodicWorkPolicy.UPDATE
        }
        val constraints = Constraints.Builder()
            .setRequiredNetworkType(NetworkType.CONNECTED)
            .build()
        val flexMinutes = (safeMinutes / 3).coerceIn(5, 15).toLong()
        val request = PeriodicWorkRequestBuilder<KretaSyncWorker>(
            safeMinutes.toLong(),
            TimeUnit.MINUTES,
            flexMinutes,
            TimeUnit.MINUTES,
        )
            .setConstraints(constraints)
            .setBackoffCriteria(
                BackoffPolicy.EXPONENTIAL,
                30L,
                TimeUnit.SECONDS,
            )
            .build()
        wm.enqueueUniquePeriodicWork(
            WORK_NAME,
            policy,
            request,
        )
    }

    fun enqueueImmediateSync(context: Context) {
        val wm = WorkManager.getInstance(context.applicationContext)
        val constraints = Constraints.Builder()
            .setRequiredNetworkType(NetworkType.CONNECTED)
            .build()
        val request = OneTimeWorkRequestBuilder<KretaSyncWorker>()
            .setConstraints(constraints)
            .setBackoffCriteria(
                BackoffPolicy.EXPONENTIAL,
                15L,
                TimeUnit.SECONDS,
            )
            .build()
        wm.enqueueUniqueWork(
            IMMEDIATE_WORK_NAME,
            ExistingWorkPolicy.REPLACE,
            request,
        )
    }

    fun rescheduleFromSavedPrefs(context: Context) {
        val prefs = context.getSharedPreferences(FLUTTER_PREFS_NAME, Context.MODE_PRIVATE)
        val raw = prefs.getString(KEY_NOTIFICATION_CONFIG, null)
        if (raw.isNullOrBlank()) {
            schedulePeriodicSync(context, enabled = true, intervalMinutes = 15)
            return
        }
        val parsed = runCatching { JSONObject(raw) }.getOrNull() ?: return
        val master = parsed.optBoolean("masterEnabled", true)
        val interval = parsed.optInt("backgroundIntervalMinutes", 15)
        val cats = parsed.optJSONObject("categories")
        val anyEnabled = master && (cats == null || listOf(
            "newGrade" to true,
            "newExam" to true,
            "newHomework" to false,
            "cancelledLesson" to true,
            "substitution" to true,
            "lateArrival" to true,
            "absence" to true,
            "newMessage" to true,
        ).any { (key, defaultOn) ->
            val obj = cats.optJSONObject(key)
            obj?.optBoolean("enabled", defaultOn) ?: defaultOn
        })
        schedulePeriodicSync(context, enabled = anyEnabled, intervalMinutes = interval)
    }

    fun sanitizeKretaText(raw: String?): String {
        if (raw == null) return ""
        val trimmed = raw.trim()
        if (trimmed.isEmpty()) return ""
        return if (trimmed.equals("null", ignoreCase = true) ||
            trimmed.equals("undefined", ignoreCase = true)
        ) {
            ""
        } else {
            trimmed
        }
    }

    fun renderTemplate(template: String, values: Map<String, String>): String {
        var result = template
        for (token in PLACEHOLDER_KEYS) {
            val replacement = sanitizeKretaText(values[token])
            result = result.replace(token, replacement)
        }
        result = result.replace(
            Regex("(?:^|\\s*•\\s*)Helyettesítő:\\s*(?=(?:•|$))", RegexOption.IGNORE_CASE),
            " • ",
        )
        result = result.replace(
            Regex("(?:^|\\s*•\\s*)Terem:\\s*(?=(?:•|$))", RegexOption.IGNORE_CASE),
            " • ",
        )
        result = result.replace(
            Regex("(?:^|\\s*•\\s*)Súly:\\s*(?=(?:•|$))", RegexOption.IGNORE_CASE),
            " • ",
        )
        result = result.replace(
            Regex("(?:^|\\s*•\\s*)Határidő:\\s*(?=(?:•|$))", RegexOption.IGNORE_CASE),
            " • ",
        )
        result = result.replace(
            Regex("(?:^|\\s*•\\s*)\\.\\s*óra(?=\\s*(?:•|$))", RegexOption.IGNORE_CASE),
            " • ",
        )
        result = result.replace(Regex("\\s*•\\s*(?:•\\s*)+"), " • ")
        result = result.replace(Regex("^\\s*•\\s*|\\s*•\\s*$"), "")
        result = result.replace(Regex("\\(\\s*\\)"), "")
        result = result.replace(Regex("\\(\\s*perc\\s*\\)"), "")
        result = result.replace(Regex("\\(\\s*\\.\\s*óra\\s*\\)"), "")
        result = result.replace(Regex(" {2,}"), " ").trim()
        return result
    }

    private val FRONT_VOWELS = setOf('e', 'é', 'i', 'í', 'ö', 'ő', 'ü', 'ű')
    private val FRONT_ROUNDED_VOWELS = setOf('ö', 'ő', 'ü', 'ű')
    private val BACK_VOWELS = setOf('a', 'á', 'o', 'ó', 'u', 'ú')

    private val FRONT_COMPOUND_TAILS = listOf(
        "nevelés", "kezelés", "fejlesztés", "tesztelés", "tervezés",
        "szerkesztés", "elemzés", "mérés", "képzés", "védelem", "elmélet",
        "történet", "történelem", "ismeret", "ismeretek", "rendszer",
        "rendszerek", "főnöki", "főnökök", "főnök", "nyelvek", "nyelvi",
        "nyelv", "kör", "ügy", "zene",
    )

    private val BACK_COMPOUND_TAILS = listOf(
        "rajz", "tan", "tudomány", "gyakorlat", "munka", "irodalom",
        "programozás", "adatbázis", "alkalmazás", "technika", "elektronika",
        "informatika", "matematika", "fizika", "kémia", "biológia", "grafika",
        "statisztika", "etika", "dráma", "média", "kultúra", "hálózatok",
        "hálózat", "szolgálat", "számtan", "mértan",
    )

    private val PERSONA_KEYWORDS = setOf(
        "bad boy", "király", "zseni", "profi", "legenda", "clutch", "béna",
        "gyenge", "bot", "npc", "goat", "császár", "mágus", "ász", "bajnok",
        "hős", "szuperhős", "főnök", "boss", "king", "queen", "god", "sigma",
        "alpha", "gigachad", "chad", "lúzer", "kuka", "amatőr", "kezdő", "menő",
        "brutál", "kemény", "erős", "top", "elit", "elite", "sztár", "star",
        "zseniális", "szuper", "tökéletes", "mester", "isten", "best", "mvp",
        "carry", "okos", "ügyes", "bátor", "lusta", "rosszfiú", "gengszter",
        "noob", "pro", "gyilkos", "terminátor", "nagyon jó", "szép", "csúnya",
    )

    private val POSITIVE_PERSONAS = setOf(
        "király", "zseni", "profi", "legenda", "clutch", "goat", "császár",
        "mágus", "ász", "bajnok", "hős", "szuperhős", "boss", "king", "queen",
        "god", "sigma", "alpha", "gigachad", "chad", "menő", "brutál", "top",
        "elit", "elite", "sztár", "star", "zseniális", "szuper", "tökéletes",
        "mester", "isten", "best", "mvp", "carry", "okos", "ügyes", "pro",
        "nagyon jó",
    )

    private val GRADE_OBJECT_KEYWORDS = setOf(
        "karó", "ötös", "négyes", "hármas", "kettes", "egyes",
        "csillagos ötös", "kampó", "bukta", "bukó", "pipa", "jeles", "jó",
        "közepes", "elégséges", "elégtelen", "dicséret", "százalék", "jegy",
        "pont", "piros pont", "fekete pont", "pacsi", "medál", "arany",
        "ezüst", "bronz", "trófea", "serleg", "kupa", "korona", "jutalom",
        "bomba", "rakéta", "intő", "szaktanári", "nyakleves", "csillag",
        "szívecske", "nulla", "nullás", "1", "2", "3", "4", "5", "1-es",
        "2-es", "3-as", "4-es", "5-ös", "w", "l",
    )

    private val ACCUSATIVE_IRREGULARS = mapOf(
        "ötös" to "ötöst", "négyes" to "négyest", "hármas" to "hármast",
        "kettes" to "kettest", "egyes" to "egyest", "jeles" to "jelest",
        "közepes" to "közepest", "elégséges" to "elégségest",
        "elégtelen" to "elégtelent", "százalék" to "százalékot",
        "jegy" to "jegyet", "pont" to "pontot", "dicséret" to "dicséretet",
        "csillag" to "csillagot", "nullás" to "nullást", "nyakleves" to "nyaklevest",
        "w" to "W-t", "l" to "L-t",
    )

    fun cleanSubjectStem(rawSubject: String): String {
        var s = rawSubject.trim()
        if (s.isEmpty()) return "tantárgy"
        s = s.replace(Regex("\\s*\\([^)]*\\)"), "").trim()
        s = s.replace(Regex("\\s+(?:X{0,2}(?:IX|IV|V?I{0,3}))\\.?$"), "").trim()
        s = s.replace(Regex("\\s+\\d+\\.?$"), "").trim()
        s = s.replace(Regex("[.,:;/-]+\\s*$"), "").trim()
        return s.ifEmpty { "tantárgy" }
    }

    private fun usesBackHarmony(wordLower: String): Boolean {
        if (wordLower.isEmpty()) return true
        for (tail in FRONT_COMPOUND_TAILS) {
            if (wordLower == tail || wordLower.endsWith(tail)) return false
        }
        for (tail in BACK_COMPOUND_TAILS) {
            if (wordLower == tail || wordLower.endsWith(tail)) return true
        }
        var hasBack = false
        var hasFrontRounded = false
        var lastSignificantIsBack = false
        var sawSignificant = false
        for (ch in wordLower) {
            when (ch) {
                in BACK_VOWELS -> {
                    hasBack = true
                    lastSignificantIsBack = true
                    sawSignificant = true
                }
                in FRONT_ROUNDED_VOWELS -> {
                    hasFrontRounded = true
                    lastSignificantIsBack = false
                    sawSignificant = true
                }
            }
        }
        if (sawSignificant) return lastSignificantIsBack
        if (hasFrontRounded) return false
        if (hasBack) return true
        return false
    }

    fun formatSubjectElative(rawSubject: String): String {
        val stem = cleanSubjectStem(rawSubject)
        val parts = stem.split(Regex("[\\s-]+"))
        val lastWord = if (parts.isNotEmpty()) parts.last().lowercase() else stem.lowercase()
        val suffix = if (usesBackHarmony(lastWord)) "ból" else "ből"
        val last = stem.last()
        val prefix = stem.dropLast(1)
        return when (last) {
            'a' -> "${prefix}á$suffix"
            'A' -> "${prefix}Á$suffix"
            'e' -> "${prefix}é$suffix"
            'E' -> "${prefix}É$suffix"
            else -> "$stem$suffix"
        }
    }

    fun formatAccusative(rawPhrase: String): String {
        var clean = rawPhrase.trim().replace(Regex("[.!?]+$"), "").trim()
        if (clean.isEmpty()) return clean
        val lw = clean.lowercase()
        clean = when (lw) {
            "1" -> "egyes"
            "2" -> "kettes"
            "3" -> "hármas"
            "4" -> "négyes"
            "5" -> "ötös"
            "1-es" -> return "1-est"
            "2-es" -> return "2-est"
            "3-as" -> return "3-ast"
            "4-es" -> return "4-est"
            "5-ös" -> return "5-öst"
            else -> clean
        }
        val words = clean.split(Regex("\\s+"))
        val lastOrig = words.last()
        val lastLower = lastOrig.lowercase()
        val inflected = when {
            ACCUSATIVE_IRREGULARS.containsKey(lastLower) -> {
                val base = ACCUSATIVE_IRREGULARS[lastLower]!!
                if (lastOrig.first().isUpperCase()) base.replaceFirstChar { it.uppercase() } else base
            }
            lastLower.endsWith("a") -> lastOrig.dropLast(1) + if (lastOrig.endsWith("A")) "Át" else "át"
            lastLower.endsWith("e") -> lastOrig.dropLast(1) + if (lastOrig.endsWith("E")) "Ét" else "ét"
            Regex("[áéíiíoóöőuúüű]$", RegexOption.IGNORE_CASE).containsMatchIn(lastLower) -> "${lastOrig}t"
            Regex("(?:ly|ny|sz|zs|j|l|n|r|s|z)$", RegexOption.IGNORE_CASE).containsMatchIn(lastLower) -> "${lastOrig}t"
            usesBackHarmony(lastLower) -> "${lastOrig}ot"
            else -> {
                var rounded = false
                for (ch in lastLower.reversed()) {
                    if (ch in FRONT_ROUNDED_VOWELS) {
                        rounded = true
                        break
                    }
                    if (ch in FRONT_VOWELS || ch in BACK_VOWELS) break
                }
                lastOrig + if (rounded) "öt" else "et"
            }
        }
        return if (words.size == 1) inflected else "${words.dropLast(1).joinToString(" ")} $inflected"
    }

    fun buildGradeNotificationBody(
        labelOrTemplate: String,
        subjectName: String,
        gradeValue: Int?,
        legacyValues: Map<String, String>,
    ): String {
        val trimmed = labelOrTemplate.trim()
        if (trimmed.contains('{') && trimmed.contains('}')) {
            return renderTemplate(trimmed, legacyValues)
        }
        val effective = trimmed.ifEmpty {
            when (gradeValue) {
                5 -> "ötös"
                4 -> "négyes"
                3 -> "hármas"
                2 -> "kettes"
                1 -> "egyes"
                else -> "értékelés"
            }
        }
        val elative = formatSubjectElative(subjectName)
        val cleanSubject = cleanSubjectStem(subjectName)
        val punct = Regex("([!?]+)$").find(effective)?.value.orEmpty()
        val labelNoPunct = effective.replace(Regex("[.!?]+$"), "").trim()
        if (labelNoPunct.isEmpty()) return "Új értékelés érkezett $elative"

        val normalized = labelNoPunct.lowercase().replace(Regex("\\s+"), " ").trim()
        val words = normalized.split(" ")
        val kind = when {
            GRADE_OBJECT_KEYWORDS.contains(normalized) -> "object"
            PERSONA_KEYWORDS.contains(normalized) -> "persona"
            Regex("\\b(vagyok|vagy|volt|lett|lettem|voltál|főztem|buktam|jött|össze|sikerült|megvan|meglett|ez|nem|jaj|rip|gg|bro)\\b").containsMatchIn(normalized) || words.size >= 3 -> "phrase"
            words.size == 2 && GRADE_OBJECT_KEYWORDS.contains(words.last()) -> "object"
            words.size == 2 && PERSONA_KEYWORDS.contains(words.last()) -> "persona"
            Regex("(?:telen|talan|ságos|séges|iális|ális|i)$").containsMatchIn(normalized) -> "persona"
            Regex("(?:tem|tam|tál|tél|sz|ok|ek|ök)$").containsMatchIn(normalized) && normalized.length > 4 -> "phrase"
            Regex("(?:ó|ő|a|e)$").containsMatchIn(normalized) -> "object"
            else -> "persona"
        }

        val cap = labelNoPunct.replaceFirstChar { it.uppercase() }
        return when (kind) {
            "persona" -> {
                val endPunct = punct.ifEmpty {
                    if (POSITIVE_PERSONAS.contains(normalized) || (gradeValue != null && gradeValue >= 5)) "!" else ""
                }
                "$cap voltál $elative$endPunct"
            }
            "object" -> {
                val acc = formatAccusative(labelNoPunct).replaceFirstChar { it.uppercase() }
                "$acc kaptál $elative$punct"
            }
            else -> {
                val fitsOutcome = Regex("^(?:ez\\s+|nem\\s+|összejött|sikerült|megvan|meglett|bevált)").containsMatchIn(normalized) && !normalized.contains("vagyok")
                if (fitsOutcome) "$cap $elative$punct" else "$cleanSubject: $labelNoPunct$punct"
            }
        }
    }
}
