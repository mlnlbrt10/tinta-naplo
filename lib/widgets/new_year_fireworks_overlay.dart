import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import 'tinta_liquid_glass.dart';

/// Festive OLED-friendly New Year fireworks overlay active from Dec 31 through
/// the end of the 1st week of January (Jan 7 inclusive), or when previewed via
/// Developer Options (`devHomeCardPreviewMode == 'new_year'`).
///
/// Renders ascending rockets with glowing trails that burst into twinkling
/// sparks while casting a subtle radial ambient glow onto the background.
class NewYearFireworksOverlay extends StatefulWidget {
  final Widget child;
  final bool enabled;
  final bool inBackground;
  final DateTime? nowOverride;
  final ValueListenable<bool>? pausedListenable;
  final ValueListenable<int>? resumeEpochListenable;

  const NewYearFireworksOverlay({
    super.key,
    this.child = const SizedBox.shrink(),
    this.enabled = true,
    this.inBackground = true,
    this.nowOverride,
    this.pausedListenable,
    this.resumeEpochListenable,
  });

  /// Controls automatic date-driven activation in `HomeScreen`.
  /// Defaults to `true` in production; tests can set `false` so unrelated
  /// `pumpAndSettle()` calls do not hang between Dec 31 and Jan 7.
  static bool autoSeasonEnabled = true;

  /// Returns `true` from December 31 through January 7 inclusive.
  static bool isFireworksSeason(DateTime date) {
    final local = date.toLocal();
    return (local.month == DateTime.december && local.day == 31) ||
        (local.month == DateTime.january && local.day <= 7);
  }

  @override
  State<NewYearFireworksOverlay> createState() =>
      _NewYearFireworksOverlayState();
}

class _NewYearFireworksOverlayState extends State<NewYearFireworksOverlay>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver, RouteAware {
  final math.Random _rng = math.Random();
  final List<_FireworkShell> _fireworks = <_FireworkShell>[];
  late final ValueNotifier<int> _paintTick = ValueNotifier<int>(0);
  Ticker? _ticker;
  Duration? _lastElapsed;
  double _spawnCooldown = 0.25;
  AppLifecycleState? _lifecycleState;
  ModalRoute<void>? _subscribedRoute;
  bool _routeCovered = false;
  bool _postFrameResyncScheduled = false;

  static const int _maxConcurrentFireworks = 4;

  static const List<Color> _palette = <Color>[
    Color(0xFFFFD54F), // Warm gold
    Color(0xFFFF8A65), // Coral champagne
    Color(0xFF4FC3F7), // Ice cyan
    Color(0xFFF48FB1), // Rose sparkle
    Color(0xFFA5D6A7), // Mint spark
    Color(0xFFCE93D8), // Soft violet
    Color(0xFFFFF8E1), // Starlight white
  ];

  bool get _shouldAnimate {
    if (!widget.enabled) return false;
    if (!mounted) return false;
    if (_routeCovered) return false;
    if (MediaQuery.maybeDisableAnimationsOf(context) == true) return false;
    if (!TickerMode.valuesOf(context).enabled) return false;
    final lifecycle = WidgetsBinding.instance.lifecycleState ?? _lifecycleState;
    if (lifecycle != null && lifecycle != AppLifecycleState.resumed) {
      return false;
    }
    if (!TintaLiquidGlassManager.isAppForeground) return false;
    if (TintaLiquidGlassManager.backgroundEffectsPaused.value) return false;
    if (TintaLiquidGlassManager.modalOverlayOpen.value) return false;
    if (widget.pausedListenable?.value == true) return false;
    return true;
  }

