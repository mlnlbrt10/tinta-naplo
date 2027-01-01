import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../services/token_storage_service.dart';
import '../utils/platform_support.dart';

/// Tracks visible [SnowAccumulatingCard] surfaces inside a [ChristmasSnowOverlay]
/// and drives dual-layer parallax snowfall, passive touch-repulsion wind,
/// scroll-velocity updraft/downdraft, gentle popup-scrim slowdown, and
/// localized 32-bucket organic card snow accumulation & brushing without
/// triggering widget tree rebuilds during 60/120fps frames.
class SnowAccumulationController {
  static const int defaultBinCount = 32;
  static const int maxTotalParticles = 75;
  static const double touchRepulsionRadius = 90.0;
  static const double refillDurationSeconds = 20.0;

  final Map<Object, SnowTargetSurface> _targets = <Object, SnowTargetSurface>{};
  final List<SnowflakeParticle> particles;
  final List<BurstSnowParticle> burstParticles = <BurstSnowParticle>[];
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
  /// foreground vs background parallax and updraft/downdraft during scrolling.
  double _scrollVelocityY = 0.0;

  /// Remaining settle timer (seconds) after active scroll or horizontal tab/page
  /// transitions so snow collision & bounds stay locked without jumping/flickering.
  double _scrollSettleCooldown = 0.0;

  /// Subtle time-varying ambient wind wave.
  double _windPhase = 0.0;

  /// Passive touch-repulsion field state (overlay logical pixels).
  Offset? _touchOverlayPos;
  Offset _touchVelocityPx = Offset.zero;
  double _touchActivity = 0.0;
  bool _pointerActive = false;

  /// Pointer event dedupe so card-level and overlay-level passive listeners
  /// never double-brush the exact same pointer sample.
  int? _lastBrushedPointer;
  Duration? _lastBrushedTimeStamp;

  SnowAccumulationController({int particleCount = 40, int seed = 42})
      : _rng = Random(seed),
        particles = <SnowflakeParticle>[] {
    final safeCount = min(particleCount, maxTotalParticles - 15).clamp(1, maxTotalParticles);
    final bgCount = (safeCount * 0.42).round();
    for (int i = 0; i < safeCount; i++) {
      particles.add(
        SnowflakeParticle.random(_rng, isBackground: i < bgCount),
      );
    }
  }

  /// Total currently active snowflakes (ambient + brush burst particles).
  int get activeParticleCount => particles.length + burstParticles.length;

  /// Current touch repulsion position in overlay coordinates, if active.
  Offset? get touchOverlayPosition => _touchOverlayPos;

  /// Exposes registered snow-collecting cards for testing & diagnostics.
  Iterable<SnowTargetSurface> get targets => _targets.values;

  /// Records pointer position & velocity for passive touch-repulsion wind.
  void updateTouchPointer(
    Offset overlayPos, {
    Offset delta = Offset.zero,
    double dtSeconds = 0.016,
  }) {
    if (!overlayPos.dx.isFinite || !overlayPos.dy.isFinite) return;
    _pointerActive = true;
    _touchOverlayPos = overlayPos;
    _touchActivity = 1.0;
    final safeDt = dtSeconds.clamp(0.004, 0.05);
    final instantVx = (delta.dx / safeDt).clamp(-640.0, 640.0);
    final instantVy = (delta.dy / safeDt).clamp(-640.0, 640.0);
    _touchVelocityPx = Offset.lerp(
          _touchVelocityPx,
          Offset(instantVx, instantVy),
          0.45,
        ) ??
        Offset(instantVx, instantVy);
  }

  /// Releases active finger pressure while letting repulsion swirl decay cleanly.
  void clearTouchPointer() {
    _pointerActive = false;
  }

