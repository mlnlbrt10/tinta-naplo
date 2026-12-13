import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/token_storage_service.dart';
import '../theme/oled_theme.dart';
import '../utils/platform_support.dart';
import '../utils/uwu_helper.dart';
import '../widgets/animation_helpers.dart';
import '../widgets/device_mockup_3d.dart';
import '../widgets/privacy_legal_modal.dart';

/// Minimalist, calm OLED Login & Onboarding screen featuring a platform-specific
/// 3D hardware device mockup (`Samsung Galaxy S24 Ultra` on Android, `iPhone 12
/// mini` on iOS) with subtle interactive tilt driven by page swipe progress.
class LoginScreen extends StatefulWidget {
  final UserProfilePrefs prefs;
  final VoidCallback onLaunchWebAuth;

  const LoginScreen({
    super.key,
    required this.prefs,
    required this.onLaunchWebAuth,
  });

  static const String fixedStatusBarTime = '08:02';

  /// Extracts `HH:MM` from real screenshot EXIF `DateTimeOriginal`, Android
  /// screenshot filenames (`Screenshot_YYYYMMDD_HHMMSS`), or file timestamps.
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

class _OnboardingSlideSpec {
  final String androidAsset;
  final String iosAsset;
  final String title;
  final String subtitle;
  final IconData fallbackIcon;

  const _OnboardingSlideSpec({
    required this.androidAsset,
    required this.iosAsset,
    required this.title,
    required this.subtitle,
    required this.fallbackIcon,
  });

  String assetPathForPlatform(bool isIOS) => isIOS ? iosAsset : androidAsset;
}

class _LoginScreenState extends State<LoginScreen> {
  static const Color _oledCanvas = Color(0xFF0A0D0B);
  static const Color _cardSurface = Color(0xFF141816);
  static const Color _cardBorder = Color(0xFF222825);
  static const Color _crispOffWhite = Color(0xFFF8FAFC);
  static const Color _mutedSubtitle = Color(0xFF9BA6A0);
  static const Color _emeraldAccent = Color(0xFF10B981);

  static const List<_OnboardingSlideSpec> _slides = [
    _OnboardingSlideSpec(
      androidAsset: 'assets/screenshots/android_home.png',
      iosAsset: 'assets/screenshots/ios_home.png',
      title: 'Minden egy pillantásra',
      subtitle: 'Óráid, jegyeid és teendőid egyetlen letisztult felületen.',
      fallbackIcon: Icons.home_rounded,
    ),
    _OnboardingSlideSpec(
      androidAsset: 'assets/screenshots/android_scholarship.png',
      iosAsset: 'assets/screenshots/ios_scholarship.png',
      title: 'Ösztöndíjkalkulátor',
      subtitle: 'Kövesd valós időben az átlagodat és a várható ösztöndíjadat.',
      fallbackIcon: Icons.calculate_rounded,
    ),
    _OnboardingSlideSpec(
      androidAsset: 'assets/screenshots/android_commute.png',
      iosAsset: 'assets/screenshots/ios_commute.png',
      title: 'Utazás az órarendben',
      subtitle: 'Napi járatok, átszállások és B-tervek élő MenetrendGO adatokkal.',
      fallbackIcon: Icons.directions_transit_rounded,
    ),
    _OnboardingSlideSpec(
      androidAsset: 'assets/screenshots/android_streak.png',
      iosAsset: 'assets/screenshots/ios_streak.png',
      title: 'Építsd a szériádat',
      subtitle: 'Tartsd fenn a lendületet jó jegyekkel és hibátlan hetekkel.',
      fallbackIcon: Icons.local_fire_department_rounded,
    ),
    _OnboardingSlideSpec(
      androidAsset: 'assets/screenshots/android_wrapped.png',
      iosAsset: 'assets/screenshots/ios_wrapped.png',
      title: 'Tinta Napló Wrapped',
      subtitle: 'Havi, félévi és év végi statisztikák megosztható kártyákon.',
      fallbackIcon: Icons.auto_awesome_rounded,
    ),
  ];

  final PageController _pageController = PageController();
  Timer? _autoAdvanceTimer;
  Timer? _resumeTimer;
  int _currentIndex = 0;
  double _pagePosition = 0.0;
  bool _userTouching = false;
  bool _screenshotsPrecached = false;

  @override
  void initState() {
    super.initState();
    _pageController.addListener(_onPageScroll);
    _startAutoAdvance();
  }

