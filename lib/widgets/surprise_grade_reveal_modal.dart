import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:kreta_api/kreta_api.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/token_storage_service.dart';
import '../theme/oled_theme.dart';
import '../utils/uwu_helper.dart';
import 'frosted_inspection_modal.dart';
import 'glass_card.dart';

/// Persists which grade UIDs have already been revealed when "Meglepetés jegyek"
/// (Surprise Grades) is enabled, so existing grades remain visible when enabling
/// the feature while newly arriving grades stay concealed until revealed.
class SurpriseGradeTracker {
  SurpriseGradeTracker._();
  static final SurpriseGradeTracker instance = SurpriseGradeTracker._();

  static const String _revealedPrefix = 'surprise_revealed_grade_ids_v1_';
  static const String _seededPrefix = 'surprise_baseline_seeded_v1_';

  final ValueNotifier<int> revision = ValueNotifier<int>(0);
  final Map<String, Set<String>> _revealedByAccount = <String, Set<String>>{};
  final Set<String> _seededAccounts = <String>{};
  final Set<String> _loadedAccounts = <String>{};

  static String _normAccount(String? accountKey) {
    final clean = (accountKey ?? '').trim().toLowerCase();
    return clean.isEmpty ? 'default' : clean;
  }

  static String displayGradeValue(Grade grade) {
    if (grade.numericValue != null) return '${grade.numericValue}';
    final short = grade.shortStrValue?.trim() ?? '';
    if (short.isNotEmpty) return short;
    final str = grade.strValue.trim();
    return str.isNotEmpty ? str : '?';
  }

  /// Stable key identifying a single grade across reloads.
  static String gradeKey(Grade grade) {
    final uid = grade.uid.trim();
    if (uid.isNotEmpty) return uid;
    return '${grade.subject.uid}_${grade.recordedAt.toIso8601String()}_${displayGradeValue(grade)}';
  }

  Future<void> ensureLoaded(String? accountKey) async {
    final acct = _normAccount(accountKey);
    if (_loadedAccounts.contains(acct)) return;
    _loadedAccounts.add(acct);
    try {
      final sp = await SharedPreferences.getInstance();
      final saved = sp.getStringList('$_revealedPrefix$acct') ?? const <String>[];
      _revealedByAccount[acct] = saved.toSet();
      if (sp.getBool('$_seededPrefix$acct') == true) {
        _seededAccounts.add(acct);
      }
      revision.value++;
    } catch (_) {
      _revealedByAccount.putIfAbsent(acct, () => <String>{});
    }
  }

  /// Marks all currently present grades as revealed the first time an account
  /// uses Surprise Grades, so only *new* grades arriving afterward trigger
  /// the mystery reveal flow.
  Future<void> seedBaselineIfNeeded(
    String? accountKey,
    Iterable<Grade> currentGrades,
  ) async {
    final acct = _normAccount(accountKey);
    await ensureLoaded(acct);
    if (_seededAccounts.contains(acct)) return;
    final set = _revealedByAccount.putIfAbsent(acct, () => <String>{});
    for (final g in currentGrades) {
      set.add(gradeKey(g));
    }
    _seededAccounts.add(acct);
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setStringList('$_revealedPrefix$acct', set.toList());
      await sp.setBool('$_seededPrefix$acct', true);
    } catch (_) {}
    revision.value++;
  }

  /// Marks a single grade as revealed and notifies UI listeners immediately.
  Future<void> markGradeRevealed(String? accountKey, Grade grade) async {
    final acct = _normAccount(accountKey);
    await ensureLoaded(acct);
    final key = gradeKey(grade);
    final set = _revealedByAccount.putIfAbsent(acct, () => <String>{});
    if (!set.add(key)) return;
    revision.value++;
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setStringList('$_revealedPrefix$acct', set.toList());
    } catch (_) {}
  }

  /// Marks a grade as unrevealed (used for testing / developer demos).
  Future<void> markGradeConcealedForTest(String? accountKey, Grade grade) async {
    final acct = _normAccount(accountKey);
    await ensureLoaded(acct);
    _seededAccounts.add(acct);
    final set = _revealedByAccount.putIfAbsent(acct, () => <String>{});
    set.remove(gradeKey(grade));
    revision.value++;
  }

  /// Returns `true` if [grade] should currently be displayed as an unrevealed
  /// mystery surprise card instead of exposing its numeric value.
  bool isGradeConcealed(
    Grade grade, {
    required UserProfilePrefs prefs,
    String? accountKey,
  }) {
    if (!prefs.surpriseGradesEnabled) return false;
    final acct = _normAccount(accountKey);
    if (!_seededAccounts.contains(acct)) {
      return false;
    }
    final set = _revealedByAccount[acct];
    if (set == null) return false;
    return !set.contains(gradeKey(grade));
  }

  /// Clears in-memory state (useful in widget/unit tests).
  void resetInMemoryForTest() {
    _revealedByAccount.clear();
    _seededAccounts.clear();
    _loadedAccounts.clear();
    revision.value++;
  }
}