  /// Emits [5..8] falling snow particles from [overlayPosition] inheriting the
  /// horizontal swipe [velocityX] plus downward gravity on the shared ticker.
  void emitBrushBurst({
    required Offset overlayPosition,
    required double velocityX,
    int? count,
  }) {
    if (!overlayPosition.dx.isFinite || !overlayPosition.dy.isFinite) return;
    final desired = (count ?? (5 + _rng.nextInt(4))).clamp(5, 8);
    final clampedVx = velocityX.clamp(-420.0, 420.0);
    for (int i = 0; i < desired; i++) {
      if (activeParticleCount >= maxTotalParticles) {
        if (burstParticles.isNotEmpty) {
          burstParticles.removeAt(0);
        } else {
          break;
        }
      }
      final vx = clampedVx * (0.45 + _rng.nextDouble() * 0.42) +
          (_rng.nextDouble() - 0.5) * 52.0;
      final vy = -22.0 + _rng.nextDouble() * 58.0;
      burstParticles.add(
        BurstSnowParticle(
          x: overlayPosition.dx + (_rng.nextDouble() - 0.5) * 24.0,
          y: overlayPosition.dy + (_rng.nextDouble() - 0.5) * 6.0,
          vx: vx,
          vy: vy,
          gravity: 340.0 + _rng.nextDouble() * 120.0,
          radius: 1.2 + _rng.nextDouble() * 1.35,
          lifetime: 0.65 + _rng.nextDouble() * 0.50,
          opacity: 0.68 + _rng.nextDouble() * 0.24,
        ),
      );
    }
    frameNotifier.value++;
  }

  /// Brushes snow on a specific [surface] (called from [SnowAccumulatingCard]'s
  /// passive translucent `Listener` or [ChristmasSnowOverlay]'s fallback pass).
  double brushSurfacePoint({
    required SnowTargetSurface surface,
    required Offset cardLocalPosition,
    required double cardWidth,
    required double velocityX,
    Offset? overlayPosition,
    int? pointerId,
    Duration? timeStamp,
    bool emitBurst = true,
  }) {
    if (cardWidth <= 8) return 0.0;
    if (pointerId != null &&
        timeStamp != null &&
        _lastBrushedPointer == pointerId &&
        _lastBrushedTimeStamp == timeStamp) {
      return 0.0;
    }
    _lastBrushedPointer = pointerId;
    _lastBrushedTimeStamp = timeStamp;

    final normX = (cardLocalPosition.dx / cardWidth).clamp(0.0, 1.0);
    final cleared = surface.brushAt(
      normalizedX: normX,
      cardWidth: cardWidth,
      radiusPx: 36.0,
      strength: 0.88,
    );
    if (emitBurst && cleared > 0.015) {
      final emitPos = overlayPosition ??
          (surface.lastOverlayRect != null
              ? Offset(
                  surface.lastOverlayRect!.left + normX * cardWidth,
                  surface.lastOverlayRect!.top + 3.0,
                )
              : Offset(cardLocalPosition.dx, cardLocalPosition.dy));
      emitBrushBurst(overlayPosition: emitPos, velocityX: velocityX);
    }
    return cleared;
  }

  /// Checks visible registered card top edge zones (`top -12px` .. `top + 22px`)
  /// for horizontal swipe brushing from top-level overlay pointer movement.
  void brushTargetAtOverlayPoint({
    required Offset overlayPosition,
    required double deltaX,
    required double deltaY,
    int? pointerId,
    Duration? timeStamp,
  }) {
    if (deltaX.abs() < 0.9 || deltaX.abs() < deltaY.abs() * 0.70) return;
    for (final target in _targets.values) {
      if (!target.isVisible) continue;
      final rect = target.lastOverlayRect;
      if (rect == null) continue;
      if (overlayPosition.dx >= rect.left &&
          overlayPosition.dx <= rect.right &&
          overlayPosition.dy >= rect.top - 12.0 &&
          overlayPosition.dy <= rect.top + 22.0) {
        brushSurfacePoint(
          surface: target,
          cardLocalPosition: Offset(
            overlayPosition.dx - rect.left,
            overlayPosition.dy - rect.top,
          ),
          cardWidth: rect.width,
          velocityX: (deltaX * 60.0).clamp(-420.0, 420.0),
          overlayPosition: overlayPosition,
          pointerId: pointerId,
          timeStamp: timeStamp,
        );
      }
    }
  }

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
    final scrollSwirlX =
        width > 0 ? (_scrollVelocityY / 720.0) * 0.022 : 0.0;

