import 'package:flutter/material.dart';

import '../providers/app_providers.dart';
import '../services/token_storage_service.dart';
import '../theme/oled_theme.dart';
import '../utils/platform_support.dart';
import 'christmas_snow_overlay.dart' show SnowAccumulatingCard;
import 'tinta_liquid_glass.dart';

/// Backwards-compatible alias for [SoftGlassCard].
typedef GlassCard = SoftGlassCard;

/// Resolves whether Settings "Liquid Glass" is active and enables glassmorphic
/// `BackdropFilter` surfaces and fluid droplet slider physics.
bool resolveLiquidGlassEnabled([UserProfilePrefs? prefs]) {
  if (isIOSPlatform) return true;
  if (prefs != null) {
    return prefs.effectiveForPlatform().liquidGlassEnabled;
  }
  return UserProfilePrefs.activeLiquidGlassEnabled;
}

/// Resolves whether tactile Liquid Glass bubble spring/droplet physics are
/// active (either via full Liquid Glass mode OR via the Material 3 physics-only
/// toggle).
bool resolveBubblePhysicsEnabled([UserProfilePrefs? prefs]) {
  if (isIOSPlatform) return true;
  if (prefs != null) {
    return prefs.effectiveForPlatform().effectiveBubblePhysicsEnabled;
  }
  return UserProfilePrefs.activeLiquidGlassBubblePhysicsEnabled ||
      UserProfilePrefs.activeLiquidGlassEnabled;
}

/// Backwards-compatible alias for [resolveLiquidGlassEnabled].
bool resolveSoftBlurEnabled([UserProfilePrefs? prefs]) =>
    resolveLiquidGlassEnabled(prefs);

double resolveSoftBlurBackdropSigma([UserProfilePrefs? prefs]) {
  final skin = prefs?.customSkinConfig ?? UserProfilePrefs.activeCustomSkin;
  if (skin.enabled && skin.glassBlur != null) {
    return skin.glassBlur!;
  }
  final customSigma = prefs?.cardBlurSigma;
  if (!isIOSPlatform && customSigma != null && customSigma >= 4.0) {
    return customSigma.clamp(4.0, 24.0);
  }
  return 10.0;
}

/// Returns a lighter scrim behind frosted glass modals and dialogs when Liquid
/// Glass is enabled so blurred underlying content shines cleanly through.
Color resolveSoftBlurBarrierColor(
  BuildContext context, {
  UserProfilePrefs? prefs,
  double solidDarkAlpha = 0.56,
  double solidLightAlpha = 0.34,
  double glassDarkAlpha = 0.30,
  double glassLightAlpha = 0.20,
}) {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  if (resolveLiquidGlassEnabled(prefs)) {
    return Colors.black.withValues(
      alpha: isDark ? glassDarkAlpha : glassLightAlpha,
    );
  }
  return Colors.black.withValues(
    alpha: isDark ? solidDarkAlpha : solidLightAlpha,
  );
}

/// Liquid frosted glass container matching the floating bottom tab bar's
/// `BackdropFilter` + translucent tint + 1px specular border when Settings
/// Liquid Glass is ON, falling back cleanly to a solid opaque Material 3
/// elevated surface without `BackdropFilter` when OFF.
class LiquidGlassSurface extends StatelessWidget {
  final UserProfilePrefs? prefs;
  final Widget child;
  final BorderRadius borderRadius;
  final EdgeInsetsGeometry padding;
  final Color? solidColor;
  final Color? glassTintColor;
  final BoxBorder? border;
  final List<BoxShadow>? boxShadow;
  final bool isDockStyle;

  /// When true, renders a crisp high-contrast solid surface without
  /// `BackdropFilter` even when Liquid Glass is active, preventing double-blur
  /// stacking on expanded modal/detail sheets above already-blurred cards.
  final bool highContrastExpanded;

  /// Optional animation that fades the interior content (and, in solid mode,
  /// the surface) WITHOUT wrapping `BackdropFilter` in an ancestor `Opacity`
  /// layer, ensuring frosted blur is active from frame 0 of route transitions.
  final Animation<double>? contentOpacityAnimation;

