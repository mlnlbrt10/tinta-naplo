import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/services.dart';

import '../utils/platform_support.dart';
import '../widgets/christmas_snowfall_overlay.dart';
import 'token_storage_service.dart';

/// Lightweight platform channel service that switches the active launcher icon:
/// - Android: `<activity-alias>` via `PackageManager.setComponentEnabledSetting`.
/// - iOS: `UIApplication.shared.setAlternateIconName(...)` for registered
///   `CFBundleAlternateIcons` (`icon_christmas`, `icon_christmas_oled`, `default`).
class DynamicIconService {
  static const MethodChannel _channel = MethodChannel(
    'hu.mlnlbrt.tintanaplo/dynamic_icon',
  );

  static String? _lastSyncedIconId;
  static String? _pendingIconId;
  static int _requestEpoch = 0;

  @visibleForTesting
  static void resetCacheForTest() {
    _lastSyncedIconId = null;
    _pendingIconId = null;
    _requestEpoch = 0;
  }

  /// Resolves the active icon preset for [prefs] and updates the native
  /// launcher icon when supported by the current platform.
  static Future<void> syncIconWithPrefs(
    UserProfilePrefs prefs, {
    String? mode,
  }) async {
    final preset = AppIconPresetInfo.resolve(prefs);
    final resolvedMode = mode ??
        (prefs.christmasModeEnabled &&
                UserProfilePrefs.isChristmasIconId(preset.id)
            ? 'christmas_auto'
            : 'manual');
    await setAppIcon(preset.id, mode: resolvedMode);
  }

  static bool _isSupportedOnIOS(String normalizedId) =>
      normalizedId == 'icon_normal' ||
      normalizedId == 'default' ||
      normalizedId == 'icon_christmas' ||
      normalizedId == 'icon_christmas_oled' ||
      normalizedId == 'icon_christmas_cookies_oled' ||
      normalizedId == 'icon_christmas_cookies_red' ||
      normalizedId == 'icon_christmas_lights';

  /// Switches the active launcher icon to [iconId]
  /// (`default` / `icon_normal`, `classic`, `icon_oled`,
  /// `icon_christmas_cookies_oled`, `icon_christmas_cookies_red`,
  /// `icon_christmas_lights`, `icon_christmas`, `icon_christmas_oled`, or
  /// `icon_fityma`).
  static Future<String?> setAppIcon(
    String iconId, {
    String mode = 'manual',
  }) async {
    final preset = AppIconPresetInfo.fromId(iconId);
    final isFityma =
        iconId == 'icon_fityma' || iconId == '.MainActivityFityma';
    final isClassic = iconId == 'classic' ||
        iconId == 'icon_classic' ||
        iconId == '.MainActivityClassic';
    final normalizedName = isFityma
        ? 'icon_fityma'
        : (isClassic ? 'classic' : preset.id);

    if (isIOSPlatform) {
      if (!_isSupportedOnIOS(normalizedName)) {
        _lastSyncedIconId = normalizedName;
        return null;
      }
    } else if (!isAndroidPlatform) {
      _lastSyncedIconId = normalizedName;
      return null;
    }

    if (_lastSyncedIconId == normalizedName ||
        _pendingIconId == normalizedName) {
      return null;
    }
    final epoch = ++_requestEpoch;
    _pendingIconId = normalizedName;
    try {
      final appliedAlias = await _channel.invokeMethod<String>(
        'setAppIcon',
        <String, dynamic>{
          'iconName': normalizedName,
          'alias': isFityma
              ? '.MainActivityFityma'
              : (isClassic ? '.MainActivityClassic' : preset.activityAlias),
          'mode': mode,
        },
      );
      if (epoch == _requestEpoch) {
        _lastSyncedIconId = normalizedName;
        _pendingIconId = null;
      }
      return appliedAlias;
    } catch (_) {
      if (epoch == _requestEpoch) {
        _pendingIconId = null;
      }
      // Ignore MissingPluginException in widget tests or unsupported hosts.
      return null;
    }
  }

  /// Queries the currently enabled launcher alias / alternate icon from native.
  static Future<String?> getActiveAlias() async {
    if (!isAndroidPlatform && !isIOSPlatform) {
      return null;
    }
    try {
      return await _channel.invokeMethod<String>('getAppIcon');
    } catch (_) {
      return null;
    }
  }
}
