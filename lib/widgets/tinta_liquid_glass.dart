import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:liquid_glass_renderer/liquid_glass_renderer.dart';

import '../providers/app_providers.dart';
import '../services/token_storage_service.dart';
import '../utils/platform_support.dart';

export 'package:liquid_glass_renderer/liquid_glass_renderer.dart'
    show
        FakeGlass,
        LiquidGlass,
        LiquidGlassAppearance,
        LiquidGlassLayer,
        LiquidGlassSettings,
        LiquidOval,
        LiquidRoundedRectangle,
        LiquidRoundedSuperellipse,
        LiquidShape,
        LiquidStretch;

/// Safe, live-tunable optical parameters mapped directly to
/// [LiquidGlassSettings] from `liquid_glass_renderer`, configurable in
/// Developer Settings ("Fejlesztői beállítások → Kísérleti funkciók").
class LiquidGlassTuning {
  static const double minRefraction = 0.0;
  static const double maxRefraction = 30.0;
  static const double defaultRefraction = 16.0;

  static const double minChromaticAberration = 0.0;
  static const double maxChromaticAberration = 1.0;
  static const double defaultChromaticAberration = 0.15;

  static const double minBlur = 0.0;
  static const double maxBlur = 20.0;
  static const double defaultBlur = 6.0;

  static const double minLightIntensity = 0.0;
  static const double maxLightIntensity = 1.0;
  static const double defaultLightIntensity = 0.60;

  /// Refraction height / optical thickness (`0.0 – 30.0`, default `16.0`).
  final double refraction;

  /// Chromatic aberration / dispersion (`0.0 – 1.0`, default `0.15`).
  final double chromaticAberration;

  /// Frost / Gaussian blur sigma (`0.0 – 20.0`, default `6.0`).
  final double blur;

  /// Specular rim light intensity (`0.0 – 1.0`, default `0.60`).
  final double lightIntensity;

  const LiquidGlassTuning({
    this.refraction = defaultRefraction,
    this.chromaticAberration = defaultChromaticAberration,
    this.blur = defaultBlur,
    this.lightIntensity = defaultLightIntensity,
  });

  static const LiquidGlassTuning defaults = LiquidGlassTuning();

  double get refractionScale =>
      (refraction / defaultRefraction).clamp(0.0, 2.0);
  double get blurScale => (blur / defaultBlur).clamp(0.0, 3.4);
  double get lightScale =>
      (lightIntensity / defaultLightIntensity).clamp(0.0, 1.75);

  bool get isDefault =>
      (refraction - defaultRefraction).abs() < 0.05 &&
      (chromaticAberration - defaultChromaticAberration).abs() < 0.01 &&
      (blur - defaultBlur).abs() < 0.05 &&
      (lightIntensity - defaultLightIntensity).abs() < 0.01;

  LiquidGlassTuning copyWith({
    double? refraction,
    double? chromaticAberration,
    double? blur,
    double? lightIntensity,
  }) {
    return LiquidGlassTuning(
      refraction:
          (refraction ?? this.refraction).clamp(minRefraction, maxRefraction),
      chromaticAberration: (chromaticAberration ?? this.chromaticAberration)
          .clamp(minChromaticAberration, maxChromaticAberration),
      blur: (blur ?? this.blur).clamp(minBlur, maxBlur),
      lightIntensity: (lightIntensity ?? this.lightIntensity)
          .clamp(minLightIntensity, maxLightIntensity),
    );
  }

  Map<String, double> toJson() => <String, double>{
        'refraction': refraction,
        'chromaticAberration': chromaticAberration,
        'blur': blur,
        'lightIntensity': lightIntensity,
      };

  factory LiquidGlassTuning.fromJson(Map<String, dynamic>? json) {
    if (json == null) return defaults;

    double readValue({
      required String key,
      List<String> legacyKeys = const <String>[],
      required double fallback,
      required double min,
      required double max,
      double legacyDivisor = 1.0,
    }) {
      final raw = json[key];
      if (raw is num && raw.isFinite) {
        return raw.toDouble().clamp(min, max);
      }
      for (final lk in legacyKeys) {
        final lv = json[lk];
        if (lv is num && lv.isFinite) {
          return (lv.toDouble() / legacyDivisor).clamp(min, max);
        }
      }
      return fallback;
    }

    return LiquidGlassTuning(
      refraction: readValue(
        key: 'refraction',
        legacyKeys: const <String>['refractionScale'],
        fallback: defaultRefraction,
        min: minRefraction,
        max: maxRefraction,
      ),
      chromaticAberration: readValue(
        key: 'chromaticAberration',
        legacyKeys: const <String>['dispersion', 'dispersionScale'],
        fallback: defaultChromaticAberration,
        min: minChromaticAberration,
        max: maxChromaticAberration,
        legacyDivisor: 3.0,
      ),
      blur: readValue(
        key: 'blur',
        legacyKeys: const <String>['blurScale'],
        fallback: defaultBlur,
        min: minBlur,
        max: maxBlur,
      ),
      lightIntensity: readValue(
        key: 'lightIntensity',
        legacyKeys: const <String>['highlight', 'highlightScale'],
        fallback: defaultLightIntensity,
        min: minLightIntensity,
        max: maxLightIntensity,
      ),
    );
  }

