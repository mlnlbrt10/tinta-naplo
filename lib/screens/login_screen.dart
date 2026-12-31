import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../services/token_storage_service.dart';
import '../theme/oled_theme.dart';
import '../utils/platform_support.dart';
import '../utils/uwu_helper.dart';
import '../widgets/animation_helpers.dart';
import '../widgets/native_ios_glass.dart';
import '../widgets/privacy_legal_modal.dart';
import '../widgets/tinta_liquid_glass.dart';

/// Minimalist OLED + Liquid Glass welcome & login screen for Tinta Napló.
class LoginScreen extends StatefulWidget {
  final UserProfilePrefs prefs;
  final VoidCallback onLaunchWebAuth;
  final VoidCallback? onEnterDemoMode;

  const LoginScreen({
    super.key,
    required this.prefs,
    required this.onLaunchWebAuth,
    this.onEnterDemoMode,
  });

  /// Canonical fixed status bar time retained for metadata formatting tests.
  static const String fixedStatusBarTime = '08:02';

  /// Formats an `HH:mm` string from optional screenshot metadata.
  static String formatStatusBarTimeFromMetadata({
    String? exifDateTime,
    String? filename,
    DateTime? modifiedAt,
    String fallback = fixedStatusBarTime,
  }) {
    if (exifDateTime != null) {
      final match = RegExp(
        r'\d{4}[:\-]\d{2}[:\-]\d{2}[ T](\d{2}):(\d{2})',
      ).firstMatch(exifDateTime.trim());
      if (match != null) {
        return '${match.group(1)}:${match.group(2)}';
      }
    }
    if (filename != null) {
      final match = RegExp(
        r'\d{8}[_\-](\d{2})(\d{2})\d{2}',
      ).firstMatch(filename.trim());
      if (match != null) {
        return '${match.group(1)}:${match.group(2)}';
      }
    }
    if (modifiedAt != null) {
      final local = modifiedAt.toLocal();
      final hh = local.hour.toString().padLeft(2, '0');
      final mm = local.minute.toString().padLeft(2, '0');
      return '$hh:$mm';
    }
    return fallback;
  }

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen>
    with TickerProviderStateMixin {
  late final AnimationController _ambientCtrl;
  late final AnimationController _entranceCtrl;
  String? _versionLabel;

  @override
  void initState() {
    super.initState();
    _ambientCtrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 7),
    )..repeat(reverse: true);
    _entranceCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 700),
    )..forward();
    _loadAppVersion();
  }

  Future<void> _loadAppVersion() async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (!mounted) return;
      final v = info.version.trim();
      if (v.isNotEmpty) {
        setState(() => _versionLabel = 'v$v');
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _ambientCtrl.dispose();
    _entranceCtrl.dispose();
    super.dispose();
  }

  void _openPrivacyScreen() {
    HapticFeedback.selectionClick();
    showPrivacyAndLegalModal(context, prefs: widget.prefs);
  }

  @override
  Widget build(BuildContext context) {
    final uwuOn = widget.prefs.uwuModeEnabled;
    final accent = widget.prefs.christmasModeEnabled
        ? OledTheme.christmasRedDark
        : Color(widget.prefs.seedColorValue);
    const oledCanvas = Color(0xFF000000);
    const cardStroke = Color(0x28FFFFFF);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light.copyWith(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: oledCanvas,
        systemNavigationBarIconBrightness: Brightness.light,
      ),
      child: Scaffold(
        key: const ValueKey<String>('login-screen-root'),
        backgroundColor: oledCanvas,
        body: Stack(
          fit: StackFit.expand,
          children: [
            // Subtle breathing OLED ambient glow behind the centered logo.
            RepaintBoundary(
              child: AnimatedBuilder(
                animation: _ambientCtrl,
                builder: (context, _) {
                  final wave = math.sin(_ambientCtrl.value * math.pi);
                  return CustomPaint(
                    painter: _OledAmbientGlowPainter(
                      accent: accent,
                      intensity: 0.16 + 0.08 * wave,
                      verticalShift: -0.14 + 0.025 * wave,
                    ),
                  );
                },
              ),
            ),
            SafeArea(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final isCompact = constraints.maxHeight < 660;
                  final logoSize = isCompact ? 82.0 : 102.0;

                  return SingleChildScrollView(
                    physics: const BouncingScrollPhysics(
                      parent: AlwaysScrollableScrollPhysics(),
                    ),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        minHeight: constraints.maxHeight,
                      ),
                      child: Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: 26,
                          vertical: isCompact ? 18 : 28,
                        ),
                        child: Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 400),
                            child: FadeTransition(
                              opacity: CurvedAnimation(
                                parent: _entranceCtrl,
                                curve: Curves.easeOutCubic,
                              ),
                              child: SlideTransition(
                                position: Tween<Offset>(
                                  begin: const Offset(0, 0.04),
                                  end: Offset.zero,
                                ).animate(
                                  CurvedAnimation(
                                    parent: _entranceCtrl,
                                    curve: Curves.easeOutCubic,
                                  ),
                                ),
                                child: Column(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    SizedBox(height: isCompact ? 16 : 44),
                                    // Centered glowing app logo & welcome copy
                                    Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        _buildGlowingAppLogo(
                                          accent: accent,
                                          size: logoSize,
                                        ),
                                        SizedBox(height: isCompact ? 22 : 30),
                                        Text(
                                          uwuLabel(
                                            'Tinta Napló',
                                            enabled: uwuOn,
                                          ),
                                          key: const ValueKey<String>(
                                            'login-brand-title',
                                          ),
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                            fontSize: isCompact ? 30 : 34,
                                            fontWeight: FontWeight.w900,
                                            letterSpacing: -0.9,
                                            color: Colors.white,
                                            height: 1.08,
                                          ),
                                        ),
                                        const SizedBox(height: 10),
                                        Padding(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                          ),
                                          child: Text(
                                            uwu(
                                              'Letisztult, gyors és modern KRÉTA napló — órarend, jegyek, átlagok és értesítések egy helyen.',
                                              enabled: uwuOn,
                                            ),
                                            textAlign: TextAlign.center,
                                            style: TextStyle(
                                              fontSize: isCompact ? 13.5 : 14.5,
                                              fontWeight: FontWeight.w500,
                                              height: 1.45,
                                              color: Colors.white.withValues(
                                                alpha: 0.66,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    SizedBox(height: isCompact ? 32 : 56),
                                    // Liquid Glass action deck
                                    Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        _buildPrimaryLoginButton(
                                          accent: accent,
                                          uwuOn: uwuOn,
                                        ),
                                        if (widget.onEnterDemoMode != null) ...[
                                          const SizedBox(height: 12),
                                          _buildGlassDemoButton(
                                            cardStroke: cardStroke,
                                            uwuOn: uwuOn,
                                          ),
                                        ],
                                        const SizedBox(height: 18),
                                        Center(
                                          child: TextButton(
                                            key: const ValueKey<String>(
                                              'login-privacy-button',
                                            ),
                                            onPressed: _openPrivacyScreen,
                                            style: TextButton.styleFrom(
                                              foregroundColor: Colors.white
                                                  .withValues(alpha: 0.56),
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                horizontal: 10,
                                                vertical: 6,
                                              ),
                                              visualDensity:
                                                  VisualDensity.compact,
                                            ),
                                            child: Text(
                                              uwuLabel(
                                                'Adatvédelem & Jogi nyilatkozat',
                                                enabled: uwuOn,
                                              ),
                                              textAlign: TextAlign.center,
                                              style: const TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                          ),
                                        ),
                                        if (_versionLabel != null)
                                          Text(
                                            _versionLabel!,
                                            textAlign: TextAlign.center,
                                            style: TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w600,
                                              color: Colors.white.withValues(
                                                alpha: 0.30,
                                              ),
                                              fontFeatures: const [
                                                FontFeature.tabularFigures(),
                                              ],
                                            ),
                                          ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildGlowingAppLogo({
    required Color accent,
    required double size,
  }) {
    final radius = size * 0.28;
    return AnimatedBuilder(
      animation: _ambientCtrl,
      builder: (context, child) {
        final wave = math.sin(_ambientCtrl.value * math.pi);
        return Container(
          key: const ValueKey<String>('login-glowing-logo'),
          width: size + 22,
          height: size + 22,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(radius + 10),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Colors.white.withValues(alpha: 0.14),
                accent.withValues(alpha: 0.14),
                Colors.white.withValues(alpha: 0.04),
              ],
            ),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.22),
              width: 1.1,
            ),
            boxShadow: [
              BoxShadow(
                color: accent.withValues(alpha: 0.28 + 0.14 * wave),
                blurRadius: 34 + 10 * wave,
                spreadRadius: 2,
              ),
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.72),
                blurRadius: 20,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: child,
        );
      },
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: Image.asset(
          widget.prefs.activeAppIconAsset,
          width: size,
          height: size,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => Container(
            width: size,
            height: size,
            color: accent.withValues(alpha: 0.25),
            alignment: Alignment.center,
            child: Icon(
              Icons.edit_rounded,
              color: Colors.white,
              size: size * 0.48,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPrimaryLoginButton({
    required Color accent,
    required bool uwuOn,
  }) {
    final fg = accent.computeLuminance() > 0.58 ? Colors.black : Colors.white;
    return TactileBounce(
      pressedScale: 0.975,
      onTap: () {
        HapticFeedback.mediumImpact();
        widget.onLaunchWebAuth();
      },
      child: Container(
        key: const ValueKey<String>('login-kreta-button'),
        height: 54,
        padding: const EdgeInsets.symmetric(horizontal: 18),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(999),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              accent,
              Color.lerp(accent, Colors.white, 0.12)!,
            ],
          ),
          border: Border.all(
            color: Colors.white.withValues(alpha: 0.24),
            width: 1.0,
          ),
          boxShadow: [
            BoxShadow(
              color: accent.withValues(alpha: 0.34),
              blurRadius: 24,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.login_rounded, size: 20, color: fg),
            const SizedBox(width: 10),
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  uwuLabel('Bejelentkezés KRÉTA-val', enabled: uwuOn),
                  maxLines: 1,
                  softWrap: false,
                  style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w800,
                    color: fg,
                    letterSpacing: -0.2,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildGlassDemoButton({
    required Color cardStroke,
    required bool uwuOn,
  }) {
    if (isIOSPlatform && NativeIosLiquidGlassSurface.shouldUseNativeView) {
      return NativeIosGlassButton(
        key: const ValueKey<String>('login-demo-mode-button'),
        onTap: () {
          HapticFeedback.selectionClick();
          widget.onEnterDemoMode?.call();
        },
        title: uwuLabel('Demó mód', enabled: uwuOn),
        icon: Icons.play_circle_outline_rounded,
        sfSymbol: 'play.circle',
        shape: NativeIosGlassButtonShape.capsule,
        height: 50,
        fontSize: 14.5,
        iconSize: 19,
        foregroundColor: Colors.white.withValues(alpha: 0.92),
      );
    }
    return TactileBounce(
      pressedScale: 0.975,
      onTap: () {
        HapticFeedback.selectionClick();
        widget.onEnterDemoMode?.call();
      },
      child: ClipRRect(
        borderRadius: BorderRadius.circular(999),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
          child: Container(
            key: const ValueKey<String>('login-demo-mode-button'),
            height: 50,
            padding: const EdgeInsets.symmetric(horizontal: 18),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(999),
              color: Colors.white.withValues(alpha: 0.07),
              border: Border.all(color: cardStroke, width: 1.0),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.play_circle_outline_rounded,
                  size: 19,
                  color: Colors.white.withValues(alpha: 0.88),
                ),
                const SizedBox(width: 9),
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      uwuLabel('Demó mód', enabled: uwuOn),
                      maxLines: 1,
                      softWrap: false,
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: Colors.white.withValues(alpha: 0.92),
                        letterSpacing: -0.1,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _OledAmbientGlowPainter extends CustomPainter {
  final Color accent;
  final double intensity;
  final double verticalShift;

  const _OledAmbientGlowPainter({
    required this.accent,
    required this.intensity,
    required this.verticalShift,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(
      size.width * 0.5,
      size.height * (0.34 + verticalShift * 0.35),
    );
    final radius = math.max(size.width, size.height) * 0.62;
    final paint = Paint()
      ..shader = RadialGradient(
        colors: [
          accent.withValues(alpha: intensity.clamp(0.0, 0.35)),
          accent.withValues(alpha: (intensity * 0.32).clamp(0.0, 0.14)),
          Colors.transparent,
        ],
        stops: const [0.0, 0.45, 1.0],
      ).createShader(Rect.fromCircle(center: center, radius: radius));
    canvas.drawRect(Offset.zero & size, paint);
  }

  @override
  bool shouldRepaint(covariant _OledAmbientGlowPainter oldDelegate) {
    return oldDelegate.accent != accent ||
        (oldDelegate.intensity - intensity).abs() > 0.004 ||
        (oldDelegate.verticalShift - verticalShift).abs() > 0.004;
  }
}