  const LiquidGlassSurface({
    super.key,
    this.prefs,
    required this.child,
    this.borderRadius = const BorderRadius.all(Radius.circular(24)),
    this.padding = EdgeInsets.zero,
    this.solidColor,
    this.glassTintColor,
    this.border,
    this.boxShadow,
    this.isDockStyle = false,
    this.highContrastExpanded = false,
    this.contentOpacityAnimation,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final isOled = OledTheme.isPureOledTheme(theme);
    final effectivePrefs =
        prefs ?? AppProvidersScope.maybeOf(context)?.settings.prefs;
    final skin = effectivePrefs?.customSkinConfig ?? UserProfilePrefs.activeCustomSkin;
    final liquidGlassEnabled = resolveLiquidGlassEnabled(effectivePrefs);
    final effectiveRadius = (skin.enabled &&
            skin.cardRadius != null &&
            borderRadius.topLeft.x >= 16.0)
        ? BorderRadius.circular(skin.cardRadius!)
        : borderRadius;
    final effectiveBorderWidth = skin.enabled ? (skin.borderWidth ?? 1.0) : 1.0;
    final effectiveSolidColor = skin.enabled && skin.surface != null
        ? skin.surface!.withValues(alpha: skin.cardOpacity ?? 1.0)
        : solidColor;
    final resolvedSolidColor = highContrastExpanded && liquidGlassEnabled
        ? (effectiveSolidColor ??
            (isDark
                ? (isOled
                    ? const Color(0xF50A0C0B)
                    : const Color(0xF5141820))
                : Colors.white.withValues(alpha: 0.97)))
        : (effectiveSolidColor ??
                (!isDark && isDockStyle
                    ? Colors.white
                    : scheme.surfaceContainerHigh))
            .withValues(alpha: 1.0);
    final rawContent = Material(
      type: MaterialType.transparency,
      child: child,
    );
    final contentChild = contentOpacityAnimation != null
        ? FadeTransition(
            opacity: contentOpacityAnimation!,
            child: rawContent,
          )
        : rawContent;

    if (!liquidGlassEnabled || (highContrastExpanded && !isDockStyle)) {
      final resolvedBorder = border ??
          Border.all(
            color: (skin.enabled && skin.borderColor != null)
                ? skin.borderColor!
                : (liquidGlassEnabled
                    ? Colors.white.withValues(alpha: isDark ? 0.14 : 0.24)
                    : scheme.outlineVariant),
            width: effectiveBorderWidth,
          );
      final solidBox = Container(
        padding: padding,
        decoration: BoxDecoration(
          color: resolvedSolidColor,
          borderRadius: effectiveRadius,
          border: resolvedBorder,
          boxShadow: boxShadow,
        ),
        child: rawContent,
      );
      return RepaintBoundary(
        child: contentOpacityAnimation != null
            ? FadeTransition(
                opacity: contentOpacityAnimation!,
                child: solidBox,
              )
            : solidBox,
      );
    }

    final maxSigma = resolveSoftBlurBackdropSigma(effectivePrefs);

    late final Color topTint;
    late final Color bottomTint;
    if (glassTintColor != null) {
      topTint = glassTintColor!;
      bottomTint = glassTintColor!.withValues(
        alpha: (glassTintColor!.a * 0.55).clamp(0.0, 1.0),
      );
    } else if (skin.enabled && skin.surface != null) {
      final op = skin.cardOpacity ?? 0.85;
      topTint = skin.surface!.withValues(alpha: (0.45 * op).clamp(0.05, 0.9));
      bottomTint = skin.surface!.withValues(alpha: (0.28 * op).clamp(0.03, 0.85));
    } else if (isDark) {
      // Crystal-clear optical glass on dark: near-zero dark tint so the
      // wallpaper or underlying UI shines cleanly through the blur.
      topTint = Colors.black.withValues(alpha: 0.06);
      bottomTint = Colors.transparent;
    } else {
      topTint = Colors.white.withValues(alpha: isDockStyle ? 0.88 : 0.84);
      bottomTint =
          const Color(0xFFF8FAFC).withValues(alpha: isDockStyle ? 0.80 : 0.78);
    }

    final specularBorder = border ??
        Border.all(
          color: (skin.enabled && skin.borderColor != null)
              ? skin.borderColor!
              : (isDark
                  ? Colors.white.withValues(alpha: 0.14)
                  : Colors.black.withValues(alpha: 0.07)),
          width: effectiveBorderWidth,
        );

    final baseOuterShadows = (boxShadow == null || boxShadow!.isEmpty)
        ? null
        : boxShadow!
            .map(
              (s) => BoxShadow(
                color: s.color,
                offset: s.offset,
                blurRadius: s.blurRadius,
                spreadRadius: s.spreadRadius,
                blurStyle: BlurStyle.outer,
              ),
            )
            .toList(growable: false);

    Widget buildFrostedSurface(double factor, Widget innerChild) {
      final t = factor.clamp(0.0, 1.0);
      final animatedSigma = maxSigma * t;
      final animTopTint = t >= 0.999
          ? topTint
          : topTint.withValues(alpha: topTint.a * t);
      final animBottomTint = t >= 0.999
          ? bottomTint
          : bottomTint.withValues(alpha: bottomTint.a * t);
      final animBorder = t >= 0.999
          ? specularBorder
          : _scaleBoxBorderAlpha(specularBorder, t);

      final Widget glassContent;
      final useNativeIos = NativeIosLiquidGlassSurface.shouldUseNativeView;
      final useRealShaderSurface =
          isDockStyle && TintaLiquidGlassManager.isRealGlassActive(effectivePrefs);
      if (isIOSPlatform) {
        final accentTint = glassTintColor ?? scheme.primary;
        if (useNativeIos) {
          glassContent = Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(
                child: IgnorePointer(
                  child: NativeIosLiquidGlassSurface(
                    borderRadius: effectiveRadius,
                    tintColor: accentTint,
                    tintOpacity: isDockStyle ? 0.14 : 0.18,
                    isInteractive: isDockStyle,
                    isCapsule: effectiveRadius.topLeft.x >= 900,
                    isDark: isDark,
                    isOled: isOled,
                  ),
                ),
              ),
              Padding(
                padding: padding,
                child: innerChild,
              ),
            ],
          );
        } else {
          glassContent = DecoratedBox(
            decoration: BoxDecoration(
              color: isDark
                  ? (isOled
                      ? const Color(0xE60A0C0B)
                      : Colors.white.withValues(alpha: 0.08))
                  : Colors.white.withValues(alpha: 0.72),
              borderRadius: effectiveRadius,
              border: Border.all(
                color: (isDark ? Colors.white : Colors.black)
                    .withValues(alpha: isDark ? (isOled ? 0.12 : 0.16) : 0.10),
              ),
            ),
            child: Padding(
              padding: padding,
              child: innerChild,
            ),
          );
        }
      } else if (useNativeIos) {
        final accentTint = glassTintColor ?? scheme.primary;
        glassContent = Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(
              child: ClipRRect(
                borderRadius: effectiveRadius,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    NativeIosLiquidGlassSurface(
                      borderRadius: effectiveRadius,
                      tintColor: accentTint,
                      tintOpacity: isDockStyle ? 0.14 : 0.18,
                      isInteractive: isDockStyle,
                      isCapsule: effectiveRadius.topLeft.x >= 900,
                      isDark: isDark,
                      isOled: isOled,
                    ),
                    OpticalGlassSpecularRim(
                      borderRadius: effectiveRadius,
                      isDark: isDark,
                      intensity: t * (isDockStyle ? 0.85 : 0.72),
                      accentTint: accentTint,
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: padding,
              child: innerChild,
            ),
          ],
        );
      } else if (useRealShaderSurface) {
        glassContent = Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(
              child: IgnorePointer(
                child: TintaLiquidGlassBox(
                  borderRadius: effectiveRadius,
                  refractionHeight: isDockStyle ? 18.0 : 16.0,
                  blurSigma: 6.0,
                  tintColor: glassTintColor ??
                      (isDark
                          ? const Color(0xFF121620).withValues(alpha: 0.16)
                          : Colors.white.withValues(alpha: 0.28)),
                  child: const SizedBox.expand(),
                ),
              ),
            ),
            Padding(
              padding: padding,
              child: innerChild,
            ),
          ],
        );
      } else if (isDockStyle) {
        // Only top-level floating bottom navigation chrome uses live BackdropFilter
        // blur on Android/non-iOS, locked with a stable RepaintBoundary so tab
        // switches never flicker or drop the nav bar blur.
        glassContent = Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(
              child: IgnorePointer(
                child: ClipRRect(
                  borderRadius: effectiveRadius,
                  child: OpticalBackdropGlass(
                    blurSigma: animatedSigma,
                    zoomFactor: 1.028,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [animTopTint, animBottomTint],
                        ),
                        borderRadius: effectiveRadius,
                        border: animBorder,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: padding,
              child: innerChild,
            ),
          ],
        );
      } else {
        // Non-dock surfaces avoid secondary BackdropFilter / saveLayer passes
        // to keep scrolling, modals, and app-exit transitions locked at 120fps.
        final nonDockFill = glassTintColor ??
            (isDark
                ? OledTheme.surfaceDark.withValues(alpha: 0.94)
                : Colors.white.withValues(alpha: 0.96));
        glassContent = Container(
          padding: padding,
          decoration: BoxDecoration(
            color: t >= 0.999
                ? nonDockFill
                : nonDockFill.withValues(alpha: nonDockFill.a * t),
            borderRadius: effectiveRadius,
            border: animBorder,
          ),
          child: innerChild,
        );
      }

      if (baseOuterShadows == null) {
        return glassContent;
      }

      // Keep drop shadows strictly outside the translucent clip so they never
      // darken the glass interior beneath the blurred surface.
      final outerShadows = t >= 0.999
          ? baseOuterShadows
          : baseOuterShadows
              .map(
                (s) => BoxShadow(
                  color: s.color.withValues(alpha: s.color.a * t),
                  offset: s.offset,
                  blurRadius: s.blurRadius,
                  spreadRadius: s.spreadRadius,
                  blurStyle: BlurStyle.outer,
                ),
              )
              .toList(growable: false);

      return Container(
        decoration: BoxDecoration(
          borderRadius: effectiveRadius,
          boxShadow: outerShadows,
        ),
        child: glassContent,
      );
    }

    if (contentOpacityAnimation == null) {
      return RepaintBoundary(child: buildFrostedSurface(1.0, rawContent));
    }

    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: contentOpacityAnimation!,
        child: contentChild,
        builder: (context, animatedChild) {
          return buildFrostedSurface(
            contentOpacityAnimation!.value,
            animatedChild!,
          );
        },
      ),
    );
  }

  static BoxBorder _scaleBoxBorderAlpha(BoxBorder boxBorder, double factor) {
    if (boxBorder is Border) {
      BorderSide scaleSide(BorderSide side) {
        if (side == BorderSide.none) return BorderSide.none;
        return side.copyWith(
          color: side.color.withValues(alpha: side.color.a * factor),
        );
      }

      return Border(
        top: scaleSide(boxBorder.top),
        right: scaleSide(boxBorder.right),
        bottom: scaleSide(boxBorder.bottom),
        left: scaleSide(boxBorder.left),
      );
    }
    return boxBorder;
  }
}

