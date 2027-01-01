import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:kreta_api/kreta_api.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart' as lgw;

import '../providers/app_providers.dart';
import '../services/kreta_client.dart';
import '../services/token_storage_service.dart';
import '../theme/oled_theme.dart';
import '../utils/mommy_helper.dart';
import '../utils/platform_support.dart';
import '../utils/uwu_helper.dart';
import 'animation_helpers.dart';
import 'glass_card.dart';
import 'native_ios_glass.dart';
import 'real_liquid_glass.dart';
import 'tinta_liquid_glass.dart';
import 'period_countdown_badge.dart';
import 'subject_icon.dart';

/// Linear bounding-rect interpolation for Hero badge and avatar transitions,
/// avoiding Material's upward parabolic [MaterialRectArcTween] swing.
RectTween createLinearHeroRectTween(Rect? begin, Rect? end) =>
    RectTween(begin: begin, end: end);

/// Computes damped upward rubber-band offset (negative pixels) when dragging
/// a floating sheet upward past its resting position.
double computeSheetUpwardRubberBand(
  double rawNegativeDrag, {
  double maxUpwardPull = 22.0,
}) {
  if (rawNegativeDrag >= 0.0) return 0.0;
  final absUp = -rawNegativeDrag;
  return -(maxUpwardPull * (absUp / (absUp + 95.0)));
}

/// Computes subtle vertical stretch scale (`1.0 -> 1.03`) anchored at the
/// bottom during an upward over-drag of a floating sheet.
double computeSheetUpwardStretchScale(
  double visualOffset, {
  double maxUpwardPull = 22.0,
  double maxExtraScale = 0.03,
}) {
  if (visualOffset >= 0.0) return 1.0;
  final progress = (-visualOffset / maxUpwardPull).clamp(0.0, 1.0);
  return 1.0 + progress * maxExtraScale;
}

/// Computes smoothly damped downward offset when dragging a floating sheet
/// downward so it exhibits natural resistance instead of flying 1:1 or hitting
/// a hard clamp wall.
double computeSheetDownwardDampedOffset(double rawPositiveDrag) {
  if (rawPositiveDrag <= 0.0) return 0.0;
  const double maxPull = 540.0;
  return maxPull * (rawPositiveDrag / (rawPositiveDrag + 640.0));
}

/// Scroll physics for floating bottom sheets/popups:
/// - On scrollable popups (`maxScrollExtent > 0.5`, e.g. Ösztöndíj kalkulátor),
///   enables symmetrical top AND bottom [BouncingScrollPhysics] elastic
///   overscroll bounce/stretch so scrolling feels equally fluid at both ends.
/// - On non-scrollable sheets (`maxScrollExtent <= 0.5`), clamps at both top
///   and bottom so dragging anywhere on the card drives whole-sheet swipe/stretch.
class FloatingSheetScrollPhysics extends BouncingScrollPhysics {
  const FloatingSheetScrollPhysics({super.parent});

  @override
  FloatingSheetScrollPhysics applyTo(ScrollPhysics? ancestor) {
    return FloatingSheetScrollPhysics(parent: buildParent(ancestor));
  }

  @override
  double applyBoundaryConditions(ScrollMetrics position, double value) {
    final isScrollable = position.maxScrollExtent > position.minScrollExtent + 0.5;
    if (isScrollable) {
      return super.applyBoundaryConditions(position, value);
    }
    if (value < position.pixels &&
        position.pixels <= position.minScrollExtent) {
      return value - position.pixels;
    }
    if (value < position.minScrollExtent &&
        position.minScrollExtent < position.pixels) {
      return value - position.minScrollExtent;
    }
    if (position.maxScrollExtent <= position.pixels &&
        position.pixels < value) {
      return value - position.pixels;
    }
    if (position.pixels < position.maxScrollExtent &&
        position.maxScrollExtent < value) {
      return value - position.maxScrollExtent;
    }
    return 0.0;
  }

  @override
  Simulation? createBallisticSimulation(
    ScrollMetrics position,
    double velocity,
  ) {
    final isScrollable = position.maxScrollExtent > position.minScrollExtent + 0.5;
    if (isScrollable) {
      return super.createBallisticSimulation(position, velocity);
    }
    if (velocity.abs() > 0.0) {
      return null;
    }
    return super.createBallisticSimulation(position, velocity);
  }
}

class _FloatingSheetScrollBehavior extends ScrollBehavior {
  const _FloatingSheetScrollBehavior();

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) {
    return const FloatingSheetScrollPhysics(
      parent: AlwaysScrollableScrollPhysics(),
    );
  }

  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) {
    return child;
  }
}

/// Shared unified circular badge widget (`44x44dp` by default) with a
/// `CircleBorder`, translucent tinted fill (`alpha: 0.16`), `1.2px` border
/// stroke (`alpha: 0.45`), and tabular bold numeral so Hero source, flight
/// shuttle, and destination modal header badges match with zero snap.
Widget buildUnifiedBadge(
  BuildContext context, {
  required String text,
  required Color color,
  Color? textColor,
  Color? backgroundColor,
  double size = 44.0,
  double? fontSize,
}) {
  final cleanText = text.trim();
  final brightness = Theme.of(context).brightness;
  final semanticFg = OledTheme.semanticForeground(color, brightness);
  final resolvedFg = textColor ?? semanticFg;
  final resolvedBg = backgroundColor ?? semanticFg.withValues(alpha: 0.16);
  final resolvedBorder = semanticFg.withValues(alpha: 0.45);
  final resolvedFontSize =
      fontSize ?? (cleanText.length >= 3 ? 14.0 : 18.0);
  return Container(
    width: size,
    height: size,
    alignment: Alignment.center,
    decoration: ShapeDecoration(
      color: resolvedBg,
      shape: CircleBorder(
        side: BorderSide(
          color: resolvedBorder,
          width: 1.2,
        ),
      ),
    ),
    child: Material(
      type: MaterialType.transparency,
      child: Center(
        child: Padding(
          padding: EdgeInsets.only(
            left: cleanText.endsWith('.') ? 1.0 : 0.0,
          ),
          child: Text(
            cleanText,
            textAlign: TextAlign.center,
            maxLines: 1,
            textHeightBehavior: const TextHeightBehavior(
              applyHeightToFirstAscent: false,
              applyHeightToLastDescent: false,
            ),
            style: TextStyle(
              color: resolvedFg,
              fontSize: resolvedFontSize,
              fontWeight: FontWeight.w800,
              height: 1.0,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ),
    ),
  );
}

/// Icon/badge-only boomerang Hero wrapper:
/// - Smoothly arcs only the leading icon/badge via [MaterialRectCenterArcTween]
///   on both iOS and Android at high FPS using a single GPU-friendly shuttle
///   (zero dual-`Opacity` `saveLayer` overhead).
/// - Leaves an invisible layout spacer in [placeholderBuilder] when the badge
///   is in flight or not present so zero ghost icons ever remain visible.
/// - Wraps the flying shuttle in [Material] transparency and [RepaintBoundary]
///   to prevent text/border flicker and isolate compositing.
class BoomerangBadgeHero extends StatelessWidget {
  final String? tag;
  final Widget child;
  final double ghostOpacity;

  const BoomerangBadgeHero({
    super.key,
    required this.tag,
    required this.child,
    this.ghostOpacity = 0.0,
  });

  @override
  Widget build(BuildContext context) {
    final trimmed = tag?.trim();
    if (trimmed == null || trimmed.isEmpty) return child;
    return Hero(
      tag: trimmed,
      createRectTween: (begin, end) =>
          MaterialRectCenterArcTween(begin: begin, end: end),
      placeholderBuilder: (context, heroSize, placeholderChild) => SizedBox(
        width: heroSize.width,
        height: heroSize.height,
        child: ghostOpacity > 0.001
            ? Opacity(
                opacity: ghostOpacity.clamp(0.0, 1.0),
                child: placeholderChild,
              )
            : null,
      ),
      flightShuttleBuilder: (
        flightContext,
        animation,
        flightDirection,
        fromHeroContext,
        toHeroContext,
      ) {
        final toHero = toHeroContext.widget as Hero;
        final fromHero = fromHeroContext.widget as Hero;
        final activeChild = flightDirection == HeroFlightDirection.push
            ? toHero.child
            : fromHero.child;
        return AnimatedBuilder(
          animation: animation,
          child: RepaintBoundary(
            child: Material(
              type: MaterialType.transparency,
              child: FittedBox(
                fit: BoxFit.contain,
                child: activeChild,
              ),
            ),
          ),
          builder: (_, shuttleChild) {
            final t = animation.value.clamp(0.0, 1.0);
            final arcPop = 1.0 + 0.08 * math.sin(t * math.pi);
            return Transform.scale(
              scale: arcPop,
              alignment: Alignment.center,
              child: shuttleChild,
            );
          },
        );
      },
      child: child,
    );
  }
}

/// Captures the global screen [Rect] of a widget [context] if available.
Rect? captureSourceRect(BuildContext? context) => null;

class FloatingGlassSheetRoute<T> extends PageRoute<T> {
  final WidgetBuilder builder;
  final Color _barrierColor;
  final bool _barrierDismissible;
  final String? _barrierLabel;
  final bool _useSafeArea;
  final bool enableDrag;
  final Rect? sourceRect;
  double _dismissVelocityPxPerSec = 0.0;
  bool _modalOverlayPushed = false;
  bool _modalTransitionActive = false;
  Animation<double>? _trackedAnimation;

  FloatingGlassSheetRoute({
    required this.builder,
    Color barrierColor = const Color(0x8A000000),
    bool barrierDismissible = true,
    String? barrierLabel,
    bool useSafeArea = true,
    this.enableDrag = true,
    this.sourceRect,
    super.settings,
  })  : _barrierColor = barrierColor,
        _barrierDismissible = barrierDismissible,
        _barrierLabel = barrierLabel,
        _useSafeArea = useSafeArea;

  @override
  bool get opaque => false;

  @override
  bool get barrierDismissible => _barrierDismissible;

  @override
  Color? get barrierColor => _barrierColor;

  @override
  String? get barrierLabel => _barrierLabel;

  @override
  bool get maintainState => true;

  @override
  Duration get transitionDuration =>
      Duration(milliseconds: isIOSPlatform ? 240 : 280);

  @override
  Duration get reverseTransitionDuration =>
      Duration(milliseconds: isIOSPlatform ? 220 : 240);

  void _setTransitionActive(bool active) {
    if (_modalTransitionActive == active) return;
    _modalTransitionActive = active;
    if (active) {
      TintaLiquidGlassManager.beginModalTransition();
    } else {
      TintaLiquidGlassManager.endModalTransition();
    }
  }

  void _onAnimationStatusChanged(AnimationStatus status) {
    _setTransitionActive(
      status == AnimationStatus.forward || status == AnimationStatus.reverse,
    );
  }

  void _attachAnimationListener(Animation<double> animation) {
    if (identical(_trackedAnimation, animation)) return;
    _trackedAnimation?.removeStatusListener(_onAnimationStatusChanged);
    _trackedAnimation = animation;
    animation.addStatusListener(_onAnimationStatusChanged);
    _onAnimationStatusChanged(animation.status);
  }

  @override
  void install() {
    super.install();
    if (!_modalOverlayPushed) {
      _modalOverlayPushed = true;
      TintaLiquidGlassManager.pushModalOverlay();
    }
  }

  @override
  void dispose() {
    _trackedAnimation?.removeStatusListener(_onAnimationStatusChanged);
    _trackedAnimation = null;
    _setTransitionActive(false);
    if (_modalOverlayPushed) {
      _modalOverlayPushed = false;
      TintaLiquidGlassManager.popModalOverlay();
    }
    super.dispose();
  }

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    final Widget rawChild = Material(
      type: MaterialType.transparency,
      child: builder(context),
    );
    final Widget inner = enableDrag
        ? _FloatingSheetDragDismissWrapper(
            onDismiss: (velocityY) async {
              _dismissVelocityPxPerSec = velocityY;
              if (isCurrent && navigator != null) {
                final popped = await navigator!.maybePop();
                if (!popped) {
                  _dismissVelocityPxPerSec = 0.0;
                }
                return popped;
              }
              _dismissVelocityPxPerSec = 0.0;
              return false;
            },
            child: rawChild,
          )
        : rawChild;
    // Keep Align inside buildPage so Hero measures the true floating sheet
    // badge coordinates while the modal opens calmly in place.
    Widget page = Align(
      alignment: Alignment.bottomCenter,
      child: inner,
    );
    if (_useSafeArea) {
      page = SafeArea(
        left: true,
        top: true,
        right: true,
        bottom: false,
        child: MediaQuery.removePadding(
          context: context,
          removeTop: true,
          child: page,
        ),
      );
    }
    return page;
  }

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    _attachAnimationListener(animation);

    final isReverse = animation.status == AnimationStatus.reverse;
    final isVelocityFling = isReverse && _dismissVelocityPxPerSec > 450.0;
    final curved = CurvedAnimation(
      parent: animation,
      curve: Curves.easeOutCubic,
      reverseCurve: isIOSPlatform
          ? (isVelocityFling ? Curves.easeInCubic : Curves.easeOutCubic)
          : Curves.easeOutCubic,
    );
    if (!isIOSPlatform) {
      // Android: keep modal anchored during reverse while synchronized opacity
      // fade (280ms forward / 240ms reverse, Curves.easeOutCubic) completes
      // in lockstep with the returning Hero badge.
      return FadeTransition(
        opacity: curved,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: isReverse ? Offset.zero : const Offset(0.0, 0.03),
            end: Offset.zero,
          ).animate(curved),
          child: RepaintBoundary(
            child: Material(
              type: MaterialType.transparency,
              child: child,
            ),
          ),
        ),
      );
    }
    final slideAnimation = Tween<Offset>(
      begin: isReverse ? const Offset(0.0, 0.90) : const Offset(0.0, 0.08),
      end: Offset.zero,
    ).animate(curved);
    final fadeAnimation = Tween<double>(
      begin: 0.0,
      end: 1.0,
    ).animate(
      CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      ),
    );

    return FadeTransition(
      opacity: fadeAnimation,
      child: SlideTransition(
        position: slideAnimation,
        child: RepaintBoundary(
          child: Material(
            type: MaterialType.transparency,
            child: child,
          ),
        ),
      ),
    );
  }
}