  /// Converts this live tuning configuration directly into a
  /// [LiquidGlassSettings] object for `liquid_glass_renderer`.
  LiquidGlassSettings toRendererSettings({
    required Brightness brightness,
    double? frostOverride,
    double? refractionHeightOverride,
    double? refractionAmountOverride,
    double? dispersionOverride,
    double? highlightOverride,
    bool isDroplet = false,
  }) {
    final isDark = brightness == Brightness.dark;
    final double refH =
        (refractionHeightOverride ?? refraction).clamp(0.0, maxRefraction);
    final double refAmount = (refractionAmountOverride ??
            (refraction * (isDroplet ? 2.6 : 2.2)))
        .clamp(0.0, 72.0);
    final double effDispersion = (dispersionOverride ?? chromaticAberration)
        .clamp(minChromaticAberration, maxChromaticAberration);
    final double rawFrost = frostOverride != null
        ? (frostOverride * blurScale)
        : blur;
    final double effFrost = isDroplet
        ? rawFrost.clamp(0.0, 2.2)
        : rawFrost.clamp(minBlur, maxBlur);
    final double effHighlight =
        (highlightOverride ?? lightIntensity).clamp(0.0, 1.0);

    return LiquidGlassSettings(
      refractionHeight: refH,
      refractionAmount: refAmount,
      refractionFitsShape: true,
      frost: effFrost,
      dispersion: effDispersion,
      highlight: effHighlight,
      contourStrength: isDark ? 0.78 : 0.50,
      contourDirectionality: isDark ? 0.94 : 0.80,
      bevelShadowStrength: isDroplet ? 0.025 : 0.044,
      tintAmount: isDroplet ? 0.0 : (isDark ? 0.08 : 0.14),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LiquidGlassTuning &&
          (other.refraction - refraction).abs() < 0.005 &&
          (other.chromaticAberration - chromaticAberration).abs() < 0.005 &&
          (other.blur - blur).abs() < 0.005 &&
          (other.lightIntensity - lightIntensity).abs() < 0.005;

  @override
  int get hashCode => Object.hash(
        refraction.toStringAsFixed(2),
        chromaticAberration.toStringAsFixed(2),
        blur.toStringAsFixed(2),
        lightIntensity.toStringAsFixed(2),
      );
}

/// Global coordinator for `liquid_glass_renderer` precaching, runtime Impeller
/// capability checks, and live Dev Options tuning propagation.
class TintaLiquidGlassManager {
  TintaLiquidGlassManager._();

  static LiquidGlassTuning _activeTuning = LiquidGlassTuning.defaults;
  static bool _precached = false;

  /// Deterministic test override for `ui.ImageFilter.isShaderFilterSupported`.
  @visibleForTesting
  static bool? isShaderFilterSupportedOverride;

  /// Bumped whenever live tuning sliders change so glass layers update immediately.
  static final ValueNotifier<int> revision = ValueNotifier<int>(0);

  static bool get isShaderSupported =>
      isShaderFilterSupportedOverride ?? ui.ImageFilter.isShaderFilterSupported;

  static LiquidGlassTuning get activeTuning => _activeTuning;

  static void syncTuning(LiquidGlassTuning tuning) {
    if (_activeTuning == tuning) return;
    _activeTuning = tuning;
    revision.value++;
  }

  static void syncTuningFromPrefs([UserProfilePrefs? prefs]) {
    final map = prefs?.devLiquidGlassTuningMap ??
        UserProfilePrefs.activeDevLiquidGlassTuning;
    final parsed = LiquidGlassTuning.fromJson(map);
    if (_activeTuning != parsed) {
      _activeTuning = parsed;
      revision.value++;
    }
  }

  /// Returns `true` ONLY when `devRealLiquidGlassEnabled` is ON (and Liquid
  /// Glass / iOS visual mode is active). Always `false` when disabled, keeping
  /// zero shader overhead.
  static bool isRealGlassActive([UserProfilePrefs? prefs]) {
    final devEnabled = prefs?.devRealLiquidGlassEnabled ??
        UserProfilePrefs.activeDevRealLiquidGlassEnabled;
    if (!devEnabled) return false;
    if (isIOSPlatform) return true;
    if (prefs != null) {
      return prefs.effectiveForPlatform().liquidGlassEnabled;
    }
    return UserProfilePrefs.activeLiquidGlassEnabled;
  }

  /// Precaches `liquid_glass_renderer`'s GPU shaders safely before `runApp()`.
  static Future<void> precache() async {
    if (_precached || !isShaderSupported) return;
    _precached = true;
    try {
      await LiquidGlass.precache();
    } catch (_) {}
  }

  @visibleForTesting
  static void resetForTesting() {
    _precached = false;
    _activeTuning = LiquidGlassTuning.defaults;
    isShaderFilterSupportedOverride = null;
  }
}

/// Builds an optical glass [ui.ImageFilter] combining Gaussian frosted blur
/// (`TileMode.mirror` to preserve edge color bleed without dark halo seams)
/// with subtle center-anchored lens magnification distortion.
ui.ImageFilter buildOpticalGlassImageFilter({
  required double blurSigma,
  double zoomFactor = 1.032,
  Offset? focalCenter,
}) {
  final sigma = blurSigma.clamp(0.0, 28.0);
  final blur = ui.ImageFilter.blur(
    sigmaX: sigma,
    sigmaY: sigma,
    tileMode: ui.TileMode.mirror,
  );
  if (sigma <= 0.25 || zoomFactor <= 1.001 || focalCenter == null) {
    return blur;
  }
  final z = zoomFactor.clamp(1.0, 1.08);
  final cx = focalCenter.dx;
  final cy = focalCenter.dy;
  final matrix = Float64List.fromList(<double>[
    z, 0.0, 0.0, 0.0,
    0.0, z, 0.0, 0.0,
    0.0, 0.0, 1.0, 0.0,
    cx * (1.0 - z), cy * (1.0 - z), 0.0, 1.0,
  ]);
  return ui.ImageFilter.compose(
    outer: blur,
    inner: ui.ImageFilter.matrix(
      matrix,
      filterQuality: FilterQuality.medium,
    ),
  );
}

/// Renders optical frosted glass backdrop filtering with `TileMode.mirror` edge
/// preservation and subtle optical refraction depth while preserving
/// [BackdropFilter] in the widget tree.
class OpticalBackdropGlass extends StatelessWidget {
  final double blurSigma;
  final double zoomFactor;
  final Widget child;

  const OpticalBackdropGlass({
    super.key,
    required this.blurSigma,
    this.zoomFactor = 1.032,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return BackdropFilter(
      filter: buildOpticalGlassImageFilter(
        blurSigma: blurSigma,
        zoomFactor: zoomFactor,
      ),
      child: child,
    );
  }
}

/// Crisp dual-edge Fresnel specular rim highlight + subtle curved inner edge
/// refraction sheen for genuine thick-glass depth.
class OpticalGlassSpecularRim extends StatelessWidget {
  final BorderRadius borderRadius;
  final bool isDark;
  final double intensity;
  final Color? accentTint;

  const OpticalGlassSpecularRim({
    super.key,
    required this.borderRadius,
    required this.isDark,
    this.intensity = 1.0,
    this.accentTint,
  });

  @override
  Widget build(BuildContext context) {
    final t = intensity.clamp(0.0, 1.0);
    if (t <= 0.01) return const SizedBox.shrink();
    return IgnorePointer(
      child: CustomPaint(
        painter: _OpticalSpecularRimPainter(
          borderRadius: borderRadius,
          isDark: isDark,
          intensity: t,
          accentTint: accentTint,
        ),
      ),
    );
  }
}

class _OpticalSpecularRimPainter extends CustomPainter {
  final BorderRadius borderRadius;
  final bool isDark;
  final double intensity;
  final Color? accentTint;

  const _OpticalSpecularRimPainter({
    required this.borderRadius,
    required this.isDark,
    required this.intensity,
    this.accentTint,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rect = Offset.zero & size;
    final rrect = borderRadius.toRRect(rect);

    final sheenPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        stops: const [0.0, 0.24, 0.78, 1.0],
        colors: [
          Colors.white.withValues(alpha: (isDark ? 0.075 : 0.26) * intensity),
          Colors.transparent,
          Colors.transparent,
          (accentTint ?? Colors.white).withValues(
            alpha: (isDark ? 0.03 : 0.10) * intensity,
          ),
        ],
      ).createShader(rect);
    canvas.drawRRect(rrect, sheenPaint);

    final topColor = Colors.white.withValues(
      alpha: (isDark ? 0.28 : 0.72) * intensity,
    );
    final midColor = (accentTint ?? Colors.white).withValues(
      alpha: (isDark ? 0.06 : 0.15) * intensity,
    );
    final bottomColor = Colors.white.withValues(
      alpha: (isDark ? 0.14 : 0.36) * intensity,
    );
    final strokePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        stops: const [0.0, 0.45, 1.0],
        colors: [topColor, midColor, bottomColor],
      ).createShader(rect);
    canvas.drawRRect(rrect.deflate(0.5), strokePaint);
  }

  @override
  bool shouldRepaint(covariant _OpticalSpecularRimPainter oldDelegate) =>
      oldDelegate.borderRadius != borderRadius ||
      oldDelegate.isDark != isDark ||
      oldDelegate.intensity != intensity ||
      oldDelegate.accentTint != accentTint;
}

/// Native iOS 26/27 `UIGlassEffect` / `UIVisualEffectView` platform view
/// bridge (`"tinta/native_liquid_glass"`), with zero touch interception.
class NativeIosLiquidGlassSurface extends StatefulWidget {
  final BorderRadius borderRadius;
  final Color? tintColor;
  final double tintOpacity;
  final bool isInteractive;
  final bool isCapsule;
  final bool isDark;

  @visibleForTesting
  static bool? useNativeIosPlatformViewOverride;

  static bool get shouldUseNativeView {
    if (useNativeIosPlatformViewOverride != null) {
      return useNativeIosPlatformViewOverride!;
    }
    if (!isIOSPlatform) return false;
    try {
      return !Platform.environment.containsKey('FLUTTER_TEST');
    } catch (_) {
      return true;
    }
  }

  const NativeIosLiquidGlassSurface({
    super.key,
    required this.borderRadius,
    this.tintColor,
    this.tintOpacity = 0.18,
    this.isInteractive = false,
    this.isCapsule = false,
    this.isDark = true,
  });

  @override
  State<NativeIosLiquidGlassSurface> createState() =>
      _NativeIosLiquidGlassSurfaceState();
}

class _NativeIosLiquidGlassSurfaceState
    extends State<NativeIosLiquidGlassSurface> {
  MethodChannel? _channel;

  double get _resolvedRadius => math.max(
        math.max(widget.borderRadius.topLeft.x, widget.borderRadius.topRight.x),
        math.max(
          widget.borderRadius.bottomLeft.x,
          widget.borderRadius.bottomRight.x,
        ),
      );

  Map<String, dynamic> _buildParams() => <String, dynamic>{
        'cornerRadius': _resolvedRadius,
        'tintColor': widget.tintColor?.toARGB32(),
        'tintOpacity': widget.tintOpacity,
        'isInteractive': widget.isInteractive,
        'isCapsule': widget.isCapsule,
        'isDark': widget.isDark,
      };

  @override
  void didUpdateWidget(covariant NativeIosLiquidGlassSurface oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.borderRadius != widget.borderRadius ||
        oldWidget.tintColor != widget.tintColor ||
        oldWidget.tintOpacity != widget.tintOpacity ||
        oldWidget.isInteractive != widget.isInteractive ||
        oldWidget.isCapsule != widget.isCapsule ||
        oldWidget.isDark != widget.isDark) {
      _channel?.invokeMethod<void>('update', _buildParams()).catchError((_) {});
    }
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: UiKitView(
        viewType: 'tinta/native_liquid_glass',
        hitTestBehavior: PlatformViewHitTestBehavior.transparent,
        creationParams: _buildParams(),
        creationParamsCodec: const StandardMessageCodec(),
        onPlatformViewCreated: (int id) {
          _channel = MethodChannel('tinta/native_liquid_glass_$id');
        },
      ),
    );
  }
}