    if (!_pointerActive && _touchActivity > 0.0) {
      _touchActivity = (_touchActivity - clampedDt * 2.8).clamp(0.0, 1.0);
      _touchVelocityPx *= pow(0.04, clampedDt).toDouble();
      if (_touchActivity <= 0.01) {
        _touchOverlayPos = null;
        _touchVelocityPx = Offset.zero;
      }
    }

    final touchPos = _touchOverlayPos;
    final touchActive =
        touchPos != null && _touchActivity > 0.02 && width > 0 && height > 0;

    // Scroll gust: velocity (px/s, damped back to 0 by the exponential decay
    // above) lifts / accelerates flakes along the scroll direction. Pure math on
    // the shared tick — no extra layers. Foreground (near) flakes react more
    // strongly than distant background flakes for natural depth.
    final scrollLiftNorm = (_scrollVelocityY / 720.0) * 0.30 * clampedDt;
    final scrollGustSwirl = (_scrollVelocityY.abs() / 720.0) * 0.05;

    for (final p in particles) {
      final prevYpx = p.y * height;
      final parallaxFactor = p.isBackground ? 0.14 : 0.36;

      if (touchActive) {
        final px = p.x * width;
        final py = p.y * height;
        final dx = px - touchPos.dx;
        final dy = py - touchPos.dy;
        final distSq = dx * dx + dy * dy;
        const rMax = touchRepulsionRadius;
        if (distSq < rMax * rMax) {
          final dist = sqrt(max(distSq, 1.0));
          final falloff = (1.0 - dist / rMax);
          final strength = falloff * falloff * _touchActivity * (p.isBackground ? 0.45 : 1.0);
          final nx = dx / dist;
          final ny = dy / dist;
          // Radial push away from finger + tangential swirl + drag wake
          final swirlDir = p.isBackground ? -1.0 : 1.0;
          final pushX =
              (nx * 240.0 + (-ny) * 140.0 * swirlDir + _touchVelocityPx.dx * 0.25) *
                  strength;
          final pushY =
              (ny * 220.0 + nx * 140.0 * swirlDir + _touchVelocityPx.dy * 0.25) *
                  strength;
          p.velX = (p.velX + (pushX / width) * clampedDt * 8.0).clamp(-1.4, 1.4);
          p.velY = (p.velY + (pushY / height) * clampedDt * 8.0).clamp(-1.4, 1.4);
        }
      }

      p.step(
        effectiveDt,
        globalWindX: globalWindX +
            (p.isBackground ? -scrollSwirlX * 0.4 : scrollSwirlX * sin(p.phase)) +
            scrollGustSwirl * sin(p.phase * 1.7) * (p.isBackground ? 0.4 : 1.0),
        parallaxDeltaY: -parallaxNormY * parallaxFactor -
            scrollLiftNorm * (p.isBackground ? 0.45 : 1.0) * p.depth,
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

    // Advance brushed snow burst particles on the same shared Ticker.
    for (int i = burstParticles.length - 1; i >= 0; i--) {
      final bp = burstParticles[i];
      bp.step(clampedDt);
      if (bp.age >= bp.lifetime ||
          bp.y > height + 24.0 ||
          bp.x < -32.0 ||
          bp.x > width + 32.0) {
        burstParticles.removeAt(i);
      }
    }

    // Smoothly ease accumulated buckets & refill brushed buckets over ~20s.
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

/// Per-card 32-segment height-map state describing dynamically accumulated and
/// interactive brushable snow (`snowBuckets` normalized `0.0..1.0`) along a
/// card's top border.
class SnowTargetSurface {
  final Object key;
  Rect? Function(RenderBox overlayBox) boundsResolver;
  double borderRadius;
  double maxCapHeight;
  final int binCount;
  final List<double> snowBuckets;
  final List<double> targetSnowBuckets;
  final List<double> _refillTargetBuckets;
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
  })  : snowBuckets = List<double>.filled(binCount, 0.0),
        targetSnowBuckets = List<double>.filled(binCount, 0.0),
        _refillTargetBuckets = List<double>.filled(binCount, 0.0),
        bins = Float32List(binCount),
        targetBins = Float32List(binCount);

  void _syncBinsFromBuckets() {
    for (int i = 0; i < binCount; i++) {
      bins[i] = (snowBuckets[i] * maxCapHeight).clamp(0.0, maxCapHeight);
      targetBins[i] =
          (targetSnowBuckets[i] * maxCapHeight).clamp(0.0, maxCapHeight);
    }
  }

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
    if (maxCapHeight <= 0 || binCount <= 0) return;
    final normCenter = normalizedX.clamp(0.0, 1.0);
    final normAmount = amount / maxCapHeight;
    // Scale Gaussian neighborhood across 32 buckets so drifts stay wide and organic.
    final sigma = binCount >= 28 ? 2.6 : 1.25;
    final centerIdx = normCenter * (binCount - 1);
    final radiusIdx = (sigma * 2.5).ceil();
    final start = max(0, centerIdx.floor() - radiusIdx);
    final end = min(binCount - 1, centerIdx.ceil() + radiusIdx);

    for (int idx = start; idx <= end; idx++) {
      final d = idx - centerIdx;
      final weight = exp(-0.5 * (d * d) / (sigma * sigma)) * 0.56;
      if (weight <= 0.01) continue;
      final t = binCount > 1 ? idx / (binCount - 1) : 0.5;
      // Smooth sine envelope so outer corners taper organically toward 0.
      final edgeTaper = pow(sin(pi * t).clamp(0.0, 1.0), 0.55).toDouble();
      final next = (targetSnowBuckets[idx] + normAmount * weight)
          .clamp(0.0, edgeTaper);
      targetSnowBuckets[idx] = next;
      if (next > _refillTargetBuckets[idx]) {
        _refillTargetBuckets[idx] = next;
      }
      targetBins[idx] = next * maxCapHeight;
    }
  }