class _FloatingSheetDragDismissWrapper extends StatefulWidget {
  final Widget child;
  final Future<bool> Function(double velocityY) onDismiss;

  const _FloatingSheetDragDismissWrapper({
    required this.child,
    required this.onDismiss,
  });

  @override
  State<_FloatingSheetDragDismissWrapper> createState() =>
      _FloatingSheetDragDismissWrapperState();
}

class _FloatingSheetDragDismissWrapperState
    extends State<_FloatingSheetDragDismissWrapper>
    with SingleTickerProviderStateMixin {
  static const double _dismissDistanceThreshold = 92.0;
  static const double _dismissVelocityThreshold = 520.0;
  static const double _deliberateTopDismissOverscrollPx = 36.0;

  late final AnimationController _springBackCtrl;
  final ValueNotifier<({double visualOffset, double topOver, double bottomOver})>
      _dragVisualNotifier = ValueNotifier<
          ({double visualOffset, double topOver, double bottomOver})>(
    (visualOffset: 0.0, topOver: 0.0, bottomOver: 0.0),
  );
  double _rawDragOffset = 0.0;
  double _visualOffset = 0.0;
  double _topScrollOverscrollPx = 0.0;
  double _bottomScrollOverscrollPx = 0.0;
  bool _scrollStartedAtTop = false;
  bool _scrollableDismissUnlocked = false;
  bool _dismissTriggered = false;
  bool _gestureDetectorOwnsDrag = false;
  bool _scrollDragActive = false;
  final Set<int> _activePointers = <int>{};
  int? _trackingPointer;
  VelocityTracker? _velocityTracker;

  void _publishDragVisualState() {
    final cur = _dragVisualNotifier.value;
    if ((cur.visualOffset - _visualOffset).abs() > 0.01 ||
        (cur.topOver - _topScrollOverscrollPx).abs() > 0.01 ||
        (cur.bottomOver - _bottomScrollOverscrollPx).abs() > 0.01 ||
        (_visualOffset == 0.0 && cur.visualOffset != 0.0) ||
        (_topScrollOverscrollPx == 0.0 && cur.topOver != 0.0) ||
        (_bottomScrollOverscrollPx == 0.0 && cur.bottomOver != 0.0)) {
      _dragVisualNotifier.value = (
        visualOffset: _visualOffset,
        topOver: _topScrollOverscrollPx,
        bottomOver: _bottomScrollOverscrollPx,
      );
    }
  }

  @override
  void initState() {
    super.initState();
    _springBackCtrl = AnimationController.unbounded(vsync: this)
      ..addListener(() {
        if (mounted) {
          _visualOffset = _springBackCtrl.value.clamp(-36.0, 620.0);
          _publishDragVisualState();
        }
      })
      ..addStatusListener((status) {
        if (status == AnimationStatus.completed ||
            status == AnimationStatus.dismissed) {
          if (mounted && _visualOffset.abs() < 0.15) {
            _visualOffset = 0.0;
            _rawDragOffset = 0.0;
            _publishDragVisualState();
          }
        }
      });
  }

  @override
  void dispose() {
    _springBackCtrl.dispose();
    _dragVisualNotifier.dispose();
    super.dispose();
  }

  void _applyDragDelta(
    double deltaDy, {
    bool allowUpwardFromScroll = false,
  }) {
    if (_dismissTriggered || deltaDy == 0.0) return;
    if (_springBackCtrl.isAnimating) {
      _springBackCtrl.stop();
    }
    final nextRaw = (_rawDragOffset + deltaDy).clamp(-600.0, 2400.0);
    // If releasing a pull-down inside a mid-scrolled sheet, clamp at 0 so the
    // inner list scrolls first unless we're explicitly at the bottom/card edge.
    if (_scrollDragActive &&
        _rawDragOffset > 0.0 &&
        nextRaw < 0.0 &&
        !allowUpwardFromScroll) {
      _rawDragOffset = 0.0;
    } else {
      _rawDragOffset = nextRaw;
    }
    final nextVisual = _rawDragOffset >= 0.0
        ? computeSheetDownwardDampedOffset(_rawDragOffset)
        : computeSheetUpwardRubberBand(_rawDragOffset);
    if ((nextVisual - _visualOffset).abs() > 0.05 ||
        (_rawDragOffset == 0.0 && _visualOffset != 0.0)) {
      _visualOffset = _rawDragOffset == 0.0 ? 0.0 : nextVisual;
      _publishDragVisualState();
    }
    if (_scrollDragActive && _rawDragOffset == 0.0) {
      _scrollDragActive = false;
    }
  }

  void _springBackToRest(double velocityY) {
    _rawDragOffset = 0.0;
    _scrollDragActive = false;
    _gestureDetectorOwnsDrag = false;
    _scrollStartedAtTop = false;
    _scrollableDismissUnlocked = false;
    _topScrollOverscrollPx = 0.0;
    _bottomScrollOverscrollPx = 0.0;
    if (!mounted) return;
    if (_visualOffset.abs() > 0.1) {
      _springBackCtrl.animateWith(
        SpringSimulation(
          kLiquidPillSpring,
          _visualOffset,
          0.0,
          (velocityY / 1000.0).clamp(-3.0, 3.0),
        ),
      );
    } else {
      _visualOffset = 0.0;
      _publishDragVisualState();
    }
  }

  void _finishDrag(double velocityY) {
    if (_dismissTriggered) return;
    final fastTopScrollFling = _scrollStartedAtTop &&
        _topScrollOverscrollPx >= 24.0 &&
        velocityY > 820.0;
    if ((_rawDragOffset >= 0.0 &&
            (_visualOffset > _dismissDistanceThreshold ||
                (velocityY > _dismissVelocityThreshold &&
                    _visualOffset > 20.0))) ||
        fastTopScrollFling) {
      _dismissTriggered = true;
      if (_springBackCtrl.isAnimating) {
        _springBackCtrl.stop();
      }
      HapticFeedback.selectionClick();
      widget.onDismiss(velocityY).then((didDismiss) {
        if (!didDismiss && mounted) {
          _dismissTriggered = false;
          _springBackToRest(0.0);
        }
      });
      return;
    }
    _springBackToRest(velocityY);
  }

  void _onGestureDragStart(DragStartDetails details) {
    if (_dismissTriggered) return;
    _gestureDetectorOwnsDrag = true;
    _scrollDragActive = false;
    if (_springBackCtrl.isAnimating) {
      _springBackCtrl.stop();
    }
  }

  void _onGestureDragUpdate(DragUpdateDetails details) {
    _applyDragDelta(details.delta.dy);
  }

  void _onGestureDragEnd(DragEndDetails details) {
    _gestureDetectorOwnsDrag = false;
    _finishDrag(details.velocity.pixelsPerSecond.dy);
  }

  void _onGestureDragCancel() {
    _gestureDetectorOwnsDrag = false;
    if (!_dismissTriggered && _visualOffset.abs() > 0.1) {
      _finishDrag(0.0);
    }
  }

  void _onPointerDown(PointerDownEvent event) {
    if (_dismissTriggered) return;
    _activePointers.add(event.pointer);
    if (_activePointers.length == 1 || _trackingPointer == null) {
      _trackingPointer = event.pointer;
      _velocityTracker = VelocityTracker.withKind(event.kind);
      _scrollDragActive = false;
    }
    if (event.pointer == _trackingPointer) {
      _velocityTracker?.addPosition(event.timeStamp, event.position);
    }
  }

  void _onPointerMove(PointerMoveEvent event) {
    if (event.pointer == _trackingPointer) {
      _velocityTracker?.addPosition(event.timeStamp, event.position);
    }
  }

  void _onPointerUpOrCancel(PointerEvent event) {
    _activePointers.remove(event.pointer);
    final velocityY = event.pointer == _trackingPointer
        ? (_velocityTracker?.getVelocity().pixelsPerSecond.dy ?? 0.0)
        : 0.0;
    if (_activePointers.isNotEmpty) {
      if (event.pointer == _trackingPointer) {
        _trackingPointer = _activePointers.first;
      }
      return;
    }
    _trackingPointer = null;
    _velocityTracker = null;
    if (!_gestureDetectorOwnsDrag &&
        (_scrollDragActive ||
            _visualOffset.abs() > 0.1 ||
            (_scrollStartedAtTop &&
                _topScrollOverscrollPx >= 24.0 &&
                velocityY > 820.0))) {
      _scrollDragActive = false;
      _finishDrag(velocityY);
    } else {
      _scrollDragActive = false;
      // Failsafe: if the GestureDetector claimed drag start but lost arena or
      // failed to fire onEnd/onCancel, ensure the sheet never stays stuck.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted ||
            _dismissTriggered ||
            _activePointers.isNotEmpty ||
            _springBackCtrl.isAnimating) {
          return;
        }
        if (_visualOffset.abs() > 0.1) {
          _gestureDetectorOwnsDrag = false;
          _scrollDragActive = false;
          _finishDrag(velocityY);
        }
      });
    }
  }

  bool _handleScrollNotification(ScrollNotification notification) {
    if (_dismissTriggered ||
        _gestureDetectorOwnsDrag ||
        notification.metrics.axis != Axis.vertical) {
      return false;
    }

    final metrics = notification.metrics;
    final isScrollable = metrics.maxScrollExtent > metrics.minScrollExtent + 0.5;

    if (notification is ScrollStartNotification) {
      _scrollStartedAtTop = notification.dragDetails != null &&
          metrics.pixels <= metrics.minScrollExtent + 1.0;
      _scrollableDismissUnlocked = false;
      return false;
    }

    if (notification is OverscrollNotification &&
        notification.dragDetails != null) {
      if (!isScrollable) {
        if (notification.overscroll < 0.0 && metrics.pixels <= 0.5) {
          // Non-scrollable popup: pulling downward drives swipe-to-dismiss.
          _scrollDragActive = true;
          _applyDragDelta(-notification.overscroll);
        } else if (notification.overscroll > 0.0 &&
            metrics.pixels >= metrics.maxScrollExtent - 0.5) {
          _scrollDragActive = true;
          _applyDragDelta(
            -notification.overscroll,
            allowUpwardFromScroll: true,
          );
        }
      }
      return false;
    }

    if (notification is ScrollUpdateNotification) {
      final delta = notification.scrollDelta ?? 0.0;
      if (isScrollable) {
        final topOver =
            (metrics.minScrollExtent - metrics.pixels).clamp(0.0, 220.0);
        final bottomOver =
            (metrics.pixels - metrics.maxScrollExtent).clamp(0.0, 220.0);

        if ((topOver - _topScrollOverscrollPx).abs() > 0.4 ||
            (bottomOver - _bottomScrollOverscrollPx).abs() > 0.4 ||
            (topOver == 0.0 && _topScrollOverscrollPx != 0.0) ||
            (bottomOver == 0.0 && _bottomScrollOverscrollPx != 0.0)) {
          _topScrollOverscrollPx = topOver;
          _bottomScrollOverscrollPx = bottomOver;
          _publishDragVisualState();
        }

        // Bottom overscroll subtle upward rubber-band stretch
        if (bottomOver > 0.5 && notification.dragDetails != null && delta > 0.0) {
          _scrollDragActive = true;
          _applyDragDelta(-delta * 0.4, allowUpwardFromScroll: true);
        } else if (_scrollableDismissUnlocked &&
            notification.dragDetails != null &&
            delta != 0.0) {
          _scrollDragActive = true;
          _applyDragDelta(-delta);
        } else if (_scrollStartedAtTop &&
            notification.dragDetails != null &&
            topOver >= _deliberateTopDismissOverscrollPx &&
            delta < 0.0) {
          // User started at offset 0 and deliberately pulled down past threshold
          _scrollableDismissUnlocked = true;
          _scrollDragActive = true;
          _applyDragDelta(-delta);
        } else if (bottomOver <= 0.5 && _rawDragOffset < 0.0) {
          _applyDragDelta(-delta, allowUpwardFromScroll: true);
        }
        return false;
      }

      final atBottomOverscroll =
          metrics.pixels > metrics.maxScrollExtent + 0.5;
      if (notification.dragDetails != null) {
        if (_scrollDragActive) {
          if ((_rawDragOffset != 0.0 || atBottomOverscroll) && delta != 0.0) {
            _applyDragDelta(
              atBottomOverscroll ? -delta * 0.4 : -delta,
              allowUpwardFromScroll: atBottomOverscroll || _rawDragOffset <= 0.0,
            );
          }
        } else if (metrics.pixels < -0.5 && delta < 0.0) {
          _scrollDragActive = true;
          _applyDragDelta(-delta);
        } else if (atBottomOverscroll && delta > 0.0) {
          _scrollDragActive = true;
          _applyDragDelta(-delta * 0.4, allowUpwardFromScroll: true);
        }
      }
      return false;
    }

    if (notification is ScrollEndNotification) {
      final hadActive = _scrollDragActive || _visualOffset.abs() > 0.1;
      final canDismiss = !isScrollable || _scrollableDismissUnlocked;
      _scrollDragActive = false;
      _scrollStartedAtTop = false;
      _scrollableDismissUnlocked = false;
      if (_topScrollOverscrollPx != 0.0 || _bottomScrollOverscrollPx != 0.0) {
        _topScrollOverscrollPx = 0.0;
        _bottomScrollOverscrollPx = 0.0;
        _publishDragVisualState();
      }
      if (hadActive && !_gestureDetectorOwnsDrag) {
        if (canDismiss) {
          final endVelocity = notification.dragDetails?.primaryVelocity ??
              _velocityTracker?.getVelocity().pixelsPerSecond.dy ??
              0.0;
          _finishDrag(endVelocity);
        } else {
          _springBackToRest(0.0);
        }
      }
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final Widget scrollChild = ScrollConfiguration(
      behavior: const _FloatingSheetScrollBehavior(),
      child: widget.child,
    );

    final Widget content = ValueListenableBuilder<
        ({double visualOffset, double topOver, double bottomOver})>(
      valueListenable: _dragVisualNotifier,
      child: scrollChild,
      builder: (context, dragState, innerScrollChild) {
        final effectiveOffset =
            dragState.visualOffset.abs() < 0.01 ? 0.0 : dragState.visualOffset;
        final double translateY;
        final double scaleX;
        final double scaleY;
        final Alignment stretchAlignment;

        if (effectiveOffset > 0.0) {
          translateY = effectiveOffset;
          final uniformScale =
              (1.0 - (effectiveOffset / 1800.0)).clamp(0.92, 1.0);
          scaleX = uniformScale;
          scaleY = uniformScale;
          stretchAlignment = Alignment.bottomCenter;
        } else if (effectiveOffset < 0.0) {
          translateY = effectiveOffset * 0.45;
          scaleX = 1.0;
          scaleY = computeSheetUpwardStretchScale(effectiveOffset);
          stretchAlignment = Alignment.bottomCenter;
        } else if (dragState.topOver > 0.5) {
          final clamped = dragState.topOver.clamp(0.0, 140.0);
          translateY = clamped * 0.14;
          scaleX = 1.0;
          scaleY = 1.0 + ((clamped / (clamped + 180.0)) * 0.045);
          stretchAlignment = Alignment.topCenter;
        } else if (dragState.bottomOver > 0.5) {
          final clamped = dragState.bottomOver.clamp(0.0, 140.0);
          translateY = -clamped * 0.14;
          scaleX = 1.0;
          scaleY = 1.0 + ((clamped / (clamped + 180.0)) * 0.045);
          stretchAlignment = Alignment.bottomCenter;
        } else {
          translateY = 0.0;
          scaleX = 1.0;
          scaleY = 1.0;
          stretchAlignment = Alignment.bottomCenter;
        }

        // Keep Transform nodes unconditionally mounted in the tree so
        // transitioning between 0 and non-zero drag offsets never resets state.
        return Transform.translate(
          offset: Offset(0, translateY),
          child: Transform(
            alignment: stretchAlignment,
            transform: Matrix4.diagonal3Values(scaleX, scaleY, 1.0),
            child: innerScrollChild,
          ),
        );
      },
    );

    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: _onPointerDown,
      onPointerMove: _onPointerMove,
      onPointerUp: _onPointerUpOrCancel,
      onPointerCancel: _onPointerUpOrCancel,
      child: NotificationListener<ScrollNotification>(
        onNotification: _handleScrollNotification,
        child: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onVerticalDragStart: _onGestureDragStart,
          onVerticalDragUpdate: _onGestureDragUpdate,
          onVerticalDragEnd: _onGestureDragEnd,
          onVerticalDragCancel: _onGestureDragCancel,
          child: content,
        ),
      ),
    );
  }
}

