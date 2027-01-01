import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:kreta_api/kreta_api.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../providers/app_providers.dart';
import '../services/kreta_client.dart' show DashboardData;
import '../services/token_storage_service.dart';
import '../theme/minimalist_tokens.dart';
import '../theme/oled_theme.dart';
import '../utils/mommy_helper.dart';
import '../utils/platform_support.dart';
import '../utils/uwu_helper.dart';
import '../widgets/animation_helpers.dart';
import '../widgets/christmas_snowfall_overlay.dart';
import '../widgets/edge_fade_horizontal_scroll.dart';
import '../widgets/frosted_inspection_modal.dart';
import '../widgets/glass_card.dart';
import '../widgets/grade_charts.dart';
import '../widgets/native_ios_glass.dart';
import '../widgets/real_liquid_glass.dart';
import '../widgets/surprise_grade_reveal_modal.dart';
import '../widgets/tinta_liquid_glass.dart';
import '../widgets/subject_icon.dart';
import '../widgets/tinta_pull_to_refresh.dart';

/// SharedPreferences key storing the persisted Jegyek subject sort mode.
const String kGradesSelectedSortModeKey = 'grades_selected_sort_mode';

/// Sorting modes for the Jegyek subject list.
enum SubjectSortMode {
  alphabetical('A-Z', Icons.sort_by_alpha_rounded),
  averageAsc('Legrosszabb', Icons.trending_down_rounded),
  averageDesc('Legjobb', Icons.trending_up_rounded);

  final String label;
  final IconData icon;
  const SubjectSortMode(this.label, this.icon);

  static SubjectSortMode fromStorageKey(String? key) {
    if (key == null || key.isEmpty) return SubjectSortMode.alphabetical;
    return SubjectSortMode.values.firstWhere(
      (mode) => mode.name == key,
      orElse: () => SubjectSortMode.alphabetical,
    );
  }
}

/// Vocational Scholarship Tier definition (`Szakképzési ösztöndíj sáv`).
class ScholarshipTier {
  final String rangeLabel;
  final double minAverage;
  final double maxAverage;
  final String title;
  final String shortTitle;
  final String monthlyAmountLabel;
  final int estimatedMonthlyForint;
  final int percent;

  const ScholarshipTier({
    required this.rangeLabel,
    required this.minAverage,
    required this.maxAverage,
    required this.title,
    required this.shortTitle,
    required this.monthlyAmountLabel,
    required this.estimatedMonthlyForint,
    required this.percent,
  });

  /// Official Hungarian vocational scholarship (szakképzési ösztöndíj) tiers
  /// for szakirányú oktatás (11. évfolyamtól).
  static const List<ScholarshipTier> tiers = [
    ScholarshipTier(
      rangeLabel: '2,00 - 2,99',
      minAverage: 2.00,
      maxAverage: 2.99,
      title: '8 000 Ft / hó',
      shortTitle: '2,00 - 2,99 sáv',
      monthlyAmountLabel: '8 000 Ft / hó',
      estimatedMonthlyForint: 8000,
      percent: 8,
    ),
    ScholarshipTier(
      rangeLabel: '3,00 - 3,99',
      minAverage: 3.00,
      maxAverage: 3.99,
      title: '25 000 Ft / hó',
      shortTitle: '3,00 - 3,99 sáv',
      monthlyAmountLabel: '25 000 Ft / hó',
      estimatedMonthlyForint: 25000,
      percent: 25,
    ),
    ScholarshipTier(
      rangeLabel: '4,00 - 4,49',
      minAverage: 4.00,
      maxAverage: 4.49,
      title: '42 000 Ft / hó',
      shortTitle: '4,00 - 4,49 sáv',
      monthlyAmountLabel: '42 000 Ft / hó',
      estimatedMonthlyForint: 42000,
      percent: 42,
    ),
    ScholarshipTier(
      rangeLabel: '4,50 - 5,00',
      minAverage: 4.50,
      maxAverage: 5.00,
      title: '59 000 Ft / hó',
      shortTitle: '4,50 - 5,00 sáv',
      monthlyAmountLabel: '59 000 Ft / hó',
      estimatedMonthlyForint: 59000,
      percent: 59,
    ),
  ];

  /// Fixed monthly payout during ágazati alapoktatás (9-10. évf.):
  /// Technikum 8 000 Ft / hó, Szakképző 16 000 Ft / hó.
  static int basicEducationMonthlyForint(String schoolType) =>
      schoolType == 'szakkepzo' ? 16000 : 8000;

  static String formatForint(int amount) {
    final s = amount.abs().toString();
    final buf = StringBuffer();
    for (int i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) buf.write(' ');
      buf.write(s[i]);
    }
    return buf.toString();
  }

  static int? currentTierIndex(double? average) {
    if (average == null || average < 2.00) return null;
    if (average >= 4.50) return 3;
    if (average >= 4.00) return 2;
    if (average >= 3.00) return 1;
    return 0;
  }

  static String estimatePercentileBadge(double? average) {
    if (average == null) {
      return 'Még nincs elég adat a rangsoroláshoz';
    }
    if (average >= 4.75) {
      return 'A tanulók felső 5%-ában vagy!';
    }
    if (average >= 4.50) {
      return 'A tanulók felső 10%-ában vagy!';
    }
    if (average >= 4.15) {
      return 'A tanulók felső 20%-ában vagy!';
    }
    if (average >= 3.75) {
      return 'A tanulók felső 35%-ában vagy!';
    }
    if (average >= 3.25) {
      return 'A tanulók felső 50%-ában vagy!';
    }
    return 'A tanulók felső 75%-ában vagy!';
  }
}

/// One concrete step of a scholarship path (e.g. 1x grade 5 at 100%).
class ScholarshipStep {
  final String subjectName;
  final bool isProfessional;
  final int grade;
  final int weight;
  final int count;

  const ScholarshipStep({
    required this.subjectName,
    required this.isProfessional,
    required this.grade,
    required this.weight,
    required this.count,
  });
}

/// Recommendation item generated by the Vocational Scholarship Tier Optimizer.
/// Vocational scholarship average is calculated from the subject averages:
/// `Global Average = Sum(Subject Averages) / Number of Subjects`.
class ScholarshipRecommendation {
  final String subjectName;
  final double subjectOldAverage;
  final double subjectNewAverage;
  final double globalBoost;
  final int recommendedGrade;
  final int recommendedWeight;
  final int countNeeded;
  final List<ScholarshipStep> steps;
  final double pointsNeeded;
  final double resultingOverallAverage;
  final String explanation;

  const ScholarshipRecommendation({
    required this.subjectName,
    required this.subjectOldAverage,
    required this.subjectNewAverage,
    required this.globalBoost,
    required this.recommendedGrade,
    required this.recommendedWeight,
    required this.countNeeded,
    required this.steps,
    required this.pointsNeeded,
    required this.resultingOverallAverage,
    required this.explanation,
  });

  String get title => subjectName;
  int get totalCount => countNeeded;
}

/// Chronological weighted-average impact of a single grade on its subject.
class GradeImpactDelta {
  const GradeImpactDelta({
    required this.delta,
    required this.isFirstNumericGrade,
    required this.averageBefore,
    required this.averageAfter,
    required this.weightPercentage,
  });

  /// Difference between the subject weighted average including this grade
  /// and the weighted average immediately before it (`null` if non-numeric).
  final double? delta;
  final bool isFirstNumericGrade;
  final double? averageBefore;
  final double? averageAfter;
  final int weightPercentage;

  bool get isNumeric => delta != null;

  /// Signed two-decimal delta string (`+0.14`, `-0.09`, or `0.00`).
  String get formattedDelta {
    final d = delta;
    if (d == null) return '';
    if (isFirstNumericGrade) return '0.00';
    if (d > 0.0049) return '+${d.toStringAsFixed(2)}';
    if (d < -0.0049) return d.toStringAsFixed(2);
    return '0.00';
  }

  /// Display string for cards (`-` for the first numeric grade of a subject).
  String get displayLabel => isFirstNumericGrade ? '-' : formattedDelta;

  /// Semantic foreground color for non-zero average impact deltas.
  Color? resolveSemanticColor(bool isDark) {
    final d = delta;
    if (d == null || isFirstNumericGrade) return null;
    if (d > 0.0049) {
      return isDark ? const Color(0xFF4ADE80) : const Color(0xFF16A34A);
    }
    if (d < -0.0049) {
      return isDark ? const Color(0xFFF87171) : const Color(0xFFDC2626);
    }
    return null;
  }
}

/// Shared Material 3 tonal grade badge with a calm 15% tinted container,
/// subtle tonal hairline border, and crisp semantic foreground numeral across
/// Home, Grades, and detail modals.
class TranslucentGradeBadge extends StatelessWidget {
  const TranslucentGradeBadge({
    super.key,
    required this.text,
    required this.color,
    this.size = 42,
    this.fontSize,
    this.borderRadius,
    this.unifiedStyle = false,
  });

  final String text;
  final Color color;
  final double size;
  final double? fontSize;
  final BorderRadius? borderRadius;
  final bool unifiedStyle;

  @override
  Widget build(BuildContext context) {
    if (unifiedStyle && borderRadius == null) {
      return buildUnifiedBadge(
        context,
        text: text,
        color: color,
        size: size,
        fontSize: fontSize,
      );
    }
    final brightness = Theme.of(context).brightness;
    final fg = OledTheme.semanticForeground(color, brightness);
    final bg = OledTheme.tonalBadgeBackground(color, brightness);
    final borderCol = OledTheme.tonalBadgeBorder(color, brightness);
    final resolvedFontSize = fontSize ?? (text.length >= 3 ? 13.5 : 19.0);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: bg,
        shape: borderRadius != null ? BoxShape.rectangle : BoxShape.circle,
        borderRadius: borderRadius,
        border: Border.all(
          color: borderCol,
          width: 1.0,
        ),
      ),
      child: Text(
        text,
        maxLines: 1,
        style: TextStyle(
          color: fg,
          fontSize: resolvedFontSize,
          fontWeight: FontWeight.w800,
          height: 1.0,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}

/// Right-aligned chronological subject average impact delta pill (+ non-100% weight).
class GradeImpactDeltaLabel extends StatelessWidget {
  const GradeImpactDeltaLabel({
    super.key,
    required this.impact,
    required this.weightPercentage,
  });

  final GradeImpactDelta? impact;
  final int weightPercentage;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final showNumericDelta = impact != null && impact!.isNumeric;
    final showWeight = weightPercentage != 100 && weightPercentage > 0;
    if (!showNumericDelta && !showWeight) {
      return const SizedBox.shrink();
    }

    Color deltaColor = scheme.onSurface.withValues(alpha: 0.56);
    String deltaText = '';
    if (showNumericDelta) {
      deltaText = impact!.displayLabel;
      deltaColor = impact!.resolveSemanticColor(isDark) ?? deltaColor;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (showNumericDelta)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
            decoration: BoxDecoration(
              color: deltaColor.withValues(alpha: isDark ? 0.15 : 0.12),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: deltaColor.withValues(alpha: isDark ? 0.26 : 0.20),
                width: 0.8,
              ),
            ),
            child: Text(
              deltaText,
              style: TextStyle(
                color: deltaColor,
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        if (showWeight) ...[
          if (showNumericDelta) const SizedBox(height: 3),
          Text(
            '$weightPercentage%',
            style: TextStyle(
              color: scheme.onSurface.withValues(alpha: 0.56),
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ],
    );
  }
}

/// Represents a hypothetical ("planned") grade added in the Átlagszámoló.
/// When [subjectUid] is set, the hypothetical grade targets that specific
/// subject so multi-subject simulations update both individual subject averages
/// and the overall average simultaneously.
class GhostGrade {
  final int value;
  final int weightPercentage;
  final String? subjectUid;
  final String? subjectName;

  const GhostGrade({
    required this.value,
    this.weightPercentage = 100,
    this.subjectUid,
    this.subjectName,
  });

  bool matchesSubject(SubjectGradeSummary summary) {
    final target = subjectUid?.trim();
    if (target == null || target.isEmpty) return false;
    return target == summary.heroId ||
        target == summary.subjectUid ||
        (subjectName != null &&
            subjectName!.trim().toLowerCase() ==
                summary.subjectName.trim().toLowerCase());
  }
}

/// Per-subject aggregated grade statistics and grade list.
class SubjectGradeSummary {
  final String subjectUid;
  final String subjectName;
  final String categoryDescription;
  final List<Grade> grades;
  final double? weightedAverage;
  final Grade latestGrade;

  const SubjectGradeSummary({
    required this.subjectUid,
    required this.subjectName,
    required this.categoryDescription,
    required this.grades,
    required this.weightedAverage,
    required this.latestGrade,
  });

  String get heroId => subjectUid.isNotEmpty ? subjectUid : subjectName;
  String get uniqueHeroTag =>
      'subject_hero_${subjectUid.isNotEmpty ? subjectUid : subjectName}';

  int get maxWeightPercentage {
    int maxW = 100;
    for (final g in grades) {
      if (g.weightPercentage != null && g.weightPercentage! > maxW) {
        maxW = g.weightPercentage!;
      }
    }
    return maxW;
  }

  /// Computes a weighted average across real [grades] and optional [ghostGrades].
  /// When [allow200Weight] is explicitly `false`, weights above 100% are treated
  /// as 100% (unweighted / 100% base weight mode).
  static double? computeWeightedAverage(
    Iterable<Grade> grades, [
    Iterable<GhostGrade> ghostGrades = const [],
    bool? allow200Weight,
  ]) {
    double weightedSum = 0;
    double totalWeight = 0;
    for (final g in grades) {
      final val = g.numericValue;
      if (val == null || val < 1 || val > 5) continue;
      double weight =
          (g.weightPercentage != null && g.weightPercentage! > 0)
              ? g.weightPercentage!.toDouble()
              : 100.0;
      if (allow200Weight == false && weight > 100.0) {
        weight = 100.0;
      }
      weightedSum += val * weight;
      totalWeight += weight;
    }
    for (final ghost in ghostGrades) {
      double w = ghost.weightPercentage > 0
          ? ghost.weightPercentage.toDouble()
          : 100.0;
      if (allow200Weight == false && w > 100.0) {
        w = 100.0;
      }
      weightedSum += ghost.value * w;
      totalWeight += w;
    }
    if (totalWeight <= 0) return null;
    return weightedSum / totalWeight;
  }

  /// Evaluates the rounded integer grade (1..5) for [subject] using the user's
  /// configured rounding thresholds ("Globális kerekítési határok": Jeles 5,
  /// Jó 4, Közepes 3, Elégséges 2, plus any per-subject override).
  static int evaluateRoundedSubjectGrade(
    SubjectGradeSummary subject, {
    UserProfilePrefs? prefs,
    bool? allow200Weight,
    double? rawAverageOverride,
  }) {
    final rawAvg = rawAverageOverride ??
        (allow200Weight != null && subject.grades.isNotEmpty
            ? computeWeightedAverage(subject.grades, const [], allow200Weight)
            : null) ??
        subject.weightedAverage ??
        computeWeightedAverage(subject.grades) ??
        1.0;
    if (prefs != null) {
      return prefs.evaluateSubjectRoundedGrade(
        rawAvg,
        subject.heroId,
        subject.subjectName,
      );
    }
    return const GradeRoundingConfig().evaluateRoundedGrade(rawAvg);
  }

  /// Calculates how many grades of [gradeValue] (at [weightPercentage]) are
  /// needed to reach [targetThreshold]. Returns 0 if already achieved, or null
  /// if mathematically impossible (e.g. gradeValue <= targetThreshold).
  static int? calculateNeededGradesCount({
    required Iterable<Grade> currentGrades,
    required Iterable<GhostGrade> ghostGrades,
    required double targetThreshold,
    required int gradeValue,
    int weightPercentage = 100,
    bool? allow200Weight,
  }) {
    double weightedSum = 0;
    double totalWeight = 0;
    for (final g in currentGrades) {
      final val = g.numericValue;
      if (val == null || val < 1 || val > 5) continue;
      double weight =
          (g.weightPercentage != null && g.weightPercentage! > 0)
              ? g.weightPercentage!.toDouble()
              : 100.0;
      if (allow200Weight == false && weight > 100.0) {
        weight = 100.0;
      }
      weightedSum += val * weight;
      totalWeight += weight;
    }
    for (final ghost in ghostGrades) {
      double w = ghost.weightPercentage > 0
          ? ghost.weightPercentage.toDouble()
          : 100.0;
      if (allow200Weight == false && w > 100.0) {
        w = 100.0;
      }
      weightedSum += ghost.value * w;
      totalWeight += w;
    }

    if (totalWeight > 0 && (weightedSum / totalWeight) >= targetThreshold) {
      return 0;
    }
    if (gradeValue <= targetThreshold) {
      return null;
    }

    final w = weightPercentage.toDouble();
    for (int count = 1; count <= 60; count++) {
      final simAvg = (weightedSum + count * gradeValue * w) /
          (totalWeight + count * w);
      if (simAvg >= targetThreshold) {
        return count;
      }
    }
    return null;
  }

  /// Hungarian numeric grade label with proper suffix (`2-es`, `3-as`, `4-es`, `5-ös`).
  static String hungarianGradeLabel(int gradeValue) => switch (gradeValue) {
        1 => '1-es',
        2 => '2-es',
        3 => '3-as',
        4 => '4-es',
        5 => '5-ös',
        _ => '$gradeValue',
      };

  /// Calculates realistic target-grade paths using **strictly 100% weight**.
  ///
  /// Prioritizes the lowest whole grade (`3`, `4`, `5`, or `2` when threshold
  /// `< 2.0`) that can lift the average to [targetThreshold] at 100% weight,
  /// and optionally includes `5` when `5` reaches the target in strictly
  /// fewer grades.
  static ({
    bool isReached,
    ({int gradeValue, int count})? lowestOption,
    ({int gradeValue, int count})? fasterFiveOption,
  }) calculate100PercentNeededPlan({
    required Iterable<Grade> currentGrades,
    List<GhostGrade> ghostGrades = const [],
    required double targetThreshold,
    bool allow200Weight = true,
  }) {
    final currentAvg = computeWeightedAverage(
      currentGrades,
      ghostGrades,
      allow200Weight,
    );
    if (currentAvg != null && currentAvg >= targetThreshold) {
      return (isReached: true, lowestOption: null, fasterFiveOption: null);
    }

    final candidates = targetThreshold < 2.0 ? const [2, 3, 4, 5] : const [3, 4, 5];
    ({int gradeValue, int count})? lowestOption;
    int? countForFive;

    for (final g in candidates) {
      if (g <= targetThreshold) continue;
      if (currentAvg != null && g <= currentAvg) continue;
      final needed = calculateNeededGradesCount(
        currentGrades: currentGrades,
        ghostGrades: ghostGrades,
        targetThreshold: targetThreshold,
        gradeValue: g,
        weightPercentage: 100,
        allow200Weight: allow200Weight,
      );
      if (needed == null || needed <= 0) continue;
      lowestOption ??= (gradeValue: g, count: needed);
      if (g == 5) {
        countForFive = needed;
      }
    }

    ({int gradeValue, int count})? fasterFiveOption;
    if (lowestOption != null &&
        lowestOption.gradeValue != 5 &&
        countForFive != null &&
        countForFive < lowestOption.count) {
      fasterFiveOption = (gradeValue: 5, count: countForFive);
    }

    return (
      isReached: false,
      lowestOption: lowestOption,
      fasterFiveOption: fasterFiveOption,
    );
  }

  /// Computes grade count breakdown `{5: c5, 4: c4, 3: c3, 2: c2, 1: c1}`.
  static Map<int, int> computeGradeCounts(Iterable<Grade> allGrades) {
    final counts = <int, int>{5: 0, 4: 0, 3: 0, 2: 0, 1: 0};
    for (final g in allGrades) {
      final v = g.numericValue;
      if (v != null && counts.containsKey(v)) {
        counts[v] = counts[v]! + 1;
      }
    }
    return counts;
  }

  /// Computes the overall average (Kimeneti átlag) and vocational scholarship
  /// average strictly as the arithmetic mean of each subject's rounded integer
  /// grade (1, 2, 3, 4, or 5) evaluated via the user's rounding thresholds.
  static double? computeOverallSubjectAverage(
    Iterable<SubjectGradeSummary> subjects, {
    UserProfilePrefs? prefs,
    bool? allow200Weight,
    Iterable<GhostGrade> ghostGrades = const [],
  }) {
    final subjectGhosts = <GhostGrade>[];
    final generalGhosts = <GhostGrade>[];
    for (final ghost in ghostGrades) {
      if (ghost.subjectUid != null && ghost.subjectUid!.trim().isNotEmpty) {
        subjectGhosts.add(ghost);
      } else {
        generalGhosts.add(ghost);
      }
    }

    double sumRounded = 0;
    double count = 0;
    for (final s in subjects) {
      final matchingGhosts = subjectGhosts
          .where((g) => g.matchesSubject(s))
          .toList(growable: false);
      final rawAvg = matchingGhosts.isNotEmpty
          ? computeWeightedAverage(s.grades, matchingGhosts, allow200Weight)
          : ((allow200Weight != null && s.grades.isNotEmpty
                  ? computeWeightedAverage(s.grades, const [], allow200Weight)
                  : null) ??
              s.weightedAverage ??
              computeWeightedAverage(s.grades));
      if (rawAvg != null && rawAvg > 0) {
        final rounded = evaluateRoundedSubjectGrade(
          s,
          prefs: prefs,
          allow200Weight: allow200Weight,
          rawAverageOverride: rawAvg,
        );
        sumRounded += rounded;
        count += 1.0;
      }
    }
    for (final ghost in generalGhosts) {
      final wFactor = (ghost.weightPercentage > 0
              ? ghost.weightPercentage.toDouble()
              : 100.0) /
          100.0;
      sumRounded += ghost.value.clamp(1, 5) * wFactor;
      count += wFactor;
    }
    if (count <= 0) return null;
    return sumRounded / count;
  }

  /// Resolves the configured scholarship target average and matching tier (if any).
  static ({double targetAverage, ScholarshipTier? tier, int tierIndex})
      resolveScholarshipTarget(
    double? currentOverallAvg,
    UserProfilePrefs prefs,
  ) {
    final savedIdx = prefs.scholarshipTargetTierIdx;
    final savedAvg = prefs.scholarshipTargetAverage;
    if (savedIdx != null &&
        savedIdx >= 0 &&
        savedIdx < ScholarshipTier.tiers.length) {
      final tier = ScholarshipTier.tiers[savedIdx];
      final target = (savedAvg != null && savedAvg >= 1.0 && savedAvg <= 5.0)
          ? savedAvg
          : tier.minAverage;
      return (targetAverage: target, tier: tier, tierIndex: savedIdx);
    }
    if (savedAvg != null && savedAvg >= 1.0 && savedAvg <= 5.0) {
      final matchingIdx = ScholarshipTier.tiers.indexWhere(
        (t) => (t.minAverage - savedAvg).abs() < 0.005,
      );
      return (
        targetAverage: savedAvg,
        tier: matchingIdx >= 0 ? ScholarshipTier.tiers[matchingIdx] : null,
        tierIndex: matchingIdx >= 0
            ? matchingIdx
            : (ScholarshipTier.tiers.length - 1),
      );
    }
    final curIdx = ScholarshipTier.currentTierIndex(currentOverallAvg);
    final defaultIdx = curIdx == null
        ? 0
        : (curIdx + 1).clamp(0, ScholarshipTier.tiers.length - 1);
    final tier = ScholarshipTier.tiers[defaultIdx];
    return (
      targetAverage: tier.minAverage,
      tier: tier,
      tierIndex: defaultIdx,
    );
  }

  /// Computes overall cumulative average across [subjects], replacing
  /// [simulatedSubject]'s raw weighted average with [simulatedSubjectRawAverage].
  static double? computeSimulatedOverallAverage(
    Iterable<SubjectGradeSummary> subjects, {
    required SubjectGradeSummary simulatedSubject,
    required double? simulatedSubjectRawAverage,
    UserProfilePrefs? prefs,
    bool? allow200Weight,
  }) {
    double sumRounded = 0;
    double count = 0;
    var foundTarget = false;
    for (final s in subjects) {
      final isTarget = s.uniqueHeroTag == simulatedSubject.uniqueHeroTag ||
          s.heroId == simulatedSubject.heroId;
      double? rawAvg;
      if (isTarget) {
        foundTarget = true;
        rawAvg = simulatedSubjectRawAverage;
      } else {
        rawAvg = (allow200Weight != null && s.grades.isNotEmpty
                ? computeWeightedAverage(s.grades, const [], allow200Weight)
                : null) ??
            s.weightedAverage ??
            computeWeightedAverage(s.grades);
      }
      if (rawAvg != null && rawAvg > 0) {
        final rounded = evaluateRoundedSubjectGrade(
          s,
          prefs: prefs,
          allow200Weight: allow200Weight,
          rawAverageOverride: rawAvg,
        );
        sumRounded += rounded;
        count += 1.0;
      }
    }
    if (!foundTarget &&
        simulatedSubjectRawAverage != null &&
        simulatedSubjectRawAverage > 0) {
      final rounded = evaluateRoundedSubjectGrade(
        simulatedSubject,
        prefs: prefs,
        allow200Weight: allow200Weight,
        rawAverageOverride: simulatedSubjectRawAverage,
      );
      sumRounded += rounded;
      count += 1.0;
    }
    if (count <= 0) return null;
    return sumRounded / count;
  }

  /// Analyzes the student's overall scholarship average across subjects:
  /// `Global Average = Sum(Rounded Integer Subject Grades) / Number of Subjects`
  /// and calculates how many 5-ös grades are needed in each subject to push its
  /// raw average across the next rounding threshold (flipping its rounded integer
  /// grade up by +1 and boosting the overall average).
  static List<ScholarshipRecommendation> buildScholarshipRecommendations({
    required List<Grade> allGrades,
    required List<SubjectGradeSummary> subjects,
    required double targetAverage,
    UserProfilePrefs? prefs,
    bool? allow200Weight,
  }) {
    final validSubjects = subjects
        .where(
          (s) => (s.weightedAverage ?? computeWeightedAverage(s.grades)) != null,
        )
        .toList();
    final nSubjects = validSubjects.length;
    if (nSubjects == 0 || targetAverage > 5.0) {
      return const [];
    }

    final use200 = allow200Weight ?? prefs?.calcAllow200Weight ?? false;
    final weight = use200 ? 200 : 100;
    // Respect the 100% vs 200% weight toggle when explicit or configured:
    final effectiveAllow200 =
        (allow200Weight != null || prefs != null) ? use200 : null;

    final currentGlobalAvg = computeOverallSubjectAverage(
          validSubjects,
          prefs: prefs,
          allow200Weight: effectiveAllow200,
        ) ??
        0.0;
    if (currentGlobalAvg >= targetAverage - 1e-9) {
      return const [];
    }

    final gap = targetAverage - currentGlobalAvg;

    String nameOf(SubjectGradeSummary s) => prefs != null
        ? prefs.resolveSubjectName(s.subjectName, s.subjectUid)
        : s.subjectName;

    GradeRoundingConfig roundingOf(SubjectGradeSummary s) => prefs != null
        ? prefs.roundingForSubject(s.heroId, s.subjectName)
        : const GradeRoundingConfig();

    double rawAvgOf(SubjectGradeSummary s) =>
        (effectiveAllow200 != null && s.grades.isNotEmpty
            ? computeWeightedAverage(s.grades, const [], effectiveAllow200)
            : null) ??
        s.weightedAverage ??
        computeWeightedAverage(s.grades) ??
        0.0;

    double simSubjAvg(SubjectGradeSummary s, int k) {
      return computeWeightedAverage(
            s.grades,
            List<GhostGrade>.filled(
              k,
              GhostGrade(value: 5, weightPercentage: weight),
            ),
            effectiveAllow200,
          ) ??
          5.0;
    }

    final candidates = <({
      SubjectGradeSummary subj,
      double oldAvg,
      int oldRounded,
      int newRounded,
      int count,
      double newAvg,
      double totalBoost,
      double distanceToThreshold,
    })>[];

    for (final subj in validSubjects) {
      final rounding = roundingOf(subj);
      final oldAvg = rawAvgOf(subj);
      final oldRounded = rounding.evaluateRoundedGrade(oldAvg);
      if (oldRounded >= 5) continue;

      final nextRounded = oldRounded + 1;
      final nextThreshold = rounding.thresholdForGrade(nextRounded);

      final neededCount = calculateNeededGradesCount(
        currentGrades: subj.grades,
        ghostGrades: const [],
        targetThreshold: nextThreshold,
        gradeValue: 5,
        weightPercentage: weight,
        allow200Weight: effectiveAllow200,
      );
      if (neededCount == null || neededCount <= 0) continue;

      int chosenCount = neededCount;
      double newAvg = simSubjAvg(subj, chosenCount);
      int newRounded = rounding.evaluateRoundedGrade(newAvg);
      if (newRounded <= oldRounded) {
        newRounded = nextRounded;
      }
      double totalBoost = (newRounded - oldRounded) / nSubjects;

      // If flipping by +1 doesn't reach targetAverage alone and the subject can
      // be pushed to an even higher rounded integer grade within <= 4 grades,
      // check if a multi-grade jump reaches the target.
      if (totalBoost < gap - 1e-9 && newRounded < 5) {
        final higherTargetGrade = (oldRounded + 2).clamp(2, 5);
        final higherThreshold = rounding.thresholdForGrade(higherTargetGrade);
        final neededHigher = calculateNeededGradesCount(
          currentGrades: subj.grades,
          ghostGrades: const [],
          targetThreshold: higherThreshold,
          gradeValue: 5,
          weightPercentage: weight,
          allow200Weight: effectiveAllow200,
        );
        if (neededHigher != null && neededHigher > 0 && neededHigher <= 4) {
          final avgH = simSubjAvg(subj, neededHigher);
          final roundH = rounding.evaluateRoundedGrade(avgH);
          final boostH = (roundH - oldRounded) / nSubjects;
          if (boostH >= gap - 1e-9) {
            chosenCount = neededHigher;
            newAvg = avgH;
            newRounded = roundH;
            totalBoost = boostH;
          }
        }
      }

      candidates.add((
        subj: subj,
        oldAvg: oldAvg,
        oldRounded: oldRounded,
        newRounded: newRounded,
        count: chosenCount,
        newAvg: newAvg,
        totalBoost: totalBoost,
        distanceToThreshold: (nextThreshold - oldAvg).clamp(0.0, 5.0),
      ));
    }

    // Order dynamically by easiest effort: fewest 5-ös grades needed to flip
    // the rounded subject grade first, then highest global boost, then closest
    // to the next rounding threshold!
    candidates.sort((a, b) {
      final countCmp = a.count.compareTo(b.count);
      if (countCmp != 0) return countCmp;
      final boostCmp = b.totalBoost.compareTo(a.totalBoost);
      if (boostCmp != 0) return boostCmp;
      return a.distanceToThreshold.compareTo(b.distanceToThreshold);
    });

    final recs = <ScholarshipRecommendation>[];
    for (final c in candidates.take(5)) {
      final displayName = nameOf(c.subj);
      final projGlobal = currentGlobalAvg + c.totalBoost;
      final weightLabel = weight == 100 ? '' : '$weight%-os ';
      final reachesTarget = projGlobal >= targetAverage - 1e-9;
      final explanation =
          '$displayName: Szerezz ${c.count} db ${weightLabel}5-öst '
          '(${c.oldAvg.toStringAsFixed(2)} -> ${c.newAvg.toStringAsFixed(2)}, '
          'kerekítve: ${c.oldRounded} -> ${c.newRounded}), '
          'ami +${c.totalBoost.toStringAsFixed(2)}-vel dobja meg a teljes átlagodat'
          '${reachesTarget ? " (eléri a kívánt ${targetAverage.toStringAsFixed(2)}-t)!" : "!"}';

      recs.add(
        ScholarshipRecommendation(
          subjectName: displayName,
          subjectOldAverage: c.oldAvg,
          subjectNewAverage: c.newAvg,
          globalBoost: c.totalBoost,
          recommendedGrade: 5,
          recommendedWeight: weight,
          countNeeded: c.count,
          steps: [
            ScholarshipStep(
              subjectName: displayName,
              isProfessional: weight >= 200,
              grade: 5,
              weight: weight,
              count: c.count,
            ),
          ],
          pointsNeeded: gap,
          resultingOverallAverage: projGlobal,
          explanation: explanation,
        ),
      );
    }

    return recs;
  }

  /// Groups all student grades by subject and sorts them according to [sortMode].
  static List<SubjectGradeSummary> groupBySubject(
    List<Grade> allGrades, {
    SubjectSortMode sortMode = SubjectSortMode.alphabetical,
    UserProfilePrefs? prefs,
  }) {
    final map = <String, List<Grade>>{};
    for (final g in allGrades) {
      final key = g.subject.uid.isNotEmpty ? g.subject.uid : g.subject.name;
      map.putIfAbsent(key, () => <Grade>[]).add(g);
    }

    final summaries = <SubjectGradeSummary>[];
    for (final entry in map.entries) {
      final list = List<Grade>.from(entry.value)
        ..sort((a, b) {
          final cmp = b.recordedAt.compareTo(a.recordedAt);
          return cmp != 0 ? cmp : b.recordDate.compareTo(a.recordDate);
        });
      final first = list.first;
      summaries.add(
        SubjectGradeSummary(
          subjectUid: first.subject.uid,
          subjectName: first.subject.name,
          categoryDescription: first.subject.category.description,
          grades: list,
          weightedAverage: computeWeightedAverage(
            list,
            const [],
            prefs?.calcAllow200Weight,
          ),
          latestGrade: first,
        ),
      );
    }

    summaries.sort((a, b) {
      final nameA = (prefs != null
              ? prefs.resolveSubjectName(a.subjectName, a.subjectUid)
              : a.subjectName)
          .toLowerCase();
      final nameB = (prefs != null
              ? prefs.resolveSubjectName(b.subjectName, b.subjectUid)
              : b.subjectName)
          .toLowerCase();

      switch (sortMode) {
        case SubjectSortMode.averageAsc:
          final avgA = a.weightedAverage ?? 99.0;
          final avgB = b.weightedAverage ?? 99.0;
          final cmp = avgA.compareTo(avgB);
          return cmp != 0 ? cmp : nameA.compareTo(nameB);
        case SubjectSortMode.averageDesc:
          final avgA = a.weightedAverage ?? -1.0;
          final avgB = b.weightedAverage ?? -1.0;
          final cmp = avgB.compareTo(avgA);
          return cmp != 0 ? cmp : nameA.compareTo(nameB);
        case SubjectSortMode.alphabetical:
          return nameA.compareTo(nameB);
      }
    });
    return summaries;
  }

  /// Stable key mapping a [Grade] to its [GradeImpactDelta].
  static String gradeImpactKey(Grade g) {
    final trimmedUid = g.uid.trim();
    if (trimmedUid.isNotEmpty) return trimmedUid;
    return '${g.subject.uid}|${g.recordedAt.millisecondsSinceEpoch}|'
        '${g.recordDate.millisecondsSinceEpoch}|${g.sortIndex}|'
        '${g.numericValue}|${g.strValue}|${g.weightPercentage}|${g.topic}';
  }

  /// Computes chronological weighted-average impact per grade within each subject.
  static Map<String, GradeImpactDelta> computeChronologicalGradeImpacts(
    Iterable<Grade> allGrades, {
    bool? allow200Weight,
  }) {
    final bySubject = <String, List<Grade>>{};
    for (final g in allGrades) {
      final key = g.subject.uid.trim().isNotEmpty
          ? g.subject.uid.trim()
          : g.subject.name.trim();
      bySubject.putIfAbsent(key, () => <Grade>[]).add(g);
    }

    int compareChronological(Grade a, Grade b) {
      final byRecorded = a.recordedAt.compareTo(b.recordedAt);
      if (byRecorded != 0) return byRecorded;
      final byRecordDate = a.recordDate.compareTo(b.recordDate);
      if (byRecordDate != 0) return byRecordDate;
      final bySortIndex = a.sortIndex.compareTo(b.sortIndex);
      if (bySortIndex != 0) return bySortIndex;
      return a.uid.compareTo(b.uid);
    }

    final result = <String, GradeImpactDelta>{};
    for (final subjectGrades in bySubject.values) {
      final ordered = List<Grade>.from(subjectGrades)..sort(compareChronological);
      double weightedSum = 0.0;
      double totalWeight = 0.0;

      for (final g in ordered) {
        final rawWeight =
            (g.weightPercentage != null && g.weightPercentage! > 0)
                ? g.weightPercentage!
                : 100;
        double effectiveWeight = rawWeight.toDouble();
        if (allow200Weight == false && effectiveWeight > 100.0) {
          effectiveWeight = 100.0;
        }

        final val = g.numericValue;
        final isValidNumeric = val != null && val >= 1 && val <= 5;
        final key = gradeImpactKey(g);

        if (!isValidNumeric) {
          final currentAvg = totalWeight > 0 ? weightedSum / totalWeight : null;
          result[key] = GradeImpactDelta(
            delta: null,
            isFirstNumericGrade: false,
            averageBefore: currentAvg,
            averageAfter: currentAvg,
            weightPercentage: rawWeight,
          );
          continue;
        }

        if (totalWeight <= 0) {
          weightedSum += val * effectiveWeight;
          totalWeight += effectiveWeight;
          result[key] = GradeImpactDelta(
            delta: 0.0,
            isFirstNumericGrade: true,
            averageBefore: null,
            averageAfter: val.toDouble(),
            weightPercentage: rawWeight,
          );
        } else {
          final avgBefore = weightedSum / totalWeight;
          weightedSum += val * effectiveWeight;
          totalWeight += effectiveWeight;
          final avgAfter = weightedSum / totalWeight;
          result[key] = GradeImpactDelta(
            delta: avgAfter - avgBefore,
            isFirstNumericGrade: false,
            averageBefore: avgBefore,
            averageAfter: avgAfter,
            weightPercentage: rawWeight,
          );
        }
      }
    }
    return result;
  }
}

/// "Jegyek" tab: displays cumulative weighted average (tappable for Breakdown &
/// Vocational Scholarship Optimizer Modal), Overall Átlagszámoló,
/// sorting controls (A-Z, Average Ascending, Average Descending), standing grade
/// badges, and opens [SubjectGradesDetailScreen].
class GradesScreen extends StatefulWidget {
  final List<Grade> allGrades;
  final List<Omission> omissions;
  final Map<String, double> classAveragesBySubject;
  final String? accountKey;
  final UserProfilePrefs prefs;
  final ValueChanged<UserProfilePrefs> onPrefsChanged;
  final Future<void> Function() onRefresh;
  final bool isActiveTab;
  final int entranceEpoch;

  const GradesScreen({
    super.key,
    required this.allGrades,
    this.omissions = const <Omission>[],
    this.classAveragesBySubject = const <String, double>{},
    this.accountKey,
    required this.prefs,
    required this.onPrefsChanged,
    required this.onRefresh,
    this.isActiveTab = true,
    this.entranceEpoch = 0,
  });

  @override
  State<GradesScreen> createState() => _GradesScreenState();
}

class _GradesScreenState extends State<GradesScreen>
    with AutomaticKeepAliveClientMixin, SingleTickerProviderStateMixin {
  @override
  bool get wantKeepAlive => true;

  final List<GhostGrade> _overallGhostGrades = [];
  bool _showSimulatorPanel = false;
  int _selectedGhostWeight = 100;
  String? _selectedGhostSubjectKey;
  late SubjectSortMode _sortMode;
  bool _userChangedSort = false;

  late final AnimationController _sortReflowCtrl;
  late final CurvedAnimation _sortReflowCurve;
  final GlobalKey _sortListHeaderKey = GlobalKey();
  final Map<String, GlobalKey> _subjectTileKeys = {};
  Map<String, double> _sortDeltaYs = const {};
  List<SubjectGradeSummary> _lastRenderedSubjects = const [];
  List<Grade>? _cachedGradesRef;
  int _cachedGradesLen = -1;
  SubjectSortMode? _cachedSortMode;
  UserProfilePrefs? _cachedSubjectsPrefs;
  List<SubjectGradeSummary> _cachedSubjects = const [];
  double? _cachedBaseOverallAvg;
  int _cachedNumericGradeCount = 0;

  /// Entrance animations run once when the screen is first shown with data;
  /// lazily built list tiles never re-animate while scrolling.
  bool _initialEntrancePlayed = false;
  bool _entranceActive = false;
  bool _isRefreshing = false;
  String? _selectedSubjectHeroId;

  @override
  void initState() {
    super.initState();
    final rawSortMode = widget.prefs.extras[kGradesSelectedSortModeKey];
    _sortMode = SubjectSortMode.fromStorageKey(
      rawSortMode is String ? rawSortMode : null,
    );
    _sortReflowCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 260),
      value: 1.0,
    );
    _sortReflowCurve = CurvedAnimation(
      parent: _sortReflowCtrl,
      curve: Curves.easeOutCubic,
    );
    unawaited(_restorePersistedSortMode());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(
        AppProvidersScope.maybeOf(context)
            ?.settings
            .ingestGrades(widget.allGrades),
      );
    });
    if (widget.isActiveTab) {
      _armInitialEntrance();
    }
  }

