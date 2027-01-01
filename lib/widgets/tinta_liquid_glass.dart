import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:liquid_glass_renderer/liquid_glass_renderer.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart' as lgw;

import '../providers/app_providers.dart';
import '../services/token_storage_service.dart';
import '../theme/oled_theme.dart';
import '../utils/platform_support.dart';
import 'native_ios_glass.dart';
import 'real_liquid_glass.dart';

export 'package:liquid_glass_renderer/liquid_glass_renderer.dart'
    show
        FakeGlass,
        LiquidGlass,
        LiquidGlassAppearance,
        LiquidGlassCapture,
        LiquidGlassLayer,
        LiquidGlassSettings,
        LiquidOval,
        LiquidRoundedRectangle,
        LiquidRoundedSuperellipse,
        LiquidShape,
        LiquidStretch;

/// Global [RouteObserver] registered on [MaterialApp.navigatorObservers] so
/// routes can pause background snow tickers on push and force backdrop glass
/// shaders/tickers to rebind immediately when returning via `didPopNext`, while
/// also pausing snow whenever any [PopupRoute] (dialog / modal bottom sheet)
/// is active above the current page.
class TintaRouteObserver extends RouteObserver<ModalRoute<void>> {
  final Set<Route<dynamic>> _activePopupRoutes = <Route<dynamic>>{};

  void _syncPopupState() {
    TintaLiquidGlassManager.setRouteModalActive(_activePopupRoutes.isNotEmpty);
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPush(route, previousRoute);
    if (route is PopupRoute) {
      _activePopupRoutes.add(route);
      _syncPopupState();
    }
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPop(route, previousRoute);
    if (_activePopupRoutes.remove(route)) {
      _syncPopupState();
    }
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didRemove(route, previousRoute);
    if (_activePopupRoutes.remove(route)) {
      _syncPopupState();
    }
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    super.didReplace(newRoute: newRoute, oldRoute: oldRoute);
    bool changed = false;
    if (oldRoute != null && _activePopupRoutes.remove(oldRoute)) {
      changed = true;
    }
    if (newRoute is PopupRoute && _activePopupRoutes.add(newRoute)) {
      changed = true;
    }
    if (changed) {
      _syncPopupState();
    }
  }

  @visibleForTesting
  void resetForTesting() {
    _activePopupRoutes.clear();
    _syncPopupState();
  }
}

