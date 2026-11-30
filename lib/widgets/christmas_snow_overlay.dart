import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../services/token_storage_service.dart';

/// Tracks visible [SnowAccumulatingCard] surfaces inside a [ChristmasSnowOverlay]
/// and drives hit-based snow accumulation + gentle off-screen melting without
/// triggering widget tree rebuilds during 60/120fps animation frames.
class SnowAccumulationController {
  static const int defaultBinCount = 12;

  final Map<Object, SnowTargetSurface> _targets = <Object, SnowTargetSurface>{};
  final List<_SnowflakeParticle> particles;
  final Random _rng;
  final ValueNotifier<int> frameNotifier = ValueNotifier<int>(0);

  Size _viewportSize = Size.zero;
  int _tickCounter = 0;

  SnowAccumulationController({int particleCount = 56, int seed = 42})
      : _rng = Random(seed),
        particles = <_SnowflakeParticle>[] {
    for (int i = 0; i < particleCount; i++) {
      particles.add(_SnowflakeParticle.random(_rng));
    }
  }

  /// Exposes registered snow-collecting cards for testing & diagnostics.
  Iterable<SnowTargetSurface> get targets => _targets.values;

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

    final clampedDt = dtSeconds.clamp(0.004, 0.05);
    final refreshBounds = _tickCounter == 1 || _tickCounter % 6 == 0;

    if (refreshBounds && overlayBox != null && overlayBox.attached) {
      for (final target in _targets.values) {
        final rect = target.boundsResolver(overlayBox);
        if (rect == null || rect.width < 24 || rect.height < 16) {
          target.lastOverlayRect = null;
          target.isVisible = false;
          continue;
        }
        final visible = rect.top >= -12.0 &&
            rect.top <= viewportSize.height + 12.0 &&
            rect.right > 0 &&
            rect.left < viewportSize.width;
        target.lastOverlayRect = rect;
        target.isVisible = visible;
      }
    }

    final width = viewportSize.width;
    final height = viewportSize.height;

