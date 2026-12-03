import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart' as lgw;

import '../services/token_storage_service.dart';
import 'tinta_liquid_glass.dart';

/// Centralized `liquid_glass_widgets: ^1.25.0` optics, spring/stretch physics,
/// quality resolution, and reusable controls used EXCLUSIVELY when Developer
/// Options' "Real Liquid Glass" (`devRealLiquidGlassEnabled`) is enabled.
///
/// Impeller safety rules enforced throughout:
/// - Never wrap `lgw.*` glass surfaces in Flutter `Opacity`, `AnimatedOpacity`,
///   `FadeTransition`, or `ClipRRect` (which breaks live backdrop sampling).
/// - Calibrated smooth convex dome lens optics (`thickness: 16.0–20.0`,
///   `refractiveIndex: 1.16–1.22`, `chromaticAberration: 0.28–0.38`,
///   `lightIntensity: 1.65–1.95`, `ambientStrength: 0.50`, crisp `blur: 2.0–4.0`,
///   top-left specular highlight angle, subtle bottom-right rim reflection,
///   and `GlassQuality.premium` always forced) so lenses cleanly bend and
///   magnify underlying live UI elements without UV-folding icon streaks.
class RealLiquidGlassTheme {
  RealLiquidGlassTheme._();

  /// Upper-left 135-degree primary specular highlight angle matching `GlassDefaults.lightAngle`.
  static const double specularLightAngle = 0.75 * math.pi;

  /// Smooth convex dome magnification for bottom navigation droplets (`1.08–1.12`).
  static const double tabMagnification = 1.10;

  /// Smooth convex dome magnification for inline/segmented bars (`1.08–1.12`).
  static const double segmentedMagnification = 1.09;

  /// Gentle edge pinch strength preventing Snell UV folding on compact icons.
  static const double indicatorPinchStrength = 0.22;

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

  /// Always forces `GlassQuality.premium` for all Real Liquid Glass surfaces.
  /// (`AdaptiveGlass` handles software/Skia/headless test fallback automatically.)
  static lgw.GlassQuality resolveQuality() => lgw.GlassQuality.premium;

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

    final thickness =
        (thicknessOverride ?? (16.0 + refNorm * 4.0)).clamp(16.0, 20.0);
    final ri = (1.16 + refNorm * 0.06).clamp(1.16, 1.22);
    final dispersion = (0.28 + dispNorm * 0.10).clamp(0.28, 0.38);
    final light = (1.65 + lightNorm * 0.30).clamp(1.65, 1.95);

    final glassColor = tintColor != null
        ? (tintColor.a > 0.16
            ? tintColor.withValues(alpha: isDark ? 0.10 : 0.16)
            : tintColor)
        : (isDark
            ? Colors.white.withValues(alpha: 0.08)
            : Colors.white.withValues(alpha: 0.24));