  void _onPageScroll() {
    if (!_pageController.hasClients) return;
    final nextPos = _pageController.page ?? _currentIndex.toDouble();
    if ((nextPos - _pagePosition).abs() > 0.002 && mounted) {
      setState(() => _pagePosition = nextPos);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_screenshotsPrecached) {
      _screenshotsPrecached = true;
      final isIOS = isIOSPlatform;
      for (final slide in _slides) {
        unawaited(
          precacheImage(
            AssetImage(slide.assetPathForPlatform(isIOS)),
            context,
            onError: (_, __) {},
          ).catchError((_) {}),
        );
      }
    }
  }

  void _startAutoAdvance() {
    _autoAdvanceTimer?.cancel();
    _autoAdvanceTimer = Timer.periodic(
      const Duration(milliseconds: 4500),
      (_) {
        if (!mounted || _userTouching || !_pageController.hasClients) {
          return;
        }
        final nextIndex = (_currentIndex + 1) % _slides.length;
        _pageController.animateToPage(
          nextIndex,
          duration: const Duration(milliseconds: 480),
          curve: Curves.easeOutCubic,
        );
      },
    );
  }

  void _onUserTouchStart() {
    _userTouching = true;
    _resumeTimer?.cancel();
    _autoAdvanceTimer?.cancel();
  }

  void _onUserTouchEnd() {
    _userTouching = false;
    _resumeTimer?.cancel();
    _resumeTimer = Timer(const Duration(milliseconds: 4500), () {
      if (!mounted || _userTouching) return;
      _startAutoAdvance();
    });
  }

  void _jumpToSlide(int index) {
    if (!_pageController.hasClients || index == _currentIndex) return;
    _onUserTouchStart();
    _pageController
        .animateToPage(
          index,
          duration: const Duration(milliseconds: 420),
          curve: Curves.easeOutCubic,
        )
        .whenComplete(_onUserTouchEnd);
  }

