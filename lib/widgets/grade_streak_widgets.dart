import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:kreta_api/kreta_api.dart';

import '../services/grade_streak_service.dart';
import '../services/token_storage_service.dart';
import '../theme/minimalist_tokens.dart';
import '../theme/oled_theme.dart';
import '../utils/platform_support.dart';
import '../utils/uwu_helper.dart';
import 'animation_helpers.dart';
import 'frosted_inspection_modal.dart';
import 'real_liquid_glass.dart';
import 'tinta_liquid_glass.dart';
import 'tinta_toast.dart';

/// Compact interactive pill showing the user's live Grade Streak flame counter
/// ("Széria") and available Streak Freezes ("Szériamentő").
class GradeStreakHeaderPill extends StatefulWidget {
  final List<Grade> allGrades;
  final List<Omission> omissions;
  final String accountKey;
  final UserProfilePrefs prefs;
  final bool compact;
  final bool headerMode;
  final String heroTag;

  const GradeStreakHeaderPill({
    super.key,
    required this.allGrades,
    required this.omissions,
    required this.accountKey,
    required this.prefs,
    this.compact = false,
    this.headerMode = false,
    this.heroTag = 'home_grade_streak_badge_hero',
  });

  @override
  State<GradeStreakHeaderPill> createState() => _GradeStreakHeaderPillState();
}

class _GradeStreakHeaderPillState extends State<GradeStreakHeaderPill> {
  @override
  void initState() {
    super.initState();
    unawaited(GradeStreakService.instance.loadConfig(widget.accountKey));
  }

  @override
  void didUpdateWidget(covariant GradeStreakHeaderPill oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.accountKey != widget.accountKey) {
      unawaited(GradeStreakService.instance.loadConfig(widget.accountKey));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final uwuOn = widget.prefs.uwuModeEnabled;

    return ValueListenableBuilder<int>(
      valueListenable: GradeStreakService.instance.revision,
      builder: (context, _, __) {
        final cfg = GradeStreakService.instance.getCachedConfig(
          widget.accountKey,
        );
        final snap = GradeStreakService.evaluate(
          allGrades: widget.allGrades,
          omissions: widget.omissions,
          config: cfg,
          prefs: widget.prefs,
        );
        if (snap.bestStreak > 0 && cfg.maxStreak != snap.bestStreak) {
          unawaited(
            GradeStreakService.instance.syncMaxStreakIfNeeded(
              widget.accountKey,
              snap.bestStreak,
            ),
          );
        }
        final hasActiveStreak = snap.currentStreak > 0;
        const flameColor = Color(0xFFF97316);
        const freezeColor = Color(0xFF38BDF8);
        final min = MinimalistTokens.of(widget.prefs);
        final isRealGlass =
            TintaLiquidGlassManager.isRealGlassActive(widget.prefs);

        void openModal() {
          HapticFeedback.selectionClick();
          showGradeStreakBreakdownModal(
            context,
            allGrades: widget.allGrades,
            omissions: widget.omissions,
            accountKey: widget.accountKey,
            prefs: widget.prefs,
            heroTag: widget.heroTag,
          );
        }

        final flameIcon = Icon(
          Icons.local_fire_department_rounded,
          size: widget.headerMode
              ? (min.enabled ? 15 : 17)
              : (widget.compact ? 16 : 18),
          color: hasActiveStreak
              ? flameColor
              : scheme.onSurface.withValues(alpha: 0.45),
        );

        final rowContent = Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            widget.headerMode
                ? BoomerangBadgeHero(
                    tag: widget.heroTag,
                    child: flameIcon,
                  )
                : flameIcon,
            const SizedBox(width: 4),
            Text(
              '${snap.currentStreak}',
              style: theme.textTheme.labelLarge?.copyWith(
                fontSize: widget.headerMode && min.enabled ? 12.0 : null,
                fontWeight: FontWeight.w900,
                color: hasActiveStreak
                    ? OledTheme.semanticForeground(
                        flameColor,
                        theme.brightness,
                      )
                    : scheme.onSurface.withValues(alpha: 0.72),
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            if (!widget.compact && !widget.headerMode) ...[
              const SizedBox(width: 4),
              Text(
                uwuLabel('Széria', enabled: uwuOn),
                style: theme.textTheme.labelSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: scheme.onSurface.withValues(alpha: 0.66),
                ),
              ),
            ],
            if (!widget.headerMode) ...[
              Container(
                width: 1,
                height: 14,
                margin: const EdgeInsets.symmetric(horizontal: 8),
                color: theme.dividerColor.withValues(alpha: 0.65),
              ),
              Icon(
                Icons.ac_unit_rounded,
                size: widget.compact ? 14 : 16,
                color: snap.availableFreezes > 0
                    ? freezeColor
                    : scheme.onSurface.withValues(alpha: 0.40),
              ),
              const SizedBox(width: 3),
              Text(
                '${snap.availableFreezes}',
                style: theme.textTheme.labelLarge?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: snap.availableFreezes > 0
                      ? OledTheme.semanticForeground(
                          freezeColor,
                          theme.brightness,
                        )
                      : scheme.onSurface.withValues(alpha: 0.55),
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              if (snap.canOfferFreezeRestore) ...[
                const SizedBox(width: 6),
                Container(
                  width: 7,
                  height: 7,
                  decoration: const BoxDecoration(
                    color: freezeColor,
                    shape: BoxShape.circle,
                  ),
                ),
              ],
            ],
          ],
        );

        if (widget.headerMode) {
          final headerHeight = min.enabled ? 32.0 : 38.0;
          final isChristmas = widget.prefs.christmasModeEnabled &&
              !widget.prefs.uwuModeEnabled;
          final activeRedOutline = isChristmas
              ? OledTheme.christmasRedDark
              : const Color(0xFFEF4444);
          final neutralGrayOutline = isDark
              ? (isChristmas
                  ? OledTheme.christmasFrostHairlineDark
                  : const Color(0xFF6B7280).withValues(alpha: 0.65))
              : const Color(0xFF9CA3AF).withValues(alpha: 0.78);
          final borderColor =
              hasActiveStreak ? activeRedOutline : neutralGrayOutline;
          final borderWidth = hasActiveStreak ? 1.35 : 1.0;
          final Widget pill = isRealGlass
              ? LiquidGlassButton(
                  key: const ValueKey<String>('grade-streak-header-pill'),
                  onTap: openModal,
                  borderRadius: BorderRadius.circular(999),
                  refractionHeight: 12.0,
                  blurSigma: 5.0,
                  tintColor: isDark
                      ? const Color(0xFF141822).withValues(alpha: 0.16)
                      : Colors.white.withValues(alpha: 0.28),
                  child: Container(
                    height: headerHeight,
                    padding: EdgeInsets.symmetric(
                      horizontal: min.enabled ? 10 : 12,
                    ),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: borderColor,
                        width: borderWidth,
                      ),
                    ),
                    child: rowContent,
                  ),
                )
              : (isIOSPlatform
                  ? IosLiquidRubberBounce(
                      key: const ValueKey<String>('grade-streak-header-pill'),
                      onTap: openModal,
                      child: SizedBox(
                        height: headerHeight,
                        child: Stack(
                          fit: StackFit.passthrough,
                          alignment: Alignment.center,
                          children: [
                            if (NativeIosLiquidGlassSurface.shouldUseNativeView)
                              Positioned.fill(
                                child: IgnorePointer(
                                  child: NativeIosLiquidGlassSurface(
                                    borderRadius: BorderRadius.circular(999),
                                    tintColor:
                                        hasActiveStreak ? flameColor : scheme.primary,
                                    tintOpacity: hasActiveStreak ? 0.14 : 0.10,
                                    isInteractive: true,
                                    isCapsule: true,
                                    isDark: theme.brightness == Brightness.dark,
                                    isOled: OledTheme.isPureOledTheme(theme),
                                  ),
                                ),
                              )
                            else
                              Positioned.fill(
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(999),
                                    border: Border.all(
                                      color: borderColor,
                                      width: borderWidth,
                                    ),
                                    color: scheme.surfaceContainerHigh
                                        .withValues(alpha: 0.72),
                                  ),
                                ),
                              ),
                            Padding(
                              padding: EdgeInsets.symmetric(
                                horizontal: min.enabled ? 10 : 12,
                              ),
                              child: rowContent,
                            ),
                          ],
                        ),
                      ),
                    )
                  : TactileBounce(
                      key: const ValueKey<String>('grade-streak-header-pill'),
                      pressedScale: 0.95,
                      onTap: openModal,
                      child: Container(
                        height: headerHeight,
                        padding: EdgeInsets.symmetric(
                          horizontal: min.enabled ? 10 : 12,
                        ),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(999),
                          color: scheme.surfaceContainerHigh
                              .withValues(alpha: 0.72),
                          border: Border.all(
                            color: borderColor,
                            width: borderWidth,
                          ),
                        ),
                        child: rowContent,
                      ),
                    ));
          return Tooltip(
            message: uwuLabel('Jegy széria', enabled: uwuOn),
            child: pill,
          );
        }

        return TactileBounce(
          key: const ValueKey<String>('grade-streak-header-pill'),
          pressedScale: 0.95,
          onTap: openModal,
          child: Container(
            padding: EdgeInsets.symmetric(
              horizontal: widget.compact ? 10 : 12,
              vertical: widget.compact ? 6 : 8,
            ),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(999),
              color: isDark
                  ? Colors.white.withValues(alpha: 0.07)
                  : Colors.black.withValues(alpha: 0.045),
              border: Border.all(
                color: snap.canOfferFreezeRestore
                    ? freezeColor.withValues(alpha: 0.72)
                    : (hasActiveStreak
                        ? flameColor.withValues(alpha: 0.45)
                        : theme.dividerColor.withValues(alpha: 0.55)),
                width: snap.canOfferFreezeRestore ? 1.35 : 1.0,
              ),
            ),
            child: rowContent,
          ),
        );
      },
    );
  }
}