  @override
  void initState() {
    super.initState();
    _lifecycleState = WidgetsBinding.instance.lifecycleState;
    WidgetsBinding.instance.addObserver(this);
    TintaLiquidGlassManager.appForeground.addListener(_syncTicker);
    TintaLiquidGlassManager.backgroundEffectsPaused.addListener(_syncTicker);
    TintaLiquidGlassManager.modalOverlayOpen.addListener(_syncTicker);
    widget.pausedListenable?.addListener(_onPausedChanged);
    widget.resumeEpochListenable?.addListener(_onResumeEpoch);
    _ticker = createTicker(_onTick);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route != _subscribedRoute) {
      if (_subscribedRoute != null) {
        appRouteObserver.unsubscribe(this);
      }
      _subscribedRoute = route;
      if (route != null) {
        appRouteObserver.subscribe(this, route);
      }
    }
    _routeCovered = !(route?.isCurrent ?? true);
    _syncTicker();
    if (!_routeCovered && widget.enabled) {
      _schedulePostFrameResync();
    }
  }

  @override
  void didUpdateWidget(covariant NewYearFireworksOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pausedListenable != widget.pausedListenable) {
      oldWidget.pausedListenable?.removeListener(_onPausedChanged);
      widget.pausedListenable?.addListener(_onPausedChanged);
    }
    if (oldWidget.resumeEpochListenable != widget.resumeEpochListenable) {
      oldWidget.resumeEpochListenable?.removeListener(_onResumeEpoch);
      widget.resumeEpochListenable?.addListener(_onResumeEpoch);
    }
    if (!widget.enabled && _fireworks.isNotEmpty) {
      _fireworks.clear();
      _paintTick.value++;
    } else if (!oldWidget.enabled && widget.enabled && _fireworks.isEmpty) {
      _spawnCooldown = math.min(_spawnCooldown, 0.2);
    }
    _syncTicker();
  }

  @override
  void didPushNext() {
    _routeCovered = true;
    _syncTicker();
  }

  @override
  void didPopNext() {
    _routeCovered = false;
    _syncTicker();
    // Re-check on the next frame in case TickerMode or modalOverlayOpen
    // finishes clearing during the route pop teardown sequence.
    _schedulePostFrameResync();
  }

  void _onPausedChanged() {
    final paused = widget.pausedListenable?.value == true;
    if (!paused) {
      _routeCovered = false;
      _syncTicker();
      _schedulePostFrameResync();
    } else {
      _syncTicker();
    }
  }

  void _onResumeEpoch() {
    _routeCovered = false;
    _lifecycleState = WidgetsBinding.instance.lifecycleState;
    _syncTicker();
    _schedulePostFrameResync();
  }

  void _schedulePostFrameResync() {
    if (_postFrameResyncScheduled || !mounted) return;
    _postFrameResyncScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _postFrameResyncScheduled = false;
      if (!mounted) return;
      final route = _subscribedRoute;
      if (route != null) {
        _routeCovered = !route.isCurrent;
      }
      _syncTicker();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _lifecycleState = state;
    _syncTicker();
    if (state == AppLifecycleState.resumed) {
      _schedulePostFrameResync();
    }
  }

  void _syncTicker() {
    if (!mounted) return;
    final ticker = _ticker;
    if (ticker == null) return;
    final active = _shouldAnimate;
    if (active) {
      if (_fireworks.isEmpty && _spawnCooldown > 0.35) {
        _spawnCooldown = 0.2;
      }
      if (!ticker.isActive) {
        _lastElapsed = null;
        ticker.start();
      }
    } else {
      if (ticker.isActive) {
        ticker.stop();
      }
      _lastElapsed = null;
    }
  }

  void _spawnFirework() {
    final targetX = 0.14 + _rng.nextDouble() * 0.72;
    final targetY = 0.11 + _rng.nextDouble() * 0.33;
    final horizontalDrift = (_rng.nextDouble() - 0.5) * 0.14;
    final startX = (targetX + horizontalDrift).clamp(0.08, 0.92);
    final startY = 1.04;
    final color = _palette[_rng.nextInt(_palette.length)];
    final secondaryColor = _rng.nextBool()
        ? const Color(0xFFFFF8E1)
        : _palette[_rng.nextInt(_palette.length)];
    final doubleRing = _rng.nextDouble() < 0.35;
    final sparkCount = 20 + _rng.nextInt(14);
    final sparks = <_FireworkSpark>[];
    final maxRadius = 0.11 + _rng.nextDouble() * 0.08;

    for (int i = 0; i < sparkCount; i++) {
      final baseAngle = (math.pi * 2.0 * i) / sparkCount;
      final angle = baseAngle + (_rng.nextDouble() - 0.5) * 0.18;
      final speed = doubleRing && i.isOdd
          ? maxRadius * (0.44 + _rng.nextDouble() * 0.20)
          : maxRadius * (0.68 + _rng.nextDouble() * 0.42);
      sparks.add(
        _FireworkSpark(
          angle: angle,
          speed: speed,
          size: (doubleRing && i.isOdd ? 1.25 : 1.55) + _rng.nextDouble() * 1.2,
          color: i.isEven ? color : secondaryColor,
          twinkleOffset: _rng.nextDouble() * math.pi * 2.0,
        ),
      );
    }

    final trailEmbers = <_TrailEmber>[];
    final emberCount = 10 + _rng.nextInt(6);
    for (int i = 0; i < emberCount; i++) {
      trailEmbers.add(
        _TrailEmber(
          launchPoint: 0.08 + (i / emberCount) * 0.88,
          jitterX: (_rng.nextDouble() - 0.5) * 0.012,
          jitterY: (_rng.nextDouble() - 0.5) * 0.010,
          radius: 0.75 + _rng.nextDouble() * 1.05,
        ),
      );
    }

    _fireworks.add(
      _FireworkShell(
        start: Offset(startX, startY),
        apex: Offset(targetX, targetY),
        curveOffsetX: (_rng.nextDouble() - 0.5) * 0.04,
        primaryColor: color,
        secondaryColor: secondaryColor,
        age: 0.0,
        launchDuration: 0.58 + _rng.nextDouble() * 0.28,
        burstDuration: 1.60 + _rng.nextDouble() * 0.55,
        sparks: sparks,
        trailEmbers: trailEmbers,
        glowRadiusFactor: 0.44 + _rng.nextDouble() * 0.14,
      ),
    );
  }

  void _onTick(Duration elapsed) {
    if (!mounted || !_shouldAnimate) {
      _syncTicker();
      return;
    }
    final dt = _lastElapsed == null
        ? 0.016
        : ((elapsed - _lastElapsed!).inMicroseconds / 1000000.0)
            .clamp(0.001, 0.05);
    _lastElapsed = elapsed;

    _spawnCooldown -= dt;
    if (_spawnCooldown <= 0.0 && _fireworks.length < _maxConcurrentFireworks) {
      _spawnFirework();
      _spawnCooldown = 0.65 + _rng.nextDouble() * 0.90;
    }

    for (int i = _fireworks.length - 1; i >= 0; i--) {
      final shell = _fireworks[i];
      shell.age += dt;
      if (shell.age >= shell.totalDuration) {
        _fireworks.removeAt(i);
      }
    }
    _paintTick.value++;
  }

  @override
  void dispose() {
    if (_subscribedRoute != null) {
      appRouteObserver.unsubscribe(this);
      _subscribedRoute = null;
    }
    widget.pausedListenable?.removeListener(_onPausedChanged);
    widget.resumeEpochListenable?.removeListener(_onResumeEpoch);
    TintaLiquidGlassManager.appForeground.removeListener(_syncTicker);
    TintaLiquidGlassManager.backgroundEffectsPaused.removeListener(_syncTicker);
    TintaLiquidGlassManager.modalOverlayOpen.removeListener(_syncTicker);
    WidgetsBinding.instance.removeObserver(this);
    _ticker?.dispose();
    _paintTick.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Always register an unconditional dependency on TickerMode so returning
    // from pushed opaque routes (e.g. Settings) reliably triggers
    // didChangeDependencies() and resumes the fireworks ticker.
    TickerMode.valuesOf(context);
    if (!widget.enabled) return widget.child;

    final fireworksLayer = Positioned.fill(
      child: IgnorePointer(
        key: const ValueKey<String>('new-year-fireworks-overlay'),
        child: RepaintBoundary(
          child: CustomPaint(
            painter: _NewYearFireworksPainter(
              fireworks: _fireworks,
              repaint: _paintTick,
            ),
            size: Size.infinite,
          ),
        ),
      ),
    );

    return Stack(
      fit: StackFit.expand,
      children: widget.inBackground
          ? <Widget>[fireworksLayer, widget.child]
          : <Widget>[widget.child, fireworksLayer],
    );
  }
}

