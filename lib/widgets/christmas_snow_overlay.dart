import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../services/token_storage_service.dart';

/// Tracks visible [SnowAccumulatingCard] surfaces inside a [ChristmasSnowOverlay]
/// and drives dual-layer parallax snowfall, scroll-velocity wind response,
/// gentle popup-scrim slowdown, and hit-based organic card snow accumulation
/// without triggering widget tree rebuilds during 60/120fps frames.
class SnowAccumulationController {
  static const int defaultBinCount = 16;

  final Map<Object, SnowTargetSurface> _targets = <Object, SnowTargetSurface>{};
  final List<SnowflakeParticle> particles;
  final Random _rng;
  final ValueNotifier<int> frameNotifier = ValueNotifier<int>(0);

  Size _viewportSize = Size.zero;
  int _tickCounter = 0;

  /// Speed multiplier (`1.0` normal, smoothly damped to ~`0.36` when behind a
  /// popup scrim so snowflakes drift gently instead of snapping/jumping).
  double speedScale = 1.0;
  double targetSpeedScale = 1.0;

  /// Opacity multiplier (`1.0` normal, smoothly damped to ~`0.55` behind a
  /// popup scrim).
  double opacityScale = 1.0;
  double targetOpacityScale = 1.0;

  /// Damped vertical scroll-velocity impulse (pixels/sec) driving subtle
  /// foreground vs background parallax during scrolling.
  double _scrollVelocityY = 0.0;

  /// Remaining settle timer (seconds) after active scroll or horizontal tab/page
  /// transitions so snow collision & bounds stay locked without jumping/flickering.
  double _scrollSettleCooldown = 0.0;

  /// Subtle time-varying ambient wind wave.
  double _windPhase = 0.0;

  SnowAccumulationController({int particleCount = 64, int seed = 42})
      : _rng = Random(seed),
        particles = <SnowflakeParticle>[] {
    final bgCount = (particleCount * 0.42).round();
    for (int i = 0; i < particleCount; i++) {
      particles.add(
        SnowflakeParticle.random(_rng, isBackground: i < bgCount),
      );
    }
  }

  /// Exposes registered snow-collecting cards for testing & diagnostics.
  Iterable<SnowTargetSurface> get targets => _targets.values;

  /// Notifies the controller of vertical or horizontal scroll/page transitions
  /// so collision deposition pauses briefly while coordinates settle smoothly.
  void notifyScrollActivity({
    required bool isHorizontal,
    double deltaPixels = 0.0,
  }) {
    _scrollSettleCooldown = isHorizontal ? 0.22 : 0.12;
    if (!isHorizontal && deltaPixels != 0.0) {
      applyScrollDelta(deltaPixels);
    }
  }

  /// Injects a vertical scroll delta (in logical pixels) to impart gentle
  /// depth-differentiated parallax to background and foreground snowflakes.
  void applyScrollDelta(double deltaPixels) {
    if (!deltaPixels.isFinite || deltaPixels == 0.0) return;
    // Clamp per-event scroll delta so fast flings or page jumps never teleport flakes.
    final safeDelta = deltaPixels.clamp(-48.0, 48.0);
    _scrollVelocityY =
        (_scrollVelocityY + safeDelta * 2.8).clamp(-720.0, 720.0);
    if (_scrollSettleCooldown < 0.10) {
      _scrollSettleCooldown = 0.10;
    }
  }

  /// Registers a card surface so falling snowflakes can collide with its top edge.
  SnowTargetSurface registerTarget(
    Object key, {
    required Rect? Function(RenderBox overlayBox) boundsResolver,
    double borderRadius = 20.0,
    double maxCapHeight = 8.5,
  }) {
    final existing = _targets[key];
    if (existing != null) {
      existing
        ..boundsResolver = boundsResolver
        ..borderRadius = borderRadius
        ..maxCapHeight = maxCapHeight;
      return existing;
    }
    final created = SnowTargetSurface(
      key: key,
      boundsResolver: boundsResolver,
      borderRadius: borderRadius,
      maxCapHeight: maxCapHeight,
    );
    _targets[key] = created;
    return created;
  }

  /// Unregisters a card surface when unmounted or disabled.
  void unregisterTarget(Object key) {
    final removed = _targets.remove(key);
    removed?.dispose();
  }

  /// Melts/resets all card snow caps immediately (e.g., when Christmas Mode is toggled off).
  void resetAll() {
    for (final target in _targets.values) {
      target.reset();
    }
  }