    for (final p in particles) {
      final prevYpx = p.y * height;
      p.step(clampedDt);
      final curXpx = p.x * width;
      final curYpx = p.y * height;

      var landed = false;
      for (final target in _targets.values) {
        if (!target.isVisible) continue;
        final rect = target.lastOverlayRect;
        if (rect == null) continue;

        final horizontalInset = (target.borderRadius * 0.35).clamp(4.0, 12.0);
        final hitLeft = rect.left + horizontalInset;
        final hitRight = rect.right - horizontalInset;
        if (curXpx < hitLeft || curXpx > hitRight) continue;

        final topY = rect.top;
        // Detect top-edge crossing within the card's landing band.
        if (prevYpx <= topY + 4.5 && curYpx >= topY - 1.5 && curYpx <= topY + 14.0) {
          final normalizedX = ((curXpx - hitLeft) / (hitRight - hitLeft))
              .clamp(0.0, 1.0);
          target.depositAt(
            normalizedX,
            amount: 0.45 + p.radius * 0.28,
          );
          p.respawnAtTop(_rng);
          landed = true;
          break;
        }
      }

      if (!landed && p.y > 1.04) {
        p.respawnAtTop(_rng);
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
  /// to form organic, curved snow drifts rather than sharp spikes.
  void depositAt(double normalizedX, {required double amount}) {
    final centerIndex =
        (normalizedX.clamp(0.0, 1.0) * (binCount - 1)).round();
    const neighborWeights = <int, double>{
      -2: 0.12,
      -1: 0.34,
      0: 0.62,
      1: 0.34,
      2: 0.12,
    };
    for (final entry in neighborWeights.entries) {
      final idx = centerIndex + entry.key;
      if (idx < 0 || idx >= binCount) continue;
      // Taper slightly near the rounded card corners for a natural silhouette.
      final edgeTaper = (idx == 0 || idx == binCount - 1) ? 0.62 : 1.0;
      final cap = maxCapHeight * edgeTaper;
      final next = (targetBins[idx] + amount * entry.value).clamp(0.0, cap);
      targetBins[idx] = next;
    }
  }

  void stepRelaxation(double dtSeconds) {
    var changed = false;
    final lerpRate = (dtSeconds * 5.2).clamp(0.04, 0.35);
    final meltFactor = pow(0.32, dtSeconds).toDouble();

    for (int i = 0; i < binCount; i++) {
      if (!isVisible && targetBins[i] > 0.0) {
        targetBins[i] *= meltFactor;
        if (targetBins[i] < 0.04) targetBins[i] = 0.0;
      }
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

class _SnowflakeParticle {
  double x; // 0..1 normalized
  double y; // 0..1 normalized
  final double depth; // 0.35 (far) .. 1.0 (near)
  final double radius;
  final double speedY; // normalized screen heights per second
  final double swayAmplitude; // normalized screen widths per second
  final double swayFrequency; // radians per second
  double phase;
  final double opacity;

  _SnowflakeParticle({
    required this.x,
    required this.y,
    required this.depth,
    required this.radius,
    required this.speedY,
    required this.swayAmplitude,
    required this.swayFrequency,
    required this.phase,
    required this.opacity,
  });

  factory _SnowflakeParticle.random(Random rng) {
    // Three subtle depth planes for gentle atmospheric parallax
    final depthRoll = rng.nextDouble();
    final double depth;
    if (depthRoll < 0.35) {
      depth = 0.38 + rng.nextDouble() * 0.18; // far
    } else if (depthRoll < 0.78) {
      depth = 0.58 + rng.nextDouble() * 0.22; // mid
    } else {
      depth = 0.82 + rng.nextDouble() * 0.18; // near
    }
    return _SnowflakeParticle(
      x: rng.nextDouble(),
      y: rng.nextDouble(),
      depth: depth,
      radius: 1.05 + depth * 2.15,
      speedY: 0.055 + depth * 0.095,
      swayAmplitude: 0.010 + depth * 0.022,
      swayFrequency: 0.9 + rng.nextDouble() * 1.4,
      phase: rng.nextDouble() * pi * 2,
      opacity: 0.24 + depth * 0.56,
    );
  }

  void step(double dtSeconds) {
    y += speedY * dtSeconds;
    phase += swayFrequency * dtSeconds;
    x += sin(phase) * swayAmplitude * dtSeconds;
    if (x < -0.02) x = 1.02;
    if (x > 1.02) x = -0.02;
  }

  void respawnAtTop(Random rng) {
    y = -0.02 - rng.nextDouble() * 0.05;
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

/// 60/120fps-optimized snowfall and card-accumulation overlay.
///
/// - When [enabled] is `false`, renders [child] directly with zero ticker or
///   paint overhead.
/// - When [enabled] is `true`, drives a `RepaintBoundary`-isolated, non-blocking
///   `IgnorePointer` snowfall layer that detects collisions against descendant
///   [SnowAccumulatingCard] widgets and dynamically builds smooth snow caps on
///   their top edges.
/// - Automatically pauses its ticker when `TickerMode` is disabled, the route is
///   covered, or the app enters the background.
class ChristmasSnowOverlay extends StatefulWidget {
  final bool enabled;
  final Widget child;
  final SnowAccumulationController? controller;

  const ChristmasSnowOverlay({
    super.key,
    required this.enabled,
    required this.child,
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
  Duration _lastElapsed = Duration.zero;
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
    final dtMicros = (elapsed - _lastElapsed).inMicroseconds;
    _lastElapsed = elapsed;
    final dtSeconds = dtMicros > 0 ? dtMicros / 1000000.0 : (1.0 / 60.0);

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

  void _syncTicker() {
    if (!mounted) return;
    final tickerEnabled = TickerMode.valuesOf(context).enabled;
    final routeIsCurrent = ModalRoute.of(context)?.isCurrent ?? true;
    final appActive =
        _lifecycleState == null || _lifecycleState == AppLifecycleState.resumed;
    final shouldRun =
        widget.enabled && tickerEnabled && routeIsCurrent && appActive;

    final ticker = _ticker;
    if (ticker == null) return;
    if (shouldRun && !ticker.isActive) {
      _lastElapsed = Duration.zero;
      ticker.start();
    } else if (!shouldRun && ticker.isActive) {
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
      return widget.child;
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    return _SnowAccumulationScope(
      controller: _controller,
      child: Stack(
        key: _overlayKey,
        fit: StackFit.expand,
        children: [
          widget.child,
          Positioned.fill(
            child: RepaintBoundary(
              child: IgnorePointer(
                child: CustomPaint(
                  painter: _ChristmasSnowfallPainter(
                    controller: _controller,
                    isDark: isDark,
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

  _ChristmasSnowfallPainter({
    required this.controller,
    required this.isDark,
  }) : super(repaint: controller.frameNotifier);

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;

    final baseColor = isDark ? Colors.white : const Color(0xFFD8E9F8);
    final flakePaint = Paint()..style = PaintingStyle.fill;
    final glowPaint = Paint()..style = PaintingStyle.fill;

    for (final p in controller.particles) {
      final center = Offset(p.x * size.width, p.y * size.height);
      final alpha = isDark ? p.opacity : (p.opacity * 0.85).clamp(0.0, 0.9);
      // Soft ambient halo on larger foreground flakes
      if (p.depth > 0.72) {
        glowPaint.color = baseColor.withValues(alpha: alpha * 0.24);
        canvas.drawCircle(center, p.radius * 1.85, glowPaint);
      }
      flakePaint.color = baseColor.withValues(alpha: alpha);
      canvas.drawCircle(center, p.radius, flakePaint);
    }
  }

  @override
  bool shouldRepaint(covariant _ChristmasSnowfallPainter oldDelegate) =>
      oldDelegate.controller != controller || oldDelegate.isDark != isDark;
}

/// Wraps any card surface so falling snowflakes from an ancestor
/// [ChristmasSnowOverlay] physically accumulate into an organic snow cap
/// resting along the card's top border.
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

  @override
  State<SnowAccumulatingCard> createState() => _SnowAccumulatingCardState();
}

class _SnowAccumulatingCardState extends State<SnowAccumulatingCard> {
  final GlobalKey _cardKey = GlobalKey();
  final Object _registrationToken = Object();
  SnowAccumulationController? _attachedController;
  SnowTargetSurface? _surface;

  bool get _isEffectivelyEnabled =>
      widget.enabled && !UserProfilePrefs.activeMinimalistModeEnabled;

  Rect? _resolveBoundsInOverlay(RenderBox overlayBox) {
    final cardBox = _cardKey.currentContext?.findRenderObject() as RenderBox?;
    if (cardBox == null || !cardBox.attached || !cardBox.hasSize) {
      return null;
    }
    try {
      final topLeft =
          cardBox.localToGlobal(Offset.zero, ancestor: overlayBox);
      return topLeft & cardBox.size;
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
    final horizontalInset = max(
      widget.borderRadius.topLeft.x,
      widget.borderRadius.topRight.x,
    ).clamp(8.0, 18.0) * 0.62;
    final capBoxHeight = widget.maxCapHeight + 6.0;

    return Stack(
      key: _cardKey,
      clipBehavior: Clip.none,
      children: [
        widget.child,
        Positioned(
          top: -1.5,
          left: horizontalInset,
          right: horizontalInset,
          height: capBoxHeight,
          child: RepaintBoundary(
            child: IgnorePointer(
              child: CustomPaint(
                key: const ValueKey<String>('snow-accumulating-cap-paint'),
                painter: _DynamicSnowCapPainter(
                  surface: _surface,
                  maxCapHeight: widget.maxCapHeight,
                  isDark: isDark,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _DynamicSnowCapPainter extends CustomPainter {
  final SnowTargetSurface? surface;
  final double maxCapHeight;
  final bool isDark;

  _DynamicSnowCapPainter({
    required this.surface,
    required this.maxCapHeight,
    required this.isDark,
  }) : super(repaint: surface?.repaintTick);

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 4 || size.height <= 0) return;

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
      // Gentle fallback silhouette when rendered standalone without an ancestor overlay.
      depths = const <double>[
        1.6,
        3.4,
        4.8,
        4.1,
        5.4,
        6.0,
        5.1,
        4.6,
        5.5,
        4.2,
        3.0,
        1.5,
      ];
    }

    final n = depths.length;
    if (n < 2) return;

    final stepX = size.width / (n - 1);
    const baselineY = 2.0;

    // Build smooth organic snow drift resting on top of the card edge:
    // top crest swells slightly upward as snow thickens, bottom skirt drapes
    // softly over the card's upper rim.
    final path = Path()..moveTo(0, baselineY);

    // Upper crest curve (left -> right)
    for (int i = 0; i < n; i++) {
      final x = i * stepX;
      final lift = (depths[i] * 0.24).clamp(0.0, 2.0);
      final y = (baselineY - lift).clamp(0.0, baselineY);
      if (i == 0) {
        path.lineTo(x, y);
      } else {
        final prevX = (i - 1) * stepX;
        final prevLift = (depths[i - 1] * 0.24).clamp(0.0, 2.0);
        final prevY = (baselineY - prevLift).clamp(0.0, baselineY);
        final midX = (prevX + x) * 0.5;
        final midY = (prevY + y) * 0.5;
        path.quadraticBezierTo(prevX, prevY, midX, midY);
        if (i == n - 1) {
          path.lineTo(x, y);
        }
      }
    }

    // Lower soft organic snow drape (right -> left)
    for (int i = n - 1; i >= 0; i--) {
      final x = i * stepX;
      final d = depths[i].clamp(0.0, maxCapHeight);
      final y = baselineY + d;
      if (i == n - 1) {
        path.lineTo(x, y);
      } else {
        final nextX = (i + 1) * stepX;
        final nextY = baselineY + depths[i + 1].clamp(0.0, maxCapHeight);
        final midX = (nextX + x) * 0.5;
        final midY = (nextY + y) * 0.5;
        path.quadraticBezierTo(nextX, nextY, midX, midY);
        if (i == 0) {
          path.lineTo(x, y);
        }
      }
    }
    path.close();

    // Subtle depth shadow underneath the snow drift
    final shadowPaint = Paint()
      ..color = Colors.black.withValues(alpha: isDark ? 0.26 : 0.10)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.2)
      ..style = PaintingStyle.fill;
    canvas.save();
    canvas.translate(0, 1.3);
    canvas.drawPath(path, shadowPaint);
    canvas.restore();

    // Soft white-to-ice-blue gradient fill
    final fillRect = Rect.fromLTWH(0, 0, size.width, baselineY + maxCapHeight);
    final fillPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: isDark
            ? const <Color>[
                Color(0xF2FFFFFF),
                Color(0xE6EEF7FF),
                Color(0xD4D4E6F6),
              ]
            : const <Color>[
                Color(0xFAFFFFFF),
                Color(0xF0E6F2FC),
                Color(0xD8CCE1F4),
              ],
      ).createShader(fillRect)
      ..style = PaintingStyle.fill;
    canvas.drawPath(path, fillPaint);

    // Subtle top frost highlight rim
    final highlightPaint = Paint()
      ..color = Colors.white.withValues(alpha: isDark ? 0.72 : 0.90)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.85
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      Offset(stepX * 0.5, baselineY - 0.3),
      Offset(size.width - stepX * 0.5, baselineY - 0.3),
      highlightPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _DynamicSnowCapPainter oldDelegate) =>
      oldDelegate.surface != surface ||
      oldDelegate.maxCapHeight != maxCapHeight ||
      oldDelegate.isDark != isDark;
}