/// Global [RouteObserver] instance attached to [MaterialApp].
final TintaRouteObserver appRouteObserver = TintaRouteObserver();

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
    final balancedGpu = RealLiquidGlassTheme.isBalancedGpuTier;
    final double refH =
        (refractionHeightOverride ?? (refraction * 1.15)).clamp(0.0, 34.0);
    final double refAmount = (refractionAmountOverride ??
            (refraction * (isDroplet ? 3.2 : 2.75)))
        .clamp(0.0, 88.0);
    final double effDispersion = (dispersionOverride ??
            (chromaticAberration * 1.35))
        .clamp(minChromaticAberration, maxChromaticAberration);
    final double rawFrost = frostOverride != null
        ? (frostOverride * blurScale)
        : blur;
    final double maxBalancedFrost = isDroplet ? 0.0 : 3.0;
    final double effFrost = balancedGpu
        ? rawFrost.clamp(0.0, maxBalancedFrost)
        : (isDroplet
            ? rawFrost.clamp(0.0, 2.2)
            : rawFrost.clamp(minBlur, maxBlur));
    final double effHighlight =
        (highlightOverride ?? lightIntensity).clamp(0.0, 1.0);

    return LiquidGlassSettings(
      refractionHeight: refH,
      refractionAmount: refAmount,
      refractionFitsShape: true,
      frost: effFrost,
      dispersion: effDispersion,
      highlight: effHighlight,
      contourStrength: isDark ? 0.82 : 0.54,
      contourDirectionality: isDark ? 0.96 : 0.82,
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

  /// Tracks whether the app is actively resumed in the foreground (`true`) or
  /// transitioning through `inactive` / `hidden` / `paused` / `detached`
  /// (`false`) so heavy shaders, snow tickers, and backdrop repaints pause
  /// immediately for smooth 120fps Android app-exit animations.
  static final ValueNotifier<bool> appForeground = ValueNotifier<bool>(true);

  static bool _predictiveBackActive = false;
  static int _horizontalSwipeCount = 0;
  static int _modalOverlayCount = 0;
  static bool _routeModalActive = false;
  static int _modalTransitionCount = 0;
  static int _backdropMotionCount = 0;

  static bool _isAppForeground = true;
  static bool _isHorizontalSwipeActive = false;
  static bool _isModalOverlayOpen = false;
  static bool _isBackgroundEffectsPaused = false;
  static bool _isLiveBackdropSuspended = false;
  static bool _deferredFlushScheduled = false;

  static final ValueNotifier<bool> horizontalSwipeActive =
      ValueNotifier<bool>(false);
  static final ValueNotifier<bool> modalOverlayOpen =
      ValueNotifier<bool>(false);
  static final ValueNotifier<bool> backgroundEffectsPaused =
      ValueNotifier<bool>(false);
  static final ValueNotifier<bool> suspendLiveBackdrop =
      ValueNotifier<bool>(false);
  static final ValueNotifier<int> glassRebindRevision = ValueNotifier<int>(0);
  static final ValueNotifier<bool> backdropMotionActive =
      ValueNotifier<bool>(false);

  static final Listenable opticalBackdropListenable = Listenable.merge(
    <Listenable>[suspendLiveBackdrop, glassRebindRevision],
  );
  static final Listenable glassBoxListenable = Listenable.merge(
    <Listenable>[revision, suspendLiveBackdrop, glassRebindRevision],
  );

  static bool get isAppForeground => _isAppForeground;
  static bool get isPredictiveBackActive => _predictiveBackActive;
  static bool get isHorizontalSwipeActive => _isHorizontalSwipeActive;
  static bool get isModalOverlayOpen => _isModalOverlayOpen;
  static bool get isBackgroundEffectsPaused => _isBackgroundEffectsPaused;
  static bool get isLiveBackdropSuspended => _isLiveBackdropSuspended;
  static bool get isBackdropMotionActive => _backdropMotionCount > 0;

  static void _flushSuspensionNotifiers() {
    _deferredFlushScheduled = false;
    if (appForeground.value != _isAppForeground) {
      appForeground.value = _isAppForeground;
    }
    if (horizontalSwipeActive.value != _isHorizontalSwipeActive) {
      horizontalSwipeActive.value = _isHorizontalSwipeActive;
    }
    if (modalOverlayOpen.value != _isModalOverlayOpen) {
      modalOverlayOpen.value = _isModalOverlayOpen;
    }
    if (backgroundEffectsPaused.value != _isBackgroundEffectsPaused) {
      backgroundEffectsPaused.value = _isBackgroundEffectsPaused;
    }
    if (suspendLiveBackdrop.value != _isLiveBackdropSuspended) {
      suspendLiveBackdrop.value = _isLiveBackdropSuspended;
    }
  }

  static void _recomputeSuspensionStates() {
    final swipe = _horizontalSwipeCount > 0;
    final modalOpen = _modalOverlayCount > 0 || _routeModalActive;
    final modalTransition = _modalTransitionCount > 0;
    final fg = _isAppForeground;

    _isHorizontalSwipeActive = swipe;
    _isModalOverlayOpen = modalOpen;
    _isBackgroundEffectsPaused = !fg || _predictiveBackActive || swipe || modalOpen;
    _isLiveBackdropSuspended =
        !fg || _predictiveBackActive || swipe || modalTransition;

    final bool isLockedPhase = SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks;
    if (isLockedPhase) {
      if (!_deferredFlushScheduled) {
        _deferredFlushScheduled = true;
        SchedulerBinding.instance.addPostFrameCallback((_) {
          _flushSuspensionNotifiers();
        });
      }
      return;
    }
    _flushSuspensionNotifiers();
  }

  static void setAppForeground(bool isForeground) {
    if (isForeground) {
      _predictiveBackActive = false;
    }
    _isAppForeground = isForeground;
    _recomputeSuspensionStates();
  }

  static void setPredictiveBackActive(bool active) {
    if (_predictiveBackActive == active) return;
    _predictiveBackActive = active;
    _recomputeSuspensionStates();
  }

  static void beginHorizontalSwipe() {
    _horizontalSwipeCount++;
    _recomputeSuspensionStates();
  }

  static void endHorizontalSwipe() {
    if (_horizontalSwipeCount > 0) {
      _horizontalSwipeCount--;
    }
    _recomputeSuspensionStates();
  }

  static void pushModalOverlay() {
    _modalOverlayCount++;
    _recomputeSuspensionStates();
  }

  static void popModalOverlay() {
    if (_modalOverlayCount > 0) {
      _modalOverlayCount--;
    }
    _recomputeSuspensionStates();
  }

  static void setRouteModalActive(bool active) {
    if (_routeModalActive == active) return;
    _routeModalActive = active;
    _recomputeSuspensionStates();
  }

  static void _notifyBackdropMotion() {
    final active = _backdropMotionCount > 0;
    if (backdropMotionActive.value == active) return;
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        final nowActive = _backdropMotionCount > 0;
        if (backdropMotionActive.value != nowActive) {
          backdropMotionActive.value = nowActive;
        }
      });
      return;
    }
    backdropMotionActive.value = active;
  }

  static void beginBackdropMotion() {
    _backdropMotionCount++;
    _notifyBackdropMotion();
  }

  static void endBackdropMotion() {
    if (_backdropMotionCount > 0) {
      _backdropMotionCount--;
    }
    _notifyBackdropMotion();
  }

  /// Bumps shader/backdrop revision counters outside frame-build so layers
  /// cleanly rebind after route pops, theme toggles, or lifecycle resumes.
  static void markBackdropDirty() {
    if (!_isAppForeground) return;
    void bump() {
      revision.value++;
      glassRebindRevision.value++;
    }

    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (_isAppForeground) {
          bump();
        }
      });
      return;
    }
    bump();
  }

  /// Forces immediate recovery of glass backdrop bindings and background
  /// suspension state when returning from pushed routes or app backgrounding.
  static void forceGlassRebindAndResume() {
    _predictiveBackActive = false;
    _horizontalSwipeCount = 0;
    _isAppForeground = true;
    _recomputeSuspensionStates();
    markBackdropDirty();
  }

  static void beginModalTransition() {
    _modalTransitionCount++;
    _recomputeSuspensionStates();
  }

  static void endModalTransition() {
    if (_modalTransitionCount > 0) {
      _modalTransitionCount--;
    }
    _recomputeSuspensionStates();
  }

  static bool get isShaderSupported =>
      isShaderFilterSupportedOverride ?? ui.ImageFilter.isShaderFilterSupported;

  static LiquidGlassTuning get activeTuning => _activeTuning;

  static void syncTuning(LiquidGlassTuning tuning) {
    if (_activeTuning == tuning) return;
    _activeTuning = tuning;
    if (appForeground.value) {
      revision.value++;
    }
  }

  static void syncTuningFromPrefs([UserProfilePrefs? prefs]) {
    final map = prefs?.devLiquidGlassTuningMap ??
        UserProfilePrefs.activeDevLiquidGlassTuning;
    final parsed = LiquidGlassTuning.fromJson(map);
    if (_activeTuning != parsed) {
      _activeTuning = parsed;
      if (appForeground.value) {
        revision.value++;
      }
    }
  }

  /// Returns `true` ONLY when `devRealLiquidGlassEnabled` is ON (and Liquid
  /// Glass / iOS visual mode is active). Always `false` when disabled, keeping
  /// zero shader overhead.
  static bool isRealGlassActive([UserProfilePrefs? prefs]) {
    if (isIOSPlatform) return false;
    final devEnabled = prefs?.devRealLiquidGlassEnabled ??
        UserProfilePrefs.activeDevRealLiquidGlassEnabled;
    if (!devEnabled) return false;
    if (prefs != null) {
      return prefs.effectiveForPlatform().liquidGlassEnabled;
    }
    return UserProfilePrefs.activeLiquidGlassEnabled;
  }

  /// Precaches `liquid_glass_renderer`'s GPU shaders safely before `runApp()`.
  static Future<void> precache() async {
    if (isIOSPlatform || _precached || !isShaderSupported) return;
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
    _isAppForeground = true;
    _predictiveBackActive = false;
    _horizontalSwipeCount = 0;
    _modalOverlayCount = 0;
    _routeModalActive = false;
    _modalTransitionCount = 0;
    _backdropMotionCount = 0;
    _isHorizontalSwipeActive = false;
    _isModalOverlayOpen = false;
    _isBackgroundEffectsPaused = false;
    _isLiveBackdropSuspended = false;
    _deferredFlushScheduled = false;
    appRouteObserver.resetForTesting();
    _flushSuspensionNotifiers();
    _notifyBackdropMotion();
    glassRebindRevision.value = 0;
    // ignore: invalid_use_of_visible_for_testing_member
    RealLiquidGlassTheme.resetPerformanceTierForTesting();
  }
}