/// Normalized critically-tuned spring curve backed by [SpringSimulation]
/// (`mass: 1.0, stiffness: 360.0, damping: 26.0`, ~5% subtle overshoot) for
/// crisp floating iOS popup entrances.
class _IosSheetSpringCurve extends Curve {
  const _IosSheetSpringCurve();

  static final SpringSimulation _sim = SpringSimulation(
    const SpringDescription(mass: 1.0, stiffness: 360.0, damping: 26.0),
    0.0,
    1.0,
    0.0,
  );

  @override
  double transformInternal(double t) {
    if (t <= 0.0) return 0.0;
    if (t >= 1.0) return 1.0;
    return _sim.x(t * 0.42);
  }
}

const _IosSheetSpringCurve _kIosSheetSpringCurve = _IosSheetSpringCurve();

class _IosFloatingSheetRoute<T> extends PageRoute<T> {
  final WidgetBuilder builder;
  final Color _barrierColor;
  final bool _barrierDismissible;
  final String? _barrierLabel;
  final bool _useSafeArea;
  final bool enableDrag;
  double _dismissVelocityPxPerSec = 0.0;
  bool _modalOverlayPushed = false;
  bool _modalTransitionActive = false;
  Animation<double>? _trackedAnimation;

  _IosFloatingSheetRoute({
    required this.builder,
    required Color barrierColor,
    bool barrierDismissible = true,
    String? barrierLabel,
    bool useSafeArea = true,
    this.enableDrag = true,
    super.settings,
  })  : _barrierColor = barrierColor,
        _barrierDismissible = barrierDismissible,
        _barrierLabel = barrierLabel,
        _useSafeArea = useSafeArea;

  @override
  bool get opaque => false;

  @override
  bool get barrierDismissible => _barrierDismissible;

  @override
  Color? get barrierColor => _barrierColor;

  @override
  String? get barrierLabel => _barrierLabel;

  @override
  bool get maintainState => true;

  @override
  Duration get transitionDuration => const Duration(milliseconds: 360);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 260);

  void _setTransitionActive(bool active) {
    if (_modalTransitionActive == active) return;
    _modalTransitionActive = active;
    if (active) {
      TintaLiquidGlassManager.beginModalTransition();
    } else {
      TintaLiquidGlassManager.endModalTransition();
    }
  }

  void _onAnimationStatusChanged(AnimationStatus status) {
    _setTransitionActive(
      status == AnimationStatus.forward || status == AnimationStatus.reverse,
    );
  }

  void _attachAnimationListener(Animation<double> animation) {
    if (identical(_trackedAnimation, animation)) return;
    _trackedAnimation?.removeStatusListener(_onAnimationStatusChanged);
    _trackedAnimation = animation;
    animation.addStatusListener(_onAnimationStatusChanged);
    _onAnimationStatusChanged(animation.status);
  }

  @override
  void install() {
    super.install();
    if (!_modalOverlayPushed) {
      _modalOverlayPushed = true;
      TintaLiquidGlassManager.pushModalOverlay();
    }
  }

  @override
  void dispose() {
    _trackedAnimation?.removeStatusListener(_onAnimationStatusChanged);
    _trackedAnimation = null;
    _setTransitionActive(false);
    if (_modalOverlayPushed) {
      _modalOverlayPushed = false;
      TintaLiquidGlassManager.popModalOverlay();
    }
    super.dispose();
  }

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    final Widget constrained = Align(
      alignment: Alignment.bottomCenter,
      heightFactor: 1.0,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560.0),
        child: builder(context),
      ),
    );
    final Widget dragWrapped = enableDrag
        ? _FloatingSheetDragDismissWrapper(
            onDismiss: (velocityY) async {
              _dismissVelocityPxPerSec = velocityY;
              final nav = Navigator.of(context, rootNavigator: true);
              if (nav.canPop()) {
                final popped = await nav.maybePop();
                if (!popped) {
                  _dismissVelocityPxPerSec = 0.0;
                }
                return popped;
              }
              _dismissVelocityPxPerSec = 0.0;
              return false;
            },
            child: constrained,
          )
        : constrained;
    Widget page = Material(
      type: MaterialType.transparency,
      child: Align(
        alignment: Alignment.bottomCenter,
        child: dragWrapped,
      ),
    );
    if (_useSafeArea) {
      page = SafeArea(
        left: true,
        top: true,
        right: true,
        bottom: false,
        child: MediaQuery.removePadding(
          context: context,
          removeTop: true,
          child: page,
        ),
      );
    }
    return page;
  }

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    _attachAnimationListener(animation);
    final isolatedChild = RepaintBoundary(child: child);
    return AnimatedBuilder(
      animation: animation,
      child: isolatedChild,
      builder: (context, animChild) {
        final raw = animation.value.clamp(0.0, 1.0);
        if (raw >= 0.9999 && animation.status == AnimationStatus.completed) {
          return animChild!;
        }
        final isReverse = animation.status == AnimationStatus.reverse;
        final double dyPx;
        final double scale;
        if (isReverse) {
          final revT = Curves.easeInCubic.transform(1.0 - raw);
          final isVelocityFling = _dismissVelocityPxPerSec > 450.0;
          dyPx = revT * (isVelocityFling ? 460.0 : 120.0);
          scale = 1.0 - 0.07 * revT;
        } else {
          final springT = _kIosSheetSpringCurve.transform(raw);
          dyPx = (1.0 - springT) * 52.0;
          scale = 0.94 + 0.06 * springT;
        }
        // Avoid wrapping the floating sheet in FadeTransition / saveLayer on
        // iOS so Impeller composites cleanly with zero opaque grey glitches.
        return Transform.translate(
          offset: Offset(0.0, dyPx),
          child: Transform.scale(
            scale: scale,
            alignment: Alignment.bottomCenter,
            child: animChild,
          ),
        );
      },
    );
  }
}

/// Pushes a floating glass sheet:
/// - On Android (`!isIOSPlatform`), uses [FloatingGlassSheetRoute] with custom
///   drag-to-dismiss and synchronized 280ms/240ms Hero badge transitions.
/// - On iOS (`isIOSPlatform`), routes through [_IosFloatingSheetRoute]
///   (`opaque: false`, spring 360ms / exit 260ms, `useRootNavigator: true`) so
///   sheets float with crisp spring physics while Flutter's [HeroController]
///   executes smooth curved boomerang flights and underlying `UiKitView`s are
///   paused to prevent Impeller compositing artifacts.
Future<T?> showFloatingGlassSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  Color? barrierColor,
  bool barrierDismissible = true,
  bool useSafeArea = true,
  bool useRootNavigator = true,
  bool enableDrag = true,
  Rect? sourceRect,
  UserProfilePrefs? prefs,
}) {
  final resolvedSourceRect = sourceRect ?? captureSourceRect(context);
  final resolvedBarrierColor = barrierColor ?? Colors.black54;
  final resolvedBarrierLabel =
      MaterialLocalizations.of(context).modalBarrierDismissLabel;

  if (isIOSPlatform) {
    return Navigator.of(context, rootNavigator: true).push<T>(
      _IosFloatingSheetRoute<T>(
        builder: builder,
        barrierDismissible: barrierDismissible,
        barrierColor: resolvedBarrierColor,
        barrierLabel: resolvedBarrierLabel,
        useSafeArea: useSafeArea,
        enableDrag: enableDrag,
      ),
    );
  }

  return Navigator.of(context, rootNavigator: useRootNavigator).push<T>(
    FloatingGlassSheetRoute<T>(
      builder: (sheetCtx) => Align(
        alignment: Alignment.bottomCenter,
        heightFactor: 1.0,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560.0),
          child: builder(sheetCtx),
        ),
      ),
      barrierDismissible: barrierDismissible,
      barrierLabel: resolvedBarrierLabel,
      barrierColor: resolvedBarrierColor,
      useSafeArea: useSafeArea,
      enableDrag: enableDrag,
      sourceRect: resolvedSourceRect,
    ),
  );
}

/// Smooth high-FPS Hero flight shuttle with unified [kSubtleBoomerangCurve]
/// arc-pop scale (`0.94 -> 1.04 -> 1.0`) inside `Material(transparency)` and
/// [RepaintBoundary] so grade and lesson period badges never snap, flicker, or
/// leave ghost copies when opening or closing inspection popups.
Widget buildBoomerangBadgeHeroShuttle(
  BuildContext flightContext,
  Animation<double> flightAnimation,
  HeroFlightDirection flightDirection,
  BuildContext fromHeroContext,
  BuildContext toHeroContext,
) {
  final fromHero = fromHeroContext.widget as Hero;
  final toHero = toHeroContext.widget as Hero;
  final activeChild = flightDirection == HeroFlightDirection.push
      ? toHero.child
      : fromHero.child;
  return AnimatedBuilder(
    animation: flightAnimation,
    child: RepaintBoundary(
      child: Material(
        type: MaterialType.transparency,
        child: FittedBox(
          fit: BoxFit.contain,
          child: activeChild,
        ),
      ),
    ),
    builder: (context, shuttleChild) {
      final raw = flightAnimation.value.clamp(0.0, 1.0);
      final progress = kSubtleBoomerangCurve.transform(raw);
      final arcPop =
          (lerpDouble(0.94, 1.0, progress) ?? 1.0) + 0.05 * math.sin(raw * math.pi);
      return Transform.scale(
        scale: arcPop,
        alignment: Alignment.center,
        child: shuttleChild,
      );
    },
  );
}

/// Performance-safe modal bottom sheet container.
///
/// When Liquid Glass mode is enabled, renders a genuinely translucent surface
/// (`0.76 - 0.80` alpha) with a subtle `1px` edge highlight and a single flat
/// `BackdropFilter(sigmaX: 14, sigmaY: 14)` wrapped in [ClipRRect] and
/// [RepaintBoundary] so scrolling/sheet animations stay smooth at 60/120fps.
/// When Liquid Glass mode is disabled, renders a solid opaque Material 3
/// surface with zero [BackdropFilter] widgets.
class FrostedBottomSheetSurface extends StatelessWidget {
  final Widget child;
  final UserProfilePrefs? prefs;
  final double topRadius;
  final double blurSigma;
  final EdgeInsetsGeometry? padding;
  final bool showDragHandle;
  final bool includeSafeAreaBottom;
  final bool useStaticSurface;

  const FrostedBottomSheetSurface({
    super.key,
    required this.child,
    this.prefs,
    this.topRadius = 26.0,
    this.blurSigma = 14.0,
    this.padding,
    this.showDragHandle = true,
    this.includeSafeAreaBottom = true,
    this.useStaticSurface = false,
  });