  /// Spatially clears/brushes snow buckets around [normalizedX] (`0..1`) with
  /// a soft Gaussian falloff across [radiusPx] of [cardWidth], preserving a
  /// target level for gradual refill over ~20 seconds.
  double brushAt({
    required double normalizedX,
    required double cardWidth,
    double radiusPx = 36.0,
    double strength = 0.90,
  }) {
    if (cardWidth <= 1.0 || binCount <= 1) return 0.0;
    final centerNorm = normalizedX.clamp(0.0, 1.0);
    final sigma = max(radiusPx * 0.55, 8.0);
    final cutoff = radiusPx * 1.5;
    var totalCleared = 0.0;

    for (int i = 0; i < binCount; i++) {
      final bucketNorm = i / (binCount - 1);
      final distPx = (bucketNorm - centerNorm).abs() * cardWidth;
      if (distPx > cutoff) continue;
      final weight = exp(-0.5 * (distPx * distPx) / (sigma * sigma));
      if (weight <= 0.02) continue;

      final current = max(snowBuckets[i], targetSnowBuckets[i]);
      if (current > _refillTargetBuckets[i]) {
        _refillTargetBuckets[i] = current;
      }
      if (snowBuckets[i] <= 0.001 && targetSnowBuckets[i] <= 0.001) {
        continue;
      }

      final clearFraction = (strength * weight).clamp(0.0, 1.0);
      final removed = snowBuckets[i] * clearFraction;
      totalCleared += removed;
      final remainingCurrent = snowBuckets[i] * (1.0 - clearFraction);
      final remainingTarget = targetSnowBuckets[i] * (1.0 - clearFraction);
      snowBuckets[i] = remainingCurrent < 0.02 ? 0.0 : remainingCurrent;
      targetSnowBuckets[i] = remainingTarget < 0.02 ? 0.0 : remainingTarget;
    }

    if (totalCleared > 0.001) {
      _syncBinsFromBuckets();
      repaintTick.value++;
    }
    return totalCleared;
  }