  /// Advances snowfall physics by [dtSeconds] and tests collisions against visible
  /// registered cards in [overlayBox] coordinates.
  void stepFrame({
    required double dtSeconds,
    required Size viewportSize,
    RenderBox? overlayBox,
  }) {
    if (viewportSize.isEmpty) return;
    _viewportSize = viewportSize;
    _tickCounter++;

    final clampedDt = dtSeconds.clamp(0.002, 0.025);
    // Smoothly interpolate speedScale and opacityScale so route/popup
    // transitions never snap or visibly jump particle speed or alpha.
    final transitionLerp = (clampedDt * 8.0).clamp(0.05, 0.35);
    speedScale += (targetSpeedScale - speedScale) * transitionLerp;
    opacityScale += (targetOpacityScale - opacityScale) * transitionLerp;

    final effectiveDt = clampedDt * speedScale.clamp(0.1, 1.0);
    _windPhase += effectiveDt * 0.45;
    final globalWindX = sin(_windPhase) * 0.008 + sin(_windPhase * 2.3) * 0.004;

    // Exponentially damp scroll parallax velocity smoothly back to 0.
    final parallaxShiftPx = _scrollVelocityY * clampedDt;
    _scrollVelocityY *= pow(0.03, clampedDt).toDouble();
    if (_scrollVelocityY.abs() < 1.0) _scrollVelocityY = 0.0;
    if (_scrollSettleCooldown > 0.0) {
      _scrollSettleCooldown = (_scrollSettleCooldown - clampedDt).clamp(0.0, 1.0);
    }
    final isMotionSettling =
        _scrollSettleCooldown > 0.0 || _scrollVelocityY.abs() > 32.0;

    // Refresh bounds every frame while settling or every 3 frames at rest so
    // coordinates stay tightly synchronized across scrolling & tab switches.
    final refreshBounds =
        _tickCounter == 1 || isMotionSettling || _tickCounter % 3 == 0;

    if (refreshBounds && overlayBox != null && overlayBox.attached) {
      for (final target in _targets.values) {
        final rect = target.boundsResolver(overlayBox);
        if (rect == null ||
            !rect.left.isFinite ||
            !rect.top.isFinite ||
            rect.width < 24 ||
            rect.height < 16) {
          target.lastOverlayRect = null;
          target.isVisible = false;
          continue;
        }
        final visible = rect.top >= 2.0 &&
            rect.top <= viewportSize.height - 16.0 &&
            rect.right > 4.0 &&
            rect.left < viewportSize.width - 4.0;
        target.lastOverlayRect = rect;
        target.isVisible = visible;
      }
    }

    final width = viewportSize.width;
    final height = viewportSize.height;
    final parallaxNormY = height > 0 ? (parallaxShiftPx / height) : 0.0;

    for (final p in particles) {
      final prevYpx = p.y * height;
      final parallaxFactor = p.isBackground ? 0.14 : 0.36;
      p.step(
        effectiveDt,
        globalWindX: globalWindX,
        parallaxDeltaY: -parallaxNormY * parallaxFactor,
      );
      final curXpx = p.x * width;
      final curYpx = p.y * height;

      var landed = false;
      // Only crisp foreground flakes physically land & accumulate on settled,
      // visible cards; pause deposition during rapid scroll / tab transitions
      // so flakes never hit stale ghost coordinates.
      if (!p.isBackground && speedScale > 0.5 && !isMotionSettling) {
        for (final target in _targets.values) {
          if (!target.isVisible) continue;
          final rect = target.lastOverlayRect;
          if (rect == null) continue;

          final horizontalInset = (target.borderRadius * 0.48).clamp(6.0, 14.0);
          final hitLeft = rect.left + horizontalInset;
          final hitRight = rect.right - horizontalInset;
          if (hitRight <= hitLeft || curXpx < hitLeft || curXpx > hitRight) {
            continue;
          }

          final topY = rect.top;
          if (prevYpx <= topY + 4.5 &&
              curYpx >= topY - 1.5 &&
              curYpx <= topY + 14.0) {
            final normalizedX =
                ((curXpx - hitLeft) / (hitRight - hitLeft)).clamp(0.0, 1.0);
            target.depositAt(
              normalizedX,
              amount: 0.48 + p.radius * 0.32,
            );
            p.respawnAtTop(_rng);
            landed = true;
            break;
          }
        }
      }

      if (!landed) {
        if (p.y > 1.05) {
          p.respawnAtTop(_rng);
        } else if (p.y < -0.08) {
          p.y = 1.03;
          p.x = _rng.nextDouble();
        }
      }
    }

    // Smoothly ease accumulated bins for visible cards & melt off-screen cards.
    for (final target in _targets.values) {
      target.stepRelaxation(clampedDt);
    }

    frameNotifier.value++;
  }