  @override
  Widget build(BuildContext context) {
    final effectivePrefs =
        prefs ?? AppProvidersScope.maybeOf(context)?.settings.prefs;
    final liquidGlass = resolveLiquidGlassEnabled(effectivePrefs);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final media = MediaQuery.of(context);
    final safeBottom = math.max(media.padding.bottom, media.viewPadding.bottom);
    final safeTop = math.max(media.padding.top, media.viewPadding.top);
    final viewInsetsBottom = MediaQuery.viewInsetsOf(context).bottom;
    final baseBottomMargin = includeSafeAreaBottom
        ? (isIOSPlatform
            ? math.max(12.0, safeBottom - 18.0)
            : (safeBottom + 10.0))
        : 10.0;
    final bottomMargin = math.max(
      baseBottomMargin,
      viewInsetsBottom + 12.0,
    );
    final availableMaxHeight = math.max(
      180.0,
      media.size.height - safeTop - bottomMargin - 12.0,
    );
    final double cardRadiusValue = math.max(topRadius, 28.0);
    final radius = BorderRadius.circular(cardRadiusValue);
    final effectiveInnerPadding = padding ?? EdgeInsets.zero;

    final rawInner = RepaintBoundary(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (showDragHandle) ...[
            const SizedBox(height: 10),
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: scheme.onSurface.withValues(alpha: 0.22),
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),
            const SizedBox(height: 8),
          ],
          Flexible(
            fit: FlexFit.loose,
            child: child,
          ),
        ],
      ),
    );
    final inner = MediaQuery.removeViewInsets(
      context: context,
      removeBottom: true,
      child: includeSafeAreaBottom
          ? MediaQuery.removePadding(
              context: context,
              removeBottom: true,
              child: rawInner,
            )
          : rawInner,
    );

    final darkFloatingFill = const Color(0xFF141816);
    final darkFloatingBorder = const Color(0xFF222825);
    final lightFloatingBorder = Colors.black.withValues(alpha: 0.08);

    final Widget card;
    if (!liquidGlass) {
      final fill = isDark ? darkFloatingFill : Colors.white;
      final borderColor = isDark ? darkFloatingBorder : lightFloatingBorder;
      card = Material(
        color: fill,
        borderRadius: radius,
        clipBehavior: Clip.antiAlias,
        child: Container(
          padding: effectiveInnerPadding,
          decoration: BoxDecoration(
            color: fill,
            borderRadius: radius,
            border: Border.all(
              color: borderColor,
              width: 1.0,
            ),
          ),
          child: inner,
        ),
      );
    } else if (isIOSPlatform) {
      final isOled = OledTheme.isPureOledTheme(theme);
      final iosFill = isDark
          ? (isOled ? const Color(0xF8090B0A) : const Color(0xF5141816))
          : const Color(0xFAFFFFFF);
      final iosBorder = isDark
          ? Colors.white.withValues(alpha: isOled ? 0.12 : 0.14)
          : lightFloatingBorder;
      card = RepaintBoundary(
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: radius,
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.52 : 0.18),
                blurRadius: 28,
                offset: const Offset(0, 10),
                blurStyle: BlurStyle.outer,
              ),
            ],
          ),
          child: Material(
            color: iosFill,
            borderRadius: radius,
            clipBehavior: Clip.antiAlias,
            child: Container(
              padding: effectiveInnerPadding,
              decoration: BoxDecoration(
                color: iosFill,
                borderRadius: radius,
                border: Border.all(
                  color: iosBorder,
                  width: 1.0,
                ),
              ),
              child: inner,
            ),
          ),
        ),
      );
    } else if (NativeIosLiquidGlassSurface.shouldUseNativeView) {
      card = Stack(
        fit: StackFit.passthrough,
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: IgnorePointer(
              child: ClipRRect(
                borderRadius: radius,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    NativeIosLiquidGlassSurface(
                      borderRadius: radius,
                      tintColor: scheme.primary,
                      tintOpacity: 0.14,
                      isDark: isDark,
                      isOled: OledTheme.isPureOledTheme(theme),
                    ),
                    OpticalGlassSpecularRim(
                      borderRadius: radius,
                      isDark: isDark,
                      intensity: 0.80,
                      accentTint: scheme.primary,
                    ),
                  ],
                ),
              ),
            ),
          ),
          Material(
            type: MaterialType.transparency,
            child: Padding(
              padding: effectiveInnerPadding,
              child: inner,
            ),
          ),
        ],
      );
    } else {
      final modalFill = isDark
          ? darkFloatingFill.withValues(alpha: 0.96)
          : Colors.white.withValues(alpha: 0.98);
      final modalBorder = isDark ? darkFloatingBorder : lightFloatingBorder;
      card = Material(
        color: modalFill,
        borderRadius: radius,
        clipBehavior: Clip.antiAlias,
        child: Container(
          padding: effectiveInnerPadding,
          decoration: BoxDecoration(
            color: modalFill,
            borderRadius: radius,
            border: Border.all(
              color: modalBorder,
              width: 1.0,
            ),
          ),
          child: inner,
        ),
      );
    }

    final Widget result = SafeArea(
      top: false,
      bottom: false,
      child: AnimatedPadding(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        padding: EdgeInsets.fromLTRB(
          12.0,
          0.0,
          12.0,
          bottomMargin,
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: availableMaxHeight),
          child: card,
        ),
      ),
    );

    if (isIOSPlatform) {
      return result;
    }

    final route = ModalRoute.of(context);
    if (route is FloatingGlassSheetRoute) {
      return result;
    }
    final routeAnim = route?.animation;
    if (routeAnim == null) {
      return result;
    }

    return AnimatedBuilder(
      animation: routeAnim,
      builder: (context, child) {
        final raw = routeAnim.value.clamp(0.0, 1.0);
        if (raw >= 0.9999 && routeAnim.status == AnimationStatus.completed) {
          return child!;
        }
        final isReverse = routeAnim.status == AnimationStatus.reverse;
        final curved = isReverse
            ? (1.0 - Curves.easeInCubic.transform(1.0 - raw))
            : Curves.easeOutCubic.transform(raw);
        final scale = 0.95 + 0.05 * curved;
        final dy = (1.0 - curved) * 24.0;
        final transformed = Transform.translate(
          offset: Offset(0, dy),
          child: Transform.scale(
            scale: scale,
            alignment: Alignment.bottomCenter,
            child: child,
          ),
        );
        if (liquidGlass) {
          // Never wrap BackdropFilter / LiquidGlass in OpacityLayer on
          // frame 0 — keeps backdrop glass crystal clear throughout transition.
          return transformed;
        }
        final opacity = (isReverse
                ? Curves.easeIn.transform(raw)
                : Curves.easeOut.transform((raw * 1.45).clamp(0.0, 1.0)))
            .clamp(0.0, 1.0);
        return Opacity(opacity: opacity, child: transformed);
      },
      child: result,
    );
  }
}

/// Shared top-right circular close (`X`) button for all popups and modals.
/// Uses an exact centered glyph inside a `SizedBox` so there is zero offset.
class PopupTopCloseButton extends StatelessWidget {
  final VoidCallback onTap;
  final double size;
  final double iconSize;

  const PopupTopCloseButton({
    super.key,
    required this.onTap,
    this.size = 36,
    this.iconSize = 19,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final effectivePrefs = AppProvidersScope.maybeOf(context)?.settings.prefs;
    if (isIOSPlatform) {
      return NativeIosGlassButton(
        onTap: onTap,
        icon: Icons.close_rounded,
        sfSymbol: 'xmark',
        shape: NativeIosGlassButtonShape.circle,
        width: size,
        height: size,
        iconSize: iconSize,
        foregroundColor: scheme.onSurface.withValues(alpha: 0.86),
      );
    }
    if (TintaLiquidGlassManager.isRealGlassActive(effectivePrefs)) {
      return lgw.GlassButton.custom(
        onTap: onTap,
        width: size,
        height: size,
        useOwnLayer: true,
        quality: RealLiquidGlassTheme.resolveQuality(),
        stretch: RealLiquidGlassTheme.buttonStretch,
        interactionScale: RealLiquidGlassTheme.buttonInteractionScale,
        shape: const lgw.LiquidOval(),
        settings: RealLiquidGlassTheme.trackSettings(
          brightness: theme.brightness,
        ),
        child: Center(
          child: Icon(
            Icons.close_rounded,
            size: iconSize,
            color: scheme.onSurface.withValues(alpha: 0.86),
          ),
        ),
      );
    }
    return TactileBounce(
      onTap: onTap,
      child: SizedBox(
        width: size,
        height: size,
        child: DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: scheme.onSurface.withValues(alpha: isDark ? 0.09 : 0.07),
          ),
          child: Center(
            child: Icon(
              Icons.close_rounded,
              size: iconSize,
              color: scheme.onSurface.withValues(alpha: 0.78),
            ),
          ),
        ),
      ),
    );
  }
}

/// Shared bottom close action button for popups and modals when
/// [ModalCloseButtonMode.showBottomButton] is enabled.
class PopupBottomCloseButton extends StatelessWidget {
  final VoidCallback onTap;
  final Color? accentColor;
  final String label;
  final bool? uwuEnabled;