/// Interactive prompt offering to spend 1 `Szériamentő` token to rescue a
/// broken Grade Streak (used both in-app and from Developer Options simulation).
Future<bool?> showStreakFreezeRestorePrompt(
  BuildContext context, {
  required UserProfilePrefs prefs,
  required int streakAtRisk,
  required int availableFreezes,
  required String breakingSubject,
  required String breakingGradeLabel,
  required Future<void> Function() onApplyFreeze,
  required Future<void> Function() onDeclineReset,
}) async {
  final uwuOn = prefs.uwuModeEnabled;
  final theme = Theme.of(context);
  final scheme = theme.colorScheme;
  const freezeColor = Color(0xFF38BDF8);
  const flameColor = Color(0xFFF97316);

  final body = Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: freezeColor.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(14),
            ),
            child: const Icon(
              Icons.ac_unit_rounded,
              color: freezeColor,
              size: 24,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  uwuLabel('Széria veszélyben!', enabled: uwuOn),
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w900,
                  ),
                ),
                Text(
                  uwuLabel(
                    '$breakingSubject ($breakingGradeLabel) megszakítaná a(z) $streakAtRisk jegyes szériádat.',
                    enabled: uwuOn,
                  ),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurface.withValues(alpha: 0.72),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      const SizedBox(height: 14),
      Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          color: freezeColor.withValues(alpha: 0.10),
          border: Border.all(color: freezeColor.withValues(alpha: 0.35)),
        ),
        child: Row(
          children: [
            const Icon(Icons.local_fire_department_rounded,
                color: flameColor, size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                availableFreezes > 0
                    ? uwuLabel(
                        'Elérhető Szériamentő: $availableFreezes db. 1 token felhasználásával megőrizheted a szériádat!',
                        enabled: uwuOn,
                      )
                    : uwuLabel(
                        'Nincs elérhető Szériamentőd. Egy hibátlan iskolai héttel (0 hiányzás, 0 késés) +1 tokent szerezhetsz!',
                        enabled: uwuOn,
                      ),
                style: theme.textTheme.bodySmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    ],
  );

  TintaLiquidGlassManager.pushModalOverlay();
  try {
    return await showDialog<bool>(
      context: context,
      barrierColor: Colors.black54,
      builder: (dlgCtx) => RepaintBoundary(
        child: RealGlassDialog(
          prefs: prefs,
          title: Text(uwuLabel('Szériamentő', enabled: uwuOn)),
          content: body,
          actions: [
            RealGlassActionButton(
              prefs: prefs,
              onTap: () async {
                Navigator.of(dlgCtx).pop(false);
                await onDeclineReset();
              },
              fallback: TextButton(
                onPressed: () async {
                  Navigator.of(dlgCtx).pop(false);
                  await onDeclineReset();
                },
                child: Text(uwuLabel('Elengedem (0)', enabled: uwuOn)),
              ),
              child: Text(
                uwuLabel('Elengedem (0)', enabled: uwuOn),
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: scheme.onSurface.withValues(alpha: 0.78),
                ),
              ),
            ),
            if (availableFreezes > 0)
              RealGlassActionButton(
                buttonKey: const ValueKey<String>('streak-freeze-apply-btn'),
                prefs: prefs,
                tintColor: freezeColor,
                onTap: () async {
                  Navigator.of(dlgCtx).pop(true);
                  await onApplyFreeze();
                },
                fallback: FilledButton.icon(
                  key: const ValueKey<String>('streak-freeze-apply-btn'),
                  onPressed: () async {
                    Navigator.of(dlgCtx).pop(true);
                    await onApplyFreeze();
                  },
                  icon: const Icon(Icons.ac_unit_rounded, size: 17),
                  label: Text(uwuLabel('Szériamentő használata', enabled: uwuOn)),
                ),
                child: Text(
                  uwuLabel('Szériamentő használata', enabled: uwuOn),
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    color: freezeColor,
                  ),
                ),
              ),
          ],
          fallback: AlertDialog(
            title: Text(uwuLabel('Szériamentő', enabled: uwuOn)),
            content: body,
            actions: [
              TextButton(
                onPressed: () async {
                  Navigator.of(dlgCtx).pop(false);
                  await onDeclineReset();
                },
                child: Text(uwuLabel('Elengedem (0)', enabled: uwuOn)),
              ),
              if (availableFreezes > 0)
                FilledButton.icon(
                  key: const ValueKey<String>('streak-freeze-apply-btn'),
                  onPressed: () async {
                    Navigator.of(dlgCtx).pop(true);
                    await onApplyFreeze();
                  },
                  icon: const Icon(Icons.ac_unit_rounded, size: 17),
                  label: Text(uwuLabel('Szériamentő használata', enabled: uwuOn)),
                ),
            ],
          ),
        ),
      ),
    );
  } finally {
    TintaLiquidGlassManager.popModalOverlay();
  }
}