  @override
  void dispose() {
    _autoAdvanceTimer?.cancel();
    _resumeTimer?.cancel();
    _pageController.removeListener(_onPageScroll);
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final useIOS = isIOSPlatform;
    final activeSlide = _slides[_currentIndex];
    final double tiltDelta = _pagePosition - _pagePosition.round();

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: OledTheme.systemOverlayStyleForBrightness(Brightness.dark),
      child: Scaffold(
        backgroundColor: _oledCanvas,
        body: ColoredBox(
          color: _oledCanvas,
          child: SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final compactHeight = constraints.maxHeight < 680;
                    return Padding(
                      padding: EdgeInsets.fromLTRB(
                        20,
                        compactHeight ? 12 : 18,
                        20,
                        compactHeight ? 12 : 18,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _buildTopHeader(
                            theme,
                            scheme,
                            compactHeight: compactHeight,
                          ),
                          SizedBox(height: compactHeight ? 12 : 20),
                          Expanded(
                            child: Listener(
                              onPointerDown: (_) => _onUserTouchStart(),
                              onPointerUp: (_) => _onUserTouchEnd(),
                              onPointerCancel: (_) => _onUserTouchEnd(),
                              child: DeviceMockup3D(
                                tiltDelta: tiltDelta,
                                accentColor: _emeraldAccent,
                                screenChild: PageView.builder(
                                  controller: _pageController,
                                  physics: const BouncingScrollPhysics(),
                                  itemCount: _slides.length,
                                  onPageChanged: (idx) {
                                    HapticFeedback.lightImpact();
                                    if (mounted) {
                                      setState(() => _currentIndex = idx);
                                    }
                                  },
                                  itemBuilder: (context, index) =>
                                      _buildDeviceScreenSlide(
                                    theme,
                                    _slides[index],
                                    isIOS: useIOS,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          SizedBox(height: compactHeight ? 14 : 22),
                          _buildSlideCopy(
                            theme,
                            activeSlide,
                            compactHeight: compactHeight,
                          ),
                          SizedBox(height: compactHeight ? 10 : 14),
                          _buildCapsuleDots(scheme),
                          SizedBox(height: compactHeight ? 14 : 20),
                          _buildBottomActionArea(
                            theme,
                            scheme,
                            compactHeight: compactHeight,
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTopHeader(
    ThemeData theme,
    ColorScheme scheme, {
    required bool compactHeight,
  }) {
    return Row(
      children: [
        Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: _cardSurface,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: _cardBorder, width: 1.0),
          ),
          clipBehavior: Clip.antiAlias,
          child: Image.asset(
            'assets/images/tinta_icon.png',
            fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => Icon(
              Icons.menu_book_rounded,
              size: 20,
              color: scheme.primary,
            ),
          ),
        ),
        const SizedBox(width: 11),
        Text(
          uwu('Tinta Napló'),
          style: theme.textTheme.titleLarge?.copyWith(
            fontSize: compactHeight ? 18 : 20,
            fontWeight: FontWeight.w800,
            color: _crispOffWhite,
            letterSpacing: -0.4,
          ),
        ),
      ],
    );
  }

  Widget _buildDeviceScreenSlide(
    ThemeData theme,
    _OnboardingSlideSpec slide, {
    required bool isIOS,
  }) {
    return ColoredBox(
      color: _oledCanvas,
      child: Image.asset(
        slide.assetPathForPlatform(isIOS),
        fit: BoxFit.cover,
        filterQuality: FilterQuality.medium,
        errorBuilder: (_, __, ___) => _buildPlaceholderScreen(theme, slide),
      ),
    );
  }

  Widget _buildPlaceholderScreen(
    ThemeData theme,
    _OnboardingSlideSpec slide,
  ) {
    return Container(
      color: _oledCanvas,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 28),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              color: _cardSurface,
              shape: BoxShape.circle,
              border: Border.all(color: _cardBorder),
            ),
            child: Icon(
              slide.fallbackIcon,
              size: 24,
              color: _emeraldAccent,
            ),
          ),
          const SizedBox(height: 14),
          Text(
            uwu(slide.title),
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.titleSmall?.copyWith(
              color: _crispOffWhite,
              fontWeight: FontWeight.w700,
              fontSize: 13.5,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            uwu(slide.subtitle),
            textAlign: TextAlign.center,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(
              color: _mutedSubtitle,
              fontSize: 11,
              height: 1.35,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSlideCopy(
    ThemeData theme,
    _OnboardingSlideSpec slide, {
    required bool compactHeight,
  }) {
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 240),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      child: Column(
        key: ValueKey<int>(_currentIndex),
        mainAxisSize: MainAxisSize.min,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              uwu(slide.title),
              maxLines: 1,
              textAlign: TextAlign.center,
              style: theme.textTheme.titleLarge?.copyWith(
                fontSize: compactHeight ? 20 : 22,
                fontWeight: FontWeight.w700,
                color: _crispOffWhite,
                letterSpacing: -0.4,
                height: 1.18,
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            uwu(slide.subtitle),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontSize: 14,
              fontWeight: FontWeight.w400,
              color: _mutedSubtitle,
              height: 1.38,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCapsuleDots(ColorScheme scheme) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: List.generate(_slides.length, (i) {
        final isActive = i == _currentIndex;
        return GestureDetector(
          key: ValueKey<String>('login-slide-dot-$i'),
          behavior: HitTestBehavior.opaque,
          onTap: () => _jumpToSlide(i),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 8),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 240),
              curve: Curves.easeOutCubic,
              width: isActive ? 20 : 6,
              height: 6,
              decoration: BoxDecoration(
                color: isActive
                    ? scheme.primary
                    : _crispOffWhite.withValues(alpha: 0.24),
                borderRadius: BorderRadius.circular(999),
              ),
            ),
          ),
        );
      }),
    );
  }

  Widget _buildBottomActionArea(
    ThemeData theme,
    ColorScheme scheme, {
    required bool compactHeight,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        TactileBounce(
          pressedScale: 0.98,
          onTap: () {
            HapticFeedback.lightImpact();
            widget.onLaunchWebAuth();
          },
          child: Container(
            height: 54,
            decoration: BoxDecoration(
              color: scheme.primary,
              borderRadius: BorderRadius.circular(27),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.lock_outline_rounded,
                  size: 18,
                  color: scheme.onPrimary,
                ),
                const SizedBox(width: 9),
                Flexible(
                  child: Text(
                    uwu('Bejelentkezés KRÉTA-val'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: scheme.onPrimary,
                      fontWeight: FontWeight.w800,
                      fontSize: 15,
                      letterSpacing: -0.1,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        SizedBox(height: compactHeight ? 8 : 10),
        Center(
          child: GestureDetector(
            key: const ValueKey<String>('login-privacy-legal-link'),
            behavior: HitTestBehavior.opaque,
            onTap: () {
              HapticFeedback.selectionClick();
              showPrivacyAndLegalModal(context, prefs: widget.prefs);
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: Text(
                uwu('Nem hivatalos e-KRÉTA kliens • Adatvédelem'),
                textAlign: TextAlign.center,
                style: theme.textTheme.labelSmall?.copyWith(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w500,
                  color: _mutedSubtitle.withValues(alpha: 0.72),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