final Map<double, ui.ImageFilter> _opticalBlurFilterCache =
    <double, ui.ImageFilter>{};

/// Builds an optical glass [ui.ImageFilter] combining Gaussian frosted blur
/// (`TileMode.mirror` to preserve edge color bleed without dark halo seams)
/// with subtle center-anchored lens magnification distortion.
ui.ImageFilter buildOpticalGlassImageFilter({
  required double blurSigma,
  double zoomFactor = 1.032,
  Offset? focalCenter,
}) {
  final balancedGpu = RealLiquidGlassTheme.isBalancedGpuTier;
  final maxSigma = balancedGpu ? 7.0 : 28.0;
  final sigma =
      (blurSigma.clamp(0.0, maxSigma) * 100.0).roundToDouble() / 100.0;
  if (_opticalBlurFilterCache.length > 32) {
    _opticalBlurFilterCache.clear();
  }
  final blur = _opticalBlurFilterCache.putIfAbsent(
    sigma,
    () => ui.ImageFilter.blur(
      sigmaX: sigma,
      sigmaY: sigma,
      tileMode: ui.TileMode.mirror,
    ),
  );
  if (balancedGpu || sigma <= 0.25 || zoomFactor <= 1.001 || focalCenter == null) {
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

/// Isolates floating top-level glass chrome inside a composited repaint boundary
/// so static frames skip redundant backdrop shader invalidation and capture.
class StaticFrameBackdropBoundary extends SingleChildRenderObjectWidget {
  final bool enabled;

  const StaticFrameBackdropBoundary({
    super.key,
    this.enabled = true,
    required super.child,
  });

  @override
  RenderObject createRenderObject(BuildContext context) =>
      RenderStaticFrameBackdropBoundary(enabled: enabled);

  @override
  void updateRenderObject(
    BuildContext context,
    RenderStaticFrameBackdropBoundary renderObject,
  ) {
    renderObject.enabled = enabled;
  }
}

class RenderStaticFrameBackdropBoundary extends RenderProxyBox {
  RenderStaticFrameBackdropBoundary({required bool enabled})
      : _enabled = enabled;

  bool _enabled;
  bool get enabled => _enabled;
  set enabled(bool value) {
    if (_enabled == value) return;
    _enabled = value;
    markNeedsCompositingBitsUpdate();
  }

  @override
  bool get isRepaintBoundary => _enabled;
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
    if (isIOSPlatform || blurSigma <= 0.01) {
      return child;
    }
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
  final double? bottomCornerRadius;
  final Color? tintColor;
  final double tintOpacity;
  final bool isInteractive;
  final bool isCapsule;
  final bool isDark;
  final bool isOled;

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
    this.bottomCornerRadius,
    this.tintColor,
    this.tintOpacity = 0.18,
    this.isInteractive = false,
    this.isCapsule = false,
    this.isDark = true,
    this.isOled = false,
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
        'bottomCornerRadius': widget.bottomCornerRadius,
        'tintColor': widget.tintColor?.toARGB32(),
        'tintOpacity': widget.tintOpacity,
        'isInteractive': widget.isInteractive,
        'isCapsule': widget.isCapsule,
        'isDark': widget.isDark,
        'isOled': widget.isOled,
      };

  @override
  void didUpdateWidget(covariant NativeIosLiquidGlassSurface oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.borderRadius != widget.borderRadius ||
        oldWidget.bottomCornerRadius != widget.bottomCornerRadius ||
        oldWidget.tintColor != widget.tintColor ||
        oldWidget.tintOpacity != widget.tintOpacity ||
        oldWidget.isInteractive != widget.isInteractive ||
        oldWidget.isCapsule != widget.isCapsule ||
        oldWidget.isDark != widget.isDark ||
        oldWidget.isOled != widget.isOled) {
      _channel?.invokeMethod<void>('update', _buildParams()).catchError((_) {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final fallbackTint = (widget.isOled && widget.isDark)
        ? (widget.tintColor != null
            ? Color.alphaBlend(
                widget.tintColor!.withValues(alpha: 0.10),
                const Color(0xCC060708),
              )
            : const Color(0xCC060708))
        : (widget.tintColor ?? (widget.isDark ? Colors.white : Colors.black))
            .withValues(alpha: widget.isDark ? 0.08 : 0.05);
    final placeholder = DecoratedBox(
      decoration: BoxDecoration(
        color: fallbackTint,
        borderRadius: widget.isCapsule
            ? BorderRadius.circular(999)
            : widget.borderRadius,
      ),
      child: const SizedBox.expand(),
    );
    return IgnorePointer(
      child: NativeIosPlatformViewGuard(
        placeholder: placeholder,
        child: UiKitView(
          viewType: 'tinta/native_liquid_glass',
          hitTestBehavior: PlatformViewHitTestBehavior.transparent,
          creationParams: _buildParams(),
          creationParamsCodec: const StandardMessageCodec(),
          onPlatformViewCreated: (int id) {
            final ch = MethodChannel('tinta/native_liquid_glass_$id');
            _channel = ch;
            ch.invokeMethod<void>('update', _buildParams()).catchError((_) {});
          },
        ),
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

    if (isIOSPlatform) {
      final isOled = OledTheme.isPureOledTheme(theme);
      final accentTint = tintColor ?? theme.colorScheme.primary;
      if (enabled && NativeIosLiquidGlassSurface.shouldUseNativeView) {
        final nativeGlass = Stack(
          fit: StackFit.passthrough,
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(
              child: NativeIosLiquidGlassSurface(
                borderRadius: borderRadius,
                tintColor: accentTint,
                tintOpacity: isDroplet ? 0.12 : 0.16,
                isInteractive: enableStretch,
                isCapsule: cornerR >= 900,
                isDark: isDark,
                isOled: isOled,
              ),
            ),
            paddedChild,
          ],
        );
        return boxShadow != null && boxShadow!.isNotEmpty
            ? DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: borderRadius,
                  boxShadow: boxShadow,
                ),
                child: nativeGlass,
              )
            : nativeGlass;
      }
      return DecoratedBox(
        decoration: BoxDecoration(
          color: tintColor ??
              (isDark
                  ? (isOled
                      ? const Color(0xE6080A0A)
                      : Colors.white.withValues(alpha: 0.08))
                  : Colors.white.withValues(alpha: 0.72)),
          borderRadius: borderRadius,
          border: Border.all(
            color: (isDark ? Colors.white : Colors.black)
                .withValues(alpha: isDark ? (isOled ? 0.12 : 0.16) : 0.10),
          ),
        ),
        child: paddedChild,
      );
    }

    return ListenableBuilder(
      listenable: TintaLiquidGlassManager.glassBoxListenable,
      child: paddedChild,
      builder: (context, cachedChild) {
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

        final bool useFake = !enabled ||
            !TintaLiquidGlassManager.isShaderSupported ||
            TintaLiquidGlassManager.isLiveBackdropSuspended;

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
          final rebindRev = TintaLiquidGlassManager.glassRebindRevision.value;
          glassWidget = LiquidGlassCapture(
            child: StaticFrameBackdropBoundary(
              child: LiquidGlass.withOwnLayer(
                key: ValueKey<int>(rebindRev),
                shape: shape,
                settings: settings,
                appearance: appearance,
                shadows: boxShadow ?? const <BoxShadow>[],
                child: cachedChild!,
              ),
            ),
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
    if (TintaLiquidGlassManager.isRealGlassActive()) {
      final brightness = Theme.of(context).brightness;
      return ValueListenableBuilder<int>(
        valueListenable: TintaLiquidGlassManager.revision,
        builder: (context, _, __) {
          return StaticFrameBackdropBoundary(
            child: lgw.GlassButton.custom(
              onTap: onTap == null
                  ? () {}
                  : () {
                      HapticFeedback.lightImpact();
                      onTap!();
                    },
              enabled: onTap != null,
              useOwnLayer: true,
              quality: lgw.GlassQuality.standard,
            stretch: RealLiquidGlassTheme.buttonStretch,
            interactionScale: RealLiquidGlassTheme.buttonInteractionScale,
            shape: lgw.LiquidRoundedSuperellipse(
              borderRadius: borderRadius.topLeft.x,
            ),
            settings: RealLiquidGlassTheme.trackSettings(
              brightness: brightness,
              tintColor: tintColor,
              blurOverride: blurSigma,
            ),
              child: Padding(
                padding: padding ?? EdgeInsets.zero,
                child: child,
              ),
            ),
          );
        },
      );
    }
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

/// Interactive Liquid Glass toggle switch powered by `liquid_glass_widgets`
/// (`GlassSwitch`) when Developer Options' "Real Liquid Glass" is enabled.
///
/// Renders standard `Switch.adaptive` (or `TintaIosSwitch` on iOS) when
/// `devRealLiquidGlassEnabled` is `false` (100% untouched default behavior).
class LiquidGlassToggle extends StatelessWidget {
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

  static const double _trackW = 60.0;
  static const double _trackH = 30.0;

  @override
  Widget build(BuildContext context) {
    final effectivePrefs =
        prefs ?? AppProvidersScope.maybeOf(context)?.settings.prefs;
    if (isIOSPlatform) {
      return NativeIosGlassSwitch(
        value: value,
        onChanged: onChanged,
        activeColor: activeColor,
      );
    }
    if (!TintaLiquidGlassManager.isRealGlassActive(effectivePrefs)) {
      return Switch.adaptive(
        value: value,
        onChanged: onChanged,
        activeTrackColor: activeColor,
      );
    }

    final brightness = Theme.of(context).brightness;
    final isDark = brightness == Brightness.dark;
    final accent = activeColor ??
        (isDark ? const Color(0xFF30D158) : const Color(0xFF34C759));
    final inactiveTrack = isDark
        ? const Color(0xFF787880).withValues(alpha: 0.36)
        : const Color(0xFF787878).withValues(alpha: 0.22);

    return ValueListenableBuilder<int>(
      valueListenable: TintaLiquidGlassManager.revision,
      builder: (context, _, __) {
        return lgw.GlassSwitch(
          value: value,
          onChanged: onChanged,
          activeColor: accent,
          inactiveColor: inactiveTrack,
          width: _trackW,
          height: _trackH,
          useOwnLayer: true,
          quality: RealLiquidGlassTheme.resolveQuality(),
          settings: RealLiquidGlassTheme.indicatorSettings(
            brightness: brightness,
          ),
        );
      },
    );
  }
}

/// Interactive Liquid Glass slider powered by `liquid_glass_widgets`
/// (`GlassSlider`) when Developer Options' "Real Liquid Glass" is enabled.
///
/// Renders standard Material `Slider` when `devRealLiquidGlassEnabled` is
/// `false`.
class LiquidGlassSlider extends StatelessWidget {
  final Key? sliderKey;
  final double value;
  final double min;
  final double max;
  final int? divisions;
  final String? label;
  final ValueChanged<double>? onChanged;
  final ValueChanged<double>? onChangeEnd;
  final UserProfilePrefs? prefs;
  final Color? activeColor;

  const LiquidGlassSlider({
    super.key,
    this.sliderKey,
    required this.value,
    this.min = 0.0,
    this.max = 1.0,
    this.divisions,
    this.label,
    required this.onChanged,
    this.onChangeEnd,
    this.prefs,
    this.activeColor,
  });

  @override
  Widget build(BuildContext context) {
    final effectivePrefs =
        prefs ?? AppProvidersScope.maybeOf(context)?.settings.prefs;
    if (isIOSPlatform) {
      return NativeIosGlassSlider(
        sliderKey: sliderKey,
        value: value,
        min: min,
        max: max,
        divisions: divisions,
        onChanged: onChanged,
        onChangeEnd: onChangeEnd,
        activeColor: activeColor,
      );
    }
    if (!TintaLiquidGlassManager.isRealGlassActive(effectivePrefs)) {
      return Slider(
        key: sliderKey,
        value: value.clamp(min, max),
        min: min,
        max: max,
        divisions: divisions,
        label: label,
        activeColor: activeColor,
        onChanged: onChanged,
        onChangeEnd: onChangeEnd,
      );
    }

    final scheme = Theme.of(context).colorScheme;
    final brightness = Theme.of(context).brightness;
    final isDark = brightness == Brightness.dark;
    final accent = activeColor ?? scheme.primary;
    final trackBg = isDark
        ? const Color(0xFF787880).withValues(alpha: 0.36)
        : const Color(0xFF787878).withValues(alpha: 0.22);

    return ValueListenableBuilder<int>(
      valueListenable: TintaLiquidGlassManager.revision,
      builder: (context, _, __) {
        return lgw.GlassSlider(
          key: sliderKey,
          value: value.clamp(min, max),
          min: min,
          max: max,
          divisions: divisions,
          activeColor: accent,
          inactiveColor: trackBg,
          onChanged: onChanged,
          onChangeEnd: onChangeEnd,
          useOwnLayer: true,
          quality: RealLiquidGlassTheme.resolveQuality(),
          settings: RealLiquidGlassTheme.indicatorSettings(
            brightness: brightness,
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
    const spring = SpringDescription(mass: 1.0, stiffness: 380.0, damping: 26.0);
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
                HapticFeedback.lightImpact();
                widget.onChanged!(!widget.value);
              },
        onTapDown: !enabled
            ? null
            : (_) => _pressCtrl.animateTo(1.0, curve: Curves.easeOutCubic),
        onTapUp: !enabled
            ? null
            : (_) => _pressCtrl.animateBack(
                  0.0,
                  curve: const Cubic(0.22, 1.04, 0.36, 1.0),
                ),
        onTapCancel: !enabled
            ? null
            : () => _pressCtrl.animateBack(
                  0.0,
                  curve: const Cubic(0.22, 1.04, 0.36, 1.0),
                ),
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
                _pressCtrl.animateBack(
                  0.0,
                  curve: const Cubic(0.22, 1.04, 0.36, 1.0),
                );
                if (nextVal != widget.value) {
                  HapticFeedback.lightImpact();
                  widget.onChanged!(nextVal);
                } else {
                  _animatePos(widget.value ? 1.0 : 0.0);
                }
              },
        onHorizontalDragCancel: !enabled
            ? null
            : () {
                _isDragging = false;
                _pressCtrl.animateBack(
                  0.0,
                  curve: const Cubic(0.22, 1.04, 0.36, 1.0),
                );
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
      trailingSwitch = LiquidGlassToggle(
        value: value,
        onChanged: onChanged,
        prefs: effectivePrefs,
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