class _SoftBlurDialogRoute<T> extends RawDialogRoute<T> {
  final Duration _reverseTransitionDuration;

  _SoftBlurDialogRoute({
    required super.pageBuilder,
    super.barrierDismissible = true,
    super.barrierColor,
    super.barrierLabel,
    super.transitionDuration = const Duration(milliseconds: 250),
    Duration reverseTransitionDuration = const Duration(milliseconds: 230),
    super.transitionBuilder,
  }) : _reverseTransitionDuration = reverseTransitionDuration;

  @override
  Duration get reverseTransitionDuration => _reverseTransitionDuration;
}

/// Dialog wrapper styled identically to [LiquidGlassSurface] when Settings Soft
/// Blur is active, or solid elevated surface when OFF.
Future<T?> showSoftBlurDialog<T>({
  required BuildContext context,
  UserProfilePrefs? prefs,
  bool barrierDismissible = true,
  Color? barrierColor,
  double maxWidth = 420,
  BorderRadius borderRadius = const BorderRadius.all(Radius.circular(28)),
  EdgeInsetsGeometry contentPadding = const EdgeInsets.fromLTRB(24, 22, 24, 20),
  bool useRootNavigator = true,
  required Widget Function(BuildContext dialogContext) builder,
}) {
  TintaLiquidGlassManager.pushModalOverlay();
  return Navigator.of(context, rootNavigator: useRootNavigator)
      .push<T>(
    _SoftBlurDialogRoute<T>(
      barrierDismissible: barrierDismissible,
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      barrierColor: barrierColor ?? Colors.black54,
      transitionDuration: const Duration(milliseconds: 260),
      reverseTransitionDuration: const Duration(milliseconds: 260),
      transitionBuilder: (dialogContext, animation, secondaryAnimation, child) =>
          child,
      pageBuilder: (dialogContext, animation, secondaryAnimation) {
        final fadeCurved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        );
        final scaleCurved = CurvedAnimation(
          parent: animation,
          curve: isIOSPlatform ? const Cubic(0.22, 1.05, 0.36, 1.0) : Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        );
        final bottomInset = MediaQuery.viewInsetsOf(dialogContext).bottom;
        final safeTop = MediaQuery.paddingOf(dialogContext).top;
        final availableMaxHeight = (MediaQuery.sizeOf(dialogContext).height -
                bottomInset -
                safeTop -
                24.0)
            .clamp(180.0, double.infinity);
        return AnimatedPadding(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          padding: EdgeInsets.only(bottom: bottomInset),
          child: ScaleTransition(
            scale: Tween<double>(
              begin: isIOSPlatform ? 0.90 : 0.94,
              end: 1.0,
            ).animate(scaleCurved),
            child: SlideTransition(
              position: Tween<Offset>(
                begin: Offset(0, isIOSPlatform ? 0.08 : 0.03),
                end: Offset.zero,
              ).animate(fadeCurved),
              child: Dialog(
                backgroundColor: Colors.transparent,
                elevation: 0,
                insetPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 20,
                ),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: maxWidth,
                    maxHeight: availableMaxHeight,
                  ),
                  child: LiquidGlassSurface(
                    prefs: prefs,
                    borderRadius: borderRadius,
                    padding: contentPadding,
                    highContrastExpanded: isIOSPlatform,
                    solidColor: isIOSPlatform
                        ? (Theme.of(dialogContext).brightness == Brightness.dark
                            ? const Color(0xF5141816)
                            : const Color(0xFAFFFFFF))
                        : null,
                    contentOpacityAnimation: fadeCurved,
                    child: builder(dialogContext),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    ),
  ).whenComplete(TintaLiquidGlassManager.popModalOverlay);
}

/// High-performance GPU-friendly Liquid Glass card surface using a multi-stop
/// translucent gradient, subtle top specular highlight, and [RepaintBoundary]
/// isolation (avoiding expensive per-item `BackdropFilter` offscreen `saveLayer`
/// passes inside scrollable lists for steady 120Hz scrolling).
class SoftGlassCard extends StatelessWidget {
  final UserProfilePrefs prefs;
  final Widget child;
  final EdgeInsetsGeometry padding;
  final BorderRadius borderRadius;
  final Color? color;
  final BoxBorder? border;
  final Color? borderColor;
  final bool isExpanded;
  final bool enableSnowCap;

  /// When `true` (Home day cards), snow gradually accumulates along the top edge
  /// and can be brushed off with a horizontal drag — but only while Christmas
  /// mode AND the "Reaktív hóesés a kártyákon" setting are both enabled.
  final bool reactiveSnow;

  const SoftGlassCard({
    super.key,
    required this.prefs,
    required this.child,
    this.padding = EdgeInsets.zero,
    this.borderRadius = const BorderRadius.all(Radius.circular(18)),
    this.color,
    this.border,
    this.borderColor,
    this.isExpanded = false,
    this.enableSnowCap = true,
    this.reactiveSnow = false,
  });

  @override
  Widget build(BuildContext context) {
    final card = _buildCard(context);
    if (!reactiveSnow) return card;
    final activePrefs =
        AppProvidersScope.maybeOf(context)?.settings.prefs ?? prefs;
    if (!activePrefs.christmasModeEnabled ||
        !activePrefs.christmasReactiveCardSnowEnabled) {
      return card;
    }
    return SnowAccumulatingCard(
      enabled: true,
      borderRadius: borderRadius,
      child: card,
    );
  }

  Widget _buildCard(BuildContext context) {
    final activePrefs =
        AppProvidersScope.maybeOf(context)?.settings.prefs ?? prefs;
    final skin = activePrefs.customSkinConfig;
    final BorderRadius effectiveRadius;
    if (skin.enabled &&
        skin.cardRadius != null &&
        borderRadius.topLeft.x >= 16.0) {
      effectiveRadius = BorderRadius.circular(skin.cardRadius!);
    } else {
      effectiveRadius = borderRadius;
    }
    final effectiveBorderWidth = skin.enabled ? (skin.borderWidth ?? 1.0) : 1.0;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final activePreset = BackgroundPresetInfo.resolve(activePrefs);
    final hasStudioOrCustomBackdrop = activePrefs.hasAnimatedBackdrop ||
        activePrefs.hasCustomBackdrop ||
        activePreset.id != 'pure_oled';
    final contrast = AdaptiveContrastTokens.resolve(activePrefs);
    final resolvedBorderColor = borderColor ??
        (skin.enabled && skin.borderColor != null
            ? skin.borderColor!
            : (hasStudioOrCustomBackdrop
                ? contrast.cardBorder
                : scheme.outlineVariant));
    final Widget themedChild = hasStudioOrCustomBackdrop
        ? DefaultTextStyle.merge(
            style: TextStyle(color: contrast.primaryText),
            child: IconTheme.merge(
              data: IconThemeData(color: contrast.iconColor),
              child: child,
            ),
          )
        : child;
    final contentChild = Material(
      type: MaterialType.transparency,
      child: themedChild,
    );

    final isChristmasDark =
        activePrefs.christmasModeEnabled &&
        isDark &&
        !activePrefs.uwuModeEnabled &&
        !skin.enabled;
    final christmasFrostBorder =
        isChristmasDark ? OledTheme.christmasFrostHairlineDark : null;

    if (!resolveLiquidGlassEnabled(activePrefs)) {
      final baseSolid = (skin.enabled && skin.surface != null)
          ? (color ?? skin.surface!).withValues(alpha: skin.cardOpacity ?? 1.0)
          : (hasStudioOrCustomBackdrop
              ? (color ?? contrast.cardFill.withValues(alpha: 0.94))
              : (color ?? scheme.surfaceContainer).withValues(alpha: 1.0));
      final effectiveFlatBorder = border ??
          Border.all(
            color: borderColor ??
                (skin.enabled && skin.borderColor != null
                    ? skin.borderColor!
                    : (christmasFrostBorder ?? resolvedBorderColor)),
            width: effectiveBorderWidth,
          );
      return RepaintBoundary(
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            color: baseSolid,
            borderRadius: effectiveRadius,
            border: effectiveFlatBorder,
          ),
          child: contentChild,
        ),
      );
    }

    final glassBorder = border ??
        Border.all(
          color: borderColor ??
              (skin.enabled && skin.borderColor != null
                  ? skin.borderColor!
                  : (hasStudioOrCustomBackdrop
                      ? contrast.cardBorder
                      : (christmasFrostBorder ??
                          (isDark
                              ? OledTheme.borderSubtle
                              : Colors.black.withValues(alpha: 0.07))))),
          width: effectiveBorderWidth,
        );

    if (isExpanded) {
      final expandedFill = (skin.enabled && skin.surface != null)
          ? (color ?? skin.surface!).withValues(alpha: skin.cardOpacity ?? 0.95)
          : (hasStudioOrCustomBackdrop
              ? (color ?? contrast.cardFill.withValues(alpha: 0.95))
              : (color ?? scheme.surfaceContainerHigh).withValues(alpha: 0.96));
      return RepaintBoundary(
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            color: expandedFill,
            borderRadius: effectiveRadius,
            border: glassBorder,
          ),
          child: contentChild,
        ),
      );
    }

    final opacityScale = (skin.enabled && skin.cardOpacity != null)
        ? skin.cardOpacity!.clamp(0.0, 1.0)
        : activePrefs.cardOpacity.clamp(0.0, 1.0);
    final surfaceBase = color ??
        (skin.enabled && skin.surface != null
            ? skin.surface!
            : (isDark ? OledTheme.surfaceDark : Colors.white));
    final subtleTintAlpha = isDark
        ? (0.14 + opacityScale * 0.70).clamp(0.14, 0.86)
        : (0.18 + opacityScale * 0.72).clamp(0.18, 0.92);

    final Widget readabilityProtectedContent = opacityScale < 0.35
        ? DefaultTextStyle.merge(
            style: TextStyle(
              shadows: [
                Shadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.48 : 0.14),
                  blurRadius: 4,
                  offset: const Offset(0, 1),
                ),
              ],
            ),
            child: contentChild,
          )
        : contentChild;

    // When Developer Options' "Real Liquid Glass" is enabled, render dense
    // scrolling cards with a lightweight translucent surface and subtle 1px
    // border (zero per-card shaders, BackdropFilter, or BoxShadow passes).
    if (!isExpanded && TintaLiquidGlassManager.isRealGlassActive(activePrefs)) {
      final baseTranslucent = isDark
          ? Colors.white.withValues(alpha: 0.065)
          : Colors.white.withValues(alpha: 0.78);
      final translucentFill = color != null
          ? Color.alphaBlend(
              color!.withValues(
                alpha: (color!.a * (isDark ? 0.16 : 0.22)).clamp(0.05, 0.20),
              ),
              baseTranslucent,
            )
          : baseTranslucent;
      final translucentBorder = border ??
          Border.all(
            color: borderColor ??
                (christmasFrostBorder ??
                    (isDark
                        ? Colors.white.withValues(alpha: 0.12)
                        : Colors.black.withValues(alpha: 0.08))),
            width: 1.0,
          );
      final translucentCard = Container(
        key: const ValueKey<String>('real-glass-translucent-card'),
        padding: padding,
        decoration: BoxDecoration(
          color: translucentFill,
          borderRadius: effectiveRadius,
          border: translucentBorder,
        ),
        child: readabilityProtectedContent,
      );
      return RepaintBoundary(child: translucentCard);
    }

    final Color resolvedCardFill;
    if (color != null) {
      resolvedCardFill = color!.withValues(
        alpha: (color!.a * subtleTintAlpha).clamp(0.16, 0.92),
      );
    } else if (hasStudioOrCustomBackdrop) {
      resolvedCardFill = contrast.isLightBackdrop
          ? Colors.white.withValues(
              alpha: (0.76 + 0.16 * opacityScale).clamp(0.76, 0.92),
            )
          : OledTheme.surfaceDark.withValues(
              alpha: (0.68 + 0.24 * opacityScale).clamp(0.68, 0.92),
            );
    } else if (isDark) {
      resolvedCardFill = surfaceBase.withValues(
        alpha: (0.76 + opacityScale * 0.22).clamp(0.76, 0.98),
      );
    } else {
      resolvedCardFill = Colors.white.withValues(
        alpha: (0.86 + 0.12 * opacityScale).clamp(0.86, 0.98),
      );
    }

    return RepaintBoundary(
      child: Container(
        padding: padding,
        decoration: BoxDecoration(
          color: resolvedCardFill,
          borderRadius: effectiveRadius,
          border: glassBorder,
        ),
        child: readabilityProtectedContent,
      ),
    );
  }
}