  /// Directly deposits snow on [key] at normalized horizontal position [normalizedX]
  /// (`0.0..1.0`). Useful for unit tests and immediate visual bursts.
  void depositSnowOnTarget(
    Object key, {
    required double normalizedX,
    double amount = 1.6,
  }) {
    final target = _targets[key];
    if (target == null) return;
    target.isVisible = true;
    target.depositAt(normalizedX, amount: amount);
    target.stepRelaxation(0.05);
  }

  Size get lastViewportSize => _viewportSize;

  void dispose() {
    for (final target in _targets.values) {
      target.dispose();
    }
    _targets.clear();
    frameNotifier.dispose();
  }
}

/// Per-card height-map state describing dynamically accumulated snow along a
/// card's top border.
class SnowTargetSurface {
  final Object key;
  Rect? Function(RenderBox overlayBox) boundsResolver;
  double borderRadius;
  double maxCapHeight;
  final int binCount;
  final Float32List bins;
  final Float32List targetBins;
  final ValueNotifier<int> repaintTick = ValueNotifier<int>(0);

  Rect? lastOverlayRect;
  bool isVisible = false;

  SnowTargetSurface({
    required this.key,
    required this.boundsResolver,
    required this.borderRadius,
    required this.maxCapHeight,
    this.binCount = SnowAccumulationController.defaultBinCount,
  })  : bins = Float32List(binCount),
        targetBins = Float32List(binCount);

  double get maxCurrentDepth {
    var peak = 0.0;
    for (int i = 0; i < binCount; i++) {
      if (bins[i] > peak) peak = bins[i];
    }
    return peak;
  }

  double get averageDepth {
    var sum = 0.0;
    for (int i = 0; i < binCount; i++) {
      sum += bins[i];
    }
    return binCount > 0 ? sum / binCount : 0.0;
  }

  /// Deposits snow at [normalizedX] (`0..1`), feathering smoothly across neighbors
  /// to form organic, rounded snow drifts that taper cleanly into card corners.
  void depositAt(double normalizedX, {required double amount}) {
    final centerIndex =
        (normalizedX.clamp(0.0, 1.0) * (binCount - 1)).round();
    const neighborWeights = <int, double>{
      -2: 0.14,
      -1: 0.38,
      0: 0.64,
      1: 0.38,
      2: 0.14,
    };
    for (final entry in neighborWeights.entries) {
      final idx = centerIndex + entry.key;
      if (idx < 0 || idx >= binCount) continue;
      final t = binCount > 1 ? idx / (binCount - 1) : 0.5;
      // Smooth sine envelope so outer corners taper organically toward 0
      // with zero rectangular/square overhang.
      final edgeTaper = pow(sin(pi * t).clamp(0.0, 1.0), 0.55).toDouble();
      final cap = maxCapHeight * edgeTaper;
      final next = (targetBins[idx] + amount * entry.value).clamp(0.0, cap);
      targetBins[idx] = next;
    }
  }

  void stepRelaxation(double dtSeconds) {
    var changed = false;
    final lerpRate = (dtSeconds * 5.2).clamp(0.04, 0.35);

    // Keep accumulated snow steady during temporary off-screen scrolls and tab
    // switches instead of aggressively melting/flickering cards on re-entry.
    for (int i = 0; i < binCount; i++) {
      final prev = bins[i];
      final diff = targetBins[i] - prev;
      if (diff.abs() > 0.015) {
        bins[i] = (prev + diff * lerpRate).clamp(0.0, maxCapHeight);
        changed = true;
      } else if (targetBins[i] == 0.0 && prev > 0.0) {
        bins[i] = 0.0;
        changed = true;
      }
    }

    if (changed) {
      repaintTick.value++;
    }
  }

  void reset() {
    var hadSnow = false;
    for (int i = 0; i < binCount; i++) {
      if (bins[i] > 0.0 || targetBins[i] > 0.0) {
        hadSnow = true;
      }
      bins[i] = 0.0;
      targetBins[i] = 0.0;
    }
    if (hadSnow) {
      repaintTick.value++;
    }
  }

  void dispose() {
    repaintTick.dispose();
  }
}

class SnowflakeParticle {
  double x; // 0..1 normalized
  double y; // 0..1 normalized
  final double depth; // 0.30 (far background) .. 1.0 (near foreground)
  final bool isBackground;
  final double radius;
  final double speedY; // normalized screen heights per second
  final double swayAmplitude; // normalized screen widths per second
  final double swayFrequency; // radians per second
  double phase;
  final double opacity;

