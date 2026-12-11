import 'dart:math' as math;

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart' as lgw;

import '../services/token_storage_service.dart';
import '../utils/platform_support.dart';
import 'tinta_liquid_glass.dart';

/// Runtime GPU performance tier used to keep Real Liquid Glass at locked 120Hz
/// on flagship GPUs (e.g. Snapdragon 8 Gen 3 / S24 Ultra) while reducing
/// multi-tap blur & blend overhead on lower-end / midrange GPUs (e.g. Honor
/// Magic 8 Lite / Adreno 710 / Snapdragon 6-series).
enum GlassPerformanceTier {
  high,
  balanced,
}

/// Centralized `liquid_glass_widgets: ^1.25.0` optics, spring/stretch physics,
/// quality resolution, and reusable controls used EXCLUSIVELY when Developer
/// Options' "Real Liquid Glass" (`devRealLiquidGlassEnabled`) is enabled.
///
/// Impeller safety rules enforced throughout:
/// - Never wrap `lgw.*` glass surfaces in Flutter `Opacity`, `AnimatedOpacity`,
///   `FadeTransition`, or `ClipRRect` (which breaks live backdrop sampling).
/// - Calibrated strong clear-glass refraction optics (`blur: 0.0–0.85`,
///   `thickness: 20.0–26.0`, `refractiveIndex: 1.30–1.42`,
///   `chromaticAberration: 0.40–0.56`, `lightIntensity: 1.75–2.00`,
///   `ambientStrength: 0.48`, `glassColor` dark alpha `0.06`–`0.08`) so
///   underlying text and colors visibly bend around capsule edges while staying
///   GPU-efficient on both flagship and midrange hardware.
class RealLiquidGlassTheme {
  RealLiquidGlassTheme._();

  static const MethodChannel _perfChannel =
      MethodChannel('hu.mlnlbrt.tintanaplo/device_perf');

  static GlassPerformanceTier _performanceTier = GlassPerformanceTier.high;
  static bool _hardwareTierDetected = false;

  /// Active GPU tier (`high` by default / on flagships, `balanced` on
  /// midrange/lower-end Android GPUs).
  static GlassPerformanceTier get performanceTier => _performanceTier;

  static bool get isBalancedGpuTier =>
      _performanceTier == GlassPerformanceTier.balanced;

  @visibleForTesting
  static void setPerformanceTierForTesting(GlassPerformanceTier tier) {
    _performanceTier = tier;
    _hardwareTierDetected = true;
  }

  @visibleForTesting
  static void resetPerformanceTierForTesting() {
    _performanceTier = GlassPerformanceTier.high;
    _hardwareTierDetected = false;
  }

  /// Pure helper classifying Android hardware metadata into [GlassPerformanceTier]
  /// with zero disk or platform overhead.
  static GlassPerformanceTier classifyAndroidHardware({
    String socModel = '',
    String hardware = '',
    String board = '',
    String model = '',
    String manufacturer = '',
    bool isLowRam = false,
  }) {
    if (isLowRam) return GlassPerformanceTier.balanced;
    final combined =
        '$socModel $hardware $board $model $manufacturer'.toLowerCase();
    // Flagship SoCs & GPUs: always keep full 120Hz premium multi-pass optics.
    final isFlagship = RegExp(
      r'(sm8\d{3}|kalama|pineapple|sun|taro|lahaina|sm-s9\d{2}|'
      r'dimensity\s*9\d{3}|mt69\d{2}|exynos\s*2[245]\d{2}|tensor\s*g[345])',
    ).hasMatch(combined);
    if (isFlagship) return GlassPerformanceTier.high;

    // Midrange / lower-end GPUs (e.g. Honor Magic Lite series, Snapdragon 4/6/7s
    // series, Adreno 610/619/710, Helio, midrange Exynos/Unisoc): cut multi-tap
    // blur & blend passes while keeping single-pass Snell refraction smooth.
    final isMidrangeOrLower = RegExp(
      r'(magic\s*\d*\s*lite|brp-|ali-|rmo-|any-|'
      r'sm6\d{3}|sm4\d{3}|sdm6\d{2}|sdm4\d{2}|qcm6\d{3}|sm7125|sm7325|sm7435|'
      r'bengal|khaje|parrot|blair|holi|crow|cliff|stratos|'
      r'helio|mt67\d{2}|mt6833|mt6853|mt6877|mt6879|mt6883|dimensity\s*6\d{3}|'
      r'exynos\s*(850|1280|1330|1380|1480)|s5e8825|s5e8835|s5e8845|'
      r'unisoc|ums\d+|t606|t612|t616|t618|t760)',
    ).hasMatch(combined);
    return isMidrangeOrLower
        ? GlassPerformanceTier.balanced
        : GlassPerformanceTier.high;
  }

