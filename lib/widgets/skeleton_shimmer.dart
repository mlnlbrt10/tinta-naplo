import 'package:flutter/material.dart';

import '../services/token_storage_service.dart';
import '../theme/minimalist_tokens.dart';
import '../theme/oled_theme.dart';
import 'glass_card.dart';
import 'tinta_liquid_glass.dart';

/// Shared dark-glass skeleton shimmer placeholder matching the exact `Főoldal`
/// hero lesson card, filter chip bar, and circular-badge activity feed cards.
class HomeSkeletonFeed extends StatefulWidget {
  final UserProfilePrefs prefs;

  const HomeSkeletonFeed({
    super.key,
    required this.prefs,
  });

  @override
  State<HomeSkeletonFeed> createState() => _HomeSkeletonFeedState();
}

class _HomeSkeletonFeedState extends State<HomeSkeletonFeed>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _shimmerController;
  AppLifecycleState? _lifecycleState;

  @override
  void initState() {
    super.initState();
    _lifecycleState = WidgetsBinding.instance.lifecycleState;
    WidgetsBinding.instance.addObserver(this);
    TintaLiquidGlassManager.backgroundEffectsPaused.addListener(_syncTicker);
    TintaLiquidGlassManager.appForeground.addListener(_syncTicker);
    _shimmerController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1350),
    );
  }

  void _syncTicker() {
    if (!mounted) return;
    final tickerEnabled = TickerMode.valuesOf(context).enabled;
    final routeIsCurrent = ModalRoute.of(context)?.isCurrent ?? true;
    final appActive =
        (_lifecycleState == null || _lifecycleState == AppLifecycleState.resumed) &&
        TintaLiquidGlassManager.isAppForeground &&
        !TintaLiquidGlassManager.isBackgroundEffectsPaused;
    final shouldAnimate = tickerEnabled && routeIsCurrent && appActive;
    if (shouldAnimate && !_shimmerController.isAnimating) {
      _shimmerController.repeat();
    } else if (!shouldAnimate && _shimmerController.isAnimating) {
      _shimmerController.stop(canceled: false);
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
    if (state != AppLifecycleState.resumed) {
      if (_shimmerController.isAnimating) {
        _shimmerController.stop(canceled: false);
      }
      return;
    }
    _syncTicker();
  }

  @override
  void dispose() {
    TintaLiquidGlassManager.backgroundEffectsPaused.removeListener(_syncTicker);
    TintaLiquidGlassManager.appForeground.removeListener(_syncTicker);
    WidgetsBinding.instance.removeObserver(this);
    _shimmerController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark ||
        widget.prefs.themeStyle != AppThemeStyle.light;

    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _shimmerController,
        builder: (context, _) {
          final sweep = Curves.easeInOutSine.transform(_shimmerController.value);
          return ListView(
            physics: const AlwaysScrollableScrollPhysics(
              parent: BouncingScrollPhysics(),
            ),
            padding: const EdgeInsets.fromLTRB(0, 12, 0, 116),
            children: [
              // Next lesson hero skeleton matching SoftGlassCard(padding: 20)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: SoftGlassCard(
                  prefs: widget.prefs,
                  isExpanded: true,
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          _bone(
                            width: 52,
                            height: 52,
                            borderRadius: OledTheme.badgeRadius,
                            isDark: isDark,
                            sweep: sweep,
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                _bone(
                                  width: 168,
                                  height: 18,
                                  isDark: isDark,
                                  sweep: sweep,
                                ),
                                const SizedBox(height: 8),
                                _bone(
                                  width: 122,
                                  height: 13,
                                  isDark: isDark,
                                  sweep: sweep,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      _bone(
                        width: double.infinity,
                        height: 36,
                        borderRadius: BorderRadius.circular(22),
                        isDark: isDark,
                        sweep: sweep,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 24),
              // Filter chip bar skeleton matching ActivityFeedFilter strip
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    _bone(
                      width: 74,
                      height: 36,
                      borderRadius: BorderRadius.circular(22),
                      isDark: isDark,
                      sweep: sweep,
                    ),
                    const SizedBox(width: 8),
                    _bone(
                      width: 76,
                      height: 36,
                      borderRadius: BorderRadius.circular(22),
                      isDark: isDark,
                      sweep: sweep,
                    ),
                    const SizedBox(width: 8),
                    _bone(
                      width: 72,
                      height: 36,
                      borderRadius: BorderRadius.circular(22),
                      isDark: isDark,
                      sweep: sweep,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _bone(
                        width: double.infinity,
                        height: 36,
                        borderRadius: BorderRadius.circular(22),
                        isDark: isDark,
                        sweep: sweep,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
                      child: Row(
                        children: [
                          _bone(
                            width: 44,
                            height: 15,
                            isDark: isDark,
                            sweep: sweep,
                          ),
                          const SizedBox(width: 8),
                          _bone(
                            width: 58,
                            height: 12,
                            isDark: isDark,
                            sweep: sweep,
                          ),
                          const Spacer(),
                          _bone(
                            width: 24,
                            height: 20,
                            borderRadius: BorderRadius.circular(999),
                            isDark: isDark,
                            sweep: sweep,
                          ),
                        ],
                      ),
                    ),
                    for (int i = 0; i < 4; i++)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: SoftGlassCard(
                          prefs: widget.prefs,
                          isExpanded: true,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 13,
                            vertical: 10,
                          ),
                          borderRadius: BorderRadius.circular(18),
                          child: Row(
                            children: [
                              _bone(
                                width: 38,
                                height: 38,
                                isCircle: true,
                                isDark: isDark,
                                sweep: sweep,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        _bone(
                                          width: i.isEven ? 132 : 108,
                                          height: 13.5,
                                          isDark: isDark,
                                          sweep: sweep,
                                        ),
                                        const Spacer(),
                                        _bone(
                                          width: 42,
                                          height: 11,
                                          isDark: isDark,
                                          sweep: sweep,
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 6),
                                    _bone(
                                      width: i.isEven ? 186 : 154,
                                      height: 12,
                                      isDark: isDark,
                                      sweep: sweep,
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _bone({
    required double width,
    required double height,
    required bool isDark,
    required double sweep,
    BorderRadius? borderRadius,
    bool isCircle = false,
  }) {
    final baseColor = isDark
        ? Colors.white.withValues(alpha: 0.06)
        : Colors.black.withValues(alpha: 0.06);
    final highlightColor = isDark
        ? Colors.white.withValues(alpha: 0.14)
        : Colors.black.withValues(alpha: 0.12);
    final beginX = -1.4 + sweep * 2.8;

    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        shape: isCircle ? BoxShape.circle : BoxShape.rectangle,
        borderRadius: isCircle ? null : (borderRadius ?? BorderRadius.circular(8)),
        gradient: LinearGradient(
          begin: Alignment(beginX - 0.6, -0.2),
          end: Alignment(beginX + 0.6, 0.2),
          colors: [baseColor, highlightColor, baseColor],
          stops: const [0.0, 0.5, 1.0],
        ),
      ),
    );
  }
}

/// Shared shimmer bone builder that adapts smoothly to OLED dark, Light, and
/// Liquid Glass surfaces.
Widget _buildAdaptiveShimmerBone({
  double? width,
  required double height,
  required ThemeData theme,
  required UserProfilePrefs prefs,
  required double sweep,
  BorderRadius? borderRadius,
  bool isCircle = false,
}) {
  final isDark = theme.brightness == Brightness.dark;
  final liquid = resolveLiquidGlassEnabled(prefs);
  final scheme = theme.colorScheme;
  final baseColor = isDark
      ? Colors.white.withValues(alpha: liquid ? 0.08 : 0.06)
      : scheme.onSurface.withValues(alpha: liquid ? 0.08 : 0.065);
  final highlightColor = isDark
      ? Colors.white.withValues(alpha: liquid ? 0.18 : 0.145)
      : scheme.onSurface.withValues(alpha: liquid ? 0.15 : 0.13);
  final beginX = -1.4 + sweep * 2.8;

  return Container(
    width: width,
    height: height,
    decoration: BoxDecoration(
      shape: isCircle ? BoxShape.circle : BoxShape.rectangle,
      borderRadius:
          isCircle ? null : (borderRadius ?? BorderRadius.circular(8)),
      gradient: LinearGradient(
        begin: Alignment(beginX - 0.6, -0.2),
        end: Alignment(beginX + 0.6, 0.2),
        colors: [baseColor, highlightColor, baseColor],
        stops: const [0.0, 0.5, 1.0],
      ),
    ),
  );
}

/// Lifecycle-aware shimmer sweep mixin shared by ghost skeleton layouts.
mixin _ShimmerSweepMixin<T extends StatefulWidget>
    on State<T>, SingleTickerProviderStateMixin<T>, WidgetsBindingObserver {
  late final AnimationController shimmerController;
  AppLifecycleState? _lifecycleState;

  void initShimmer() {
    _lifecycleState = WidgetsBinding.instance.lifecycleState;
    WidgetsBinding.instance.addObserver(this);
    TintaLiquidGlassManager.backgroundEffectsPaused.addListener(
      syncShimmerTicker,
    );
    TintaLiquidGlassManager.appForeground.addListener(syncShimmerTicker);
    shimmerController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1350),
    );
  }

  void syncShimmerTicker() {
    if (!mounted) return;
    final tickerEnabled = TickerMode.valuesOf(context).enabled;
    final routeIsCurrent = ModalRoute.of(context)?.isCurrent ?? true;
    final appActive =
        (_lifecycleState == null || _lifecycleState == AppLifecycleState.resumed) &&
        TintaLiquidGlassManager.isAppForeground &&
        !TintaLiquidGlassManager.isBackgroundEffectsPaused;
    final shouldAnimate = tickerEnabled && routeIsCurrent && appActive;
    if (shouldAnimate && !shimmerController.isAnimating) {
      shimmerController.repeat();
    } else if (!shouldAnimate && shimmerController.isAnimating) {
      shimmerController.stop(canceled: false);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    syncShimmerTicker();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _lifecycleState = state;
    if (state != AppLifecycleState.resumed) {
      if (shimmerController.isAnimating) {
        shimmerController.stop(canceled: false);
      }
      return;
    }
    syncShimmerTicker();
  }

  void disposeShimmer() {
    TintaLiquidGlassManager.backgroundEffectsPaused.removeListener(
      syncShimmerTicker,
    );
    TintaLiquidGlassManager.appForeground.removeListener(syncShimmerTicker);
    WidgetsBinding.instance.removeObserver(this);
    shimmerController.dispose();
  }
}

/// Ghost skeleton placeholder cards matching the exact geometry of
/// `buildOledLessonCard` on the `Órarend` screen across OLED dark, Light,
/// Liquid Glass, and Minimalist themes.
class TimetableSkeletonList extends StatefulWidget {
  final UserProfilePrefs prefs;
  final int cardCount;
  final bool includeDayHeader;
  final bool shrinkWrap;
  final ScrollPhysics? physics;
  final EdgeInsetsGeometry? padding;

  const TimetableSkeletonList({
    super.key,
    required this.prefs,
    this.cardCount = 6,
    this.includeDayHeader = true,
    this.shrinkWrap = false,
    this.physics,
    this.padding,
  });

  @override
  State<TimetableSkeletonList> createState() => _TimetableSkeletonListState();
}

class _TimetableSkeletonListState extends State<TimetableSkeletonList>
    with
        SingleTickerProviderStateMixin,
        WidgetsBindingObserver,
        _ShimmerSweepMixin {
  static const List<double> _titleFactors = [0.64, 0.50, 0.72, 0.56, 0.68, 0.46];
  static const List<double> _subFactors = [0.54, 0.44, 0.60, 0.48, 0.56, 0.40];

  @override
  void initState() {
    super.initState();
    initShimmer();
  }

  @override
  void dispose() {
    disposeShimmer();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final min = MinimalistTokens.of(widget.prefs);
    final cardBorderRadius =
        min.enabled ? min.cardRadius : BorderRadius.circular(16);
    final cardPadding = min.enabled
        ? const EdgeInsets.symmetric(horizontal: 10, vertical: 6)
        : const EdgeInsets.symmetric(horizontal: 14, vertical: 11);
    final badgeSize = min.enabled ? 28.0 : 38.0;
    final listPadding = widget.padding ??
        (widget.includeDayHeader
            ? EdgeInsets.fromLTRB(
                min.horizontalPagePadding,
                0,
                min.horizontalPagePadding,
                100,
              )
            : EdgeInsets.zero);

    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: shimmerController,
        builder: (context, _) {
          final sweep = Curves.easeInOutSine.transform(shimmerController.value);
          final children = <Widget>[
            if (widget.includeDayHeader)
              Padding(
                padding: EdgeInsets.fromLTRB(
                  2,
                  min.enabled ? 7 : 15,
                  2,
                  min.enabled ? 4 : 9,
                ),
                child: Row(
                  children: [
                    _buildAdaptiveShimmerBone(
                      width: min.enabled ? 116 : 142,
                      height: min.enabled ? 13 : 15,
                      theme: theme,
                      prefs: widget.prefs,
                      sweep: sweep,
                    ),
                    const Spacer(),
                    _buildAdaptiveShimmerBone(
                      width: min.enabled ? 38 : 44,
                      height: min.enabled ? 11 : 13,
                      theme: theme,
                      prefs: widget.prefs,
                      sweep: sweep,
                    ),
                  ],
                ),
              ),
            for (int i = 0; i < widget.cardCount; i++)
              Padding(
                padding: EdgeInsets.only(bottom: min.cardGap),
                child: SoftGlassCard(
                  key: ValueKey<String>('timetable-skeleton-card-$i'),
                  prefs: widget.prefs,
                  padding: cardPadding,
                  borderRadius: cardBorderRadius,
                  border: Border.all(
                    color: theme.dividerColor,
                    width: min.borderWidth,
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      _buildAdaptiveShimmerBone(
                        width: badgeSize,
                        height: badgeSize,
                        isCircle: true,
                        theme: theme,
                        prefs: widget.prefs,
                        sweep: sweep,
                      ),
                      SizedBox(width: min.enabled ? 9 : 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            FractionallySizedBox(
                              widthFactor: _titleFactors[i % _titleFactors.length],
                              alignment: Alignment.centerLeft,
                              child: _buildAdaptiveShimmerBone(
                                height: min.enabled ? 13 : 15,
                                theme: theme,
                                prefs: widget.prefs,
                                sweep: sweep,
                              ),
                            ),
                            SizedBox(height: min.enabled ? 4 : 6),
                            FractionallySizedBox(
                              widthFactor: _subFactors[i % _subFactors.length],
                              alignment: Alignment.centerLeft,
                              child: _buildAdaptiveShimmerBone(
                                height: min.enabled ? 10 : 12,
                                theme: theme,
                                prefs: widget.prefs,
                                sweep: sweep,
                              ),
                            ),
                          ],
                        ),
                      ),
                      SizedBox(width: min.enabled ? 8 : 12),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _buildAdaptiveShimmerBone(
                            width: min.enabled ? 32 : 38,
                            height: min.enabled ? 11 : 12.5,
                            theme: theme,
                            prefs: widget.prefs,
                            sweep: sweep,
                            borderRadius: BorderRadius.circular(5),
                          ),
                          const SizedBox(height: 3),
                          _buildAdaptiveShimmerBone(
                            width: min.enabled ? 28 : 34,
                            height: min.enabled ? 9.5 : 11,
                            theme: theme,
                            prefs: widget.prefs,
                            sweep: sweep,
                            borderRadius: BorderRadius.circular(5),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
          ];

          if (widget.shrinkWrap) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: children,
            );
          }

          return ListView(
            primary: false,
            physics: widget.physics ??
                const AlwaysScrollableScrollPhysics(
                  parent: BouncingScrollPhysics(),
                ),
            padding: listPadding,
            children: children,
          );
        },
      ),
    );
  }
}

/// Ghost skeleton placeholder for the landscape multi-column weekly timetable board.
class TimetableWeeklySkeletonBoard extends StatefulWidget {
  final UserProfilePrefs prefs;
  final int dayCount;

  const TimetableWeeklySkeletonBoard({
    super.key,
    required this.prefs,
    this.dayCount = 5,
  });

  @override
  State<TimetableWeeklySkeletonBoard> createState() =>
      _TimetableWeeklySkeletonBoardState();
}

class _TimetableWeeklySkeletonBoardState
    extends State<TimetableWeeklySkeletonBoard>
    with
        SingleTickerProviderStateMixin,
        WidgetsBindingObserver,
        _ShimmerSweepMixin {
  @override
  void initState() {
    super.initState();
    initShimmer();
  }

  @override
  void dispose() {
    disposeShimmer();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cols = widget.dayCount.clamp(5, 7);
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: shimmerController,
        builder: (context, _) {
          final sweep = Curves.easeInOutSine.transform(shimmerController.value);
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: List.generate(cols, (col) {
              return Expanded(
                child: Padding(
                  padding: EdgeInsets.only(right: col < cols - 1 ? 6 : 0),
                  child: SoftGlassCard(
                    prefs: widget.prefs,
                    padding: const EdgeInsets.all(6),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: theme.dividerColor),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _buildAdaptiveShimmerBone(
                          height: 22,
                          theme: theme,
                          prefs: widget.prefs,
                          sweep: sweep,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        const SizedBox(height: 6),
                        for (int r = 0; r < 6; r++)
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.only(bottom: 4),
                              child: _buildAdaptiveShimmerBone(
                                height: double.infinity,
                                theme: theme,
                                prefs: widget.prefs,
                                sweep: sweep,
                                borderRadius: BorderRadius.circular(8),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              );
            }),
          );
        },
      ),
    );
  }
}

/// Ghost skeleton placeholder cards matching `_SubjectAbsenceCard` while full
/// weekly timetable denominators hydrate so absence percentages never jump.
class SubjectAbsenceSkeletonList extends StatefulWidget {
  final UserProfilePrefs prefs;
  final int cardCount;

  const SubjectAbsenceSkeletonList({
    super.key,
    required this.prefs,
    this.cardCount = 5,
  });

  @override
  State<SubjectAbsenceSkeletonList> createState() =>
      _SubjectAbsenceSkeletonListState();
}

class _SubjectAbsenceSkeletonListState extends State<SubjectAbsenceSkeletonList>
    with
        SingleTickerProviderStateMixin,
        WidgetsBindingObserver,
        _ShimmerSweepMixin {
  static const List<double> _titleFactors = [0.58, 0.46, 0.66, 0.52, 0.60];
  static const List<double> _metaFactors = [0.42, 0.36, 0.48, 0.38, 0.44];

  @override
  void initState() {
    super.initState();
    initShimmer();
  }

  @override
  void dispose() {
    disposeShimmer();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final min = MinimalistTokens.of(widget.prefs);
    final radius = min.enabled ? min.cardRadius : OledTheme.largeRadius;

    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: shimmerController,
        builder: (context, _) {
          final sweep = Curves.easeInOutSine.transform(shimmerController.value);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              for (int i = 0; i < widget.cardCount; i++)
                Padding(
                  padding: EdgeInsets.only(bottom: min.enabled ? 5 : 10),
                  child: SoftGlassCard(
                    key: ValueKey<String>('absence-subject-skeleton-$i'),
                    prefs: widget.prefs,
                    borderRadius: radius,
                    child: ClipRRect(
                      borderRadius: radius,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Padding(
                            padding: min.enabled
                                ? const EdgeInsets.fromLTRB(10, 7, 10, 6)
                                : const EdgeInsets.fromLTRB(16, 14, 14, 12),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      FractionallySizedBox(
                                        widthFactor: _titleFactors[
                                            i % _titleFactors.length],
                                        alignment: Alignment.centerLeft,
                                        child: _buildAdaptiveShimmerBone(
                                          height: min.enabled ? 13 : 15.5,
                                          theme: theme,
                                          prefs: widget.prefs,
                                          sweep: sweep,
                                        ),
                                      ),
                                      SizedBox(height: min.enabled ? 4 : 6),
                                      FractionallySizedBox(
                                        widthFactor: _metaFactors[
                                            i % _metaFactors.length],
                                        alignment: Alignment.centerLeft,
                                        child: _buildAdaptiveShimmerBone(
                                          height: min.enabled ? 10 : 12,
                                          theme: theme,
                                          prefs: widget.prefs,
                                          sweep: sweep,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                SizedBox(width: min.enabled ? 8 : 10),
                                _buildAdaptiveShimmerBone(
                                  width: min.enabled ? 44 : 54,
                                  height: min.enabled ? 22 : 28,
                                  theme: theme,
                                  prefs: widget.prefs,
                                  sweep: sweep,
                                  borderRadius: BorderRadius.circular(
                                    min.enabled ? 7 : 10,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          _buildAdaptiveShimmerBone(
                            height: min.enabled ? 2 : 3,
                            theme: theme,
                            prefs: widget.prefs,
                            sweep: sweep,
                            borderRadius: BorderRadius.zero,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