/// Opens the full Grade Streak ("Széria") breakdown, rule customization
/// (global & per-subject), and Szériamentő management modal sheet.
Future<void> showGradeStreakBreakdownModal(
  BuildContext context, {
  required List<Grade> allGrades,
  required List<Omission> omissions,
  required String accountKey,
  required UserProfilePrefs prefs,
  Rect? sourceRect,
  String heroTag = 'home_grade_streak_badge_hero',
}) async {
  final capturedRect = sourceRect ?? captureSourceRect(context);
  await GradeStreakService.instance.loadConfig(accountKey);
  if (!context.mounted) return;
  await showFloatingGlassSheet<void>(
    context: context,
    prefs: prefs,
    sourceRect: capturedRect,
    barrierColor: Colors.black54,
    builder: (sheetCtx) => _GradeStreakBreakdownSheet(
      allGrades: allGrades,
      omissions: omissions,
      accountKey: accountKey,
      prefs: prefs,
      heroTag: heroTag,
    ),
  );
}

class _GradeStreakBreakdownSheet extends StatefulWidget {
  final List<Grade> allGrades;
  final List<Omission> omissions;
  final String accountKey;
  final UserProfilePrefs prefs;
  final String heroTag;

  const _GradeStreakBreakdownSheet({
    required this.allGrades,
    required this.omissions,
    required this.accountKey,
    required this.prefs,
    this.heroTag = 'home_grade_streak_badge_hero',
  });

  @override
  State<_GradeStreakBreakdownSheet> createState() =>
      _GradeStreakBreakdownSheetState();
}

class _GradeStreakBreakdownSheetState extends State<_GradeStreakBreakdownSheet> {
  bool _subjectRulesExpanded = false;

  String _streakBreakReason(StreakTimelineEntry item) {
    switch (item.ruleApplied) {
      case StreakRuleMode.positiveImpact:
        if (item.avgBefore == null) {
          return '4-es alatti első jegy';
        }
        if (item.avgAfter != null) {
          final before = item.avgBefore!.toStringAsFixed(2).replaceAll('.', ',');
          final after = item.avgAfter!.toStringAsFixed(2).replaceAll('.', ',');
          return 'Rontotta az átlagot ($before → $after)';
        }
        return 'Rontotta az átlagot';
      case StreakRuleMode.minGrade5:
        return '5-ös alatti jegy';
      case StreakRuleMode.minGrade4:
        return '4-es alatti jegy';
      case StreakRuleMode.minGrade3:
        return '3-as alatti jegy';
    }
  }

