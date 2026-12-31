import 'dart:io';
import 'dart:math';
import 'dart:ui' show ImageFilter;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../services/token_storage_service.dart';
import '../theme/oled_theme.dart';
import '../utils/platform_support.dart';
import 'animated_backdrops.dart';
import 'christmas_snow_overlay.dart';
import 'new_year_fireworks_overlay.dart';
import 'tinta_liquid_glass.dart';

export '../theme/oled_theme.dart' show BackgroundPresetInfo, AdaptiveContrastTokens;
export 'animated_backdrops.dart'
    show
        TopographicContourPainter,
        AnimatedBackdropLayer,
        BackdropMotionCoordinator;
export 'christmas_snow_overlay.dart'
    show
        ChristmasSnowOverlay,
        SnowAccumulatingCard,
        SnowAccumulationController,
        SnowTargetSurface;
export 'new_year_fireworks_overlay.dart' show NewYearFireworksOverlay;

/// Visual App Icon theme presets selectable in Personalization.
class AppIconPresetInfo {
  static const String defaultIconAsset = 'assets/images/tinta_icon.png';
  static const String classicIconAsset = 'assets/images/tinta_icon_classic.png';
  static const String christmasCookiesOledIconAsset =
      'assets/icons/xmas_oled.png';
  static const String christmasCookiesRedIconAsset =
      'assets/icons/xmas_red.png';
  static const String fitymaIconAsset = 'assets/images/fityma-icon.png';

  static const AppIconPresetInfo fitymaPreset = AppIconPresetInfo(
    id: 'icon_fityma',
    label: 'Fityma Napló',
    subtitle: 'Titkos kiadás',
    assetPath: fitymaIconAsset,
    activityAlias: '.MainActivityFityma',
    icon: Icons.auto_awesome_rounded,
    primaryColor: Color(0xFFFFB74D),
    backgroundColor: Color(0xFF14101C),
  );

  final String id;
  final String label;
  final String subtitle;
  final String assetPath;
  final String activityAlias;
  final IconData icon;
  final Color primaryColor;
  final Color backgroundColor;

  const AppIconPresetInfo({
    required this.id,
    required this.label,
    required this.subtitle,
    required this.assetPath,
    required this.activityAlias,
    required this.icon,
    required this.primaryColor,
    required this.backgroundColor,
  });

  static const List<AppIconPresetInfo> presets = [
    AppIconPresetInfo(
      id: 'icon_normal',
      label: 'Alapértelmezett',
      subtitle: 'Új Tinta ikon',
      assetPath: defaultIconAsset,
      activityAlias: '.MainActivityNormal',
      icon: Icons.school_rounded,
      primaryColor: Colors.white,
      backgroundColor: Colors.black,
    ),
    AppIconPresetInfo(
      id: 'classic',
      label: 'Klasszikus',
      subtitle: 'Korábbi ikon',
      assetPath: classicIconAsset,
      activityAlias: '.MainActivityClassic',
      icon: Icons.history_edu_rounded,
      primaryColor: Colors.white,
      backgroundColor: Colors.black,
    ),
    AppIconPresetInfo(
      id: 'icon_oled',
      label: 'OLED Fekete',
      subtitle: 'Sötét OLED',
      assetPath: defaultIconAsset,
      activityAlias: '.MainActivityOled',
      icon: Icons.dark_mode_rounded,
      primaryColor: Colors.white,
      backgroundColor: Color(0xFF050505),
    ),
    AppIconPresetInfo(
      id: 'icon_christmas_cookies_oled',
      label: 'Karácsonyi Süti (OLED)',
      subtitle: 'Tejes toll & süti, OLED',
      assetPath: christmasCookiesOledIconAsset,
      activityAlias: '.MainActivityIconChristmasCookiesOled',
      icon: Icons.cookie_rounded,
      primaryColor: Color(0xFFFFD180),
      backgroundColor: Color(0xFF000000),
    ),
    AppIconPresetInfo(
      id: 'icon_christmas_cookies_red',
      label: 'Karácsonyi Süti (Piros)',
      subtitle: 'Tejes toll & süti, bíbor',
      assetPath: christmasCookiesRedIconAsset,
      activityAlias: '.MainActivityIconChristmasCookiesRed',
      icon: Icons.cookie_rounded,
      primaryColor: Color(0xFFFFCDD2),
      backgroundColor: Color(0xFF901D0A),
    ),
  ];

  static AppIconPresetInfo fromId(String rawId) {
    switch (rawId) {
      case 'icon_fityma':
      case 'fityma':
      case '.MainActivityFityma':
      case 'MainActivityFityma':
        return fitymaPreset;
      case 'classic':
      case 'icon_classic':
      case '.MainActivityClassic':
      case 'MainActivityClassic':
        return presets[1];
      case 'icon_oled':
      case 'oled':
      case 'minimal_oled':
      case '.MainActivityOled':
      case 'MainActivityOled':
        return presets[2];
      case 'icon_christmas_cookies_oled':
      case 'christmas_cookies_oled':
      case '.MainActivityIconChristmasCookiesOled':
      case 'MainActivityIconChristmasCookiesOled':
      case 'icon_christmas_oled':
      case 'christmas_oled':
      case '.MainActivityIconChristmasOled':
      case 'MainActivityIconChristmasOled':
      case '.MainActivityChristmasOled':
      case 'MainActivityChristmasOled':
        return presets[3];
      case 'icon_christmas_cookies_red':
      case 'christmas_cookies_red':
      case '.MainActivityIconChristmasCookiesRed':
      case 'MainActivityIconChristmasCookiesRed':
      case 'icon_christmas':
      case 'christmas':
      case '.MainActivityIconChristmas':
      case 'MainActivityIconChristmas':
      case '.MainActivityChristmas':
      case 'MainActivityChristmas':
        return presets[4];
      case 'icon_normal':
      case 'normal':
      case 'default':
      case '.MainActivityNormal':
      case 'MainActivityNormal':
      default:
        return presets[0];
    }
  }

