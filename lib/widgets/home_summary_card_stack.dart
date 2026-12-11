import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/token_storage_service.dart';
import '../theme/minimalist_tokens.dart';
import '../utils/uwu_helper.dart';
import 'tinta_liquid_glass.dart';

/// Descriptor for a single summary tile inside [HomeSummaryCardStack].
class HomeSummaryStackItem {
  final String id;
  final String label;
  final IconData icon;
  final Widget card;

  const HomeSummaryStackItem({
    required this.id,
    required this.label,
    required this.icon,
    required this.card,
  });
}

/// Compact, swipeable/scrollable card stack for `Főoldal` top summary tiles
/// (active/next lesson, MenetrendGO, absence alert, etc.).
///
/// Key layout guarantees:
/// - Shrinks dynamically (`mainAxisSize: MainAxisSize.min`) around the active
///   top card with zero empty vertical gap above the filter bar.
/// - Renders peeked background card(s) strictly centered behind the top card
///   with matching `BorderRadius`, `Transform.scale(scale: 0.95)`, a subtle
///   `7px` downward offset, and matching dark glass fill/border so there is
///   zero flat grey rectangle artifact sticking out below.
/// - Tapping the stack expand pill opens a clean popup sheet displaying all
///   summary cards at once.
class HomeSummaryCardStack extends StatefulWidget {
  final List<HomeSummaryStackItem> items;
  final UserProfilePrefs prefs;
  final double horizontalPadding;

  const HomeSummaryCardStack({
    super.key,
    required this.items,
    required this.prefs,
    this.horizontalPadding = 16.0,
  });

  @override
  State<HomeSummaryCardStack> createState() => _HomeSummaryCardStackState();
}

class _HomeSummaryCardStackState extends State<HomeSummaryCardStack> {
  int _activeIndex = 0;
  int _slideDirection = 1;
  double _dragDeltaX = 0.0;

  void _stepTo(int nextIndex) {
    final len = widget.items.length;
    if (len <= 1) return;
    final wrapped = ((nextIndex % len) + len) % len;
    if (wrapped == _activeIndex) return;
    HapticFeedback.selectionClick();
    setState(() {
      _slideDirection = nextIndex > _activeIndex ? 1 : -1;
      _activeIndex = wrapped;
    });
  }