/// Unified `liquid_glass_renderer` optical glass container with automatic
/// native iOS `UIGlassEffect` bridging, [FakeGlass] fallback when Impeller shader
/// filters are unsupported or disabled, plus optional [LiquidStretch] physics.
class TintaLiquidGlassBox extends StatelessWidget {
  final Widget child;
  final BorderRadius borderRadius;
  final EdgeInsetsGeometry? padding;
  final List<BoxShadow>? boxShadow;
  final Color? tintColor;
  final double? refractionHeight;
  final double? refractionAmount;
  final double? dispersion;
  final double? blurSigma;
  final double? highlightIntensity;
  final bool isDroplet;
  final bool enableStretch;
  final double stretchScale;
  final double stretchFactor;
  final bool useOwnLayer;
  final bool enabled;

  const TintaLiquidGlassBox({
    super.key,
    required this.child,
    this.borderRadius = const BorderRadius.all(Radius.circular(24)),
    this.padding,
    this.boxShadow,
    this.tintColor,
    this.refractionHeight,
    this.refractionAmount,
    this.dispersion,
    this.blurSigma,
    this.highlightIntensity,
    this.isDroplet = false,
    this.enableStretch = false,
    this.stretchScale = 1.04,
    this.stretchFactor = 0.35,
    this.useOwnLayer = true,
    this.enabled = true,
  });

