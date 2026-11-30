/*
 * Apple Liquid Glass Optical Lens Widget, Shader Manager & Interactive Controls.
 *
 * Local-space Impeller ImageFilter.shader optical refraction, perimeter-only
 * RGB dispersion, luminance-preserving vibrancy, dual-angle specular bevel rim
 * lighting, and fluid spring-stretch physics adapted from
 * Kyant0/AndroidLiquidGlass (https://github.com/Kyant0/AndroidLiquidGlass).
 *
 * Copyright 2025 Kyant (Original AndroidLiquidGlass components & physics)
 *
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *     http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

import '../providers/app_providers.dart';
import '../services/token_storage_service.dart';
import '../utils/platform_support.dart';

/// Safe, live-tunable optical parameters configurable in Developer Settings
/// ("Fejlesztői beállítások → Kísérleti funkciók").
///
/// Every range is strictly clamped so users cannot accidentally push dispersion
/// or refraction into rainbow smear / ghosting regimes.
class LiquidGlassTuning {
  static const double minRefraction = 0.0;
  static const double maxRefraction = 24.0;
  static const double defaultRefraction = 12.0;

  static const double minDispersion = 0.0;
  static const double maxDispersion = 3.0;
  static const double defaultDispersion = 1.4;

  static const double minBlur = 0.0;
  static const double maxBlur = 20.0;
  static const double defaultBlur = 6.0;

  static const double minHighlight = 0.0;
  static const double maxHighlight = 1.0;
  static const double defaultHighlight = 0.55;

  /// Optical rim refraction displacement in logical pixels (`0.0 – 24.0`, default `12.0`).
  final double refraction;

  /// Perimeter-only RGB chromatic dispersion in logical pixels (`0.0 – 3.0`, default `1.4`).
  final double dispersion;

  /// Base inner Gaussian blur sigma (`0.0 – 20.0`, default `6.0`).
  final double blur;

  /// Dual-angle specular bevel rim intensity (`0.0 – 1.0`, default `0.55`).
  final double highlight;

  const LiquidGlassTuning({
    this.refraction = defaultRefraction,
    this.dispersion = defaultDispersion,
    this.blur = defaultBlur,
    this.highlight = defaultHighlight,
  });

  static const LiquidGlassTuning defaults = LiquidGlassTuning();

  /// Normalized multipliers relative to [defaults] so individual glass surfaces
  /// (dock, modal sheets, buttons, droplets) scale harmoniously with live tuning.
  double get refractionScale => (refraction / defaultRefraction).clamp(0.0, 2.0);
  double get dispersionScale => (dispersion / defaultDispersion).clamp(0.0, 2.2);
  double get blurScale => (blur / defaultBlur).clamp(0.0, 3.4);
  double get highlightScale => (highlight / defaultHighlight).clamp(0.0, 1.85);

  bool get isDefault =>
      (refraction - defaultRefraction).abs() < 0.05 &&
      (dispersion - defaultDispersion).abs() < 0.02 &&
      (blur - defaultBlur).abs() < 0.05 &&
      (highlight - defaultHighlight).abs() < 0.01;

  LiquidGlassTuning copyWith({
    double? refraction,
    double? dispersion,
    double? blur,
    double? highlight,
  }) {
    return LiquidGlassTuning(
      refraction:
          (refraction ?? this.refraction).clamp(minRefraction, maxRefraction),
      dispersion:
          (dispersion ?? this.dispersion).clamp(minDispersion, maxDispersion),
      blur: (blur ?? this.blur).clamp(minBlur, maxBlur),
      highlight:
          (highlight ?? this.highlight).clamp(minHighlight, maxHighlight),
    );
  }

  Map<String, double> toJson() => <String, double>{
        'refraction': refraction,
        'dispersion': dispersion,
        'blur': blur,
        'highlight': highlight,
      };

  factory LiquidGlassTuning.fromJson(Map<String, dynamic>? json) {
    if (json == null) return defaults;

    double readValue({
      required String key,
      required String legacyScaleKey,
      required double fallback,
      required double min,
      required double max,
    }) {
      final raw = json[key];
      if (raw is num && raw.isFinite) {
        return raw.toDouble().clamp(min, max);
      }
      final legacy = json[legacyScaleKey];
      if (legacy is num && legacy.isFinite) {
        return (legacy.toDouble() * fallback).clamp(min, max);
      }
      return fallback;
    }

    return LiquidGlassTuning(
      refraction: readValue(
        key: 'refraction',
        legacyScaleKey: 'refractionScale',
        fallback: defaultRefraction,
        min: minRefraction,
        max: maxRefraction,
      ),
      dispersion: readValue(
        key: 'dispersion',
        legacyScaleKey: 'dispersionScale',
        fallback: defaultDispersion,
        min: minDispersion,
        max: maxDispersion,
      ),
      blur: readValue(
        key: 'blur',
        legacyScaleKey: 'blurScale',
        fallback: defaultBlur,
        min: minBlur,
        max: maxBlur,
      ),
      highlight: readValue(
        key: 'highlight',
        legacyScaleKey: 'highlightScale',
        fallback: defaultHighlight,
        min: minHighlight,
        max: maxHighlight,
      ),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LiquidGlassTuning &&
          (other.refraction - refraction).abs() < 0.005 &&
          (other.dispersion - dispersion).abs() < 0.005 &&
          (other.blur - blur).abs() < 0.005 &&
          (other.highlight - highlight).abs() < 0.005;

  @override
  int get hashCode => Object.hash(
        refraction.toStringAsFixed(2),
        dispersion.toStringAsFixed(2),
        blur.toStringAsFixed(2),
        highlight.toStringAsFixed(2),
      );
}

/// Preloader, live-tuning coordinator, and Impeller uniform encoder for
/// `shaders/apple_liquid_glass.frag`.
class LiquidGlassShaderManager {
  LiquidGlassShaderManager._();

  static const String assetPath = 'shaders/apple_liquid_glass.frag';

  /// Impeller automatically populates float indices `0..1` (`uSize`) and
  /// sampler index `0` (`uTexture`). Dart custom uniforms MUST start at `2`.
  static const int firstCustomUniformIndex = 2;

  static ui.FragmentProgram? _program;
  static Future<ui.FragmentProgram?>? _loadingFuture;
  static bool _loadFailed = false;
  static LiquidGlassTuning _activeTuning = LiquidGlassTuning.defaults;

  /// Deterministic test override for `ui.ImageFilter.isShaderFilterSupported`.
  @visibleForTesting
  static bool? isShaderFilterSupportedOverride;

  /// Bumped whenever the compiled shader finishes loading OR Dev Options tuning
  /// sliders change, rebuilding active [LiquidGlassLens] widgets cleanly.
  static final ValueNotifier<int> revision = ValueNotifier<int>(0);

  static bool get isShaderSupported =>
      isShaderFilterSupportedOverride ?? ui.ImageFilter.isShaderFilterSupported;

  static ui.FragmentProgram? get program => _program;

  static bool get isReady => _program != null && isShaderSupported;

  static LiquidGlassTuning get activeTuning => _activeTuning;

  /// Synchronizes live tuning values and notifies active lenses immediately.
  static void syncTuning(LiquidGlassTuning tuning) {
    if (_activeTuning == tuning) return;
    _activeTuning = tuning;
    revision.value++;
  }

  /// Reads persisted tuning scalars from [prefs] (or static globals) without
  /// triggering spurious rebuilds if already synchronized.
  static void syncTuningFromPrefs([UserProfilePrefs? prefs]) {
    final map = prefs?.devLiquidGlassTuningMap ??
        UserProfilePrefs.activeDevLiquidGlassTuning;
    final parsed = LiquidGlassTuning.fromJson(map);
    if (_activeTuning != parsed) {
      _activeTuning = parsed;
    }
  }

  /// Returns `true` ONLY when `devRealLiquidGlassEnabled` is ON (and Liquid
  /// Glass / iOS visual mode is active). Always `false` when disabled, keeping
  /// zero GPU/CPU shader overhead.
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

  /// Preloads and caches `shaders/apple_liquid_glass.frag`.
  ///
  /// Called from `main()` before `runApp()` so frame 0 of every screen and
  /// modal bottom sheet already has the compiled `FragmentProgram` ready.
  static Future<ui.FragmentProgram?> preload() {
    if (_program != null) return Future<ui.FragmentProgram?>.value(_program);
    if (_loadFailed || !isShaderSupported) {
      return Future<ui.FragmentProgram?>.value(null);
    }
    return _loadingFuture ??= _loadInternal();
  }

  /// Alias for [preload].
  static Future<ui.FragmentProgram?> ensureLoaded() => preload();

  static Future<ui.FragmentProgram?> _loadInternal() async {
    try {
      final loaded = await ui.FragmentProgram.fromAsset(assetPath);
      _program = loaded;
      revision.value++;
      return loaded;
    } catch (_) {
      _loadFailed = true;
      return null;
    }
  }

  /// Single source of truth for writing custom shader uniforms into
  /// `shaders/apple_liquid_glass.frag`.
  ///
  /// STRICT CONTRACT: NEVER writes float indices `0` or `1` (auto-populated by
  /// Impeller with `uSize`). Starts strictly at index `2` (`uRadiusPx`) through
  /// index `12` (`uTintA`).
  static void writeUniforms({
    required void Function(int index, double value) setFloat,
    required double radiusPx,
    required double refractionHeightPx,
    required double refractionStrengthPx,
    required double dispersionPx,
    required double zoom,
    required double vibrancy,
    required double highlightIntensity,
    required Color tintColor,
  }) {
    setFloat(2, math.max(radiusPx, 0.0));
    setFloat(3, math.max(refractionHeightPx, 1.0));
    setFloat(4, math.max(refractionStrengthPx, 0.0));
    setFloat(5, math.max(dispersionPx, 0.0));
    setFloat(6, zoom.clamp(1.0, 1.12));
    setFloat(7, vibrancy.clamp(1.0, 1.25));
    setFloat(8, highlightIntensity.clamp(0.0, 1.0));
    setFloat(9, tintColor.r.clamp(0.0, 1.0));
    setFloat(10, tintColor.g.clamp(0.0, 1.0));
    setFloat(11, tintColor.b.clamp(0.0, 1.0));
    setFloat(12, tintColor.a.clamp(0.0, 0.85));
  }

  @visibleForTesting
  static void resetForTesting() {
    _program = null;
    _loadingFuture = null;
    _loadFailed = false;
    _activeTuning = LiquidGlassTuning.defaults;
    isShaderFilterSupportedOverride = null;
  }
}

/// Rock-solid, local-coordinate Apple Liquid Glass™ optical surface built on
/// standard Flutter `ClipRRect` + `BackdropFilter` with zero custom
/// `RenderProxyBox` or screen-space `uRect` hacks.
///
/// Uses `ui.ImageFilter.compose(outer: ImageFilter.shader, inner: blur(mirror))`
/// when `ui.ImageFilter.isShaderFilterSupported` and the preloaded
/// `FragmentProgram` are available, and falls back gracefully to
/// `TileMode.mirror` Gaussian blur + adaptive translucent tint otherwise.
class LiquidGlassLens extends StatelessWidget {
  final Widget child;
  final BorderRadius borderRadius;
  final EdgeInsetsGeometry? padding;
  final List<BoxShadow>? boxShadow;

  /// Curved optical bevel rim thickness inward from perimeter (logical dp).
  final double refractionHeight;

  /// Optical rim bend displacement (logical dp).
  final double refractionStrength;

  /// Ultra-subtle perimeter-only RGB chromatic dispersion (logical dp, capped `<= 3.0`).
  final double dispersion;

  /// Interior optical lens magnification (`1.0` static, `1.04–1.10` active droplet).
  final double zoom;

  /// Luminance-preserving saturation vibrancy (`1.08–1.18`).
  final double vibrancy;

  /// Dual-angle specular rim sheen strength (`0.0–1.0`).
  final double highlightIntensity;

  /// Inner `TileMode.mirror` Gaussian blur sigma composed beneath the shader.
  final double blurSigma;

  /// Fallback blur sigma when `ui.ImageFilter.isShaderFilterSupported` is `false`.
  final double fallbackBlurSigma;

  /// Optional adaptive translucent glass tint override.
  final Color? tintColor;

  /// Marks a sliding interactive droplet lens (caps effective blur so icons and
  /// labels underneath stay razor-sharp with zero ghosting).
  final bool isDropletLens;

  /// Optional switch to force blur-only fallback even if shader is ready.
  final bool enabled;

  const LiquidGlassLens({
    super.key,
    required this.child,
    this.borderRadius = const BorderRadius.all(Radius.circular(24)),
    this.padding,
    this.boxShadow,
    this.refractionHeight = 20.0,
    this.refractionStrength = 12.0,
    this.dispersion = 1.4,
    this.zoom = 1.0,
    this.vibrancy = 1.12,
    this.highlightIntensity = 0.55,
    this.blurSigma = 6.0,
    this.fallbackBlurSigma = 12.0,
    this.tintColor,
    this.isDropletLens = false,
    this.enabled = true,
  });

  double _resolvedCornerRadiusDp() {
    return math.max(
      math.max(borderRadius.topLeft.x, borderRadius.topRight.x),
      math.max(borderRadius.bottomLeft.x, borderRadius.bottomRight.x),
    );
  }

  ui.ImageFilter? _tryBuildShaderFilter({
    required double dpr,
    required LiquidGlassTuning tuning,
    required Color resolvedTint,
  }) {
    if (!enabled ||
        !LiquidGlassShaderManager.isShaderSupported ||
        LiquidGlassShaderManager.program == null) {
      return null;
    }

    try {
      final ui.FragmentProgram program = LiquidGlassShaderManager.program!;
      final ui.FragmentShader shader = program.fragmentShader();

      final double radiusPx = _resolvedCornerRadiusDp() * dpr;
      final double refHeightPx =
          refractionHeight.clamp(2.0, 32.0) * dpr;
      final double refStrengthDp =
          (refractionStrength * tuning.refractionScale).clamp(0.0, 24.0);
      final double maxDispDp = isDropletLens ? 2.5 : 3.0;
      final double dispDp =
          (dispersion * tuning.dispersionScale).clamp(0.0, maxDispDp);
      final double effHighlight =
          (highlightIntensity * tuning.highlightScale).clamp(0.0, 1.0);

      // Write strictly from float index 2..12; NEVER overwrite Impeller's
      // auto-populated uSize (indices 0..1).
      LiquidGlassShaderManager.writeUniforms(
        setFloat: shader.setFloat,
        radiusPx: radiusPx,
        refractionHeightPx: refHeightPx,
        refractionStrengthPx: refStrengthDp * dpr,
        dispersionPx: dispDp * dpr,
        zoom: zoom,
        vibrancy: vibrancy,
        highlightIntensity: effHighlight,
        tintColor: resolvedTint,
      );

      final double rawBlur = blurSigma * tuning.blurScale;
      final double effectiveBlur = isDropletLens
          ? rawBlur.clamp(0.2, 1.0)
          : rawBlur.clamp(0.2, 20.0);

      return ui.ImageFilter.compose(
        outer: ui.ImageFilter.shader(shader),
        inner: ui.ImageFilter.blur(
          sigmaX: effectiveBlur,
          sigmaY: effectiveBlur,
          tileMode: ui.TileMode.mirror,
        ),
      );
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final scopePrefs = AppProvidersScope.maybeOf(context)?.settings.prefs;
    LiquidGlassShaderManager.syncTuningFromPrefs(scopePrefs);

    if (enabled &&
        LiquidGlassShaderManager.isShaderSupported &&
        LiquidGlassShaderManager.program == null) {
      unawaited(LiquidGlassShaderManager.preload());
    }

    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final dpr = (MediaQuery.maybeDevicePixelRatioOf(context) ?? 1.0)
        .clamp(1.0, 4.5);

    final Color resolvedTint = tintColor ??
        (isDark
            ? const Color(0xFF141822).withValues(alpha: 0.14)
            : Colors.white.withValues(alpha: 0.26));

    return ValueListenableBuilder<int>(
      valueListenable: LiquidGlassShaderManager.revision,
      child: child,
      builder: (context, _, cachedChild) {
        final tuning = LiquidGlassShaderManager.activeTuning;
        final ui.ImageFilter? shaderFilter = _tryBuildShaderFilter(
          dpr: dpr,
          tuning: tuning,
          resolvedTint: resolvedTint,
        );

        final Widget glassClip;
        if (shaderFilter != null) {
          glassClip = ClipRRect(
            borderRadius: borderRadius,
            clipBehavior: Clip.antiAlias,
            child: BackdropFilter(
              filter: shaderFilter,
              child: Container(
                padding: padding,
                child: cachedChild,
              ),
            ),
          );
        } else {
          final double fbBlur = isDropletLens
              ? (fallbackBlurSigma * tuning.blurScale).clamp(0.2, 1.5)
              : (fallbackBlurSigma * tuning.blurScale).clamp(0.5, 20.0);
          final double fbAlpha = isDropletLens
              ? resolvedTint.a.clamp(0.06, 0.28)
              : math.max(resolvedTint.a, isDark ? 0.36 : 0.56);
          final double rimAlpha =
              (highlightIntensity * tuning.highlightScale * (isDark ? 0.30 : 0.50))
                  .clamp(0.0, 0.65);

          glassClip = ClipRRect(
            borderRadius: borderRadius,
            clipBehavior: Clip.antiAlias,
            child: BackdropFilter(
              filter: ui.ImageFilter.blur(
                sigmaX: fbBlur,
                sigmaY: fbBlur,
                tileMode: ui.TileMode.mirror,
              ),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: resolvedTint.withValues(alpha: fbAlpha),
                  borderRadius: borderRadius,
                  border: Border.all(
                    color: Colors.white.withValues(alpha: rimAlpha),
                    width: 1.0,
                  ),
                ),
                child: padding != null
                    ? Padding(padding: padding!, child: cachedChild)
                    : cachedChild,
              ),
            ),
          );
        }

        if (boxShadow == null || boxShadow!.isEmpty) {
          return glassClip;
        }

        // Paint shadows strictly outside the translucent rounded clip so they
        // never darken or muddy the refracted backdrop interior.
        final outerShadows = boxShadow!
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

        return DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: borderRadius,
            boxShadow: outerShadows,
          ),
          child: glassClip,
        );
      },
    );
  }
}

/// Interactive floating Liquid Glass button inspired by Kyant0's
/// `LiquidButton.kt` (local-space optical lens + tactile spring press).
class LiquidGlassButton extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final BorderRadius borderRadius;
  final EdgeInsetsGeometry? padding;
  final Color? tintColor;
  final double refractionHeight;
  final double refractionStrength;
  final double dispersion;
  final double blurSigma;
  final List<BoxShadow>? boxShadow;

  const LiquidGlassButton({
    super.key,
    required this.child,
    this.onTap,
    this.borderRadius = const BorderRadius.all(Radius.circular(999)),
    this.padding,
    this.tintColor,
    this.refractionHeight = 12.0,
    this.refractionStrength = 10.0,
    this.dispersion = 1.1,
    this.blurSigma = 5.5,
    this.boxShadow,
  });

  @override
  State<LiquidGlassButton> createState() => _LiquidGlassButtonState();
}

class _LiquidGlassButtonState extends State<LiquidGlassButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pressCtrl;
  Offset _dragOffset = Offset.zero;

  @override
  void initState() {
    super.initState();
    _pressCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 150),
      reverseDuration: const Duration(milliseconds: 240),
    );
  }

  @override
  void dispose() {
    _pressCtrl.dispose();
    super.dispose();
  }

  double _tanh(double x) {
    final e2x = math.exp(2.0 * x.clamp(-6.0, 6.0));
    return (e2x - 1.0) / (e2x + 1.0);
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onTap,
      onTapDown: (_) => _pressCtrl.animateTo(1.0, curve: Curves.easeOutCubic),
      onTapUp: (_) {
        _dragOffset = Offset.zero;
        _pressCtrl.animateBack(0.0, curve: Curves.easeOutBack);
      },
      onTapCancel: () {
        _dragOffset = Offset.zero;
        _pressCtrl.animateBack(0.0, curve: Curves.easeOutCubic);
      },
      onPanUpdate: (details) {
        setState(() {
          _dragOffset += details.delta;
        });
      },
      onPanEnd: (_) {
        setState(() => _dragOffset = Offset.zero);
        _pressCtrl.animateBack(0.0, curve: Curves.easeOutBack);
      },
      onPanCancel: () {
        setState(() => _dragOffset = Offset.zero);
        _pressCtrl.animateBack(0.0, curve: Curves.easeOutCubic);
      },
      child: AnimatedBuilder(
        animation: _pressCtrl,
        builder: (context, child) {
          final p = _pressCtrl.value.clamp(0.0, 1.0);
          final tx = 4.0 * _tanh(_dragOffset.dx * 0.04);
          final ty = 4.0 * _tanh(_dragOffset.dy * 0.04);
          final scale = 1.0 + 0.05 * p;
          return Transform(
            alignment: Alignment.center,
            transform: Matrix4.identity()
              ..translateByDouble(tx, ty, 0.0, 1.0)
              ..scaleByDouble(scale, scale, 1.0, 1.0),
            child: LiquidGlassLens(
              borderRadius: widget.borderRadius,
              padding: widget.padding,
              tintColor: widget.tintColor,
              refractionHeight: widget.refractionHeight * (1.0 + 0.15 * p),
              refractionStrength: widget.refractionStrength * (1.0 + 0.25 * p),
              dispersion: widget.dispersion * (1.0 + 0.25 * p),
              zoom: 1.0 + 0.04 * p,
              vibrancy: 1.12,
              blurSigma: widget.blurSigma,
              highlightIntensity: 0.55 + 0.18 * p,
              boxShadow: widget.boxShadow,
              child: child!,
            ),
          );
        },
        child: widget.child,
      ),
    );
  }
}

/// Interactive Liquid Glass toggle switch inspired by Kyant0's `LiquidToggle.kt`.
///
/// When `devRealLiquidGlassEnabled` is `false`, renders a standard
/// `Switch.adaptive` with zero shader overhead. When enabled, pressing or
/// dragging expands the glass pill thumb smoothly with fluid spring-stretch
/// physics and subtle rim refraction without clipping.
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
    const sxSpring = SpringDescription(mass: 1.0, stiffness: 250.0, damping: 19.0);
    const sySpring = SpringDescription(mass: 1.0, stiffness: 250.0, damping: 22.1);
    _scaleXCtrl.animateWith(
      SpringSimulation(sxSpring, _scaleXCtrl.value, 1.24, 0.0),
    );
    _scaleYCtrl.animateWith(
      SpringSimulation(sySpring, _scaleYCtrl.value, 1.18, 0.0),
    );
  }

  void _release() {
    _pressCtrl.animateBack(0.0, curve: Curves.easeOutCubic);
    const sxSpring = SpringDescription(mass: 1.0, stiffness: 250.0, damping: 19.0);
    const sySpring = SpringDescription(mass: 1.0, stiffness: 250.0, damping: 22.1);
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
    if (!LiquidGlassShaderManager.isRealGlassActive(effectivePrefs)) {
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
            final double sx = (_scaleXCtrl.value / (1.0 - velBias)).clamp(0.88, 1.40);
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
                      child: LiquidGlassLens(
                        borderRadius: BorderRadius.circular(999),
                        isDropletLens: true,
                        refractionHeight: 6.0 + 3.0 * p,
                        refractionStrength: 6.0 + 9.0 * p,
                        dispersion: 0.4 + 1.1 * p,
                        zoom: 1.0 + 0.08 * p,
                        vibrancy: 1.12,
                        blurSigma: 0.35,
                        fallbackBlurSigma: 0.5,
                        tintColor: Colors.white.withValues(
                          alpha: (ui.lerpDouble(0.82, 0.12, p)! *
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

/// Interactive Liquid Glass slider inspired by Kyant0's `LiquidSlider.kt`.
///
/// When `devRealLiquidGlassEnabled` is `false`, renders a standard Material
/// `Slider`. When enabled, dragging expands the refractive glass pill thumb
/// with spring-stretch physics and subtle perimeter refraction over the track.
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
    const sxSpring = SpringDescription(mass: 1.0, stiffness: 250.0, damping: 19.0);
    const sySpring = SpringDescription(mass: 1.0, stiffness: 250.0, damping: 22.1);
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
    const sxSpring = SpringDescription(mass: 1.0, stiffness: 250.0, damping: 19.0);
    const sySpring = SpringDescription(mass: 1.0, stiffness: 250.0, damping: 22.1);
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
    if (!LiquidGlassShaderManager.isRealGlassActive(effectivePrefs)) {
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
                        child: LiquidGlassLens(
                          borderRadius: BorderRadius.circular(999),
                          isDropletLens: true,
                          refractionHeight: 6.0 + 3.0 * p,
                          refractionStrength: 6.0 + 10.0 * p,
                          dispersion: 0.4 + 1.2 * p,
                          zoom: 1.0 + 0.08 * p,
                          vibrancy: 1.12,
                          blurSigma: 0.35,
                          fallbackBlurSigma: 0.5,
                          tintColor: Colors.white.withValues(
                            alpha: ui.lerpDouble(0.82, 0.12, p)!,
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
