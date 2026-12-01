package hu.mlnlbrt.tintanaplo.wear.data

import android.content.ComponentName
import android.content.Context
import android.content.pm.PackageManager
import com.google.android.gms.wearable.DataMap
import com.google.android.gms.wearable.PutDataMapRequest
import com.google.android.gms.wearable.Wearable
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.tasks.await

/**
 * Lightweight persisted preferences & launcher icon switcher for Wear OS
 * (Christmas Mode toggle synced with phone via `/tinta/watch_prefs` + Wear app icon).
 */
object WearPrefsStore {
    const val WEAR_DATA_WATCH_PREFS = "/tinta/watch_prefs"
    const val KEY_CHRISTMAS_MODE = "christmas_mode_enabled"
    const val KEY_APP_ICON = "wear_app_icon_preset"
    const val KEY_UPDATED_AT_MS = "updated_at_ms"

    private const val PREFS_NAME = "tinta_wear_fast_cache_v2"

    data class WearUiPrefs(
        val christmasModeEnabled: Boolean = false,
        val appIconPreset: String = "default",
    )

    private val _prefs = MutableStateFlow(WearUiPrefs())
    val prefs: StateFlow<WearUiPrefs> = _prefs.asStateFlow()

    @Volatile
    private var initialized = false

    fun load(context: Context): WearUiPrefs {
        val sp = context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val loaded = WearUiPrefs(
            christmasModeEnabled = sp.getBoolean(KEY_CHRISTMAS_MODE, false),
            appIconPreset = sp.getString(KEY_APP_ICON, "default") ?: "default",
        )
        _prefs.value = loaded
        initialized = true
        return loaded
    }

    fun ensureLoaded(context: Context): WearUiPrefs =
        if (initialized) _prefs.value else load(context)

    fun setChristmasMode(context: Context, enabled: Boolean, syncToPhone: Boolean = true) {
        val appCtx = context.applicationContext
        val sp = appCtx.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        sp.edit().putBoolean(KEY_CHRISTMAS_MODE, enabled).apply()
        val current = ensureLoaded(appCtx)
        _prefs.value = current.copy(christmasModeEnabled = enabled)
        runCatching {
            hu.mlnlbrt.tintanaplo.wear.sync.KretaSyncWorker.requestTileUpdate(appCtx)
        }
        if (syncToPhone) {
            pushChristmasModeToPhoneAsync(appCtx, enabled)
        }
    }

    fun applyIncomingPrefsDataMap(context: Context, dataMap: DataMap) {
        if (!dataMap.containsKey(KEY_CHRISTMAS_MODE)) return
        val enabled = dataMap.getBoolean(KEY_CHRISTMAS_MODE, false)
        setChristmasMode(context, enabled, syncToPhone = false)
    }

    fun setAppIcon(context: Context, iconPreset: String) {
        val appCtx = context.applicationContext
        val normalized = normalizeIconId(iconPreset)
        val sp = appCtx.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        sp.edit().putString(KEY_APP_ICON, normalized).apply()
        val current = ensureLoaded(appCtx)
        _prefs.value = current.copy(appIconPreset = normalized)
        WearIconSwitcher.apply(appCtx, normalized)
    }

    fun normalizeIconId(raw: String): String = when (raw.trim()) {
        "icon_christmas_lights", "christmas_lights" -> "icon_christmas_lights"
        "icon_christmas_cookies_oled", "christmas_cookies_oled" -> "icon_christmas_cookies_oled"
        "icon_christmas_cookies_red", "christmas_cookies_red" -> "icon_christmas_cookies_red"
        else -> "default"
    }

    private fun pushChristmasModeToPhoneAsync(context: Context, enabled: Boolean) {
        runCatching {
            val req = PutDataMapRequest.create(WEAR_DATA_WATCH_PREFS).apply {
                dataMap.putBoolean(KEY_CHRISTMAS_MODE, enabled)
                dataMap.putLong(KEY_UPDATED_AT_MS, System.currentTimeMillis())
                setUrgent()
            }.asPutDataRequest()
            Wearable.getDataClient(context).putDataItem(req)

            val payload = (if (enabled) "1" else "0").toByteArray(Charsets.UTF_8)
            Wearable.getNodeClient(context).connectedNodes.addOnSuccessListener { nodes ->
                for (node in nodes) {
                    runCatching {
                        Wearable.getMessageClient(context)
                            .sendMessage(node.id, WEAR_DATA_WATCH_PREFS, payload)
                    }
                }
            }
        }
    }

    suspend fun pullInitialPrefsFromDataLayer(context: Context) {
        runCatching {
            val items = Wearable.getDataClient(context).dataItems.await()
            try {
                for (item in items) {
                    if (item.uri.path == WEAR_DATA_WATCH_PREFS) {
                        val map = com.google.android.gms.wearable.DataMapItem.fromDataItem(item).dataMap
                        applyIncomingPrefsDataMap(context, map)
                    }
                }
            } finally {
                items.release()
            }
        }
    }
}

object WearIconSwitcher {
    private val ALIAS_BY_ID = mapOf(
        "default" to "hu.mlnlbrt.tintanaplo.wear.MainActivityNormal",
        "icon_christmas_lights" to "hu.mlnlbrt.tintanaplo.wear.MainActivityIconChristmasLights",
        "icon_christmas_cookies_oled" to "hu.mlnlbrt.tintanaplo.wear.MainActivityIconChristmasCookiesOled",
        "icon_christmas_cookies_red" to "hu.mlnlbrt.tintanaplo.wear.MainActivityIconChristmasCookiesRed",
    )

    fun apply(context: Context, presetId: String) {
        val pm = context.packageManager
        val pkg = context.packageName
        val target = ALIAS_BY_ID[WearPrefsStore.normalizeIconId(presetId)]
            ?: ALIAS_BY_ID.getValue("default")
        runCatching {
            pm.setComponentEnabledSetting(
                ComponentName(pkg, target),
                PackageManager.COMPONENT_ENABLED_STATE_ENABLED,
                PackageManager.DONT_KILL_APP,
            )
            for (alias in ALIAS_BY_ID.values) {
                if (alias != target) {
                    pm.setComponentEnabledSetting(
                        ComponentName(pkg, alias),
                        PackageManager.COMPONENT_ENABLED_STATE_DISABLED,
                        PackageManager.DONT_KILL_APP,
                    )
                }
            }
        }
    }
}