class _TrailEmber {
  final double launchPoint;
  final double jitterX;
  final double jitterY;
  final double radius;

  const _TrailEmber({
    required this.launchPoint,
    required this.jitterX,
    required this.jitterY,
    required this.radius,
  });
}

class _FireworkSpark {
  final double angle;
  final double speed;
  final double size;
  final Color color;
  final double twinkleOffset;

  const _FireworkSpark({
    required this.angle,
    required this.speed,
    required this.size,
    required this.color,
    required this.twinkleOffset,
  });
}

class _FireworkShell {
  final Offset start;
  final Offset apex;
  final double curveOffsetX;
  final Color primaryColor;
  final Color secondaryColor;
  double age;
  final double launchDuration;
  final double burstDuration;
  final List<_FireworkSpark> sparks;
  final List<_TrailEmber> trailEmbers;
  final double glowRadiusFactor;

  double get totalDuration => launchDuration + burstDuration;

  _FireworkShell({
    required this.start,
    required this.apex,
    required this.curveOffsetX,
    required this.primaryColor,
    required this.secondaryColor,
    required this.age,
    required this.launchDuration,
    required this.burstDuration,
    required this.sparks,
    required this.trailEmbers,
    required this.glowRadiusFactor,
  });

  /// Evaluates the rocket position in normalized coordinates along a gentle
  /// decelerating arc from [start] to [apex] for progress `u` in `[0, 1]`.
  Offset launchPositionAt(double u) {
    final t = u.clamp(0.0, 1.0);
    // Natural upward deceleration as the rocket climbs against gravity.
    final climb = 1.0 - math.pow(1.0 - t, 2.2).toDouble();
    final baseX = start.dx + (apex.dx - start.dx) * t;
    final curveX = math.sin(math.pi * t) * curveOffsetX;
    final y = start.dy + (apex.dy - start.dy) * climb;
    return Offset(baseX + curveX, y);
  }
}