  Future<void> _showFlawlessWeeksInfoDialog(
    BuildContext context,
    int flawlessWeeksCount,
    bool uwuOn,
  ) async {
    HapticFeedback.selectionClick();
    const freezeColor = Color(0xFF38BDF8);
    final closeMode = widget.prefs.modalCloseMode;
    await showFloatingGlassSheet<void>(
      context: context,
      prefs: widget.prefs,
      barrierColor: Colors.black54,
      builder: (sheetCtx) {
        final sheetTheme = Theme.of(sheetCtx);
        final sheetScheme = sheetTheme.colorScheme;
        final isDark = sheetTheme.brightness == Brightness.dark;
        final hairline =
            sheetScheme.onSurface.withValues(alpha: isDark ? 0.08 : 0.07);
        return Align(
          alignment: Alignment.bottomCenter,
          heightFactor: 1.0,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: 540,
              maxHeight: MediaQuery.sizeOf(sheetCtx).height * 0.72,
            ),
            child: FrostedBottomSheetSurface(
              key: const ValueKey<String>('streak-flawless-weeks-info-sheet'),
              prefs: widget.prefs,
              useStaticSurface: true,
              showDragHandle: true,
              includeSafeAreaBottom: true,
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 22),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: freezeColor.withValues(alpha: 0.14),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: freezeColor.withValues(alpha: 0.28),
                          ),
                        ),
                        child: const Icon(
                          Icons.verified_rounded,
                          size: 20,
                          color: freezeColor,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              uwuLabel('Hibátlan hetek', enabled: uwuOn),
                              style: sheetTheme.textTheme.titleMedium?.copyWith(
                                fontSize: 17.5,
                                fontWeight: FontWeight.w900,
                                letterSpacing: -0.3,
                              ),
                            ),
                            Text(
                              uwuLabel(
                                'Összesen: $flawlessWeeksCount hibátlan hét',
                                enabled: uwuOn,
                              ),
                              style: sheetTheme.textTheme.labelSmall?.copyWith(
                                color: freezeColor,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (closeMode.showTopX) ...[
                        const SizedBox(width: 8),
                        PopupTopCloseButton(
                          onTap: () => Navigator.of(sheetCtx).pop(),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 14),
                  Divider(height: 1, thickness: 1, color: hairline),
                  const SizedBox(height: 14),
                  Text(
                    uwuLabel(
                      'Egy teljesített iskolai hét (hétfőtől péntekig) akkor számít hibátlannak, ha abban a hétben 0 igazolt vagy igazolatlan hiányzásod és 0 késésed volt.',
                      enabled: uwuOn,
                    ),
                    style: sheetTheme.textTheme.bodyMedium?.copyWith(
                      height: 1.45,
                      color: sheetScheme.onSurface.withValues(alpha: 0.88),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: freezeColor.withValues(alpha: 0.10),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: freezeColor.withValues(alpha: 0.28),
                      ),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.ac_unit_rounded,
                          color: freezeColor,
                          size: 20,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            uwuLabel(
                              'Minden hibátlan hét +1 Szériamentőt ad, amivel megmenthetsz egy megszakadt jegyszériát.',
                              enabled: uwuOn,
                            ),
                            style: sheetTheme.textTheme.bodySmall?.copyWith(
                              fontWeight: FontWeight.w700,
                              height: 1.38,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (closeMode.showBottomButton) ...[
                    const SizedBox(height: 14),
                    PopupBottomCloseButton(
                      onTap: () => Navigator.of(sheetCtx).pop(),
                      uwuEnabled: uwuOn,
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final allGrades = widget.allGrades;
    final omissions = widget.omissions;
    final accountKey = widget.accountKey;
    final prefs = widget.prefs;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final uwuOn = prefs.uwuModeEnabled;
    const flameColor = Color(0xFFF97316);
    const freezeColor = Color(0xFF38BDF8);
    final dateFmt = DateFormat('MM.dd.');

    // Build distinct sorted subject list for per-subject rule overrides.
    final subjectsByKey = <String, String>{};
    for (final g in allGrades) {
      final k = g.subject.uid.trim().isNotEmpty
          ? g.subject.uid.trim()
          : g.subject.name.trim().toLowerCase();
      if (k.isNotEmpty) {
        subjectsByKey[k] = prefs.resolveSubjectName(
          g.subject.name,
          g.subject.uid,
        );
      }
    }
    final subjectEntries = subjectsByKey.entries.toList()
      ..sort((a, b) => a.value.compareTo(b.value));

    return ValueListenableBuilder<int>(
      valueListenable: GradeStreakService.instance.revision,
      builder: (context, _, __) {
        final cfg = GradeStreakService.instance.getCachedConfig(accountKey);
        final snap = GradeStreakService.evaluate(
          allGrades: allGrades,
          omissions: omissions,
          config: cfg,
          prefs: prefs,
        );
        if (snap.bestStreak > 0 && cfg.maxStreak != snap.bestStreak) {
          unawaited(
            GradeStreakService.instance.syncMaxStreakIfNeeded(
              accountKey,
              snap.bestStreak,
            ),
          );
        }
        final recent = snap.timeline.reversed.take(8).toList(growable: false);

        final isRealGlass = TintaLiquidGlassManager.isRealGlassActive(prefs);
        final cardSurface = OledTheme.groupedSurface(
          scheme,
          theme.brightness,
          isRealGlass: isRealGlass,
        );
        final cardBorder = OledTheme.groupedBorder(
          theme.brightness,
          isRealGlass: isRealGlass,
        );
        final insetDividerColor = OledTheme.groupedDivider(theme.brightness);
        final sectionDividerColor = insetDividerColor;

        final lazyItems = <WidgetBuilder>[
          (ctx) => Row(
                children: [
                  BoomerangBadgeHero(
                    tag: widget.heroTag,
                    child: Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: flameColor.withValues(alpha: 0.16),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.local_fire_department_rounded,
                        color: flameColor,
                        size: 20,
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          uwuLabel('Jegy széria', enabled: uwuOn),
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          uwuLabel(
                            'Tartsd életben a pozitív jegysorozatodat!',
                            enabled: uwuOn,
                          ),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurface.withValues(alpha: 0.68),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (prefs.modalCloseMode.showTopX) ...[
                    const SizedBox(width: 8),
                    PopupTopCloseButton(
                      onTap: () => Navigator.of(ctx).pop(),
                    ),
                  ],
                ],
              ),
          (_) => Padding(
                padding: const EdgeInsets.only(top: 18),
                child: Container(
                  key: const ValueKey<String>('streak-stats-unified-group'),
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  decoration: BoxDecoration(
                    color: cardSurface,
                    borderRadius: OledTheme.cardRadius,
                    border: Border.all(color: cardBorder, width: 1.0),
                  ),
                  child: IntrinsicHeight(
                    child: Row(
                      children: [
                        Expanded(
                          child: _StreakStatColumn(
                            icon: Icons.local_fire_department_rounded,
                            color: flameColor,
                            value: '${snap.currentStreak}',
                            label: uwuLabel('Aktuális', enabled: uwuOn),
                          ),
                        ),
                        Container(width: 1, color: insetDividerColor),
                        Expanded(
                          child: _StreakStatColumn(
                            icon: Icons.emoji_events_rounded,
                            color: const Color(0xFFF59E0B),
                            value: '${snap.bestStreak}',
                            label: uwuLabel('Rekord', enabled: uwuOn),
                          ),
                        ),
                        Container(width: 1, color: insetDividerColor),
                        Expanded(
                          child: _StreakStatColumn(
                            icon: Icons.ac_unit_rounded,
                            color: freezeColor,
                            value: '${snap.availableFreezes}',
                            label: uwuLabel('Szériamentő', enabled: uwuOn),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          (ctx) => Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Material(
                  type: MaterialType.transparency,
                  child: InkWell(
                    key: const ValueKey<String>('streak-flawless-weeks-btn'),
                    borderRadius: OledTheme.cardRadius,
                    onTap: () => _showFlawlessWeeksInfoDialog(
                      ctx,
                      snap.flawlessWeeksCount,
                      uwuOn,
                    ),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 13,
                      ),
                      decoration: BoxDecoration(
                        color: cardSurface,
                        borderRadius: OledTheme.cardRadius,
                        border: Border.all(color: cardBorder, width: 1.0),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.verified_rounded,
                            color: freezeColor,
                            size: 20,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              uwuLabel(
                                'Hibátlan hetek: ${snap.flawlessWeeksCount}',
                                enabled: uwuOn,
                              ),
                              style: theme.textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w800,
                                color: scheme.onSurface,
                              ),
                            ),
                          ),
                          Icon(
                            Icons.info_outline_rounded,
                            size: 18,
                            color: scheme.onSurface.withValues(alpha: 0.55),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          if (snap.canOfferFreezeRestore)
            (ctx) => Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: freezeColor.withValues(alpha: 0.08),
                      borderRadius: OledTheme.cardRadius,
                      border: Border.all(
                        color: freezeColor.withValues(alpha: 0.65),
                        width: 1.0,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          uwuLabel(
                            'Menthető széria (${snap.streakBeforeRestorableBreak} → 0)',
                            enabled: uwuOn,
                          ),
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w800,
                            color: freezeColor,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          uwuLabel(
                            'A(z) ${prefs.resolveSubjectName(snap.restorableBreakEntry!.grade.subject.name, snap.restorableBreakEntry!.grade.subject.uid)} (${snap.restorableBreakEntry!.grade.numericValue}) jegy megszakította a szériádat. Szeretnél felhasználni 1 Szériamentőt?',
                            enabled: uwuOn,
                          ),
                          style: theme.textTheme.bodySmall?.copyWith(
                            height: 1.35,
                          ),
                        ),
                        const SizedBox(height: 12),
                        FilledButton.icon(
                          onPressed: () async {
                            HapticFeedback.mediumImpact();
                            await GradeStreakService.instance
                                .applyFreezeToGrade(
                              accountKey,
                              snap.restorableBreakEntry!.gradeKey,
                            );
                            if (ctx.mounted) {
                              TintaToast.success(
                                ctx,
                                uwuLabel(
                                  'Széria megmentve egy Szériamentővel! ❄️🔥',
                                  enabled: uwuOn,
                                ),
                              );
                            }
                          },
                          icon: const Icon(Icons.ac_unit_rounded, size: 17),
                          label: Text(
                            uwuLabel(
                              'Széria megmentése (-1 Szériamentő)',
                              enabled: uwuOn,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
          (ctx) => Padding(
                padding: const EdgeInsets.only(top: 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Divider(height: 1, color: sectionDividerColor),
                    const SizedBox(height: 16),
                    Text(
                      uwuLabel('Globális széria szabály', enabled: uwuOn),
                      style: theme.textTheme.labelLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Material(
                      type: MaterialType.transparency,
                      child: InkWell(
                        key: const ValueKey<String>(
                          'streak-global-rule-dropdown',
                        ),
                        borderRadius: OledTheme.cardRadius,
                        onTap: () async {
                          HapticFeedback.selectionClick();
                          final picked = await _showGlobalStreakRulePickerSheet(
                            ctx,
                            currentRule: cfg.globalRule,
                            prefs: prefs,
                          );
                          if (picked != null) {
                            await GradeStreakService.instance
                                .setGlobalRule(accountKey, picked);
                          }
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 12,
                          ),
                          decoration: BoxDecoration(
                            color: cardSurface,
                            borderRadius: OledTheme.cardRadius,
                            border: Border.all(color: cardBorder, width: 1.0),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.check_rounded,
                                size: 18,
                                color: scheme.primary,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  uwuLabel(
                                    cfg.globalRule.label,
                                    enabled: uwuOn,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              Icon(
                                Icons.unfold_more_rounded,
                                size: 20,
                                color: scheme.onSurface.withValues(alpha: 0.70),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          if (subjectEntries.isNotEmpty) ...[
            (ctx) => Padding(
                  padding: const EdgeInsets.only(top: 18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Divider(height: 1, color: sectionDividerColor),
                      const SizedBox(height: 16),
                      Container(
                        key: const ValueKey<String>('streak-subject-rules-group'),
                        decoration: BoxDecoration(
                          color: cardSurface,
                          borderRadius: OledTheme.cardRadius,
                          border: Border.all(color: cardBorder, width: 1.0),
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(19),
                          child: Material(
                            type: MaterialType.transparency,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                InkWell(
                                  key: const ValueKey<String>(
                                    'streak-subject-rules-accordion-btn',
                                  ),
                                  onTap: () {
                                    HapticFeedback.selectionClick();
                                    setState(() {
                                      _subjectRulesExpanded =
                                          !_subjectRulesExpanded;
                                    });
                                  },
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                      vertical: 13,
                                    ),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            uwuLabel(
                                              'Tantárgyankénti szabály (opcionális)',
                                              enabled: uwuOn,
                                            ),
                                            style: theme.textTheme.labelLarge
                                                ?.copyWith(
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                        ),
                                        if (cfg.subjectRules.isNotEmpty) ...[
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 8,
                                              vertical: 3,
                                            ),
                                            decoration: BoxDecoration(
                                              color: scheme.primary
                                                  .withValues(alpha: 0.14),
                                              borderRadius:
                                                  BorderRadius.circular(999),
                                            ),
                                            child: Text(
                                              '${cfg.subjectRules.length}',
                                              style: theme.textTheme.labelSmall
                                                  ?.copyWith(
                                                color: scheme.primary,
                                                fontWeight: FontWeight.w800,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 6),
                                        ],
                                        AnimatedRotation(
                                          turns: _subjectRulesExpanded
                                              ? 0.5
                                              : 0.0,
                                          duration:
                                              const Duration(milliseconds: 220),
                                          curve: Curves.easeOutCubic,
                                          child: Icon(
                                            Icons.expand_more_rounded,
                                            size: 20,
                                            color: scheme.onSurface
                                                .withValues(alpha: 0.72),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                AnimatedCrossFade(
                                  firstChild: const SizedBox.shrink(),
                                  secondChild: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      for (int i = 0;
                                          i < subjectEntries.length;
                                          i++) ...[
                                        Padding(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 14,
                                          ),
                                          child: Container(
                                            height: 1,
                                            color: insetDividerColor,
                                          ),
                                        ),
                                        () {
                                          final entry = subjectEntries[i];
                                          final override =
                                              cfg.subjectRules[entry.key];
                                          final isOverridden = override != null;
                                          final pillText = isOverridden
                                              ? override.shortLabel
                                              : 'Globális (${cfg.globalRule.shortLabel})';
                                          return InkWell(
                                            key: ValueKey<String>(
                                              'streak-subject-rule-row-${entry.key}',
                                            ),
                                            onTap: () async {
                                              HapticFeedback.selectionClick();
                                              final picked =
                                                  await _showSubjectStreakRulePickerSheet(
                                                ctx,
                                                subjectName: entry.value,
                                                currentOverride: override,
                                                globalRule: cfg.globalRule,
                                                prefs: prefs,
                                              );
                                              if (picked != null) {
                                                await GradeStreakService
                                                    .instance
                                                    .setSubjectRule(
                                                  accountKey,
                                                  entry.key,
                                                  picked.mode,
                                                );
                                              }
                                            },
                                            child: ConstrainedBox(
                                              constraints: const BoxConstraints(
                                                minHeight: 50,
                                              ),
                                              child: Padding(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                  horizontal: 14,
                                                  vertical: 10,
                                                ),
                                                child: Row(
                                                  children: [
                                                    Expanded(
                                                      child: Text(
                                                        entry.value,
                                                        maxLines: 2,
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                        style: theme
                                                            .textTheme.bodyMedium
                                                            ?.copyWith(
                                                          fontSize: 13.5,
                                                          fontWeight:
                                                              FontWeight.w700,
                                                        ),
                                                      ),
                                                    ),
                                                    const SizedBox(width: 12),
                                                    Container(
                                                      padding: const EdgeInsets
                                                          .symmetric(
                                                        horizontal: 10,
                                                        vertical: 6,
                                                      ),
                                                      decoration: BoxDecoration(
                                                        color: isOverridden
                                                            ? scheme.primary
                                                                .withValues(
                                                                alpha: 0.14,
                                                              )
                                                            : scheme.onSurface
                                                                .withValues(
                                                                alpha: isDark
                                                                    ? 0.07
                                                                    : 0.05,
                                                              ),
                                                        borderRadius:
                                                            BorderRadius
                                                                .circular(12),
                                                      ),
                                                      child: Row(
                                                        mainAxisSize:
                                                            MainAxisSize.min,
                                                        children: [
                                                          Text(
                                                            uwuLabel(
                                                              pillText,
                                                              enabled: uwuOn,
                                                            ),
                                                            softWrap: false,
                                                            style: theme
                                                                .textTheme
                                                                .labelMedium
                                                                ?.copyWith(
                                                              fontWeight:
                                                                  FontWeight
                                                                      .w700,
                                                              color: isOverridden
                                                                  ? scheme
                                                                      .primary
                                                                  : scheme
                                                                      .onSurface
                                                                      .withValues(
                                                                      alpha:
                                                                          0.85,
                                                                    ),
                                                            ),
                                                          ),
                                                          const SizedBox(
                                                            width: 4,
                                                          ),
                                                          Icon(
                                                            Icons
                                                                .unfold_more_rounded,
                                                            size: 16,
                                                            color: isOverridden
                                                                ? scheme.primary
                                                                : scheme
                                                                    .onSurface
                                                                    .withValues(
                                                                    alpha: 0.65,
                                                                  ),
                                                          ),
                                                        ],
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            ),
                                          );
                                        }(),
                                      ],
                                    ],
                                  ),
                                  crossFadeState: _subjectRulesExpanded
                                      ? CrossFadeState.showSecond
                                      : CrossFadeState.showFirst,
                                  duration: const Duration(milliseconds: 220),
                                  sizeCurve: Curves.easeOutCubic,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
          ],
          if (recent.isNotEmpty) ...[
            (_) => Padding(
                  padding: const EdgeInsets.only(top: 18, bottom: 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Divider(height: 1, color: sectionDividerColor),
                      const SizedBox(height: 16),
                      Text(
                        uwuLabel('Legutóbbi jegyek', enabled: uwuOn),
                        style: theme.textTheme.labelLarge?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
            (_) => Container(
                  key: const ValueKey<String>('streak-recent-history-group'),
                  decoration: BoxDecoration(
                    color: cardSurface,
                    borderRadius: OledTheme.cardRadius,
                    border: Border.all(color: cardBorder, width: 1.0),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(19),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (int i = 0; i < recent.length; i++) ...[
                          if (i > 0)
                            Padding(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 14),
                              child: Container(
                                height: 1,
                                color: insetDividerColor,
                              ),
                            ),
                          () {
                            final item = recent[i];
                            final subj = prefs.resolveSubjectName(
                              item.grade.subject.name,
                              item.grade.subject.uid,
                            );
                            final isBroken =
                                item.outcome == StreakStepOutcome.broken;
                            const brokenRed = Color(0xFFEF4444);
                            final (icon, color, badge) = switch (item.outcome) {
                              StreakStepOutcome.incremented => (
                                  Icons.local_fire_department_rounded,
                                  flameColor,
                                  '+1 (${item.streakAfter})',
                                ),
                              StreakStepOutcome.frozen => (
                                  Icons.ac_unit_rounded,
                                  freezeColor,
                                  'Mentve (${item.streakAfter})',
                                ),
                              StreakStepOutcome.broken => (
                                  Icons.heart_broken_rounded,
                                  brokenRed,
                                  'Megszakította a szériát',
                                ),
                            };
                            return Container(
                              color: isBroken
                                  ? brokenRed.withValues(alpha: 0.08)
                                  : Colors.transparent,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 11,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Row(
                                    children: [
                                      Icon(icon, color: color, size: 19),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Text(
                                          '$subj • ${item.grade.numericValue ?? item.grade.strValue} (${dateFmt.format(item.grade.recordedAt)})',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: theme.textTheme.bodySmall
                                              ?.copyWith(
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 9,
                                          vertical: 4,
                                        ),
                                        decoration: BoxDecoration(
                                          color: color.withValues(alpha: 0.14),
                                          borderRadius:
                                              BorderRadius.circular(999),
                                        ),
                                        child: Text(
                                          badge,
                                          style: theme.textTheme.labelSmall
                                              ?.copyWith(
                                            fontWeight: FontWeight.w800,
                                            color: color,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  if (isBroken) ...[
                                    const SizedBox(height: 5),
                                    Padding(
                                      padding: const EdgeInsets.only(left: 29),
                                      child: Text(
                                        uwuLabel(
                                          _streakBreakReason(item),
                                          enabled: uwuOn,
                                        ),
                                        style: theme.textTheme.labelSmall
                                            ?.copyWith(
                                          color: brokenRed.withValues(
                                            alpha: 0.90,
                                          ),
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            );
                          }(),
                        ],
                      ],
                    ),
                  ),
                ),
          ],
          if (prefs.modalCloseMode.showBottomButton)
            (ctx) => Padding(
                  padding: const EdgeInsets.only(top: 16),
                  child: PopupBottomCloseButton(
                    onTap: () => Navigator.of(ctx).pop(),
                    uwuEnabled: uwuOn,
                  ),
                ),
        ];

        return ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: 560,
            maxHeight: (MediaQuery.sizeOf(context).height * 0.86)
                .clamp(320.0, 820.0),
          ),
          child: FrostedBottomSheetSurface(
            key: const ValueKey<String>('grade-streak-breakdown-sheet'),
            prefs: prefs,
            useStaticSurface: true,
            topRadius: 26,
            showDragHandle: true,
            includeSafeAreaBottom: true,
            padding: EdgeInsets.zero,
            child: ListView.builder(
              key: const ValueKey<String>('grade-streak-breakdown-list'),
              shrinkWrap: true,
              physics: const FloatingSheetScrollPhysics(
                parent: AlwaysScrollableScrollPhysics(),
              ),
              padding: const EdgeInsets.fromLTRB(22, 12, 22, 28),
              itemCount: lazyItems.length,
              itemBuilder: (ctx, index) => RepaintBoundary(
                child: lazyItems[index](ctx),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _StreakRuleChoice {
  final StreakRuleMode? mode;
  const _StreakRuleChoice(this.mode);
}

Future<StreakRuleMode?> _showGlobalStreakRulePickerSheet(
  BuildContext context, {
  required StreakRuleMode currentRule,
  required UserProfilePrefs prefs,
}) {
  final uwuOn = prefs.uwuModeEnabled;
  final closeMode = prefs.modalCloseMode;

  final options = <({
    StreakRuleMode mode,
    String label,
    String description,
    IconData icon,
    bool selected,
  })>[
    (
      mode: StreakRuleMode.positiveImpact,
      label: StreakRuleMode.positiveImpact.label,
      description: StreakRuleMode.positiveImpact.description,
      icon: Icons.trending_up_rounded,
      selected: currentRule == StreakRuleMode.positiveImpact,
    ),
    (
      mode: StreakRuleMode.minGrade5,
      label: StreakRuleMode.minGrade5.label,
      description: StreakRuleMode.minGrade5.description,
      icon: Icons.star_rounded,
      selected: currentRule == StreakRuleMode.minGrade5,
    ),
    (
      mode: StreakRuleMode.minGrade4,
      label: StreakRuleMode.minGrade4.label,
      description: StreakRuleMode.minGrade4.description,
      icon: Icons.thumb_up_alt_rounded,
      selected: currentRule == StreakRuleMode.minGrade4,
    ),
    (
      mode: StreakRuleMode.minGrade3,
      label: StreakRuleMode.minGrade3.label,
      description: StreakRuleMode.minGrade3.description,
      icon: Icons.check_circle_outline_rounded,
      selected: currentRule == StreakRuleMode.minGrade3,
    ),
  ];

  return showFloatingGlassSheet<StreakRuleMode>(
    context: context,
    prefs: prefs,
    barrierColor: Colors.black54,
    builder: (sheetCtx) {
      final sheetTheme = Theme.of(sheetCtx);
      final sheetScheme = sheetTheme.colorScheme;
      final isDark = sheetTheme.brightness == Brightness.dark;
      final hairline =
          sheetScheme.onSurface.withValues(alpha: isDark ? 0.08 : 0.07);

      return Align(
        alignment: Alignment.bottomCenter,
        heightFactor: 1.0,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: 540,
            maxHeight: MediaQuery.sizeOf(sheetCtx).height * 0.80,
          ),
          child: FrostedBottomSheetSurface(
            key: const ValueKey<String>('streak-global-rule-picker-sheet'),
            prefs: prefs,
            useStaticSurface: true,
            showDragHandle: true,
            includeSafeAreaBottom: true,
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 6),
                Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: sheetScheme.primary.withValues(alpha: 0.14),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: sheetScheme.primary.withValues(alpha: 0.28),
                        ),
                      ),
                      child: Icon(
                        Icons.local_fire_department_rounded,
                        size: 20,
                        color: sheetScheme.primary,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            uwuLabel('Globális széria szabály', enabled: uwuOn),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: sheetTheme.textTheme.titleMedium?.copyWith(
                              fontSize: 17.5,
                              fontWeight: FontWeight.w900,
                              letterSpacing: -0.3,
                            ),
                          ),
                          Text(
                            uwuLabel(
                              'Válaszd ki, milyen jegyek növeljék a szériádat',
                              enabled: uwuOn,
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: sheetTheme.textTheme.labelSmall?.copyWith(
                              color: sheetScheme.onSurface
                                  .withValues(alpha: 0.65),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (closeMode.showTopX) ...[
                      const SizedBox(width: 8),
                      PopupTopCloseButton(
                        onTap: () => Navigator.of(sheetCtx).pop(),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 14),
                Divider(height: 1, thickness: 1, color: hairline),
                const SizedBox(height: 10),
                Flexible(
                  child: SingleChildScrollView(
                    physics: const FloatingSheetScrollPhysics(
                      parent: AlwaysScrollableScrollPhysics(),
                    ),
                    child: Container(
                      key: const ValueKey<String>(
                        'streak-global-rule-options-group',
                      ),
                      decoration: BoxDecoration(
                        color: OledTheme.groupedSurface(
                          sheetScheme,
                          sheetTheme.brightness,
                        ),
                        borderRadius: OledTheme.cardRadius,
                        border: Border.all(
                          color: OledTheme.groupedBorder(sheetTheme.brightness),
                          width: 1.0,
                        ),
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(19),
                        child: Material(
                          type: MaterialType.transparency,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              for (int index = 0;
                                  index < options.length;
                                  index++) ...[
                                if (index > 0)
                                  Padding(
                                    padding: const EdgeInsets.only(
                                      left: 62,
                                      right: 14,
                                    ),
                                    child: Container(
                                      height: 1,
                                      color: OledTheme.groupedDivider(
                                        sheetTheme.brightness,
                                      ),
                                    ),
                                  ),
                                () {
                                  final opt = options[index];
                                  final selected = opt.selected;
                                  return InkWell(
                                    key: ValueKey<String>(
                                      'streak-global-rule-${opt.mode.key}',
                                    ),
                                    onTap: () {
                                      HapticFeedback.selectionClick();
                                      Navigator.of(sheetCtx).pop(opt.mode);
                                    },
                                    child: Container(
                                      color: selected
                                          ? sheetScheme.primary
                                              .withValues(alpha: 0.08)
                                          : Colors.transparent,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 14,
                                        vertical: 12,
                                      ),
                                      child: Row(
                                        children: [
                                          Container(
                                            width: 36,
                                            height: 36,
                                            alignment: Alignment.center,
                                            decoration: BoxDecoration(
                                              color: sheetScheme.primary
                                                  .withValues(alpha: 0.14),
                                              shape: BoxShape.circle,
                                            ),
                                            child: Icon(
                                              opt.icon,
                                              size: 18,
                                              color: sheetScheme.primary,
                                            ),
                                          ),
                                          const SizedBox(width: 12),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  uwuLabel(
                                                    opt.label,
                                                    enabled: uwuOn,
                                                  ),
                                                  style: sheetTheme
                                                      .textTheme.bodyMedium
                                                      ?.copyWith(
                                                    fontWeight: FontWeight.w800,
                                                  ),
                                                ),
                                                const SizedBox(height: 2),
                                                Text(
                                                  uwuLabel(
                                                    opt.description,
                                                    enabled: uwuOn,
                                                  ),
                                                  style: sheetTheme
                                                      .textTheme.labelSmall
                                                      ?.copyWith(
                                                    height: 1.3,
                                                    color: sheetScheme.onSurface
                                                        .withValues(
                                                      alpha: 0.68,
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                          if (selected) ...[
                                            const SizedBox(width: 8),
                                            Icon(
                                              Icons.check_circle_rounded,
                                              size: 20,
                                              color: sheetScheme.primary,
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                  );
                                }(),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                if (closeMode.showBottomButton) ...[
                  const SizedBox(height: 10),
                  PopupBottomCloseButton(
                    onTap: () => Navigator.of(sheetCtx).pop(),
                    uwuEnabled: uwuOn,
                  ),
                ],
              ],
            ),
          ),
        ),
      );
    },
  );
}

Future<_StreakRuleChoice?> _showSubjectStreakRulePickerSheet(
  BuildContext context, {
  required String subjectName,
  required StreakRuleMode? currentOverride,
  required StreakRuleMode globalRule,
  required UserProfilePrefs prefs,
}) {
  final uwuOn = prefs.uwuModeEnabled;
  final closeMode = prefs.modalCloseMode;

  final options = <({
    StreakRuleMode? mode,
    String label,
    String description,
    IconData icon,
    bool selected,
  })>[
    (
      mode: null,
      label: 'Globális alapértelmezett',
      description: 'A globális szabály alkalmazása (${globalRule.label})',
      icon: Icons.public_rounded,
      selected: currentOverride == null,
    ),
    (
      mode: StreakRuleMode.positiveImpact,
      label: 'Átlagjavító (pozitív hatás)',
      description: StreakRuleMode.positiveImpact.description,
      icon: Icons.trending_up_rounded,
      selected: currentOverride == StreakRuleMode.positiveImpact,
    ),
    (
      mode: StreakRuleMode.minGrade5,
      label: 'Csak 5-ös',
      description: StreakRuleMode.minGrade5.description,
      icon: Icons.star_rounded,
      selected: currentOverride == StreakRuleMode.minGrade5,
    ),
    (
      mode: StreakRuleMode.minGrade4,
      label: '4 vagy jobb',
      description: StreakRuleMode.minGrade4.description,
      icon: Icons.thumb_up_alt_rounded,
      selected: currentOverride == StreakRuleMode.minGrade4,
    ),
    (
      mode: StreakRuleMode.minGrade3,
      label: '3 vagy jobb',
      description: StreakRuleMode.minGrade3.description,
      icon: Icons.check_circle_outline_rounded,
      selected: currentOverride == StreakRuleMode.minGrade3,
    ),
  ];

  return showFloatingGlassSheet<_StreakRuleChoice>(
    context: context,
    prefs: prefs,
    barrierColor: Colors.black54,
    builder: (sheetCtx) {
      final sheetTheme = Theme.of(sheetCtx);
      final sheetScheme = sheetTheme.colorScheme;
      final isDark = sheetTheme.brightness == Brightness.dark;
      final hairline =
          sheetScheme.onSurface.withValues(alpha: isDark ? 0.08 : 0.07);

      return Align(
        alignment: Alignment.bottomCenter,
        heightFactor: 1.0,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: 540,
            maxHeight: MediaQuery.sizeOf(sheetCtx).height * 0.80,
          ),
          child: FrostedBottomSheetSurface(
            key: const ValueKey<String>('streak-subject-rule-picker-sheet'),
            prefs: prefs,
            useStaticSurface: true,
            showDragHandle: true,
            includeSafeAreaBottom: true,
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 6),
                Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: sheetScheme.primary.withValues(alpha: 0.14),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: sheetScheme.primary.withValues(alpha: 0.28),
                        ),
                      ),
                      child: Icon(
                        Icons.tune_rounded,
                        size: 20,
                        color: sheetScheme.primary,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            subjectName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: sheetTheme.textTheme.titleMedium?.copyWith(
                              fontSize: 17.5,
                              fontWeight: FontWeight.w900,
                              letterSpacing: -0.3,
                            ),
                          ),
                          Text(
                            uwuLabel(
                              'Válassz egyéni széria szabályt ehhez a tantárgyhoz',
                              enabled: uwuOn,
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: sheetTheme.textTheme.labelSmall?.copyWith(
                              color: sheetScheme.onSurface
                                  .withValues(alpha: 0.65),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (closeMode.showTopX) ...[
                      const SizedBox(width: 8),
                      PopupTopCloseButton(
                        onTap: () => Navigator.of(sheetCtx).pop(),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 14),
                Divider(height: 1, thickness: 1, color: hairline),
                const SizedBox(height: 10),
                Flexible(
                  child: SingleChildScrollView(
                    physics: const FloatingSheetScrollPhysics(
                      parent: AlwaysScrollableScrollPhysics(),
                    ),
                    child: Container(
                      key: const ValueKey<String>(
                        'streak-subject-rule-options-group',
                      ),
                      decoration: BoxDecoration(
                        color: OledTheme.groupedSurface(
                          sheetScheme,
                          sheetTheme.brightness,
                        ),
                        borderRadius: OledTheme.cardRadius,
                        border: Border.all(
                          color: OledTheme.groupedBorder(sheetTheme.brightness),
                          width: 1.0,
                        ),
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(19),
                        child: Material(
                          type: MaterialType.transparency,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              for (int index = 0;
                                  index < options.length;
                                  index++) ...[
                                if (index > 0)
                                  Padding(
                                    padding: const EdgeInsets.only(
                                      left: 62,
                                      right: 14,
                                    ),
                                    child: Container(
                                      height: 1,
                                      color: OledTheme.groupedDivider(
                                        sheetTheme.brightness,
                                      ),
                                    ),
                                  ),
                                () {
                                  final opt = options[index];
                                  final selected = opt.selected;
                                  return InkWell(
                                    onTap: () {
                                      HapticFeedback.selectionClick();
                                      Navigator.of(sheetCtx)
                                          .pop(_StreakRuleChoice(opt.mode));
                                    },
                                    child: Container(
                                      color: selected
                                          ? sheetScheme.primary
                                              .withValues(alpha: 0.08)
                                          : Colors.transparent,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 14,
                                        vertical: 12,
                                      ),
                                      child: Row(
                                        children: [
                                          Container(
                                            width: 36,
                                            height: 36,
                                            alignment: Alignment.center,
                                            decoration: BoxDecoration(
                                              color: sheetScheme.primary
                                                  .withValues(alpha: 0.14),
                                              shape: BoxShape.circle,
                                            ),
                                            child: Icon(
                                              opt.icon,
                                              size: 18,
                                              color: sheetScheme.primary,
                                            ),
                                          ),
                                          const SizedBox(width: 12),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  uwuLabel(
                                                    opt.label,
                                                    enabled: uwuOn,
                                                  ),
                                                  style: sheetTheme
                                                      .textTheme.bodyMedium
                                                      ?.copyWith(
                                                    fontWeight: FontWeight.w800,
                                                  ),
                                                ),
                                                const SizedBox(height: 2),
                                                Text(
                                                  uwuLabel(
                                                    opt.description,
                                                    enabled: uwuOn,
                                                  ),
                                                  style: sheetTheme
                                                      .textTheme.labelSmall
                                                      ?.copyWith(
                                                    height: 1.3,
                                                    color: sheetScheme.onSurface
                                                        .withValues(
                                                      alpha: 0.68,
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                          if (selected) ...[
                                            const SizedBox(width: 8),
                                            Icon(
                                              Icons.check_circle_rounded,
                                              size: 20,
                                              color: sheetScheme.primary,
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                  );
                                }(),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                if (closeMode.showBottomButton) ...[
                  const SizedBox(height: 10),
                  PopupBottomCloseButton(
                    onTap: () => Navigator.of(sheetCtx).pop(),
                    uwuEnabled: uwuOn,
                  ),
                ],
              ],
            ),
          ),
        ),
      );
    },
  );
}

class _StreakStatColumn extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String value;
  final String label;

  const _StreakStatColumn({
    required this.icon,
    required this.color,
    required this.value,
    required this.label,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: color, size: 22),
          const SizedBox(height: 4),
          Text(
            value,
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w900,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              label,
              maxLines: 1,
              softWrap: false,
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurface.withValues(alpha: 0.68),
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