  /// Queries Android's in-memory `Build` / `ActivityManager` profile once at
  /// startup (no disk I/O) to adapt blur & shader quality automatically.
  static Future<void> detectHardwareTier() async {
    if (_hardwareTierDetected || !isAndroidPlatform) return;
    _hardwareTierDetected = true;
    try {
      final raw = await _perfChannel
          .invokeMapMethod<String, dynamic>('getGraphicsProfile')
          .timeout(const Duration(milliseconds: 250));
      if (raw == null) return;
      final detected = classifyAndroidHardware(
        socModel: raw['socModel']?.toString() ?? '',
        hardware: raw['hardware']?.toString() ?? '',
        board: raw['board']?.toString() ?? '',
        model: raw['model']?.toString() ?? '',
        manufacturer: raw['manufacturer']?.toString() ?? '',
        isLowRam: raw['isLowRam'] == true,
      );
      if (detected != _performanceTier) {
        _performanceTier = detected;
        TintaLiquidGlassManager.revision.value++;
      }
    } catch (_) {
      // Keep default high tier when channel is unavailable (e.g. unit tests).
    }
  }

  /// Upper-left 135-degree primary specular highlight angle matching `GlassDefaults.lightAngle`.
  static const double specularLightAngle = 0.75 * math.pi;

  /// Stronger convex-dome magnification for bottom navigation droplets so
  /// underlying text and colors visibly bend around the capsule edges.
  static const double tabMagnification = 1.13;

  /// Smooth convex-dome magnification for inline/segmented bars.
  static const double segmentedMagnification = 1.10;

  /// Pronounced meniscus edge pinch curving background lines cleanly along the
  /// capsule perimeter without causing center UV folding.
  static const double indicatorPinchStrength = 0.32;

  /// Springy, elastic jelly squeeze factor for interactive glass buttons/chips.
  static const double buttonStretch = 0.30;

  /// Elastic scale factor on press for interactive glass buttons/chips.
  static const double buttonInteractionScale = 1.05;

  /// Disable native-lens override so `AnimatedGlassIndicator` uses Snell
  /// refraction (`refractiveIndex`, `thickness`, `chromaticAberration`) instead
  /// of flat `IndicatorLensOptics`.
  static const lgw.IndicatorLensOptics tabBarLensOptics =
      lgw.IndicatorLensOptics.disabled;

  /// Disable native-lens override for segmented bars so the indicator droplet
  /// runs full Snell refraction + chromatic edge dispersion.
  static const lgw.IndicatorLensOptics segmentedLensOptics =
      lgw.IndicatorLensOptics.disabled;

  /// Resolves `GlassQuality.premium` on flagship hardware (e.g. S24 Ultra) and
  /// lightweight single-pass `GlassQuality.standard` on balanced/midrange GPUs
  /// (e.g. Honor Magic 8 Lite) to avoid multi-tap blur stalls.
  static lgw.GlassQuality resolveQuality() => isBalancedGpuTier
      ? lgw.GlassQuality.standard
      : lgw.GlassQuality.premium;

  /// Resolves background track quality for `GlassTabBar` surfaces.
  static lgw.GlassQuality resolveBackgroundQuality() => isBalancedGpuTier
      ? lgw.GlassQuality.standard
      : lgw.GlassQuality.premium;

  /// Resolves inner Gaussian blur sigma for `GlassTabBar` (`0.0` on balanced
  /// GPUs to eliminate an extra multi-tap blur pass while preserving refraction).
  static double resolveInnerBlur() => isBalancedGpuTier ? 0.0 : 0.75;