  @override
  void dispose() {
    _sortReflowCurve.dispose();
    _sortReflowCtrl.dispose();
    super.dispose();
  }

  Future<void> _restorePersistedSortMode() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedKey = prefs.getString(kGradesSelectedSortModeKey);
      if (!mounted || _userChangedSort || savedKey == null) return;
      final restored = SubjectSortMode.fromStorageKey(savedKey);
      if (restored != _sortMode) {
        setState(() => _sortMode = restored);
      }
    } catch (_) {
      // Keep initial fallback if SharedPreferences is unavailable.
    }
  }

  Map<String, double> _computeSortReflowDeltas(SubjectSortMode nextMode) {
    final oldList = _lastRenderedSubjects.isNotEmpty
        ? _lastRenderedSubjects
        : SubjectGradeSummary.groupBySubject(
            widget.allGrades,
            sortMode: _sortMode,
            prefs: widget.prefs,
          );
    final nextList = SubjectGradeSummary.groupBySubject(
      widget.allGrades,
      sortMode: nextMode,
      prefs: widget.prefs,
    );
    if (oldList.isEmpty || nextList.isEmpty) return const {};

    final oldTops = <String, double>{};
    final tileHeights = <String, double>{};
    double totalMeasuredHeight = 0.0;
    int measuredCount = 0;
    int? firstMeasuredIdx;
    double? firstMeasuredTop;

    for (int i = 0; i < oldList.length; i++) {
      final heroId = oldList[i].heroId;
      final box =
          _subjectTileKeys[heroId]?.currentContext?.findRenderObject()
              as RenderBox?;
      if (box != null && box.hasSize) {
        final top = box.localToGlobal(Offset.zero).dy;
        oldTops[heroId] = top;
        tileHeights[heroId] = box.size.height;
        totalMeasuredHeight += box.size.height;
        measuredCount++;
        firstMeasuredIdx ??= i;
        firstMeasuredTop ??= top;
      }
    }

    final fallbackHeight =
        measuredCount > 0 ? (totalMeasuredHeight / measuredCount) : 92.0;
    final headerBox =
        _sortListHeaderKey.currentContext?.findRenderObject() as RenderBox?;
    final double originY;
    if (headerBox != null && headerBox.hasSize) {
      originY = headerBox.localToGlobal(Offset(0, headerBox.size.height)).dy;
    } else if (firstMeasuredTop != null && firstMeasuredIdx != null) {
      originY = firstMeasuredTop - (firstMeasuredIdx * fallbackHeight);
    } else {
      originY = 0.0;
    }

    final oldIndexByHero = <String, int>{
      for (int i = 0; i < oldList.length; i++) oldList[i].heroId: i,
    };
    final deltas = <String, double>{};
    double cursorY = originY;
    for (int i = 0; i < nextList.length; i++) {
      final heroId = nextList[i].heroId;
      final h = tileHeights[heroId] ?? fallbackHeight;
      final oldIdx = oldIndexByHero[heroId] ?? i;
      final oldY = oldTops[heroId] ?? (originY + (oldIdx * fallbackHeight));
      final rawDelta = oldY - cursorY;
      if (rawDelta.abs() > 0.5) {
        deltas[heroId] = rawDelta.clamp(-420.0, 420.0);
      }
      cursorY += h;
    }
    return deltas;
  }

  void _selectSortMode(SubjectSortMode mode) {
    _userChangedSort = true;
    HapticFeedback.selectionClick();
    if (_sortMode != mode) {
      final nextDeltaYs = _computeSortReflowDeltas(mode);
      setState(() {
        _sortMode = mode;
        _sortDeltaYs = nextDeltaYs;
      });
      if (nextDeltaYs.isNotEmpty) {
        _sortReflowCtrl.forward(from: 0.0);
      }
    }
    unawaited(_persistSortMode(mode));
    widget.onPrefsChanged(
      widget.prefs.withExtra(kGradesSelectedSortModeKey, mode.name),
    );
  }

  Future<void> _persistSortMode(SubjectSortMode mode) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(kGradesSelectedSortModeKey, mode.name);
    } catch (_) {
      // Ignore storage failures so UI responsiveness stays immediate.
    }
  }

  @override
  void didUpdateWidget(covariant GradesScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldKey = oldWidget.prefs.extras[kGradesSelectedSortModeKey];
    final newKey = widget.prefs.extras[kGradesSelectedSortModeKey];
    if (!_userChangedSort && newKey != oldKey && newKey is String) {
      _sortMode = SubjectSortMode.fromStorageKey(newKey);
    }
    if (widget.isActiveTab && !_initialEntrancePlayed) {
      _armInitialEntrance();
    }
  }

  void _armInitialEntrance() {
    _initialEntrancePlayed = true;
    _entranceActive = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _entranceActive = false;
    });
  }

  Widget _enter(Widget child, int index, Key key) => child.staggeredEntrance(
        index,
        animationKey: key,
        enabled: _entranceActive,
      );

  double? get _overallClassAverage {
    if (!widget.prefs.showClassAverages ||
        widget.classAveragesBySubject.isEmpty) {
      return null;
    }
    final seen = <String, double>{};
    for (final e in widget.classAveragesBySubject.entries) {
      if (e.key.startsWith('name:')) continue;
      if (e.value > 0 && e.value <= 5.0) {
        seen[e.key] = e.value;
      }
    }
    final vals = seen.isNotEmpty
        ? seen.values
        : widget.classAveragesBySubject.values.where((v) => v > 0 && v <= 5.0);
    if (vals.isEmpty) return null;
    double sum = 0;
    int count = 0;
    for (final v in vals) {
      sum += v;
      count++;
    }
    return count > 0 ? sum / count : null;
  }

  double? _classAverageFor(SubjectGradeSummary summary) {
    if (!widget.prefs.showClassAverages) return null;
    return DashboardData.resolveClassAverageForSubject(
      widget.classAveragesBySubject,
      subjectUid: summary.subjectUid,
      subjectName: summary.subjectName,
    );
  }

  List<GhostGrade> _ghostsForSubject(SubjectGradeSummary summary) {
    if (_overallGhostGrades.isEmpty) return const <GhostGrade>[];
    return _overallGhostGrades
        .where((g) => g.matchesSubject(summary))
        .toList(growable: false);
  }

  void _addOverallGhostGrade(
    int gradeValue, {
    SubjectGradeSummary? targetSubject,
  }) {
    final resolvedSubjectName = targetSubject != null
        ? widget.prefs.resolveSubjectName(
            targetSubject.subjectName,
            targetSubject.subjectUid,
          )
        : null;
    setState(() {
      _overallGhostGrades.add(
        GhostGrade(
          value: gradeValue,
          weightPercentage: _selectedGhostWeight,
          subjectUid: targetSubject?.heroId,
          subjectName: resolvedSubjectName,
        ),
      );
    });
  }

  void _removeOverallGhostGrade(int index) {
    HapticFeedback.lightImpact();
    setState(() {
      _overallGhostGrades.removeAt(index);
    });
  }

  void _clearOverallGhostGrades() {
    HapticFeedback.lightImpact();
    setState(() => _overallGhostGrades.clear());
  }

  void _openScholarshipAndBreakdownModal(
    List<SubjectGradeSummary> subjects,
    double? overallAvg,
  ) {
    HapticFeedback.lightImpact();
    showFloatingGlassSheet<void>(
      context: context,
      prefs: widget.prefs,
      barrierColor: Colors.black54,
      builder: (modalContext) {
        return _ScholarshipAndBreakdownDialog(
          allGrades: widget.allGrades,
          subjects: subjects,
          overallAverage: overallAvg,
          overallClassAverage: _overallClassAverage,
          prefs: widget.prefs,
          onPrefsChanged: widget.onPrefsChanged,
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final bool cacheValid = identical(_cachedGradesRef, widget.allGrades) &&
        _cachedGradesLen == widget.allGrades.length &&
        _cachedSortMode == _sortMode &&
        identical(_cachedSubjectsPrefs, widget.prefs);
    final List<SubjectGradeSummary> subjects;
    final double? baseOverallAvg;
    final int numericGradeCount;
    if (cacheValid) {
      subjects = _cachedSubjects;
      baseOverallAvg = _cachedBaseOverallAvg;
      numericGradeCount = _cachedNumericGradeCount;
    } else {
      subjects = SubjectGradeSummary.groupBySubject(
        widget.allGrades,
        sortMode: _sortMode,
        prefs: widget.prefs,
      );
      baseOverallAvg = SubjectGradeSummary.computeOverallSubjectAverage(
            subjects,
            prefs: widget.prefs,
            allow200Weight: widget.prefs.calcAllow200Weight,
          ) ??
          SubjectGradeSummary.computeWeightedAverage(
            widget.allGrades,
            const [],
            widget.prefs.calcAllow200Weight,
          );
      numericGradeCount =
          widget.allGrades.where((g) => g.numericValue != null).length;
      _cachedGradesRef = widget.allGrades;
      _cachedGradesLen = widget.allGrades.length;
      _cachedSortMode = _sortMode;
      _cachedSubjectsPrefs = widget.prefs;
      _cachedSubjects = subjects;
      _cachedBaseOverallAvg = baseOverallAvg;
      _cachedNumericGradeCount = numericGradeCount;
    }
    _lastRenderedSubjects = subjects;
    final indexByHeroId = <String, int>{
      for (int i = 0; i < subjects.length; i++) subjects[i].heroId: i,
    };

    final simulatedOverallAvg = _overallGhostGrades.isEmpty
        ? baseOverallAvg
        : (SubjectGradeSummary.computeOverallSubjectAverage(
              subjects,
              prefs: widget.prefs,
              allow200Weight: widget.prefs.calcAllow200Weight,
              ghostGrades: _overallGhostGrades,
            ) ??
            SubjectGradeSummary.computeWeightedAverage(
              widget.allGrades,
              _overallGhostGrades,
              widget.prefs.calcAllow200Weight,
            ));
    final min = MinimalistTokens.of(widget.prefs);
    final isLandscape = OledTheme.isLandscapeLayout(context);
    SubjectGradeSummary? selectedSubject;
    if (subjects.isNotEmpty) {
      selectedSubject = subjects.firstWhere(
        (s) => s.heroId == _selectedSubjectHeroId,
        orElse: () => subjects.first,
      );
    }

    final leftRefreshPane = TintaPullToRefresh(
      displacement: 64.0,
      edgeOffset: 8.0,
      notificationPredicate: nestedScrollRefreshNotificationPredicate,
      onRefresh: () async {
        if (_isRefreshing) return;
        if (mounted) {
          setState(() => _isRefreshing = true);
        }
        try {
          AppProvidersScope.maybeOf(context)?.settings.clearAllGradeGlows();
          await widget.onRefresh().timeout(const Duration(seconds: 15));
        } catch (_) {
          // Keep existing grades visible if refresh fails or times out.
        } finally {
          if (mounted) {
            setState(() => _isRefreshing = false);
          }
        }
      },
      child: ElasticOverscrollStretchWrapper(
        child: HorizontalSubTabSwipeDetector(
          key: const ValueKey<String>('grades-subtab-swipe'),
          enabled: (AppProvidersScope.maybeOf(context)?.settings.prefs ??
                  widget.prefs)
              .horizontalSwipeTarget ==
              HorizontalSwipeTarget.subTabs,
          currentIndex: SubjectSortMode.values.indexOf(_sortMode).clamp(
            0,
            SubjectSortMode.values.length - 1,
          ),
          itemCount: SubjectSortMode.values.length,
          onIndexChanged: (idx) => _selectSortMode(SubjectSortMode.values[idx]),
          child: CustomScrollView(
            scrollCacheExtent: const ScrollCacheExtent.pixels(600),
            physics: const BouncingScrollPhysics(
              parent: AlwaysScrollableScrollPhysics(),
            ),
            slivers: [
              SliverPadding(
                padding: EdgeInsets.only(top: min.enabled ? 6 : 12),
                sliver: SliverToBoxAdapter(
                  child: Column(
                    key: _sortListHeaderKey,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _enter(
                        Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: min.horizontalPagePadding,
                          ),
                          child: RepaintBoundary(
                            child: TactileBounce(
                              pressedScale: 0.98,
                              onTap: () => _openScholarshipAndBreakdownModal(
                                subjects,
                                _overallGhostGrades.isNotEmpty
                                    ? simulatedOverallAvg
                                    : baseOverallAvg,
                              ),
                              child: _buildCumulativeAverageCard(
                                theme,
                                scheme,
                                baseAverage: baseOverallAvg,
                                simulatedAverage: simulatedOverallAvg,
                                subjectCount: subjects.length,
                                gradeCount: numericGradeCount,
                              ),
                            ),
                          ),
                        ),
                        0,
                        const ValueKey('grades-top'),
                      ),
                      Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: min.horizontalPagePadding,
                        ),
                        child: SmoothDynamicReveal(
                          visible: _showSimulatorPanel ||
                              _overallGhostGrades.isNotEmpty,
                          duration: const Duration(milliseconds: 240),
                          child: Padding(
                            padding: EdgeInsets.only(
                              top: min.enabled ? 8 : 14,
                            ),
                                child: _buildOverallGhostSimulatorCard(
                                  theme,
                                  scheme,
                                  subjects: subjects,
                                  baseAverage: baseOverallAvg,
                                  simulatedAverage: simulatedOverallAvg,
                                ),
                          ),
                        ),
                      ),
                      SizedBox(height: min.enabled ? 10 : 20),
                      Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: min.horizontalPagePadding,
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.star_rounded,
                              size: min.enabled ? 15 : 20,
                              color: scheme.primary,
                            ),
                            SizedBox(width: min.enabled ? 6 : 8),
                            Expanded(
                              child: Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      uwuLabel(
                                        'Tantárgyak',
                                        enabled: widget.prefs.uwuModeEnabled,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: (min.enabled
                                              ? theme.textTheme.labelLarge
                                              : theme.textTheme.titleMedium)
                                          ?.copyWith(
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    '(${subjects.length})',
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      fontSize: min.enabled ? 11 : 12.5,
                                      fontWeight: FontWeight.w700,
                                      color: scheme.onSurface
                                          .withValues(alpha: 0.54),
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            _buildAverageCalculatorButton(theme, scheme, min),
                          ],
                        ),
                      ),
                      SizedBox(height: min.enabled ? 6 : 10),
                      _buildSortBar(theme, scheme),
                      SizedBox(height: min.enabled ? 6 : 12),
                    ],
                  ),
                ),
              ),
              if (subjects.isEmpty)
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(
                    min.horizontalPagePadding,
                    0,
                    min.horizontalPagePadding,
                    isLandscape ? 24 : 160,
                  ),
                  sliver: SliverToBoxAdapter(
                    child: _buildEmptyCard(theme, scheme),
                  ),
                )
              else
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(
                    min.horizontalPagePadding,
                    0,
                    min.horizontalPagePadding,
                    isLandscape ? 24 : 160,
                  ),
                  sliver: SliverList(
                    delegate: SliverChildBuilderDelegate(
                      (context, idx) {
                        final subj = subjects[idx];
                        final tileKey = _subjectTileKeys.putIfAbsent(
                          subj.heroId,
                          () => GlobalKey(),
                        );
                        final startDeltaY = _sortDeltaYs[subj.heroId] ?? 0.0;
                        final isSelected = isLandscape &&
                            selectedSubject?.heroId == subj.heroId;
                        final tileWidget = _enter(
                          _buildSubjectTile(
                            context,
                            theme,
                            scheme,
                            subj,
                            subjects,
                            isSelected: isSelected,
                            enableHero: !isLandscape,
                            onSelect: isLandscape
                                ? () => setState(
                                      () =>
                                          _selectedSubjectHeroId = subj.heroId,
                                    )
                                : null,
                          ),
                          idx < 7 ? idx + 1 : 7,
                          ValueKey('subj-enter-${subj.heroId}'),
                        );

                        return RepaintBoundary(
                          key: ValueKey<String>('subj-${subj.heroId}'),
                          child: AnimatedBuilder(
                            animation: _sortReflowCurve,
                            child: KeyedSubtree(
                              key: tileKey,
                              child: tileWidget,
                            ),
                            builder: (context, child) {
                              final t = _sortReflowCurve.value.clamp(0.0, 1.0);
                              final dy = startDeltaY * (1.0 - t);
                              final moving = startDeltaY.abs() > 1.0 && t < 1.0;
                              final opacity = moving ? (0.85 + (0.15 * t)) : 1.0;
                              final shifted = dy.abs() > 0.01
                                  ? Transform.translate(
                                      offset: Offset(0.0, dy),
                                      child: child,
                                    )
                                  : child!;
                              return opacity < 0.999
                                  ? Opacity(opacity: opacity, child: shifted)
                                  : shifted;
                            },
                          ),
                        );
                      },
                      childCount: subjects.length,
                      findChildIndexCallback: (Key key) {
                        if (key is ValueKey<String>) {
                          const prefix = 'subj-';
                          if (key.value.startsWith(prefix)) {
                            return indexByHeroId[
                                key.value.substring(prefix.length)];
                          }
                        }
                        return null;
                      },
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: ClipRect(
        child: isLandscape
            ? Row(
                key: const ValueKey<String>('grades-landscape-split'),
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(flex: 4, child: leftRefreshPane),
                  Container(
                    width: 1.0,
                    color: OledTheme.groupedDivider(theme.brightness),
                  ),
                  Expanded(
                    flex: 6,
                    child: RepaintBoundary(
                      key: const ValueKey<String>('grades-landscape-right-pane'),
                      child: selectedSubject == null
                          ? Padding(
                              padding: const EdgeInsets.all(24),
                              child: Center(
                                child: _buildEmptyCard(theme, scheme),
                              ),
                            )
                          : SubjectGradesDetailScreen(
                              key: ValueKey<String>(
                                'embedded-subject-${selectedSubject.heroId}',
                              ),
                              summary: selectedSubject,
                              allSubjects: subjects,
                              classAverage: _classAverageFor(selectedSubject),
                              initialGhostGrades:
                                  _ghostsForSubject(selectedSubject),
                              accountKey: widget.accountKey,
                              prefs: widget.prefs,
                              onPrefsChanged: widget.onPrefsChanged,
                              embeddedInLandscape: true,
                            ),
                    ),
                  ),
                ],
              )
            : leftRefreshPane,
      ),
    );
  }

  Widget _buildAverageCalculatorButton(
    ThemeData theme,
    ColorScheme scheme,
    MinimalistTokens min,
  ) {
    final isDark = theme.brightness == Brightness.dark;
    final isActive = _showSimulatorPanel || _overallGhostGrades.isNotEmpty;
    final labelText = uwuLabel(
      _overallGhostGrades.isNotEmpty
          ? 'Átlagszámoló (${_overallGhostGrades.length})'
          : 'Átlagszámoló',
      enabled: widget.prefs.uwuModeEnabled,
    );
    final iconData = _showSimulatorPanel
        ? Icons.expand_less_rounded
        : Icons.auto_fix_high_rounded;
    final tooltipMessage = uwuLabel(
      'Átlagszámoló',
      enabled: widget.prefs.uwuModeEnabled,
    );
    void toggleSimulator() {
      HapticFeedback.selectionClick();
      setState(() => _showSimulatorPanel = !_showSimulatorPanel);
    }

    if (isIOSPlatform) {
      return Tooltip(
        message: tooltipMessage,
        child: NativeIosGlassButton(
          key: const ValueKey<String>('grades-average-calculator-btn'),
          onTap: toggleSimulator,
          title: labelText,
          icon: iconData,
          sfSymbol: _showSimulatorPanel ? 'chevron.up' : 'wand.and.stars',
          shape: NativeIosGlassButtonShape.capsule,
          height: min.enabled ? 30.0 : 34.0,
          fontSize: min.enabled ? 11.5 : 12.5,
          iconSize: min.enabled ? 14.0 : 15.0,
          tintColor: scheme.primary,
          foregroundColor: isDark ? Colors.white : scheme.primary,
        ),
      );
    }

    final accentFg = OledTheme.semanticForeground(
      scheme.primary,
      theme.brightness,
    );
    final pillContent = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          iconData,
          size: min.enabled ? 14.0 : 15.5,
          color: accentFg,
        ),
        const SizedBox(width: 5),
        Text(
          labelText,
          maxLines: 1,
          softWrap: false,
          style: TextStyle(
            fontSize: min.enabled ? 11.5 : 12.5,
            fontWeight: FontWeight.w700,
            color: accentFg,
            letterSpacing: -0.1,
          ),
        ),
      ],
    );

    final fallbackPill = TactileBounce(
      pressedScale: 0.96,
      onTap: toggleSimulator,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        padding: EdgeInsets.symmetric(
          horizontal: min.enabled ? 10.0 : 12.0,
          vertical: min.enabled ? 5.0 : 6.5,
        ),
        decoration: BoxDecoration(
          color: isActive
              ? scheme.primary.withValues(alpha: isDark ? 0.24 : 0.16)
              : scheme.primaryContainer.withValues(alpha: isDark ? 0.42 : 0.68),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: scheme.primary.withValues(
              alpha: isActive ? 0.55 : (isDark ? 0.28 : 0.22),
            ),
            width: 1.0,
          ),
        ),
        child: pillContent,
      ),
    );

    if (TintaLiquidGlassManager.isRealGlassActive(widget.prefs)) {
      return Tooltip(
        message: tooltipMessage,
        child: RealGlassActionButton(
          key: const ValueKey<String>('grades-average-calculator-btn'),
          prefs: widget.prefs,
          borderRadius: 999,
          tintColor: scheme.primary,
          padding: EdgeInsets.symmetric(
            horizontal: min.enabled ? 10.0 : 12.0,
            vertical: min.enabled ? 5.0 : 6.5,
          ),
          onTap: toggleSimulator,
          fallback: fallbackPill,
          child: pillContent,
        ),
      );
    }

    return Tooltip(
      message: tooltipMessage,
      child: KeyedSubtree(
        key: const ValueKey<String>('grades-average-calculator-btn'),
        child: fallbackPill,
      ),
    );
  }

  Widget _buildSortBar(ThemeData theme, ColorScheme scheme) {
    final selectedIdx = SubjectSortMode.values.indexOf(_sortMode);
    final effectivePrefs =
        AppProvidersScope.maybeOf(context)?.settings.prefs ?? widget.prefs;
    final min = MinimalistTokens.of(effectivePrefs);
    return SizedBox(
      width: double.infinity,
      child: LiquidBubbleTabBar(
        height: isIOSPlatform ? 44.0 : (min.enabled ? 31 : 40),
        fontSize: isIOSPlatform ? 13.0 : (min.enabled ? 10.5 : 12),
        padding: EdgeInsets.symmetric(
          horizontal: min.horizontalPagePadding,
        ),
        itemPadding: isIOSPlatform
            ? const EdgeInsets.symmetric(horizontal: 5, vertical: 6.0)
            : (min.enabled
                ? const EdgeInsets.symmetric(horizontal: 4, vertical: 3)
                : const EdgeInsets.symmetric(horizontal: 5, vertical: 5)),
        equalFlex: true,
        liquidGlassEnabled: effectivePrefs.liquidGlassEnabled,
        realGlassStyle: RealGlassBarStyle.borderlessLens,
        realGlassSegmentHorizontalPadding: 8.0,
        selectedIndex: selectedIdx < 0 ? 0 : selectedIdx,
        items: [
          for (final mode in SubjectSortMode.values)
            LiquidBubbleTabItem(
              label: uwuLabel(
                mode.label,
                enabled: effectivePrefs.uwuModeEnabled,
              ),
              icon: isIOSPlatform ? null : mode.icon,
            ),
        ],
        onSelected: (idx) => _selectSortMode(SubjectSortMode.values[idx]),
      ),
    );
  }

  Widget _buildCumulativeAverageCard(
    ThemeData theme,
    ColorScheme scheme, {
    required double? baseAverage,
    required double? simulatedAverage,
    required int subjectCount,
    required int gradeCount,
  }) {
    final min = MinimalistTokens.of(widget.prefs);
    final activeAvg =
        _overallGhostGrades.isNotEmpty ? simulatedAverage : baseAverage;
    final avgColor = activeAvg != null
        ? OledTheme.averageColor(activeAvg, widget.prefs)
        : scheme.primary;

    final delta = (baseAverage != null &&
            simulatedAverage != null &&
            _overallGhostGrades.isNotEmpty)
        ? (simulatedAverage - baseAverage)
        : null;

    final avgFg = OledTheme.semanticForeground(avgColor, theme.brightness);
    final avgTextStyle = TextStyle(
      fontSize: min.enabled ? 28.0 : 31.0,
      fontWeight: FontWeight.w700,
      color: avgFg,
      height: 1.0,
      letterSpacing: -0.6,
      fontFeatures: const [FontFeature.tabularFigures()],
    );

    return SoftGlassCard(
      prefs: widget.prefs,
      padding: min.enabled
          ? const EdgeInsets.symmetric(horizontal: 14, vertical: 12)
          : const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
      borderRadius: min.enabled ? min.largeRadius : OledTheme.cardRadius,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  uwuLabel(
                    _overallGhostGrades.isNotEmpty
                        ? 'Szimulált összesített átlag'
                        : 'Összesített átlag',
                    enabled: widget.prefs.uwuModeEnabled,
                  ),
                  style: (min.enabled
                          ? theme.textTheme.labelLarge
                          : theme.textTheme.titleMedium)
                      ?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: scheme.onSurface,
                  ),
                ),
                if (delta != null) ...[
                  SizedBox(height: min.enabled ? 4 : 6),
                  Container(
                    padding: EdgeInsets.symmetric(
                      horizontal: min.enabled ? 7 : 10,
                      vertical: min.enabled ? 1.5 : 3,
                    ),
                    decoration: BoxDecoration(
                      color: delta >= 0
                          ? Colors.green.withValues(alpha: 0.2)
                          : Colors.redAccent.withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(
                        min.enabled ? 6 : 22,
                      ),
                    ),
                    child: AnimatedNumberText(
                      value: delta,
                      fractionDigits: 2,
                      prefix: delta >= 0 ? '+' : '',
                      suffix: uwuLabel(
                        ' (alap: ${baseAverage!.toStringAsFixed(2)})',
                        enabled: widget.prefs.uwuModeEnabled,
                      ),
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontSize: min.enabled ? 10.5 : null,
                        color:
                            delta >= 0 ? Colors.greenAccent : Colors.redAccent,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
                SizedBox(height: min.enabled ? 3 : 5),
                Text(
                  uwu(
                    widget.prefs.scholarshipCalculatorEnabled
                        ? (min.enabled
                            ? '$gradeCount jegy • $subjectCount tárgy • Ösztöndíj ›'
                            : '$gradeCount db érdemjegy • $subjectCount tantárgy • Koppints az ösztöndíj kalkulátorért!')
                        : (min.enabled
                            ? '$gradeCount jegy • $subjectCount tárgy • Összesítő ›'
                            : '$gradeCount db érdemjegy • $subjectCount tantárgy • Koppints a jegyösszesítőért!'),
                    enabled: widget.prefs.uwuModeEnabled,
                  ),
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontSize: min.enabled ? 11 : null,
                    color: scheme.onSurface.withValues(alpha: 0.65),
                  ),
                ),
                if (_overallClassAverage != null) ...[
                  SizedBox(height: min.enabled ? 4 : 6),
                  Container(
                    key: const ValueKey<String>('overall-class-average-badge'),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: (theme.brightness == Brightness.dark
                              ? const Color(0xFF38BDF8)
                              : const Color(0xFF0284C7))
                          .withValues(
                        alpha: theme.brightness == Brightness.dark ? 0.16 : 0.11,
                      ),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: (theme.brightness == Brightness.dark
                                ? const Color(0xFF38BDF8)
                                : const Color(0xFF0284C7))
                            .withValues(alpha: 0.34),
                      ),
                    ),
                    child: Text(
                      uwuLabel(
                        'Osztályátlag: ${_overallClassAverage!.toStringAsFixed(2)}',
                        enabled: widget.prefs.uwuModeEnabled,
                      ),
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: theme.brightness == Brightness.dark
                            ? const Color(0xFF38BDF8)
                            : const Color(0xFF0284C7),
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 16),
          activeAvg != null
              ? AnimatedNumberText(
                  value: activeAvg,
                  fractionDigits: 2,
                  style: avgTextStyle,
                )
              : Text('-', style: avgTextStyle),
        ],
      ),
    );
  }

  Widget _buildOverallGhostSimulatorCard(
    ThemeData theme,
    ColorScheme scheme, {
    required List<SubjectGradeSummary> subjects,
    required double? baseAverage,
    required double? simulatedAverage,
  }) {
    SubjectGradeSummary? activeSubjectTarget;
    if (_selectedGhostSubjectKey != null) {
      for (final s in subjects) {
        if (s.heroId == _selectedGhostSubjectKey) {
          activeSubjectTarget = s;
          break;
        }
      }
    }

    final affectedSubjects = <({
      SubjectGradeSummary summary,
      String displayName,
      double? oldAvg,
      double? newAvg,
      int ghostCount,
    })>[];
    if (_overallGhostGrades.isNotEmpty) {
      for (final s in subjects) {
        final sGhosts = _ghostsForSubject(s);
        if (sGhosts.isEmpty) continue;
        final oldAvg = SubjectGradeSummary.computeWeightedAverage(
          s.grades,
          const [],
          widget.prefs.calcAllow200Weight,
        );
        final newAvg = SubjectGradeSummary.computeWeightedAverage(
          s.grades,
          sGhosts,
          widget.prefs.calcAllow200Weight,
        );
        affectedSubjects.add((
          summary: s,
          displayName: widget.prefs.resolveSubjectName(
            s.subjectName,
            s.subjectUid,
          ),
          oldAvg: oldAvg,
          newAvg: newAvg,
          ghostCount: sGhosts.length,
        ));
      }
    }

    return SoftGlassCard(
      prefs: widget.prefs,
      padding: const EdgeInsets.symmetric(vertical: 18),
      borderRadius: OledTheme.largeRadius,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.auto_fix_high_rounded,
                      size: 20,
                      color: scheme.primary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        uwuLabel(
                          'Átlagszámoló (Több tantárgyas)',
                          enabled: widget.prefs.uwuModeEnabled,
                        ),
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    if (_overallGhostGrades.isNotEmpty)
                      RealGlassActionButton(
                        prefs: widget.prefs,
                        onTap: _clearOverallGhostGrades,
                        borderRadius: 999,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        tintColor: scheme.primary.withValues(alpha: 0.16),
                        fallback: TextButton.icon(
                          onPressed: _clearOverallGhostGrades,
                          icon: const Icon(Icons.restart_alt_rounded, size: 16),
                          label: Text(
                            uwuLabel(
                              'Törlés',
                              enabled: widget.prefs.uwuModeEnabled,
                            ),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.restart_alt_rounded,
                              size: 16,
                              color: scheme.primary,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              uwuLabel(
                                'Törlés',
                                enabled: widget.prefs.uwuModeEnabled,
                              ),
                              style: TextStyle(
                                color: scheme.primary,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  uwu(
                    'Válassz tantárgyat és súlyozást, majd adj hozzá tervezett jegyeket (1-5) egyszerre több tárgyhoz:',
                    enabled: widget.prefs.uwuModeEnabled,
                  ),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurface.withValues(alpha: 0.68),
                  ),
                ),
                const SizedBox(height: 10),
              ],
            ),
          ),
          if (subjects.isNotEmpty) ...[
            EdgeFadeHorizontalScroll(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              spacing: 8,
              children: [
                ChoiceChip(
                  key: const ValueKey<String>('ghost-subject-chip-general'),
                  label: Text(
                    uwuLabel('Általános', enabled: widget.prefs.uwuModeEnabled),
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                  selected: activeSubjectTarget == null,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(22),
                  ),
                  onSelected: (_) {
                    HapticFeedback.selectionClick();
                    setState(() => _selectedGhostSubjectKey = null);
                  },
                ),
                ...subjects.map((s) {
                  final selected = activeSubjectTarget?.heroId == s.heroId;
                  final display = widget.prefs.resolveSubjectName(
                    s.subjectName,
                    s.subjectUid,
                  );
                  final countForSubj = _ghostsForSubject(s).length;
                  return ChoiceChip(
                    key: ValueKey<String>('ghost-subject-chip-${s.heroId}'),
                    label: Text(
                      countForSubj > 0 ? '$display (+$countForSubj)' : display,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    selected: selected,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(22),
                    ),
                    onSelected: (_) {
                      HapticFeedback.selectionClick();
                      setState(() => _selectedGhostSubjectKey = s.heroId);
                    },
                  );
                }),
              ],
            ),
            const SizedBox(height: 10),
          ],
          EdgeFadeHorizontalScroll(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            spacing: 8,
            children: [
              Text(
                uwuLabel(
                  'Súly: $_selectedGhostWeight%',
                  enabled: widget.prefs.uwuModeEnabled,
                ),
                style: theme.textTheme.labelLarge?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: scheme.primary,
                ),
              ),
              ...[50, 100, 200].map((w) {
                final selected = _selectedGhostWeight == w;
                return RealGlassChip(
                  prefs: widget.prefs,
                  selected: selected,
                  accentColor: scheme.primary,
                  onTap: () => setState(() => _selectedGhostWeight = w),
                  label: Text('$w%'),
                  fallback: TactileBounce(
                    onTap: () => setState(() => _selectedGhostWeight = w),
                    child: ChoiceChip(
                      label: Text('$w%'),
                      selected: selected,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(22),
                      ),
                      onSelected: (_) =>
                          setState(() => _selectedGhostWeight = w),
                    ),
                  ),
                );
              }),
            ],
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                LiquidGlassSlider(
                  prefs: widget.prefs,
                  value: _selectedGhostWeight.toDouble(),
                  min: 25,
                  max: 300,
                  divisions: 11,
                  activeColor: scheme.primary,
                  onChanged: (v) =>
                      setState(() => _selectedGhostWeight = v.round()),
                ),
                const SizedBox(height: 6),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [1, 2, 3, 4, 5].map((val) {
                    final color = OledTheme.gradeColor(val, widget.prefs);
                    final isDark = theme.brightness == Brightness.dark;
                    return Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: RealGlassActionButton(
                          buttonKey: ValueKey<String>('ghost-add-grade-$val'),
                          prefs: widget.prefs,
                          onTap: () => _addOverallGhostGrade(
                            val,
                            targetSubject: activeSubjectTarget,
                          ),
                          height: 46,
                          borderRadius: 22,
                          padding: EdgeInsets.zero,
                          tintColor: color.withValues(
                            alpha: isDark ? 0.36 : 0.42,
                          ),
                          expandWidth: true,
                          fallback: TactileBounce(
                            key: ValueKey<String>('ghost-add-grade-$val'),
                            onTap: () => _addOverallGhostGrade(
                              val,
                              targetSubject: activeSubjectTarget,
                            ),
                            child: Container(
                              height: 46,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: color,
                                borderRadius: BorderRadius.circular(22),
                              ),
                              child: Text(
                                '+$val',
                                style: theme.textTheme.titleMedium?.copyWith(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ),
                          ),
                          child: Center(
                            child: Text(
                              '+$val',
                              style: theme.textTheme.titleMedium?.copyWith(
                                color: isDark
                                    ? Colors.white
                                    : OledTheme.semanticForeground(
                                        color,
                                        theme.brightness,
                                      ),
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ],
            ),
          ),
          if (_overallGhostGrades.isNotEmpty) ...[
            const SizedBox(height: 14),
            EdgeFadeHorizontalScroll(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              spacing: 8,
              children: List.generate(_overallGhostGrades.length, (idx) {
                final g = _overallGhostGrades[idx];
                final color = OledTheme.gradeColor(g.value, widget.prefs);
                final chipText = (g.subjectName != null &&
                        g.subjectName!.trim().isNotEmpty)
                    ? '${g.subjectName}: ${g.value} (${g.weightPercentage}%)'
                    : '${g.value} (${g.weightPercentage}%)';
                return RealGlassChip(
                  prefs: widget.prefs,
                  accentColor: color,
                  onDeleted: () => _removeOverallGhostGrade(idx),
                  label: Text(
                    chipText,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: OledTheme.semanticForeground(
                        color,
                        theme.brightness,
                      ),
                    ),
                  ),
                  fallback: InputChip(
                    backgroundColor: color.withValues(alpha: 0.22),
                    side: BorderSide(color: color),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(22),
                    ),
                    label: Text(
                      chipText,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    onDeleted: () => _removeOverallGhostGrade(idx),
                  ),
                );
              }),
            ),
            if (affectedSubjects.isNotEmpty) ...[
              const SizedBox(height: 12),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 18),
                child: Container(
                  key: const ValueKey<String>(
                    'ghost-affected-subjects-summary',
                  ),
                  padding: const EdgeInsets.all(11),
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerHigh.withValues(alpha: 0.72),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: scheme.outlineVariant.withValues(alpha: 0.45),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        uwuLabel(
                          'Érintett tantárgyi átlagok',
                          enabled: widget.prefs.uwuModeEnabled,
                        ),
                        style: theme.textTheme.labelSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                          color: scheme.onSurface.withValues(alpha: 0.68),
                        ),
                      ),
                      const SizedBox(height: 6),
                      for (final item in affectedSubjects)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  item.displayName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              Text(
                                '${item.oldAvg?.toStringAsFixed(2) ?? '-'} → ${item.newAvg?.toStringAsFixed(2) ?? '-'}',
                                style: theme.textTheme.labelMedium?.copyWith(
                                  fontWeight: FontWeight.w800,
                                  color: item.newAvg != null
                                      ? OledTheme.semanticForeground(
                                          OledTheme.averageColor(
                                            item.newAvg!,
                                            widget.prefs,
                                          ),
                                          theme.brightness,
                                        )
                                      : scheme.onSurface,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _buildEmptyCard(ThemeData theme, ColorScheme scheme) {
    return SoftGlassCard(
      prefs: widget.prefs,
      padding: const EdgeInsets.all(24),
      borderRadius: OledTheme.cardRadius,
      child: Row(
        children: [
          Icon(
            Icons.assignment_outlined,
            color: scheme.onSurface.withValues(alpha: 0.54),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Text(
              uwu(
                'Még nem található rögzített értékelés.',
                enabled: widget.prefs.uwuModeEnabled,
              ),
              style: theme.textTheme.bodyMedium?.copyWith(
                color: scheme.onSurface.withValues(alpha: 0.72),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSubjectTile(
    BuildContext context,
    ThemeData theme,
    ColorScheme scheme,
    SubjectGradeSummary summary,
    List<SubjectGradeSummary> allSubjects, {
    bool isSelected = false,
    bool enableHero = true,
    VoidCallback? onSelect,
  }) {
    final subjectGhosts = _ghostsForSubject(summary);
    final avg = subjectGhosts.isNotEmpty
        ? SubjectGradeSummary.computeWeightedAverage(
            summary.grades,
            subjectGhosts,
            widget.prefs.calcAllow200Weight,
          )
        : summary.weightedAverage;
    final avgText = avg != null ? avg.toStringAsFixed(2) : '-';
    final classAvg = _classAverageFor(summary);
    final customColor = widget.prefs.customColorForSubject(
      summary.heroId,
      summary.subjectName,
    );
    final roundedStanding = avg != null
        ? widget.prefs.evaluateSubjectRoundedGrade(
            avg,
            summary.heroId,
            summary.subjectName,
          )
        : null;

    final standingColor = customColor ??
        (roundedStanding != null
            ? OledTheme.gradeColor(roundedStanding, widget.prefs)
            : scheme.surfaceContainerHigh);

    final standingText = roundedStanding?.toString() ?? '-';
    final displaySubjectName = widget.prefs.resolveSubjectName(
      summary.subjectName,
      summary.subjectUid,
    );

    final subjectHeroTag = summary.uniqueHeroTag;
    final settings = AppProvidersScope.maybeOf(context)?.settings;
    final min = MinimalistTokens.of(settings?.prefs ?? widget.prefs);
    final glowAccent = customColor ??
        (roundedStanding != null
            ? OledTheme.gradeColor(roundedStanding, widget.prefs)
            : scheme.primary);

    Widget buildTile(bool isGlowing) {
      final tileCard = ChristmasSnowCap(
        enabled: widget.prefs.christmasModeEnabled,
        child: GradeFirstSeenGlow(
          isGlowing: isGlowing,
          accentColor: glowAccent,
          borderRadius: min.enabled ? min.cardRadius : OledTheme.cardRadius,
          child: SoftGlassCard(
            prefs: widget.prefs,
            padding: min.enabled
                ? const EdgeInsets.symmetric(horizontal: 10, vertical: 7)
                : const EdgeInsets.all(16),
            borderRadius: min.enabled ? min.cardRadius : OledTheme.cardRadius,
            border: isSelected
                ? Border.all(
                    color: glowAccent.withValues(alpha: 0.72),
                    width: 1.5,
                  )
                : (customColor != null
                    ? Border.all(
                        color: customColor.withValues(alpha: 0.65),
                        width: min.borderWidth,
                      )
                    : (OledTheme.isOledBorderlessCardMode(
                          settings?.prefs ?? widget.prefs,
                          theme.brightness,
                        )
                        ? null
                        : Border.all(
                            color: theme.dividerColor,
                            width: min.borderWidth,
                          ))),
            child: SingleChildScrollView(
                      physics: const NeverScrollableScrollPhysics(),
                      child: Row(
                        children: [
                          Expanded(
                            child: min.enabled
                                ? Row(
                                    children: [
                                      SubjectIcon.forSubject(
                                        summary.subjectName,
                                        size: 14,
                                        color: scheme.onSurface
                                            .withValues(alpha: 0.72),
                                      ),
                                      const SizedBox(width: 7),
                                      Expanded(
                                        child: Text(
                                          uwuLabel(
                                            displaySubjectName,
                                            enabled: widget.prefs.uwuModeEnabled,
                                          ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: theme.textTheme.bodySmall
                                              ?.copyWith(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w700,
                                            color: scheme.onSurface,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Text(
                                        '$avgText • ${summary.grades.length}j',
                                        style: theme.textTheme.labelSmall
                                            ?.copyWith(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w700,
                                          color: scheme.onSurface
                                              .withValues(alpha: 0.7),
                                          fontFeatures: const [
                                            FontFeature.tabularFigures(),
                                          ],
                                        ),
                                      ),
                                    ],
                                  )
                                : Column(
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          SubjectIcon.forSubject(
                                            summary.subjectName,
                                            size: 17,
                                            color: scheme.onSurface
                                                .withValues(alpha: 0.74),
                                          ),
                                          const SizedBox(width: 8),
                                          Expanded(
                                            child: Text(
                                              uwuLabel(
                                                displaySubjectName,
                                                enabled:
                                                    widget.prefs.uwuModeEnabled,
                                              ),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: theme.textTheme.titleSmall
                                                  ?.copyWith(
                                                fontWeight: FontWeight.w800,
                                                color: scheme.onSurface,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 3),
                                      Row(
                                        children: [
                                          Flexible(
                                            flex: 0,
                                            child: avg != null
                                                ? AnimatedNumberText(
                                                    value: avg,
                                                    fractionDigits: 2,
                                                    prefix: uwuLabel(
                                                      'Átlag: ',
                                                      enabled: widget
                                                          .prefs.uwuModeEnabled,
                                                    ),
                                                    style: theme
                                                        .textTheme.labelSmall
                                                        ?.copyWith(
                                                      color: OledTheme
                                                          .semanticForeground(
                                                        standingColor,
                                                        theme.brightness,
                                                      ),
                                                      fontWeight:
                                                          FontWeight.w700,
                                                      fontFeatures: const [
                                                        FontFeature
                                                            .tabularFigures(),
                                                      ],
                                                    ),
                                                  )
                                                : Text(
                                                    uwuLabel(
                                                      'Átlag: $avgText',
                                                      enabled: widget
                                                          .prefs.uwuModeEnabled,
                                                    ),
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: theme
                                                        .textTheme.labelSmall
                                                        ?.copyWith(
                                                      color: scheme.onSurface
                                                          .withValues(
                                                              alpha: 0.65),
                                                      fontWeight:
                                                          FontWeight.w700,
                                                      fontFeatures: const [
                                                        FontFeature
                                                            .tabularFigures(),
                                                      ],
                                                    ),
                                                  ),
                                          ),
                                          Expanded(
                                            child: Text(
                                              uwuLabel(
                                                ' • ${summary.grades.length} db jegy'
                                                '${subjectGhosts.isNotEmpty ? ' (+${subjectGhosts.length} szim.)' : ''}'
                                                '${classAvg != null ? ' • Oszt.: ${classAvg.toStringAsFixed(2)}' : ''}',
                                                enabled:
                                                    widget.prefs.uwuModeEnabled,
                                              ),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: theme.textTheme.labelSmall
                                                  ?.copyWith(
                                                color: scheme.onSurface
                                                    .withValues(alpha: 0.6),
                                                fontFeatures: const [
                                                  FontFeature.tabularFigures(),
                                                ],
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                          ),
                          SizedBox(width: min.enabled ? 8 : 12),
                          Container(
                            width: min.enabled ? 28 : 40,
                            height: min.enabled ? 28 : 40,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: OledTheme.tonalBadgeBackground(
                                standingColor,
                                theme.brightness,
                              ),
                              borderRadius: min.enabled
                                  ? min.badgeRadius
                                  : OledTheme.badgeRadius,
                            ),
                            child: Text(
                              standingText,
                              style: (min.enabled
                                      ? theme.textTheme.labelLarge
                                      : theme.textTheme.titleLarge)
                                  ?.copyWith(
                                color: OledTheme.semanticForeground(
                                  standingColor,
                                  theme.brightness,
                                ),
                                fontWeight: FontWeight.w800,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ),
                          SizedBox(width: min.enabled ? 4 : 8),
                          Icon(
                            Icons.chevron_right_rounded,
                            size: min.enabled ? 18 : 24,
                            color: scheme.onSurface.withValues(alpha: 0.54),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );

      return Padding(
        padding: EdgeInsets.only(bottom: min.cardGap),
        child: TactileBounce(
          pressedScale: 0.97,
          onTap: onSelect ??
              () {
                Navigator.of(context).push(
                  SmoothSharedAxisRoute(
                    page: SubjectGradesDetailScreen(
                      summary: summary,
                      allSubjects: allSubjects,
                      classAverage: classAvg,
                      initialGhostGrades: subjectGhosts,
                      accountKey: widget.accountKey,
                      prefs: widget.prefs,
                      onPrefsChanged: widget.onPrefsChanged,
                    ),
                  ),
                );
              },
          child: (enableHero && !isIOSPlatform)
              ? Hero(
                  tag: subjectHeroTag,
                  child: Material(
                    type: MaterialType.transparency,
                    child: tileCard,
                  ),
                )
              : tileCard,
        ),
      );
    }

    if (settings == null) {
      return buildTile(false);
    }

    return ProviderSelector<SettingsProvider, bool>(
      listenable: settings,
      selector: (s) => s.hasGlowingGradesForSubject(summary.grades),
      builder: (_, isGlowing, __) => buildTile(isGlowing),
    );
  }
}

/// Full-page tab wrapper for the Scholarship Calculator (`Ösztöndíj`) when
/// pinned to the customizable bottom navigation bar.
class ScholarshipCalculatorTab extends StatelessWidget {
  final List<Grade> allGrades;
  final UserProfilePrefs prefs;
  final ValueChanged<UserProfilePrefs>? onPrefsChanged;
  final Future<void> Function()? onRefresh;

  const ScholarshipCalculatorTab({
    super.key,
    required this.allGrades,
    required this.prefs,
    this.onPrefsChanged,
    this.onRefresh,
  });

  @override
  Widget build(BuildContext context) {
    final subjects = SubjectGradeSummary.groupBySubject(
      allGrades,
      prefs: prefs,
    );
    final overallAvg = SubjectGradeSummary.computeOverallSubjectAverage(
          subjects,
          prefs: prefs,
          allow200Weight: prefs.calcAllow200Weight,
        ) ??
        SubjectGradeSummary.computeWeightedAverage(
          allGrades,
          const [],
          prefs.calcAllow200Weight,
        );
    final content = ElasticOverscrollStretchWrapper(
      child: _ScholarshipAndBreakdownDialog(
        allGrades: allGrades,
        subjects: subjects,
        overallAverage: overallAvg,
        prefs: prefs,
        onPrefsChanged: onPrefsChanged,
        inlineTabMode: true,
      ),
    );
    if (onRefresh == null) return content;
    return TintaPullToRefresh(
      displacement: 64.0,
      edgeOffset: 8.0,
      onRefresh: onRefresh!,
      child: content,
    );
  }
}

/// Comprehensive Cumulative Average Breakdown & Vocational Scholarship Tier
/// Optimizer Modal (`Szakképzési ösztöndíj kalkulátor`).
class _ScholarshipAndBreakdownDialog extends StatefulWidget {
  final List<Grade> allGrades;
  final List<SubjectGradeSummary> subjects;
  final double? overallAverage;
  final double? overallClassAverage;
  final UserProfilePrefs prefs;
  final ValueChanged<UserProfilePrefs>? onPrefsChanged;
  final bool inlineTabMode;

  const _ScholarshipAndBreakdownDialog({
    required this.allGrades,
    required this.subjects,
    required this.overallAverage,
    this.overallClassAverage,
    required this.prefs,
    this.onPrefsChanged,
    this.inlineTabMode = false,
  });

  @override
  State<_ScholarshipAndBreakdownDialog> createState() =>
      _ScholarshipAndBreakdownDialogState();
}

class _ScholarshipAndBreakdownDialogState
    extends State<_ScholarshipAndBreakdownDialog>
    with SingleTickerProviderStateMixin {
  late int _selectedTargetTierIdx;
  late bool _allow200Weight;
  late UserProfilePrefs _prefs;
  late bool _basic;
  bool _distributionExpanded = false;
  final ScrollController _scrollController = ScrollController();
  late final AnimationController _chartExpandCtrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 280),
    reverseDuration: const Duration(milliseconds: 240),
  );
  late final CurvedAnimation _chartExpandCurve = CurvedAnimation(
    parent: _chartExpandCtrl,
    curve: Curves.easeOutCubic,
    reverseCurve: Curves.easeInCubic,
  );

  void _updateScholarshipPrefs(UserProfilePrefs next) {
    setState(() {
      _prefs = next;
      _basic = next.scholarshipBasicEducation;
    });
    widget.onPrefsChanged?.call(next);
  }

  Widget _buildSegmentedToggle<T>({
    required ThemeData theme,
    required ColorScheme scheme,
    required T selectedValue,
    required List<({T value, String label})> options,
    required ValueChanged<T> onSelected,
  }) {
    final rawIdx = options.indexWhere((o) => o.value == selectedValue);
    final selectedIdx = rawIdx < 0 ? 0 : rawIdx;
    final liquidGlass = resolveLiquidGlassEnabled(_prefs);

    return LiquidBubbleTabBar(
      height: isIOSPlatform ? 44.0 : 42,
      fontSize: 12.5,
      padding: EdgeInsets.zero,
      itemPadding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
      equalFlex: true,
      liquidGlassEnabled: liquidGlass,
      realGlassStyle: RealGlassBarStyle.borderlessLens,
      realGlassSegmentHorizontalPadding: 8.0,
      selectedIndex: selectedIdx,
      items: [
        for (final opt in options)
          LiquidBubbleTabItem(
            label: uwuLabel(opt.label, enabled: _prefs.uwuModeEnabled),
          ),
      ],
      onSelected: (idx) {
        if (idx >= 0 && idx < options.length) {
          HapticFeedback.selectionClick();
          onSelected(options[idx].value);
        }
      },
    );
  }

  Widget _buildModeSelector(ThemeData theme, ColorScheme scheme) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildSegmentedToggle<bool>(
            theme: theme,
            scheme: scheme,
            selectedValue: _basic,
            options: const [
              (value: false, label: 'Szakirányú'),
              (value: true, label: 'Ágazati (9-10.)'),
            ],
            onSelected: (isBasic) => _updateScholarshipPrefs(
              _prefs.withExtra('scholarshipBasic', isBasic),
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 240),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: TintaLiquidGlassManager.isRealGlassActive(_prefs)
                ? (_basic
                    ? Padding(
                        key: const ValueKey<String>(
                          'scholarship-school-type-toggle',
                        ),
                        padding: const EdgeInsets.only(top: 8),
                        child: _buildSegmentedToggle<String>(
                          theme: theme,
                          scheme: scheme,
                          selectedValue: _prefs.scholarshipSchoolType,
                          options: const [
                            (value: 'technikum', label: 'Technikum'),
                            (value: 'szakkepzo', label: 'Szakképző'),
                          ],
                          onSelected: (schoolType) => _updateScholarshipPrefs(
                            _prefs.withExtra(
                              'scholarshipSchoolType',
                              schoolType,
                            ),
                          ),
                        ),
                      )
                    : const SizedBox.shrink(
                        key: ValueKey<String>('scholarship-no-school-type'),
                      ))
                : AnimatedSwitcher(
                    duration: const Duration(milliseconds: 220),
                    switchInCurve: Curves.easeOutCubic,
                    switchOutCurve: Curves.easeInCubic,
                    child: _basic
                        ? Padding(
                            key: const ValueKey<String>(
                              'scholarship-school-type-toggle',
                            ),
                            padding: const EdgeInsets.only(top: 8),
                            child: _buildSegmentedToggle<String>(
                              theme: theme,
                              scheme: scheme,
                              selectedValue: _prefs.scholarshipSchoolType,
                              options: const [
                                (value: 'technikum', label: 'Technikum'),
                                (value: 'szakkepzo', label: 'Szakképző'),
                              ],
                              onSelected: (schoolType) =>
                                  _updateScholarshipPrefs(
                                _prefs.withExtra(
                                  'scholarshipSchoolType',
                                  schoolType,
                                ),
                              ),
                            ),
                          )
                        : const SizedBox.shrink(
                            key: ValueKey<String>('scholarship-no-school-type'),
                          ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildBasicEducationCard(ThemeData theme, ColorScheme scheme) {
    final amount =
        ScholarshipTier.basicEducationMonthlyForint(_prefs.scholarshipSchoolType);
    final typeLabel =
        _prefs.scholarshipSchoolType == 'szakkepzo' ? 'Szakképző' : 'Technikum';
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: OledTheme.groupedSurface(scheme, theme.brightness),
        borderRadius: OledTheme.cardRadius,
        border: Border.all(
          color: OledTheme.groupedBorder(theme.brightness),
          width: 1.0,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            uwuLabel('ÖSZTÖNDÍJ', enabled: _prefs.uwuModeEnabled),
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.7,
              color: scheme.onSurface.withValues(alpha: 0.50),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '${ScholarshipTier.formatForint(amount)} Ft / hó',
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w800,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 4),
          Text(
            uwuLabel(
              'Ágazati alapoktatás • $typeLabel • fix összeg, átlagtól független',
              enabled: _prefs.uwuModeEnabled,
            ),
            style: theme.textTheme.bodySmall?.copyWith(
              fontSize: 12.5,
              color: scheme.onSurface.withValues(alpha: 0.65),
            ),
          ),
        ],
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    _allow200Weight = widget.prefs.calcAllow200Weight;
    _prefs = widget.prefs;
    _basic = widget.prefs.scholarshipBasicEducation;
    final resolvedTarget = SubjectGradeSummary.resolveScholarshipTarget(
      widget.overallAverage,
      widget.prefs,
    );
    _selectedTargetTierIdx = resolvedTarget.tierIndex;
  }

  @override
  void didUpdateWidget(covariant _ScholarshipAndBreakdownDialog oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.prefs != widget.prefs) {
      _allow200Weight = widget.prefs.calcAllow200Weight;
      _prefs = widget.prefs;
      _basic = widget.prefs.scholarshipBasicEducation;
    }
  }

  @override
  void dispose() {
    _chartExpandCurve.dispose();
    _chartExpandCtrl.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final counts = SubjectGradeSummary.computeGradeCounts(widget.allGrades);
    final totalGrades = counts.values.fold<int>(0, (a, b) => a + b);
    final currentAvg = SubjectGradeSummary.computeOverallSubjectAverage(
          widget.subjects,
          prefs: _prefs,
          allow200Weight: _allow200Weight,
        ) ??
        widget.overallAverage;
    final currentTierIdx = ScholarshipTier.currentTierIndex(currentAvg);
    final currentTier =
        currentTierIdx != null ? ScholarshipTier.tiers[currentTierIdx] : null;
    final targetTier = ScholarshipTier.tiers[_selectedTargetTierIdx];
    final goalTier = targetTier;
    final currentForint = currentTier?.estimatedMonthlyForint ?? 0;
    final goalForint = goalTier.estimatedMonthlyForint;
    final extraForint = (goalForint - currentForint).clamp(0, 100000);
    final avgGap = currentAvg != null
        ? (goalTier.minAverage - currentAvg).clamp(0.0, 5.0)
        : goalTier.minAverage;

    final prevFloor = currentTier?.minAverage ?? 1.00;
    final span = (goalTier.minAverage - prevFloor).clamp(0.25, 4.0);
    final progressToGoal = currentAvg == null
        ? 0.0
        : currentAvg >= goalTier.minAverage
            ? 1.0
            : ((currentAvg - prevFloor) / span).clamp(0.08, 0.96);

    final recommendations =
        SubjectGradeSummary.buildScholarshipRecommendations(
      allGrades: widget.allGrades,
      subjects: widget.subjects,
      targetAverage: targetTier.minAverage,
      prefs: _prefs,
      allow200Weight: _allow200Weight,
    );

    const achievedGreen = Color(0xFF10B981);
    final hairline =
        scheme.onSurface.withValues(alpha: isDark ? 0.08 : 0.07);
    final currentAmountStr = '${ScholarshipTier.formatForint(currentForint)} Ft/hó';
    final goalAmountStr = '${ScholarshipTier.formatForint(goalForint)} Ft/hó';

      final closeMode = _prefs.modalCloseMode;
      final scholarshipEnabled = _prefs.scholarshipCalculatorEnabled;
      final numericGradeValues = widget.allGrades
          .map((g) => g.numericValue)
          .whereType<int>()
          .where((v) => v >= 1 && v <= 5)
          .toList(growable: false);
      final double? arithmeticAvg = numericGradeValues.isEmpty
          ? null
          : numericGradeValues.reduce((a, b) => a + b) /
              numericGradeValues.length;
      double weightedSum = 0.0;
      double weightTotal = 0.0;
      for (final g in widget.allGrades) {
        final v = g.numericValue;
        if (v == null || v < 1 || v > 5) continue;
        final w = (g.weightPercentage ?? 100) <= 0
            ? 100.0
            : (g.weightPercentage ?? 100).toDouble();
        weightedSum += v * w;
        weightTotal += w;
      }
      final double? weightedAllGradesAvg =
          weightTotal > 0 ? (weightedSum / weightTotal) : currentAvg;

      final recCardFill = scheme.onSurface.withValues(
        alpha: isDark ? 0.04 : 0.025,
      );
      final lazyItems = !scholarshipEnabled
          ? <WidgetBuilder>[
              (_) => _buildGradeSummaryFallbackBody(
                    theme: theme,
                    scheme: scheme,
                    isDark: isDark,
                    hairline: hairline,
                    weightedAverage: currentAvg ?? weightedAllGradesAvg,
                    arithmeticAverage: arithmeticAvg,
                    counts: counts,
                    totalGrades: totalGrades,
                  ),
            ]
          : <WidgetBuilder>[
              if (widget.inlineTabMode)
                (_) => Padding(
                      padding: const EdgeInsets.fromLTRB(20, 4, 20, 14),
                      child: Text(
                        uwuLabel(
                          'Ösztöndíj kalkulátor',
                          enabled: _prefs.uwuModeEnabled,
                        ),
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontSize: 19,
                          fontWeight: FontWeight.w900,
                          letterSpacing: -0.3,
                        ),
                      ),
                    ),
              (_) => _buildModeSelector(theme, scheme),
              (_) => Padding(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                    child: _basic
                        ? KeyedSubtree(
                            key: ValueKey<String>(
                              'hero-basic-${_prefs.scholarshipSchoolType}',
                            ),
                            child: _buildBasicEducationCard(theme, scheme),
                          )
                        : Container(
                            key: const ValueKey<String>('hero-vocational'),
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: OledTheme.groupedSurface(
                                scheme,
                                theme.brightness,
                              ),
                              borderRadius: OledTheme.cardRadius,
                              border: Border.all(
                                color: OledTheme.groupedBorder(
                                  theme.brightness,
                                ),
                                width: 1.0,
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            uwuLabel(
                                              'ÁTLAG',
                                              enabled: _prefs.uwuModeEnabled,
                                            ),
                                            style: TextStyle(
                                              fontSize: 10.5,
                                              fontWeight: FontWeight.w700,
                                              letterSpacing: 0.7,
                                              color: scheme.onSurface
                                                  .withValues(alpha: 0.50),
                                            ),
                                          ),
                                          const SizedBox(height: 3),
                                          FittedBox(
                                            fit: BoxFit.scaleDown,
                                            alignment: Alignment.centerLeft,
                                            child: Text.rich(
                                              TextSpan(
                                                style: const TextStyle(
                                                  fontSize: 21,
                                                  fontWeight: FontWeight.w800,
                                                  letterSpacing: -0.3,
                                                  fontFeatures: [
                                                    FontFeature.tabularFigures(),
                                                  ],
                                                ),
                                                children: [
                                                  TextSpan(
                                                    text: currentAvg != null
                                                        ? currentAvg
                                                            .toStringAsFixed(2)
                                                        : '-',
                                                    style: TextStyle(
                                                      color: scheme.onSurface,
                                                    ),
                                                  ),
                                                  if (currentAvg != null &&
                                                      avgGap > 0)
                                                    TextSpan(
                                                      text:
                                                          ' -> ${goalTier.minAverage.toStringAsFixed(2)}',
                                                      style: TextStyle(
                                                        fontSize: 16,
                                                        fontWeight:
                                                            FontWeight.w700,
                                                        color: scheme.primary,
                                                      ),
                                                    ),
                                                ],
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.end,
                                        children: [
                                          Text(
                                            uwuLabel(
                                              'ÖSZTÖNDÍJ',
                                              enabled: _prefs.uwuModeEnabled,
                                            ),
                                            textAlign: TextAlign.end,
                                            style: TextStyle(
                                              fontSize: 10.5,
                                              fontWeight: FontWeight.w700,
                                              letterSpacing: 0.7,
                                              color: scheme.onSurface
                                                  .withValues(alpha: 0.50),
                                            ),
                                          ),
                                          const SizedBox(height: 3),
                                          FittedBox(
                                            fit: BoxFit.scaleDown,
                                            alignment: Alignment.centerRight,
                                            child: Text(
                                              avgGap > 0 &&
                                                      goalForint > currentForint
                                                  ? '$currentAmountStr -> $goalAmountStr'
                                                  : goalAmountStr,
                                              textAlign: TextAlign.end,
                                              style: TextStyle(
                                                fontSize: 14.5,
                                                fontWeight: FontWeight.w800,
                                                color: avgGap <= 0
                                                    ? achievedGreen
                                                    : scheme.onSurface,
                                                fontFeatures: const [
                                                  FontFeature.tabularFigures(),
                                                ],
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 12),
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(999),
                                  child: LinearProgressIndicator(
                                    value: progressToGoal,
                                    minHeight: 4,
                                    backgroundColor:
                                        scheme.onSurface.withValues(
                                      alpha: isDark ? 0.12 : 0.10,
                                    ),
                                    valueColor: AlwaysStoppedAnimation<Color>(
                                      avgGap <= 0
                                          ? achievedGreen
                                          : scheme.primary,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 9),
                                Text(
                                  uwuLabel(
                                    avgGap <= 0
                                        ? 'Elérted ezt a sávot ($goalAmountStr)'
                                        : extraForint > 0
                                            ? 'Még ${avgGap.toStringAsFixed(2)} kell a +${ScholarshipTier.formatForint(extraForint)} Ft-hoz'
                                            : 'Még ${avgGap.toStringAsFixed(2)} kell a ${goalTier.minAverage.toStringAsFixed(2)} sávhoz',
                                    enabled: _prefs.uwuModeEnabled,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                    color: avgGap <= 0
                                        ? achievedGreen
                                        : scheme.onSurface
                                            .withValues(alpha: 0.74),
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                  ),



              if (_prefs.devMommyModeEnabled)
                (_) => Padding(
                      padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                      child: Container(
                        key: const ValueKey<String>('scholarship-mommy-banner'),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFEC4899)
                              .withValues(alpha: isDark ? 0.16 : 0.10),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: const Color(0xFFEC4899)
                                .withValues(alpha: 0.35),
                          ),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.favorite_rounded,
                              size: 18,
                              color: Color(0xFFEC4899),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                MommyHelper.scholarshipReaction(
                                  _basic
                                      ? 8000
                                      : (currentTier?.estimatedMonthlyForint ??
                                          0),
                                  average: currentAvg ?? weightedAllGradesAvg,
                                ),
                                style: theme.textTheme.labelMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                  color: scheme.onSurface,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
              (_) => Padding(
                    padding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
                    child: GestureDetector(
                      key: const ValueKey<String>(
                        'grade-distribution-expand-toggle',
                      ),
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        HapticFeedback.selectionClick();
                        setState(
                          () => _distributionExpanded = !_distributionExpanded,
                        );
                        if (_distributionExpanded) {
                          _chartExpandCtrl.forward();
                        } else {
                          _chartExpandCtrl.reverse();
                        }
                      },
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  uwuLabel(
                                    'ÉRDEMJEGYEK ELOSZLÁSA',
                                    enabled: _prefs.uwuModeEnabled,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 0.5,
                                    color: scheme.onSurface
                                        .withValues(alpha: 0.56),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Text(
                                '$totalGrades db',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color:
                                      scheme.onSurface.withValues(alpha: 0.56),
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: scheme.primary.withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      uwuLabel(
                                        _distributionExpanded
                                            ? 'Bezárás'
                                            : 'Grafikon',
                                        enabled: _prefs.uwuModeEnabled,
                                      ),
                                      style: TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.w800,
                                        color: scheme.primary,
                                      ),
                                    ),
                                    AnimatedRotation(
                                      turns: _distributionExpanded ? 0.5 : 0.0,
                                      duration: const Duration(milliseconds: 220),
                                      curve: Curves.easeOutCubic,
                                      child: Icon(
                                        Icons.expand_more_rounded,
                                        size: 14,
                                        color: scheme.primary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          SubjectGradeBreakdownStrip(
                            counts: counts,
                            prefs: widget.prefs,
                          ),
                        ],
                      ),
                    ),
                  ),
              (_) => AnimatedBuilder(
                    key: const ValueKey<String>(
                      'scholarship-chart-expand-animation',
                    ),
                    animation: _chartExpandCurve,
                    builder: (context, _) {
                      if (_chartExpandCtrl.isDismissed &&
                          !_distributionExpanded) {
                        return const SizedBox.shrink(
                          key: ValueKey<String>(
                            'scholarship-trend-chart-collapsed',
                          ),
                        );
                      }
                      return ClipRect(
                        child: SizeTransition(
                          sizeFactor: _chartExpandCurve,
                          axisAlignment: -1.0,
                          child: FadeTransition(
                            opacity: _chartExpandCurve,
                            child: Padding(
                              key: const ValueKey<String>(
                                'scholarship-trend-chart-expanded',
                              ),
                              padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
                              child: SubjectGradeTrendChart(
                                grades: widget.allGrades,
                                prefs: _prefs,
                                average: currentAvg ?? weightedAllGradesAvg,
                                classAverage: _prefs.showClassAverages
                                    ? widget.overallClassAverage
                                    : null,
                                title: 'Jegyek alakulása (összes)',
                                showBreakdownStrip: false,
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
              if (_basic)
                (_) => const SizedBox.shrink(
                      key: ValueKey<String>('scholarship-basic-empty'),
                    )
              else ...[
                (_) => Padding(
                      key: const ValueKey<String>('scholarship-vocational-body'),
                      padding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
                      child: Text(
                        uwuLabel(
                          'ÖSZTÖNDÍJ SÁVOK',
                          enabled: _prefs.uwuModeEnabled,
                        ),
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.6,
                          color: scheme.onSurface.withValues(alpha: 0.52),
                        ),
                      ),
                    ),
                for (int idx = 0; idx < ScholarshipTier.tiers.length; idx++)
                  (_) {
                    final tier = ScholarshipTier.tiers[idx];
                    final isCurrent = currentTierIdx == idx;
                    final isTarget = _selectedTargetTierIdx == idx;
                    return Padding(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 7),
                      child: TactileBounce(
                        pressedScale: 0.985,
                        onTap: () {
                          setState(() => _selectedTargetTierIdx = idx);
                          _updateScholarshipPrefs(
                            _prefs.withExtras({
                              'scholarshipTargetTierIdx': idx,
                              'scholarshipTargetAverage': tier.minAverage,
                            }),
                          );
                        },
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 160),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: isTarget
                                ? scheme.primary.withValues(alpha: 0.14)
                                : recCardFill,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: isTarget
                                  ? scheme.primary.withValues(alpha: 0.65)
                                  : isCurrent
                                      ? achievedGreen.withValues(alpha: 0.55)
                                      : hairline,
                              width: (isTarget || isCurrent) ? 1.3 : 1.0,
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                isCurrent
                                    ? Icons.check_circle_rounded
                                    : isTarget
                                        ? Icons.flag_circle_rounded
                                        : Icons.circle_outlined,
                                size: 18,
                                color: isCurrent
                                    ? achievedGreen
                                    : isTarget
                                        ? scheme.primary
                                        : scheme.onSurface
                                            .withValues(alpha: 0.42),
                              ),
                              const SizedBox(width: 10),
                              Text(
                                tier.rangeLabel,
                                style: theme.textTheme.labelLarge?.copyWith(
                                  fontWeight: FontWeight.w800,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  tier.monthlyAmountLabel,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    fontWeight: FontWeight.w600,
                                    color:
                                        scheme.onSurface.withValues(alpha: 0.60),
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ),
                              if (isCurrent)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: achievedGreen.withValues(alpha: 0.16),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    uwuLabel(
                                      'Jelenlegi',
                                      enabled: _prefs.uwuModeEnabled,
                                    ),
                                    style: const TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800,
                                      color: achievedGreen,
                                    ),
                                  ),
                                )
                              else if (isTarget)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: scheme.primary.withValues(alpha: 0.16),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    uwuLabel(
                                      'Cél',
                                      enabled: _prefs.uwuModeEnabled,
                                    ),
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800,
                                      color: scheme.primary,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                (_) => Padding(
                      padding: const EdgeInsets.fromLTRB(20, 7, 20, 0),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            uwuLabel(
                              'AJÁNLOTT LÉPÉSEK',
                              enabled: _prefs.uwuModeEnabled,
                            ),
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.6,
                              color: scheme.onSurface.withValues(alpha: 0.52),
                            ),
                          ),
                          const SizedBox(height: 8),
                          _buildSegmentedToggle<bool>(
                            theme: theme,
                            scheme: scheme,
                            selectedValue: _allow200Weight,
                            options: const [
                              (value: false, label: '100%'),
                              (value: true, label: '200% témazáró'),
                            ],
                            onSelected: (allow200) {
                              setState(() {
                                _allow200Weight = allow200;
                                _prefs = _prefs.copyWith(
                                  calcAllow200Weight: allow200,
                                );
                              });
                              widget.onPrefsChanged?.call(_prefs);
                            },
                          ),
                          const SizedBox(height: 10),
                        ],
                      ),
                    ),
                if (currentAvg != null && currentAvg >= targetTier.minAverage)
                  (_) => Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        child: Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: achievedGreen.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: achievedGreen.withValues(alpha: 0.45),
                            ),
                          ),
                          child: Text(
                            uwu(
                              'Elérted a ${targetTier.rangeLabel} sávot (${currentAvg.toStringAsFixed(2)})!',
                              enabled: _prefs.uwuModeEnabled,
                            ),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: achievedGreen,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      )
                else if (recommendations.isEmpty)
                  (_) => Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        child: Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: scheme.onSurface.withValues(
                              alpha: isDark ? 0.04 : 0.03,
                            ),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Text(
                            uwu(
                              'Válassz magasabb célsávot az ajánlásokhoz.',
                              enabled: _prefs.uwuModeEnabled,
                            ),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: scheme.onSurface.withValues(alpha: 0.65),
                            ),
                          ),
                        ),
                      )
                else
                  for (int i = 0; i < recommendations.length; i++)
                    (_) {
                      final rec = recommendations[i];
                      final oldRounded =
                          rec.subjectOldAverage.round().clamp(1, 5);
                      final newRounded =
                          rec.subjectNewAverage.round().clamp(1, 5);
                      final isFirst = i == 0;
                      final isLast = i == recommendations.length - 1;
                      return Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        child: Container(
                          decoration: BoxDecoration(
                            color: recCardFill,
                            borderRadius: BorderRadius.vertical(
                              top: isFirst
                                  ? const Radius.circular(16)
                                  : Radius.zero,
                              bottom: isLast
                                  ? const Radius.circular(16)
                                  : Radius.zero,
                            ),
                            border: Border(
                              top: isFirst
                                  ? BorderSide(color: hairline)
                                  : BorderSide.none,
                              bottom: BorderSide(color: hairline),
                              left: BorderSide(color: hairline),
                              right: BorderSide(color: hairline),
                            ),
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 11,
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      uwuLabel(
                                        rec.subjectName,
                                        enabled: _prefs.uwuModeEnabled,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style:
                                          theme.textTheme.bodyMedium?.copyWith(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w700,
                                        color: scheme.onSurface,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      uwuLabel(
                                        '${rec.subjectOldAverage.toStringAsFixed(2)} -> ${rec.subjectNewAverage.toStringAsFixed(2)} • kerekítve $oldRounded -> $newRounded',
                                        enabled: _prefs.uwuModeEnabled,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style:
                                          theme.textTheme.bodySmall?.copyWith(
                                        fontSize: 12,
                                        color: scheme.onSurface
                                            .withValues(alpha: 0.58),
                                        fontFeatures: const [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 10),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 3,
                                    ),
                                    decoration: BoxDecoration(
                                      color: scheme.primary
                                          .withValues(alpha: 0.14),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Text(
                                      uwuLabel(
                                        '+${rec.countNeeded} db ${rec.recommendedGrade}-ös',
                                        enabled: _prefs.uwuModeEnabled,
                                      ),
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w800,
                                        color: scheme.primary,
                                        fontFeatures: const [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '+${rec.globalBoost.toStringAsFixed(2)}',
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: achievedGreen,
                                      fontFeatures: [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      );
                    },
              ],
            ];

      final Widget scholarshipBody = ListView.builder(
        key: widget.inlineTabMode
            ? const ValueKey<String>('scholarship-tab-scroll-view')
            : const ValueKey<String>('scholarship-scroll-view'),
        controller: _scrollController,
        shrinkWrap: !widget.inlineTabMode && (_basic || !scholarshipEnabled),
        physics: widget.inlineTabMode
            ? const AlwaysScrollableScrollPhysics(
                parent: BouncingScrollPhysics(),
              )
            : const FloatingSheetScrollPhysics(
                parent: AlwaysScrollableScrollPhysics(),
              ),
        padding: EdgeInsets.fromLTRB(
          0,
          widget.inlineTabMode ? 10 : 14,
          0,
          widget.inlineTabMode
              ? (112 + MediaQuery.paddingOf(context).bottom)
              : 24,
        ),
        itemCount: lazyItems.length,
        itemBuilder: (ctx, index) => RepaintBoundary(
          child: lazyItems[index](ctx),
        ),
      );

      if (widget.inlineTabMode) {
        return scholarshipBody;
      }

      return Align(
        alignment: Alignment.bottomCenter,
        heightFactor: 1.0,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final bottomInset =
                  math.max(12.0, MediaQuery.paddingOf(context).bottom);
              final maxAvailable =
                  math.max(320.0, constraints.maxHeight - bottomInset - 8.0);
              final maxSheetHeight =
                  (constraints.maxHeight * 0.85).clamp(320.0, maxAvailable);
              return FrostedBottomSheetSurface(
                prefs: _prefs,
                useStaticSurface: true,
                topRadius: 26,
                showDragHandle: false,
                includeSafeAreaBottom: true,
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: maxSheetHeight),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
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
                            const SizedBox(height: 12),
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    uwuLabel(
                                      scholarshipEnabled
                                          ? 'Ösztöndíj kalkulátor'
                                          : 'Átlag és jegyösszesítő',
                                      enabled: _prefs.uwuModeEnabled,
                                    ),
                                    style: theme.textTheme.titleMedium?.copyWith(
                                      fontSize: 18.5,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: -0.3,
                                    ),
                                  ),
                                ),
                                if (closeMode.showTopX) ...[
                                  const SizedBox(width: 8),
                                  PopupTopCloseButton(
                                    onTap: () => Navigator.of(context).pop(),
                                  ),
                                ],
                              ],
                            ),
                          ],
                        ),
                      ),
                      Divider(height: 1, thickness: 1, color: hairline),
                      Flexible(
                        fit: FlexFit.loose,
                        child: scholarshipBody,
                      ),
                      if (closeMode.showBottomButton)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
                          child: PopupBottomCloseButton(
                            onTap: () => Navigator.of(context).pop(),
                            uwuEnabled: _prefs.uwuModeEnabled,
                          ),
                        ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      );
  }

  Widget _buildGradeSummaryFallbackBody({
    required ThemeData theme,
    required ColorScheme scheme,
    required bool isDark,
    required Color hairline,
    required double? weightedAverage,
    required double? arithmeticAverage,
    required Map<int, int> counts,
    required int totalGrades,
  }) {
    final surfaceBg = isDark
        ? Colors.white.withValues(alpha: 0.04)
        : Colors.black.withValues(alpha: 0.03);
    final muted = OledTheme.mutedMetadataColor(scheme, theme.brightness);

    Widget buildAvgTile(String label, double? value) {
      final valueColor = value != null
          ? OledTheme.averageColor(value, _prefs)
          : scheme.onSurface;
      return Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          decoration: BoxDecoration(
            color: surfaceBg,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                uwuLabel(label, enabled: _prefs.uwuModeEnabled),
                style: theme.textTheme.labelMedium?.copyWith(
                  color: muted,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                value != null ? value.toStringAsFixed(2) : '-',
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontSize: 26,
                  fontWeight: FontWeight.w900,
                  color: valueColor,
                  letterSpacing: -0.4,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            key: const ValueKey<String>('grade-summary-averages-card'),
            children: [
              buildAvgTile('Súlyozott átlag', weightedAverage),
              const SizedBox(width: 10),
              buildAvgTile('Számtani átlag', arithmeticAverage),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            uwuLabel(
              '$totalGrades db érdemjegy • ${widget.subjects.length} tantárgy',
              enabled: _prefs.uwuModeEnabled,
            ),
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(
              color: muted,
              fontWeight: FontWeight.w600,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 14),
          GestureDetector(
            key: const ValueKey<String>('grade-summary-distribution-toggle'),
            behavior: HitTestBehavior.opaque,
            onTap: () {
              HapticFeedback.selectionClick();
              setState(() => _distributionExpanded = !_distributionExpanded);
            },
            child: Container(
              key: const ValueKey<String>('grade-summary-breakdown-card'),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: surfaceBg,
                borderRadius: BorderRadius.circular(18),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Text(
                        uwuLabel(
                          'ÉRDEMJEGYEK ELOSZLÁSA',
                          enabled: _prefs.uwuModeEnabled,
                        ),
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.6,
                          color: muted,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        uwuLabel(
                          _distributionExpanded ? 'Grafikon elrejtése' : 'Grafikon',
                          enabled: _prefs.uwuModeEnabled,
                        ),
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: scheme.primary,
                        ),
                      ),
                      AnimatedRotation(
                        turns: _distributionExpanded ? 0.5 : 0.0,
                        duration: const Duration(milliseconds: 220),
                        child: Icon(
                          Icons.expand_more_rounded,
                          size: 16,
                          color: scheme.primary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  SubjectGradeBreakdownStrip(
                    counts: counts,
                    prefs: _prefs,
                  ),
                ],
              ),
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 260),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: _distributionExpanded
                ? Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: SubjectGradeTrendChart(
                      grades: widget.allGrades,
                      prefs: _prefs,
                      average: weightedAverage,
                      classAverage: _prefs.showClassAverages
                          ? widget.overallClassAverage
                          : null,
                      title: 'Jegyek alakulása (összes)',
                      showBreakdownStrip: false,
                    ),
                  )
                : const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }
}

/// Detailed view showing all grades for a single selected subject with matching
/// Hero header, animated counter rollups, Subject-level Átlagszámoló,
/// and per-subject customization (custom name, teacher rename, custom color,
/// and custom rounding thresholds).
class SubjectGradesDetailScreen extends StatefulWidget {
  final SubjectGradeSummary summary;
  final List<SubjectGradeSummary> allSubjects;
  final double? classAverage;
  final List<GhostGrade> initialGhostGrades;
  final String? accountKey;
  final UserProfilePrefs prefs;
  final ValueChanged<UserProfilePrefs>? onPrefsChanged;
  final bool embeddedInLandscape;

  const SubjectGradesDetailScreen({
    super.key,
    required this.summary,
    this.allSubjects = const [],
    this.classAverage,
    this.initialGhostGrades = const [],
    this.accountKey,
    required this.prefs,
    this.onPrefsChanged,
    this.embeddedInLandscape = false,
  });

  @override
  State<SubjectGradesDetailScreen> createState() =>
      _SubjectGradesDetailScreenState();
}

class _SubjectGradesDetailScreenState extends State<SubjectGradesDetailScreen> {
  final DateFormat _dateFormat = DateFormat('yyyy. MM. dd.');
  final List<GhostGrade> _ghostGrades = [];
  bool _showGhostSimulator = false;
  int _selectedWeight = 100;
  int _targetGrade = 5;
  late UserProfilePrefs _prefs;

  @override
  void initState() {
    super.initState();
    _prefs = widget.prefs;
    if (widget.initialGhostGrades.isNotEmpty) {
      _ghostGrades.addAll(widget.initialGhostGrades);
    }
    final avg = widget.summary.weightedAverage ?? 3.0;
    final currentRounded = _prefs.evaluateSubjectRoundedGrade(
      avg,
      widget.summary.heroId,
      widget.summary.subjectName,
    );
    _targetGrade = (currentRounded < 5) ? (currentRounded + 1) : 5;
  }

  @override
  void didUpdateWidget(covariant SubjectGradesDetailScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    _prefs = widget.prefs;
    if (oldWidget.summary.heroId != widget.summary.heroId) {
      _ghostGrades.clear();
      final avg = widget.summary.weightedAverage ?? 3.0;
      final currentRounded = _prefs.evaluateSubjectRoundedGrade(
        avg,
        widget.summary.heroId,
        widget.summary.subjectName,
      );
      _targetGrade = (currentRounded < 5) ? (currentRounded + 1) : 5;
    }
  }

  void _updatePrefs(UserProfilePrefs next) {
    setState(() => _prefs = next);
    widget.onPrefsChanged?.call(next);
  }

  void _addGhost(int val) {
    setState(() {
      _ghostGrades.add(
        GhostGrade(value: val, weightPercentage: _selectedWeight),
      );
    });
  }

  Future<void> _openEditGhostDialog(int index) async {
    if (index < 0 || index >= _ghostGrades.length) return;
    HapticFeedback.selectionClick();
    final current = _ghostGrades[index];
    var draftValue = current.value;
    var draftWeight = current.weightPercentage;

    await showFloatingGlassSheet<void>(
      context: context,
      prefs: _prefs,
      builder: (dialogCtx) {
        final closeMode = _prefs.modalCloseMode;
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            final theme = Theme.of(ctx);
            final scheme = theme.colorScheme;
            return ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: FrostedBottomSheetSurface(
                prefs: _prefs,
                showDragHandle: true,
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
                child: SingleChildScrollView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  physics: const FloatingSheetScrollPhysics(
                    parent: AlwaysScrollableScrollPhysics(),
                  ),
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
                                color: scheme.primary.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(11),
                              ),
                              child: Icon(
                                Icons.auto_fix_high_rounded,
                                size: 19,
                                color: scheme.primary,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                uwuLabel(
                                  'Átlagszámoló - Jegy szerkesztése',
                                  enabled: _prefs.uwuModeEnabled,
                                ),
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ),
                            if (closeMode.showTopX) ...[
                              const SizedBox(width: 8),
                              PopupTopCloseButton(
                                onTap: () => Navigator.of(dialogCtx).pop(),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 16),
                        Text(
                          uwuLabel('Érdemjegy', enabled: _prefs.uwuModeEnabled),
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: scheme.onSurface.withValues(alpha: 0.7),
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [1, 2, 3, 4, 5].map((v) {
                            final selected = draftValue == v;
                            final c = OledTheme.gradeColor(v, _prefs);
                            return Expanded(
                              child: Padding(
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 2),
                                child: RealGlassActionButton(
                                  prefs: _prefs,
                                  onTap: () =>
                                      setDialogState(() => draftValue = v),
                                  height: 38,
                                  borderRadius: 999,
                                  padding: EdgeInsets.zero,
                                  expandWidth: true,
                                  tintColor: c.withValues(
                                    alpha: selected ? 0.42 : 0.14,
                                  ),
                                  fallback: InkWell(
                                    borderRadius: BorderRadius.circular(999),
                                    onTap: () =>
                                        setDialogState(() => draftValue = v),
                                    child: Container(
                                      height: 38,
                                      alignment: Alignment.center,
                                      decoration: BoxDecoration(
                                        color: selected
                                            ? c
                                            : OledTheme.semanticBadgeBg(
                                                c,
                                                theme.brightness,
                                              ),
                                        borderRadius:
                                            BorderRadius.circular(999),
                                        border: Border.all(
                                          color: OledTheme.semanticBadgeBorder(
                                            c,
                                            theme.brightness,
                                          ),
                                        ),
                                      ),
                                      child: Text(
                                        '$v',
                                        style: TextStyle(
                                          color: selected
                                              ? Colors.white
                                              : OledTheme.semanticForeground(
                                                  c,
                                                  theme.brightness,
                                                ),
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ),
                                  ),
                                  child: Center(
                                    child: Text(
                                      '$v',
                                      style: TextStyle(
                                        color: selected
                                            ? Colors.white
                                            : OledTheme.semanticForeground(
                                                c,
                                                theme.brightness,
                                              ),
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            );
                          }).toList(),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          uwuLabel('Súly', enabled: _prefs.uwuModeEnabled),
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: scheme.onSurface.withValues(alpha: 0.7),
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [50, 100, 200].map((w) {
                            final selected = draftWeight == w;
                            return Expanded(
                              child: Padding(
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 3),
                                child: RealGlassActionButton(
                                  prefs: _prefs,
                                  onTap: () =>
                                      setDialogState(() => draftWeight = w),
                                  height: 36,
                                  borderRadius: 999,
                                  padding: EdgeInsets.zero,
                                  expandWidth: true,
                                  tintColor: selected
                                      ? scheme.primary.withValues(alpha: 0.36)
                                      : null,
                                  fallback: InkWell(
                                    borderRadius: BorderRadius.circular(999),
                                    onTap: () =>
                                        setDialogState(() => draftWeight = w),
                                    child: Container(
                                      height: 36,
                                      alignment: Alignment.center,
                                      decoration: BoxDecoration(
                                        color: selected
                                            ? scheme.primary
                                            : scheme.surfaceContainerHigh,
                                        borderRadius:
                                            BorderRadius.circular(999),
                                      ),
                                      child: Text(
                                        '$w%',
                                        style: TextStyle(
                                          color: selected
                                              ? scheme.onPrimary
                                              : scheme.onSurface,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ),
                                  ),
                                  child: Center(
                                    child: Text(
                                      '$w%',
                                      style: TextStyle(
                                        color: selected
                                            ? scheme.primary
                                            : scheme.onSurface,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            );
                          }).toList(),
                        ),
                        const SizedBox(height: 20),
                        Row(
                          children: [
                            RealGlassActionButton(
                              prefs: _prefs,
                              borderRadius: 999,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 8,
                              ),
                              tintColor: scheme.error.withValues(alpha: 0.22),
                              onTap: () {
                                setState(() {
                                  if (index < _ghostGrades.length) {
                                    _ghostGrades.removeAt(index);
                                  }
                                });
                                Navigator.of(dialogCtx).pop();
                              },
                              fallback: TextButton.icon(
                                onPressed: () {
                                  setState(() {
                                    if (index < _ghostGrades.length) {
                                      _ghostGrades.removeAt(index);
                                    }
                                  });
                                  Navigator.of(dialogCtx).pop();
                                },
                                icon: Icon(
                                  Icons.delete_outline_rounded,
                                  size: 17,
                                  color: scheme.error,
                                ),
                                label: Text(
                                  uwuLabel(
                                    'Törlés',
                                    enabled: _prefs.uwuModeEnabled,
                                  ),
                                  style: TextStyle(color: scheme.error),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.delete_outline_rounded,
                                    size: 17,
                                    color: scheme.error,
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    uwuLabel(
                                      'Törlés',
                                      enabled: _prefs.uwuModeEnabled,
                                    ),
                                    style: TextStyle(
                                      color: scheme.error,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const Spacer(),
                            RealGlassActionButton(
                              prefs: _prefs,
                              borderRadius: 999,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 8,
                              ),
                              onTap: () => Navigator.of(dialogCtx).pop(),
                              fallback: TextButton(
                                onPressed: () => Navigator.of(dialogCtx).pop(),
                                child: Text(
                                  uwuLabel(
                                    'Mégse',
                                    enabled: _prefs.uwuModeEnabled,
                                  ),
                                ),
                              ),
                              child: Text(
                                uwuLabel(
                                  'Mégse',
                                  enabled: _prefs.uwuModeEnabled,
                                ),
                                style: TextStyle(
                                  color: scheme.onSurface,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            RealGlassActionButton(
                              prefs: _prefs,
                              borderRadius: 999,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 9,
                              ),
                              tintColor: scheme.primary.withValues(alpha: 0.34),
                              onTap: () {
                                setState(() {
                                  if (index < _ghostGrades.length) {
                                    _ghostGrades[index] = GhostGrade(
                                      value: draftValue,
                                      weightPercentage: draftWeight,
                                    );
                                  }
                                });
                                Navigator.of(dialogCtx).pop();
                              },
                              fallback: FilledButton(
                                onPressed: () {
                                  setState(() {
                                    if (index < _ghostGrades.length) {
                                      _ghostGrades[index] = GhostGrade(
                                        value: draftValue,
                                        weightPercentage: draftWeight,
                                      );
                                    }
                                  });
                                  Navigator.of(dialogCtx).pop();
                                },
                                child: Text(
                                  uwuLabel(
                                    'Mentés',
                                    enabled: _prefs.uwuModeEnabled,
                                  ),
                                ),
                              ),
                              child: Text(
                                uwuLabel(
                                  'Mentés',
                                  enabled: _prefs.uwuModeEnabled,
                                ),
                                style: TextStyle(
                                  color: scheme.onSurface,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (closeMode.showBottomButton) ...[
                          const SizedBox(height: 12),
                          PopupBottomCloseButton(
                            onTap: () => Navigator.of(dialogCtx).pop(),
                            uwuEnabled: _prefs.uwuModeEnabled,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
            );
          },
        );
      },
    );
  }

  Future<void> _openScholarshipTargetPicker(double? baseOverallAvg) async {
    HapticFeedback.lightImpact();
    final resolved = SubjectGradeSummary.resolveScholarshipTarget(
      baseOverallAvg,
      _prefs,
    );
    final currentIdx = resolved.tierIndex;
    final chosenTierIdx = await showFloatingGlassSheet<int>(
      context: context,
      prefs: _prefs,
      barrierColor: resolveSoftBlurBarrierColor(context, prefs: _prefs),
      builder: (sheetCtx) {
        final theme = Theme.of(sheetCtx);
        final scheme = theme.colorScheme;
        final isDark = theme.brightness == Brightness.dark;
        final closeMode = _prefs.modalCloseMode;
        return Align(
          alignment: Alignment.bottomCenter,
          heightFactor: 1.0,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: 520,
              maxHeight: MediaQuery.sizeOf(sheetCtx).height * 0.72,
            ),
            child: FrostedBottomSheetSurface(
              prefs: _prefs,
              showDragHandle: true,
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          uwuLabel(
                            'Ösztöndíj célátlag',
                            enabled: _prefs.uwuModeEnabled,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.3,
                          ),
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
                  const SizedBox(height: 12),
                  for (int idx = 0; idx < ScholarshipTier.tiers.length; idx++) ...[
                    () {
                      final tier = ScholarshipTier.tiers[idx];
                      final isSel = currentIdx == idx;
                      final amountLabel =
                          '${ScholarshipTier.formatForint(tier.estimatedMonthlyForint)} Ft/hó';
                      return Padding(
                        padding: EdgeInsets.only(
                          bottom:
                              idx < ScholarshipTier.tiers.length - 1 ? 8 : 0,
                        ),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(14),
                          onTap: () {
                            HapticFeedback.selectionClick();
                            Navigator.of(sheetCtx).pop(idx);
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 12,
                            ),
                            decoration: BoxDecoration(
                              color: isSel
                                  ? scheme.primary.withValues(alpha: 0.14)
                                  : scheme.onSurface.withValues(
                                      alpha: isDark ? 0.05 : 0.035,
                                    ),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: isSel
                                    ? scheme.primary.withValues(alpha: 0.65)
                                    : scheme.onSurface.withValues(
                                        alpha: isDark ? 0.09 : 0.08,
                                      ),
                              ),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    tier.rangeLabel,
                                    style: TextStyle(
                                      fontSize: 14.5,
                                      fontWeight: FontWeight.w700,
                                      color: isSel
                                          ? scheme.primary
                                          : scheme.onSurface,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                ),
                                Text(
                                  amountLabel,
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                    color: isSel
                                        ? scheme.primary
                                        : scheme.onSurface
                                            .withValues(alpha: 0.72),
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                                if (isSel) ...[
                                  const SizedBox(width: 8),
                                  Icon(
                                    Icons.check_rounded,
                                    size: 18,
                                    color: scheme.primary,
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      );
                    }(),
                  ],
                  if (closeMode.showBottomButton) ...[
                    const SizedBox(height: 14),
                    PopupBottomCloseButton(
                      onTap: () => Navigator.of(sheetCtx).pop(),
                      uwuEnabled: _prefs.uwuModeEnabled,
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );

    if (!mounted || chosenTierIdx == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final tier = ScholarshipTier.tiers[chosenTierIdx];
      _updatePrefs(
        _prefs.withExtras({
          'scholarshipTargetTierIdx': chosenTierIdx,
          'scholarshipTargetAverage': tier.minAverage,
        }),
      );
    });
  }

  Future<void> _openSubjectCustomizationModal() async {
    HapticFeedback.lightImpact();
    final subjectKey = widget.summary.heroId;
    final currentCustomName =
        _prefs.subjectCustomNames[subjectKey] ??
            _prefs.subjectCustomNames[widget.summary.subjectName] ??
            '';
    final primaryTeacher = widget.summary.grades.isNotEmpty
        ? widget.summary.grades.first.teacher.trim()
        : '';
    final currentTeacherRename = primaryTeacher.isNotEmpty
        ? (_prefs.teacherCustomNames[primaryTeacher] ?? '')
        : '';
    final currentRounding = _prefs.roundingForSubject(
      subjectKey,
      widget.summary.subjectName,
    );
    final selectedColor = _prefs.subjectCustomColors[subjectKey] ??
        _prefs.subjectCustomColors[widget.summary.subjectName];

    final result = await showFloatingGlassSheet<_SubjectCustomizationResult>(
      context: context,
      prefs: _prefs,
      barrierColor: resolveSoftBlurBarrierColor(context, prefs: _prefs),
      builder: (sheetContext) {
        return _SubjectCustomizationSheet(
          prefs: _prefs,
          subjectName: widget.summary.subjectName,
          primaryTeacher: primaryTeacher,
          initialCustomName: currentCustomName,
          initialTeacherRename: currentTeacherRename,
          initialRounding: currentRounding,
          defaultRounding: _prefs.roundingConfig,
          initialColor: selectedColor,
        );
      },
    );

    if (!mounted || result == null) return;
    // Defer provider/inherited theme mutations until the modal OverlayEntry
    // deactivation frame has fully completed.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _applySubjectCustomizationResult(
        result,
        subjectKey: subjectKey,
        primaryTeacher: primaryTeacher,
      );
    });
  }

  void _applySubjectCustomizationResult(
    _SubjectCustomizationResult result, {
    required String subjectKey,
    required String primaryTeacher,
  }) {
    final nextSubjNames = Map<String, String>.from(_prefs.subjectCustomNames);
    if (result.customSubjectName.isEmpty) {
      nextSubjNames.remove(subjectKey);
      nextSubjNames.remove(widget.summary.subjectName);
    } else {
      nextSubjNames[subjectKey] = result.customSubjectName;
      nextSubjNames[widget.summary.subjectName] = result.customSubjectName;
    }

    final nextTeacherNames =
        Map<String, String>.from(_prefs.teacherCustomNames);
    if (primaryTeacher.isNotEmpty) {
      if (result.customTeacherName.isEmpty) {
        nextTeacherNames.remove(primaryTeacher);
      } else {
        nextTeacherNames[primaryTeacher] = result.customTeacherName;
      }
    }

    final nextSubjColors = Map<String, int>.from(_prefs.subjectCustomColors);
    if (result.selectedColor == null) {
      nextSubjColors.remove(subjectKey);
      nextSubjColors.remove(widget.summary.subjectName);
    } else {
      nextSubjColors[subjectKey] = result.selectedColor!;
    }

    final nextSubjRounding = Map<String, GradeRoundingConfig>.from(
      _prefs.subjectRoundingOverrides,
    );
    nextSubjRounding[subjectKey] = result.rounding;

    _updatePrefs(
      _prefs.copyWith(
        subjectCustomNames: nextSubjNames,
        teacherCustomNames: nextTeacherNames,
        subjectCustomColors: nextSubjColors,
        subjectRoundingOverrides: nextSubjRounding,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final bottomSafePadding = MediaQuery.of(context).padding.bottom +
        (widget.embeddedInLandscape ? 18 : 48);

    final subjectKey = widget.summary.heroId;
    final subjectRounding = _prefs.roundingForSubject(
      subjectKey,
      widget.summary.subjectName,
    );
    final displaySubjectName = _prefs.resolveSubjectName(
      widget.summary.subjectName,
      widget.summary.subjectUid,
    );
    final customSubjColor = _prefs.customColorForSubject(
      subjectKey,
      widget.summary.subjectName,
    );

    final baseAvg = widget.summary.weightedAverage ??
        SubjectGradeSummary.computeWeightedAverage(widget.summary.grades);
    final simAvg = SubjectGradeSummary.computeWeightedAverage(
      widget.summary.grades,
      _ghostGrades,
    );
    final activeAvg = _ghostGrades.isNotEmpty ? simAvg : baseAvg;
    final roundedStanding = activeAvg != null
        ? subjectRounding.evaluateRoundedGrade(activeAvg)
        : null;
    final avgColor = customSubjColor ??
        (roundedStanding != null
            ? OledTheme.gradeColor(roundedStanding, _prefs)
            : scheme.primary);

    final effectiveSubjects = widget.allSubjects.isNotEmpty
        ? widget.allSubjects
        : [widget.summary];
    final baseOverallAvg = SubjectGradeSummary.computeOverallSubjectAverage(
      effectiveSubjects,
      prefs: _prefs,
      allow200Weight: _prefs.calcAllow200Weight,
    );
    final simSubjectAvgForOverall = _ghostGrades.isEmpty
        ? null
        : SubjectGradeSummary.computeWeightedAverage(
            widget.summary.grades,
            _ghostGrades,
            _prefs.calcAllow200Weight,
          );
    final simOverallAvg = _ghostGrades.isEmpty
        ? baseOverallAvg
        : SubjectGradeSummary.computeSimulatedOverallAverage(
            effectiveSubjects,
            simulatedSubject: widget.summary,
            simulatedSubjectRawAverage: simSubjectAvgForOverall,
            prefs: _prefs,
            allow200Weight: _prefs.calcAllow200Weight,
          );
    final activeOverallAvg = _ghostGrades.isNotEmpty ? simOverallAvg : baseOverallAvg;
    final overallDelta = (baseOverallAvg != null && activeOverallAvg != null)
        ? (activeOverallAvg - baseOverallAvg)
        : null;
    final subjectDelta = (baseAvg != null && activeAvg != null)
        ? (activeAvg - baseAvg)
        : null;
    final scholarshipTarget = SubjectGradeSummary.resolveScholarshipTarget(
      baseOverallAvg,
      _prefs,
    );

    final targetThreshold = subjectRounding.thresholdForGrade(_targetGrade);
    final neededPlan100 = SubjectGradeSummary.calculate100PercentNeededPlan(
      currentGrades: widget.summary.grades,
      ghostGrades: _ghostGrades,
      targetThreshold: targetThreshold,
      allow200Weight: _prefs.calcAllow200Weight,
    );

    final subjectHeroTag = widget.summary.uniqueHeroTag;
    final gradeImpacts = SubjectGradeSummary.computeChronologicalGradeImpacts(
      widget.summary.grades,
    );

    final detailBody = VerticalScrollEdgeFades(
      prefs: _prefs,
      topHeaderHeight: 0.0,
      topFeatherHeight: 0.0,
      bottomFadeHeight: (widget.embeddedInLandscape ||
              TintaLiquidGlassManager.isRealGlassActive(_prefs))
          ? 0.0
          : 36.0,
      scrollDrivenTopFeather: false,
      child: CustomScrollView(
        scrollCacheExtent: const ScrollCacheExtent.pixels(1200),
        physics: const BouncingScrollPhysics(
          parent: AlwaysScrollableScrollPhysics(),
        ),
        slivers: [
          SliverPadding(
            padding: EdgeInsets.only(top: _prefs.minimalistModeEnabled ? 6 : 12),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (widget.embeddedInLandscape)
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                        MinimalistTokens.of(_prefs).horizontalPagePadding,
                        0,
                        MinimalistTokens.of(_prefs).horizontalPagePadding - 6,
                        8,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              uwuLabel(
                                displaySubjectName,
                                enabled: _prefs.uwuModeEnabled,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: uwuLabel(
                              'Tantárgy testreszabása',
                              enabled: _prefs.uwuModeEnabled,
                            ),
                            onPressed: _openSubjectCustomizationModal,
                            icon: const Icon(Icons.tune_rounded, size: 20),
                          ),
                        ],
                      ),
                    ),
                  Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal:
                          MinimalistTokens.of(_prefs).horizontalPagePadding,
                    ),
                    child: () {
                      final min = MinimalistTokens.of(_prefs);
                      final isRealGlass =
                          TintaLiquidGlassManager.isRealGlassActive(_prefs);
                      final cardSurface = OledTheme.groupedSurface(
                        scheme,
                        theme.brightness,
                        isRealGlass: isRealGlass,
                      );
                      final cardBorder = OledTheme.groupedBorder(
                        theme.brightness,
                        isRealGlass: isRealGlass,
                      );
                      final avgFg = OledTheme.semanticForeground(
                        avgColor,
                        theme.brightness,
                      );
                      final headerCard = AnimatedContainer(
                        duration: const Duration(milliseconds: 240),
                        padding: EdgeInsets.all(
                          min.enabled ? 11 : 18,
                        ),
                        decoration: BoxDecoration(
                          color: cardSurface,
                          borderRadius:
                              min.enabled ? min.cardRadius : OledTheme.cardRadius,
                          border: Border.all(
                            color: cardBorder,
                            width: 1.0,
                          ),
                        ),
                        child: SingleChildScrollView(
                          physics: const NeverScrollableScrollPhysics(),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              Expanded(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      uwuLabel(
                                        displaySubjectName,
                                        enabled: _prefs.uwuModeEnabled,
                                      ),
                                      style: (min.enabled
                                              ? theme.textTheme.titleSmall
                                              : theme.textTheme.titleMedium)
                                          ?.copyWith(
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      uwuLabel(
                                        roundedStanding != null
                                            ? '$roundedStanding (${widget.summary.grades.length} db jegy)'
                                            : '${widget.summary.grades.length} rögzített értékelés',
                                        enabled: _prefs.uwuModeEnabled,
                                      ),
                                      style: theme.textTheme.bodySmall?.copyWith(
                                        fontSize: min.enabled ? 11.5 : null,
                                        color: scheme.onSurface
                                            .withValues(alpha: 0.72),
                                      ),
                                    ),
                                    if (_prefs.showClassAverages &&
                                        widget.classAverage != null) ...[
                                      const SizedBox(height: 5),
                                      Container(
                                        key: const ValueKey<String>(
                                          'subject-class-average-badge',
                                        ),
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 2.5,
                                        ),
                                        decoration: BoxDecoration(
                                          color: (theme.brightness ==
                                                      Brightness.dark
                                                  ? const Color(0xFF38BDF8)
                                                  : const Color(0xFF0284C7))
                                              .withValues(alpha: 0.14),
                                          borderRadius:
                                              BorderRadius.circular(999),
                                          border: Border.all(
                                            color: (theme.brightness ==
                                                        Brightness.dark
                                                    ? const Color(0xFF38BDF8)
                                                    : const Color(0xFF0284C7))
                                                .withValues(alpha: 0.32),
                                          ),
                                        ),
                                        child: Text(
                                          uwuLabel(
                                            'Osztályátlag: ${widget.classAverage!.toStringAsFixed(2)}',
                                            enabled: _prefs.uwuModeEnabled,
                                          ),
                                          style: theme.textTheme.labelSmall
                                              ?.copyWith(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w800,
                                            color: theme.brightness ==
                                                    Brightness.dark
                                                ? const Color(0xFF38BDF8)
                                                : const Color(0xFF0284C7),
                                            fontFeatures: const [
                                              FontFeature.tabularFigures(),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ],
                                    if (_ghostGrades.isNotEmpty &&
                                        baseAvg != null) ...[
                                      const SizedBox(height: 3),
                                      Text(
                                        uwuLabel(
                                          'Eredeti átlag: ${baseAvg.toStringAsFixed(2)} • +${_ghostGrades.length} tervezett jegy',
                                          enabled: _prefs.uwuModeEnabled,
                                        ),
                                        style:
                                            theme.textTheme.labelSmall?.copyWith(
                                          color: OledTheme.semanticForeground(
                                            scheme.primary,
                                            theme.brightness,
                                          ),
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                              const SizedBox(width: 16),
                              activeAvg != null
                                  ? AnimatedNumberText(
                                      value: activeAvg,
                                      fractionDigits: 2,
                                      style: TextStyle(
                                        fontSize: min.enabled ? 28.0 : 30.0,
                                        fontWeight: FontWeight.w700,
                                        color: avgFg,
                                        height: 1.0,
                                        letterSpacing: -0.5,
                                        fontFeatures: const [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    )
                                  : Text(
                                      '-',
                                      style: TextStyle(
                                        fontSize: min.enabled ? 28.0 : 30.0,
                                        fontWeight: FontWeight.w700,
                                        color: avgFg,
                                        height: 1.0,
                                        fontFeatures: const [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    ),
                            ],
                          ),
                        ),
                      );
                      return (widget.embeddedInLandscape || isIOSPlatform)
                          ? headerCard
                          : Hero(
                              tag: subjectHeroTag,
                              child: Material(
                                type: MaterialType.transparency,
                                child: headerCard,
                              ),
                            );
                    }(),
                  ),
                  SizedBox(height: _prefs.minimalistModeEnabled ? 8 : 16),
                  _buildSubjectSimulatorCard(
                    theme,
                    scheme,
                    displaySubjectName: displaySubjectName,
                    activeSubjectAvg: activeAvg,
                    roundedSubjectStanding: roundedStanding,
                    subjectDelta: subjectDelta,
                    baseOverallAvg: baseOverallAvg,
                    activeOverallAvg: activeOverallAvg,
                    overallDelta: overallDelta,
                    scholarshipTarget: scholarshipTarget,
                    targetThreshold: targetThreshold,
                    neededPlan100: neededPlan100,
                  ).staggeredEntrance(0),
                  if (widget.summary.grades.any(
                    (g) => g.numericValue != null,
                  )) ...[
                    SizedBox(height: _prefs.minimalistModeEnabled ? 8 : 14),
                    Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal:
                            MinimalistTokens.of(_prefs).horizontalPagePadding,
                      ),
                      child: SubjectGradeTrendChart(
                        grades: widget.summary.grades,
                        prefs: _prefs,
                        average: activeAvg,
                        classAverage: _prefs.showClassAverages
                            ? widget.classAverage
                            : null,
                      ),
                    ),
                  ],
                  SizedBox(height: _prefs.minimalistModeEnabled ? 10 : 20),
                  Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal:
                          MinimalistTokens.of(_prefs).horizontalPagePadding,
                    ),
                    child: Text(
                      uwuLabel(
                        'Rögzített jegyek',
                        enabled: _prefs.uwuModeEnabled,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontSize: _prefs.minimalistModeEnabled ? 12 : null,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  SizedBox(height: _prefs.minimalistModeEnabled ? 5 : 10),
                ],
              ),
            ),
          ),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(
              MinimalistTokens.of(_prefs).horizontalPagePadding,
              0,
              MinimalistTokens.of(_prefs).horizontalPagePadding,
              bottomSafePadding,
            ),
            sliver: SliverToBoxAdapter(
              child: widget.summary.grades.isEmpty
                  ? const SizedBox.shrink()
                  : () {
                      final min = MinimalistTokens.of(_prefs);
                      final isRealGlass =
                          TintaLiquidGlassManager.isRealGlassActive(_prefs);
                      final groupSurface = OledTheme.groupedSurface(
                        scheme,
                        theme.brightness,
                        isRealGlass: isRealGlass,
                      );
                      final groupBorder = OledTheme.groupedBorder(
                        theme.brightness,
                        isRealGlass: isRealGlass,
                      );
                      final dividerColor =
                          OledTheme.groupedDivider(theme.brightness);
                      return Container(
                        key: const ValueKey<String>('subject-grades-grouped-card'),
                        decoration: BoxDecoration(
                          color: groupSurface,
                          borderRadius: min.enabled
                              ? min.cardRadius
                              : OledTheme.cardRadius,
                          border: Border.all(
                            color: groupBorder,
                            width: 1.0,
                          ),
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(
                            (min.enabled ? 12.0 : 20.0) - 1.0,
                          ),
                          child: Material(
                            type: MaterialType.transparency,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                for (int idx = 0;
                                    idx < widget.summary.grades.length;
                                    idx++) ...[
                                  if (idx > 0)
                                    Divider(
                                      height: 1,
                                      thickness: 1.0,
                                      indent: min.enabled ? 46 : 64,
                                      endIndent: 14,
                                      color: dividerColor,
                                    ),
                                  RepaintBoundary(
                                    child: _buildGradeDetailCard(
                                      context,
                                      theme,
                                      scheme,
                                      widget.summary.grades[idx],
                                      impactDelta: gradeImpacts[
                                          SubjectGradeSummary.gradeImpactKey(
                                        widget.summary.grades[idx],
                                      )],
                                      grouped: true,
                                    ).staggeredEntrance(idx < 8 ? idx + 1 : 8),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      );
                    }(),
            ),
          ),
        ],
      ),
    );
    if (widget.embeddedInLandscape) {
      return Material(
        type: MaterialType.transparency,
        child: detailBody,
      );
    }
    return Scaffold(
      appBar: AppBar(
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        title: Text(uwuLabel(displaySubjectName, enabled: _prefs.uwuModeEnabled)),
        actions: [
          IconButton(
            tooltip: uwuLabel(
              'Tantárgy testreszabása',
              enabled: _prefs.uwuModeEnabled,
            ),
            onPressed: _openSubjectCustomizationModal,
            icon: const Icon(Icons.tune_rounded),
          ),
        ],
      ),
      body: ScrollReactiveTopEdgeFadeWrapper(
        scrimKey: const ValueKey<String>('subject-detail-top-edge-fade-scrim'),
        totalHeight: 22.0,
        child: detailBody,
      ),
    );
  }

  Widget _buildDeltaPill(
    ThemeData theme,
    ColorScheme scheme,
    double? delta,
  ) {
    final val = delta ?? 0.0;
    final isDark = theme.brightness == Brightness.dark;
    final isPositive = val > 0.0049;
    final isNegative = val < -0.0049;
    final rawColor = isPositive
        ? (isDark ? const Color(0xFF10B981) : Colors.green.shade700)
        : isNegative
            ? (isDark ? const Color(0xFFEF5350) : Colors.red.shade700)
            : scheme.onSurface.withValues(alpha: 0.65);
    final isNeutral = !isPositive && !isNegative;
    final fg = isNeutral
        ? rawColor
        : OledTheme.semanticForeground(rawColor, theme.brightness);
    final bg = isNeutral
        ? scheme.onSurface.withValues(alpha: isDark ? 0.08 : 0.06)
        : OledTheme.tonalBadgeBackground(rawColor, theme.brightness);
    final border = isNeutral
        ? scheme.onSurface.withValues(alpha: isDark ? 0.14 : 0.12)
        : OledTheme.tonalBadgeBorder(rawColor, theme.brightness);
    final label = isPositive
        ? '+${val.toStringAsFixed(2)}'
        : isNegative
            ? val.toStringAsFixed(2)
            : '0.00';
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: border, width: 1.0),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w800,
          color: fg,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }

  Widget _buildSubjectSimulatorCard(
    ThemeData theme,
    ColorScheme scheme, {
    required String displaySubjectName,
    required double? activeSubjectAvg,
    required int? roundedSubjectStanding,
    required double? subjectDelta,
    required double? baseOverallAvg,
    required double? activeOverallAvg,
    required double? overallDelta,
    required ({double targetAverage, ScholarshipTier? tier, int tierIndex})
        scholarshipTarget,
    required double targetThreshold,
    required ({
      bool isReached,
      ({int gradeValue, int count})? lowestOption,
      ({int gradeValue, int count})? fasterFiveOption,
    }) neededPlan100,
  }) {
    final isDark = theme.brightness == Brightness.dark;
    final min = MinimalistTokens.of(_prefs);
    final isRealGlass = TintaLiquidGlassManager.isRealGlassActive(_prefs);
    final cardSurface = OledTheme.groupedSurface(
      scheme,
      theme.brightness,
      isRealGlass: isRealGlass,
    );
    final cardBorder = OledTheme.groupedBorder(
      theme.brightness,
      isRealGlass: isRealGlass,
    );
    final dividerColor = OledTheme.groupedDivider(theme.brightness);
    final cardRadius = min.enabled ? min.cardRadius : OledTheme.cardRadius;

    final targetAvg = scholarshipTarget.targetAverage;
    final isScholarshipReached =
        activeOverallAvg != null && (activeOverallAvg + 1e-6) >= targetAvg;
    final scholarshipGap = activeOverallAvg != null
        ? (targetAvg - activeOverallAvg).clamp(0.0, 5.0)
        : targetAvg;
    final rawScholarshipAccent = isScholarshipReached
        ? (isDark ? const Color(0xFF10B981) : Colors.green.shade700)
        : (isDark ? const Color(0xFFF59E0B) : Colors.orange.shade800);
    final scholarshipAccent = OledTheme.semanticForeground(
      rawScholarshipAccent,
      theme.brightness,
    );
    final scholarshipStatusText = isScholarshipReached
        ? 'Elérted a kitűzött ${targetAvg.toStringAsFixed(2)}-es ösztöndíj célt!'
        : 'Cél: ${targetAvg.toStringAsFixed(2)} • Még +${scholarshipGap.toStringAsFixed(2)} kell';
    final overallColor = activeOverallAvg != null
        ? OledTheme.averageColor(activeOverallAvg, _prefs)
        : scheme.primary;
    final overallFg =
        OledTheme.semanticForeground(overallColor, theme.brightness);
    final subjectTileColor = roundedSubjectStanding != null
        ? OledTheme.gradeColor(roundedSubjectStanding, _prefs)
        : scheme.primary;
    final subjectTileFg =
        OledTheme.semanticForeground(subjectTileColor, theme.brightness);
    final targetGradeColor = OledTheme.gradeColor(_targetGrade, _prefs);
    final targetGradeFg =
        OledTheme.semanticForeground(targetGradeColor, theme.brightness);
    final primaryFg =
        OledTheme.semanticForeground(scheme.primary, theme.brightness);

    Widget pill<T>({
      required String label,
      required bool selected,
      required VoidCallback onTap,
      Color? accent,
    }) {
      final color = accent ?? scheme.primary;
      final pillBg = OledTheme.tonalBadgeBackground(color, theme.brightness);
      final pillFg = OledTheme.semanticForeground(color, theme.brightness);
      final pillBorder = OledTheme.tonalBadgeBorder(color, theme.brightness);
      return Expanded(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            HapticFeedback.selectionClick();
            onTap();
          },
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            height: 34,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: selected ? pillBg : Colors.transparent,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: selected ? pillBorder : Colors.transparent,
                width: 1.0,
              ),
            ),
            child: Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w800,
                color: selected
                    ? pillFg
                    : scheme.onSurface.withValues(alpha: 0.68),
              ),
            ),
          ),
        ),
      );
    }

    Widget segmented(List<Widget> children) => Container(
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            color: scheme.onSurface.withValues(alpha: isDark ? 0.05 : 0.045),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: dividerColor,
              width: 1.0,
            ),
          ),
          child: Row(children: children),
        );

    final lowestOption = neededPlan100.lowestOption;
    final fasterFive = neededPlan100.fasterFiveOption;
    final String needText;
    if (neededPlan100.isReached) {
      needText =
          'Elérted a kitűzött jegyet: $_targetGrade (küszöb: ${targetThreshold.toStringAsFixed(2)})!';
    } else if (lowestOption != null && fasterFive != null) {
      needText =
          'Még ${fasterFive.count} db ${SubjectGradeSummary.hungarianGradeLabel(fasterFive.gradeValue)} (100%) vagy ${lowestOption.count} db ${SubjectGradeSummary.hungarianGradeLabel(lowestOption.gradeValue)} (100%) kell (cél: ${targetThreshold.toStringAsFixed(2)})';
    } else if (lowestOption != null) {
      needText =
          'Még ${lowestOption.count} db ${SubjectGradeSummary.hungarianGradeLabel(lowestOption.gradeValue)} (100%) kell (cél: ${targetThreshold.toStringAsFixed(2)})';
    } else {
      needText =
          'A célátlag (${targetThreshold.toStringAsFixed(2)}) 100%-os jegyekkel nem érhető el belátható számmal.';
    }

    final showImpactSummary = _showGhostSimulator || _ghostGrades.isNotEmpty;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.symmetric(horizontal: min.horizontalPagePadding),
            child: Container(
              decoration: BoxDecoration(
                color: cardSurface,
                borderRadius: cardRadius,
                border: Border.all(color: cardBorder, width: 1.0),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(
                  (min.enabled ? 12.0 : 20.0) - 1.0,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Row(
                            children: [
                              Container(
                                width: 28,
                                height: 28,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: OledTheme.tonalBadgeBackground(
                                    targetGradeColor,
                                    theme.brightness,
                                  ),
                                  borderRadius: BorderRadius.circular(9),
                                  border: Border.all(
                                    color: OledTheme.tonalBadgeBorder(
                                      targetGradeColor,
                                      theme.brightness,
                                    ),
                                    width: 1.0,
                                  ),
                                ),
                                child: Icon(
                                  Icons.flag_circle_rounded,
                                  size: 16,
                                  color: targetGradeFg,
                                ),
                              ),
                              const SizedBox(width: 9),
                              Expanded(
                                child: Text(
                                  uwuLabel(
                                    'Cél érdemjegy',
                                    enabled: _prefs.uwuModeEnabled,
                                  ),
                                  style: theme.textTheme.titleSmall?.copyWith(
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: scheme.onSurface.withValues(
                                    alpha: isDark ? 0.06 : 0.05,
                                  ),
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(
                                    color: dividerColor,
                                    width: 1.0,
                                  ),
                                ),
                                child: Text(
                                  uwuLabel(
                                    'Küszöb: ${targetThreshold.toStringAsFixed(2)}',
                                    enabled: _prefs.uwuModeEnabled,
                                  ),
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color:
                                        scheme.onSurface.withValues(alpha: 0.7),
                                    fontWeight: FontWeight.w700,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 11),
                          if (isIOSPlatform ||
                              TintaLiquidGlassManager.isRealGlassActive(_prefs))
                            LiquidBubbleTabBar(
                              height: isIOSPlatform ? 44.0 : 38,
                              fontSize: isIOSPlatform ? 13.0 : 12.5,
                              padding: EdgeInsets.zero,
                              equalFlex: true,
                              liquidGlassEnabled: true,
                              realGlassStyle: RealGlassBarStyle.borderlessLens,
                              selectedIndex: (_targetGrade - 2).clamp(0, 3),
                              onSelected: (i) =>
                                  setState(() => _targetGrade = i + 2),
                              items: const [
                                LiquidBubbleTabItem(label: '2'),
                                LiquidBubbleTabItem(label: '3'),
                                LiquidBubbleTabItem(label: '4'),
                                LiquidBubbleTabItem(label: '5'),
                              ],
                            )
                          else
                            segmented([
                              for (final g in [2, 3, 4, 5])
                                pill<int>(
                                  label: '$g',
                                  selected: _targetGrade == g,
                                  accent: OledTheme.gradeColor(g, _prefs),
                                  onTap: () => setState(() => _targetGrade = g),
                                ),
                            ]),
                          const SizedBox(height: 10),
                          AnimatedSwitcher(
                            duration: const Duration(milliseconds: 200),
                            child: Text(
                              uwu(needText, enabled: _prefs.uwuModeEnabled),
                              key: ValueKey(needText),
                              style: theme.textTheme.bodySmall?.copyWith(
                                fontWeight: FontWeight.w600,
                                color: neededPlan100.isReached
                                    ? OledTheme.semanticForeground(
                                        const Color(0xFF10B981),
                                        theme.brightness,
                                      )
                                    : scheme.onSurface.withValues(alpha: 0.82),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Divider(height: 1, thickness: 1.0, color: dividerColor),
                    Material(
                      type: MaterialType.transparency,
                      child: InkWell(
                        onTap: () {
                          HapticFeedback.selectionClick();
                          setState(() =>
                              _showGhostSimulator = !_showGhostSimulator);
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 12,
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 28,
                                height: 28,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: OledTheme.tonalBadgeBackground(
                                    scheme.primary,
                                    theme.brightness,
                                  ),
                                  borderRadius: BorderRadius.circular(9),
                                  border: Border.all(
                                    color: OledTheme.tonalBadgeBorder(
                                      scheme.primary,
                                      theme.brightness,
                                    ),
                                    width: 1.0,
                                  ),
                                ),
                                child: Icon(
                                  Icons.auto_fix_high_rounded,
                                  size: 16,
                                  color: primaryFg,
                                ),
                              ),
                              const SizedBox(width: 9),
                              Expanded(
                                child: Text(
                                  uwuLabel(
                                    _ghostGrades.isEmpty
                                        ? 'Átlagszámoló'
                                        : 'Átlagszámoló (${_ghostGrades.length})',
                                    enabled: _prefs.uwuModeEnabled,
                                  ),
                                  style: theme.textTheme.labelLarge?.copyWith(
                                    fontWeight: FontWeight.w800,
                                    color: showImpactSummary
                                        ? primaryFg
                                        : scheme.onSurface,
                                  ),
                                ),
                              ),
                              if (_ghostGrades.isNotEmpty) ...[
                                GestureDetector(
                                  onTap: () {
                                    HapticFeedback.lightImpact();
                                    setState(() => _ghostGrades.clear());
                                  },
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 9,
                                      vertical: 4,
                                    ),
                                    decoration: BoxDecoration(
                                      color: OledTheme.tonalBadgeBackground(
                                        scheme.primary,
                                        theme.brightness,
                                      ),
                                      borderRadius: BorderRadius.circular(999),
                                      border: Border.all(
                                        color: OledTheme.tonalBadgeBorder(
                                          scheme.primary,
                                          theme.brightness,
                                        ),
                                        width: 1.0,
                                      ),
                                    ),
                                    child: Text(
                                      uwuLabel(
                                        'Alaphelyzet',
                                        enabled: _prefs.uwuModeEnabled,
                                      ),
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: primaryFg,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                              ],
                              AnimatedRotation(
                                turns: _showGhostSimulator ? 0.5 : 0.0,
                                duration: const Duration(milliseconds: 240),
                                curve: Curves.easeOutCubic,
                                child: Icon(
                                  Icons.keyboard_arrow_down_rounded,
                                  size: 20,
                                  color: scheme.onSurface
                                      .withValues(alpha: 0.72),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    ClipRect(
                      child: AnimatedSize(
                        duration: const Duration(milliseconds: 260),
                        curve: Curves.easeOutCubic,
                        alignment: Alignment.topCenter,
                        child: !showImpactSummary
                            ? const SizedBox(width: double.infinity)
                            : AnimatedOpacity(
                                opacity: showImpactSummary ? 1.0 : 0.0,
                                duration: const Duration(milliseconds: 220),
                                curve: Curves.easeOutCubic,
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    Divider(
                                      height: 1,
                                      thickness: 1.0,
                                      color: dividerColor,
                                    ),
                                    Padding(
                                      padding: const EdgeInsets.fromLTRB(
                                        14,
                                        12,
                                        14,
                                        14,
                                      ),
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: [
                                          IntrinsicHeight(
                                            child: Row(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.stretch,
                                              children: [
                                                Expanded(
                                                  child: Container(
                                                    padding:
                                                        const EdgeInsets.all(
                                                            12),
                                                    decoration: BoxDecoration(
                                                      color: OledTheme
                                                          .tonalBadgeBackground(
                                                        subjectTileColor,
                                                        theme.brightness,
                                                      ),
                                                      borderRadius:
                                                          OledTheme.badgeRadius,
                                                      border: Border.all(
                                                        color: OledTheme
                                                            .tonalBadgeBorder(
                                                          subjectTileColor,
                                                          theme.brightness,
                                                        ),
                                                        width: 1.0,
                                                      ),
                                                    ),
                                                    child: Column(
                                                      crossAxisAlignment:
                                                          CrossAxisAlignment
                                                              .start,
                                                      mainAxisSize:
                                                          MainAxisSize.min,
                                                      children: [
                                                        Text(
                                                          uwuLabel(
                                                            'Tantárgyi átlag',
                                                            enabled: _prefs
                                                                .uwuModeEnabled,
                                                          ),
                                                          maxLines: 1,
                                                          overflow: TextOverflow
                                                              .ellipsis,
                                                          style: theme.textTheme
                                                              .labelSmall
                                                              ?.copyWith(
                                                            color: scheme
                                                                .onSurface
                                                                .withValues(
                                                              alpha: 0.72,
                                                            ),
                                                            fontWeight:
                                                                FontWeight.w700,
                                                          ),
                                                        ),
                                                        const SizedBox(
                                                            height: 6),
                                                        Row(
                                                          crossAxisAlignment:
                                                              CrossAxisAlignment
                                                                  .center,
                                                          children: [
                                                            Flexible(
                                                              child:
                                                                  activeSubjectAvg !=
                                                                          null
                                                                      ? AnimatedNumberText(
                                                                          value:
                                                                              activeSubjectAvg,
                                                                          fractionDigits:
                                                                              2,
                                                                          style: theme
                                                                              .textTheme
                                                                              .titleLarge
                                                                              ?.copyWith(
                                                                            fontWeight:
                                                                                FontWeight.w900,
                                                                            color:
                                                                                subjectTileFg,
                                                                          ),
                                                                        )
                                                                      : Text(
                                                                          '-',
                                                                          style: theme
                                                                              .textTheme
                                                                              .titleLarge
                                                                              ?.copyWith(
                                                                            fontWeight:
                                                                                FontWeight.w900,
                                                                          ),
                                                                        ),
                                                            ),
                                                            const SizedBox(
                                                                width: 6),
                                                            _buildDeltaPill(
                                                              theme,
                                                              scheme,
                                                              _ghostGrades
                                                                      .isEmpty
                                                                  ? 0.0
                                                                  : subjectDelta,
                                                            ),
                                                          ],
                                                        ),
                                                      ],
                                                    ),
                                                  ),
                                                ),
                                                const SizedBox(width: 10),
                                                Expanded(
                                                  child: Container(
                                                    padding:
                                                        const EdgeInsets.all(
                                                            12),
                                                    decoration: BoxDecoration(
                                                      color: OledTheme
                                                          .tonalBadgeBackground(
                                                        overallColor,
                                                        theme.brightness,
                                                      ),
                                                      borderRadius:
                                                          OledTheme.badgeRadius,
                                                      border: Border.all(
                                                        color: OledTheme
                                                            .tonalBadgeBorder(
                                                          overallColor,
                                                          theme.brightness,
                                                        ),
                                                        width: 1.0,
                                                      ),
                                                    ),
                                                    child: Column(
                                                      crossAxisAlignment:
                                                          CrossAxisAlignment
                                                              .start,
                                                      mainAxisSize:
                                                          MainAxisSize.min,
                                                      children: [
                                                        Text(
                                                          uwuLabel(
                                                            'Összesített tanulmányi átlag',
                                                            enabled: _prefs
                                                                .uwuModeEnabled,
                                                          ),
                                                          maxLines: 1,
                                                          overflow: TextOverflow
                                                              .ellipsis,
                                                          style: theme.textTheme
                                                              .labelSmall
                                                              ?.copyWith(
                                                            color: scheme
                                                                .onSurface
                                                                .withValues(
                                                              alpha: 0.72,
                                                            ),
                                                            fontWeight:
                                                                FontWeight.w700,
                                                          ),
                                                        ),
                                                        const SizedBox(
                                                            height: 6),
                                                        Row(
                                                          crossAxisAlignment:
                                                              CrossAxisAlignment
                                                                  .center,
                                                          children: [
                                                            Flexible(
                                                              child:
                                                                  activeOverallAvg !=
                                                                          null
                                                                      ? AnimatedNumberText(
                                                                          value:
                                                                              activeOverallAvg,
                                                                          fractionDigits:
                                                                              2,
                                                                          style: theme
                                                                              .textTheme
                                                                              .titleLarge
                                                                              ?.copyWith(
                                                                            fontWeight:
                                                                                FontWeight.w900,
                                                                            color:
                                                                                overallFg,
                                                                          ),
                                                                        )
                                                                      : Text(
                                                                          '-',
                                                                          style: theme
                                                                              .textTheme
                                                                              .titleLarge
                                                                              ?.copyWith(
                                                                            fontWeight:
                                                                                FontWeight.w900,
                                                                          ),
                                                                        ),
                                                            ),
                                                            const SizedBox(
                                                                width: 6),
                                                            _buildDeltaPill(
                                                              theme,
                                                              scheme,
                                                              _ghostGrades
                                                                      .isEmpty
                                                                  ? 0.0
                                                                  : overallDelta,
                                                            ),
                                                          ],
                                                        ),
                                                      ],
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                          if (_prefs
                                              .scholarshipCalculatorEnabled) ...[
                                            const SizedBox(height: 10),
                                            TactileBounce(
                                              onTap: () =>
                                                  _openScholarshipTargetPicker(
                                                      baseOverallAvg),
                                              child: AnimatedContainer(
                                                duration: const Duration(
                                                    milliseconds: 200),
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                  horizontal: 12,
                                                  vertical: 10,
                                                ),
                                                decoration: BoxDecoration(
                                                  color: OledTheme
                                                      .tonalBadgeBackground(
                                                    rawScholarshipAccent,
                                                    theme.brightness,
                                                  ),
                                                  borderRadius:
                                                      BorderRadius.circular(14),
                                                  border: Border.all(
                                                    color: OledTheme
                                                        .tonalBadgeBorder(
                                                      rawScholarshipAccent,
                                                      theme.brightness,
                                                    ),
                                                    width: 1.0,
                                                  ),
                                                ),
                                                child: Row(
                                                  children: [
                                                    Icon(
                                                      isScholarshipReached
                                                          ? Icons
                                                              .verified_rounded
                                                          : Icons.flag_rounded,
                                                      size: 18,
                                                      color: scholarshipAccent,
                                                    ),
                                                    const SizedBox(width: 8),
                                                    Expanded(
                                                      child: Column(
                                                        crossAxisAlignment:
                                                            CrossAxisAlignment
                                                                .start,
                                                        mainAxisSize:
                                                            MainAxisSize.min,
                                                        children: [
                                                          Row(
                                                            children: [
                                                              Text(
                                                                uwuLabel(
                                                                  'Ösztöndíj cél',
                                                                  enabled: _prefs
                                                                      .uwuModeEnabled,
                                                                ),
                                                                style: theme
                                                                    .textTheme
                                                                    .labelSmall
                                                                    ?.copyWith(
                                                                  fontWeight:
                                                                      FontWeight
                                                                          .w800,
                                                                  color:
                                                                      scholarshipAccent,
                                                                ),
                                                              ),
                                                              if (scholarshipTarget
                                                                      .tier !=
                                                                  null) ...[
                                                                const SizedBox(
                                                                    width: 6),
                                                                Expanded(
                                                                  child: Text(
                                                                    uwuLabel(
                                                                      '• ${scholarshipTarget.tier!.rangeLabel} (${scholarshipTarget.tier!.title})',
                                                                      enabled: _prefs
                                                                          .uwuModeEnabled,
                                                                    ),
                                                                    maxLines: 1,
                                                                    overflow:
                                                                        TextOverflow
                                                                            .ellipsis,
                                                                    style: theme
                                                                        .textTheme
                                                                        .labelSmall
                                                                        ?.copyWith(
                                                                      color: scheme
                                                                          .onSurface
                                                                          .withValues(
                                                                        alpha:
                                                                            0.68,
                                                                      ),
                                                                      fontWeight:
                                                                          FontWeight
                                                                              .w600,
                                                                    ),
                                                                  ),
                                                                ),
                                                              ],
                                                            ],
                                                          ),
                                                          const SizedBox(
                                                              height: 2),
                                                          Text(
                                                            uwuLabel(
                                                              scholarshipStatusText,
                                                              enabled: _prefs
                                                                  .uwuModeEnabled,
                                                            ),
                                                            style: theme
                                                                .textTheme
                                                                .bodySmall
                                                                ?.copyWith(
                                                              fontWeight:
                                                                  FontWeight
                                                                      .w800,
                                                              color:
                                                                  scholarshipAccent,
                                                            ),
                                                          ),
                                                        ],
                                                      ),
                                                    ),
                                                    Icon(
                                                      Icons.tune_rounded,
                                                      size: 16,
                                                      color: scholarshipAccent
                                                          .withValues(
                                                              alpha: 0.8),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            ),
                                          ],
                                          AnimatedSize(
                                            duration: const Duration(
                                                milliseconds: 260),
                                            curve: Curves.easeOutCubic,
                                            alignment: Alignment.topCenter,
                                            child: !_showGhostSimulator
                                                ? const SizedBox(
                                                    width: double.infinity)
                                                : Column(
                                                    mainAxisSize:
                                                        MainAxisSize.min,
                                                    crossAxisAlignment:
                                                        CrossAxisAlignment
                                                            .stretch,
                                                    children: [
                                                      const SizedBox(
                                                          height: 14),
                                                      Text(
                                                        uwuLabel(
                                                          'Jegy súlya',
                                                          enabled: _prefs
                                                              .uwuModeEnabled,
                                                        ),
                                                        style: theme.textTheme
                                                            .labelMedium
                                                            ?.copyWith(
                                                          color: scheme
                                                              .onSurface
                                                              .withValues(
                                                            alpha: 0.6,
                                                          ),
                                                          fontWeight:
                                                              FontWeight.w700,
                                                        ),
                                                      ),
                                                      const SizedBox(height: 6),
                                                      if (isIOSPlatform ||
                                                          TintaLiquidGlassManager
                                                              .isRealGlassActive(
                                                                  _prefs))
                                                        LiquidBubbleTabBar(
                                                          height: isIOSPlatform
                                                              ? 44.0
                                                              : 38,
                                                          fontSize:
                                                              isIOSPlatform
                                                                  ? 13.0
                                                                  : 12.5,
                                                          padding:
                                                              EdgeInsets.zero,
                                                          equalFlex: true,
                                                          liquidGlassEnabled:
                                                              true,
                                                          realGlassStyle:
                                                              RealGlassBarStyle
                                                                  .borderlessLens,
                                                          selectedIndex: [
                                                            50,
                                                            100,
                                                            200
                                                          ]
                                                              .indexOf(
                                                                  _selectedWeight)
                                                              .clamp(0, 2),
                                                          onSelected: (i) =>
                                                              setState(
                                                            () =>
                                                                _selectedWeight =
                                                                    [
                                                              50,
                                                              100,
                                                              200
                                                            ][i],
                                                          ),
                                                          items: const [
                                                            LiquidBubbleTabItem(
                                                                label: '50%'),
                                                            LiquidBubbleTabItem(
                                                                label: '100%'),
                                                            LiquidBubbleTabItem(
                                                                label: '200%'),
                                                          ],
                                                        )
                                                      else
                                                        segmented([
                                                          for (final w in [
                                                            50,
                                                            100,
                                                            200
                                                          ])
                                                            pill<int>(
                                                              label: '$w%',
                                                              selected:
                                                                  _selectedWeight ==
                                                                      w,
                                                              onTap: () =>
                                                                  setState(
                                                                () =>
                                                                    _selectedWeight =
                                                                        w,
                                                              ),
                                                            ),
                                                        ]),
                                                      const SizedBox(
                                                          height: 12),
                                                      Row(
                                                        children: [
                                                          1,
                                                          2,
                                                          3,
                                                          4,
                                                          5
                                                        ].map((val) {
                                                          final color = OledTheme
                                                              .gradeColor(
                                                                  val, _prefs);
                                                          final fg = OledTheme
                                                              .semanticForeground(
                                                            color,
                                                            theme.brightness,
                                                          );
                                                          final bg = OledTheme
                                                              .tonalBadgeBackground(
                                                            color,
                                                            theme.brightness,
                                                          );
                                                          final borderCol =
                                                              OledTheme
                                                                  .tonalBadgeBorder(
                                                            color,
                                                            theme.brightness,
                                                          );
                                                          return Expanded(
                                                            child: Padding(
                                                              padding:
                                                                  const EdgeInsets
                                                                      .symmetric(
                                                                horizontal: 3,
                                                              ),
                                                              child:
                                                                  RealGlassActionButton(
                                                                prefs: _prefs,
                                                                onTap: () =>
                                                                    _addGhost(
                                                                        val),
                                                                height: 38,
                                                                borderRadius:
                                                                    999,
                                                                padding:
                                                                    EdgeInsets
                                                                        .zero,
                                                                expandWidth:
                                                                    true,
                                                                tintColor: color
                                                                    .withValues(
                                                                  alpha: isDark
                                                                      ? 0.24
                                                                      : 0.28,
                                                                ),
                                                                fallback:
                                                                    TactileBounce(
                                                                  onTap: () =>
                                                                      _addGhost(
                                                                          val),
                                                                  child:
                                                                      Container(
                                                                    height: 38,
                                                                    alignment:
                                                                        Alignment
                                                                            .center,
                                                                    decoration:
                                                                        BoxDecoration(
                                                                      color: bg,
                                                                      borderRadius:
                                                                          BorderRadius.circular(
                                                                              999),
                                                                      border:
                                                                          Border
                                                                              .all(
                                                                        color:
                                                                            borderCol,
                                                                        width:
                                                                            1.0,
                                                                      ),
                                                                    ),
                                                                    child: Text(
                                                                      '+$val',
                                                                      style:
                                                                          TextStyle(
                                                                        color:
                                                                            fg,
                                                                        fontWeight:
                                                                            FontWeight.w900,
                                                                        fontSize:
                                                                            14,
                                                                      ),
                                                                    ),
                                                                  ),
                                                                ),
                                                                child: Center(
                                                                  child: Text(
                                                                    '+$val',
                                                                    style:
                                                                        TextStyle(
                                                                      color: fg,
                                                                      fontWeight:
                                                                          FontWeight
                                                                              .w900,
                                                                      fontSize:
                                                                          14,
                                                                    ),
                                                                  ),
                                                                ),
                                                              ),
                                                            ),
                                                          );
                                                        }).toList(),
                                                      ),
                                                    ],
                                                  ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: _ghostGrades.isEmpty
                ? const SizedBox(width: double.infinity)
                : Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: EdgeFadeHorizontalScroll(
                      padding: const EdgeInsets.symmetric(horizontal: 18),
                      spacing: 6,
                      children: List.generate(_ghostGrades.length, (idx) {
                        final g = _ghostGrades[idx];
                        final color = OledTheme.gradeColor(g.value, _prefs);
                        return TweenAnimationBuilder<double>(
                          key: ObjectKey(g),
                          tween: Tween(begin: 0.82, end: 1.0),
                          duration: const Duration(milliseconds: 200),
                          curve: kSubtleBoomerangCurve,
                          builder: (context, t, child) => Transform.scale(
                            scale: t,
                            child: child,
                          ),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: OledTheme.semanticBadgeBg(
                                color,
                                theme.brightness,
                              ),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: OledTheme.semanticBadgeBorder(
                                  color,
                                  theme.brightness,
                                ),
                                width: 0.9,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                TactileBounce(
                                  onTap: () => _openEditGhostDialog(idx),
                                  child: Text(
                                    '${g.value} · ${g.weightPercentage}%',
                                    style: TextStyle(
                                      color: OledTheme.semanticForeground(
                                        color,
                                        theme.brightness,
                                      ),
                                      fontWeight: FontWeight.w800,
                                      fontSize: 12.5,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTap: () {
                                    HapticFeedback.lightImpact();
                                    setState(() => _ghostGrades.removeAt(idx));
                                  },
                                  child: Icon(
                                    Icons.close_rounded,
                                    size: 15,
                                    color: OledTheme.semanticForeground(
                                      color,
                                      theme.brightness,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      }),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildGradeDetailCard(
    BuildContext context,
    ThemeData theme,
    ColorScheme scheme,
    Grade grade, {
    GradeImpactDelta? impactDelta,
    bool grouped = false,
  }) {
    final badgeColor = OledTheme.gradeColor(grade.numericValue, _prefs);
    final badgeText = grade.numericValue?.toString() ??
        grade.shortStrValue ??
        (grade.strValue.isNotEmpty ? grade.strValue.substring(0, 1) : '?');

    final weightPct =
        (grade.weightPercentage != null && grade.weightPercentage! > 0)
            ? grade.weightPercentage!
            : 100;
    final cleanTopic = OledTheme.capitalizeFirst(grade.topic ?? '');
    final cleanMode = OledTheme.capitalizeFirst(grade.mode?.description ?? '');
    final cleanType = OledTheme.capitalizeFirst(grade.type.description);
    final teacherDisplay = _prefs.resolveTeacherName(grade.teacher);
    final heroTag = 'grades_grade_${grade.uid}';
    final settings = AppProvidersScope.maybeOf(context)?.settings;
    final isMinimalist = (settings?.prefs ?? _prefs).minimalistModeEnabled;
    final evalTypeText = cleanMode.isNotEmpty ? cleanMode : cleanType;
    final hasTopic = cleanTopic.isNotEmpty;
    final primaryTitle = hasTopic
        ? cleanTopic
        : (evalTypeText.isNotEmpty ? evalTypeText : grade.strValue);
    final dateText = _dateFormat.format(grade.recordedAt.toLocal());

    final subtitleText = [
      if (hasTopic && evalTypeText.isNotEmpty)
        evalTypeText
      else if (!hasTopic && cleanType.isNotEmpty && cleanType != evalTypeText)
        cleanType,
      if (grade.strValue.trim().isNotEmpty &&
          grade.strValue.trim() != primaryTitle)
        grade.strValue.trim(),
    ].join(' • ');

    Widget buildCard(bool isGlowing) {
      final min = MinimalistTokens(isMinimalist);
      return ValueListenableBuilder<int>(
        valueListenable: SurpriseGradeTracker.instance.revision,
        builder: (context, _, _) {
          final isSurpriseConcealed =
              SurpriseGradeTracker.instance.isGradeConcealed(
            grade,
            prefs: _prefs,
            accountKey: widget.accountKey,
          );
          final effectiveBadgeText = isSurpriseConcealed ? '?' : badgeText;
          final effectiveBadgeColor =
              isSurpriseConcealed ? scheme.primary : badgeColor;

          void onTapGrade(BuildContext cardCtx) {
            settings?.dismissGradeGlow(grade);
            if (isSurpriseConcealed) {
              showSurpriseGradeRevealModal(
                cardCtx,
                grade: grade,
                prefs: _prefs,
                accountKey: widget.accountKey,
              );
              return;
            }
            final isDark = Theme.of(cardCtx).brightness == Brightness.dark;
            showGradeInspectionModal(
              cardCtx,
              grade,
              heroTag: heroTag,
              prefs: _prefs,
              impactDeltaText: impactDelta?.formattedDelta,
              impactDeltaColor: impactDelta?.resolveSemanticColor(isDark),
              sourceRect: captureSourceRect(cardCtx),
            );
          }

          final rowContent = Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              BoomerangBadgeHero(
                tag: heroTag,
                child: TranslucentGradeBadge(
                  text: effectiveBadgeText,
                  color: effectiveBadgeColor,
                  size: min.enabled ? 28 : (isAndroidPlatform ? 44 : 40),
                  fontSize: min.enabled ? 13 : (isAndroidPlatform ? 18 : 16),
                  unifiedStyle: isAndroidPlatform && !min.enabled,
                ),
              ),
              SizedBox(width: min.enabled ? 9 : 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: isSurpriseConcealed
                      ? <Widget>[
                          Text(
                            uwuLabel(
                              'Meglepetés jegy',
                              enabled: _prefs.uwuModeEnabled,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w800,
                              color: scheme.primary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            uwuLabel(
                              'Koppints a felfedéshez! • $dateText',
                              enabled: _prefs.uwuModeEnabled,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: scheme.onSurface.withValues(alpha: 0.68),
                            ),
                          ),
                        ]
                      : (isMinimalist
                          ? <Widget>[
                      Text(
                        uwuLabel(
                          primaryTitle,
                          enabled: _prefs.uwuModeEnabled,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: scheme.onSurface,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Row(
                        children: [
                          Icon(
                            Icons.person_outline_rounded,
                            size: 12,
                            color: scheme.onSurface.withValues(
                              alpha: 0.54,
                            ),
                          ),
                          const SizedBox(width: 3),
                          Expanded(
                            child: Text(
                              uwuLabel(
                                '${teacherDisplay.isNotEmpty ? teacherDisplay : 'Ismeretlen tanár'} • $dateText',
                                enabled: _prefs.uwuModeEnabled,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.labelSmall?.copyWith(
                                fontSize: 10.5,
                                color: scheme.onSurface
                                    .withValues(alpha: 0.66),
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ]
                  : <Widget>[
                      Text(
                        uwuLabel(
                          primaryTitle,
                          enabled: _prefs.uwuModeEnabled,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: scheme.onSurface,
                        ),
                      ),
                      if (subtitleText.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(
                          uwuLabel(
                            subtitleText,
                            enabled: _prefs.uwuModeEnabled,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurface.withValues(
                              alpha: 0.7,
                            ),
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                      const SizedBox(height: 5),
                      Row(
                        children: [
                          Icon(
                            Icons.person_outline_rounded,
                            size: 14,
                            color: scheme.onSurface.withValues(
                              alpha: 0.54,
                            ),
                          ),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              uwuLabel(
                                '${teacherDisplay.isNotEmpty ? teacherDisplay : 'Ismeretlen tanár'} • $dateText',
                                enabled: _prefs.uwuModeEnabled,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: scheme.onSurface
                                    .withValues(alpha: 0.62),
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ]),
            ),
          ),
          if (!isSurpriseConcealed &&
              impactDelta != null &&
              (impactDelta.isNumeric || weightPct != 100)) ...[
            const SizedBox(width: 10),
            GradeImpactDeltaLabel(
              impact: impactDelta,
              weightPercentage: weightPct,
            ),
          ],
        ],
      );

      if (grouped) {
        return GradeFirstSeenGlow(
          isGlowing: isGlowing,
          accentColor: effectiveBadgeColor,
          borderRadius: min.enabled ? min.cardRadius : OledTheme.cardRadius,
          child: Builder(
            builder: (cardCtx) => InkWell(
              onTap: () => onTapGrade(cardCtx),
              child: Padding(
                padding: min.enabled
                    ? const EdgeInsets.symmetric(horizontal: 10, vertical: 7)
                    : const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                child: rowContent,
              ),
            ),
          ),
        );
      }

      return Padding(
        padding: EdgeInsets.only(bottom: min.enabled ? 4 : 12),
        child: Builder(
          builder: (cardCtx) => TactileBounce(
            pressedScale: 0.97,
            onTap: () => onTapGrade(cardCtx),
            child: GradeFirstSeenGlow(
              isGlowing: isGlowing,
              accentColor: effectiveBadgeColor,
              borderRadius: min.enabled ? min.cardRadius : OledTheme.cardRadius,
              child: SoftGlassCard(
                prefs: _prefs,
                padding: min.enabled
                    ? const EdgeInsets.symmetric(horizontal: 10, vertical: 7)
                    : const EdgeInsets.all(16),
                borderRadius: min.enabled ? min.cardRadius : OledTheme.cardRadius,
                child: rowContent,
              ),
            ),
          ),
        ),
      );
        },
      );
    }

    if (settings == null) {
      return buildCard(false);
    }

    return ProviderSelector<SettingsProvider, bool>(
      listenable: settings,
      selector: (s) => s.isGradeGlowing(grade),
      builder: (_, isGlowing, __) => buildCard(isGlowing),
    );
  }
}

class _SubjectCustomizationResult {
  final String customSubjectName;
  final String customTeacherName;
  final int? selectedColor;
  final GradeRoundingConfig rounding;

  const _SubjectCustomizationResult({
    required this.customSubjectName,
    required this.customTeacherName,
    required this.selectedColor,
    required this.rounding,
  });
}

/// Modal bottom sheet for customizing a single subject's alias, teacher name,
/// accent color, and per-subject rounding thresholds.
///
/// Owns its [TextEditingController]s and [FocusNode]s in [State] so they are
/// only disposed after the route has finished deactivating.
class _SubjectCustomizationSheet extends StatefulWidget {
  final UserProfilePrefs prefs;
  final String subjectName;
  final String primaryTeacher;
  final String initialCustomName;
  final String initialTeacherRename;
  final GradeRoundingConfig initialRounding;
  final GradeRoundingConfig defaultRounding;
  final int? initialColor;

  const _SubjectCustomizationSheet({
    required this.prefs,
    required this.subjectName,
    required this.primaryTeacher,
    required this.initialCustomName,
    required this.initialTeacherRename,
    required this.initialRounding,
    required this.defaultRounding,
    required this.initialColor,
  });

  @override
  State<_SubjectCustomizationSheet> createState() =>
      _SubjectCustomizationSheetState();
}

class _SubjectCustomizationSheetState
    extends State<_SubjectCustomizationSheet> {
  late final TextEditingController _subjController;
  late final TextEditingController _teacherController;
  late final FocusNode _subjFocusNode;
  late final FocusNode _teacherFocusNode;
  late double _threshold5;
  late double _threshold4;
  late double _threshold3;
  late double _threshold2;
  int? _selectedColor;

  @override
  void initState() {
    super.initState();
    _subjController = TextEditingController(text: widget.initialCustomName);
    _teacherController = TextEditingController(
      text: widget.initialTeacherRename,
    );
    _subjFocusNode = FocusNode();
    _teacherFocusNode = FocusNode();
    _threshold5 = widget.initialRounding.threshold5;
    _threshold4 = widget.initialRounding.threshold4;
    _threshold3 = widget.initialRounding.threshold3;
    _threshold2 = widget.initialRounding.threshold2;
    _selectedColor = widget.initialColor;
  }

  @override
  void dispose() {
    _subjFocusNode.dispose();
    _teacherFocusNode.dispose();
    _subjController.dispose();
    _teacherController.dispose();
    super.dispose();
  }

  void _saveAndClose() {
    FocusManager.instance.primaryFocus?.unfocus();
    final result = _SubjectCustomizationResult(
      customSubjectName: _subjController.text.trim(),
      customTeacherName: _teacherController.text.trim(),
      selectedColor: _selectedColor,
      rounding: GradeRoundingConfig(
        threshold5: double.parse(_threshold5.toStringAsFixed(2)),
        threshold4: double.parse(_threshold4.toStringAsFixed(2)),
        threshold3: double.parse(_threshold3.toStringAsFixed(2)),
        threshold2: double.parse(_threshold2.toStringAsFixed(2)),
      ),
    );
    Navigator.of(context).pop(result);
  }

  Widget _buildThresholdRow(
    ThemeData theme,
    String label,
    double value,
    double min,
    double max,
    ValueChanged<double> onChanged,
  ) {
    double snap005(double v) => ((v * 20).round() / 20.0).clamp(min, max);
    final clamped = snap005(value);
    final divisions = ((max - min) * 20).round();
    final scheme = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              label,
              style: theme.textTheme.labelMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
              decoration: BoxDecoration(
                color: scheme.primary.withValues(alpha: 0.18),
                borderRadius: BorderRadius.circular(22),
              ),
              child: Text(
                clamped.toStringAsFixed(2),
                style: theme.textTheme.labelMedium?.copyWith(
                  color: scheme.primary,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
          ],
        ),
        Row(
          children: [
            Expanded(
              child: LiquidGlassSlider(
                prefs: widget.prefs,
                value: clamped,
                min: min,
                max: max,
                divisions: divisions > 0 ? divisions : null,
                activeColor: scheme.primary,
                onChanged: (v) => onChanged(snap005(v)),
              ),
            ),
            if (TintaLiquidGlassManager.isRealGlassActive(widget.prefs)) ...[
              const SizedBox(width: 6),
              RealGlassStepperButton(
                prefs: widget.prefs,
                icon: Icons.remove_rounded,
                onTap: clamped > min + 0.001
                    ? () => onChanged(snap005(clamped - 0.05))
                    : null,
              ),
              const SizedBox(width: 4),
              RealGlassStepperButton(
                prefs: widget.prefs,
                icon: Icons.add_rounded,
                onTap: clamped < max - 0.001
                    ? () => onChanged(snap005(clamped + 0.05))
                    : null,
              ),
            ],
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) {
          FocusManager.instance.primaryFocus?.unfocus();
        }
      },
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: FrostedBottomSheetSurface(
          prefs: widget.prefs,
          topRadius: 26,
          showDragHandle: true,
          includeSafeAreaBottom: true,
          child: SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            physics: const FloatingSheetScrollPhysics(
              parent: AlwaysScrollableScrollPhysics(),
            ),
            padding: const EdgeInsets.fromLTRB(0, 6, 0, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(
                              color: (_selectedColor != null
                                      ? Color(_selectedColor!)
                                      : scheme.primary)
                                  .withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Icon(
                              Icons.tune_rounded,
                              size: 20,
                              color: _selectedColor != null
                                  ? Color(_selectedColor!)
                                  : scheme.primary,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              uwuLabel(
                                'Tantárgy testreszabása',
                                enabled: widget.prefs.uwuModeEnabled,
                              ),
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                          if (widget.prefs.modalCloseMode.showTopX) ...[
                            const SizedBox(width: 8),
                            PopupTopCloseButton(
                              onTap: () => Navigator.of(context).pop(),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 14),
                      TextField(
                        controller: _subjController,
                        focusNode: _subjFocusNode,
                        scrollPadding: const EdgeInsets.only(bottom: 96.0),
                        autocorrect: true,
                        enableSuggestions: true,
                        decoration: InputDecoration(
                          labelText: uwuLabel(
                            'Tantárgy saját elnevezése',
                            enabled: widget.prefs.uwuModeEnabled,
                          ),
                          hintText: uwuLabel(
                            widget.subjectName,
                            enabled: widget.prefs.uwuModeEnabled,
                          ),
                          prefixIcon: const Icon(Icons.edit_rounded),
                        ),
                      ),
                      if (widget.primaryTeacher.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        TextField(
                          controller: _teacherController,
                          focusNode: _teacherFocusNode,
                          scrollPadding: const EdgeInsets.only(bottom: 96.0),
                          autocorrect: true,
                          enableSuggestions: true,
                          decoration: InputDecoration(
                            labelText: uwuLabel(
                              'Tanár átnevezése (${widget.primaryTeacher})',
                              enabled: widget.prefs.uwuModeEnabled,
                            ),
                            hintText: uwuLabel(
                              widget.primaryTeacher,
                              enabled: widget.prefs.uwuModeEnabled,
                            ),
                            prefixIcon: const Icon(Icons.person_rounded),
                          ),
                        ),
                      ],
                      const SizedBox(height: 16),
                      Text(
                        uwuLabel(
                          'Egyedi tantárgy szín:',
                          enabled: widget.prefs.uwuModeEnabled,
                        ),
                        style: theme.textTheme.labelLarge?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                EdgeFadeHorizontalScroll(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  spacing: 8,
                  children: [
                    ChoiceChip(
                      label: Text(
                        uwuLabel(
                          'Automatikus',
                          enabled: widget.prefs.uwuModeEnabled,
                        ),
                      ),
                      selected: _selectedColor == null,
                      onSelected: (_) => setState(() => _selectedColor = null),
                    ),
                    ...OledTheme.gradeColorPalette.map((c) {
                      final argb = c.toARGB32();
                      final isSel = _selectedColor == argb;
                      return InkWell(
                        borderRadius: BorderRadius.circular(20),
                        onTap: () => setState(() => _selectedColor = argb),
                        child: Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            color: c,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: isSel
                                  ? scheme.onSurface
                                  : Colors.transparent,
                              width: 2.2,
                            ),
                          ),
                          child: isSel
                              ? const Icon(
                                  Icons.check_rounded,
                                  size: 16,
                                  color: Colors.white,
                                )
                              : null,
                        ),
                      );
                    }),
                  ],
                ),
                const SizedBox(height: 16),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              uwuLabel(
                                'Tantárgyi kerekítési határok:',
                                enabled: widget.prefs.uwuModeEnabled,
                              ),
                              style: theme.textTheme.labelLarge?.copyWith(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: () {
                              setState(() {
                                _threshold5 = widget.defaultRounding.threshold5;
                                _threshold4 = widget.defaultRounding.threshold4;
                                _threshold3 = widget.defaultRounding.threshold3;
                                _threshold2 = widget.defaultRounding.threshold2;
                              });
                            },
                            child: Text(
                              uwuLabel(
                                'Alapértelmezett',
                                enabled: widget.prefs.uwuModeEnabled,
                              ),
                            ),
                          ),
                        ],
                      ),
                      _buildThresholdRow(
                        theme,
                        uwuLabel(
                          '5 (Jeles) küszöb',
                          enabled: widget.prefs.uwuModeEnabled,
                        ),
                        _threshold5,
                        4.00,
                        4.95,
                        (v) => setState(() => _threshold5 = v),
                      ),
                      _buildThresholdRow(
                        theme,
                        uwuLabel(
                          '4 (Jó) küszöb',
                          enabled: widget.prefs.uwuModeEnabled,
                        ),
                        _threshold4,
                        3.00,
                        3.95,
                        (v) => setState(() => _threshold4 = v),
                      ),
                      _buildThresholdRow(
                        theme,
                        uwuLabel(
                          '3 (Közepes) küszöb',
                          enabled: widget.prefs.uwuModeEnabled,
                        ),
                        _threshold3,
                        2.00,
                        2.95,
                        (v) => setState(() => _threshold3 = v),
                      ),
                      _buildThresholdRow(
                        theme,
                        uwuLabel(
                          '2 (Elégséges) küszöb',
                          enabled: widget.prefs.uwuModeEnabled,
                        ),
                        _threshold2,
                        1.10,
                        2.20,
                        (v) => setState(() => _threshold2 = v),
                      ),
                      const SizedBox(height: 14),
                      RealGlassActionButton(
                        prefs: widget.prefs,
                        onTap: _saveAndClose,
                        borderRadius: 16,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 13,
                        ),
                        tintColor: scheme.primary.withValues(alpha: 0.32),
                        expandWidth: true,
                        fallback: FilledButton.icon(
                          onPressed: _saveAndClose,
                          icon: const Icon(Icons.check_rounded),
                          label: Text(
                            uwuLabel(
                              'Mentés',
                              enabled: widget.prefs.uwuModeEnabled,
                            ),
                          ),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.check_rounded, color: scheme.primary),
                            const SizedBox(width: 8),
                            Text(
                              uwuLabel(
                                'Mentés',
                                enabled: widget.prefs.uwuModeEnabled,
                              ),
                              style: TextStyle(
                                color: scheme.onSurface,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (widget.prefs.modalCloseMode.showBottomButton) ...[
                        const SizedBox(height: 10),
                        PopupBottomCloseButton(
                          onTap: () => Navigator.of(context).pop(),
                          uwuEnabled: widget.prefs.uwuModeEnabled,
                        ),
                      ],
                    ],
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
