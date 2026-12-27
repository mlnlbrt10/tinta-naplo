import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart' hide TextDirection;
import 'package:kreta_api/kreta_api.dart';

import '../services/token_storage_service.dart';
import '../theme/oled_theme.dart';
import '../utils/uwu_helper.dart';
import 'tinta_liquid_glass.dart';

/// Interactive colorful vertical bar chart visualizing grade distribution (5→1)
/// with percentages, counts, average stats, and tap-to-inspect details.
class GradeDistributionChart extends StatefulWidget {
  final Map<int, int> counts;
  final int totalGrades;
  final double? weightedAverage;
  final double? arithmeticAverage;
  final UserProfilePrefs prefs;

  const GradeDistributionChart({
    super.key,
    required this.counts,
    required this.totalGrades,
    required this.prefs,
    this.weightedAverage,
    this.arithmeticAverage,
  });

  @override
  State<GradeDistributionChart> createState() => _GradeDistributionChartState();
}

class _GradeDistributionChartState extends State<GradeDistributionChart> {
  int? _selectedGrade;

  static String _gradeWord(int g) {
    switch (g) {
      case 5:
        return 'Jeles';
      case 4:
        return 'Jó';
      case 3:
        return 'Közepes';
      case 2:
        return 'Elégséges';
      case 1:
        return 'Elégtelen';
      default:
        return '$g';
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final uwuOn = widget.prefs.uwuModeEnabled;

    int maxCount = 0;
    int? modeGrade;
    for (int g = 5; g >= 1; g--) {
      final c = widget.counts[g] ?? 0;
      if (c > maxCount) {
        maxCount = c;
        modeGrade = g;
      }
    }
    final safeMax = math.max(maxCount, 1);
    final selected = _selectedGrade;
    final selectedCount = selected != null ? (widget.counts[selected] ?? 0) : 0;
    final selectedPct = widget.totalGrades > 0
        ? (selectedCount / widget.totalGrades * 100.0)
        : 0.0;

    return Container(
      key: const ValueKey<String>('grade-distribution-chart'),
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
      decoration: BoxDecoration(
        color: scheme.onSurface.withValues(alpha: isDark ? 0.05 : 0.035),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: scheme.onSurface.withValues(alpha: isDark ? 0.10 : 0.08),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Summary metric chips row
          Row(
            children: [
              Expanded(
                child: _MiniStatChip(
                  label: uwuLabel('Súlyozott', enabled: uwuOn),
                  value: widget.weightedAverage != null
                      ? widget.weightedAverage!.toStringAsFixed(2)
                      : '-',
                  color: widget.weightedAverage != null
                      ? OledTheme.averageColor(
                          widget.weightedAverage!,
                          widget.prefs,
                        )
                      : scheme.primary,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: _MiniStatChip(
                  label: uwuLabel('Számtani', enabled: uwuOn),
                  value: widget.arithmeticAverage != null
                      ? widget.arithmeticAverage!.toStringAsFixed(2)
                      : '-',
                  color: widget.arithmeticAverage != null
                      ? OledTheme.averageColor(
                          widget.arithmeticAverage!,
                          widget.prefs,
                        )
                      : scheme.secondary,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: _MiniStatChip(
                  label: uwuLabel('Leggyakoribb', enabled: uwuOn),
                  value: modeGrade != null && maxCount > 0 ? '$modeGrade' : '-',
                  color: modeGrade != null && maxCount > 0
                      ? OledTheme.gradeColor(modeGrade, widget.prefs)
                      : scheme.outline,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          // Colorful interactive vertical bars
          SizedBox(
            height: 148,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (int g = 5; g >= 1; g--) ...[
                  Expanded(
                    child: _DistributionBarColumn(
                      grade: g,
                      count: widget.counts[g] ?? 0,
                      total: widget.totalGrades,
                      maxCount: safeMax,
                      color: OledTheme.gradeColor(g, widget.prefs),
                      isSelected: _selectedGrade == g,
                      dimmed: _selectedGrade != null && _selectedGrade != g,
                      onTap: () {
                        HapticFeedback.selectionClick();
                        setState(() {
                          _selectedGrade = _selectedGrade == g ? null : g;
                        });
                      },
                    ),
                  ),
                  if (g > 1) const SizedBox(width: 8),
                ],
              ],
            ),
          ),
          // Interactive selection readout
          AnimatedSize(
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOutCubic,
            child: selected == null
                ? Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text(
                      uwuLabel(
                        'Koppints egy oszlopra a részletes arányokhoz',
                        enabled: uwuOn,
                      ),
                      textAlign: TextAlign.center,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: scheme.onSurface.withValues(alpha: 0.50),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  )
                : Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Container(
                      key: ValueKey<String>(
                        'grade-dist-selection-$selected',
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: OledTheme.gradeColor(selected, widget.prefs)
                            .withValues(alpha: isDark ? 0.16 : 0.12),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: OledTheme.gradeColor(selected, widget.prefs)
                              .withValues(alpha: 0.36),
                        ),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 24,
                            height: 24,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color:
                                  OledTheme.gradeColor(selected, widget.prefs),
                              borderRadius: BorderRadius.circular(7),
                            ),
                            child: Text(
                              '$selected',
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w900,
                                fontSize: 12.5,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              uwuLabel(
                                '${_gradeWord(selected)} • $selectedCount db (${selectedPct.toStringAsFixed(1)}%)',
                                enabled: uwuOn,
                              ),
                              style: theme.textTheme.labelMedium?.copyWith(
                                fontWeight: FontWeight.w800,
                                color: scheme.onSurface,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _MiniStatChip extends StatelessWidget {
  final String label;
  final String value;
  final Color color;

  const _MiniStatChip({
    required this.label,
    required this.value,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
      decoration: BoxDecoration(
        color: color.withValues(alpha: isDark ? 0.14 : 0.10),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.28)),
      ),
      child: Column(
        children: [
          Text(
            value,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w900,
              color: OledTheme.semanticForeground(color, theme.brightness),
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 1),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelSmall?.copyWith(
              fontSize: 10,
              fontWeight: FontWeight.w700,
              color: scheme.onSurface.withValues(alpha: 0.62),
            ),
          ),
        ],
      ),
    );
  }
}

class _DistributionBarColumn extends StatelessWidget {
  final int grade;
  final int count;
  final int total;
  final int maxCount;
  final Color color;
  final bool isSelected;
  final bool dimmed;
  final VoidCallback onTap;

  const _DistributionBarColumn({
    required this.grade,
    required this.count,
    required this.total,
    required this.maxCount,
    required this.color,
    required this.isSelected,
    required this.dimmed,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final pct = total > 0 ? (count / total * 100.0).round() : 0;
    final barFraction = count > 0 ? (count / maxCount).clamp(0.12, 1.0) : 0.05;
    final barHeight = 82.0 * barFraction;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 180),
        opacity: dimmed ? 0.45 : 1.0,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            Text(
              count > 0 ? '$pct%' : '0%',
              style: theme.textTheme.labelSmall?.copyWith(
                fontSize: 10.5,
                fontWeight: isSelected ? FontWeight.w900 : FontWeight.w700,
                color: count > 0
                    ? scheme.onSurface.withValues(alpha: 0.78)
                    : scheme.onSurface.withValues(alpha: 0.35),
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(height: 4),
            AnimatedContainer(
              duration: const Duration(milliseconds: 240),
              curve: Curves.easeOutCubic,
              height: barHeight,
              width: double.infinity,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: count > 0
                      ? [
                          Color.lerp(color, Colors.white, 0.16) ?? color,
                          color,
                        ]
                      : [
                          scheme.onSurface.withValues(alpha: 0.10),
                          scheme.onSurface.withValues(alpha: 0.08),
                        ],
                ),
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(10),
                  bottom: Radius.circular(6),
                ),
                border: isSelected
                    ? Border.all(
                        color: Colors.white.withValues(alpha: 0.85),
                        width: 1.5,
                      )
                    : null,
                boxShadow: count > 0
                    ? [
                        BoxShadow(
                          color: color.withValues(
                            alpha: isSelected ? 0.45 : 0.22,
                          ),
                          blurRadius: isSelected ? 12 : 6,
                          offset: const Offset(0, 3),
                        ),
                      ]
                    : null,
              ),
              alignment: Alignment.center,
              child: count > 0 && barHeight >= 22
                  ? Text(
                      '$count',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.w900,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    )
                  : null,
            ),
            const SizedBox(height: 7),
            Container(
              width: 24,
              height: 24,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(7),
                boxShadow: isSelected
                    ? [
                        BoxShadow(
                          color: color.withValues(alpha: 0.5),
                          blurRadius: 8,
                        ),
                      ]
                    : null,
              ),
              child: Text(
                '$grade',
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w900,
                  fontSize: 12,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Interactive colorful per-subject grade progression chart for
/// [SubjectGradesDetailScreen]. Plots chronological numeric grades colored
/// individually (5 green → 1 red) with a smooth curve, average reference line,
class SubjectGradeBreakdownStrip extends StatelessWidget {
  final Map<int, int> counts;
  final UserProfilePrefs prefs;

  const SubjectGradeBreakdownStrip({
    super.key,
    required this.counts,
    required this.prefs,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Row(
      key: const ValueKey<String>('subject-grade-breakdown-strip'),
      children: [
        for (int g = 5; g >= 1; g--) ...[
          Expanded(
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 3),
              decoration: BoxDecoration(
                color: OledTheme.gradeColor(g, prefs)
                    .withValues(alpha: (counts[g] ?? 0) > 0 ? 0.14 : 0.05),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: OledTheme.gradeColor(g, prefs)
                      .withValues(alpha: (counts[g] ?? 0) > 0 ? 0.28 : 0.10),
                  width: 0.75,
                ),
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 17,
                      height: 17,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: OledTheme.gradeColor(g, prefs),
                        borderRadius: BorderRadius.circular(5),
                      ),
                      child: Text(
                        '$g',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 10,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      '${counts[g] ?? 0}x',
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: (counts[g] ?? 0) > 0
                            ? scheme.onSurface
                            : scheme.onSurface.withValues(alpha: 0.35),
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (g > 1) const SizedBox(width: 5),
        ],
      ],
    );
  }
}

/// Computes the weighted cumulative running average at each chronological grade
/// point (for example, a `1` plots `1.00`, followed by an equal-weight `5`
/// plotting `(1 + 5) / 2 = 3.00`).
List<double> computeCumulativeWeightedAverages(
  List<Grade> chronologicalGrades,
) {
  final running = <double>[];
  double weightedSum = 0.0;
  double totalWeight = 0.0;
  for (final g in chronologicalGrades) {
    final val = g.numericValue;
    if (val == null || val < 1 || val > 5) continue;
    final rawWeight = g.weightPercentage ?? 100;
    final weight = rawWeight > 0 ? rawWeight.toDouble() : 100.0;
    weightedSum += val * weight;
    totalWeight += weight;
    running.add(totalWeight > 0 ? (weightedSum / totalWeight) : val.toDouble());
  }
  return running;
}

/// Interactive cumulative weighted running average trend chart ("Jegyek alakulása"),
/// tap/drag inspector, and compact grade count strip.
class SubjectGradeTrendChart extends StatefulWidget {
  final List<Grade> grades;
  final UserProfilePrefs prefs;
  final double? average;
  final double? classAverage;
  final String title;
  final bool showBreakdownStrip;

  const SubjectGradeTrendChart({
    super.key,
    required this.grades,
    required this.prefs,
    this.average,
    this.classAverage,
    this.title = 'Jegyek alakulása',
    this.showBreakdownStrip = true,
  });

  @override
  State<SubjectGradeTrendChart> createState() => _SubjectGradeTrendChartState();
}

class _SubjectGradeTrendChartState extends State<SubjectGradeTrendChart> {
  int? _selectedIndex;

  List<Grade> get _numericChronological {
    final items = widget.grades
        .where((g) => g.numericValue != null && g.numericValue! >= 1 && g.numericValue! <= 5)
        .toList();
    items.sort((a, b) => a.recordedAt.compareTo(b.recordedAt));
    return items;
  }

  void _selectAtDx(double dx, double width, int count) {
    if (count <= 0 || width <= 0) return;
    const leftPad = 24.0;
    const rightPad = 14.0;
    final plotWidth = math.max(1.0, width - leftPad - rightPad);
    final idx = count == 1
        ? 0
        : (((dx - leftPad) / plotWidth) * (count - 1))
            .round()
            .clamp(0, count - 1);
    if (_selectedIndex != idx) {
      HapticFeedback.selectionClick();
      setState(() => _selectedIndex = idx);
    }
  }

  @override
  Widget build(BuildContext context) {
    final grades = _numericChronological;
    if (grades.isEmpty) return const SizedBox.shrink();
    final cumulativeAverages = computeCumulativeWeightedAverages(grades);

    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final uwuOn = widget.prefs.uwuModeEnabled;
    final counts = <int, int>{5: 0, 4: 0, 3: 0, 2: 0, 1: 0};
    for (final g in grades) {
      final v = g.numericValue!;
      counts[v] = (counts[v] ?? 0) + 1;
    }

    final clampedIdx = (_selectedIndex != null && _selectedIndex! < grades.length)
        ? _selectedIndex!
        : null;
    final selectedGrade = clampedIdx != null ? grades[clampedIdx] : null;
    final selectedRunningAvg =
        (clampedIdx != null && clampedIdx < cumulativeAverages.length)
            ? cumulativeAverages[clampedIdx]
            : null;
    final dateFmt = DateFormat('MM. dd.');
    final isRealGlass = TintaLiquidGlassManager.isRealGlassActive(widget.prefs);
    final avgColor = widget.average != null
        ? OledTheme.averageColor(widget.average!, widget.prefs)
        : scheme.primary;
    final avgFg = OledTheme.semanticForeground(avgColor, theme.brightness);
    final avgBg = OledTheme.tonalBadgeBackground(avgColor, theme.brightness);
    final avgBorder = OledTheme.tonalBadgeBorder(avgColor, theme.brightness);
    final effectiveClassAverage =
        widget.prefs.showClassAverages ? widget.classAverage : null;
    final classAvgColor = isDark
        ? const Color(0xFF38BDF8)
        : const Color(0xFF0284C7);

    return Container(
      key: const ValueKey<String>('subject-grade-trend-chart'),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: OledTheme.groupedSurface(
          scheme,
          theme.brightness,
          isRealGlass: isRealGlass,
        ),
        borderRadius: OledTheme.cardRadius,
        border: Border.all(
          color: OledTheme.groupedBorder(
            theme.brightness,
            isRealGlass: isRealGlass,
          ),
          width: 1.0,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                Icons.show_chart_rounded,
                size: 16,
                color: OledTheme.semanticForeground(
                  scheme.primary,
                  theme.brightness,
                ),
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  uwuLabel(widget.title, enabled: uwuOn),
                  style: theme.textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              if (effectiveClassAverage != null) ...[
                Container(
                  key: const ValueKey<String>('chart-class-average-badge'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: classAvgColor.withValues(alpha: isDark ? 0.16 : 0.11),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: classAvgColor.withValues(alpha: 0.36),
                      width: 1.0,
                    ),
                  ),
                  child: Text(
                    uwuLabel(
                      'Oszt. ${effectiveClassAverage.toStringAsFixed(2)}',
                      enabled: uwuOn,
                    ),
                    style: TextStyle(
                      color: classAvgColor,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                const SizedBox(width: 6),
              ],
              if (widget.average != null)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: avgBg,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: avgBorder, width: 1.0),
                  ),
                  child: Text(
                    'Ø ${widget.average!.toStringAsFixed(2)}',
                    style: TextStyle(
                      color: avgFg,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          SizedBox(
            height: 98,
            child: LayoutBuilder(
              builder: (context, constraints) {
                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapDown: (d) => _selectAtDx(
                    d.localPosition.dx,
                    constraints.maxWidth,
                    grades.length,
                  ),
                  onHorizontalDragUpdate: (d) => _selectAtDx(
                    d.localPosition.dx,
                    constraints.maxWidth,
                    grades.length,
                  ),
                  child: CustomPaint(
                    size: Size(constraints.maxWidth, 98),
                    painter: _SubjectTrendPainter(
                      grades: grades,
                      cumulativeAverages: cumulativeAverages,
                      prefs: widget.prefs,
                      average: widget.average,
                      classAverage: effectiveClassAverage,
                      classAverageColor: classAvgColor,
                      selectedIndex: clampedIdx,
                      gridColor: scheme.onSurface.withValues(
                        alpha: isDark ? 0.11 : 0.10,
                      ),
                      axisTextColor: scheme.onSurface.withValues(alpha: 0.50),
                      primaryLineColor: scheme.primary,
                      isDark: isDark,
                    ),
                  ),
                );
              },
            ),
          ),
          if (selectedGrade != null) ...[
            const SizedBox(height: 8),
            Container(
              key: const ValueKey<String>('subject-chart-tooltip'),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: OledTheme.gradeColor(
                  selectedGrade.numericValue,
                  widget.prefs,
                ).withValues(alpha: isDark ? 0.16 : 0.11),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: OledTheme.gradeColor(
                    selectedGrade.numericValue,
                    widget.prefs,
                  ).withValues(alpha: 0.36),
                ),
              ),
              child: Row(
                children: [
                  Container(
                    width: 26,
                    height: 26,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: OledTheme.tonalBadgeBackground(
                        OledTheme.gradeColor(
                          selectedGrade.numericValue,
                          widget.prefs,
                        ),
                        theme.brightness,
                      ),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: OledTheme.tonalBadgeBorder(
                          OledTheme.gradeColor(
                            selectedGrade.numericValue,
                            widget.prefs,
                          ),
                          theme.brightness,
                        ),
                        width: 1.0,
                      ),
                    ),
                    child: Text(
                      '${selectedGrade.numericValue}',
                      style: TextStyle(
                        color: OledTheme.semanticForeground(
                          OledTheme.gradeColor(
                            selectedGrade.numericValue,
                            widget.prefs,
                          ),
                          theme.brightness,
                        ),
                        fontWeight: FontWeight.w800,
                        fontSize: 13,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          uwuLabel(
                            (selectedGrade.topic?.trim().isNotEmpty == true)
                                ? selectedGrade.topic!.trim()
                                : (selectedGrade.mode?.description.trim().isNotEmpty == true
                                    ? selectedGrade.mode!.description.trim()
                                    : selectedGrade.strValue),
                            enabled: uwuOn,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                            color: scheme.onSurface,
                          ),
                        ),
                        Text(
                          selectedRunningAvg != null
                              ? '${dateFmt.format(selectedGrade.recordedAt.toLocal())} • ${selectedGrade.weightPercentage ?? 100}% • Átlag: ${selectedRunningAvg.toStringAsFixed(2)}'
                              : '${dateFmt.format(selectedGrade.recordedAt.toLocal())} • ${selectedGrade.weightPercentage ?? 100}%',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: scheme.onSurface.withValues(alpha: 0.65),
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (widget.showBreakdownStrip) ...[
            const SizedBox(height: 10),
            SubjectGradeBreakdownStrip(
              counts: counts,
              prefs: widget.prefs,
            ),
          ],
        ],
      ),
    );
  }
}

class _SubjectTrendPainter extends CustomPainter {
  final List<Grade> grades;
  final List<double> cumulativeAverages;
  final UserProfilePrefs prefs;
  final double? average;
  final double? classAverage;
  final Color classAverageColor;
  final int? selectedIndex;
  final Color gridColor;
  final Color axisTextColor;
  final Color primaryLineColor;
  final bool isDark;

  const _SubjectTrendPainter({
    required this.grades,
    required this.cumulativeAverages,
    required this.prefs,
    required this.average,
    this.classAverage,
    this.classAverageColor = const Color(0xFF38BDF8),
    required this.selectedIndex,
    required this.gridColor,
    required this.axisTextColor,
    required this.primaryLineColor,
    required this.isDark,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const leftPad = 24.0;
    const rightPad = 14.0;
    const topPad = 12.0;
    const bottomPad = 16.0;
    final plotWidth = math.max(1.0, size.width - leftPad - rightPad);
    final plotHeight = math.max(1.0, size.height - topPad - bottomPad);

    double yForValue(double v) {
      final norm = ((v - 1.0) / 4.0).clamp(0.0, 1.0);
      return topPad + plotHeight * (1.0 - norm);
    }

    // Horizontal grid lines (1..5) + axis labels
    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 1.0;

    for (int level = 1; level <= 5; level++) {
      final y = yForValue(level.toDouble());
      canvas.drawLine(
        Offset(leftPad, y),
        Offset(size.width - rightPad, y),
        gridPaint,
      );
      final tp = TextPainter(
        text: TextSpan(
          text: '$level',
          style: TextStyle(
            color: axisTextColor,
            fontSize: 10.5,
            fontWeight: FontWeight.w700,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(4, y - tp.height / 2));
    }

    // Average reference dashed line
    if (average != null) {
      final avgY = yForValue(average!);
      final avgColor = OledTheme.averageColor(average!, prefs);
      final dashPaint = Paint()
        ..color = avgColor.withValues(alpha: 0.65)
        ..strokeWidth = 1.4;
      double x = leftPad;
      while (x < size.width - rightPad) {
        final endX = math.min(x + 6.0, size.width - rightPad);
        canvas.drawLine(Offset(x, avgY), Offset(endX, avgY), dashPaint);
        x += 11.0;
      }
    }

    // Class average reference dashed line & marker (distinct color)
    if (classAverage != null && classAverage! >= 1.0 && classAverage! <= 5.0) {
      final clsY = yForValue(classAverage!);
      final clsPaint = Paint()
        ..color = classAverageColor.withValues(alpha: 0.85)
        ..strokeWidth = 1.6;
      double x = leftPad;
      while (x < size.width - rightPad) {
        final endX = math.min(x + 4.0, size.width - rightPad);
        canvas.drawLine(Offset(x, clsY), Offset(endX, clsY), clsPaint);
        x += 8.0;
      }
      final markerCenter = Offset(size.width - rightPad - 3.0, clsY);
      canvas.drawCircle(markerCenter, 3.6, Paint()..color = classAverageColor);
      canvas.drawCircle(
        markerCenter,
        3.6,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.0
          ..color = Colors.white.withValues(alpha: 0.85),
      );
    }

    if (grades.isEmpty || cumulativeAverages.isEmpty) return;

    final pointCount = math.min(grades.length, cumulativeAverages.length);
    final points = <Offset>[];
    final colors = <Color>[];
    for (int i = 0; i < pointCount; i++) {
      final x = pointCount == 1
          ? leftPad + plotWidth / 2
          : leftPad + (plotWidth * i / (pointCount - 1));
      final runningAvg = cumulativeAverages[i];
      points.add(Offset(x, yForValue(runningAvg)));
      colors.add(OledTheme.averageColor(runningAvg, prefs));
    }

    // Smooth curve path + gradient fill
    if (points.length >= 2) {
      final linePath = Path()..moveTo(points.first.dx, points.first.dy);
      for (int i = 0; i < points.length - 1; i++) {
        final p0 = points[i];
        final p1 = points[i + 1];
        final midX = (p0.dx + p1.dx) / 2;
        linePath.cubicTo(midX, p0.dy, midX, p1.dy, p1.dx, p1.dy);
      }

      final fillPath = Path.from(linePath)
        ..lineTo(points.last.dx, topPad + plotHeight)
        ..lineTo(points.first.dx, topPad + plotHeight)
        ..close();

      final avgColor = average != null
          ? OledTheme.averageColor(average!, prefs)
          : primaryLineColor;
      final fillPaint = Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            avgColor.withValues(alpha: isDark ? 0.24 : 0.18),
            avgColor.withValues(alpha: 0.0),
          ],
        ).createShader(Rect.fromLTWH(leftPad, topPad, plotWidth, plotHeight));
      canvas.drawPath(fillPath, fillPaint);

      // Multi-color segment strokes matching each grade color
      for (int i = 0; i < points.length - 1; i++) {
        final p0 = points[i];
        final p1 = points[i + 1];
        final midX = (p0.dx + p1.dx) / 2;
        final seg = Path()
          ..moveTo(p0.dx, p0.dy)
          ..cubicTo(midX, p0.dy, midX, p1.dy, p1.dx, p1.dy);
        final segPaint = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.6
          ..strokeCap = StrokeCap.round
          ..shader = LinearGradient(
            colors: [colors[i], colors[i + 1]],
          ).createShader(Rect.fromPoints(p0, p1));
        canvas.drawPath(seg, segPaint);
      }
    }

    // Colorful grade nodes
    for (int i = 0; i < points.length; i++) {
      final pt = points[i];
      final c = colors[i];
      final isSel = selectedIndex == i;
      final radius = isSel ? 8.5 : (points.length > 14 ? 4.5 : 6.0);

      if (isSel) {
        canvas.drawCircle(
          pt,
          radius + 4.0,
          Paint()..color = c.withValues(alpha: 0.28),
        );
      }
      canvas.drawCircle(pt, radius, Paint()..color = c);
      canvas.drawCircle(
        pt,
        radius,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = isSel ? 2.0 : 1.2
          ..color = Colors.white.withValues(alpha: isSel ? 0.95 : 0.65),
      );
      if (isSel || points.length <= 10) {
        final tp = TextPainter(
          text: TextSpan(
            text: '${grades[i].numericValue}',
            style: TextStyle(
              color: Colors.white,
              fontSize: isSel ? 10.5 : 8.5,
              fontWeight: FontWeight.w900,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, Offset(pt.dx - tp.width / 2, pt.dy - tp.height / 2));
      }
    }
  }

  @override
  bool shouldRepaint(covariant _SubjectTrendPainter oldDelegate) {
    return oldDelegate.grades != grades ||
        oldDelegate.cumulativeAverages != cumulativeAverages ||
        oldDelegate.selectedIndex != selectedIndex ||
        oldDelegate.average != average ||
        oldDelegate.classAverage != classAverage ||
        oldDelegate.prefs != prefs ||
        oldDelegate.isDark != isDark;
  }
}