  void stepRelaxation(double dtSeconds) {
    var changed = false;
    final lerpRate = (dtSeconds * 5.2).clamp(0.04, 0.35);
    final refillStep =
        dtSeconds / SnowAccumulationController.refillDurationSeconds;

    for (int i = 0; i < binCount; i++) {
      if (_refillTargetBuckets[i] > targetSnowBuckets[i]) {
        targetSnowBuckets[i] =
            min(_refillTargetBuckets[i], targetSnowBuckets[i] + refillStep)
                .clamp(0.0, 1.0);
      }
      final prev = snowBuckets[i];
      final diff = targetSnowBuckets[i] - prev;
      if (diff.abs() > 0.002) {
        snowBuckets[i] = (prev + diff * lerpRate).clamp(0.0, 1.0);
        changed = true;
      } else if (targetSnowBuckets[i] == 0.0 && prev > 0.0) {
        snowBuckets[i] = 0.0;
        changed = true;
      }
    }

    if (changed) {
      _syncBinsFromBuckets();
      repaintTick.value++;
    }
  }

  void reset() {
    var hadSnow = false;
    for (int i = 0; i < binCount; i++) {
      if (snowBuckets[i] > 0.0 ||
          targetSnowBuckets[i] > 0.0 ||
          _refillTargetBuckets[i] > 0.0) {
        hadSnow = true;
      }
      snowBuckets[i] = 0.0;
      targetSnowBuckets[i] = 0.0;
      _refillTargetBuckets[i] = 0.0;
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

class BurstSnowParticle {
  double x;
  double y;
  double vx;
  double vy;
  final double gravity;
  final double radius;
  double age = 0.0;
  final double lifetime;
  final double opacity;

  BurstSnowParticle({
    required this.x,
    required this.y,
    required this.vx,
    required this.vy,
    required this.gravity,
    required this.radius,
    required this.lifetime,
    required this.opacity,
  });

  void step(double dtSeconds) {
    age += dtSeconds;
    vx *= pow(0.18, dtSeconds).toDouble();
    vy += gravity * dtSeconds;
    x += vx * dtSeconds;
    y += vy * dtSeconds;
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
  double velX = 0.0;
  double velY = 0.0;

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
    y += (speedY + velY) * dtSeconds + parallaxDeltaY;
    phase += swayFrequency * dtSeconds;
    x += (sin(phase) * swayAmplitude +
            velX +
            globalWindX * (isBackground ? 0.6 : 1.15)) *
        dtSeconds;
    final damp = pow(0.06, dtSeconds).toDouble();
    velX *= damp;
    velY *= damp;
    if (velX.abs() < 0.0005) velX = 0.0;
    if (velY.abs() < 0.0005) velY = 0.0;
    if (x < -0.03) x = 1.03;
    if (x > 1.03) x = -0.03;
  }

  void respawnAtTop(Random rng) {
    y = -0.03 - rng.nextDouble() * 0.05;
    x = rng.nextDouble();
    phase = rng.nextDouble() * pi * 2;
    velX = 0.0;
    velY = 0.0;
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
  final Widget? backgroundOverlay;
  final SnowAccumulationController? controller;
  final ValueListenable<bool>? pausedListenable;
  final ValueListenable<int>? resumeEpochListenable;

  const ChristmasSnowOverlay({
    super.key,
    required this.enabled,
    required this.child,
    this.backdrop,
    this.backgroundOverlay,
    this.controller,
    this.pausedListenable,
    this.resumeEpochListenable,
  });

  /// Returns the nearest active [SnowAccumulationController], if any.
  static SnowAccumulationController? maybeControllerOf(BuildContext context) =>
      _SnowAccumulationScope.maybeOf(context);

  @override
  State<ChristmasSnowOverlay> createState() => _ChristmasSnowOverlayState();
}

class _ChristmasSnowOverlayState extends State<ChristmasSnowOverlay>
    with WidgetsBindingObserver {
  final GlobalKey _overlayKey = GlobalKey();
  late SnowAccumulationController _controller;
  late bool _ownsController;
  Ticker? _ticker;
  Duration? _lastElapsed;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _ownsController = widget.controller == null;
    _controller = widget.controller ?? SnowAccumulationController();
    _ticker = Ticker(_onTick, debugLabel: 'ChristmasSnowOverlay');
    _syncTicker();
  }

  @override
  void didChangeMetrics() {
    super.didChangeMetrics();
    if (!mounted || !widget.enabled) return;
    _controller.frameNotifier.value++;
  }

  void _onTick(Duration elapsed) {
    if (!mounted || !widget.enabled) {
      return;
    }
    final prev = _lastElapsed;
    _lastElapsed = elapsed;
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

  /// Feeds vertical scroll deltas (`ScrollUpdateNotification.scrollDelta`) into
  /// the snow simulation so scrolling gusts / lifts nearby flakes; the impulse
  /// is damped back to the normal fall speed inside `stepFrame`. Never consumes
  /// the notification and allocates nothing per event.
  bool _handleScrollNotification(ScrollNotification notification) {
    if (!widget.enabled) return false;
    if (notification is ScrollUpdateNotification) {
      final isHorizontal = notification.metrics.axis == Axis.horizontal;
      _controller.notifyScrollActivity(
        isHorizontal: isHorizontal,
        deltaPixels: isHorizontal ? 0.0 : (notification.scrollDelta ?? 0.0),
      );
    } else if (notification is OverscrollNotification &&
        notification.metrics.axis == Axis.vertical) {
      _controller.notifyScrollActivity(
        isHorizontal: false,
        deltaPixels: notification.overscroll,
      );
    }
    return false;
  }

  void _syncTicker() {
    if (!mounted) return;
    _controller.targetSpeedScale = 1.0;
    _controller.targetOpacityScale = 1.0;

    final shouldRun = widget.enabled;
    final ticker = _ticker;
    if (ticker == null) return;
    if (shouldRun && !ticker.isActive) {
      _lastElapsed = null;
      ticker.start();
    } else if (!shouldRun && ticker.isActive) {
      _lastElapsed = null;
      _controller.clearTouchPointer();
      ticker.stop(canceled: true);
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
      if (widget.backdrop == null && widget.backgroundOverlay == null) {
        return widget.child;
      }
      return Stack(
        fit: StackFit.expand,
        children: [
          if (widget.backdrop != null)
            Positioned.fill(
              key: const ValueKey<String>('christmas-snow-backdrop-slot'),
              child: widget.backdrop!,
            ),
          if (widget.backgroundOverlay != null)
            Positioned.fill(
              key: const ValueKey<String>('christmas-snow-bg-overlay-slot'),
              child: IgnorePointer(child: widget.backgroundOverlay!),
            ),
          KeyedSubtree(
            key: const ValueKey<String>('christmas-snow-child-slot'),
            child: widget.child,
          ),
        ],
      );
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final foregroundSnowLayer = Positioned.fill(
      child: IgnorePointer(
        child: RepaintBoundary(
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
    );

    return _SnowAccumulationScope(
      controller: _controller,
      child: Listener(
        key: const ValueKey<String>('christmas-snow-wind-listener'),
        behavior: HitTestBehavior.translucent,
        onPointerDown: (event) {
          _controller.updateTouchPointer(event.localPosition);
        },
        onPointerMove: (event) {
          _controller.updateTouchPointer(
            event.localPosition,
            delta: event.delta,
          );
          if (_controller.targets.isNotEmpty) {
            _controller.brushTargetAtOverlayPoint(
              overlayPosition: event.localPosition,
              deltaX: event.delta.dx,
              deltaY: event.delta.dy,
              pointerId: event.pointer,
              timeStamp: event.timeStamp,
            );
          }
        },
        onPointerUp: (_) => _controller.clearTouchPointer(),
        onPointerCancel: (_) => _controller.clearTouchPointer(),
        child: Stack(
          key: _overlayKey,
          fit: StackFit.expand,
          children: [
            if (widget.backdrop != null)
              Positioned.fill(
                key: const ValueKey<String>('christmas-snow-backdrop-slot'),
                child: widget.backdrop!,
              ),
            if (widget.backgroundOverlay != null)
              Positioned.fill(
                key: const ValueKey<String>('christmas-snow-bg-overlay-slot'),
                child: IgnorePointer(child: widget.backgroundOverlay!),
              ),
            if (isIOSPlatform)
              Positioned.fill(
                child: IgnorePointer(
                  child: RepaintBoundary(
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        CustomPaint(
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
                        CustomPaint(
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
                      ],
                    ),
                  ),
                ),
              ),
            if (!isIOSPlatform)
              Positioned.fill(
                child: IgnorePointer(
                  child: RepaintBoundary(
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
            // On iOS, keep ALL snowfall CustomPaint layers strictly BELOW
            // widget.child (which contains native UiKitView glass bars) so
            // Flutter never allocates per-frame FlutterOverlayView Metal
            // compositing surfaces over native platform views.
            NotificationListener<ScrollNotification>(
              key: const ValueKey<String>('christmas-snow-scroll-listener'),
              onNotification: _handleScrollNotification,
              child: widget.child,
            ),
            if (!isIOSPlatform) foregroundSnowLayer,
          ],
        ),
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
        ? (isBg ? const Color(0xFFDDEBF8) : Colors.white)
        : (isBg ? const Color(0xFFC5DCF2) : const Color(0xFFD8E8F8));
    final opScale = controller.opacityScale.clamp(0.15, 1.0);

    final flakePaint = Paint()..style = PaintingStyle.fill;

    for (final p in controller.particles) {
      if (p.isBackground != isBg) continue;
      final center = Offset(p.x * size.width, p.y * size.height);
      final rawAlpha = isDark
          ? (isBg ? p.opacity * 0.72 : p.opacity * 0.88)
          : (isBg ? p.opacity * 0.65 : p.opacity * 0.78);
      final alpha = (rawAlpha * opScale).clamp(0.0, 0.85);
      if (alpha <= 0.01) continue;

      flakePaint.color = baseColor.withValues(alpha: alpha);
      canvas.drawCircle(center, p.radius, flakePaint);
    }

    if (!isBg && controller.burstParticles.isNotEmpty) {
      for (final bp in controller.burstParticles) {
        final lifeProgress = (bp.age / bp.lifetime).clamp(0.0, 1.0);
        final fade = 1.0 - lifeProgress * lifeProgress;
        final alpha = (bp.opacity * fade * opScale).clamp(0.0, 0.90);
        if (alpha <= 0.01) continue;
        flakePaint.color = baseColor.withValues(alpha: alpha);
        canvas.drawCircle(Offset(bp.x, bp.y), bp.radius, flakePaint);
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
  int? _activeBrushPointer;
  Duration? _lastBurstTimeStamp;

  bool get _isEffectivelyEnabled =>
      widget.enabled && !UserProfilePrefs.activeMinimalistModeEnabled;

  void _handlePointerMove(PointerMoveEvent event) {
    final surface = _surface;
    final controller = _attachedController;
    if (surface == null || controller == null) return;
    if (_activeBrushPointer != null && _activeBrushPointer != event.pointer) {
      return;
    }
    final local = event.localPosition;
    // Top edge brush zone: `top -12px` to `top + 36px` so finger wipes near
    // the card header/top cap feel forgiving while vertical scroll stays free.
    if (local.dy < -12.0 || local.dy > 36.0) return;
    // Only brush on predominantly horizontal motion so vertical scroll is untouched.
    if (event.delta.dx.abs() < 0.8 ||
        event.delta.dx.abs() < event.delta.dy.abs() * 0.70) {
      return;
    }
    final cardBox = _cardKey.currentContext?.findRenderObject() as RenderBox?;
    if (cardBox == null || !cardBox.hasSize) return;
    final width = cardBox.size.width;
    if (width <= 8.0) return;

    _activeBrushPointer = event.pointer;
    final dtSec =
        (_lastBurstTimeStamp != null && event.timeStamp > _lastBurstTimeStamp!)
            ? ((event.timeStamp - _lastBurstTimeStamp!).inMicroseconds /
                    1000000.0)
                .clamp(0.008, 0.05)
            : 0.016;
    final velocityX = (event.delta.dx / dtSec).clamp(-420.0, 420.0);

    final shouldThrottleBurst = _lastBurstTimeStamp != null &&
        (event.timeStamp - _lastBurstTimeStamp!).inMilliseconds < 45;
    final cleared = controller.brushSurfacePoint(
      surface: surface,
      cardLocalPosition: local,
      cardWidth: width,
      velocityX: velocityX,
      overlayPosition: null,
      pointerId: event.pointer,
      timeStamp: event.timeStamp,
      emitBurst: !shouldThrottleBurst,
    );
    if (cleared > 0.015 && !shouldThrottleBurst) {
      _lastBurstTimeStamp = event.timeStamp;
    }
  }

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
    // and page transitions. Wrap with a passive translucent Listener (never a
    // competing GestureDetector) so horizontal brushing works instantaneously
    // without blocking vertical scroll or card taps.
    return _SnowCardAncestorScope(
      child: Listener(
        key: const ValueKey<String>('snow-card-brush-listener'),
        behavior: HitTestBehavior.translucent,
        onPointerMove: _handlePointerMove,
        onPointerUp: (e) {
          if (_activeBrushPointer == e.pointer) _activeBrushPointer = null;
        },
        onPointerCancel: (e) {
          if (_activeBrushPointer == e.pointer) _activeBrushPointer = null;
        },
        child: Stack(
          key: _cardKey,
          fit: StackFit.passthrough,
          clipBehavior: Clip.hardEdge,
          children: [
            widget.child,
            Positioned.fill(
              child: IgnorePointer(
                child: ClipRRect(
                  key: const ValueKey<String>('snow-accumulating-cap-clip'),
                  borderRadius: widget.borderRadius,
                  clipBehavior: Clip.antiAlias,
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

    // Exact normalized pill/card RRect matching BoxDecoration & ClipRRect
    // (automatically scales oversized stadium radii like 999 to height/2).
    final cardRRect = borderRadius.toRRect(Offset.zero & size).scaleRadii();
    // Proportionally cap snow height on compact header pills (32–42px) so
    // holiday snow stays crisp along the top rim without overflowing or
    // overlapping centered pill text.
    final effectiveMaxCap = min(
      maxCapHeight,
      max(3.0, size.height * 0.19),
    ).clamp(2.5, maxCapHeight);
    final heightScale =
        maxCapHeight > 0.001 ? (effectiveMaxCap / maxCapHeight) : 1.0;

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
        final cornerEase = pow(sin(pi * t).clamp(0.0, 1.0), 0.58).toDouble();
        final d = (depths[i] * heightScale * scaleY * cornerEase)
            .clamp(0.0, effectiveMaxCap);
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

    final mainPath = buildDriftPath(1.0, size.height <= 44.0 ? 0.45 : 0.8);
    final innerHighlightPath = buildDriftPath(0.56, 0.2);

    // 1. Soft GPU-friendly layered drop shadow beneath the snow drift
    //    (avoids MaskFilter.blur raster flicker on Impeller during scrolling).
    final outerShadowPaint = Paint()
      ..color = Colors.black.withValues(alpha: isDark ? 0.16 : 0.06)
      ..style = PaintingStyle.fill;
    canvas.save();
    canvas.translate(0, size.height <= 44.0 ? 1.2 : 2.0);
    canvas.drawPath(mainPath, outerShadowPaint);
    canvas.restore();

    final innerShadowPaint = Paint()
      ..color = Colors.black.withValues(alpha: isDark ? 0.22 : 0.09)
      ..style = PaintingStyle.fill;
    canvas.save();
    canvas.translate(0, size.height <= 44.0 ? 0.6 : 1.0);
    canvas.drawPath(mainPath, innerShadowPaint);
    canvas.restore();

    // 2. Primary multi-stop snow-white to soft ice-blue gradient fill
    final fillRect = Rect.fromLTWH(0, 0, size.width, effectiveMaxCap + 2.0);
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