/// Opens the animated "Meglepetés jegy" (Surprise Grade) tap/swipe reveal modal.
Future<void> showSurpriseGradeRevealModal(
  BuildContext context, {
  required Grade grade,
  required UserProfilePrefs prefs,
  String? accountKey,
  VoidCallback? onRevealed,
  bool showDetailsButton = true,
}) {
  HapticFeedback.lightImpact();
  return showFloatingGlassSheet<void>(
    context: context,
    prefs: prefs,
    barrierColor: resolveSoftBlurBarrierColor(
      context,
      prefs: prefs,
      solidDarkAlpha: 0.72,
      solidLightAlpha: 0.48,
    ),
    builder: (sheetCtx) => _SurpriseGradeRevealSheet(
      grade: grade,
      prefs: prefs,
      accountKey: accountKey,
      onRevealed: onRevealed,
      showDetailsButton: showDetailsButton,
    ),
  );
}

class _SurpriseGradeRevealSheet extends StatefulWidget {
  final Grade grade;
  final UserProfilePrefs prefs;
  final String? accountKey;
  final VoidCallback? onRevealed;
  final bool showDetailsButton;

  const _SurpriseGradeRevealSheet({
    required this.grade,
    required this.prefs,
    this.accountKey,
    this.onRevealed,
    this.showDetailsButton = true,
  });

  @override
  State<_SurpriseGradeRevealSheet> createState() =>
      _SurpriseGradeRevealSheetState();
}