  /// Resolves the active icon variant based on [prefs].
  /// - When an explicit icon preset has been selected, it is respected.
  /// - When `appIconPreset` is `'default'`, Christmas Mode automatically selects
  ///   `icon_christmas_cookies_oled` (on pure OLED) or `icon_christmas_cookies_red`.
  static AppIconPresetInfo resolve(UserProfilePrefs prefs) {
    if (prefs.fitymaModeEnabled) {
      return fitymaPreset;
    }
    final raw = prefs.appIconPreset;
    if (raw == 'classic' ||
        raw == 'icon_classic' ||
        raw == '.MainActivityClassic') {
      return fromId('classic');
    }
    if (raw == 'icon_normal' ||
        raw == 'icon_oled' ||
        raw == 'icon_christmas_cookies_oled' ||
        raw == 'icon_christmas_cookies_red' ||
        raw == 'icon_christmas_oled' ||
        raw == 'icon_christmas') {
      return fromId(raw);
    }
    if (prefs.christmasModeEnabled) {
      return fromId(
        prefs.themeStyle == AppThemeStyle.oledPureBlack
            ? 'icon_christmas_cookies_oled'
            : 'icon_christmas_cookies_red',
      );
    }
    return fromId(raw);
  }
}

/// Playful cartoon mascot vector badge rendered when "Fityma Napló mód" is active.
class FitymaBrandIcon extends StatelessWidget {
  final double size;

  const FitymaBrandIcon({
    super.key,
    this.size = 76,
  });

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(size * 0.24),
      child: Image.asset(
        AppIconPresetInfo.fitymaIconAsset,
        width: size,
        height: size,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => CustomPaint(
          size: Size.square(size),
          painter: _FitymaCartoonPainter(),
        ),
      ),
    );
  }
}

class _FitymaCartoonPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final bgPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF1F1630), Color(0xFF0D0F18)],
      ).createShader(Rect.fromLTWH(0, 0, w, h));
    canvas.drawRect(Rect.fromLTWH(0, 0, w, h), bgPaint);

    // Lighthearted rounded hooded mascot silhouette
    final bodyRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(w * 0.25, h * 0.28, w * 0.50, h * 0.56),
      Radius.circular(w * 0.25),
    );
    final bodyPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xFFFFD180), Color(0xFFFFAB40)],
      ).createShader(bodyRect.outerRect);
    canvas.drawRRect(bodyRect, bodyPaint);

    // Cheeky hood / collar fold
    final collarPath = Path()
      ..moveTo(w * 0.24, h * 0.52)
      ..quadraticBezierTo(w * 0.50, h * 0.42, w * 0.76, h * 0.52)
      ..quadraticBezierTo(w * 0.50, h * 0.62, w * 0.24, h * 0.52)
      ..close();
    canvas.drawPath(
      collarPath,
      Paint()..color = const Color(0xFFFFE0B2).withValues(alpha: 0.72),
    );

    // Googly eyes
    final eyeWhite = Paint()..color = Colors.white;
    final pupilPaint = Paint()..color = const Color(0xFF18181B);
    canvas.drawCircle(Offset(w * 0.41, h * 0.44), w * 0.085, eyeWhite);
    canvas.drawCircle(Offset(w * 0.60, h * 0.43), w * 0.095, eyeWhite);
    canvas.drawCircle(Offset(w * 0.425, h * 0.445), w * 0.042, pupilPaint);
    canvas.drawCircle(Offset(w * 0.59, h * 0.435), w * 0.048, pupilPaint);

    // Wink / grin arc
    final smilePaint = Paint()
      ..color = const Color(0xFF27272A)
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = (w * 0.042).clamp(1.6, 5.0);
    canvas.drawArc(
      Rect.fromCenter(
        center: Offset(w * 0.50, h * 0.55),
        width: w * 0.24,
        height: h * 0.14,
      ),
      0.15,
      pi - 0.3,
      false,
      smilePaint,
    );

    // Playful graduation cap tilted at top
    final capPaint = Paint()..color = const Color(0xFF38BDF8);
    final capPath = Path()
      ..moveTo(w * 0.52, h * 0.12)
      ..lineTo(w * 0.78, h * 0.21)
      ..lineTo(w * 0.50, h * 0.31)
      ..lineTo(w * 0.22, h * 0.22)
      ..close();
    canvas.drawPath(capPath, capPaint);
    canvas.drawCircle(
      Offset(w * 0.76, h * 0.29),
      w * 0.036,
      Paint()..color = const Color(0xFFFFD54F),
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Renders the customized or festive Christmas App Brand Icon Badge.
class AppBrandIconBadge extends StatelessWidget {
  final UserProfilePrefs prefs;
  final double size;

  const AppBrandIconBadge({
    super.key,
    required this.prefs,
    this.size = 76,
  });

  @override
  Widget build(BuildContext context) {
    final preset = AppIconPresetInfo.resolve(prefs);
    final isChristmas = prefs.christmasModeEnabled ||
        UserProfilePrefs.isChristmasIconId(preset.id);
    final isFityma = prefs.fitymaModeEnabled;

    return Stack(
      clipBehavior: Clip.none,
      children: [
        Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: isFityma ? const Color(0xFF14101C) : preset.backgroundColor,
            borderRadius: BorderRadius.circular(size * 0.3),
            border: Border.all(
              color: isFityma
                  ? const Color(0xFFFFB74D).withValues(alpha: 0.85)
                  : preset.primaryColor.withValues(alpha: 0.75),
              width: 2,
            ),
            boxShadow: [
              BoxShadow(
                color: (isFityma
                        ? const Color(0xFFFFB74D)
                        : preset.primaryColor)
                    .withValues(alpha: 0.28),
                blurRadius: 18,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(size * 0.28),
            child: isFityma
                ? FitymaBrandIcon(size: size)
                : Image.asset(
                    preset.assetPath,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => Center(
                      child: Icon(
                        preset.icon,
                        size: size * 0.5,
                        color: preset.primaryColor,
                      ),
                    ),
                  ),
          ),
        ),
        if (isChristmas)
          Positioned(
            top: -6,
            right: -6,
            child: Container(
              padding: const EdgeInsets.all(5),
              decoration: BoxDecoration(
                color: const Color(0xFFD32F2F),
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 1.8),
              ),
              child: const Icon(
                Icons.ac_unit_rounded,
                size: 13,
                color: Colors.white,
              ),
            ),
          ),
      ],
    );
  }
}

