import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../utils/platform_support.dart';

/// Platform-specific 3D hardware device frame with perspective `Matrix4` tilt,
/// metallic bezel specular reflection, side hardware buttons, and camera/notch
/// overlay.
///
/// Renders a Samsung Galaxy S24 Ultra silhouette on Android and an iPhone 12
/// mini silhouette on iOS.
class DeviceMockup3D extends StatelessWidget {
  /// Interactive screen content rendered inside the clipped OLED display.
  final Widget screenChild;

  /// Fractional page swipe delta (`pageOffset - pageOffset.round()`), driving
  /// smooth horizontal 3D Y-axis tilt up to `±0.18 rad`.
  final double tiltDelta;

  /// Optional platform override for deterministic widget testing.
  final bool? isIOSOverride;

  /// Accent color used for subtle metallic rim specular tinting.
  final Color accentColor;

  const DeviceMockup3D({
    super.key,
    required this.screenChild,
    this.tiltDelta = 0.0,
    this.isIOSOverride,
    this.accentColor = const Color(0xFF10B981),
  });

  static const double deviceAspectRatio = 9.0 / 19.5; // ~0.4615

  @override
  Widget build(BuildContext context) {
    final useIOS = isIOSOverride ?? isIOSPlatform;
    final clampedRotateY = (-tiltDelta * 0.32).clamp(-0.18, 0.18);

    final double outerRadius = useIOS ? 36.0 : 10.0;
    final double innerRadius = useIOS ? 31.0 : 7.0;
    final double bezelThickness = useIOS ? 7.0 : 5.5;
    final double sideButtonAllowance = 3.5;

    final matrix = Matrix4.identity()
      ..setEntry(3, 2, 0.0011)
      ..rotateX(-0.04)
      ..rotateY(clampedRotateY);

    return LayoutBuilder(
      builder: (context, constraints) {
        final maxH = constraints.maxHeight.isFinite
            ? constraints.maxHeight
            : 420.0;
        final maxW = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : 260.0;

        // Keep iPhone 12 mini slightly shorter/more compact than S24 Ultra.
        final targetMaxH = useIOS ? maxH * 0.93 : maxH;
        var chassisH = targetMaxH;
        var chassisW = chassisH * deviceAspectRatio;
        if (chassisW + sideButtonAllowance * 2 > maxW) {
          chassisW = math.max(80.0, maxW - sideButtonAllowance * 2);
          chassisH = chassisW / deviceAspectRatio;
        }

        return Center(
          child: Stack(
            alignment: Alignment.center,
            clipBehavior: Clip.none,
            children: [
              // Subtle calm ambient radial glow behind the 3D device.
              IgnorePointer(
                child: Container(
                  width: chassisW * 1.65,
                  height: chassisH * 0.96,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      colors: [
                        accentColor.withValues(alpha: 0.14),
                        accentColor.withValues(alpha: 0.04),
                        Colors.transparent,
                      ],
                      stops: const [0.0, 0.55, 1.0],
                    ),
                  ),
                ),
              ),
              // Realistic soft drop shadow beneath the floating 3D chassis.
              Positioned(
                bottom: -10,
                child: IgnorePointer(
                  child: Container(
                    width: chassisW * 0.84,
                    height: 22,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(999),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.72),
                          blurRadius: 26,
                          spreadRadius: 4,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              Transform(
                alignment: Alignment.center,
                transform: matrix,
                child: SizedBox(
                  width: chassisW + sideButtonAllowance * 2,
                  height: chassisH,
                  child: Stack(
                    alignment: Alignment.center,
                    clipBehavior: Clip.none,
                    children: [
                      // Metallic frame, side hardware buttons & specular rim.
                      Positioned.fill(
                        child: CustomPaint(
                          painter: _DeviceChassisPainter(
                            isIOS: useIOS,
                            outerRadius: outerRadius,
                            innerRadius: innerRadius,
                            bezelThickness: bezelThickness,
                            sideButtonAllowance: sideButtonAllowance,
                            rotateY: clampedRotateY,
                          ),
                        ),
                      ),
                      // Clipped OLED display + camera / notch overlay.
                      Padding(
                        padding: EdgeInsets.fromLTRB(
                          sideButtonAllowance + bezelThickness,
                          bezelThickness,
                          sideButtonAllowance + bezelThickness,
                          bezelThickness,
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(innerRadius),
                          child: Container(
                            color: const Color(0xFF0A0D0B),
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                screenChild,
                                if (useIOS)
                                  const _Iphone12MiniNotchOverlay()
                                else
                                  const _GalaxyS24PunchHoleOverlay(),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _DeviceChassisPainter extends CustomPainter {
  final bool isIOS;
  final double outerRadius;
  final double innerRadius;
  final double bezelThickness;
  final double sideButtonAllowance;
  final double rotateY;

  const _DeviceChassisPainter({
    required this.isIOS,
    required this.outerRadius,
    required this.innerRadius,
    required this.bezelThickness,
    required this.sideButtonAllowance,
    required this.rotateY,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final bodyRect = Rect.fromLTWH(
      sideButtonAllowance,
      0,
      size.width - sideButtonAllowance * 2,
      size.height,
    );

    // Side physical buttons.
    final buttonPaint = Paint()
      ..color = isIOS ? const Color(0xFF282C30) : const Color(0xFF323538)
      ..style = PaintingStyle.fill;

    if (isIOS) {
      // iPhone 12 mini: left mute switch + volume up/down, right power.
      final leftEdge = bodyRect.left;
      canvas.drawRRect(
        RRect.fromRectAndCorners(
          Rect.fromLTWH(leftEdge - 2.2, bodyRect.height * 0.17, 2.5, 11),
          topLeft: const Radius.circular(1.5),
          bottomLeft: const Radius.circular(1.5),
        ),
        buttonPaint,
      );
      canvas.drawRRect(
        RRect.fromRectAndCorners(
          Rect.fromLTWH(leftEdge - 2.4, bodyRect.height * 0.23, 2.7, 24),
          topLeft: const Radius.circular(1.5),
          bottomLeft: const Radius.circular(1.5),
        ),
        buttonPaint,
      );
      canvas.drawRRect(
        RRect.fromRectAndCorners(
          Rect.fromLTWH(leftEdge - 2.4, bodyRect.height * 0.30, 2.7, 24),
          topLeft: const Radius.circular(1.5),
          bottomLeft: const Radius.circular(1.5),
        ),
        buttonPaint,
      );
      final rightEdge = bodyRect.right;
      canvas.drawRRect(
        RRect.fromRectAndCorners(
          Rect.fromLTWH(rightEdge - 0.3, bodyRect.height * 0.25, 2.7, 34),
          topRight: const Radius.circular(1.5),
          bottomRight: const Radius.circular(1.5),
        ),
        buttonPaint,
      );
    } else {
      // Samsung Galaxy S24 Ultra: right-edge volume rocker + power button.
      final rightEdge = bodyRect.right;
      canvas.drawRRect(
        RRect.fromRectAndCorners(
          Rect.fromLTWH(rightEdge - 0.3, bodyRect.height * 0.20, 2.8, 42),
          topRight: const Radius.circular(1.5),
          bottomRight: const Radius.circular(1.5),
        ),
        buttonPaint,
      );
      canvas.drawRRect(
        RRect.fromRectAndCorners(
          Rect.fromLTWH(rightEdge - 0.3, bodyRect.height * 0.33, 2.8, 24),
          topRight: const Radius.circular(1.5),
          bottomRight: const Radius.circular(1.5),
        ),
        buttonPaint,
      );
    }

    // Metallic outer frame.
    final outerRRect = RRect.fromRectAndRadius(
      bodyRect,
      Radius.circular(outerRadius),
    );
    final frameColors = isIOS
        ? const [Color(0xFF2E3235), Color(0xFF181A1C)]
        : const [Color(0xFF3A3D40), Color(0xFF1F2123)];

    final framePaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment(-0.8 + rotateY * 1.4, -1.0),
        end: Alignment(0.8 + rotateY * 1.4, 1.0),
        colors: frameColors,
      ).createShader(bodyRect);
    canvas.drawRRect(outerRRect, framePaint);

    // Subtle specular metallic rim highlight shifting with 3D tilt.
    final specularStroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.15
      ..shader = LinearGradient(
        begin: Alignment(-1.0 + rotateY * 2.2, -0.8),
        end: Alignment(1.0 + rotateY * 2.2, 0.9),
        colors: [
          Colors.white.withValues(alpha: 0.34),
          Colors.white.withValues(alpha: 0.08),
          Colors.white.withValues(alpha: 0.20),
        ],
        stops: const [0.0, 0.5, 1.0],
      ).createShader(bodyRect);
    canvas.drawRRect(outerRRect.deflate(0.6), specularStroke);

    // Thin inner OLED black bezel.
    final innerBezelRect = bodyRect.deflate(2.2);
    final innerBezelPaint = Paint()..color = const Color(0xFF050505);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        innerBezelRect,
        Radius.circular(math.max(4.0, outerRadius - 2.2)),
      ),
      innerBezelPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _DeviceChassisPainter oldDelegate) {
    return oldDelegate.isIOS != isIOS ||
        oldDelegate.outerRadius != outerRadius ||
        oldDelegate.innerRadius != innerRadius ||
        (oldDelegate.rotateY - rotateY).abs() > 0.002;
  }
}

class _GalaxyS24PunchHoleOverlay extends StatelessWidget {
  const _GalaxyS24PunchHoleOverlay();

  @override
  Widget build(BuildContext context) {
    return Positioned(
      top: 7,
      left: 0,
      right: 0,
      child: IgnorePointer(
        child: Center(
          child: Container(
            width: 6.5,
            height: 6.5,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: const Color(0xFF050505),
              border: Border.all(
                color: const Color(0xFF1F2326),
                width: 0.8,
              ),
            ),
            child: Center(
              child: Container(
                width: 2.2,
                height: 2.2,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: const Color(0xFF1E3A5F).withValues(alpha: 0.65),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Iphone12MiniNotchOverlay extends StatelessWidget {
  const _Iphone12MiniNotchOverlay();

  @override
  Widget build(BuildContext context) {
    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: IgnorePointer(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final notchWidth = constraints.maxWidth * 0.44;
            return Center(
              child: Container(
                width: notchWidth,
                height: 18,
                decoration: const BoxDecoration(
                  color: Color(0xFF050505),
                  borderRadius: BorderRadius.vertical(
                    bottom: Radius.circular(11),
                  ),
                ),
                child: Center(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 24,
                        height: 2.6,
                        decoration: BoxDecoration(
                          color: const Color(0xFF1D2022),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        width: 5.5,
                        height: 5.5,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: const Color(0xFF131922),
                          border: Border.all(
                            color: const Color(0xFF262B30),
                            width: 0.6,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
