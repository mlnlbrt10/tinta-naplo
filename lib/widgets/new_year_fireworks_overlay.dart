import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import 'tinta_liquid_glass.dart';

/// Festive OLED-friendly New Year fireworks overlay active from Dec 31 through
/// the end of the 1st week of January (Jan 7 inclusive), or when previewed via
/// Developer Options (`devHomeCardPreviewMode == 'new_year'`).
class NewYearFireworksOverlay extends StatefulWidget {
  final Widget child;
  final bool enabled;
  final DateTime? nowOverride;
  final ValueListenable<bool>? pausedListenable;

  const NewYearFireworksOverlay({
    super.key,
    required this.child,
    this.enabled = true,
    this.nowOverride,
    this.pausedListenable,
  });

  /// Controls automatic date-driven activation in [ChristmasAndBackgroundOverlay].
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
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  final math.Random _rng = math.Random();
  final List<_FireworkBurst> _bursts = <_FireworkBurst>[];
  late final ValueNotifier<int> _paintTick = ValueNotifier<int>(0);
  Ticker? _ticker;
  Duration? _lastElapsed;
  double _spawnCooldown = 0.35;
  AppLifecycleState? _lifecycleState;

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
    if (MediaQuery.maybeDisableAnimationsOf(context) == true) return false;
    if (!TickerMode.valuesOf(context).enabled) return false;
    if (_lifecycleState != null &&
        _lifecycleState != AppLifecycleState.resumed) {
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
    widget.pausedListenable?.addListener(_syncTicker);
    _ticker = createTicker(_onTick);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncTicker();
  }