  /// Enables liquid SDF shape blending on flagship GPUs and skips the extra
  /// blend pass on lower-end GPUs for locked high refresh rates.
  static bool resolveEnableBlend() => !isBalancedGpuTier;

  static lgw.LiquidGlassSettings _buildOpticalSettings({
    required Brightness brightness,
    LiquidGlassTuning? tuning,
    Color? tintColor,
    required double blur,
    double? thicknessOverride,
    double? ambientRimOverride,
    double? rimLightOverride,
    double? fresnelOverride,
    double? saturationOverride,
  }) {
    final t = tuning ?? TintaLiquidGlassManager.activeTuning;
    final isDark = brightness == Brightness.dark;
    final refNorm = (t.refraction / LiquidGlassTuning.maxRefraction).clamp(0.0, 1.0);
    final dispNorm =
        (t.chromaticAberration / LiquidGlassTuning.maxChromaticAberration)
            .clamp(0.0, 1.0);
    final lightNorm =
        (t.lightIntensity / LiquidGlassTuning.maxLightIntensity).clamp(0.0, 1.0);

    // Stronger physical bevel thickness + optical glass IOR (1.30–1.42) so
    // background text and colors visibly bend around capsule edges in the exact
    // same single-pass Snell refraction shader (zero extra GPU passes).
    final thickness =
        (thicknessOverride ?? (20.0 + refNorm * 6.0)).clamp(20.0, 26.0);
    final ri = (1.30 + refNorm * 0.12).clamp(1.30, 1.42);
    final dispersion = (0.40 + dispNorm * 0.16).clamp(0.40, 0.56);
    final light = (1.75 + lightNorm * 0.25).clamp(1.75, 2.00);
    final effectiveBlur = isBalancedGpuTier ? 0.0 : blur;

    final glassColor = tintColor != null
        ? (tintColor.a > 0.16
            ? tintColor.withValues(alpha: isDark ? 0.10 : 0.16)
            : tintColor)
        : (isDark
            ? Colors.white.withValues(alpha: 0.06)
            : Colors.white.withValues(alpha: 0.22));

    return lgw.LiquidGlassSettings(
      glassColor: glassColor,
      thickness: thickness,
      blur: effectiveBlur,
      chromaticAberration: dispersion,
      lightAngle: specularLightAngle,
      lightIntensity: light,
      refractiveIndex: ri,
      saturation: saturationOverride ?? (isDark ? 1.42 : 1.26),
      glowIntensity: 0.92,
      ambientStrength: 0.48,
      ambientRim: ambientRimOverride ?? (isDark ? 0.52 : 0.38),
      rimLight: rimLightOverride ?? (isDark ? 0.84 : 0.62),
      rimShade: 0.0,
      rimShadeEnds: 0.0,
      fresnelStrength: fresnelOverride ?? 1.46,
      specularSharpness: lgw.GlassSpecularSharpness.sharp,
      lensModel: lgw.GlassLensModel.spherical,
      platformViewFallbackColor: isDark
          ? const Color(0x88161820)
          : const Color(0xAAF4F6FA),
    );
  }

  /// App-wide classic-optics `GlassThemeData` tuned for `Real Liquid Glass` so
  /// any un-overridden `lgw.*` widget inherits strong edge refraction and crisp
  /// specular depth without blur washout.
  static lgw.GlassThemeData get themeData => const lgw.GlassThemeData(
        style: lgw.GlassStyle.classic,
        dark: lgw.GlassThemeVariant(
          quality: lgw.GlassQuality.premium,
          settings: lgw.GlassThemeSettings(
            glassColor: Color(0x0FFFFFFF),
            thickness: 23.0,
            blur: 0.70,
            chromaticAberration: 0.46,
            lightAngle: specularLightAngle,
            lightIntensity: 1.88,
            ambientStrength: 0.48,
            refractiveIndex: 1.36,
            saturation: 1.42,
            fresnelStrength: 1.46,
            rimLight: 0.84,
            rimShade: 0.0,
            rimShadeEnds: 0.0,
            specularSharpness: lgw.GlassSpecularSharpness.sharp,
            lensModel: lgw.GlassLensModel.spherical,
          ),
        ),
        light: lgw.GlassThemeVariant(
          quality: lgw.GlassQuality.premium,
          settings: lgw.GlassThemeSettings(
            glassColor: Color(0x38FFFFFF),
            thickness: 23.0,
            blur: 0.70,
            chromaticAberration: 0.46,
            lightAngle: specularLightAngle,
            lightIntensity: 1.88,
            ambientStrength: 0.48,
            refractiveIndex: 1.36,
            saturation: 1.26,
            fresnelStrength: 1.46,
            rimLight: 0.62,
            rimShade: 0.0,
            rimShadeEnds: 0.0,
            specularSharpness: lgw.GlassSpecularSharpness.sharp,
            lensModel: lgw.GlassLensModel.spherical,
          ),
        ),
      );

