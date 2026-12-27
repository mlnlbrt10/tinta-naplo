import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter/services.dart';

import '../providers/app_providers.dart';
import '../theme/minimalist_tokens.dart';
import '../utils/uwu_helper.dart';
import 'glass_card.dart';
import 'tinta_liquid_glass.dart';

enum _TintaRefreshPhase {
  idle,
  pulling,
  armed,
  refreshing,
  settling,
}

@immutable
class _TintaRefreshVisualState {
  final _TintaRefreshPhase phase;
  final double pullExtent;
  final double visibility;

  const _TintaRefreshVisualState({
    required this.phase,
    required this.pullExtent,
    required this.visibility,
  });

  static const idle = _TintaRefreshVisualState(
    phase: _TintaRefreshPhase.idle,
    pullExtent: 0.0,
    visibility: 0.0,
  );
}

/// Custom Tinta Napló pull-to-refresh wrapper replacing stock Material
/// [RefreshIndicator] across all scrollable screens.
///
/// Renders a sleek floating glass/pill capsule at the top of the viewport with:
/// - Progressive animated ink-arc indicator while pulling down
/// - Haptic medium tick upon crossing [displacement]
/// - Animated 3-dot ink-drop pulse wave while refreshing
/// - Spring expand/retract physics and zero child rebuilds during scrolling
class TintaPullToRefresh extends StatefulWidget {
  final Future<void> Function() onRefresh;
  final Widget child;
  final double displacement;
  final double edgeOffset;
  final ScrollNotificationPredicate notificationPredicate;
  final bool triggerOnEdgeOnly;

  const TintaPullToRefresh({
    super.key,
    required this.onRefresh,
    required this.child,
    this.displacement = 64.0,
    this.edgeOffset = 8.0,
    this.notificationPredicate = defaultScrollNotificationPredicate,
    this.triggerOnEdgeOnly = true,
  });

  @override
  State<TintaPullToRefresh> createState() => _TintaPullToRefreshState();
}