  const PopupBottomCloseButton({
    super.key,
    required this.onTap,
    this.accentColor,
    this.label = 'Bezárás',
    this.uwuEnabled,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final fill = accentColor ?? scheme.primary;
    final effectivePrefs = AppProvidersScope.maybeOf(context)?.settings.prefs;
    if (isIOSPlatform) {
      final isDark = theme.brightness == Brightness.dark;
      return NativeIosGlassButton(
        onTap: onTap,
        title: uwuLabel(label, enabled: uwuEnabled),
        shape: NativeIosGlassButtonShape.capsule,
        height: 46,
        tintColor: fill,
        foregroundColor: isDark ? Colors.white : scheme.onSurface,
        fontSize: 14,
      );
    }
    if (TintaLiquidGlassManager.isRealGlassActive(effectivePrefs)) {
      final isDark = theme.brightness == Brightness.dark;
      return lgw.GlassButton.custom(
        onTap: onTap,
        height: 46,
        useOwnLayer: true,
        quality: RealLiquidGlassTheme.resolveQuality(),
        stretch: RealLiquidGlassTheme.buttonStretch,
        interactionScale: RealLiquidGlassTheme.buttonInteractionScale,
        shape: const lgw.LiquidRoundedSuperellipse(borderRadius: 16),
        settings: RealLiquidGlassTheme.trackSettings(
          brightness: theme.brightness,
          tintColor: fill.withValues(alpha: isDark ? 0.08 : 0.14),
        ),
        child: Center(
          child: Text(
            uwuLabel(label, enabled: uwuEnabled),
            style: TextStyle(
              color: isDark ? Colors.white : scheme.onSurface,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      );
    }
    return TactileBounce(
      onTap: onTap,
      child: Container(
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(vertical: 13),
        decoration: BoxDecoration(
          color: fill,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Text(
          uwuLabel(label, enabled: uwuEnabled),
          style: TextStyle(
            color: OledTheme.contrastTextFor(fill),
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    );
  }
}

/// Displays a sleek bottom-anchored frosted glass (or solid Material 3)
/// inspection modal sheet with a unified circular translucent header badge,
/// single-column hairline-divided key-value rows, clean readable body text,
/// and [heroTag] support.
Future<void> showFrostedModal({
  required BuildContext context,
  String categoryLabel = '',
  required IconData categoryIcon,
  required Color accentColor,
  Color? badgeColor,
  Color? badgeTextColor,
  required String title,
  String? subtitle,
  String? subtitleTimeSpan,
  String? badgeText,
  Widget? customBadge,
  BoxShape badgeShape = BoxShape.circle,
  String? heroTag,
  required List<FrostedDetailRow> rows,
  String? topicTitle,
  String? topicBody,
  Widget? headerTrailing,
  Widget? extraBottomSection,
  ModalCloseButtonMode? closeMode,
  Rect? sourceRect,
  UserProfilePrefs? prefs,
}) {
  HapticFeedback.lightImpact();
  final effectiveCloseMode = closeMode ??
      prefs?.modalCloseMode ??
      AppProvidersScope.maybeOf(context)?.settings.prefs.modalCloseMode ??
      UserProfilePrefs.activeModalCloseMode;
  final resolvedSubtitle = (subtitle != null && subtitle.trim().isNotEmpty)
      ? subtitle.trim()
      : ((subtitleTimeSpan != null && subtitleTimeSpan.trim().isNotEmpty)
          ? subtitleTimeSpan.trim()
          : null);
  final visibleRows =
      rows.where((r) => r.value.trim().isNotEmpty).toList(growable: false);

  return showFloatingGlassSheet<void>(
    context: context,
    prefs: prefs,
    sourceRect: sourceRect ?? captureSourceRect(context),
    barrierColor: resolveSoftBlurBarrierColor(
      context,
      prefs: prefs,
      solidDarkAlpha: 0.54,
      solidLightAlpha: 0.42,
    ),
    builder: (sheetContext) {
      final activePrefs =
          prefs ?? AppProvidersScope.maybeOf(sheetContext)?.settings.prefs;
      final uwuEnabled = activePrefs?.uwuModeEnabled;
      final theme = Theme.of(sheetContext);
      final scheme = theme.colorScheme;
      final isDark = theme.brightness == Brightness.dark;
      final hairlineColor =
          scheme.onSurface.withValues(alpha: isDark ? 0.08 : 0.07);

      final resolvedAccent = OledTheme.semanticForeground(
        accentColor,
        theme.brightness,
      );
      final effectiveBadgeBg = badgeColor ??
          OledTheme.semanticBadgeBg(accentColor, theme.brightness);
      final effectiveBadgeFg = badgeTextColor ?? resolvedAccent;
      final effectiveBadgeBorder =
          OledTheme.semanticBadgeBorder(effectiveBadgeFg, theme.brightness);

      Widget badgeOrIcon;
      if (customBadge != null) {
        badgeOrIcon = customBadge;
      } else if (badgeText != null && badgeText.trim().isNotEmpty) {
        final cleanBadge = badgeText.trim();
        if (isAndroidPlatform || badgeColor == null) {
          badgeOrIcon = buildUnifiedBadge(
            sheetContext,
            text: cleanBadge,
            color: badgeColor ?? accentColor,
            textColor: badgeTextColor,
            backgroundColor: badgeColor != null
                ? OledTheme.semanticBadgeBg(badgeColor, theme.brightness)
                : null,
            size: 44.0,
          );
        } else {
          final fontSize = cleanBadge.length >= 3 ? 14.5 : 20.5;
          badgeOrIcon = Container(
            width: 48,
            height: 48,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: effectiveBadgeBg,
              shape: BoxShape.circle,
              border: Border.all(
                color: effectiveBadgeBorder,
                width: 1.2,
              ),
            ),
            child: Material(
              type: MaterialType.transparency,
              child: Center(
                child: Padding(
                  padding: EdgeInsets.only(
                    left: cleanBadge.endsWith('.') ? 1.5 : 0.0,
                  ),
                  child: Text(
                    cleanBadge,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    textHeightBehavior: const TextHeightBehavior(
                      applyHeightToFirstAscent: false,
                      applyHeightToLastDescent: false,
                    ),
                    style: TextStyle(
                      color: effectiveBadgeFg,
                      fontSize: fontSize,
                      fontWeight: FontWeight.w800,
                      height: 1.0,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ),
            ),
          );
        }
      } else {
        badgeOrIcon = Container(
          width: isAndroidPlatform ? 44 : 48,
          height: isAndroidPlatform ? 44 : 48,
          alignment: Alignment.center,
          decoration: ShapeDecoration(
            color: resolvedAccent.withValues(alpha: 0.16),
            shape: CircleBorder(
              side: BorderSide(
                color: resolvedAccent.withValues(alpha: 0.45),
                width: 1.2,
              ),
            ),
          ),
          child: Icon(
            categoryIcon,
            color: effectiveBadgeFg,
            size: 21,
          ),
        );
      }

      final hasTopicBody = topicBody != null && topicBody.trim().isNotEmpty;

      return Align(
        alignment: Alignment.bottomCenter,
        heightFactor: 1.0,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: 560,
            maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.86,
          ),
          child: FrostedBottomSheetSurface(
            prefs: prefs,
            showDragHandle: true,
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(height: 6),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      BoomerangBadgeHero(
                        tag: heroTag,
                        child: badgeOrIcon,
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              uwuLabel(title, enabled: uwuEnabled),
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontSize: 18.5,
                                height: 1.22,
                                letterSpacing: -0.3,
                                fontWeight: FontWeight.w800,
                                color: scheme.onSurface,
                              ),
                            ),
                            if (resolvedSubtitle != null) ...[
                              const SizedBox(height: 3),
                              Text(
                                uwuLabel(resolvedSubtitle, enabled: uwuEnabled),
                                style: theme.textTheme.bodySmall?.copyWith(
                                  fontSize: 13,
                                  color: scheme.onSurface
                                      .withValues(alpha: 0.60),
                                  fontWeight: FontWeight.w600,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      if (headerTrailing != null) ...[
                        const SizedBox(width: 8),
                        headerTrailing,
                      ],
                      if (effectiveCloseMode.showTopX) ...[
                        const SizedBox(width: 8),
                        PopupTopCloseButton(
                          onTap: () => Navigator.of(sheetContext).pop(),
                        ),
                      ],
                    ],
                  ),
                  if (visibleRows.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    _buildKeyValueList(
                      theme: theme,
                      scheme: scheme,
                      rows: visibleRows,
                      hairlineColor: hairlineColor,
                      uwuEnabled: uwuEnabled,
                    ),
                  ],
                  if (hasTopicBody) ...[
                    if (visibleRows.isEmpty) ...[
                      const SizedBox(height: 16),
                      Divider(
                        height: 1,
                        thickness: 1,
                        color: hairlineColor,
                      ),
                    ],
                    const SizedBox(height: 14),
                    if (topicTitle != null &&
                        topicTitle.trim().isNotEmpty) ...[
                      Text(
                        uwuLabel(topicTitle.trim(), enabled: uwuEnabled),
                        style: theme.textTheme.labelMedium?.copyWith(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: scheme.onSurface.withValues(alpha: 0.56),
                        ),
                      ),
                      const SizedBox(height: 6),
                    ],
                    Text(
                      uwu(topicBody.trim(), enabled: uwuEnabled),
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontSize: 14,
                        color: scheme.onSurface.withValues(alpha: 0.90),
                        height: 1.48,
                      ),
                    ),
                  ],
                  if (extraBottomSection != null) ...[
                    if (visibleRows.isNotEmpty || hasTopicBody)
                      const SizedBox(height: 14)
                    else
                      const SizedBox(height: 16),
                    Divider(
                      height: 1,
                      thickness: 1,
                      color: hairlineColor,
                    ),
                    const SizedBox(height: 12),
                    extraBottomSection,
                  ],
                  if (effectiveCloseMode.showBottomButton) ...[
                    const SizedBox(height: 18),
                    PopupBottomCloseButton(
                      onTap: () => Navigator.of(sheetContext).pop(),
                      accentColor: accentColor,
                      uwuEnabled: uwuEnabled,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}

class FrostedDetailRow {
  final IconData icon;
  final String label;
  final String value;
  final Color? valueColor;

  const FrostedDetailRow({
    this.icon = Icons.circle,
    required this.label,
    required this.value,
    this.valueColor,
  });
}

Widget _buildKeyValueList({
  required ThemeData theme,
  required ColorScheme scheme,
  required List<FrostedDetailRow> rows,
  required Color hairlineColor,
  bool? uwuEnabled,
}) {
  return Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Divider(height: 1, thickness: 1, color: hairlineColor),
      for (int i = 0; i < rows.length; i++) ...[
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 11),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                uwuLabel(rows[i].label, enabled: uwuEnabled),
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w500,
                  color: scheme.onSurface.withValues(alpha: 0.56),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Text(
                  uwuLabel(rows[i].value, enabled: uwuEnabled),
                  textAlign: TextAlign.right,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    height: 1.3,
                    color: rows[i].valueColor ?? scheme.onSurface,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ],
          ),
        ),
        Divider(height: 1, thickness: 1, color: hairlineColor),
      ],
    ],
  );
}

/// Opens the redesigned, minimal inspection modal for a [Grade].
Future<void> showGradeInspectionModal(
  BuildContext context,
  Grade grade, {
  UserProfilePrefs? prefs,
  String? heroTag,
  String? impactDeltaText,
  Color? impactDeltaColor,
  Rect? sourceRect,
}) {
  final scopeSettings =
      context.getInheritedWidgetOfExactType<AppProvidersScope>()?.settings;
  final effectivePrefs = prefs ?? scopeSettings?.prefs;
  final isMinimalist = effectivePrefs?.minimalistModeEnabled ??
      UserProfilePrefs.activeMinimalistModeEnabled;
  final dtFormat = DateFormat('yyyy. MM. dd. HH:mm');
  final color = OledTheme.gradeColor(grade.numericValue, effectivePrefs);
  final badge = grade.numericValue?.toString() ??
      grade.shortStrValue ??
      (grade.strValue.isNotEmpty ? grade.strValue.substring(0, 1) : '?');
  final weightStr =
      (grade.weightPercentage != null && grade.weightPercentage! > 0)
          ? '${grade.weightPercentage}%'
          : '100%';

  final subjectDisplay = effectivePrefs != null
      ? effectivePrefs.resolveSubjectName(grade.subject.name, grade.subject.uid)
      : grade.subject.name;
  final teacherDisplay = effectivePrefs != null
      ? effectivePrefs.resolveTeacherName(grade.teacher).trim()
      : grade.teacher.trim();

  final cleanTopic = OledTheme.capitalizeFirst(grade.topic ?? '');
  final cleanMode = OledTheme.capitalizeFirst(grade.mode?.description ?? '');
  final cleanType = OledTheme.capitalizeFirst(
    grade.type.description.replaceFirst(
      RegExp(r'^Évközi jegy/értékelés\s*[•\-]\s*', caseSensitive: false),
      '',
    ),
  );
  final resolvedMode = cleanMode.isNotEmpty
      ? cleanMode
      : (cleanType.toLowerCase().contains('évközi') ? '' : cleanType);

  final cleanGradeWord = OledTheme.capitalizeFirst(
    grade.strValue.replaceAll(RegExp(r'\s*\(\d+\)\s*$'), '').trim(),
  );

  final title = cleanTopic.isNotEmpty
      ? cleanTopic
      : (resolvedMode.isNotEmpty
          ? resolvedMode
          : (cleanGradeWord.isNotEmpty ? cleanGradeWord : subjectDisplay));

  final gradeAndWeight = cleanGradeWord.isNotEmpty
      ? '$cleanGradeWord ($weightStr)'
      : weightStr;
  final subtitle = [
    if (subjectDisplay.trim().isNotEmpty && subjectDisplay != title)
      subjectDisplay.trim(),
    gradeAndWeight,
  ].join(' • ');

  final bool isMommy = effectivePrefs?.devMommyModeEnabled ??
      UserProfilePrefs.activeDevMommyModeEnabled;
  final String? mommyGradeNote =
      isMommy ? MommyHelper.gradeReaction(grade.numericValue) : null;

  return showFrostedModal(
    context: context,
    categoryIcon: Icons.star_rounded,
    accentColor: color,
    title: title,
    subtitle: subtitle,
    badgeText: badge,
    badgeShape: BoxShape.circle,
    heroTag: heroTag,
    sourceRect: sourceRect,
    closeMode: effectivePrefs?.modalCloseMode,
    prefs: effectivePrefs,
    topicTitle: mommyGradeNote != null ? 'Mommy reakciója' : null,
    topicBody: mommyGradeNote,
    rows: [
      if (resolvedMode.isNotEmpty && resolvedMode != title)
        FrostedDetailRow(
          label: 'Típus',
          value: resolvedMode,
        ),
      if (!isMinimalist &&
          impactDeltaText != null &&
          impactDeltaText.trim().isNotEmpty)
        FrostedDetailRow(
          label: 'Átlagra hatás',
          value: impactDeltaText.trim(),
          valueColor: impactDeltaColor,
        ),
      if (teacherDisplay.isNotEmpty)
        FrostedDetailRow(
          label: 'Tanár',
          value: teacherDisplay,
        ),
      FrostedDetailRow(
        label: 'Dátum',
        value: dtFormat.format(grade.recordedAt.toLocal()),
      ),
    ],
  );
}

/// Opens the redesigned, minimal inspection modal for a [Homework] item.
Future<void> showHomeworkInspectionModal(
  BuildContext context,
  Homework homework, {
  UserProfilePrefs? prefs,
  String? heroTag,
  bool? isCompletedOverride,
  Rect? sourceRect,
}) {
  final scopeSettings =
      context.getInheritedWidgetOfExactType<AppProvidersScope>()?.settings;
  final effectivePrefs = prefs ?? scopeSettings?.prefs;
  final isCompleted = isCompletedOverride ??
      (scopeSettings?.isHomeworkCompleted(homework) ?? homework.isDone);
  final dtFormat = DateFormat('yyyy. MM. dd. HH:mm');
  final cleanedDesc = Homework.stripHtmlTags(homework.description).trim();

  final rawSubject = homework.subject.name.isNotEmpty
      ? homework.subject.name
      : homework.subjectName;
  final subjectDisplay = effectivePrefs != null
      ? effectivePrefs.resolveSubjectName(rawSubject, homework.subject.uid)
      : rawSubject;
  final teacherDisplay = effectivePrefs != null
      ? effectivePrefs.resolveTeacherName(homework.teacherName).trim()
      : homework.teacherName.trim();

  const hwAccent = Color(0xFF00BFA5);

  return showFrostedModal(
    context: context,
    categoryIcon: Icons.menu_book_rounded,
    accentColor: hwAccent,
    title: subjectDisplay,
    subtitle: isCompleted ? 'Házi feladat • Kész' : 'Házi feladat',
    customBadge: !isCompleted
        ? SubjectIconBadge(
            key: const ValueKey<String>('homework-modal-subject-badge'),
            subjectName: rawSubject,
            categoryName: homework.subject.category.description,
            size: isAndroidPlatform ? 44.0 : 48.0,
          )
        : null,
    heroTag: heroTag,
    sourceRect: sourceRect,
    closeMode: effectivePrefs?.modalCloseMode,
    prefs: effectivePrefs,
    rows: [
      FrostedDetailRow(
        label: 'Határidő',
        value: dtFormat.format(homework.dueDate.toLocal()),
      ),
      FrostedDetailRow(
        label: 'Státusz',
        value: (effectivePrefs?.devMommyModeEnabled ??
                UserProfilePrefs.activeDevMommyModeEnabled)
            ? MommyHelper.homeworkReaction(isCompleted: isCompleted)
            : (isCompleted ? 'Megoldva (Kész)' : 'Aktív'),
        valueColor: isCompleted ? hwAccent : null,
      ),
      if (teacherDisplay.isNotEmpty)
        FrostedDetailRow(
          label: 'Tanár',
          value: teacherDisplay,
        ),
    ],
    topicBody: cleanedDesc.isNotEmpty ? cleanedDesc : null,
  );
}

/// Opens the redesigned, minimal inspection modal for an announced [Test] / exam.
Future<void> showTestInspectionModal(
  BuildContext context,
  Test test, {
  UserProfilePrefs? prefs,
  String? heroTag,
  Rect? sourceRect,
}) {
  final scopeSettings =
      context.getInheritedWidgetOfExactType<AppProvidersScope>()?.settings;
  final effectivePrefs = prefs ?? scopeSettings?.prefs;
  final isMinimalist = effectivePrefs?.minimalistModeEnabled ??
      UserProfilePrefs.activeMinimalistModeEnabled;
  final dayFormat = DateFormat('yyyy. MM. dd.');
  const weekdayNames = [
    '',
    'Hétfő',
    'Kedd',
    'Szerda',
    'Csütörtök',
    'Péntek',
    'Szombat',
    'Vasárnap',
  ];
  final testLocal = test.date.toLocal();
  final weekdayLabel = weekdayNames[testLocal.weekday.clamp(1, 7)];
  final rawSubject =
      test.subject.name.isNotEmpty ? test.subject.name : test.subjectName;
  final subjectDisplay = effectivePrefs != null
      ? effectivePrefs.resolveSubjectName(rawSubject, test.subject.uid)
      : rawSubject;
  final teacherDisplay = effectivePrefs != null
      ? effectivePrefs.resolveTeacherName(test.teacherName).trim()
      : test.teacherName.trim();
  final cleanTopic = OledTheme.capitalizeFirst(test.theme ?? '');
  final cleanMethod = OledTheme.capitalizeFirst(test.method.description);

  final title = cleanTopic.isNotEmpty
      ? cleanTopic
      : (cleanMethod.isNotEmpty ? cleanMethod : subjectDisplay);
  final lessonNum = test.lessonNumber;
  final subtitle = [
    if (subjectDisplay.trim().isNotEmpty && subjectDisplay != title)
      subjectDisplay.trim(),
    if (lessonNum > 0) '$lessonNum.\u00A0óra',
  ].join(' • ');

  return showFrostedModal(
    context: context,
    categoryIcon: Icons.assignment_late_rounded,
    accentColor: OledTheme.examAccentColor(Theme.of(context).brightness),
    title: title,
    subtitle: subtitle,
    customBadge: SubjectIconBadge(
      key: const ValueKey<String>('exam-modal-subject-badge'),
      subjectName: rawSubject,
      categoryName: test.subject.category.description,
      size: isAndroidPlatform ? 44.0 : 48.0,
      circular: true,
    ),
    heroTag: heroTag,
    sourceRect: sourceRect,
    closeMode: effectivePrefs?.modalCloseMode,
    prefs: effectivePrefs,
    topicTitle: (effectivePrefs?.devMommyModeEnabled ??
            UserProfilePrefs.activeDevMommyModeEnabled)
        ? 'Mommy üzenete'
        : null,
    topicBody: (effectivePrefs?.devMommyModeEnabled ??
            UserProfilePrefs.activeDevMommyModeEnabled)
        ? MommyHelper.examReaction()
        : null,
    rows: [
      FrostedDetailRow(
        label: 'Időpont',
        value: '$weekdayLabel, ${dayFormat.format(testLocal)}',
      ),
      if (cleanMethod.isNotEmpty && cleanMethod != title)
        FrostedDetailRow(
          label: 'Típus',
          value: cleanMethod,
        ),
      if (teacherDisplay.isNotEmpty)
        FrostedDetailRow(
          label: 'Tanár',
          value: teacherDisplay,
        ),
      if (!isMinimalist && test.reportDate.year > 2000)
        FrostedDetailRow(
          label: 'Bejelentve',
          value: dayFormat.format(test.reportDate.toLocal()),
        ),
    ],
  );
}

/// Opens the redesigned, minimal inspection modal for a timetable [Lesson]
/// with boomerang [heroTag] transition (`lesson_num_${lesson.uid}`).
Future<void> showLessonInspectionModal(
  BuildContext context,
  Lesson lesson, {
  String? heroTag,
  UserProfilePrefs? prefs,
  Homework? homework,
  bool? isHomeworkCompleted,
  List<Test> tests = const <Test>[],
  Omission? omission,
  Rect? sourceRect,
}) {
  final scopeSettings =
      context.getInheritedWidgetOfExactType<AppProvidersScope>()?.settings;
  final effectivePrefs = prefs ?? scopeSettings?.prefs;
  final isMinimalist = effectivePrefs?.minimalistModeEnabled ??
      UserProfilePrefs.activeMinimalistModeEnabled;
  final hwKey = homework != null
      ? SettingsProvider.homeworkCompletionKey(homework)
      : (lesson.homeworkUid?.trim() ?? '');
  final resolvedHwCompleted = isHomeworkCompleted ??
      (hwKey.isNotEmpty &&
          (scopeSettings?.isHomeworkKeyCompleted(hwKey) ?? false));
  final dayFormat = DateFormat('yyyy. MM. dd.');
  final timeFormat = DateFormat('HH:mm');
  final startLocal = lesson.start.toLocal();
  final endLocal = lesson.end.toLocal();
  final timeSpan =
      '${timeFormat.format(startLocal)} - ${timeFormat.format(endLocal)}';

  final isCancelled = isLessonCancelled(lesson);
  final validSubRaw = validSubstituteTeacherForLesson(lesson);
  final hasSub = isLessonSubstituted(lesson);

  final brightness = Theme.of(context).brightness;
  final scheme = Theme.of(context).colorScheme;
  final accent = isCancelled
      ? const Color(0xFFEF5350)
      : hasSub
          ? const Color(0xFFF59E0B)
          : scheme.primary;

  final omissionIsLate = omission != null && OmissionsSummary.isTardiness(omission);
  final omissionStatusLabel = omission == null
      ? ''
      : switch (omission.state) {
          OmissionState.excused => 'Igazolt',
          OmissionState.unexcused => 'Igazolatlan',
          OmissionState.pending || OmissionState.unknown => 'Igazolandó',
        };
  final omissionStatusColor = omission == null
      ? scheme.primary
      : switch (omission.state) {
          OmissionState.excused => OledTheme.omissionExcusedColor(brightness),
          OmissionState.unexcused => OledTheme.omissionUnexcusedRedColor(brightness),
          OmissionState.pending ||
          OmissionState.unknown =>
            OledTheme.omissionPendingOrangeColor(brightness),
        };
  final omissionRowValue = omission == null
      ? ''
      : (omissionIsLate
          ? '${omission.lateForMin ?? 0} perc • $omissionStatusLabel'
          : omissionStatusLabel);

  final rawSubject = sanitizeKretaString(lesson.subject?.name ?? lesson.name);
  final subjectDisplay = effectivePrefs != null
      ? effectivePrefs.resolveSubjectName(rawSubject, lesson.subject?.uid)
      : rawSubject;
  final teacherClean = (effectivePrefs != null && lesson.teacher != null
          ? effectivePrefs.resolveTeacherName(lesson.teacher)
          : sanitizeKretaString(lesson.teacher))
      .trim();
  final subTeacherClean = validSubRaw == null
      ? ''
      : (effectivePrefs != null
              ? effectivePrefs.resolveTeacherName(validSubRaw)
              : validSubRaw)
          .trim();
  final roomClean = sanitizeKretaString(lesson.roomName);
  final themeClean = OledTheme.capitalizeFirst(sanitizeKretaString(lesson.theme));

  final effectiveTeacher = (hasSub && subTeacherClean.isNotEmpty)
      ? subTeacherClean
      : teacherClean;

  const hwTeal = Color(0xFF00BFA5);
  final hasHomeworkFlag = !isMinimalist &&
      (homework != null ||
          (lesson.homeworkUid != null && lesson.homeworkUid!.trim().isNotEmpty));

  Widget? homeworkSection;
  if (hasHomeworkFlag) {
    final hwDesc = homework != null
        ? Homework.stripHtmlTags(homework.description).trim()
        : '';
    homeworkSection = Builder(
      builder: (innerContext) {
        final theme = Theme.of(innerContext);
        final innerScheme = theme.colorScheme;
        return TactileBounce(
          onTap: homework != null
              ? () {
                  Navigator.of(innerContext).pop();
                  if (!context.mounted) return;
                  showHomeworkInspectionModal(
                    context,
                    homework,
                    prefs: effectivePrefs,
                  );
                }
              : null,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Padding(
                  padding: EdgeInsets.only(top: 2),
                  child: Icon(
                    Icons.menu_book_rounded,
                    size: 16,
                    color: hwTeal,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        uwuLabel(
                          resolvedHwCompleted
                              ? 'Házi feladat • Kész'
                              : 'Házi feladat',
                          enabled: effectivePrefs?.uwuModeEnabled,
                        ),
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: hwTeal,
                          fontWeight: FontWeight.w700,
                          decoration: resolvedHwCompleted
                              ? TextDecoration.lineThrough
                              : null,
                        ),
                      ),
                      if (hwDesc.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          uwu(
                            hwDesc,
                            enabled: effectivePrefs?.uwuModeEnabled,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: innerScheme.onSurface.withValues(alpha: 0.78),
                            height: 1.35,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (homework != null) ...[
                  const SizedBox(width: 6),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 18,
                    color: innerScheme.onSurface.withValues(alpha: 0.45),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  final subtitle = dayFormat.format(startLocal);

  final hasCornerHomework = homework != null ||
      (lesson.homeworkUid != null && lesson.homeworkUid!.trim().isNotEmpty);
  final hasCornerExams = tests.isNotEmpty;
  final Widget? cornerBubbles = (hasCornerHomework || hasCornerExams)
      ? _LessonCornerActionBubbles(
          lesson: lesson,
          subjectDisplay: subjectDisplay,
          homework: homework,
          hwKey: hwKey,
          initialHomeworkCompleted: resolvedHwCompleted,
          tests: tests,
          prefs: effectivePrefs,
        )
      : null;

  return showFrostedModal(
    context: context,
    categoryIcon: Icons.schedule_rounded,
    accentColor: accent,
    badgeShape: BoxShape.circle,
    title: subjectDisplay,
    subtitle: subtitle,
    badgeText: lesson.lessonNumber != null ? '${lesson.lessonNumber}.' : '•',
    heroTag: heroTag ?? 'lesson_num_${lesson.uid}',
    sourceRect: sourceRect,
    headerTrailing: cornerBubbles,
    closeMode: effectivePrefs?.modalCloseMode,
    prefs: effectivePrefs,
    rows: isMinimalist
        ? [
            FrostedDetailRow(
              label: 'Időpont',
              value: timeSpan,
            ),
            if (roomClean.isNotEmpty)
              FrostedDetailRow(
                label: 'Terem',
                value: roomClean,
              ),
            if (effectiveTeacher.isNotEmpty)
              FrostedDetailRow(
                label: 'Tanár',
                value: effectiveTeacher,
              ),
            if (omission != null)
              FrostedDetailRow(
                label: omissionIsLate ? 'Késés' : 'Hiányzás',
                value: omissionRowValue,
                valueColor: omissionStatusColor,
              ),
          ]
        : [
            if (themeClean.isNotEmpty)
              FrostedDetailRow(
                label: 'Téma',
                value: themeClean,
              ),
            FrostedDetailRow(
              label: 'Időpont',
              value: timeSpan,
            ),
            if (roomClean.isNotEmpty)
              FrostedDetailRow(
                label: 'Terem',
                value: roomClean,
              ),
            if (teacherClean.isNotEmpty)
              FrostedDetailRow(
                label: 'Tanár',
                value: teacherClean,
              ),
            if (hasSub && subTeacherClean.isNotEmpty)
              FrostedDetailRow(
                label: 'Helyettesítő',
                value: subTeacherClean,
              ),
            if (isCancelled || hasSub)
              FrostedDetailRow(
                label: 'Státusz',
                value: isCancelled ? 'Elmaradt óra' : 'Helyettesítés',
                valueColor:
                    isCancelled ? const Color(0xFFEF5350) : const Color(0xFFF59E0B),
              ),
            if (omission != null)
              FrostedDetailRow(
                label: omissionIsLate ? 'Késés' : 'Hiányzás',
                value: omissionRowValue,
                valueColor: omissionStatusColor,
              ),
          ],
    extraBottomSection: isMinimalist ? null : homeworkSection,
  );
}

/// Inline landscape master-detail lesson inspection pane reusing the same
/// lesson detail resolution as [showLessonInspectionModal] inside unified M3
/// OLED containers (`#141816`, 20dp radius, 1px hairline dividers).
class LessonInspectionInlinePanel extends StatelessWidget {
  final Lesson lesson;
  final UserProfilePrefs? prefs;
  final Homework? homework;
  final bool? isHomeworkCompleted;
  final VoidCallback? onToggleHomework;
  final List<Test> tests;
  final Omission? omission;
  final String? countdownLabel;

  const LessonInspectionInlinePanel({
    super.key,
    required this.lesson,
    this.prefs,
    this.homework,
    this.isHomeworkCompleted,
    this.onToggleHomework,
    this.tests = const <Test>[],
    this.omission,
    this.countdownLabel,
  });

  @override
  Widget build(BuildContext context) {
    final scopeSettings =
        context.getInheritedWidgetOfExactType<AppProvidersScope>()?.settings;
    final effectivePrefs = prefs ?? scopeSettings?.prefs;
    final uwuEnabled = effectivePrefs?.uwuModeEnabled;
    final dayFormat = DateFormat('yyyy. MM. dd.');
    final timeFormat = DateFormat('HH:mm');
    final startLocal = lesson.start.toLocal();
    final endLocal = lesson.end.toLocal();
    final timeSpan =
        '${timeFormat.format(startLocal)} - ${timeFormat.format(endLocal)}';

    final isCancelled = isLessonCancelled(lesson);
    final validSubRaw = validSubstituteTeacherForLesson(lesson);
    final hasSub = isLessonSubstituted(lesson);

    final theme = Theme.of(context);
    final brightness = theme.brightness;
    final scheme = theme.colorScheme;
    final accent = isCancelled
        ? const Color(0xFFEF5350)
        : hasSub
            ? const Color(0xFFF59E0B)
            : scheme.primary;

    final rawSubject = sanitizeKretaString(lesson.subject?.name ?? lesson.name);
    final subjectDisplay = effectivePrefs != null
        ? effectivePrefs.resolveSubjectName(rawSubject, lesson.subject?.uid)
        : rawSubject;
    final teacherClean = (effectivePrefs != null && lesson.teacher != null
            ? effectivePrefs.resolveTeacherName(lesson.teacher)
            : sanitizeKretaString(lesson.teacher))
        .trim();
    final subTeacherClean = validSubRaw == null
        ? ''
        : (effectivePrefs != null
                ? effectivePrefs.resolveTeacherName(validSubRaw)
                : validSubRaw)
            .trim();
    final roomClean = sanitizeKretaString(lesson.roomName);
    final themeClean =
        OledTheme.capitalizeFirst(sanitizeKretaString(lesson.theme));

    final omissionIsLate =
        omission != null && OmissionsSummary.isTardiness(omission!);
    final omissionStatusLabel = omission == null
        ? ''
        : switch (omission!.state) {
            OmissionState.excused => 'Igazolt',
            OmissionState.unexcused => 'Igazolatlan',
            OmissionState.pending || OmissionState.unknown => 'Igazolandó',
          };
    final omissionStatusColor = omission == null
        ? scheme.primary
        : switch (omission!.state) {
            OmissionState.excused => OledTheme.omissionExcusedColor(brightness),
            OmissionState.unexcused =>
              OledTheme.omissionUnexcusedRedColor(brightness),
            OmissionState.pending ||
            OmissionState.unknown =>
              OledTheme.omissionPendingOrangeColor(brightness),
          };
    final omissionRowValue = omission == null
        ? ''
        : (omissionIsLate
            ? '${omission!.lateForMin ?? 0} perc • $omissionStatusLabel'
            : omissionStatusLabel);

    final hwKey = homework != null
        ? SettingsProvider.homeworkCompletionKey(homework!)
        : (lesson.homeworkUid?.trim() ?? '');
    final resolvedHwCompleted = isHomeworkCompleted ??
        (hwKey.isNotEmpty &&
            (scopeSettings?.isHomeworkKeyCompleted(hwKey) ?? false));
    final hasHomeworkFlag = homework != null ||
        (lesson.homeworkUid != null && lesson.homeworkUid!.trim().isNotEmpty);
    final hwDesc =
        homework != null ? Homework.stripHtmlTags(homework!.description).trim() : '';

    final rows = <FrostedDetailRow>[
      if (themeClean.isNotEmpty)
        FrostedDetailRow(label: 'Téma', value: themeClean),
      FrostedDetailRow(
        label: 'Időpont',
        value: timeSpan,
      ),
      if (roomClean.isNotEmpty) FrostedDetailRow(label: 'Terem', value: roomClean),
      if (teacherClean.isNotEmpty)
        FrostedDetailRow(label: 'Tanár', value: teacherClean),
      if (hasSub && subTeacherClean.isNotEmpty)
        FrostedDetailRow(label: 'Helyettesítő', value: subTeacherClean),
      if (isCancelled || hasSub)
        FrostedDetailRow(
          label: 'Státusz',
          value: isCancelled ? 'Elmaradt óra' : 'Helyettesítés',
          valueColor:
              isCancelled ? const Color(0xFFEF5350) : const Color(0xFFF59E0B),
        ),
      if (omission != null)
        FrostedDetailRow(
          label: omissionIsLate ? 'Késés' : 'Hiányzás',
          value: omissionRowValue,
          valueColor: omissionStatusColor,
        ),
    ];

    final cardBg = OledTheme.groupedSurface(scheme, brightness);
    final cardBorder = OledTheme.groupedBorder(brightness);
    final dividerColor = OledTheme.groupedDivider(brightness);
    final resolvedAccent = OledTheme.semanticForeground(accent, brightness);
    final badgeBg = OledTheme.semanticBadgeBg(accent, brightness);
    final badgeBorder = OledTheme.semanticBadgeBorder(resolvedAccent, brightness);
    const hwTeal = Color(0xFF00BFA5);

    return ListView(
      key: ValueKey<String>('timetable-inline-detail-${lesson.uid}'),
      padding: const EdgeInsets.fromLTRB(14, 12, 16, 24),
      physics: const AlwaysScrollableScrollPhysics(
        parent: BouncingScrollPhysics(),
      ),
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: OledTheme.cardRadius,
            border: Border.all(color: cardBorder, width: 1.0),
          ),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: badgeBg,
                  shape: BoxShape.circle,
                  border: Border.all(color: badgeBorder, width: 1.0),
                ),
                child: Text(
                  lesson.lessonNumber != null ? '${lesson.lessonNumber}.' : '•',
                  style: TextStyle(
                    fontSize: 16.5,
                    fontWeight: FontWeight.w800,
                    color: resolvedAccent,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      uwu(subjectDisplay, enabled: uwuEnabled),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      dayFormat.format(startLocal),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurface.withValues(alpha: 0.68),
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
              if (countdownLabel != null && countdownLabel!.trim().isNotEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: badgeBg,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: badgeBorder, width: 1.0),
                  ),
                  child: Text(
                    countdownLabel!,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: resolvedAccent,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Container(
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: OledTheme.cardRadius,
            border: Border.all(color: cardBorder, width: 1.0),
          ),
          child: Column(
            children: [
              for (int i = 0; i < rows.length; i++) ...[
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: 104,
                        child: Text(
                          uwu(rows[i].label, enabled: uwuEnabled),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurface.withValues(alpha: 0.56),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          uwu(rows[i].value, enabled: uwuEnabled),
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: rows[i].valueColor ?? scheme.onSurface,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (i < rows.length - 1)
                  Divider(
                    height: 1,
                    thickness: 1,
                    indent: 16,
                    endIndent: 16,
                    color: dividerColor,
                  ),
              ],
            ],
          ),
        ),
        if (tests.isNotEmpty) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: cardBg,
              borderRadius: OledTheme.cardRadius,
              border: Border.all(color: cardBorder, width: 1.0),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  uwu('Számonkérések (${tests.length})', enabled: uwuEnabled),
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: scheme.onSurface.withValues(alpha: 0.65),
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                for (int i = 0; i < tests.length; i++) ...[
                  TactileBounce(
                    onTap: () => showTestInspectionModal(
                      context,
                      tests[i],
                      prefs: effectivePrefs,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(
                        children: [
                          Container(
                            width: 40,
                            height: 40,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: brightness == Brightness.dark
                                  ? const Color(0x14FFFFFF)
                                  : scheme.surfaceContainerHighest
                                      .withValues(alpha: 0.65),
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: brightness == Brightness.dark
                                    ? Colors.white.withValues(alpha: 0.10)
                                    : scheme.outlineVariant
                                        .withValues(alpha: 0.50),
                                width: 1.0,
                              ),
                            ),
                            child: SubjectIcon.forSubject(
                              tests[i].subject.name.isNotEmpty
                                  ? tests[i].subject.name
                                  : tests[i].subjectName,
                              size: 20,
                              color: scheme.onSurface.withValues(alpha: 0.85),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  uwu(
                                    OledTheme.capitalizeFirst(
                                      (tests[i].theme ?? '').trim().isNotEmpty
                                          ? tests[i].theme!
                                          : (tests[i]
                                                  .method
                                                  .description
                                                  .isNotEmpty
                                              ? tests[i].method.description
                                              : 'Számonkérés'),
                                    ),
                                    enabled: uwuEnabled,
                                  ),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                if (tests[i].method.description.isNotEmpty)
                                  Text(
                                    uwu(
                                      OledTheme.capitalizeFirst(
                                        tests[i].method.description,
                                      ),
                                      enabled: uwuEnabled,
                                    ),
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      color: scheme.onSurface
                                          .withValues(alpha: 0.60),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          Icon(
                            Icons.chevron_right_rounded,
                            size: 18,
                            color: scheme.onSurface.withValues(alpha: 0.45),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (i < tests.length - 1)
                    Divider(height: 1, thickness: 1, color: dividerColor),
                ],
              ],
            ),
          ),
        ],
        if (hasHomeworkFlag) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: cardBg,
              borderRadius: OledTheme.cardRadius,
              border: Border.all(color: cardBorder, width: 1.0),
            ),
            child: InkWell(
              borderRadius: OledTheme.cardRadius,
              onTap: homework != null
                  ? () => showHomeworkInspectionModal(
                        context,
                        homework!,
                        prefs: effectivePrefs,
                        isCompletedOverride: resolvedHwCompleted,
                      )
                  : null,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: OledTheme.tonalBadgeBackground(hwTeal, brightness),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: OledTheme.tonalBadgeBorder(hwTeal, brightness),
                        width: 1.0,
                      ),
                    ),
                    child: const Icon(
                      Icons.menu_book_rounded,
                      size: 20,
                      color: hwTeal,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          uwu(
                            resolvedHwCompleted
                                ? 'Házi feladat • Kész'
                                : 'Házi feladat',
                            enabled: uwuEnabled,
                          ),
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: hwTeal,
                            fontWeight: FontWeight.w800,
                            decoration: resolvedHwCompleted
                                ? TextDecoration.lineThrough
                                : null,
                          ),
                        ),
                        if (hwDesc.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            uwu(hwDesc, enabled: uwuEnabled),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: scheme.onSurface.withValues(alpha: 0.78),
                              height: 1.38,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (onToggleHomework != null)
                    IconButton(
                      tooltip: uwu(
                        resolvedHwCompleted ? 'Visszaállítás' : 'Készre jelölés',
                        enabled: uwuEnabled,
                      ),
                      onPressed: onToggleHomework,
                      icon: Icon(
                        resolvedHwCompleted
                            ? Icons.check_circle_rounded
                            : Icons.radio_button_unchecked_rounded,
                        color: hwTeal,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _LessonCornerActionBubbles extends StatelessWidget {
  final Lesson lesson;
  final String subjectDisplay;
  final Homework? homework;
  final String hwKey;
  final bool initialHomeworkCompleted;
  final List<Test> tests;
  final UserProfilePrefs? prefs;

  const _LessonCornerActionBubbles({
    required this.lesson,
    required this.subjectDisplay,
    required this.homework,
    required this.hwKey,
    required this.initialHomeworkCompleted,
    required this.tests,
    required this.prefs,
  });

  void _openHomework(BuildContext context, bool isDone) {
    final activePrefs =
        prefs ?? AppProvidersScope.maybeOf(context)?.settings.prefs;
    if (homework != null) {
      showHomeworkInspectionModal(
        context,
        homework!,
        prefs: activePrefs,
        isCompletedOverride: isDone,
      );
      return;
    }
    final dayFmt = DateFormat('yyyy. MM. dd.');
    showFrostedModal(
      context: context,
      categoryIcon: Icons.menu_book_rounded,
      accentColor: const Color(0xFF00BFA5),
      title: subjectDisplay,
      subtitle: 'Házi feladat',
      prefs: activePrefs,
      rows: [
        FrostedDetailRow(
          label: 'Óra dátuma',
          value: dayFmt.format(lesson.start.toLocal()),
        ),
        if (lesson.teacher != null && lesson.teacher!.trim().isNotEmpty)
          FrostedDetailRow(
            label: 'Tanár',
            value: activePrefs?.resolveTeacherName(lesson.teacher) ??
                lesson.teacher!.trim(),
          ),
        FrostedDetailRow(
          label: 'Állapot',
          value: isDone ? 'Kész' : 'Aktív',
        ),
      ],
      topicTitle: 'Részletek',
      topicBody:
          'Ehhez a tanórához házi feladat tartozik a KRÉTA rendszerben. Nyisd meg a Főoldal „Házik” fülét a teljes leírás szinkronizálásához.',
    );
  }

  void _openExams(BuildContext context) {
    final activePrefs =
        prefs ?? AppProvidersScope.maybeOf(context)?.settings.prefs;
    if (tests.isEmpty) return;
    if (tests.length == 1) {
      showTestInspectionModal(
        context,
        tests.first,
        prefs: activePrefs,
      );
      return;
    }
    showFloatingGlassSheet<void>(
      context: context,
      prefs: activePrefs,
      builder: (sheetCtx) {
        final theme = Theme.of(sheetCtx);
        final scheme = theme.colorScheme;
        final isDark = theme.brightness == Brightness.dark;
        final uwuEnabled = activePrefs?.uwuModeEnabled;
        final hairline =
            scheme.onSurface.withValues(alpha: isDark ? 0.08 : 0.07);
        return Align(
          alignment: Alignment.bottomCenter,
          heightFactor: 1.0,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: 540,
              maxHeight: MediaQuery.sizeOf(sheetCtx).height * 0.72,
            ),
            child: FrostedBottomSheetSurface(
              prefs: activePrefs,
              showDragHandle: true,
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          uwuLabel(
                            'Számonkérések (${tests.length})',
                            enabled: uwuEnabled,
                          ),
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontSize: 17.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      PopupTopCloseButton(
                        onTap: () => Navigator.of(sheetCtx).pop(),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Divider(height: 1, thickness: 1, color: hairline),
                  Flexible(
                    child: ListView.separated(
                      shrinkWrap: true,
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      itemCount: tests.length,
                      separatorBuilder: (_, __) =>
                          Divider(height: 1, thickness: 1, color: hairline),
                      itemBuilder: (itemCtx, idx) {
                        final item = tests[idx];
                        final cleanTheme =
                            OledTheme.capitalizeFirst(item.theme ?? '');
                        final cleanMethod =
                            OledTheme.capitalizeFirst(item.method.description);
                        final rowTitle = cleanTheme.isNotEmpty
                            ? cleanTheme
                            : (cleanMethod.isNotEmpty
                                ? cleanMethod
                                : subjectDisplay);
                        return InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: () {
                            Navigator.of(sheetCtx).pop();
                            showTestInspectionModal(
                              context,
                              item,
                              prefs: activePrefs,
                            );
                          },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              vertical: 11,
                              horizontal: 4,
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        uwuLabel(rowTitle, enabled: uwuEnabled),
                                        style: theme.textTheme.bodyMedium
                                            ?.copyWith(
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      if (cleanMethod.isNotEmpty &&
                                          cleanMethod != rowTitle)
                                        Text(
                                          uwuLabel(
                                            cleanMethod,
                                            enabled: uwuEnabled,
                                          ),
                                          style: theme.textTheme.bodySmall
                                              ?.copyWith(
                                            color: scheme.onSurface
                                                .withValues(alpha: 0.62),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                                Icon(
                                  Icons.chevron_right_rounded,
                                  size: 18,
                                  color:
                                      scheme.onSurface.withValues(alpha: 0.45),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildBubble({
    required BuildContext context,
    required Key key,
    required IconData icon,
    required String label,
    required Color accent,
    required VoidCallback onTap,
    bool strikethrough = false,
  }) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final fg = OledTheme.semanticForeground(accent, theme.brightness);
    final bg = isDark
        ? accent.withValues(alpha: 0.16)
        : OledTheme.semanticBadgeBg(accent, theme.brightness);
    final border = accent.withValues(alpha: isDark ? 0.34 : 0.28);
    final activePrefs =
        prefs ?? AppProvidersScope.maybeOf(context)?.settings.prefs;

    return TactileBounce(
      pressedScale: 0.94,
      onTap: onTap,
      child: Container(
        key: key,
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: border, width: 1.0),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 13.5, color: fg),
            const SizedBox(width: 4),
            Text(
              uwuLabel(label, enabled: activePrefs?.uwuModeEnabled),
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w800,
                color: fg,
                height: 1.05,
                decoration: strikethrough ? TextDecoration.lineThrough : null,
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = AppProvidersScope.maybeOf(context)?.settings;
    final hasHomework = homework != null ||
        (lesson.homeworkUid != null && lesson.homeworkUid!.trim().isNotEmpty);
    final hasExams = tests.isNotEmpty;

    Widget buildContent(bool isHwDone) {
      final bubbles = <Widget>[
        if (hasExams)
          _buildBubble(
            context: context,
            key: const ValueKey<String>('lesson-modal-exam-bubble'),
            icon: Icons.assignment_late_rounded,
            label: tests.length > 1
                ? 'Számonkérés (${tests.length})'
                : 'Számonkérés',
            accent: const Color(0xFFF59E0B),
            onTap: () => _openExams(context),
          ),
        if (hasHomework)
          _buildBubble(
            context: context,
            key: const ValueKey<String>('lesson-modal-homework-bubble'),
            icon: isHwDone ? Icons.task_alt_rounded : Icons.menu_book_rounded,
            label: isHwDone ? 'Házi ✓' : 'Házi',
            accent: const Color(0xFF00BFA5),
            onTap: () => _openHomework(context, isHwDone),
            strikethrough: isHwDone,
          ),
      ];
      if (bubbles.length == 1) return bubbles.first;
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          bubbles[0],
          const SizedBox(height: 5),
          bubbles[1],
        ],
      );
    }

    if (settings == null || hwKey.isEmpty) {
      return buildContent(initialHomeworkCompleted);
    }

    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) {
        final liveDone = settings.isHomeworkKeyCompleted(hwKey);
        return buildContent(liveDone);
      },
    );
  }
}

/// Shared modern floating Liquid Glass calendar date picker popup.
Future<DateTime?> showTintaDatePickerSheet({
  required BuildContext context,
  UserProfilePrefs? prefs,
  required DateTime initialDate,
  DateTime? today,
  required DateTime firstDate,
  required DateTime lastDate,
}) {
  final effectivePrefs = prefs ??
      AppProvidersScope.maybeOf(context)?.settings.prefs ??
      const UserProfilePrefs();
  final effectiveToday = today ?? DateUtils.dateOnly(DateTime.now());
  return showFloatingGlassSheet<DateTime>(
    context: context,
    prefs: effectivePrefs,
    builder: (sheetCtx) {
      return ConstrainedBox(
        constraints: const BoxConstraints(
          maxWidth: 440,
        ),
        child: FrostedBottomSheetSurface(
          prefs: effectivePrefs,
          showDragHandle: true,
          padding: const EdgeInsets.fromLTRB(18, 4, 18, 24),
          child: SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            physics: const FloatingSheetScrollPhysics(
              parent: AlwaysScrollableScrollPhysics(),
            ),
            child: _TintaDatePickerContent(
              initialDate: initialDate,
              today: effectiveToday,
              firstDate: firstDate,
              lastDate: lastDate,
              prefs: effectivePrefs,
            ),
          ),
        ),
      );
    },
  );
}

class _TintaDatePickerContent extends StatefulWidget {
  final DateTime initialDate;
  final DateTime today;
  final DateTime firstDate;
  final DateTime lastDate;
  final UserProfilePrefs prefs;

  const _TintaDatePickerContent({
    required this.initialDate,
    required this.today,
    required this.firstDate,
    required this.lastDate,
    required this.prefs,
  });

  @override
  State<_TintaDatePickerContent> createState() =>
      _TintaDatePickerContentState();
}

class _TintaDatePickerContentState extends State<_TintaDatePickerContent> {
  static const List<String> _monthNames = [
    'január',
    'február',
    'március',
    'április',
    'május',
    'június',
    'július',
    'augusztus',
    'szeptember',
    'október',
    'november',
    'december',
  ];

  static const List<String> _weekdays = [
    'H',
    'K',
    'Sze',
    'Cs',
    'P',
    'Szo',
    'V',
  ];

  late DateTime _visibleMonth;
  int _monthDirection = 1;

  @override
  void initState() {
    super.initState();
    _visibleMonth = DateTime(widget.initialDate.year, widget.initialDate.month);
  }

  bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  bool get _canGoPrev {
    final prev = DateTime(_visibleMonth.year, _visibleMonth.month - 1);
    final minMonth = DateTime(widget.firstDate.year, widget.firstDate.month);
    return !prev.isBefore(minMonth);
  }

  bool get _canGoNext {
    final next = DateTime(_visibleMonth.year, _visibleMonth.month + 1);
    final maxMonth = DateTime(widget.lastDate.year, widget.lastDate.month);
    return !next.isAfter(maxMonth);
  }

  void _stepMonth(int delta) {
    final target = DateTime(_visibleMonth.year, _visibleMonth.month + delta);
    final minMonth = DateTime(widget.firstDate.year, widget.firstDate.month);
    final maxMonth = DateTime(widget.lastDate.year, widget.lastDate.month);
    if (target.isBefore(minMonth) || target.isAfter(maxMonth)) return;
    HapticFeedback.selectionClick();
    setState(() {
      _monthDirection = delta;
      _visibleMonth = target;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final closeMode = widget.prefs.modalCloseMode;
    final selected = DateTime(
      widget.initialDate.year,
      widget.initialDate.month,
      widget.initialDate.day,
    );
    final selectedMonday = DateTime(
      selected.year,
      selected.month,
      selected.day - (selected.weekday - 1),
    );
    final selectedSunday = DateTime(
      selectedMonday.year,
      selectedMonday.month,
      selectedMonday.day + 6,
    );

    final firstOfMonth = DateTime(_visibleMonth.year, _visibleMonth.month, 1);
    final leadingDays = firstOfMonth.weekday - 1;
    final daysInMonth =
        DateUtils.getDaysInMonth(_visibleMonth.year, _visibleMonth.month);
    final rowCount = ((leadingDays + daysInMonth + 6) ~/ 7);
    final gridStart = DateTime(
      firstOfMonth.year,
      firstOfMonth.month,
      1 - leadingDays,
    );

    final monthLabel =
        '${_visibleMonth.year}. ${_monthNames[_visibleMonth.month - 1]}';
    final isViewingToday = _sameDay(selected, widget.today);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            _buildNavBtn(
              scheme: scheme,
              isDark: isDark,
              icon: Icons.chevron_left_rounded,
              tooltip: 'Előző hónap',
              enabled: _canGoPrev,
              onTap: () => _stepMonth(-1),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 210),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeInCubic,
                  transitionBuilder: (child, anim) {
                    final offset = Tween<Offset>(
                      begin: Offset(_monthDirection >= 0 ? 0.12 : -0.12, 0),
                      end: Offset.zero,
                    ).animate(anim);
                    return FadeTransition(
                      opacity: anim,
                      child: SlideTransition(position: offset, child: child),
                    );
                  },
                  child: FittedBox(
                    key: ValueKey<String>(monthLabel),
                    fit: BoxFit.scaleDown,
                    child: Text(
                      uwu(monthLabel, enabled: widget.prefs.uwuModeEnabled),
                      maxLines: 1,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w900,
                        color: scheme.onSurface,
                        letterSpacing: -0.2,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            _buildNavBtn(
              scheme: scheme,
              isDark: isDark,
              icon: Icons.chevron_right_rounded,
              tooltip: 'Következő hónap',
              enabled: _canGoNext,
              onTap: () => _stepMonth(1),
            ),
            const SizedBox(width: 6),
            TactileBounce(
              pressedScale: 0.94,
              onTap: () {
                HapticFeedback.lightImpact();
                Navigator.of(context).pop(widget.today);
              },
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 11,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: scheme.primary.withValues(
                    alpha: isViewingToday ? 0.10 : 0.18,
                  ),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: scheme.primary.withValues(
                      alpha: isViewingToday ? 0.35 : 0.65,
                    ),
                  ),
                ),
                child: Text(
                  'Ma',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w900,
                    color: scheme.primary,
                  ),
                ),
              ),
            ),
            if (closeMode.showTopX) ...[
              const SizedBox(width: 6),
              PopupTopCloseButton(
                onTap: () => Navigator.of(context).pop(),
              ),
            ],
          ],
        ),
        const SizedBox(height: 14),
        Row(
          children: List.generate(7, (col) {
            final isWeekend = col >= 5;
            return Expanded(
              child: Center(
                child: Text(
                  _weekdays[col],
                  style: theme.textTheme.labelSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: scheme.onSurface.withValues(
                      alpha: isWeekend ? 0.42 : 0.66,
                    ),
                  ),
                ),
              ),
            );
          }),
        ),
        const SizedBox(height: 6),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 220),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          child: Column(
            key: ValueKey<String>(
              'grid-${_visibleMonth.year}-${_visibleMonth.month}',
            ),
            mainAxisSize: MainAxisSize.min,
            children: List.generate(rowCount, (row) {
              final rowStart = DateTime(
                gridStart.year,
                gridStart.month,
                gridStart.day + (row * 7),
              );
              final rowEnd = DateTime(
                rowStart.year,
                rowStart.month,
                rowStart.day + 6,
              );
              final isSelectedWeekRow = !rowEnd.isBefore(selectedMonday) &&
                  !rowStart.isAfter(selectedSunday);

              final weekRow = Row(
                children: List.generate(7, (col) {
                  final day = DateTime(
                    rowStart.year,
                    rowStart.month,
                    rowStart.day + col,
                  );
                  final inMonth = day.month == _visibleMonth.month &&
                      day.year == _visibleMonth.year;
                  final inBounds = !day.isBefore(widget.firstDate) &&
                      !day.isAfter(widget.lastDate);
                  final isSelected = _sameDay(day, selected);
                  final isToday = _sameDay(day, widget.today);
                  final isWeekend = col >= 5;

                  return Expanded(
                    child: _buildDayCell(
                      scheme: scheme,
                      isDark: isDark,
                      day: day,
                      inMonth: inMonth,
                      inBounds: inBounds,
                      isSelected: isSelected,
                      isToday: isToday,
                      isWeekend: isWeekend,
                    ),
                  );
                }),
              );

              return Container(
                margin: const EdgeInsets.symmetric(vertical: 1.5),
                padding: const EdgeInsets.symmetric(vertical: 2),
                decoration: isSelectedWeekRow
                    ? BoxDecoration(
                        color: scheme.primary.withValues(
                          alpha: isDark ? 0.14 : 0.10,
                        ),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: scheme.primary.withValues(alpha: 0.25),
                          width: 1.0,
                        ),
                      )
                    : null,
                child: weekRow,
              );
            }),
          ),
        ),
        if (closeMode.showBottomButton) ...[
          const SizedBox(height: 14),
          PopupBottomCloseButton(
            onTap: () => Navigator.of(context).pop(),
            label: 'Mégse',
            uwuEnabled: widget.prefs.uwuModeEnabled,
          ),
        ],
      ],
    );
  }

  Widget _buildNavBtn({
    required ColorScheme scheme,
    required bool isDark,
    required IconData icon,
    required String tooltip,
    required bool enabled,
    required VoidCallback onTap,
  }) {
    return Tooltip(
      message: tooltip,
      child: TactileBounce(
        pressedScale: 0.92,
        onTap: enabled ? onTap : null,
        child: Container(
          width: 34,
          height: 34,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: scheme.onSurface.withValues(alpha: isDark ? 0.08 : 0.05),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: scheme.outlineVariant.withValues(alpha: 0.45),
            ),
          ),
          child: Icon(
            icon,
            size: 20,
            color: enabled
                ? scheme.onSurface
                : scheme.onSurface.withValues(alpha: 0.25),
          ),
        ),
      ),
    );
  }

  Widget _buildDayCell({
    required ColorScheme scheme,
    required bool isDark,
    required DateTime day,
    required bool inMonth,
    required bool inBounds,
    required bool isSelected,
    required bool isToday,
    required bool isWeekend,
  }) {
    final textColor = !inBounds
        ? scheme.onSurface.withValues(alpha: 0.18)
        : isSelected
            ? scheme.onPrimary
            : isToday
                ? scheme.primary
                : inMonth
                    ? scheme.onSurface.withValues(alpha: isWeekend ? 0.65 : 1.0)
                    : scheme.onSurface.withValues(alpha: 0.28);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: inBounds
          ? () {
              HapticFeedback.selectionClick();
              Navigator.of(context).pop(day);
            }
          : null,
      child: SizedBox(
        height: 36,
        child: Center(
          child: Container(
            width: 32,
            height: 32,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: isSelected
                  ? scheme.primary
                  : (isToday
                      ? scheme.primary.withValues(alpha: isDark ? 0.14 : 0.10)
                      : Colors.transparent),
              border: !isSelected && isToday
                  ? Border.all(color: scheme.primary, width: 1.5)
                  : null,
            ),
            child: Text(
              '${day.day}',
              style: TextStyle(
                fontSize: 13,
                fontWeight: isSelected || isToday
                    ? FontWeight.w900
                    : (inMonth ? FontWeight.w700 : FontWeight.w500),
                color: textColor,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Owns local modal disposables ([TextEditingController], [ValueNotifier],
/// etc.) so they are only disposed after the enclosing route's exit animation
/// finishes and unmounts the sheet widget tree.
class SheetDisposableScope extends StatefulWidget {
  final List<ChangeNotifier> disposables;
  final WidgetBuilder builder;

  const SheetDisposableScope({
    super.key,
    required this.disposables,
    required this.builder,
  });

  @override
  State<SheetDisposableScope> createState() => _SheetDisposableScopeState();
}

class _SheetDisposableScopeState extends State<SheetDisposableScope> {
  @override
  void dispose() {
    for (final d in widget.disposables) {
      d.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context);
}