  double _resolvedCornerRadius() {
    return math.max(
      math.max(borderRadius.topLeft.x, borderRadius.topRight.x),
      math.max(borderRadius.bottomLeft.x, borderRadius.bottomRight.x),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scopePrefs = AppProvidersScope.maybeOf(context)?.settings.prefs;
    TintaLiquidGlassManager.syncTuningFromPrefs(scopePrefs);

    final theme = Theme.of(context);
    final brightness = theme.brightness;
    final isDark = brightness == Brightness.dark;
    final double cornerR = _resolvedCornerRadius();
    final LiquidShape shape = LiquidRoundedSuperellipse(borderRadius: cornerR);

    final Color resolvedTint = tintColor ??
        (isDark
            ? const Color(0xFF141822).withValues(alpha: isDroplet ? 0.10 : 0.16)
            : Colors.white.withValues(alpha: isDroplet ? 0.18 : 0.28));

    final LiquidGlassAppearance appearance = isDroplet
        ? LiquidGlassAppearance.ios27Clear(tint: resolvedTint)
        : LiquidGlassAppearance.ios27Regular(
            brightness: brightness,
            tint: resolvedTint,
          );

    final Widget paddedChild =
        padding != null ? Padding(padding: padding!, child: child) : child;

    if (enabled && NativeIosLiquidGlassSurface.shouldUseNativeView) {
      final accentTint = tintColor ?? theme.colorScheme.primary;
      final nativeGlass = ClipRRect(
        borderRadius: borderRadius,
        child: Stack(
          fit: StackFit.passthrough,
          children: [
            Positioned.fill(
              child: NativeIosLiquidGlassSurface(
                borderRadius: borderRadius,
                tintColor: accentTint,
                tintOpacity: isDroplet ? 0.12 : 0.16,
                isInteractive: enableStretch,
                isCapsule: cornerR >= 900,
                isDark: isDark,
              ),
            ),
            Positioned.fill(
              child: OpticalGlassSpecularRim(
                borderRadius: borderRadius,
                isDark: isDark,
                intensity: isDroplet ? 0.85 : 0.70,
                accentTint: accentTint,
              ),
            ),
            paddedChild,
          ],
        ),
      );
      final wrapped = boxShadow != null && boxShadow!.isNotEmpty
          ? DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: borderRadius,
                boxShadow: boxShadow,
              ),
              child: nativeGlass,
            )
          : nativeGlass;
      if (!enableStretch) return wrapped;
      return LiquidStretch(
        interactionScale: stretchScale,
        stretch: stretchFactor,
        resistance: 0.08,
        child: wrapped,
      );
    }

    return ValueListenableBuilder<int>(
      valueListenable: TintaLiquidGlassManager.revision,
      child: paddedChild,
      builder: (context, _, cachedChild) {
        final tuning = TintaLiquidGlassManager.activeTuning;
        final LiquidGlassSettings settings = tuning.toRendererSettings(
          brightness: brightness,
          frostOverride: blurSigma,
          refractionHeightOverride: refractionHeight,
          refractionAmountOverride: refractionAmount,
          dispersionOverride: dispersion,
          highlightOverride: highlightIntensity,
          isDroplet: isDroplet,
        );

        final bool useFake =
            !enabled || !TintaLiquidGlassManager.isShaderSupported;

        final Widget glassWidget;
        if (useFake) {
          glassWidget = FakeGlass(
            shape: shape,
            settings: settings,
            appearance: appearance,
            shadows: boxShadow ?? const <BoxShadow>[],
            child: cachedChild!,
          );
        } else if (!useOwnLayer && LiquidGlassLayer.existsIn(context)) {
          glassWidget = LiquidGlass(
            shape: shape,
            appearance: appearance,
            shadows: boxShadow ?? const <BoxShadow>[],
            child: cachedChild!,
          );
        } else {
          glassWidget = LiquidGlass.withOwnLayer(
            shape: shape,
            settings: settings,
            appearance: appearance,
            shadows: boxShadow ?? const <BoxShadow>[],
            child: cachedChild!,
          );
        }

        if (!enableStretch) return glassWidget;
        return LiquidStretch(
          interactionScale: stretchScale,
          stretch: stretchFactor,
          resistance: 0.08,
          child: glassWidget,
        );
      },
    );
  }
}

/// Interactive floating Liquid Glass button powered by `liquid_glass_renderer`
/// (`LiquidGlass` + `LiquidStretch` spring-damped press/drag physics).
class LiquidGlassButton extends StatelessWidget {
  final Widget child;
  final VoidCallback? onTap;
  final BorderRadius borderRadius;
  final EdgeInsetsGeometry? padding;
  final Color? tintColor;
  final double? refractionHeight;
  final double? blurSigma;
  final List<BoxShadow>? boxShadow;

  const LiquidGlassButton({
    super.key,
    required this.child,
    this.onTap,
    this.borderRadius = const BorderRadius.all(Radius.circular(999)),
    this.padding,
    this.tintColor,
    this.refractionHeight,
    this.blurSigma,
    this.boxShadow,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap == null
          ? null
          : () {
              HapticFeedback.lightImpact();
              onTap!();
            },
      child: TintaLiquidGlassBox(
        borderRadius: borderRadius,
        padding: padding,
        tintColor: tintColor,
        refractionHeight: refractionHeight ?? 14.0,
        blurSigma: blurSigma ?? 5.5,
        boxShadow: boxShadow,
        enableStretch: true,
        stretchScale: 1.06,
        stretchFactor: 0.42,
        child: child,
      ),
    );
  }
}

/// Interactive Liquid Glass toggle switch backed by `liquid_glass_renderer`.
///
/// Renders standard Material `Switch.adaptive` when `devRealLiquidGlassEnabled`
/// is `false` (zero overhead). When enabled, wraps the sliding glass droplet
/// thumb in [TintaLiquidGlassBox] + spring-damped scale/stretch physics.
class LiquidGlassToggle extends StatefulWidget {
  final bool value;
  final ValueChanged<bool>? onChanged;
  final UserProfilePrefs? prefs;
  final Color? activeColor;