  SnowflakeParticle({
    required this.x,
    required this.y,
    required this.depth,
    required this.isBackground,
    required this.radius,
    required this.speedY,
    required this.swayAmplitude,
    required this.swayFrequency,
    required this.phase,
    required this.opacity,
  });

  factory SnowflakeParticle.random(Random rng, {bool? isBackground}) {
    final bg = isBackground ?? (rng.nextDouble() < 0.42);
    if (bg) {
      // Background layer: larger, slower, softly blurred, low-opacity flakes
      // drifting behind the UI cards for atmospheric parallax depth.
      final depth = 0.30 + rng.nextDouble() * 0.28;
      return SnowflakeParticle(
        x: rng.nextDouble(),
        y: rng.nextDouble(),
        depth: depth,
        isBackground: true,
        radius: 2.3 + rng.nextDouble() * 1.7,
        speedY: 0.036 + rng.nextDouble() * 0.030,
        swayAmplitude: 0.008 + rng.nextDouble() * 0.012,
        swayFrequency: 0.65 + rng.nextDouble() * 0.85,
        phase: rng.nextDouble() * pi * 2,
        opacity: 0.16 + rng.nextDouble() * 0.16,
      );
    }

    // Foreground layer: smaller, sharper, faster flakes drifting in front of
    // cards with sinusoidal wind sway and card-top landing physics.
    final depth = 0.66 + rng.nextDouble() * 0.34;
    return SnowflakeParticle(
      x: rng.nextDouble(),
      y: rng.nextDouble(),
      depth: depth,
      isBackground: false,
      radius: 1.0 + (depth - 0.66) * 3.2,
      speedY: 0.072 + (depth - 0.66) * 0.21,
      swayAmplitude: 0.014 + (depth - 0.66) * 0.045,
      swayFrequency: 1.0 + rng.nextDouble() * 1.4,
      phase: rng.nextDouble() * pi * 2,
      opacity: 0.38 + (depth - 0.66) * 1.15,
    );
  }

  void step(
    double dtSeconds, {
    double globalWindX = 0.0,
    double parallaxDeltaY = 0.0,
  }) {
    y += speedY * dtSeconds + parallaxDeltaY;
    phase += swayFrequency * dtSeconds;
    x += (sin(phase) * swayAmplitude + globalWindX * (isBackground ? 0.6 : 1.15)) *
        dtSeconds;
    if (x < -0.03) x = 1.03;
    if (x > 1.03) x = -0.03;
  }

  void respawnAtTop(Random rng) {
    y = -0.03 - rng.nextDouble() * 0.05;
    x = rng.nextDouble();
    phase = rng.nextDouble() * pi * 2;
  }
}

class _SnowAccumulationScope extends InheritedWidget {
  final SnowAccumulationController controller;

  const _SnowAccumulationScope({
    required this.controller,
    required super.child,
  });

  static SnowAccumulationController? maybeOf(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<_SnowAccumulationScope>()
          ?.controller;

  @override
  bool updateShouldNotify(covariant _SnowAccumulationScope oldWidget) =>
      oldWidget.controller != controller;
}

class _SnowCardAncestorScope extends InheritedWidget {
  const _SnowCardAncestorScope({required super.child});

  static bool isInside(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_SnowCardAncestorScope>() !=
      null;

  @override
  bool updateShouldNotify(covariant _SnowCardAncestorScope oldWidget) => false;
}

enum _SnowDepthLayer { background, foreground }

/// Dual-layer 60/120fps-optimized snowfall and card-accumulation overlay.
///
/// - When [enabled] is `false`, renders [backdrop] (if any) + [child] directly
///   with zero ticker or paint overhead.
/// - When [enabled] is `true`, renders:
///   1. Optional [backdrop] at the very bottom.
///   2. A softly blurred **background snow layer** behind [child] (cards).
///   3. [child] wrapped in a scroll-parallax [NotificationListener].
///   4. A crisp **foreground snow layer** in front of [child] whose flakes
///      physically land on descendant [SnowAccumulatingCard] surfaces.
/// - When a non-opaque modal/popup opens above this route, smoothly reduces
///   speed & opacity behind the scrim instead of freezing snowflakes mid-air.
class ChristmasSnowOverlay extends StatefulWidget {
  final bool enabled;
  final Widget child;
  final Widget? backdrop;
  final SnowAccumulationController? controller;

  const ChristmasSnowOverlay({
    super.key,
    required this.enabled,
    required this.child,
    this.backdrop,
    this.controller,
  });

  /// Returns the nearest active [SnowAccumulationController], if any.
  static SnowAccumulationController? maybeControllerOf(BuildContext context) =>
      _SnowAccumulationScope.maybeOf(context);