  void _openAllCardsSheet(BuildContext context) {
    HapticFeedback.lightImpact();
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final uwuOn = widget.prefs.uwuModeEnabled;

    TintaLiquidGlassManager.pushModalOverlay();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black54,
      builder: (sheetCtx) {
        final maxHeight = MediaQuery.sizeOf(sheetCtx).height * 0.82;
        return SafeArea(
          top: false,
          child: RepaintBoundary(
            child: Container(
              key: const ValueKey<String>('home-card-stack-sheet'),
              constraints: BoxConstraints(maxHeight: maxHeight),
              decoration: BoxDecoration(
                color: isDark
                    ? const Color(0xFF0E1016)
                    : scheme.surface,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(28),
                ),
                border: Border(
                  top: BorderSide(
                    color: isDark
                        ? Colors.white.withValues(alpha: 0.12)
                        : Colors.black.withValues(alpha: 0.08),
                  ),
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(height: 10),
                  Container(
                    width: 38,
                    height: 4,
                    decoration: BoxDecoration(
                      color: scheme.onSurface.withValues(alpha: 0.22),
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 14, 14, 10),
                    child: Row(
                      children: [
                        Icon(
                          Icons.layers_rounded,
                          size: 20,
                          color: scheme.primary,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            uwuLabel(
                              'Összes kártya (${widget.items.length})',
                              enabled: uwuOn,
                            ),
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        IconButton(
                          onPressed: () => Navigator.of(sheetCtx).pop(),
                          icon: const Icon(Icons.close_rounded, size: 20),
                          tooltip: uwuLabel('Bezárás', enabled: uwuOn),
                        ),
                      ],
                    ),
                  ),
                  Flexible(
                    child: SingleChildScrollView(
                      physics: const BouncingScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (int i = 0; i < widget.items.length; i++) ...[
                            if (i > 0) const SizedBox(height: 12),
                            widget.items[i].card,
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    ).whenComplete(TintaLiquidGlassManager.popModalOverlay);
  }

  @override
  Widget build(BuildContext context) {
    final items = widget.items;
    if (items.isEmpty) return const SizedBox.shrink();

    final min = MinimalistTokens.of(widget.prefs);
    final cardRadius = min.enabled ? 16.0 : 24.0;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final uwuOn = widget.prefs.uwuModeEnabled;

    if (items.length == 1) {
      return Padding(
        padding: EdgeInsets.symmetric(horizontal: widget.horizontalPadding),
        child: items.first.card,
      );
    }

    final safeIndex = _activeIndex.clamp(0, items.length - 1);
    final activeItem = items[safeIndex];
    final hasThirdCard = items.length >= 3;
    final peekOffset1 = 7.0;
    final peekOffset2 = 13.0;
    final bottomPeekClearance = hasThirdCard ? 14.0 : 8.0;

    final peekBorderColor1 = isDark
        ? Colors.white.withValues(alpha: 0.10)
        : Colors.black.withValues(alpha: 0.08);
    final peekFillColor1 = isDark
        ? Color.alphaBlend(
            Colors.white.withValues(alpha: 0.04),
            scheme.surfaceContainerHigh.withValues(alpha: 0.88),
          )
        : scheme.surfaceContainerHigh.withValues(alpha: 0.92);

    final peekBorderColor2 = isDark
        ? Colors.white.withValues(alpha: 0.06)
        : Colors.black.withValues(alpha: 0.05);
    final peekFillColor2 = isDark
        ? Color.alphaBlend(
            Colors.white.withValues(alpha: 0.02),
            scheme.surfaceContainer.withValues(alpha: 0.72),
          )
        : scheme.surfaceContainer.withValues(alpha: 0.76);

    return Padding(
      padding: EdgeInsets.symmetric(horizontal: widget.horizontalPadding),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          GestureDetector(
            behavior: HitTestBehavior.translucent,
            onHorizontalDragStart: (_) => _dragDeltaX = 0.0,
            onHorizontalDragUpdate: (details) {
              _dragDeltaX += details.delta.dx;
            },
            onHorizontalDragEnd: (details) {
              final velocity = details.primaryVelocity ?? 0.0;
              if (_dragDeltaX <= -36.0 || velocity <= -280.0) {
                _stepTo(safeIndex + 1);
              } else if (_dragDeltaX >= 36.0 || velocity >= 280.0) {
                _stepTo(safeIndex - 1);
              }
              _dragDeltaX = 0.0;
            },
            child: Padding(
              padding: EdgeInsets.only(bottom: bottomPeekClearance),
              child: Stack(
                alignment: Alignment.topCenter,
                clipBehavior: Clip.none,
                children: [
                  if (hasThirdCard)
                    Positioned.fill(
                      child: IgnorePointer(
                        child: Transform.translate(
                          offset: Offset(0, peekOffset2),
                          child: Transform.scale(
                            scale: 0.90,
                            alignment: Alignment.bottomCenter,
                            child: DecoratedBox(
                              key: const ValueKey<String>(
                                'home-card-stack-peek-2',
                              ),
                              decoration: BoxDecoration(
                                color: peekFillColor2,
                                borderRadius: BorderRadius.circular(cardRadius),
                                border: Border.all(
                                  color: peekBorderColor2,
                                  width: 1.0,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  Positioned.fill(
                    child: IgnorePointer(
                      child: Transform.translate(
                        offset: Offset(0, peekOffset1),
                        child: Transform.scale(
                          scale: 0.95,
                          alignment: Alignment.bottomCenter,
                          child: DecoratedBox(
                            key: const ValueKey<String>(
                              'home-card-stack-peek-1',
                            ),
                            decoration: BoxDecoration(
                              color: peekFillColor1,
                              borderRadius: BorderRadius.circular(cardRadius),
                              border: Border.all(
                                color: peekBorderColor1,
                                width: 1.0,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  AnimatedSize(
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOutCubic,
                    alignment: Alignment.topCenter,
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 220),
                      switchInCurve: Curves.easeOutCubic,
                      switchOutCurve: Curves.easeInCubic,
                      transitionBuilder: (child, animation) {
                        final offsetTween = Tween<Offset>(
                          begin: Offset(0.08 * _slideDirection, 0.0),
                          end: Offset.zero,
                        );
                        return FadeTransition(
                          opacity: animation,
                          child: SlideTransition(
                            position: offsetTween.animate(animation),
                            child: child,
                          ),
                        );
                      },
                      child: KeyedSubtree(
                        key: ValueKey<String>('home-stack-top-${activeItem.id}'),
                        child: activeItem.card,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              const SizedBox(width: 4),
              Expanded(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (int i = 0; i < items.length; i++)
                      GestureDetector(
                        key: ValueKey<String>('home-card-stack-dot-$i'),
                        onTap: () => _stepTo(i),
                        behavior: HitTestBehavior.opaque,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 3,
                            vertical: 4,
                          ),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 180),
                            curve: Curves.easeOutCubic,
                            width: i == safeIndex ? 18 : 6,
                            height: 6,
                            decoration: BoxDecoration(
                              color: i == safeIndex
                                  ? scheme.primary
                                  : scheme.onSurface.withValues(alpha: 0.24),
                              borderRadius: BorderRadius.circular(999),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              InkWell(
                key: const ValueKey<String>('home-card-stack-expand-btn'),
                onTap: () => _openAllCardsSheet(context),
                borderRadius: BorderRadius.circular(999),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: scheme.onSurface.withValues(
                      alpha: isDark ? 0.08 : 0.06,
                    ),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: scheme.onSurface.withValues(
                        alpha: isDark ? 0.10 : 0.08,
                      ),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.layers_rounded,
                        size: 13,
                        color: scheme.primary,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        uwuLabel(
                          '${safeIndex + 1}/${items.length} • Összes',
                          enabled: uwuOn,
                        ),
                        style: theme.textTheme.labelSmall?.copyWith(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: scheme.onSurface.withValues(alpha: 0.82),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