  /// Maps Developer Options live tuning (`LiquidGlassTuning`) into
  /// high-refraction clear-glass `LiquidGlassSettings` (`blur: 0.0–1.0`,
  /// `thickness: 20.0–26.0`, `refractiveIndex: 1.30–1.42`) for bars, pills,
  /// buttons, chips, thumbs, dialogs, and modal sheets.
  static lgw.LiquidGlassSettings trackSettings({
    required Brightness brightness,
    LiquidGlassTuning? tuning,
    Color? tintColor,
    double? blurOverride,
    double? thicknessOverride,
  }) {
    final t = tuning ?? TintaLiquidGlassManager.activeTuning;
    final blurNorm = (t.blur / LiquidGlassTuning.maxBlur).clamp(0.0, 1.0);
    final blur = isBalancedGpuTier
        ? 0.0
        : (blurOverride ?? (0.5 + blurNorm * 0.5)).clamp(0.5, 1.0);
    return _buildOpticalSettings(
      brightness: brightness,
      tuning: t,
      tintColor: tintColor,
      blur: blur,
      thicknessOverride: thicknessOverride,
    );
  }

  /// Visible translucent capsule/circle settings for top Timetable controls and
  /// active day lens (`Colors.white.withValues(alpha: 0.08)` dark fill, glossy
  /// specular rim highlight, and strong curved edge refraction).
  static lgw.LiquidGlassSettings topControlSettings({
    required Brightness brightness,
    LiquidGlassTuning? tuning,
    Color? tintColor,
  }) {
    final isDark = brightness == Brightness.dark;
    final effectiveTint = tintColor != null
        ? Color.alphaBlend(
            tintColor.withValues(alpha: isDark ? 0.12 : 0.16),
            isDark
                ? Colors.white.withValues(alpha: 0.08)
                : Colors.white.withValues(alpha: 0.24),
          )
        : (isDark
            ? Colors.white.withValues(alpha: 0.08)
            : Colors.white.withValues(alpha: 0.24));
    return trackSettings(
      brightness: brightness,
      tuning: tuning,
      tintColor: effectiveTint,
      blurOverride: isBalancedGpuTier ? 0.0 : 0.70,
    );
  }

  /// Clear, high-IOR water-droplet lens optics (`blur: 0.0` at the outer pass
  /// paired with strong Snell refraction `thickness: 20.0–26.0`,
  /// `refractiveIndex: 1.30–1.42`, `chromaticAberration: 0.40–0.56`,
  /// `lightIntensity: 1.75–2.00`, `ambientStrength: 0.48`) with a crisp
  /// wet-glass specular border highlight.
  static lgw.LiquidGlassSettings indicatorSettings({
    required Brightness brightness,
    LiquidGlassTuning? tuning,
    Color? tintColor,
  }) {
    final isDark = brightness == Brightness.dark;
    return _buildOpticalSettings(
      brightness: brightness,
      tuning: tuning,
      tintColor: tintColor ??
          (isDark
              ? Colors.white.withValues(alpha: 0.06)
              : Colors.white.withValues(alpha: 0.22)),
      blur: 0.0,
      ambientRimOverride: isDark ? 0.56 : 0.40,
      rimLightOverride: isDark ? 0.88 : 0.66,
      fresnelOverride: 1.54,
      saturationOverride: isDark ? 1.44 : 1.28,
    );
  }