class _NewYearFireworksPainter extends CustomPainter {
  final List<_FireworkShell> fireworks;

  _NewYearFireworksPainter({
    required this.fireworks,
    required Listenable repaint,
  }) : super(repaint: repaint);

  void _paintLaunchRocket(
    Canvas canvas,
    Size size,
    double minDim,
    _FireworkShell shell,
    Paint paint,
  ) {
    final u = (shell.age / shell.launchDuration).clamp(0.0, 1.0);
    final headNorm = shell.launchPositionAt(u);
    final head = Offset(headNorm.dx * size.width, headNorm.dy * size.height);
    final tailStartU = math.max(0.0, u - 0.24);

    // Tapered glowing rocket exhaust trail fading cleanly toward the bottom.
    final rocketFade = u > 0.90 ? (1.0 - (u - 0.90) / 0.10) : 1.0;
    const segments = 10;
    for (int i = 0; i < segments; i++) {
      final f0 = i / segments;
      final f1 = (i + 1) / segments;
      final p0Norm = shell.launchPositionAt(tailStartU + (u - tailStartU) * f0);
      final p1Norm = shell.launchPositionAt(tailStartU + (u - tailStartU) * f1);
      final p0 = Offset(p0Norm.dx * size.width, p0Norm.dy * size.height);
      final p1 = Offset(p1Norm.dx * size.width, p1Norm.dy * size.height);
      final segAlpha = (math.pow(f1, 1.8).toDouble() * 0.62 * rocketFade)
          .clamp(0.0, 0.62);
      if (segAlpha <= 0.01) continue;
      final segColor = Color.lerp(
        shell.primaryColor,
        const Color(0xFFFFF8E1),
        f1 * 0.72,
      )!;
      paint
        ..shader = null
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8 + f1 * 2.1
        ..color = segColor.withValues(alpha: segAlpha);
      canvas.drawLine(p0, p1, paint);
    }

    // Subtle rising sparks shed along the visible trail behind the rocket.
    for (final ember in shell.trailEmbers) {
      if (ember.launchPoint > u || ember.launchPoint < tailStartU - 0.08) {
        continue;
      }
      final distBehind = (u - ember.launchPoint).clamp(0.0, 0.34);
      final emberAlpha = ((1.0 - distBehind / 0.34) * 0.42 * rocketFade)
          .clamp(0.0, 0.42);
      if (emberAlpha <= 0.01) continue;
      final eNorm = shell.launchPositionAt(ember.launchPoint);
      final ePos = Offset(
        (eNorm.dx + ember.jitterX) * size.width,
        (eNorm.dy + ember.jitterY + distBehind * 0.025) * size.height,
      );
      paint
        ..shader = null
        ..style = PaintingStyle.fill
        ..color = shell.primaryColor.withValues(alpha: emberAlpha);
      canvas.drawCircle(ePos, ember.radius, paint);
    }

    // Soft halo around the ascending rocket head.
    final haloRadius = minDim * 0.045;
    final haloRect = Rect.fromCircle(center: head, radius: haloRadius);
    paint
      ..style = PaintingStyle.fill
      ..color = Colors.white
      ..shader = RadialGradient(
        colors: <Color>[
          const Color(0xFFFFF8E1).withValues(alpha: 0.38 * rocketFade),
          shell.primaryColor.withValues(alpha: 0.14 * rocketFade),
          shell.primaryColor.withValues(alpha: 0.0),
        ],
        stops: const <double>[0.0, 0.42, 1.0],
      ).createShader(haloRect);
    canvas.drawCircle(head, haloRadius, paint);

    // Hot white-gold rocket nose core.
    paint
      ..shader = null
      ..style = PaintingStyle.fill
      ..color = const Color(0xFFFFFDE7).withValues(alpha: 0.90 * rocketFade);
    canvas.drawCircle(head, 2.2, paint);
  }