class _SurpriseGradeRevealSheetState extends State<_SurpriseGradeRevealSheet>
    with TickerProviderStateMixin {
  late final AnimationController _revealCtrl;
  late final AnimationController _pulseCtrl;
  bool _revealed = false;
  double _dragProgress = 0.0;

  @override
  void initState() {
    super.initState();
    _revealCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 560),
    );
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _revealCtrl.dispose();
    _pulseCtrl.dispose();
    super.dispose();
  }

  void _triggerReveal() {
    if (_revealed) return;
    HapticFeedback.mediumImpact();
    setState(() {
      _revealed = true;
      _dragProgress = 1.0;
    });
    _pulseCtrl.stop();
    _revealCtrl.forward(from: 0.0);
    if (widget.accountKey != null) {
      unawaited(
        SurpriseGradeTracker.instance.markGradeRevealed(
          widget.accountKey,
          widget.grade,
        ),
      );
    }
    widget.onRevealed?.call();
  }

  void _onDragUpdate(DragUpdateDetails details) {
    if (_revealed) return;
    final delta = (details.delta.dx.abs() + (-details.delta.dy).clamp(0.0, 40.0)) /
        110.0;
    if (delta <= 0) return;
    final next = (_dragProgress + delta).clamp(0.0, 1.0);
    setState(() => _dragProgress = next);
    if (next >= 0.72) {
      _triggerReveal();
    }
  }

  void _onDragEnd(DragEndDetails details) {
    if (_revealed) return;
    final speed = details.velocity.pixelsPerSecond.distance;
    if (speed > 420 || _dragProgress >= 0.45) {
      _triggerReveal();
    } else {
      setState(() => _dragProgress = 0.0);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final uwuOn = widget.prefs.uwuModeEnabled;
    final grade = widget.grade;
    final subjectDisplay = widget.prefs.resolveSubjectName(
      grade.subject.name,
      grade.subject.uid,
    );
    final gradeColor = OledTheme.gradeColor(grade.numericValue, widget.prefs);
    final gradeFg = OledTheme.semanticForeground(gradeColor, theme.brightness);
    final revealMessage = widget.prefs.surpriseGradeMessageFor(
      grade.numericValue,
    );
    final dateLabel = DateFormat('yyyy. MM. dd.').format(grade.recordDate.toLocal());
    final weight = grade.weightPercentage ?? 100;
    final gradeValueText = SurpriseGradeTracker.displayGradeValue(grade);
    final gradeTopicText = (grade.topic ?? '').trim();

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 460),
      child: FrostedBottomSheetSurface(
        key: const ValueKey<String>('surprise-grade-reveal-modal'),
        prefs: widget.prefs,
        topRadius: 28,
        showDragHandle: true,
        includeSafeAreaBottom: true,
        padding: const EdgeInsets.fromLTRB(22, 8, 22, 22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: (_revealed ? gradeColor : scheme.primary)
                        .withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    _revealed
                        ? Icons.auto_awesome_rounded
                        : Icons.card_giftcard_rounded,
                    size: 19,
                    color: _revealed ? gradeFg : scheme.primary,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        uwuLabel(
                          _revealed ? 'Meglepetés felfedve!' : 'Meglepetés jegy',
                          enabled: uwuOn,
                        ),
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      Text(
                        uwuLabel(
                          '$subjectDisplay • $dateLabel',
                          enabled: uwuOn,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: scheme.onSurface.withValues(alpha: 0.65),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
                PopupTopCloseButton(
                  onTap: () => Navigator.of(context).pop(),
                ),
              ],
            ),
            const SizedBox(height: 20),
            GestureDetector(
              key: const ValueKey<String>('surprise-grade-reveal-tap-area'),
              behavior: HitTestBehavior.opaque,
              onTap: _triggerReveal,
              onPanUpdate: _onDragUpdate,
              onPanEnd: _onDragEnd,
              child: AnimatedBuilder(
                animation: Listenable.merge([_revealCtrl, _pulseCtrl]),
                builder: (context, _) {
                  final flip = Curves.easeOutBack
                      .transform(_revealCtrl.value.clamp(0.0, 1.0));
                  final pulse = _pulseCtrl.value;
                  final activeAccent = _revealed ? gradeColor : scheme.primary;

                  return AnimatedContainer(
                    duration: const Duration(milliseconds: 320),
                    curve: Curves.easeOutCubic,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 28,
                    ),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(24),
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: _revealed
                            ? [
                                gradeColor.withValues(alpha: isDark ? 0.24 : 0.16),
                                gradeColor.withValues(alpha: isDark ? 0.08 : 0.05),
                              ]
                            : [
                                scheme.primary.withValues(
                                  alpha: (isDark ? 0.18 : 0.12) +
                                      _dragProgress * 0.12,
                                ),
                                scheme.surfaceContainerHigh,
                              ],
                      ),
                      border: Border.all(
                        color: activeAccent.withValues(
                          alpha: _revealed ? 0.45 : (0.28 + pulse * 0.18),
                        ),
                        width: 1.4,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: activeAccent.withValues(
                            alpha: _revealed ? 0.22 : (0.10 + pulse * 0.08),
                          ),
                          blurRadius: _revealed ? 28 : 18,
                          spreadRadius: _revealed ? 2 : 0,
                        ),
                      ],
                    ),
                    child: _revealed
                        ? Transform.scale(
                            scale: 0.72 + 0.28 * flip.clamp(0.0, 1.12),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  key: const ValueKey<String>(
                                    'surprise-grade-revealed-badge',
                                  ),
                                  width: 88,
                                  height: 88,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: OledTheme.tonalBadgeBackground(
                                      gradeColor,
                                      theme.brightness,
                                    ),
                                    border: Border.all(
                                      color: gradeColor.withValues(alpha: 0.65),
                                      width: 2.0,
                                    ),
                                  ),
                                  child: Text(
                                    gradeValueText,
                                    style: TextStyle(
                                      fontSize:
                                          gradeValueText.length > 2 ? 26 : 42,
                                      fontWeight: FontWeight.w900,
                                      color: gradeFg,
                                      height: 1.0,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 16),
                                Text(
                                  uwuLabel(revealMessage, enabled: uwuOn),
                                  key: const ValueKey<String>(
                                    'surprise-grade-custom-message',
                                  ),
                                  textAlign: TextAlign.center,
                                  style: theme.textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.w800,
                                    color: scheme.onSurface,
                                    height: 1.28,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 6,
                                  alignment: WrapAlignment.center,
                                  children: [
                                    if (gradeTopicText.isNotEmpty)
                                      _metaPill(
                                        scheme,
                                        OledTheme.capitalizeFirst(
                                          gradeTopicText,
                                        ),
                                      ),
                                    _metaPill(scheme, '$weight% súly'),
                                    if (grade.teacher.trim().isNotEmpty)
                                      _metaPill(
                                        scheme,
                                        widget.prefs
                                            .resolveTeacherName(grade.teacher),
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          )
                        : Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Transform.scale(
                                scale: 1.0 +
                                    math.sin(pulse * math.pi) * 0.045 +
                                    _dragProgress * 0.08,
                                child: Container(
                                  width: 84,
                                  height: 84,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: scheme.primary.withValues(
                                      alpha: isDark ? 0.22 : 0.14,
                                    ),
                                    border: Border.all(
                                      color: scheme.primary.withValues(
                                        alpha: 0.45,
                                      ),
                                      width: 1.8,
                                    ),
                                  ),
                                  child: Text(
                                    '?',
                                    style: TextStyle(
                                      fontSize: 42,
                                      fontWeight: FontWeight.w900,
                                      color: scheme.primary,
                                      height: 1.0,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 16),
                              Text(
                                uwuLabel(
                                  'Koppints vagy húzd el a felfedéshez!',
                                  enabled: uwuOn,
                                ),
                                textAlign: TextAlign.center,
                                style: theme.textTheme.titleSmall?.copyWith(
                                  fontWeight: FontWeight.w800,
                                  color: scheme.onSurface,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                uwuLabel(
                                  gradeTopicText.isNotEmpty
                                      ? '$subjectDisplay • ${OledTheme.capitalizeFirst(gradeTopicText)}'
                                      : subjectDisplay,
                                  enabled: uwuOn,
                                ),
                                textAlign: TextAlign.center,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: scheme.onSurface
                                      .withValues(alpha: 0.68),
                                ),
                              ),
                              if (_dragProgress > 0.05) ...[
                                const SizedBox(height: 12),
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(999),
                                  child: LinearProgressIndicator(
                                    value: _dragProgress,
                                    minHeight: 5,
                                    color: scheme.primary,
                                    backgroundColor:
                                        scheme.primary.withValues(alpha: 0.16),
                                  ),
                                ),
                              ],
                            ],
                          ),
                  );
                },
              ),
            ),
            const SizedBox(height: 18),
            if (!_revealed)
              FilledButton.icon(
                key: const ValueKey<String>('surprise-grade-reveal-button'),
                onPressed: _triggerReveal,
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                  ),
                ),
                icon: const Icon(Icons.visibility_rounded, size: 19),
                label: Text(
                  uwuLabel('Jegy felfedése', enabled: uwuOn),
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              )
            else
              Row(
                children: [
                  if (widget.showDetailsButton) ...[
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () {
                          final parentNav = Navigator.of(context);
                          parentNav.pop();
                          showGradeInspectionModal(
                            parentNav.context,
                            grade,
                            prefs: widget.prefs,
                          );
                        },
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 13),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                        ),
                        child: Text(
                          uwuLabel('Részletek', enabled: uwuOn),
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                  ],
                  Expanded(
                    child: FilledButton(
                      onPressed: () => Navigator.of(context).pop(),
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                      ),
                      child: Text(
                        uwuLabel('Rendben', enabled: uwuOn),
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget _metaPill(ColorScheme scheme, String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: scheme.outlineVariant.withValues(alpha: 0.55),
        ),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          color: scheme.onSurface.withValues(alpha: 0.78),
        ),
      ),
    );
  }
}