  const LiquidGlassToggle({
    super.key,
    required this.value,
    required this.onChanged,
    this.prefs,
    this.activeColor,
  });

  @override
  State<LiquidGlassToggle> createState() => _LiquidGlassToggleState();
}

class _LiquidGlassToggleState extends State<LiquidGlassToggle>
    with TickerProviderStateMixin {
  static const double _trackW = 60.0;
  static const double _trackH = 30.0;
  static const double _thumbW = 36.0;
  static const double _thumbH = 24.0;
  static const double _inset = 3.0;

  late final AnimationController _posCtrl;
  late final AnimationController _pressCtrl;
  late final AnimationController _scaleXCtrl;
  late final AnimationController _scaleYCtrl;

  bool _isDragging = false;
  double _dragVelocityNorm = 0.0;

  @override
  void initState() {
    super.initState();
    _posCtrl = AnimationController(
      vsync: this,
      value: widget.value ? 1.0 : 0.0,
      duration: const Duration(milliseconds: 240),
    );
    _pressCtrl = AnimationController(
      vsync: this,
      value: 0.0,
      duration: const Duration(milliseconds: 140),
      reverseDuration: const Duration(milliseconds: 220),
    );
    _scaleXCtrl = AnimationController.unbounded(vsync: this, value: 1.0);
    _scaleYCtrl = AnimationController.unbounded(vsync: this, value: 1.0);
  }

  @override
  void didUpdateWidget(covariant LiquidGlassToggle oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value && !_isDragging) {
      _animatePos(widget.value ? 1.0 : 0.0);
    }
  }

  void _animatePos(double target) {
    const spring = SpringDescription(mass: 1.0, stiffness: 520.0, damping: 32.0);
    _posCtrl.animateWith(
      SpringSimulation(spring, _posCtrl.value, target, _dragVelocityNorm),
    );
    _dragVelocityNorm = 0.0;
  }

  void _press() {
    _pressCtrl.animateTo(1.0, curve: Curves.easeOutCubic);
    const sxSpring = SpringDescription(mass: 1.0, stiffness: 260.0, damping: 19.0);
    const sySpring = SpringDescription(mass: 1.0, stiffness: 260.0, damping: 22.0);
    _scaleXCtrl.animateWith(
      SpringSimulation(sxSpring, _scaleXCtrl.value, 1.24, 0.0),
    );
    _scaleYCtrl.animateWith(
      SpringSimulation(sySpring, _scaleYCtrl.value, 1.18, 0.0),
    );
  }

  void _release() {
    _pressCtrl.animateBack(0.0, curve: Curves.easeOutCubic);
    const sxSpring = SpringDescription(mass: 1.0, stiffness: 260.0, damping: 19.0);
    const sySpring = SpringDescription(mass: 1.0, stiffness: 260.0, damping: 22.0);
    _scaleXCtrl.animateWith(
      SpringSimulation(sxSpring, _scaleXCtrl.value, 1.0, 0.0),
    );
    _scaleYCtrl.animateWith(
      SpringSimulation(sySpring, _scaleYCtrl.value, 1.0, 0.0),
    );
  }

  @override
  void dispose() {
    _posCtrl.dispose();
    _pressCtrl.dispose();
    _scaleXCtrl.dispose();
    _scaleYCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final effectivePrefs =
        widget.prefs ?? AppProvidersScope.maybeOf(context)?.settings.prefs;
    if (!TintaLiquidGlassManager.isRealGlassActive(effectivePrefs)) {
      if (isIOSPlatform) {
        return TintaIosSwitch(
          value: widget.value,
          onChanged: widget.onChanged,
          activeColor: widget.activeColor,
        );
      }
      return Switch.adaptive(
        value: widget.value,
        onChanged: widget.onChanged,
        activeTrackColor: widget.activeColor,
      );
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final enabled = widget.onChanged != null;
    final accent = widget.activeColor ??
        (isDark ? const Color(0xFF30D158) : const Color(0xFF34C759));
    final inactiveTrack = isDark
        ? const Color(0xFF787880).withValues(alpha: 0.36)
        : const Color(0xFF787878).withValues(alpha: 0.22);
    final double travel = _trackW - _thumbW - _inset * 2;
    final Listenable animListenable = Listenable.merge(<Listenable>[
      _posCtrl,
      _pressCtrl,
      _scaleXCtrl,
      _scaleYCtrl,
    ]);

    return Semantics(
      toggled: widget.value,
      enabled: enabled,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: !enabled
            ? null
            : () {
                HapticFeedback.selectionClick();
                widget.onChanged!(!widget.value);
              },
        onTapDown: !enabled ? null : (_) => _press(),
        onTapUp: !enabled ? null : (_) => _release(),
        onTapCancel: !enabled ? null : () => _release(),
        onHorizontalDragStart: !enabled
            ? null
            : (_) {
                _isDragging = true;
                _press();
              },
        onHorizontalDragUpdate: !enabled
            ? null
            : (details) {
                final next =
                    (_posCtrl.value + details.delta.dx / travel).clamp(0.0, 1.0);
                _posCtrl.value = next;
                _dragVelocityNorm =
                    (details.delta.dx / travel * 25.0).clamp(-3.5, 3.5);
              },
        onHorizontalDragEnd: !enabled
            ? null
            : (details) {
                final vx = details.primaryVelocity ?? 0.0;
                final bool nextVal =
                    vx.abs() > 140 ? vx > 0 : _posCtrl.value >= 0.5;
                _isDragging = false;
                _release();
                if (nextVal != widget.value) {
                  HapticFeedback.selectionClick();
                  widget.onChanged!(nextVal);
                } else {
                  _animatePos(widget.value ? 1.0 : 0.0);
                }
              },
        onHorizontalDragCancel: !enabled
            ? null
            : () {
                _isDragging = false;
                _release();
                _animatePos(widget.value ? 1.0 : 0.0);
              },
        child: AnimatedBuilder(
          animation: animListenable,
          builder: (context, _) {
            final double t = _posCtrl.value.clamp(0.0, 1.0);
            final double p = _pressCtrl.value.clamp(0.0, 1.0);
            final double velBias = (_dragVelocityNorm * 0.05).clamp(-0.14, 0.14);
            final double sx =
                (_scaleXCtrl.value / (1.0 - velBias)).clamp(0.88, 1.40);
            final double sy =
                (_scaleYCtrl.value * (1.0 - velBias * 0.35)).clamp(0.88, 1.32);
            final Color baseTrackColor = Color.lerp(inactiveTrack, accent, t)!;
            final Color trackColor = enabled
                ? baseTrackColor
                : baseTrackColor.withValues(alpha: baseTrackColor.a * 0.45);
            final double thumbLeft = _inset + travel * t;

            return SizedBox(
              width: _trackW,
              height: _trackH,
              child: Stack(
                clipBehavior: Clip.none,
                alignment: Alignment.centerLeft,
                children: [
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: trackColor,
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                  ),
                  Positioned(
                    left: thumbLeft,
                    child: Transform(
                      alignment: Alignment.center,
                      transform: Matrix4.diagonal3Values(sx, sy, 1.0),
                      child: TintaLiquidGlassBox(
                        borderRadius: BorderRadius.circular(999),
                        isDroplet: true,
                        refractionHeight: 7.0 + 4.0 * p,
                        refractionAmount: 14.0 + 22.0 * p,
                        blurSigma: ui.lerpDouble(1.0, 0.2, p),
                        tintColor: Colors.white.withValues(
                          alpha: (ui.lerpDouble(0.80, 0.12, p)! *
                                  (enabled ? 1.0 : 0.55))
                              .clamp(0.06, 0.85),
                        ),
                        highlightIntensity: 0.55 + 0.25 * p,
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(
                              alpha: ui.lerpDouble(0.18, 0.10, p)!,
                            ),
                            blurRadius: ui.lerpDouble(6.0, 10.0, p)!,
                            offset: const Offset(0, 2),
                          ),
                        ],
                        child: const SizedBox(
                          width: _thumbW,
                          height: _thumbH,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Interactive Liquid Glass slider backed by `liquid_glass_renderer`.
class LiquidGlassSlider extends StatefulWidget {
  final double value;
  final double min;
  final double max;
  final int? divisions;
  final ValueChanged<double>? onChanged;
  final ValueChanged<double>? onChangeEnd;
  final UserProfilePrefs? prefs;
  final Color? activeColor;

  const LiquidGlassSlider({
    super.key,
    required this.value,
    this.min = 0.0,
    this.max = 1.0,
    this.divisions,
    required this.onChanged,
    this.onChangeEnd,
    this.prefs,
    this.activeColor,
  });

  @override
  State<LiquidGlassSlider> createState() => _LiquidGlassSliderState();
}

class _LiquidGlassSliderState extends State<LiquidGlassSlider>
    with TickerProviderStateMixin {
  static const double _trackH = 6.0;
  static const double _thumbW = 38.0;
  static const double _thumbH = 24.0;

  late final AnimationController _pressCtrl;
  late final AnimationController _scaleXCtrl;
  late final AnimationController _scaleYCtrl;
  double _dragVelocityNorm = 0.0;

  @override
  void initState() {
    super.initState();
    _pressCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 140),
      reverseDuration: const Duration(milliseconds: 220),
    );
    _scaleXCtrl = AnimationController.unbounded(vsync: this, value: 1.0);
    _scaleYCtrl = AnimationController.unbounded(vsync: this, value: 1.0);
  }

  @override
  void dispose() {
    _pressCtrl.dispose();
    _scaleXCtrl.dispose();
    _scaleYCtrl.dispose();
    super.dispose();
  }

  void _press() {
    _pressCtrl.animateTo(1.0, curve: Curves.easeOutCubic);
    const sxSpring = SpringDescription(mass: 1.0, stiffness: 260.0, damping: 19.0);
    const sySpring = SpringDescription(mass: 1.0, stiffness: 260.0, damping: 22.0);
    _scaleXCtrl.animateWith(
      SpringSimulation(sxSpring, _scaleXCtrl.value, 1.24, 0.0),
    );
    _scaleYCtrl.animateWith(
      SpringSimulation(sySpring, _scaleYCtrl.value, 1.18, 0.0),
    );
  }

  void _release() {
    _dragVelocityNorm = 0.0;
    _pressCtrl.animateBack(0.0, curve: Curves.easeOutCubic);
    const sxSpring = SpringDescription(mass: 1.0, stiffness: 260.0, damping: 19.0);
    const sySpring = SpringDescription(mass: 1.0, stiffness: 260.0, damping: 22.0);
    _scaleXCtrl.animateWith(
      SpringSimulation(sxSpring, _scaleXCtrl.value, 1.0, 0.0),
    );
    _scaleYCtrl.animateWith(
      SpringSimulation(sySpring, _scaleYCtrl.value, 1.0, 0.0),
    );
  }

  double _snapValue(double raw) {
    final clamped = raw.clamp(widget.min, widget.max);
    if (widget.divisions == null || widget.divisions! <= 0) return clamped;
    final step = (widget.max - widget.min) / widget.divisions!;
    return (widget.min + ((clamped - widget.min) / step).round() * step)
        .clamp(widget.min, widget.max);
  }

  @override
  Widget build(BuildContext context) {
    final effectivePrefs =
        widget.prefs ?? AppProvidersScope.maybeOf(context)?.settings.prefs;
    if (!TintaLiquidGlassManager.isRealGlassActive(effectivePrefs)) {
      return Slider(
        value: widget.value.clamp(widget.min, widget.max),
        min: widget.min,
        max: widget.max,
        divisions: widget.divisions,
        activeColor: widget.activeColor,
        onChanged: widget.onChanged,
        onChangeEnd: widget.onChangeEnd,
      );
    }

    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final enabled = widget.onChanged != null;
    final accent = widget.activeColor ?? scheme.primary;
    final trackBg = isDark
        ? const Color(0xFF787880).withValues(alpha: 0.36)
        : const Color(0xFF787878).withValues(alpha: 0.22);
    final span = math.max(widget.max - widget.min, 1e-6);
    final progress = ((widget.value - widget.min) / span).clamp(0.0, 1.0);
    final animListenable = Listenable.merge(<Listenable>[
      _pressCtrl,
      _scaleXCtrl,
      _scaleYCtrl,
    ]);

    return LayoutBuilder(
      builder: (context, constraints) {
        final trackW = math.max(constraints.maxWidth, _thumbW + 8.0);
        final usableW = math.max(trackW - _thumbW, 1.0);

        void emitAtDx(double localDx) {
          final frac = ((localDx - _thumbW * 0.5) / usableW).clamp(0.0, 1.0);
          final snapped = _snapValue(widget.min + frac * span);
          widget.onChanged?.call(snapped);
        }

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: !enabled
              ? null
              : (details) {
                  HapticFeedback.selectionClick();
                  _press();
                  emitAtDx(details.localPosition.dx);
                },
          onTapUp: !enabled
              ? null
              : (_) {
                  _release();
                  widget.onChangeEnd?.call(widget.value);
                },
          onTapCancel: !enabled ? null : _release,
          onHorizontalDragStart: !enabled
              ? null
              : (details) {
                  _press();
                  emitAtDx(details.localPosition.dx);
                },
          onHorizontalDragUpdate: !enabled
              ? null
              : (details) {
                  _dragVelocityNorm =
                      (details.delta.dx / usableW * 28.0).clamp(-3.0, 3.0);
                  emitAtDx(details.localPosition.dx);
                },
          onHorizontalDragEnd: !enabled
              ? null
              : (_) {
                  _release();
                  widget.onChangeEnd?.call(widget.value);
                },
          onHorizontalDragCancel: !enabled ? null : _release,
          child: SizedBox(
            height: 38,
            width: trackW,
            child: AnimatedBuilder(
              animation: animListenable,
              builder: (context, _) {
                final double p = _pressCtrl.value.clamp(0.0, 1.0);
                final double velBias =
                    (_dragVelocityNorm * 0.05).clamp(-0.14, 0.14);
                final double sx =
                    (_scaleXCtrl.value / (1.0 - velBias)).clamp(0.88, 1.40);
                final double sy =
                    (_scaleYCtrl.value * (1.0 - velBias * 0.35)).clamp(0.88, 1.32);
                final double thumbLeft = usableW * progress;
                final double activeTrackW =
                    (thumbLeft + _thumbW * 0.5).clamp(0.0, trackW);

                return Stack(
                  clipBehavior: Clip.none,
                  alignment: Alignment.centerLeft,
                  children: [
                    Positioned(
                      left: 0,
                      right: 0,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(999),
                        child: SizedBox(
                          height: _trackH,
                          child: Stack(
                            children: [
                              Positioned.fill(
                                child: ColoredBox(color: trackBg),
                              ),
                              Positioned(
                                left: 0,
                                top: 0,
                                bottom: 0,
                                width: activeTrackW,
                                child: ColoredBox(color: accent),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      left: thumbLeft,
                      child: Transform(
                        alignment: Alignment.center,
                        transform: Matrix4.diagonal3Values(sx, sy, 1.0),
                        child: TintaLiquidGlassBox(
                          borderRadius: BorderRadius.circular(999),
                          isDroplet: true,
                          refractionHeight: 7.0 + 4.0 * p,
                          refractionAmount: 14.0 + 24.0 * p,
                          blurSigma: ui.lerpDouble(1.0, 0.2, p),
                          tintColor: Colors.white.withValues(
                            alpha: ui.lerpDouble(0.80, 0.12, p)!,
                          ),
                          highlightIntensity: 0.55 + 0.25 * p,
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(
                                alpha: ui.lerpDouble(0.18, 0.10, p)!,
                              ),
                              blurRadius: ui.lerpDouble(6.0, 10.0, p)!,
                              offset: const Offset(0, 2),
                            ),
                          ],
                          child: const SizedBox(
                            width: _thumbW,
                            height: _thumbH,
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        );
      },
    );
  }
}

/// iOS 26/27 Liquid Glass pill toggle switch with an elongated frosted droplet
/// thumb that stretches smoothly while pressed/dragged and snaps with spring
/// physics.
class TintaIosSwitch extends StatefulWidget {
  final bool value;
  final ValueChanged<bool>? onChanged;
  final Color? activeColor;

  const TintaIosSwitch({
    super.key,
    required this.value,
    required this.onChanged,
    this.activeColor,
  });

  @override
  State<TintaIosSwitch> createState() => _TintaIosSwitchState();
}

class _TintaIosSwitchState extends State<TintaIosSwitch>
    with TickerProviderStateMixin {
  static const double _trackW = 58.0;
  static const double _trackH = 30.0;
  static const double _baseThumbW = 32.0;
  static const double _thumbH = 24.0;
  static const double _inset = 3.0;

  late final AnimationController _posCtrl;
  late final AnimationController _pressCtrl;
  bool _isDragging = false;
  double _dragVelocityNorm = 0.0;

  @override
  void initState() {
    super.initState();
    _posCtrl = AnimationController(
      vsync: this,
      value: widget.value ? 1.0 : 0.0,
      duration: const Duration(milliseconds: 240),
    );
    _pressCtrl = AnimationController(
      vsync: this,
      value: 0.0,
      duration: const Duration(milliseconds: 130),
      reverseDuration: const Duration(milliseconds: 210),
    );
  }

  @override
  void didUpdateWidget(covariant TintaIosSwitch oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value && !_isDragging) {
      _animatePos(widget.value ? 1.0 : 0.0);
    }
  }

  void _animatePos(double target) {
    const spring = SpringDescription(mass: 1.0, stiffness: 520.0, damping: 32.0);
    _posCtrl.animateWith(
      SpringSimulation(spring, _posCtrl.value, target, _dragVelocityNorm),
    );
    _dragVelocityNorm = 0.0;
  }

  @override
  void dispose() {
    _posCtrl.dispose();
    _pressCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final enabled = widget.onChanged != null;
    final accent = widget.activeColor ??
        (isDark ? const Color(0xFF30D158) : const Color(0xFF34C759));
    final inactiveTrack = isDark
        ? const Color(0xFF787880).withValues(alpha: 0.38)
        : const Color(0xFF787878).withValues(alpha: 0.24);
    final anim = Listenable.merge(<Listenable>[_posCtrl, _pressCtrl]);

    return Semantics(
      toggled: widget.value,
      enabled: enabled,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: !enabled
            ? null
            : () {
                HapticFeedback.selectionClick();
                widget.onChanged!(!widget.value);
              },
        onTapDown: !enabled
            ? null
            : (_) => _pressCtrl.animateTo(1.0, curve: Curves.easeOutCubic),
        onTapUp: !enabled
            ? null
            : (_) => _pressCtrl.animateBack(0.0, curve: Curves.easeOutBack),
        onTapCancel: !enabled
            ? null
            : () => _pressCtrl.animateBack(0.0, curve: Curves.easeOutBack),
        onHorizontalDragStart: !enabled
            ? null
            : (_) {
                _isDragging = true;
                _pressCtrl.animateTo(1.0, curve: Curves.easeOutCubic);
              },
        onHorizontalDragUpdate: !enabled
            ? null
            : (details) {
                const travel = _trackW - _baseThumbW - _inset * 2;
                _posCtrl.value =
                    (_posCtrl.value + details.delta.dx / travel).clamp(0.0, 1.0);
                _dragVelocityNorm =
                    (details.delta.dx / travel * 24.0).clamp(-3.5, 3.5);
              },
        onHorizontalDragEnd: !enabled
            ? null
            : (details) {
                final vx = details.primaryVelocity ?? 0.0;
                final bool nextVal =
                    vx.abs() > 140 ? vx > 0 : _posCtrl.value >= 0.5;
                _isDragging = false;
                _pressCtrl.animateBack(0.0, curve: Curves.easeOutBack);
                if (nextVal != widget.value) {
                  HapticFeedback.selectionClick();
                  widget.onChanged!(nextVal);
                } else {
                  _animatePos(widget.value ? 1.0 : 0.0);
                }
              },
        onHorizontalDragCancel: !enabled
            ? null
            : () {
                _isDragging = false;
                _pressCtrl.animateBack(0.0, curve: Curves.easeOutBack);
                _animatePos(widget.value ? 1.0 : 0.0);
              },
        child: AnimatedBuilder(
          animation: anim,
          builder: (context, _) {
            final t = _posCtrl.value.clamp(0.0, 1.0);
            final p = Curves.easeOutCubic.transform(_pressCtrl.value.clamp(0.0, 1.0));
            final thumbW = ui.lerpDouble(_baseThumbW, _baseThumbW + 7.5, p)!;
            final thumbH = ui.lerpDouble(_thumbH, _thumbH + 1.5, p)!;
            final travel = _trackW - thumbW - _inset * 2;
            final thumbLeft = _inset + travel * t;
            final baseTrackColor = Color.lerp(inactiveTrack, accent, t)!;
            final trackColor = enabled
                ? baseTrackColor
                : baseTrackColor.withValues(alpha: baseTrackColor.a * 0.45);

            return SizedBox(
              width: _trackW,
              height: _trackH,
              child: Stack(
                clipBehavior: Clip.none,
                alignment: Alignment.centerLeft,
                children: [
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: trackColor,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: Colors.white.withValues(
                            alpha: isDark ? (0.14 + 0.12 * t) : (0.35 + 0.25 * t),
                          ),
                          width: 0.75,
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    left: thumbLeft,
                    child: Container(
                      width: thumbW,
                      height: thumbH,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(999),
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Colors.white.withValues(alpha: 0.98 - 0.16 * p),
                            const Color(0xFFF2F5F9)
                                .withValues(alpha: 0.92 - 0.18 * p),
                          ],
                        ),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.95),
                          width: 0.85,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(
                              alpha: ui.lerpDouble(0.20, 0.14, p)!,
                            ),
                            blurRadius: ui.lerpDouble(6.0, 10.0, p)!,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Drop-in replacement for `SwitchListTile.adaptive` that renders
/// [TintaIosSwitch] on iOS (with iOS 26/27 stretch physics) and preserves
/// Liquid Glass / Material switches on Android.
class TintaSwitchListTile extends StatelessWidget {
  final bool value;
  final ValueChanged<bool>? onChanged;
  final Widget? title;
  final Widget? subtitle;
  final Widget? secondary;
  final EdgeInsetsGeometry? contentPadding;
  final Color? activeThumbColor;
  final Color? activeTrackColor;
  final bool dense;
  final bool isThreeLine;
  final VisualDensity? visualDensity;
  final UserProfilePrefs? prefs;

  const TintaSwitchListTile({
    super.key,
    required this.value,
    required this.onChanged,
    this.title,
    this.subtitle,
    this.secondary,
    this.contentPadding,
    this.activeThumbColor,
    this.activeTrackColor,
    this.dense = false,
    this.isThreeLine = false,
    this.visualDensity,
    this.prefs,
  });

  @override
  Widget build(BuildContext context) {
    final effectivePrefs =
        prefs ?? AppProvidersScope.maybeOf(context)?.settings.prefs;
    final activeAccent = activeTrackColor ?? activeThumbColor;
    final Widget trailingSwitch;
    if (isIOSPlatform) {
      trailingSwitch = TintaLiquidGlassManager.isRealGlassActive(effectivePrefs)
          ? LiquidGlassToggle(
              value: value,
              onChanged: onChanged,
              prefs: effectivePrefs,
              activeColor: activeAccent,
            )
          : TintaIosSwitch(
              value: value,
              onChanged: onChanged,
              activeColor: activeAccent,
            );
    } else if (TintaLiquidGlassManager.isRealGlassActive(effectivePrefs)) {
      trailingSwitch = LiquidGlassToggle(
        value: value,
        onChanged: onChanged,
        prefs: effectivePrefs,
        activeColor: activeAccent,
      );
    } else {
      trailingSwitch = Switch.adaptive(
        value: value,
        onChanged: onChanged,
        activeThumbColor: activeThumbColor,
        activeTrackColor: activeTrackColor,
      );
    }

    return ListTile(
      contentPadding: contentPadding,
      dense: dense,
      isThreeLine: isThreeLine,
      visualDensity: visualDensity,
      leading: secondary,
      title: title,
      subtitle: subtitle,
      enabled: onChanged != null,
      onTap: onChanged == null
          ? null
          : () {
              HapticFeedback.selectionClick();
              onChanged!(!value);
            },
      trailing: trailingSwitch,
    );
  }
}