  void _paintExplosionBurst(
    Canvas canvas,
    Size size,
    double minDim,
    _FireworkShell shell,
    Paint paint,
  ) {
    final burstAge = shell.age - shell.launchDuration;
    final t = (burstAge / shell.burstDuration).clamp(0.0, 1.0);
    final easeOut = 1.0 - math.pow(1.0 - t, 2.7).toDouble();
    final tailEase =
        1.0 - math.pow(1.0 - math.max(0.0, t - 0.14), 2.5).toDouble();
    final alpha =
        (t < 0.12 ? (t / 0.12) : (1.0 - (t - 0.12) / 0.88)).clamp(0.0, 1.0);
    final cx = shell.apex.dx * size.width;
    final cy = shell.apex.dy * size.height;
    final center = Offset(cx, cy);

    // Subtle radial ambient light cast onto the background during the burst.
    if (t < 0.90) {
      final glowEnvelope = t < 0.10
          ? (t / 0.10)
          : math.pow(1.0 - (t - 0.10) / 0.80, 1.7).toDouble();
      final glowAlpha = (glowEnvelope * 0.21).clamp(0.0, 0.21);
      if (glowAlpha > 0.004) {
        final glowRadius =
            minDim * shell.glowRadiusFactor * (0.72 + 0.42 * easeOut);
        final glowRect = Rect.fromCircle(center: center, radius: glowRadius);
        paint
          ..style = PaintingStyle.fill
          ..color = Colors.white
          ..shader = RadialGradient(
            colors: <Color>[
              Color.lerp(shell.primaryColor, const Color(0xFFFFF8E1), 0.35)!
                  .withValues(alpha: glowAlpha),
              shell.primaryColor.withValues(alpha: glowAlpha * 0.46),
              shell.secondaryColor.withValues(alpha: glowAlpha * 0.16),
              shell.primaryColor.withValues(alpha: 0.0),
            ],
            stops: const <double>[0.0, 0.28, 0.62, 1.0],
          ).createShader(glowRect);
        canvas.drawCircle(center, glowRadius, paint);
      }
    }

    final gravityY = t * t * minDim * 0.092;
    final tailT = math.max(0.0, t - 0.14);
    final tailGravityY = tailT * tailT * minDim * 0.092;

    // Brief warm core detonation flash.
    if (t < 0.20) {
      final flashAlpha = ((1.0 - t / 0.20) * 0.34).clamp(0.0, 0.34);
      paint
        ..shader = null
        ..style = PaintingStyle.fill
        ..color = const Color(0xFFFFF8E1).withValues(alpha: flashAlpha);
      canvas.drawCircle(center, minDim * 0.032 * (0.45 + t * 1.6), paint);
    }

    // Sparks radiating outward with curved trails and gravity droop.
    paint.shader = null;
    for (final spark in shell.sparks) {
      final dx = math.cos(spark.angle) * spark.speed * minDim;
      final dy = math.sin(spark.angle) * spark.speed * minDim;
      final head = Offset(cx + dx * easeOut, cy + dy * easeOut + gravityY);
      final tail =
          Offset(cx + dx * tailEase, cy + dy * tailEase + tailGravityY);
      final twinkle =
          0.66 + 0.34 * math.sin(burstAge * 16.0 + spark.twinkleOffset);
      final sparkAlpha = (alpha * twinkle * 0.72).clamp(0.0, 0.72);
      if (sparkAlpha <= 0.01) continue;

      paint
        ..style = PaintingStyle.stroke
        ..strokeWidth = spark.size * 0.85
        ..color = spark.color.withValues(alpha: sparkAlpha * 0.62);
      canvas.drawLine(tail, head, paint);

      paint
        ..style = PaintingStyle.fill
        ..color = spark.color.withValues(alpha: sparkAlpha);
      canvas.drawCircle(head, spark.size, paint);
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (fireworks.isEmpty || size.isEmpty) return;
    final minDim = math.min(size.width, size.height);
    final paint = Paint()..strokeCap = StrokeCap.round;

    for (final shell in fireworks) {
      if (shell.age < shell.launchDuration) {
        _paintLaunchRocket(canvas, size, minDim, shell, paint);
      } else {
        _paintExplosionBurst(canvas, size, minDim, shell, paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _NewYearFireworksPainter oldDelegate) => false;
}