/// Wraps a screen body with the selected background accent preset and the
/// physics-based Christmas snowfall particle overlay + soft card-edge snow drift.
class ChristmasAndBackgroundOverlay extends StatefulWidget {
  final UserProfilePrefs prefs;
  final Widget child;
  final ValueListenable<bool>? snowPausedListenable;
  final ValueListenable<int>? snowResumeEpochListenable;

  const ChristmasAndBackgroundOverlay({
    super.key,
    required this.prefs,
    required this.child,
    this.snowPausedListenable,
    this.snowResumeEpochListenable,
  });

  /// Returns true when the active theme and preferences render an ambient
  /// gradient or radial glow layer behind screen content.
  static bool hasAmbientBackdrop(
    BuildContext context,
    UserProfilePrefs prefs,
  ) {
    if (prefs.christmasModeEnabled) return true;
    if (prefs.hasAnimatedBackdrop) return true;
    if (prefs.hasCustomBackdrop) return true;
    final bgPreset = BackgroundPresetInfo.resolve(prefs);
    if (bgPreset.id != 'pure_oled') return true;
    final isLight = Theme.of(context).brightness == Brightness.light;
    return (!isLight && bgPreset.id != 'pure_oled') || prefs.liquidGlassEnabled;
  }

  @override
  State<ChristmasAndBackgroundOverlay> createState() =>
      _ChristmasAndBackgroundOverlayState();
}