  /// Translucent resting indicator pill color (never `#000000`, never `alpha: 0`).
  static Color restingIndicatorColor(Brightness brightness, {Color? accent}) {
    final isDark = brightness == Brightness.dark;
    if (accent != null) {
      return Color.alphaBlend(
        accent.withValues(alpha: 0.10),
        isDark
            ? Colors.white.withValues(alpha: 0.11)
            : Colors.white.withValues(alpha: 0.55),
      );
    }
    return isDark
        ? Colors.white.withValues(alpha: 0.11)
        : Colors.white.withValues(alpha: 0.55);
  }
}

/// Visual layout mode for segmented / pill bars when Developer Options'
/// "Real Liquid Glass" is enabled.
enum RealGlassBarStyle {
  /// Borderless full-width segmented lens with transparent track (`Colors.transparent`)
  /// used on Home filter bar, Grades sort bar, Messages folder toggle, and Absences bar.
  borderlessLens,

  /// Translucent frosted-glass capsule track (`GlassTabBar.inline`) used on
  /// Timetable 5-day/7-day weekday selector so weekday labels sit inside a
  /// genuine frosted-glass capsule.
  frostedCapsuleTrack,
}

/// Springy, refractive action pill / button powered by `liquid_glass_widgets`
/// when Developer Options' "Real Liquid Glass" is active, returning [fallback]
/// completely untouched otherwise.
class RealGlassActionButton extends StatelessWidget {
  final UserProfilePrefs? prefs;
  final VoidCallback? onTap;
  final Widget child;
  final Widget fallback;
  final double borderRadius;
  final double? height;
  final double? width;
  final Color? tintColor;
  final EdgeInsetsGeometry padding;
  final bool useOwnLayer;
  final Key? buttonKey;
  final bool expandWidth;

  const RealGlassActionButton({
    super.key,
    required this.onTap,
    required this.child,
    required this.fallback,
    this.prefs,
    this.borderRadius = 18.0,
    this.height,
    this.width,
    this.tintColor,
    this.padding = const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
    this.useOwnLayer = true,
    this.buttonKey,
    this.expandWidth = false,
  });

  @override
  Widget build(BuildContext context) {
    if (isIOSPlatform) {
      if (!NativeIosLiquidGlassSurface.shouldUseNativeView) {
        return fallback;
      }
      final nativeBtn = LiquidGlassButton(
        key: buttonKey,
        onTap: onTap,
        borderRadius: BorderRadius.circular(borderRadius),
        padding: padding,
        tintColor: tintColor,
        child: child,
      );
      if (expandWidth) {
        return SizedBox(width: double.infinity, child: nativeBtn);
      }
      return nativeBtn;
    }
    if (!TintaLiquidGlassManager.isRealGlassActive(prefs)) {
      return fallback;
    }
    final brightness = Theme.of(context).brightness;
    return ValueListenableBuilder<int>(
      valueListenable: TintaLiquidGlassManager.revision,
      builder: (context, _, __) {
        final effectiveTint = onTap == null
            ? (tintColor ?? Colors.white).withValues(alpha: 0.05)
            : tintColor;
        final btn = lgw.GlassButton.custom(
          key: buttonKey,
          onTap: () {
            if (onTap == null) return;
            HapticFeedback.lightImpact();
            onTap!();
          },
          enabled: onTap != null,
          width: width,
          height: height,
          useOwnLayer: useOwnLayer,
          quality: RealLiquidGlassTheme.resolveQuality(),
          stretch: RealLiquidGlassTheme.buttonStretch,
          interactionScale: RealLiquidGlassTheme.buttonInteractionScale,
          shape: lgw.LiquidRoundedSuperellipse(borderRadius: borderRadius),
          settings: RealLiquidGlassTheme.trackSettings(
            brightness: brightness,
            tintColor: effectiveTint,
          ),
          child: Padding(
            padding: padding,
            child: child,
          ),
        );
        if (expandWidth) {
          return SizedBox(width: double.infinity, child: btn);
        }
        return btn;
      },
    );
  }
}

