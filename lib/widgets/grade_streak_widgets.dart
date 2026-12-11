import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:kreta_api/kreta_api.dart';

import '../services/grade_streak_service.dart';
import '../services/token_storage_service.dart';
import '../theme/oled_theme.dart';
import '../utils/uwu_helper.dart';
import 'animation_helpers.dart';
import 'frosted_inspection_modal.dart';
import 'glass_card.dart';
import 'real_liquid_glass.dart';
import 'tinta_toast.dart';

/// Compact interactive pill showing the user's live Grade Streak flame counter
/// ("Széria") and available Streak Freezes ("Szériamentő").
class GradeStreakHeaderPill extends StatefulWidget {
  final List<Grade> allGrades;
  final List<Omission> omissions;
  final String accountKey;
  final UserProfilePrefs prefs;
  final bool compact;

  const GradeStreakHeaderPill({
    super.key,
    required this.allGrades,
    required this.omissions,
    required this.accountKey,
    required this.prefs,
    this.compact = false,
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
        final hasActiveStreak = snap.currentStreak > 0;
        const flameColor = Color(0xFFF97316);
        const freezeColor = Color(0xFF38BDF8);

        return TactileBounce(
          key: const ValueKey<String>('grade-streak-header-pill'),
          pressedScale: 0.95,
          onTap: () {
            HapticFeedback.selectionClick();
            showGradeStreakBreakdownModal(
              context,
              allGrades: widget.allGrades,
              omissions: widget.omissions,
              accountKey: widget.accountKey,
              prefs: widget.prefs,
            );
          },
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
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.local_fire_department_rounded,
                  size: widget.compact ? 16 : 18,
                  color: hasActiveStreak
                      ? flameColor
                      : scheme.onSurface.withValues(alpha: 0.45),
                ),
                const SizedBox(width: 4),
                Text(
                  '${snap.currentStreak}',
                  style: theme.textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w900,
                    color: hasActiveStreak
                        ? OledTheme.semanticForeground(
                            flameColor,
                            theme.brightness,
                          )
                        : scheme.onSurface.withValues(alpha: 0.70),
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                if (!widget.compact) ...[
                  const SizedBox(width: 4),
                  Text(
                    uwuLabel('Széria', enabled: uwuOn),
                    style: theme.textTheme.labelSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: scheme.onSurface.withValues(alpha: 0.66),
                    ),
                  ),
                ],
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
            ),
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
}) {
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

  return showDialog<bool>(
    context: context,
    builder: (dlgCtx) => RealGlassDialog(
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
  );
}

/// Opens the full Grade Streak ("Széria") breakdown, rule customization
/// (global & per-subject), and Szériamentő management modal sheet.
Future<void> showGradeStreakBreakdownModal(
  BuildContext context, {
  required List<Grade> allGrades,
  required List<Omission> omissions,
  required String accountKey,
  required UserProfilePrefs prefs,
}) async {
  await GradeStreakService.instance.loadConfig(accountKey);
  if (!context.mounted) return;
  await showFloatingGlassSheet<void>(
    context: context,
    prefs: prefs,
    builder: (sheetCtx) => _GradeStreakBreakdownSheet(
      allGrades: allGrades,
      omissions: omissions,
      accountKey: accountKey,
      prefs: prefs,
    ),
  );
}

class _GradeStreakBreakdownSheet extends StatelessWidget {
  final List<Grade> allGrades;
  final List<Omission> omissions;
  final String accountKey;
  final UserProfilePrefs prefs;

  const _GradeStreakBreakdownSheet({
    required this.allGrades,
    required this.omissions,
    required this.accountKey,
    required this.prefs,
  });

  @override
  Widget build(BuildContext context) {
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
        final recent = snap.timeline.reversed.take(8).toList(growable: false);

        return ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: 560,
            maxHeight: (MediaQuery.sizeOf(context).height * 0.86).clamp(320.0, 820.0),
          ),
          child: FrostedBottomSheetSurface(
            key: const ValueKey<String>('grade-streak-breakdown-sheet'),
            prefs: prefs,
            topRadius: 26,
            showDragHandle: true,
            includeSafeAreaBottom: true,
            padding: EdgeInsets.zero,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: flameColor.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: const Icon(
                          Icons.local_fire_department_rounded,
                          color: flameColor,
                          size: 26,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              uwuLabel('Jegy Széria & Szériamentő', enabled: uwuOn),
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w900,
                              ),
                            ),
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
                      if (prefs.modalCloseMode.showTopX)
                        PopupTopCloseButton(
                          onTap: () => Navigator.of(context).pop(),
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: _StreakStatTile(
                          icon: Icons.local_fire_department_rounded,
                          color: flameColor,
                          value: '${snap.currentStreak}',
                          label: uwuLabel('Aktuális', enabled: uwuOn),
                          isDark: isDark,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _StreakStatTile(
                          icon: Icons.emoji_events_rounded,
                          color: const Color(0xFFF59E0B),
                          value: '${snap.bestStreak}',
                          label: uwuLabel('Rekord', enabled: uwuOn),
                          isDark: isDark,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _StreakStatTile(
                          icon: Icons.ac_unit_rounded,
                          color: freezeColor,
                          value: '${snap.availableFreezes}',
                          label: uwuLabel('Szériamentő', enabled: uwuOn),
                          isDark: isDark,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  SoftGlassCard(
                    prefs: prefs,
                    padding: const EdgeInsets.all(12),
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
                              'Hibátlan hetek (0 hiányzás, 0 késés): ${snap.flawlessWeeksCount} hét • Minden hibátlan iskolai hét +1 Szériamentőt ad.',
                              enabled: uwuOn,
                            ),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: scheme.onSurface.withValues(alpha: 0.78),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (snap.canOfferFreezeRestore) ...[
                    const SizedBox(height: 12),
                    SoftGlassCard(
                      prefs: prefs,
                      padding: const EdgeInsets.all(14),
                      border: Border.all(
                        color: freezeColor.withValues(alpha: 0.65),
                        width: 1.35,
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
                          const SizedBox(height: 4),
                          Text(
                            uwuLabel(
                              'A(z) ${prefs.resolveSubjectName(snap.restorableBreakEntry!.grade.subject.name, snap.restorableBreakEntry!.grade.subject.uid)} (${snap.restorableBreakEntry!.grade.numericValue}) jegy megszakította a szériádat. Szeretnél felhasználni 1 Szériamentőt?',
                              enabled: uwuOn,
                            ),
                            style: theme.textTheme.bodySmall,
                          ),
                          const SizedBox(height: 10),
                          FilledButton.icon(
                            onPressed: () async {
                              HapticFeedback.mediumImpact();
                              await GradeStreakService.instance
                                  .applyFreezeToGrade(
                                accountKey,
                                snap.restorableBreakEntry!.gradeKey,
                              );
                              if (context.mounted) {
                                TintaToast.success(
                                  context,
                                  uwuLabel(
                                    'Széria megmentve egy Szériamentővel! ❄️🔥',
                                    enabled: uwuOn,
                                  ),
                                );
                              }
                            },
                            icon: const Icon(Icons.ac_unit_rounded, size: 17),
                            label: Text(
                              uwuLabel('Széria megmentése (-1 Szériamentő)',
                                  enabled: uwuOn),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  Text(
                    uwuLabel('Globális széria szabály', enabled: uwuOn),
                    style: theme.textTheme.labelLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: StreakRuleMode.values.map((mode) {
                      final selected = cfg.globalRule == mode;
                      return ChoiceChip(
                        key: ValueKey<String>('streak-global-rule-${mode.key}'),
                        label: Text(uwuLabel(mode.label, enabled: uwuOn)),
                        selected: selected,
                        onSelected: (_) async {
                          HapticFeedback.selectionClick();
                          await GradeStreakService.instance
                              .setGlobalRule(accountKey, mode);
                        },
                      );
                    }).toList(),
                  ),
                  if (subjectEntries.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    Text(
                      uwuLabel('Tantárgyankénti szabály (opcionális)',
                          enabled: uwuOn),
                      style: theme.textTheme.labelLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 6),
                    ...subjectEntries.take(12).map((entry) {
                      final override = cfg.subjectRules[entry.key];
                      return ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          entry.value,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        trailing: DropdownButton<StreakRuleMode?>(
                          value: override,
                          underline: const SizedBox.shrink(),
                          items: [
                            DropdownMenuItem<StreakRuleMode?>(
                              value: null,
                              child: Text(
                                'Globális (${cfg.globalRule.shortLabel})',
                                style: theme.textTheme.labelSmall,
                              ),
                            ),
                            for (final m in StreakRuleMode.values)
                              DropdownMenuItem<StreakRuleMode?>(
                                value: m,
                                child: Text(
                                  m.shortLabel,
                                  style: theme.textTheme.labelSmall,
                                ),
                              ),
                          ],
                          onChanged: (val) async {
                            HapticFeedback.selectionClick();
                            await GradeStreakService.instance
                                .setSubjectRule(accountKey, entry.key, val);
                          },
                        ),
                      );
                    }),
                  ],
                  if (recent.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    Text(
                      uwuLabel('Legutóbbi jegyek hatása', enabled: uwuOn),
                      style: theme.textTheme.labelLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 8),
                    ...recent.map((item) {
                      final subj = prefs.resolveSubjectName(
                        item.grade.subject.name,
                        item.grade.subject.uid,
                      );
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
                            const Color(0xFFEF4444),
                            'Megszakadt',
                          ),
                      };
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Row(
                          children: [
                            Icon(icon, color: color, size: 18),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                '$subj • ${item.grade.numericValue ?? item.grade.strValue} (${dateFmt.format(item.grade.recordedAt)})',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            Text(
                              badge,
                              style: theme.textTheme.labelSmall?.copyWith(
                                fontWeight: FontWeight.w800,
                                color: color,
                              ),
                            ),
                          ],
                        ),
                      );
                    }),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _StreakStatTile extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String value;
  final String label;
  final bool isDark;

  const _StreakStatTile({
    required this.icon,
    required this.color,
    required this.value,
    required this.label,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        color: isDark
            ? Colors.white.withValues(alpha: 0.05)
            : Colors.black.withValues(alpha: 0.04),
        border: Border.all(
          color: color.withValues(alpha: 0.30),
        ),
      ),
      child: Column(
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
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurface.withValues(alpha: 0.68),
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}