class _ChristmasAndBackgroundOverlayState
    extends State<ChristmasAndBackgroundOverlay> {
  Widget _buildBackdropLayers(
    BuildContext context,
    UserProfilePrefs activePrefs,
    BackgroundPresetInfo bgPreset,
    ThemeData theme,
  ) {
    final primary = theme.colorScheme.primary;
    final secondary = theme.colorScheme.secondary;
    final baseBg = theme.scaffoldBackgroundColor;
    final isLight = theme.brightness == Brightness.light;

    if (activePrefs.hasAnimatedBackdrop) {
      return AnimatedBackdropLayer(
        preset: activePrefs.animatedBackdropPreset,
      );
    }

    if (activePrefs.hasCustomBackdrop) {
      final path = activePrefs.customBackdropPath!.trim();
      final dim = activePrefs.customBackdropDim.clamp(0.0, 0.75);
      return RepaintBoundary(
        child: Stack(
          fit: StackFit.expand,
          children: [
            Image(
              image: ResizeImage(
                FileImage(File(path)),
                width: 1440,
              ),
              fit: BoxFit.cover,
              filterQuality: FilterQuality.medium,
              errorBuilder: (_, _, _) => DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: bgPreset.gradientColors,
                  ),
                ),
                child: const SizedBox.expand(),
              ),
            ),
            if (dim > 0.001)
              ColoredBox(color: Colors.black.withValues(alpha: dim)),
          ],
        ),
      );
    }

    final hasStudioGradient = bgPreset.id != 'pure_oled';
    return RepaintBoundary(
      child: Stack(
        fit: StackFit.expand,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: bgPreset.id == 'brushed_titanium'
                    ? const Alignment(-1.0, -0.8)
                    : Alignment.topLeft,
                end: bgPreset.id == 'brushed_titanium'
                    ? const Alignment(1.0, 0.8)
                    : Alignment.bottomRight,
                colors: hasStudioGradient
                    ? bgPreset.gradientColors
                    : [
                        Color.alphaBlend(
                          primary.withValues(alpha: isLight ? 0.05 : 0.22),
                          baseBg,
                        ),
                        Color.alphaBlend(
                          primary.withValues(alpha: isLight ? 0.015 : 0.07),
                          baseBg,
                        ),
                        Color.alphaBlend(
                          secondary.withValues(alpha: isLight ? 0.04 : 0.18),
                          baseBg,
                        ),
                      ],
              ),
            ),
            child: const SizedBox.expand(),
          ),
          if (bgPreset.isVectorContour)
            Positioned.fill(
              child: RepaintBoundary(
                child: CustomPaint(
                  painter: TopographicContourPainter(
                    lineColor: Colors.white.withValues(alpha: 0.055),
                  ),
                ),
              ),
            ),
          if (bgPreset.id == 'brushed_titanium')
            Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topRight,
                      end: Alignment.bottomLeft,
                      stops: const [0.0, 0.45, 0.55, 1.0],
                      colors: [
                        Colors.white.withValues(alpha: 0.045),
                        Colors.transparent,
                        Colors.white.withValues(alpha: 0.025),
                        Colors.black.withValues(alpha: 0.16),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          if (bgPreset.id == 'monolith_mesh') ...[
            Positioned(
              top: -60,
              right: -40,
              child: IgnorePointer(
                child: Container(
                  width: 340,
                  height: 340,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      colors: [
                        const Color(0xFF3A2A22).withValues(alpha: 0.38),
                        Colors.transparent,
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              bottom: -40,
              left: -50,
              child: IgnorePointer(
                child: Container(
                  width: 340,
                  height: 340,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      colors: [
                        const Color(0xFF1B2B3A).withValues(alpha: 0.36),
                        Colors.transparent,
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ] else if (bgPreset.id == 'nordic_slate' ||
              bgPreset.id == 'warm_alabaster') ...[
            Positioned(
              top: -80,
              left: -30,
              child: IgnorePointer(
                child: Container(
                  width: 360,
                  height: 300,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      colors: [
                        (bgPreset.id == 'warm_alabaster'
                                ? Colors.white
                                : const Color(0xFF334155))
                            .withValues(
                          alpha: bgPreset.id == 'warm_alabaster' ? 0.55 : 0.22,
                        ),
                        Colors.transparent,
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ] else if (activePrefs.liquidGlassEnabled && !hasStudioGradient) ...[
            Positioned(
              top: -40,
              right: -30,
              child: IgnorePointer(
                child: Container(
                  width: 310,
                  height: 310,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      colors: [
                        primary.withValues(alpha: isLight ? 0.10 : 0.34),
                        primary.withValues(alpha: 0.0),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              top: 220,
              left: -60,
              child: IgnorePointer(
                child: Container(
                  width: 320,
                  height: 320,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      colors: [
                        secondary.withValues(alpha: isLight ? 0.08 : 0.28),
                        secondary.withValues(alpha: 0.0),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              bottom: 50,
              right: -40,
              child: IgnorePointer(
                child: Container(
                  width: 290,
                  height: 290,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      colors: [
                        primary.withValues(alpha: isLight ? 0.08 : 0.28),
                        primary.withValues(alpha: 0.0),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final activePrefs = widget.prefs;
    final bgPreset = BackgroundPresetInfo.resolve(activePrefs);
    final theme = Theme.of(context);
    final showBackdrop = ChristmasAndBackgroundOverlay.hasAmbientBackdrop(
      context,
      activePrefs,
    );
    final isGyroHorizon = activePrefs.animatedBackdropPreset ==
        AnimatedBackdropPreset.gyroLiquidHorizon;

    // Keep widget.child inside a stable Listener wrapper and pass backdrop
    // directly to ChristmasSnowOverlay so the background snow layer drifts
    // genuinely BEHIND the Scaffold & cards while the foreground snow layer
    // drifts IN FRONT of them.
    final contentChild = Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: isGyroHorizon
          ? (event) {
              final box = context.findRenderObject() as RenderBox?;
              final size = box?.size ?? MediaQuery.sizeOf(context);
              BackdropMotionCoordinator.addTouchWave(
                event.localPosition,
                size,
              );
            }
          : null,
      onPointerMove: isGyroHorizon
          ? (event) {
              final box = context.findRenderObject() as RenderBox?;
              final size = box?.size ?? MediaQuery.sizeOf(context);
              BackdropMotionCoordinator.addTouchWave(
                event.localPosition,
                size,
                isMove: true,
                strength: 0.72,
              );
            }
          : null,
      child: widget.child,
    );

    final backdropWidget = showBackdrop
        ? RepaintBoundary(
            key: const ValueKey<String>('static-backdrop-repaint-boundary'),
            child: _buildBackdropLayers(context, activePrefs, bgPreset, theme),
          )
        : null;

    final fireworksActive =
        (NewYearFireworksOverlay.autoSeasonEnabled &&
                NewYearFireworksOverlay.isFireworksSeason(DateTime.now())) ||
            activePrefs.devHomeCardPreviewMode == 'new_year';

    return NewYearFireworksOverlay(
      enabled: fireworksActive,
      pausedListenable: widget.snowPausedListenable,
      child: ChristmasSnowOverlay(
        enabled: activePrefs.christmasModeEnabled,
        backdrop: backdropWidget,
        pausedListenable: widget.snowPausedListenable,
        resumeEpochListenable: widget.snowResumeEpochListenable,
        child: contentChild,
      ),
    );
  }
}

/// Top padding for scrollable content inside an [AdaptiveBackgroundScaffold]
/// using `extendBodyBehindAppBar: true`.
double adaptiveAppBarTopPadding(BuildContext context, {double extra = 8.0}) {
  final topInset = MediaQuery.paddingOf(context).top;
  if (_AdaptiveScaffoldBodyScope.of(context)) {
    // Inside Scaffold(extendBodyBehindAppBar: true), MediaQuery.padding.top
    // already includes statusBarHeight + kToolbarHeight.
    return topInset + extra;
  }
  return topInset + kToolbarHeight + extra;
}

class _AdaptiveScaffoldBodyScope extends InheritedWidget {
  const _AdaptiveScaffoldBodyScope({required super.child});

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_AdaptiveScaffoldBodyScope>() !=
      null;

  @override
  bool updateShouldNotify(covariant _AdaptiveScaffoldBodyScope oldWidget) =>
      false;
}

/// True alpha-dissolve top scroll mask (`ShaderMask` with [BlendMode.dstIn])
/// using a vertical [LinearGradient] from `Colors.transparent` to
/// `Colors.white` (`stop: ~0.045`, ~`28dp` soft dissolve zone).
/// Bypasses compositing layer cost completely when [fadeFactor] `<= 0.001`.
class TopScrollAlphaFadeMask extends StatelessWidget {
  final Widget child;
  final double fadeFactor;
  final double dissolveHeight;
  final double solidHeight;

  const TopScrollAlphaFadeMask({
    super.key,
    required this.child,
    required this.fadeFactor,
    this.dissolveHeight = 28.0,
    this.solidHeight = 0.0,
  });

  @override
  Widget build(BuildContext context) {
    final clamped = fadeFactor.clamp(0.0, 1.0);
    return _ConditionalShaderMask(
      active: clamped > 0.001,
      blendMode: BlendMode.dstIn,
      shaderCallback: (Rect bounds) => buildTopScrollAlphaShader(
        bounds,
        fadeFactor: clamped,
        dissolveHeight: dissolveHeight,
        solidHeight: solidHeight,
      ),
      child: child,
    );
  }
}

/// Builds the vertical alpha-dissolve [Shader] for [TopScrollAlphaFadeMask] and
/// [SliverTopAlphaFade].
Shader buildTopScrollAlphaShader(
  Rect bounds, {
  required double fadeFactor,
  double dissolveHeight = 28.0,
  double solidHeight = 0.0,
}) {
  if (bounds.height <= 0.5) {
    return const LinearGradient(
      colors: <Color>[Colors.white, Colors.white],
    ).createShader(bounds);
  }
  final topTransparent = Color.lerp(
    Colors.white,
    Colors.transparent,
    fadeFactor.clamp(0.0, 1.0),
  )!;
  final double headerStop = solidHeight > 0.5
      ? (solidHeight / bounds.height).clamp(0.0, 0.25)
      : 0.0;
  final double defaultStop =
      dissolveHeight > 0.5 ? (dissolveHeight / bounds.height) : 0.045;
  final double dissolveStop = (headerStop + defaultStop).clamp(
    headerStop + 0.02,
    0.45,
  );
  final stops = headerStop > 0.001
      ? <double>[0.0, headerStop, dissolveStop, 1.0]
      : <double>[0.0, dissolveStop.clamp(0.03, 0.06), 1.0];
  final colors = headerStop > 0.001
      ? <Color>[
          topTransparent,
          topTransparent,
          Colors.white,
          Colors.white,
        ]
      : <Color>[
          topTransparent,
          Colors.white,
          Colors.white,
        ];
  return LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    stops: stops,
    colors: colors,
  ).createShader(bounds);
}

/// Sliver-level alpha-dissolve [ShaderMaskLayer] anchored to the parent
/// viewport's top `[0 .. dissolveHeight]` edge.
///
/// Using per-sliver masking lets scrollable Flutter slivers (such as the Home
/// hero card) fade smoothly into transparency without placing sibling
/// `UiKitView` platform views inside a `ShaderMaskLayer` saveLayer on iOS.
class SliverTopAlphaFade extends SingleChildRenderObjectWidget {
  final ValueListenable<double> fadeListenable;
  final double dissolveHeight;
  final bool enabled;

  const SliverTopAlphaFade({
    super.key,
    required this.fadeListenable,
    this.dissolveHeight = 28.0,
    this.enabled = true,
    required Widget sliver,
  }) : super(child: sliver);

  @override
  RenderSliverTopAlphaFade createRenderObject(BuildContext context) {
    return RenderSliverTopAlphaFade(
      fadeListenable: fadeListenable,
      dissolveHeight: dissolveHeight,
      enabled: enabled,
    );
  }

  @override
  void updateRenderObject(
    BuildContext context,
    RenderSliverTopAlphaFade renderObject,
  ) {
    renderObject
      ..fadeListenable = fadeListenable
      ..dissolveHeight = dissolveHeight
      ..enabled = enabled;
  }
}

class RenderSliverTopAlphaFade extends RenderProxySliver {
  RenderSliverTopAlphaFade({
    required ValueListenable<double> fadeListenable,
    required double dissolveHeight,
    required bool enabled,
  })  : _fadeListenable = fadeListenable,
        _dissolveHeight = dissolveHeight,
        _enabled = enabled;

  ValueListenable<double> _fadeListenable;
  set fadeListenable(ValueListenable<double> value) {
    if (_fadeListenable == value) return;
    if (attached) {
      _fadeListenable.removeListener(_onFadeChanged);
      value.addListener(_onFadeChanged);
    }
    _fadeListenable = value;
    markNeedsPaint();
  }

  double _dissolveHeight;
  set dissolveHeight(double value) {
    if (_dissolveHeight == value) return;
    _dissolveHeight = value;
    markNeedsPaint();
  }

  bool _enabled;
  set enabled(bool value) {
    if (_enabled == value) return;
    _enabled = value;
    markNeedsPaint();
  }

  @override
  ShaderMaskLayer? get layer => super.layer as ShaderMaskLayer?;

  @override
  bool get alwaysNeedsCompositing => _enabled && _fadeListenable.value > 0.001;

  void _onFadeChanged() {
    markNeedsCompositingBitsUpdate();
    markNeedsPaint();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _fadeListenable.addListener(_onFadeChanged);
  }

  @override
  void detach() {
    _fadeListenable.removeListener(_onFadeChanged);
    super.detach();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (child == null) {
      layer = null;
      return;
    }
    final paintExtent = geometry?.paintExtent ?? 0.0;
    final fadeFactor = _fadeListenable.value.clamp(0.0, 1.0);
    if (!_enabled ||
        fadeFactor <= 0.001 ||
        paintExtent <= 0.5 ||
        offset.dy >= _dissolveHeight - 0.5) {
      layer = null;
      context.paintChild(child!, offset);
      return;
    }
    final width = constraints.crossAxisExtent;
    final maskRect = offset & Size(width, paintExtent);
    // ShaderMaskLayer places shader (0,0) at maskRect.topLeft (= offset).
    // Shifting the gradient top by -offset.dy anchors the dissolve strictly
    // to viewport y = [0 .. _dissolveHeight].
    final topTransparent = Color.lerp(
      Colors.white,
      Colors.transparent,
      fadeFactor,
    )!;
    final shaderRect = Rect.fromLTWH(0.0, -offset.dy, width, _dissolveHeight);
    layer ??= ShaderMaskLayer();
    layer!
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: <Color>[topTransparent, Colors.white],
      ).createShader(shaderRect)
      ..maskRect = maskRect
      ..blendMode = BlendMode.dstIn;
    context.pushLayer(layer!, super.paint, offset);
  }
}

/// Transparent [AppBar] with contrast-safe foreground color and zero scroll
/// tinting so underlying ambient backgrounds extend seamlessly behind it.
/// On iOS, pins a frosted translucent header (`BackdropFilter` blur + smooth
/// gradient scrim) when [frostedBackdrop] is true so scrolled content fades
/// cleanly underneath the status bar and back button (`<`).
PreferredSizeWidget buildAdaptiveTransparentAppBar(
  BuildContext context, {
  required String title,
  List<Widget>? actions,
  bool frostedBackdrop = true,
}) {
  return AppBar(
    title: Text(title),
    actions: actions,
    backgroundColor: Colors.transparent,
    surfaceTintColor: Colors.transparent,
    scrolledUnderElevation: 0,
    foregroundColor: Theme.of(context).colorScheme.onSurface,
    systemOverlayStyle: OledTheme.systemOverlayStyleForBrightness(
      Theme.of(context).brightness,
    ),
    flexibleSpace: (frostedBackdrop && isIOSPlatform)
        ? ValueListenableBuilder<bool>(
            valueListenable: TintaLiquidGlassManager.modalOverlayOpen,
            builder: (context, modalOpen, _) {
              if (modalOpen) {
                return const ColoredBox(color: Colors.transparent);
              }
              return ClipRect(
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
                  child: const ColoredBox(color: Colors.transparent),
                ),
              );
            },
          )
        : null,
  );
}

/// Reusable `IgnorePointer` top & bottom scroll-edge fade overlay.
///
/// Sits above the scrollable list content and cleanly below AppBar titles /
/// floating bottom navigation bars:
/// - **Top fade:** Masks [topHeaderHeight] (e.g. status bar + transparent
///   AppBar) cleanly and feathers out over [topFeatherHeight], ramping in
///   smoothly from `0.0` once scrolled when [scrollDrivenTopFeather] is true
///   so resting cards at `scrollOffset == 0` remain crisp.
/// - **Bottom fade:** Feathers smoothly into the scaffold background over
///   [bottomFadeHeight] inside `IgnorePointer` (using `ShaderMask` `dstIn` when
///   an ambient shader/wallpaper is active so the background is never tinted).
class VerticalScrollEdgeFades extends StatefulWidget {
  final Widget child;
  final UserProfilePrefs? prefs;
  final double topHeaderHeight;
  final double topFeatherHeight;
  final double bottomFadeHeight;
  final bool scrollDrivenTopFeather;

  const VerticalScrollEdgeFades({
    super.key,
    required this.child,
    this.prefs,
    this.topHeaderHeight = 0.0,
    this.topFeatherHeight = 26.0,
    this.bottomFadeHeight = 36.0,
    this.scrollDrivenTopFeather = true,
  });

  @override
  State<VerticalScrollEdgeFades> createState() =>
      _VerticalScrollEdgeFadesState();
}

class _VerticalScrollEdgeFadesState extends State<VerticalScrollEdgeFades> {
  final ValueNotifier<double> _topFactorNotifier = ValueNotifier<double>(0.0);

  @override
  void dispose() {
    _topFactorNotifier.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final totalTopHeight = widget.topHeaderHeight + widget.topFeatherHeight;
    final hasAnyFade = totalTopHeight > 0.0 || widget.bottomFadeHeight > 0.0;
    final isolatedChild = RepaintBoundary(child: widget.child);
    if (!hasAnyFade) {
      return isolatedChild;
    }
    final hasAmbient = widget.prefs != null &&
        ChristmasAndBackgroundOverlay.hasAmbientBackdrop(
          context,
          widget.prefs!,
        );
    final fadeColor = Theme.of(context).scaffoldBackgroundColor;

    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if (widget.scrollDrivenTopFeather &&
            totalTopHeight > 0.0 &&
            notification.metrics.axis == Axis.vertical) {
          final px = notification.metrics.pixels;
          final nextFactor = px <= 0.0 ? 0.0 : (px / 28.0).clamp(0.0, 1.0);
          final prev = _topFactorNotifier.value;
          final snappedEdge =
              (nextFactor <= 0.001 && prev > 0.0) ||
              (nextFactor >= 0.999 && prev < 1.0);
          if (snappedEdge || (prev - nextFactor).abs() > 0.025) {
            _topFactorNotifier.value = nextFactor <= 0.001
                ? 0.0
                : (nextFactor >= 0.999 ? 1.0 : nextFactor);
          }
        }
        return false;
      },
      child: ValueListenableBuilder<double>(
        valueListenable: _topFactorNotifier,
        child: isolatedChild,
        builder: (context, scrolledTopFactor, child) {
          final topFactor =
              widget.scrollDrivenTopFeather ? scrolledTopFactor : 1.0;
          final bool fadeActive =
              topFactor > 0.001 || widget.bottomFadeHeight > 0.001;

          // Keep a stable widget tree structure across scroll-offset 0 so
          // reversing scroll direction never remounts the child scroll subtree,
          // while skipping ShaderMaskLayer saveLayer whenever fades are idle.
          if (hasAmbient) {
            return _ConditionalShaderMask(
              active: fadeActive,
              shaderCallback: (Rect bounds) {
                if (bounds.height <= 0) {
                  return const LinearGradient(
                    colors: [Colors.black, Colors.black],
                  ).createShader(bounds);
                }
                final headerStop = (widget.topHeaderHeight / bounds.height)
                    .clamp(0.0, 0.35);
                final topFeatherStop =
                    (totalTopHeight / bounds.height).clamp(headerStop, 0.45);
                final bottomStartStop =
                    ((bounds.height - widget.bottomFadeHeight) / bounds.height)
                        .clamp(topFeatherStop, 1.0);

                final stops = <double>[
                  0.0,
                  if (widget.topHeaderHeight > 0) headerStop,
                  topFeatherStop,
                  bottomStartStop,
                  1.0,
                ];
                final topEdgeAlpha = 1.0 - topFactor;
                final bottomEdgeColor = widget.bottomFadeHeight > 0
                    ? Colors.transparent
                    : Colors.black;
                final topColor = Color.lerp(
                  Colors.black,
                  Colors.transparent,
                  topFactor,
                )!;
                final colors = <Color>[
                  if (widget.topHeaderHeight > 0) ...[
                    topEdgeAlpha < 0.99 ? topColor : Colors.black,
                    topEdgeAlpha < 0.99 ? topColor : Colors.black,
                  ] else
                    topColor,
                  Colors.black,
                  Colors.black,
                  bottomEdgeColor,
                ];
                return LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: stops,
                  colors: colors,
                ).createShader(bounds);
              },
              blendMode: BlendMode.dstIn,
              child: child!,
            );
          }

          final maskedTopChild = (totalTopHeight > 0.5 && topFactor > 0.001)
              ? TopScrollAlphaFadeMask(
                  fadeFactor: topFactor,
                  dissolveHeight: widget.topFeatherHeight > 0.5
                      ? widget.topFeatherHeight
                      : 28.0,
                  solidHeight: widget.topHeaderHeight,
                  child: child!,
                )
              : child!;

          if (widget.bottomFadeHeight <= 0) {
            return maskedTopChild;
          }

          return Stack(
            fit: StackFit.passthrough,
            children: [
              maskedTopChild,
              Positioned(
                bottom: 0,
                left: 0,
                right: 0,
                height: widget.bottomFadeHeight,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        stops: const [0.0, 0.65, 1.0],
                        colors: [
                          fadeColor.withValues(alpha: 0.0),
                          fadeColor.withValues(alpha: 0.72),
                          fadeColor,
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _ConditionalShaderMask extends SingleChildRenderObjectWidget {
  final ShaderCallback shaderCallback;
  final BlendMode blendMode;
  final bool active;

  const _ConditionalShaderMask({
    required this.shaderCallback,
    this.blendMode = BlendMode.dstIn,
    required this.active,
    required super.child,
  });

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderConditionalShaderMask(
        shaderCallback: shaderCallback,
        blendMode: blendMode,
        active: active,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderConditionalShaderMask renderObject,
  ) {
    renderObject
      ..shaderCallback = shaderCallback
      ..blendMode = blendMode
      ..active = active;
  }
}

class _RenderConditionalShaderMask extends RenderProxyBox {
  _RenderConditionalShaderMask({
    required ShaderCallback shaderCallback,
    required BlendMode blendMode,
    required bool active,
  }) : _shaderCallback = shaderCallback,
       _blendMode = blendMode,
       _active = active;

  ShaderCallback _shaderCallback;
  set shaderCallback(ShaderCallback value) {
    if (_shaderCallback == value) return;
    _shaderCallback = value;
    if (_active) markNeedsPaint();
  }

  BlendMode _blendMode;
  set blendMode(BlendMode value) {
    if (_blendMode == value) return;
    _blendMode = value;
    if (_active) markNeedsPaint();
  }

  bool _active;
  set active(bool value) {
    if (_active == value) return;
    _active = value;
    markNeedsCompositingBitsUpdate();
    markNeedsPaint();
  }

  @override
  ShaderMaskLayer? get layer => super.layer as ShaderMaskLayer?;

  @override
  bool get alwaysNeedsCompositing => _active && child != null;

  @override
  void paint(PaintingContext context, Offset offset) {
    if (child == null) {
      layer = null;
      return;
    }
    if (!_active) {
      layer = null;
      context.paintChild(child!, offset);
      return;
    }
    final maskRect = offset & size;
    layer ??= ShaderMaskLayer();
    layer!
      ..shader = _shaderCallback(Offset.zero & size)
      ..maskRect = maskRect
      ..blendMode = _blendMode;
    context.pushLayer(layer!, super.paint, offset);
  }
}

/// Wraps a scrollable [child] in a pure alpha-dissolve [TopScrollAlphaFadeMask]
/// (`BlendMode.dstIn`) whose dissolve ramps from `0.0` at `scrollOffset <= 0.0`
/// to `1.0` over the first `28.0dp` of vertical scroll.
class ScrollReactiveTopEdgeFadeWrapper extends StatefulWidget {
  final Widget child;
  final Key? scrimKey;
  final double totalHeight;
  final double solidHeight;
  final Color? color;
  final bool hasAmbientBackdrop;
  final bool enabled;

  const ScrollReactiveTopEdgeFadeWrapper({
    super.key,
    required this.child,
    this.scrimKey,
    required this.totalHeight,
    this.solidHeight = 0.0,
    this.color,
    this.hasAmbientBackdrop = false,
    this.enabled = true,
  });

  @override
  State<ScrollReactiveTopEdgeFadeWrapper> createState() =>
      _ScrollReactiveTopEdgeFadeWrapperState();
}

class _ScrollReactiveTopEdgeFadeWrapperState
    extends State<ScrollReactiveTopEdgeFadeWrapper> {
  final ValueNotifier<double> _opacityNotifier = ValueNotifier<double>(0.0);

  @override
  void dispose() {
    _opacityNotifier.dispose();
    super.dispose();
  }

  void _updateFromPixels(double pixels) {
    final next = pixels <= 0.0 ? 0.0 : (pixels / 28.0).clamp(0.0, 1.0);
    final prev = _opacityNotifier.value;
    final snapped = (next <= 0.001 && prev > 0.0) ||
        (next >= 0.999 && prev < 1.0);
    if (snapped || (prev - next).abs() > 0.025) {
      _opacityNotifier.value =
          next <= 0.001 ? 0.0 : (next >= 0.999 ? 1.0 : next);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled || widget.totalHeight <= 0.5) {
      return widget.child;
    }
    final double dissolveHeight =
        (widget.totalHeight - widget.solidHeight).clamp(18.0, 32.0);
    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if (notification.metrics.axis == Axis.vertical &&
            notification.depth == 0) {
          _updateFromPixels(notification.metrics.pixels);
        }
        return false;
      },
      child: ValueListenableBuilder<double>(
        valueListenable: _opacityNotifier,
        child: widget.child,
        builder: (_, opacity, child) => TopScrollAlphaFadeMask(
          key: widget.scrimKey,
          fadeFactor: opacity,
          dissolveHeight: dissolveHeight,
          solidHeight: widget.solidHeight,
          child: child!,
        ),
      ),
    );
  }
}

/// [Scaffold] that extends its background and effects behind a transparent
/// [AppBar], seamlessly matching OLED pure black, Standard Dark, Light theme,
/// and active background gradients/effects.
class AdaptiveBackgroundScaffold extends StatelessWidget {
  final UserProfilePrefs? prefs;
  final PreferredSizeWidget appBar;
  final Widget body;
  final bool showTopEdgeFade;

  const AdaptiveBackgroundScaffold({
    super.key,
    required this.prefs,
    required this.appBar,
    required this.body,
    this.showTopEdgeFade = true,
  });

  @override
  Widget build(BuildContext context) {
    final effectivePrefs = prefs;
    final hasAmbient = effectivePrefs != null &&
        ChristmasAndBackgroundOverlay.hasAmbientBackdrop(
          context,
          effectivePrefs,
        );
    final topSafe = MediaQuery.paddingOf(context).top;
    final topHeaderH = topSafe + appBar.preferredSize.height;
    final scaffold = Scaffold(
      backgroundColor: hasAmbient ? Colors.transparent : null,
      extendBodyBehindAppBar: true,
      appBar: appBar,
      body: ScrollReactiveTopEdgeFadeWrapper(
        scrimKey: const ValueKey<String>('adaptive-top-edge-fade-scrim'),
        totalHeight: topHeaderH + 28.0,
        solidHeight: topHeaderH,
        hasAmbientBackdrop: hasAmbient,
        enabled: showTopEdgeFade,
        child: _AdaptiveScaffoldBodyScope(
          child: VerticalScrollEdgeFades(
            prefs: effectivePrefs,
            topHeaderHeight: 0.0,
            topFeatherHeight: 0.0,
            bottomFadeHeight: isIOSPlatform ? 0.0 : 36.0,
            scrollDrivenTopFeather: false,
            child: body,
          ),
        ),
      ),
    );
    if (effectivePrefs == null) {
      return scaffold;
    }
    return ChristmasAndBackgroundOverlay(
      prefs: effectivePrefs,
      child: scaffold,
    );
  }
}

/// Retained as a lightweight pass-through wrapper for API compatibility;
/// card snow-cap overlays are intentionally removed in Material 3 mode so
/// OLED card borders stay crisp and uncluttered.
class ChristmasSnowCap extends StatelessWidget {
  final bool enabled;
  final Widget child;
  final BorderRadius borderRadius;

  const ChristmasSnowCap({
    super.key,
    required this.enabled,
    required this.child,
    this.borderRadius = const BorderRadius.all(Radius.circular(20)),
  });

  @override
  Widget build(BuildContext context) => child;
}