  @override
  void didUpdateWidget(covariant NewYearFireworksOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pausedListenable != widget.pausedListenable) {
      oldWidget.pausedListenable?.removeListener(_syncTicker);
      widget.pausedListenable?.addListener(_syncTicker);
    }
    if (!widget.enabled && _bursts.isNotEmpty) {
      _bursts.clear();
      _paintTick.value++;
    }
    _syncTicker();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _lifecycleState = state;
    _syncTicker();
  }

  void _syncTicker() {
    if (!mounted) return;
    final active = _shouldAnimate;
    if (active) {
      if (_ticker != null && !_ticker!.isActive) {
        _lastElapsed = null;
        _ticker!.start();
      }
    } else {
      if (_ticker != null && _ticker!.isActive) {
        _ticker!.stop();
      }
      _lastElapsed = null;
    }
  }

  void _spawnBurst() {
    final centerX = 0.14 + _rng.nextDouble() * 0.72;
    final centerY = 0.10 + _rng.nextDouble() * 0.34;
    final color = _palette[_rng.nextInt(_palette.length)];
    final secondaryColor = _rng.nextBool()
        ? const Color(0xFFFFF8E1)
        : _palette[_rng.nextInt(_palette.length)];
    final sparkCount = 16 + _rng.nextInt(12);
    final sparks = <_FireworkSpark>[];
    final maxRadius = 0.09 + _rng.nextDouble() * 0.075;
    for (int i = 0; i < sparkCount; i++) {
      final baseAngle = (math.pi * 2.0 * i) / sparkCount;
      final angle = baseAngle + (_rng.nextDouble() - 0.5) * 0.22;
      final speed = maxRadius * (0.55 + _rng.nextDouble() * 0.55);
      sparks.add(
        _FireworkSpark(
          angle: angle,
          speed: speed,
          size: 1.5 + _rng.nextDouble() * 1.4,
          color: i.isEven ? color : secondaryColor,
          twinkleOffset: _rng.nextDouble() * math.pi * 2.0,
        ),
      );
    }
    _bursts.add(
      _FireworkBurst(
        center: Offset(centerX, centerY),
        age: 0.0,
        duration: 1.45 + _rng.nextDouble() * 0.55,
        sparks: sparks,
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
    if (_spawnCooldown <= 0.0 && _bursts.length < 4) {
      _spawnBurst();
      _spawnCooldown = 0.65 + _rng.nextDouble() * 0.95;
    }

    for (int i = _bursts.length - 1; i >= 0; i--) {
      final burst = _bursts[i];
      burst.age += dt;
      if (burst.age >= burst.duration) {
        _bursts.removeAt(i);
      }
    }
    _paintTick.value++;
  }

  @override
  void dispose() {
    widget.pausedListenable?.removeListener(_syncTicker);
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
    if (!widget.enabled) return widget.child;
    return Stack(
      fit: StackFit.expand,
      children: [
        widget.child,
        Positioned.fill(
          child: IgnorePointer(
            key: const ValueKey<String>('new-year-fireworks-overlay'),
            child: RepaintBoundary(
              child: CustomPaint(
                painter: _NewYearFireworksPainter(
                  bursts: _bursts,
                  repaint: _paintTick,
                ),
                size: Size.infinite,
              ),
            ),
          ),
        ),
      ],
    );
  }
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

class _FireworkBurst {
  final Offset center;
  double age;
  final double duration;
  final List<_FireworkSpark> sparks;

  _FireworkBurst({
    required this.center,
    required this.age,
    required this.duration,
    required this.sparks,
  });
}

class _NewYearFireworksPainter extends CustomPainter {
  final List<_FireworkBurst> bursts;

  _NewYearFireworksPainter({
    required this.bursts,
    required Listenable repaint,
  }) : super(repaint: repaint);

  @override
  void paint(Canvas canvas, Size size) {
    if (bursts.isEmpty || size.isEmpty) return;
    final minDim = math.min(size.width, size.height);
    final paint = Paint()..strokeCap = StrokeCap.round;

    for (final burst in bursts) {
      final t = (burst.age / burst.duration).clamp(0.0, 1.0);
      final easeOut = 1.0 - math.pow(1.0 - t, 2.7).toDouble();
      final tailEase =
          1.0 - math.pow(1.0 - math.max(0.0, t - 0.14), 2.5).toDouble();
      final alpha = (t < 0.15 ? (t / 0.15) : (1.0 - (t - 0.15) / 0.85))
          .clamp(0.0, 1.0);
      final cx = burst.center.dx * size.width;
      final cy = burst.center.dy * size.height;
      final gravityY = t * t * minDim * 0.085;
      final tailGravityY =
          math.max(0.0, t - 0.14) * math.max(0.0, t - 0.14) * minDim * 0.085;

      if (t < 0.22) {
        final flashAlpha = ((1.0 - t / 0.22) * 0.28).clamp(0.0, 0.28);
        paint
          ..style = PaintingStyle.fill
          ..color = const Color(0xFFFFF8E1).withValues(alpha: flashAlpha);
        canvas.drawCircle(Offset(cx, cy), minDim * 0.028 * (0.4 + t), paint);
      }

      for (final spark in burst.sparks) {
        final dx = math.cos(spark.angle) * spark.speed * minDim;
        final dy = math.sin(spark.angle) * spark.speed * minDim;
        final head = Offset(cx + dx * easeOut, cy + dy * easeOut + gravityY);
        final tail =
            Offset(cx + dx * tailEase, cy + dy * tailEase + tailGravityY);
        final twinkle = 0.65 +
            0.35 * math.sin(burst.age * 16.0 + spark.twinkleOffset);
        final sparkAlpha = (alpha * twinkle * 0.62).clamp(0.0, 0.62);
        if (sparkAlpha <= 0.01) continue;

        paint
          ..style = PaintingStyle.stroke
          ..strokeWidth = spark.size * 0.85
          ..color = spark.color.withValues(alpha: sparkAlpha * 0.65);
        canvas.drawLine(tail, head, paint);

        paint
          ..style = PaintingStyle.fill
          ..color = spark.color.withValues(alpha: sparkAlpha);
        canvas.drawCircle(head, spark.size, paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _NewYearFireworksPainter oldDelegate) => false;
}