/// Springy, refractive selectable / deletable capsule chip powered by
/// `liquid_glass_widgets` when Real Liquid Glass is active, returning
/// [fallback] untouched otherwise.
class RealGlassChip extends StatelessWidget {
  final UserProfilePrefs? prefs;
  final Widget label;
  final Widget fallback;
  final bool selected;
  final Color? accentColor;
  final VoidCallback? onTap;
  final VoidCallback? onDeleted;
  final EdgeInsetsGeometry padding;

  const RealGlassChip({
    super.key,
    required this.label,
    required this.fallback,
    this.prefs,
    this.selected = false,
    this.accentColor,
    this.onTap,
    this.onDeleted,
    this.padding = const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
  });

  @override
  Widget build(BuildContext context) {
    if (isIOSPlatform || !TintaLiquidGlassManager.isRealGlassActive(prefs)) {
      return fallback;
    }
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final brightness = theme.brightness;
    final isDark = brightness == Brightness.dark;
    final accent = accentColor ?? scheme.primary;
    final tint = selected
        ? accent.withValues(alpha: isDark ? 0.10 : 0.16)
        : accentColor?.withValues(alpha: isDark ? 0.07 : 0.12);

    return ValueListenableBuilder<int>(
      valueListenable: TintaLiquidGlassManager.revision,
      builder: (context, _, __) {
        return lgw.GlassButton.custom(
          onTap: () {
            if (onTap != null) {
              HapticFeedback.selectionClick();
              onTap!();
            } else if (onDeleted != null) {
              HapticFeedback.selectionClick();
              onDeleted!();
            }
          },
          enabled: onTap != null || onDeleted != null,
          useOwnLayer: true,
          quality: RealLiquidGlassTheme.resolveQuality(),
          stretch: RealLiquidGlassTheme.buttonStretch,
          interactionScale: RealLiquidGlassTheme.buttonInteractionScale,
          shape: const lgw.LiquidRoundedSuperellipse(borderRadius: 999),
          settings: RealLiquidGlassTheme.trackSettings(
            brightness: brightness,
            tintColor: tint,
            blurOverride: 0.75,
          ),
          child: Padding(
            padding: padding,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                DefaultTextStyle.merge(
                  style: TextStyle(
                    fontWeight: selected ? FontWeight.w800 : FontWeight.w700,
                    color: selected ? accent : scheme.onSurface,
                  ),
                  child: label,
                ),
                if (onDeleted != null) ...[
                  const SizedBox(width: 6),
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      HapticFeedback.selectionClick();
                      onDeleted!();
                    },
                    child: Icon(
                      Icons.close_rounded,
                      size: 16,
                      color: (accentColor ?? scheme.onSurface)
                          .withValues(alpha: 0.85),
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Compact springy `+/-` stepper button for calculator & threshold controls.
class RealGlassStepperButton extends StatelessWidget {
  final UserProfilePrefs? prefs;
  final IconData icon;
  final VoidCallback? onTap;
  final double size;
  final Color? tintColor;
  final String? tooltip;

  const RealGlassStepperButton({
    super.key,
    required this.icon,
    required this.onTap,
    this.prefs,
    this.size = 32,
    this.tintColor,
    this.tooltip,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final brightness = theme.brightness;
    final enabled = onTap != null;
    if (isIOSPlatform || !TintaLiquidGlassManager.isRealGlassActive(prefs)) {
      return SizedBox(
        width: size,
        height: size,
        child: IconButton(
          padding: EdgeInsets.zero,
          tooltip: tooltip,
          onPressed: onTap,
          icon: Icon(icon, size: 17, color: scheme.primary),
        ),
      );
    }
    return ValueListenableBuilder<int>(
      valueListenable: TintaLiquidGlassManager.revision,
      builder: (context, _, __) {
        return lgw.GlassButton.custom(
          onTap: () {
            if (onTap == null) return;
            HapticFeedback.selectionClick();
            onTap!();
          },
          enabled: enabled,
          width: size,
          height: size,
          useOwnLayer: true,
          quality: RealLiquidGlassTheme.resolveQuality(),
          stretch: RealLiquidGlassTheme.buttonStretch,
          interactionScale: RealLiquidGlassTheme.buttonInteractionScale,
          shape: const lgw.LiquidOval(),
          settings: RealLiquidGlassTheme.trackSettings(
            brightness: brightness,
            tintColor: tintColor ?? scheme.primary.withValues(alpha: 0.08),
            blurOverride: 0.70,
          ),
          child: Center(
            child: Icon(
              icon,
              size: 16,
              color: enabled
                  ? scheme.primary
                  : scheme.onSurface.withValues(alpha: 0.35),
            ),
          ),
        );
      },
    );
  }
}

/// Translucent Liquid Glass modal dialog powered by `liquid_glass_widgets` when
/// Developer Options' "Real Liquid Glass" is enabled, returning [fallback]
/// (`AlertDialog`) completely untouched otherwise.
class RealGlassDialog extends StatelessWidget {
  final UserProfilePrefs? prefs;
  final Widget? title;
  final Widget? content;
  final List<Widget> actions;
  final Widget fallback;
  final double borderRadius;

  const RealGlassDialog({
    super.key,
    required this.fallback,
    this.prefs,
    this.title,
    this.content,
    this.actions = const <Widget>[],
    this.borderRadius = 24.0,
  });

  @override
  Widget build(BuildContext context) {
    final useNativeIosDialog =
        isIOSPlatform && NativeIosLiquidGlassSurface.shouldUseNativeView;
    if (!useNativeIosDialog &&
        (isIOSPlatform || !TintaLiquidGlassManager.isRealGlassActive(prefs))) {
      return fallback;
    }
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final brightness = theme.brightness;
    final isDark = brightness == Brightness.dark;

    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Stack(
          fit: StackFit.passthrough,
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(
              child: IgnorePointer(
                child: useNativeIosDialog
                    ? NativeIosLiquidGlassSurface(
                        key: const ValueKey<String>(
                          'native-ios-dialog-surface',
                        ),
                        borderRadius: BorderRadius.circular(borderRadius),
                        tintColor: scheme.primary,
                        tintOpacity: 0.14,
                        isDark: isDark,
                      )
                    : ValueListenableBuilder<int>(
                        valueListenable: TintaLiquidGlassManager.revision,
                        builder: (context, _, __) {
                          return lgw.GlassContainer(
                            key: const ValueKey<String>(
                              'real-glass-dialog-surface',
                            ),
                            useOwnLayer: true,
                            quality: RealLiquidGlassTheme.resolveQuality(),
                            shape: lgw.LiquidRoundedSuperellipse(
                              borderRadius: borderRadius,
                            ),
                            settings: RealLiquidGlassTheme.trackSettings(
                              brightness: brightness,
                              tintColor: isDark
                                  ? Colors.white.withValues(alpha: 0.06)
                                  : Colors.white.withValues(alpha: 0.24),
                              blurOverride: 1.0,
                            ),
                            child: const SizedBox.expand(),
                          );
                        },
                      ),
              ),
            ),
            Material(
              type: MaterialType.transparency,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(22, 20, 22, 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (title != null)
                      DefaultTextStyle.merge(
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w900,
                          color: scheme.onSurface,
                        ),
                        child: title!,
                      ),
                    if (title != null && content != null)
                      const SizedBox(height: 12),
                    if (content != null)
                      DefaultTextStyle.merge(
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: scheme.onSurface.withValues(alpha: 0.88),
                        ),
                        child: content!,
                      ),
                    if (actions.isNotEmpty) ...[
                      const SizedBox(height: 18),
                      Wrap(
                        alignment: WrapAlignment.end,
                        spacing: 8,
                        runSpacing: 8,
                        children: actions,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Lightweight translucent frosted-glass card surface for dense scrolling lists
/// when Developer Options' "Real Liquid Glass" is active (locked at 120fps).
class RealGlassSolidCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double borderRadius;
  final Color? color;

  const RealGlassSolidCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(14),
    this.borderRadius = 20,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fill = color ??
        (isDark
            ? Colors.white.withValues(alpha: 0.065)
            : Colors.white.withValues(alpha: 0.72));
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(borderRadius),
        border: Border.all(
          color: isDark
              ? Colors.white.withValues(alpha: 0.12)
              : Colors.black.withValues(alpha: 0.08),
          width: 1.0,
        ),
      ),
      child: child,
    );
  }
}