  @override
  State<ChristmasSnowOverlay> createState() => _ChristmasSnowOverlayState();
}

class _ChristmasSnowOverlayState extends State<ChristmasSnowOverlay>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  final GlobalKey _overlayKey = GlobalKey();
  late SnowAccumulationController _controller;
  late bool _ownsController;
  Ticker? _ticker;
  Duration? _lastElapsed;
  AppLifecycleState? _lifecycleState;

  @override
  void initState() {
    super.initState();
    _lifecycleState = WidgetsBinding.instance.lifecycleState;
    WidgetsBinding.instance.addObserver(this);
    _ownsController = widget.controller == null;
    _controller = widget.controller ?? SnowAccumulationController();
    _ticker = createTicker(_onTick);
  }

  void _onTick(Duration elapsed) {
    if (!mounted || !widget.enabled) return;
    final prev = _lastElapsed;
    _lastElapsed = elapsed;
    // Discard the first tick's elapsed jump after ticker start/resume so
    // snowflakes never teleport across screen during route/lifecycle resumes.
    if (prev == null) return;
    final dtMicros = (elapsed - prev).inMicroseconds;
    if (dtMicros <= 0) return;
    final dtSeconds = (dtMicros / 1000000.0).clamp(0.002, 0.025);

    final box = _overlayKey.currentContext?.findRenderObject() as RenderBox?;
    final size = (box != null && box.hasSize)
        ? box.size
        : MediaQuery.maybeSizeOf(context) ?? Size.zero;
    _controller.stepFrame(
      dtSeconds: dtSeconds,
      viewportSize: size,
      overlayBox: box,
    );
  }

  bool _handleScrollNotification(ScrollNotification notification) {
    final isHorizontal = notification.metrics.axis == Axis.horizontal;
    if (notification is ScrollStartNotification) {
      _controller.notifyScrollActivity(isHorizontal: isHorizontal);
    } else if (notification is ScrollUpdateNotification) {
      final delta = notification.scrollDelta ?? 0.0;
      _controller.notifyScrollActivity(
        isHorizontal: isHorizontal,
        deltaPixels: isHorizontal ? 0.0 : delta,
      );
    } else if (notification is OverscrollNotification && !isHorizontal) {
      _controller.notifyScrollActivity(isHorizontal: false);
    }
    return false;
  }