/// Subtle highlighted edge indicator rendered on newly arrived ("first-seen")
/// grade cards and subject tiles before auto-dismissing once inspected.
/// Returns [child] directly with zero overlay/layer cost when idle or paused.
class GradeFirstSeenGlow extends StatefulWidget {
  final bool isGlowing;
  final Color accentColor;
  final BorderRadius borderRadius;
  final Widget child;

  const GradeFirstSeenGlow({
    super.key,
    required this.isGlowing,
    required this.accentColor,
    required this.borderRadius,
    required this.child,
  });

  @override
  State<GradeFirstSeenGlow> createState() => _GradeFirstSeenGlowState();
}

class _GradeFirstSeenGlowState extends State<GradeFirstSeenGlow>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    final active =
        widget.isGlowing && TintaLiquidGlassManager.isAppForeground;
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 500),
      value: active ? 1.0 : 0.0,
    );
    TintaLiquidGlassManager.appForeground.addListener(_syncForegroundState);
  }

  void _syncForegroundState() {
    if (!mounted) return;
    if (!TintaLiquidGlassManager.isAppForeground) {
      _controller.stop();
      setState(() {});
      return;
    }
    if (widget.isGlowing) {
      _controller.forward();
    } else {
      _controller.reverse();
    }
    setState(() {});
  }

  @override
  void didUpdateWidget(covariant GradeFirstSeenGlow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isGlowing != widget.isGlowing) {
      if (!TintaLiquidGlassManager.isAppForeground) {
        _controller.value = 0.0;
      } else if (widget.isGlowing) {
        _controller.forward();
      } else {
        _controller.reverse();
      }
    }
  }

  @override
  void dispose() {
    TintaLiquidGlassManager.appForeground.removeListener(_syncForegroundState);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!TintaLiquidGlassManager.isAppForeground ||
        (!widget.isGlowing &&
            !_controller.isAnimating &&
            _controller.value <= 0.001)) {
      return widget.child;
    }
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return AnimatedBuilder(
      animation: _controller,
      child: widget.child,
      builder: (context, innerChild) {
        final t = Curves.easeOutCubic.transform(_controller.value);
        if (t <= 0.001) {
          return innerChild!;
        }
        return Stack(
          clipBehavior: Clip.none,
          fit: StackFit.passthrough,
          children: [
            Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: widget.borderRadius,
                    boxShadow: [
                      BoxShadow(
                        color: widget.accentColor.withValues(
                          alpha: (isDark ? 0.34 : 0.24) * t,
                        ),
                        blurRadius: 14,
                        spreadRadius: 0.5,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            innerChild!,
            Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: widget.borderRadius,
                    border: Border.all(
                      color: widget.accentColor.withValues(
                        alpha: (isDark ? 0.72 : 0.62) * t,
                      ),
                      width: 1.5,
                    ),
                    gradient: LinearGradient(
                      begin: Alignment.centerLeft,
                      end: Alignment.centerRight,
                      colors: [
                        widget.accentColor.withValues(
                          alpha: (isDark ? 0.14 : 0.09) * t,
                        ),
                        widget.accentColor.withValues(
                          alpha: (isDark ? 0.04 : 0.02) * t,
                        ),
                        Colors.transparent,
                      ],
                      stops: const [0.0, 0.45, 1.0],
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Unified leading icon tile for all Settings rows and toggles:
/// `36x36dp`, `BorderRadius.circular(10)`, tinted surface + subtle `1px` border.
class SettingsSquircleIcon extends StatelessWidget {
  final IconData icon;
  final Color? accentColor;
  final double size;
  final double iconSize;

  const SettingsSquircleIcon({
    super.key,
    required this.icon,
    this.accentColor,
    this.size = 36,
    this.iconSize = 18,
  });

  @override
  Widget build(BuildContext context) {
    final color = accentColor ?? Theme.of(context).colorScheme.primary;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: color.withValues(alpha: 0.24),
          width: 1.0,
        ),
      ),
      child: Icon(icon, size: iconSize, color: color),
    );
  }
}