    return lgw.LiquidGlassSettings(
      glassColor: glassColor,
      thickness: thickness,
      blur: blur,
      chromaticAberration: dispersion,
      lightAngle: specularLightAngle,
      lightIntensity: light,
      refractiveIndex: ri,
      saturation: saturationOverride ?? (isDark ? 1.40 : 1.25),
      glowIntensity: 0.90,
      ambientStrength: 0.50,
      ambientRim: ambientRimOverride ?? (isDark ? 0.48 : 0.34),
      rimLight: rimLightOverride ?? (isDark ? 0.72 : 0.54),
      rimShade: 0.0,
      rimShadeEnds: 0.0,
      fresnelStrength: fresnelOverride ?? 1.38,
      specularSharpness: lgw.GlassSpecularSharpness.sharp,
      lensModel: lgw.GlassLensModel.spherical,
      platformViewFallbackColor: isDark
          ? const Color(0x88161820)
          : const Color(0xAAF4F6FA),
    );
  }

  /// App-wide classic-optics `GlassThemeData` tuned for `Real Liquid Glass` so
  /// any un-overridden `lgw.*` widget inherits `GlassQuality.premium` and
  /// convex-dome wet-glass OLED depth.
  static lgw.GlassThemeData get themeData => const lgw.GlassThemeData(
        style: lgw.GlassStyle.classic,
        dark: lgw.GlassThemeVariant(
          quality: lgw.GlassQuality.premium,
          settings: lgw.GlassThemeSettings(
            glassColor: Color(0x14FFFFFF),
            thickness: 18.0,
            blur: 3.0,
            chromaticAberration: 0.33,
            lightAngle: specularLightAngle,
            lightIntensity: 1.80,
            ambientStrength: 0.50,
            refractiveIndex: 1.19,
            saturation: 1.40,
            fresnelStrength: 1.38,
            rimLight: 0.72,
            rimShade: 0.0,
            rimShadeEnds: 0.0,
            specularSharpness: lgw.GlassSpecularSharpness.sharp,
            lensModel: lgw.GlassLensModel.spherical,
          ),
        ),
        light: lgw.GlassThemeVariant(
          quality: lgw.GlassQuality.premium,
          settings: lgw.GlassThemeSettings(
            glassColor: Color(0x3DFFFFFF),
            thickness: 18.0,
            blur: 3.0,
            chromaticAberration: 0.33,
            lightAngle: specularLightAngle,
            lightIntensity: 1.80,
            ambientStrength: 0.50,
            refractiveIndex: 1.19,
            saturation: 1.25,
            fresnelStrength: 1.38,
            rimLight: 0.54,
            rimShade: 0.0,
            rimShadeEnds: 0.0,
            specularSharpness: lgw.GlassSpecularSharpness.sharp,
            lensModel: lgw.GlassLensModel.spherical,
          ),
        ),
      );

  /// Maps Developer Options live tuning (`LiquidGlassTuning`) into smooth
  /// convex-dome optical `LiquidGlassSettings` for tracks, buttons, chips,
  /// dialogs, and modal sheets.
  static lgw.LiquidGlassSettings trackSettings({
    required Brightness brightness,
    LiquidGlassTuning? tuning,
    Color? tintColor,
    double? blurOverride,
    double? thicknessOverride,
  }) {
    final t = tuning ?? TintaLiquidGlassManager.activeTuning;
    final blurNorm = (t.blur / LiquidGlassTuning.maxBlur).clamp(0.0, 1.0);
    final blur = (blurOverride ?? (2.0 + blurNorm * 2.0)).clamp(2.0, 4.0);
    return _buildOpticalSettings(
      brightness: brightness,
      tuning: t,
      tintColor: tintColor,
      blur: blur,
      thicknessOverride: thicknessOverride,
    );
  }

  /// Clear, convex-dome, glossy lens droplet optics (`blur: 0.0`,
  /// `thickness: 16–20`, `refractiveIndex: 1.16–1.22`, `chromaticAberration:
  /// 0.28–0.38`, `lightIntensity: 1.65–1.95`, `ambientStrength: 0.50`) with
  /// bright top-left specular rim highlights across every pointer state.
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
              ? Colors.white.withValues(alpha: 0.08)
              : Colors.white.withValues(alpha: 0.24)),
      blur: 0.0,
      ambientRimOverride: isDark ? 0.52 : 0.36,
      rimLightOverride: isDark ? 0.78 : 0.58,
      fresnelOverride: 1.42,
      saturationOverride: isDark ? 1.42 : 1.26,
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
    if (!TintaLiquidGlassManager.isRealGlassActive(prefs)) {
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
            blurOverride: 2.8,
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
    if (!TintaLiquidGlassManager.isRealGlassActive(prefs)) {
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
            blurOverride: 2.6,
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
    if (!TintaLiquidGlassManager.isRealGlassActive(prefs)) {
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
                child: ValueListenableBuilder<int>(
                  valueListenable: TintaLiquidGlassManager.revision,
                  builder: (context, _, __) {
                    return lgw.GlassContainer(
                      key: const ValueKey<String>('real-glass-dialog-surface'),
                      useOwnLayer: true,
                      quality: RealLiquidGlassTheme.resolveQuality(),
                      shape: lgw.LiquidRoundedSuperellipse(
                        borderRadius: borderRadius,
                      ),
                      settings: RealLiquidGlassTheme.trackSettings(
                        brightness: brightness,
                        tintColor: isDark
                            ? Colors.white.withValues(alpha: 0.08)
                            : Colors.white.withValues(alpha: 0.24),
                        blurOverride: 3.6,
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

/// High-contrast solid OLED dark surface for dense scrolling list cards when
/// Real Liquid Glass is active (uses `GlassSurfaceStyle.solid` for 120fps).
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
    return lgw.GlassContainer.card(
      surfaceStyle: lgw.GlassSurfaceStyle.solid,
      padding: padding,
      shape: lgw.LiquidRoundedSuperellipse(borderRadius: borderRadius),
      color: color,
      child: child,
    );
  }
}