  void _syncTicker() {
    if (!mounted) return;
    final tickerEnabled = TickerMode.valuesOf(context).enabled;
    final routeIsCurrent = ModalRoute.of(context)?.isCurrent ?? true;
    final appActive =
        _lifecycleState == null || _lifecycleState == AppLifecycleState.resumed;

    // Smoothly ramp snow speed/opacity behind non-opaque popups/sheets instead
    // of snapping or freezing mid-air during route transitions.
    if (!routeIsCurrent && tickerEnabled) {
      _controller.targetSpeedScale = 0.36;
      _controller.targetOpacityScale = 0.52;
    } else {
      _controller.targetSpeedScale = 1.0;
      _controller.targetOpacityScale = 1.0;
    }

    final shouldRun = widget.enabled && tickerEnabled && appActive;

    final ticker = _ticker;
    if (ticker == null) return;
    if (shouldRun && !ticker.isActive) {
      _lastElapsed = null;
      ticker.start();
    } else if (!shouldRun && ticker.isActive) {
      _lastElapsed = null;
      ticker.stop(canceled: false);
    }
    if (!widget.enabled) {
      _controller.resetAll();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncTicker();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _lifecycleState = state;
    _syncTicker();
  }

  @override
  void didUpdateWidget(covariant ChristmasSnowOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      if (_ownsController) {
        _controller.dispose();
      }
      _ownsController = widget.controller == null;
      _controller = widget.controller ?? SnowAccumulationController();
    }
    _syncTicker();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ticker?.dispose();
    if (_ownsController) {
      _controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) {
      if (widget.backdrop == null) return widget.child;
      return Stack(
        fit: StackFit.expand,
        children: [
          Positioned.fill(child: widget.backdrop!),
          widget.child,
        ],
      );
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    return _SnowAccumulationScope(
      controller: _controller,
      child: Stack(
        key: _overlayKey,
        fit: StackFit.expand,
        children: [
          if (widget.backdrop != null) Positioned.fill(child: widget.backdrop!),
          Positioned.fill(
            child: RepaintBoundary(
              child: IgnorePointer(
                child: CustomPaint(
                  key: const ValueKey<String>(
                    'christmas-snow-background-layer',
                  ),
                  painter: _ChristmasSnowfallPainter(
                    controller: _controller,
                    isDark: isDark,
                    layer: _SnowDepthLayer.background,
                  ),
                  size: Size.infinite,
                ),
              ),
            ),
          ),
          NotificationListener<ScrollNotification>(
            onNotification: _handleScrollNotification,
            child: widget.child,
          ),
          Positioned.fill(
            child: RepaintBoundary(
              child: IgnorePointer(
                child: CustomPaint(
                  key: const ValueKey<String>(
                    'christmas-snow-foreground-layer',
                  ),
                  painter: _ChristmasSnowfallPainter(
                    controller: _controller,
                    isDark: isDark,
                    layer: _SnowDepthLayer.foreground,
                  ),
                  size: Size.infinite,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ChristmasSnowfallPainter extends CustomPainter {
  final SnowAccumulationController controller;
  final bool isDark;
  final _SnowDepthLayer layer;

  _ChristmasSnowfallPainter({
    required this.controller,
    required this.isDark,
    required this.layer,
  }) : super(repaint: controller.frameNotifier);

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;

    final isBg = layer == _SnowDepthLayer.background;
    final baseColor = isDark
        ? (isBg ? const Color(0xFFE3F0FF) : Colors.white)
        : (isBg ? const Color(0xFFC8DFF4) : const Color(0xFFDCECF9));
    final opScale = controller.opacityScale.clamp(0.15, 1.0);

    final flakePaint = Paint()..style = PaintingStyle.fill;
    final glowPaint = Paint()..style = PaintingStyle.fill;

    for (final p in controller.particles) {
      if (p.isBackground != isBg) continue;
      final center = Offset(p.x * size.width, p.y * size.height);
      final rawAlpha = isDark ? p.opacity : (p.opacity * 0.85);
      final alpha = (rawAlpha * opScale).clamp(0.0, 0.92);
      if (alpha <= 0.01) continue;

      if (isBg) {
        // Soft bokeh halo without expensive per-particle MaskFilter.blur so
        // 120Hz page/route transitions stay completely stutter-free on Impeller.
        glowPaint.color = baseColor.withValues(alpha: alpha * 0.28);
        canvas.drawCircle(center, p.radius * 1.72, glowPaint);
        flakePaint.color = baseColor.withValues(alpha: alpha * 0.78);
        canvas.drawCircle(center, p.radius * 0.92, flakePaint);
      } else {
        if (p.depth > 0.80) {
          glowPaint.color = baseColor.withValues(alpha: alpha * 0.22);
          canvas.drawCircle(center, p.radius * 1.9, glowPaint);
        }
        flakePaint.color = baseColor.withValues(alpha: alpha);
        canvas.drawCircle(center, p.radius, flakePaint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _ChristmasSnowfallPainter oldDelegate) =>
      oldDelegate.controller != controller ||
      oldDelegate.isDark != isDark ||
      oldDelegate.layer != layer;
}

/// Wraps any card surface so falling snowflakes from an ancestor
/// [ChristmasSnowOverlay] physically accumulate into a seamlessly clipped,
/// organic cubic-Bezier snow drift resting along the card's rounded top edge.
///
/// Zero overhead when [enabled] is `false` or minimalist mode is active.
class SnowAccumulatingCard extends StatefulWidget {
  final bool enabled;
  final Widget child;
  final BorderRadius borderRadius;
  final double maxCapHeight;

  const SnowAccumulatingCard({
    super.key,
    required this.enabled,
    required this.child,
    this.borderRadius = const BorderRadius.all(Radius.circular(20)),
    this.maxCapHeight = 8.5,
  });

  /// Returns `true` when [context] already has an ancestor [SnowAccumulatingCard]
  /// so nested `GlassCard` surfaces don't render duplicate overlapping snow caps.
  static bool isInsideSnowCard(BuildContext context) =>
      _SnowCardAncestorScope.isInside(context);

  @override
  State<SnowAccumulatingCard> createState() => _SnowAccumulatingCardState();
}

class _SnowAccumulatingCardState extends State<SnowAccumulatingCard> {
  final GlobalKey _cardKey = GlobalKey();
  final Object _registrationToken = Object();
  SnowAccumulationController? _attachedController;
  SnowTargetSurface? _surface;
  bool _isTickerActive = true;

  bool get _isEffectivelyEnabled =>
      widget.enabled && !UserProfilePrefs.activeMinimalistModeEnabled;

  Rect? _resolveBoundsInOverlay(RenderBox overlayBox) {
    if (!mounted || !_isTickerActive) return null;
    final cardBox = _cardKey.currentContext?.findRenderObject() as RenderBox?;
    if (cardBox == null ||
        !cardBox.attached ||
        !cardBox.hasSize ||
        !overlayBox.attached ||
        !overlayBox.hasSize) {
      return null;
    }
    final size = cardBox.size;
    if (size.width < 24 || size.height < 16) return null;
    try {
      final transform = cardBox.getTransformTo(overlayBox);
      // Reject collapsed/scaled-away cards during transitions or offstage tabs.
      final scaleX = transform.storage[0].abs();
      final scaleY = transform.storage[5].abs();
      if (!scaleX.isFinite || !scaleY.isFinite || scaleX < 0.75 || scaleY < 0.75) {
        return null;
      }
      final topLeft =
          cardBox.localToGlobal(Offset.zero, ancestor: overlayBox);
      if (!topLeft.dx.isFinite || !topLeft.dy.isFinite) return null;
      return topLeft & size;
    } catch (_) {
      return null;
    }
  }

  void _syncRegistration(SnowAccumulationController? controller) {
    if (!_isEffectivelyEnabled || controller == null) {
      _detach();
      return;
    }
    if (_attachedController != controller) {
      _detach();
      _attachedController = controller;
    }
    final cornerRadius = max(
      widget.borderRadius.topLeft.x,
      widget.borderRadius.topRight.x,
    );
    _surface = controller.registerTarget(
      _registrationToken,
      boundsResolver: _resolveBoundsInOverlay,
      borderRadius: cornerRadius,
      maxCapHeight: widget.maxCapHeight,
    );
  }

  void _detach() {
    _attachedController?.unregisterTarget(_registrationToken);
    _attachedController = null;
    _surface = null;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _isTickerActive = TickerMode.valuesOf(context).enabled;
    _syncRegistration(ChristmasSnowOverlay.maybeControllerOf(context));
  }

  @override
  void didUpdateWidget(covariant SnowAccumulatingCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncRegistration(ChristmasSnowOverlay.maybeControllerOf(context));
  }

  @override
  void dispose() {
    _detach();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_isEffectivelyEnabled) return widget.child;

    final isDark = Theme.of(context).brightness == Brightness.dark;

    // Lock the snow cap strictly inside the parent card's exact bounds using
    // Positioned.fill + ClipRRect without an extra nested RepaintBoundary so
    // caps never detach, jump, overflow short cards, or flicker during scroll
    // and page transitions.
    return _SnowCardAncestorScope(
      child: Stack(
        key: _cardKey,
        clipBehavior: Clip.hardEdge,
        children: [
          widget.child,
          Positioned.fill(
            child: IgnorePointer(
              child: ClipRRect(
                borderRadius: widget.borderRadius,
                child: CustomPaint(
                  key: const ValueKey<String>('snow-accumulating-cap-paint'),
                  painter: _DynamicSnowCapPainter(
                    surface: _surface,
                    borderRadius: widget.borderRadius,
                    maxCapHeight: widget.maxCapHeight,
                    isDark: isDark,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DynamicSnowCapPainter extends CustomPainter {
  final SnowTargetSurface? surface;
  final BorderRadius borderRadius;
  final double maxCapHeight;
  final bool isDark;

  _DynamicSnowCapPainter({
    required this.surface,
    required this.borderRadius,
    required this.maxCapHeight,
    required this.isDark,
  }) : super(repaint: surface?.repaintTick);

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 8 || size.height <= 0) return;

    final List<double> depths;
    if (surface != null) {
      final bins = surface!.bins;
      var peak = 0.0;
      for (int i = 0; i < bins.length; i++) {
        if (bins[i] > peak) peak = bins[i];
      }
      if (peak < 0.15) return;
      depths = bins;
    } else {
      // Gentle organic fallback silhouette when rendered standalone without an overlay.
      depths = const <double>[
        0.0,
        1.8,
        3.5,
        4.6,
        5.2,
        4.5,
        5.6,
        6.1,
        5.8,
        4.9,
        5.4,
        4.8,
        3.8,
        2.5,
        1.3,
        0.0,
      ];
    }

    final n = depths.length;
    if (n < 3) return;

    final topLeftR = borderRadius.topLeft.x.clamp(0.0, size.width * 0.45);
    final topRightR = borderRadius.topRight.x.clamp(0.0, size.width * 0.45);
    final cardRRect = RRect.fromRectAndCorners(
      Rect.fromLTWH(0, 0, size.width, max(size.height * 2.5, max(topLeftR, topRightR) * 2.2)),
      topLeft: Radius.circular(topLeftR),
      topRight: Radius.circular(topRightR),
    );

    canvas.save();
    canvas.clipRRect(cardRRect);

    final stepX = size.width / (n - 1);

    // Build organic cubic-Bezier snow mound anchored flush to the card's top
    // clipped RRect edge (y = 0) with smoothly draped lower skirt. Zero-depth
    // bins stay strictly at y = 0 so empty edges never show hairline slivers.
    Path buildDriftPath(double scaleY, double offsetY) {
      final pts = List<Offset>.generate(n, (i) {
        final x = i * stepX;
        final t = i / (n - 1);
        // Smooth edge taper so snow feathers naturally along the rounded corners.
        final cornerEase = pow(sin(pi * t).clamp(0.0, 1.0), 0.52).toDouble();
        final d = (depths[i] * scaleY * cornerEase).clamp(0.0, maxCapHeight);
        final y = d <= 0.02 ? 0.0 : (offsetY + d);
        return Offset(x, y);
      });

      final path = Path()
        ..moveTo(0, 0)
        ..lineTo(size.width, 0)
        ..lineTo(pts.last.dx, pts.last.dy);

      // Smooth Catmull-Rom -> cubic Bezier lower organic snow drift (right -> left)
      for (int i = n - 1; i > 0; i--) {
        final p0 = pts[min(n - 1, i + 1)];
        final p1 = pts[i];
        final p2 = pts[i - 1];
        final p3 = pts[max(0, i - 2)];
        final cp1 = Offset(
          p1.dx + (p2.dx - p0.dx) / 6.0,
          (p1.dy + (p2.dy - p0.dy) / 6.0).clamp(0.0, size.height),
        );
        final cp2 = Offset(
          p2.dx - (p3.dx - p1.dx) / 6.0,
          (p2.dy - (p3.dy - p1.dy) / 6.0).clamp(0.0, size.height),
        );
        path.cubicTo(cp1.dx, cp1.dy, cp2.dx, cp2.dy, p2.dx, p2.dy);
      }
      path.close();
      return path;
    }

    final mainPath = buildDriftPath(1.0, 0.8);
    final innerHighlightPath = buildDriftPath(0.56, 0.2);

    // 1. Soft GPU-friendly layered drop shadow beneath the snow drift
    //    (avoids MaskFilter.blur raster flicker on Impeller during scrolling).
    final outerShadowPaint = Paint()
      ..color = Colors.black.withValues(alpha: isDark ? 0.16 : 0.06)
      ..style = PaintingStyle.fill;
    canvas.save();
    canvas.translate(0, 2.0);
    canvas.drawPath(mainPath, outerShadowPaint);
    canvas.restore();

    final innerShadowPaint = Paint()
      ..color = Colors.black.withValues(alpha: isDark ? 0.22 : 0.09)
      ..style = PaintingStyle.fill;
    canvas.save();
    canvas.translate(0, 1.0);
    canvas.drawPath(mainPath, innerShadowPaint);
    canvas.restore();

    // 2. Primary multi-stop snow-white to soft ice-blue gradient fill
    final fillRect = Rect.fromLTWH(0, 0, size.width, maxCapHeight + 2.0);
    final fillPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        stops: const [0.0, 0.52, 1.0],
        colors: isDark
            ? const <Color>[
                Color(0xF7FFFFFF),
                Color(0xECEBF5FF),
                Color(0xD6C9E0F7),
              ]
            : const <Color>[
                Color(0xFAFFFFFF),
                Color(0xF0EFF7FF),
                Color(0xDED4E6F8),
              ],
      ).createShader(fillRect)
      ..style = PaintingStyle.fill;
    canvas.drawPath(mainPath, fillPaint);

    // 3. Soft secondary upper snow crest for layered organic volume
    final crestPaint = Paint()
      ..color = Colors.white.withValues(alpha: isDark ? 0.42 : 0.55)
      ..style = PaintingStyle.fill;
    canvas.drawPath(innerHighlightPath, crestPaint);

    // 4. Subtle 1px curved top frost highlight strictly following the card's RRect
    final frostHighlightPaint = Paint()
      ..color = Colors.white.withValues(alpha: isDark ? 0.72 : 0.90)
      ..strokeWidth = 1.0
      ..style = PaintingStyle.stroke;
    canvas.save();
    canvas.clipPath(mainPath);
    canvas.drawRRect(cardRRect.deflate(0.5), frostHighlightPaint);
    canvas.restore();

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _DynamicSnowCapPainter oldDelegate) =>
      oldDelegate.surface != surface ||
      oldDelegate.borderRadius != borderRadius ||
      oldDelegate.maxCapHeight != maxCapHeight ||
      oldDelegate.isDark != isDark;
}