class _TintaPullToRefreshState extends State<TintaPullToRefresh>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  final ValueNotifier<_TintaRefreshVisualState> _visual =
      ValueNotifier<_TintaRefreshVisualState>(_TintaRefreshVisualState.idle);

  late final AnimationController _retractController;
  late final AnimationController _pulseController;
  AppLifecycleState? _lifecycleState;

  bool _armed = false;
  bool _isDragging = false;
  bool _isRefreshing = false;
  bool _triggeredHaptic = false;
  int _activePointers = 0;
  int? _pullingDepth;
  double _clampingPull = 0.0;
  double _pullExtent = 0.0;
  double _retractFromPull = 0.0;
  double _retractFromVisibility = 0.0;

  bool get _isAppForeground =>
      (_lifecycleState == null || _lifecycleState == AppLifecycleState.resumed) &&
      TintaLiquidGlassManager.isAppForeground;

  void _pauseAnimationsForExit() {
    if (_pulseController.isAnimating) {
      _pulseController.stop(canceled: false);
    }
    if (_retractController.isAnimating) {
      _retractController.stop(canceled: false);
    }
    if (!_isRefreshing && _visual.value != _TintaRefreshVisualState.idle) {
      _pullExtent = 0.0;
      _visual.value = _TintaRefreshVisualState.idle;
    }
  }

  void _onAppForegroundChanged() {
    if (!mounted) return;
    if (!TintaLiquidGlassManager.isAppForeground) {
      _pauseAnimationsForExit();
      return;
    }
    if (_isRefreshing && !_pulseController.isAnimating) {
      _pulseController.repeat();
    }
  }

  @override
  void initState() {
    super.initState();
    _lifecycleState = WidgetsBinding.instance.lifecycleState;
    WidgetsBinding.instance.addObserver(this);
    TintaLiquidGlassManager.appForeground.addListener(_onAppForegroundChanged);
    _retractController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 240),
    )..addListener(_onRetractTick);
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 960),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _lifecycleState = state;
    if (state != AppLifecycleState.resumed) {
      _pauseAnimationsForExit();
      return;
    }
    if (_isRefreshing && !_pulseController.isAnimating) {
      _pulseController.repeat();
    }
  }

  @override
  void dispose() {
    TintaLiquidGlassManager.appForeground.removeListener(
      _onAppForegroundChanged,
    );
    WidgetsBinding.instance.removeObserver(this);
    _retractController.removeListener(_onRetractTick);
    _retractController.dispose();
    _pulseController.dispose();
    _visual.dispose();
    super.dispose();
  }

  void _onRetractTick() {
    if (_isRefreshing || _isDragging) return;
    final t = Curves.easeOutCubic.transform(_retractController.value);
    final nextVis = lerpDouble(_retractFromVisibility, 0.0, t) ?? 0.0;
    final nextPull = lerpDouble(_retractFromPull, 0.0, t) ?? 0.0;
    if (_retractController.isCompleted || nextVis <= 0.002) {
      _pullExtent = 0.0;
      _visual.value = _TintaRefreshVisualState.idle;
    } else {
      _pullExtent = nextPull;
      _visual.value = _TintaRefreshVisualState(
        phase: _TintaRefreshPhase.settling,
        pullExtent: nextPull,
        visibility: nextVis,
      );
    }
  }

  void _beginRetract() {
    if (!mounted) return;
    final current = _visual.value;
    if (current.visibility <= 0.002) {
      _pullExtent = 0.0;
      _visual.value = _TintaRefreshVisualState.idle;
      return;
    }
    _retractFromPull = current.pullExtent;
    _retractFromVisibility = current.visibility;
    _retractController.forward(from: 0.0);
  }

  void _updatePullExtent(double rawOver) {
    final over = rawOver.clamp(0.0, 220.0);
    _pullExtent = over;
    if (_retractController.isAnimating) {
      _retractController.stop();
    }
    final threshold = math.max(24.0, widget.displacement);
    final ready = over >= threshold;
    if (ready && !_triggeredHaptic) {
      _triggeredHaptic = true;
      HapticFeedback.mediumImpact();
    } else if (!ready && _triggeredHaptic && over < threshold * 0.85) {
      _triggeredHaptic = false;
    }

    if (over <= 1.0) {
      _visual.value = _TintaRefreshVisualState.idle;
      return;
    }

    final vis = (over / (threshold * 0.42)).clamp(0.0, 1.0);
    _visual.value = _TintaRefreshVisualState(
      phase: ready ? _TintaRefreshPhase.armed : _TintaRefreshPhase.pulling,
      pullExtent: over,
      visibility: vis,
    );
  }

  Future<void> _startRefresh() async {
    if (_isRefreshing || !mounted) return;
    _isRefreshing = true;
    if (_retractController.isAnimating) {
      _retractController.stop();
    }
    _visual.value = _TintaRefreshVisualState(
      phase: _TintaRefreshPhase.refreshing,
      pullExtent: widget.displacement,
      visibility: 1.0,
    );
    if (_isAppForeground) {
      _pulseController.repeat();
    }

    try {
      await widget.onRefresh();
    } finally {
      _isRefreshing = false;
      _pulseController.stop();
      if (mounted) {
        _beginRetract();
      }
    }
  }

  void _handleDragRelease() {
    if (!_isDragging) return;
    final pulled = _pullExtent;
    _isDragging = false;
    _armed = false;
    _pullingDepth = null;
    _clampingPull = 0.0;
    _triggeredHaptic = false;

    if (_isRefreshing) return;
    if (pulled >= widget.displacement) {
      unawaited(_startRefresh());
    } else {
      _beginRetract();
    }
  }

  bool _onScrollNotification(ScrollNotification notification) {
    if (!widget.notificationPredicate(notification)) {
      return false;
    }
    if (notification.metrics.axis != Axis.vertical) {
      return false;
    }

    final metrics = notification.metrics;

    if (notification is ScrollStartNotification) {
      if (_isRefreshing) return false;
      final isUserDrag = notification.dragDetails != null;
      final atTopEdge = metrics.pixels <= metrics.minScrollExtent + 2.0;
      if (isUserDrag && (!widget.triggerOnEdgeOnly || atTopEdge)) {
        _armed = true;
        _isDragging = true;
        _pullingDepth = null;
        _clampingPull = 0.0;
        _triggeredHaptic = false;
      }
      return false;
    }

    if (notification is ScrollUpdateNotification) {
      if (_isRefreshing) return false;
      if (!widget.triggerOnEdgeOnly &&
          (!_armed || !_isDragging) &&
          notification.dragDetails != null &&
          metrics.pixels < metrics.minScrollExtent - 0.5) {
        _armed = true;
        _isDragging = true;
        _pullingDepth = notification.depth;
        _clampingPull = 0.0;
        _triggeredHaptic = false;
      }
      if (!_armed || !_isDragging) return false;

      if (notification.dragDetails == null) {
        // Finger lifted; BouncingScrollPhysics entered ballistic return.
        if (_pullingDepth == null || notification.depth == _pullingDepth) {
          _handleDragRelease();
        }
        return false;
      }

      final over = (metrics.minScrollExtent - metrics.pixels).clamp(0.0, 220.0);
      if (_pullingDepth == null) {
        if (over > 0.5) {
          _pullingDepth = notification.depth;
          _updatePullExtent(over);
        } else if (metrics.pixels > metrics.minScrollExtent + 16.0) {
          // User scrolled downward into the list; disarm until next top-edge drag.
          _armed = false;
          _isDragging = false;
          _beginRetract();
        }
      } else if (notification.depth == _pullingDepth) {
        _updatePullExtent(over);
      }
      return false;
    }

    if (notification is OverscrollNotification) {
      if (_isRefreshing) return false;
      if (!widget.triggerOnEdgeOnly &&
          (!_armed || !_isDragging) &&
          notification.dragDetails != null &&
          notification.overscroll < 0.0 &&
          metrics.pixels <= metrics.minScrollExtent + 2.0) {
        _armed = true;
        _isDragging = true;
        _pullingDepth = notification.depth;
        _clampingPull = 0.0;
        _triggeredHaptic = false;
      }
      if (!_armed || !_isDragging) return false;

      if (notification.dragDetails == null) {
        if (_pullingDepth == null || notification.depth == _pullingDepth) {
          _handleDragRelease();
        }
        return false;
      }

      if (notification.overscroll < 0.0) {
        _pullingDepth ??= notification.depth;
        if (notification.depth == _pullingDepth) {
          _clampingPull =
              (_clampingPull - notification.overscroll).clamp(0.0, 220.0);
          _updatePullExtent(_clampingPull);
        }
      }
      return false;
    }

    if (notification is UserScrollNotification) {
      if (notification.direction == ScrollDirection.idle && _isDragging) {
        if (_pullingDepth == null || notification.depth == _pullingDepth) {
          _handleDragRelease();
        }
      }
      return false;
    }

    if (notification is ScrollEndNotification) {
      if (_isDragging) {
        _handleDragRelease();
      } else if (!_isRefreshing) {
        _armed = false;
        _pullingDepth = null;
        _clampingPull = 0.0;
      }
      return false;
    }

    return false;
  }

  void _onPointerDown(PointerDownEvent _) {
    _activePointers++;
  }

  void _onPointerEnd() {
    _activePointers = math.max(0, _activePointers - 1);
    if (_activePointers == 0 && _isDragging && !_isRefreshing) {
      _handleDragRelease();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: _onPointerDown,
      onPointerUp: (_) => _onPointerEnd(),
      onPointerCancel: (_) => _onPointerEnd(),
      child: NotificationListener<ScrollNotification>(
        onNotification: _onScrollNotification,
        child: Stack(
          fit: StackFit.passthrough,
          clipBehavior: Clip.none,
          children: [
            widget.child,
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: IgnorePointer(
                child: ValueListenableBuilder<_TintaRefreshVisualState>(
                  valueListenable: _visual,
                  builder: (context, state, _) {
                    if (state.visibility <= 0.001) {
                      return const SizedBox.shrink();
                    }
                    return _TintaPullCapsule(
                      state: state,
                      displacement: widget.displacement,
                      edgeOffset: widget.edgeOffset,
                      pulseAnimation: _pulseController,
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TintaPullCapsule extends StatelessWidget {
  final _TintaRefreshVisualState state;
  final double displacement;
  final double edgeOffset;
  final Animation<double> pulseAnimation;

  const _TintaPullCapsule({
    required this.state,
    required this.displacement,
    required this.edgeOffset,
    required this.pulseAnimation,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final prefs = AppProvidersScope.maybeOf(context)?.settings.prefs;
    final min = MinimalistTokens.of(prefs);
    final uwuOn = prefs?.uwuModeEnabled ?? false;
    final useBlur = resolveLiquidGlassEnabled(prefs) && !min.enabled;

    final threshold = math.max(24.0, displacement);
    final progress = (state.pullExtent / threshold).clamp(0.0, 1.0);
    final isRefreshing = state.phase == _TintaRefreshPhase.refreshing;
    final isArmed = state.phase == _TintaRefreshPhase.armed;

    // Smooth rubber-band downward drop from tucked above top edge to resting pill offset.
    final restingTop = edgeOffset + 10.0;
    final extraRubber = isRefreshing
        ? 0.0
        : (math.max(0.0, state.pullExtent - threshold) * 0.16).clamp(0.0, 16.0);
    final translateY =
        (lerpDouble(-38.0, restingTop, Curves.easeOutCubic.transform(state.visibility)) ??
                restingTop) +
            extraRubber;
    final scale = (lerpDouble(0.84, 1.0, state.visibility) ?? 1.0) *
        (isArmed ? 1.035 : 1.0);

    final label = isRefreshing
        ? uwuLabel('Frissítés...', enabled: uwuOn)
        : (isArmed
            ? uwuLabel('Engedd el a frissítéshez', enabled: uwuOn)
            : uwuLabel('Húzd le a frissítéshez', enabled: uwuOn));

    final bgColor = isDark
        ? (min.enabled
            ? const Color(0xFF14161D)
            : const Color(0xFF12151E).withValues(alpha: useBlur ? 0.78 : 0.92))
        : (min.enabled
            ? Colors.white
            : Colors.white.withValues(alpha: useBlur ? 0.84 : 0.96));

    final borderColor = (isArmed || isRefreshing)
        ? scheme.primary.withValues(alpha: isDark ? 0.52 : 0.44)
        : scheme.onSurface.withValues(alpha: isDark ? 0.14 : 0.10);

    final pillBody = Container(
      key: const ValueKey<String>('tinta-pull-to-refresh-capsule'),
      height: 36,
      padding: const EdgeInsets.symmetric(horizontal: 13),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: borderColor,
          width: (isArmed || isRefreshing) ? 1.15 : 0.9,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          RepaintBoundary(
            child: SizedBox(
              width: 22,
              height: 18,
              child: isRefreshing
                  ? _TintaInkWaveDots(
                      animation: pulseAnimation,
                      color: scheme.primary,
                    )
                  : CustomPaint(
                      painter: TintaPullInkArcPainter(
                        progress: progress,
                        armed: isArmed,
                        accentColor: scheme.primary,
                        trackColor: scheme.onSurface.withValues(
                          alpha: isDark ? 0.16 : 0.12,
                        ),
                      ),
                    ),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            label,
            maxLines: 1,
            softWrap: false,
            style: theme.textTheme.labelMedium?.copyWith(
              fontSize: 12.2,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.1,
              color: (isArmed || isRefreshing)
                  ? scheme.primary
                  : scheme.onSurface.withValues(alpha: 0.84),
            ),
          ),
        ],
      ),
    );

    final vis = state.visibility.clamp(0.0, 1.0);
    final pillContentRow = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        RepaintBoundary(
          child: SizedBox(
            width: 22,
            height: 18,
            child: isRefreshing
                ? _TintaInkWaveDots(
                    animation: pulseAnimation,
                    color: scheme.primary,
                  )
                : CustomPaint(
                    painter: TintaPullInkArcPainter(
                      progress: progress,
                      armed: isArmed,
                      accentColor: scheme.primary,
                      trackColor: scheme.onSurface.withValues(
                        alpha: isDark ? 0.16 : 0.12,
                      ),
                    ),
                  ),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          label,
          maxLines: 1,
          softWrap: false,
          style: theme.textTheme.labelMedium?.copyWith(
            fontSize: 12.2,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.1,
            color: (isArmed || isRefreshing)
                ? scheme.primary
                : scheme.onSurface.withValues(alpha: 0.84),
          ),
        ),
      ],
    );

    final Widget surfacedPill;
    if (useBlur) {
      if (NativeIosLiquidGlassSurface.shouldUseNativeView) {
        surfacedPill = ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: SizedBox(
            key: const ValueKey<String>('tinta-pull-to-refresh-capsule'),
            height: 36,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Positioned.fill(
                  child: NativeIosLiquidGlassSurface(
                    borderRadius: BorderRadius.circular(999),
                    tintColor: scheme.primary,
                    tintOpacity: (isArmed || isRefreshing) ? 0.22 * vis : 0.12 * vis,
                    isCapsule: true,
                    isDark: isDark,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 13),
                  child: Opacity(opacity: vis, child: pillContentRow),
                ),
              ],
            ),
          ),
        );
      } else {
        surfacedPill = Container(
          key: const ValueKey<String>('tinta-pull-to-refresh-capsule'),
          height: 36,
          padding: const EdgeInsets.symmetric(horizontal: 13),
          decoration: BoxDecoration(
            color: (isDark ? const Color(0xFF121514) : bgColor)
                .withValues(alpha: (0.94 * vis).clamp(0.0, 1.0)),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: borderColor.withValues(alpha: borderColor.a * vis),
              width: (isArmed || isRefreshing) ? 1.15 : 0.9,
            ),
          ),
          child: Opacity(opacity: vis, child: pillContentRow),
        );
      }
    } else {
      surfacedPill = Opacity(
        opacity: vis,
        child: pillBody,
      );
    }

    return Align(
      alignment: Alignment.topCenter,
      child: Transform.translate(
        offset: Offset(0, translateY),
        child: Transform.scale(
          scale: scale,
          child: surfacedPill,
        ),
      ),
    );
  }
}

/// Progressive ink-arc indicator drawn inside the [TintaPullToRefresh] pill
/// while pulling down.
class TintaPullInkArcPainter extends CustomPainter {
  final double progress;
  final bool armed;
  final Color accentColor;
  final Color trackColor;

  const TintaPullInkArcPainter({
    required this.progress,
    required this.armed,
    required this.accentColor,
    required this.trackColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.min(size.width, size.height) * 0.40;

    final trackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round;
    canvas.drawCircle(center, radius, trackPaint);

    final sweep = (progress.clamp(0.0, 1.0)) * 2.0 * math.pi;
    if (sweep > 0.02) {
      final arcPaint = Paint()
        ..color = accentColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = armed ? 2.5 : 2.2
        ..strokeCap = StrokeCap.round;
      const startAngle = -math.pi / 2;
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        startAngle,
        sweep,
        false,
        arcPaint,
      );

      // Glowing ink droplet tip leading the arc while pulling.
      final tipAngle = startAngle + sweep;
      final tip = Offset(
        center.dx + math.cos(tipAngle) * radius,
        center.dy + math.sin(tipAngle) * radius,
      );
      canvas.drawCircle(
        tip,
        armed ? 2.4 : 2.0,
        Paint()..color = accentColor,
      );
    }

    // Center ink droplet dot when threshold is crossed.
    if (armed) {
      canvas.drawCircle(
        center,
        2.3,
        Paint()..color = accentColor,
      );
    }
  }

  @override
  bool shouldRepaint(covariant TintaPullInkArcPainter oldDelegate) {
    return (oldDelegate.progress - progress).abs() > 0.004 ||
        oldDelegate.armed != armed ||
        oldDelegate.accentColor != accentColor ||
        oldDelegate.trackColor != trackColor;
  }
}

/// Staggered 3-dot pulsing ink-drop wave shown inside [TintaPullToRefresh]
/// while the refresh callback is executing.
class _TintaInkWaveDots extends StatelessWidget {
  final Animation<double> animation;
  final Color color;

  const _TintaInkWaveDots({
    required this.animation,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: animation,
      builder: (context, _) {
        final t = animation.value;
        return Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: List<Widget>.generate(3, (index) {
            final phase = ((t - index * 0.18) % 1.0 + 1.0) % 1.0;
            final wave = math.sin(phase * math.pi);
            final scale = 0.65 + (0.55 * wave);
            final alpha = (0.35 + (0.65 * wave)).clamp(0.0, 1.0);
            return Padding(
              padding: EdgeInsets.symmetric(horizontal: index == 1 ? 2.2 : 1.0),
              child: Transform.translate(
                offset: Offset(0, -2.2 * wave),
                child: Transform.scale(
                  scale: scale,
                  child: Container(
                    width: 4.5,
                    height: 4.5,
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: alpha),
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
              ),
            );
          }),
        );
      },
    );
  }
}
