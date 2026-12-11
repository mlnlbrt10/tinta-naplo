import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:kreta_api/kreta_api.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../screens/grades_screen.dart' show SubjectGradeSummary;
import '../utils/greeting_utils.dart';
import '../utils/platform_support.dart';
import 'demo_data_service.dart';
import 'grade_streak_service.dart';
import 'kreta_client.dart';
import 'school_year_schedule_service.dart';
import 'token_storage_service.dart';

/// Supported Tinta Wrapped periods: Mid-year ("Félévi") and End-of-year ("Év végi").
enum TintaWrappedPeriod {
  semester(
    key: 'semester',
    title: 'Félévi Wrapped',
    badge: 'I. FÉLÉV',
    subtitle: 'Így alakult az első féléved a Tinta Naplóban!',
  ),
  endOfYear(
    key: 'end_of_year',
    title: 'Év végi Wrapped',
    badge: 'TANÉV ÖSSZEFOGLALÓ',
    subtitle: 'Íme a teljes tanéved legnagyobb pillanatai!',
  );

  final String key;
  final String title;
  final String badge;
  final String subtitle;

  const TintaWrappedPeriod({
    required this.key,
    required this.title,
    required this.badge,
    required this.subtitle,
  });
}

/// Aggregated statistics powering all 6 Tinta Wrapped story slides.
class TintaWrappedStats {
  final TintaWrappedPeriod period;
  final String schoolYearLabel;
  final String studentName;
  final bool isFallbackDemoData;

  // Slide 1: Intro
  final int totalGradesCount;
  final int numericGradesCount;
  final double? overallAverage;

  // Slide 2: Best & Most Improved Subject
  final String bestSubjectName;
  final double? bestSubjectAverage;
  final String mostImprovedSubjectName;
  final double? mostImprovedStartAvg;
  final double? mostImprovedEndAvg;
  final double mostImprovedDelta;

  // Slide 3: Grade Distribution & Highest Streak
  final Map<int, int> gradeCounts;
  final int highestStreak;
  final int currentStreak;
  final int availableFreezes;

  // Slide 4: Attendance / Punctuality
  final int estimatedTotalLessons;
  final int missedHours;
  final int lateCount;
  final int lateMinutes;
  final int flawlessWeeks;

  // Slide 5: Fun Highlights
  final String busiestMonthLabel;
  final int busiestMonthGradesCount;
  final String busiestWeekdayLabel;
  final int busiestWeekdayGradesCount;
  final String mostActiveTeacherName;
  final int mostActiveTeacherGradesCount;
  final String mostActiveSubjectName;
  final int mostActiveSubjectGradesCount;

  const TintaWrappedStats({
    required this.period,
    required this.schoolYearLabel,
    required this.studentName,
    required this.isFallbackDemoData,
    required this.totalGradesCount,
    required this.numericGradesCount,
    required this.overallAverage,
    required this.bestSubjectName,
    required this.bestSubjectAverage,
    required this.mostImprovedSubjectName,
    required this.mostImprovedStartAvg,
    required this.mostImprovedEndAvg,
    required this.mostImprovedDelta,
    required this.gradeCounts,
    required this.highestStreak,
    required this.currentStreak,
    required this.availableFreezes,
    required this.estimatedTotalLessons,
    required this.missedHours,
    required this.lateCount,
    required this.lateMinutes,
    required this.flawlessWeeks,
    required this.busiestMonthLabel,
    required this.busiestMonthGradesCount,
    required this.busiestWeekdayLabel,
    required this.busiestWeekdayGradesCount,
    required this.mostActiveTeacherName,
    required this.mostActiveTeacherGradesCount,
    required this.mostActiveSubjectName,
    required this.mostActiveSubjectGradesCount,
  });

  int get fivesCount => gradeCounts[5] ?? 0;
}

/// Computes Tinta Wrapped statistics, manages seasonal banner visibility, and
/// shares rendered summary cards natively on Android & iOS.
class TintaWrappedService {
  TintaWrappedService._();

  static const MethodChannel _shareChannel =
      MethodChannel('hu.mlnlbrt.tintanaplo/share');
  static const String _dismissedBannerPrefix =
      'tinta_wrapped_banner_dismissed_v1_';

  static const List<String> _huMonths = <String>[
    '',
    'Január',
    'Február',
    'Március',
    'Április',
    'Május',
    'Június',
    'Július',
    'Augusztus',
    'Szeptember',
    'Október',
    'November',
    'December',
  ];

  static const List<String> _huWeekdays = <String>[
    '',
    'Hétfő',
    'Kedd',
    'Szerda',
    'Csütörtök',
    'Péntek',
    'Szombat',
    'Vasárnap',
  ];

  /// Automatically surfaces a subtle banner on Home during mid-year (Jan 15–Feb 10)
  /// and end-of-year (Jun 10–Jul 15).
  static TintaWrappedPeriod? activeAutoBannerPeriod(DateTime now) {
    final local = now.toLocal();
    if ((local.month == 1 && local.day >= 15) ||
        (local.month == 2 && local.day <= 10)) {
      return TintaWrappedPeriod.semester;
    }
    if ((local.month == 6 && local.day >= 10) ||
        (local.month == 7 && local.day <= 15)) {
      return TintaWrappedPeriod.endOfYear;
    }
    return null;
  }

  static String _bannerDismissKey(
    TintaWrappedPeriod period,
    DateTime now,
    String accountKey,
  ) {
    final startYear = SchoolYearScheduleService.resolveSchoolYearStart(now);
    return '$_dismissedBannerPrefix${period.key}_${startYear}_$accountKey';
  }

  static Future<bool> isBannerDismissed({
    required TintaWrappedPeriod period,
    required DateTime now,
    required String accountKey,
  }) async {
    try {
      final sp = await SharedPreferences.getInstance();
      return sp.getBool(_bannerDismissKey(period, now, accountKey)) ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> dismissBanner({
    required TintaWrappedPeriod period,
    required DateTime now,
    required String accountKey,
  }) async {
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setBool(_bannerDismissKey(period, now, accountKey), true);
    } catch (_) {}
  }

  /// Pure stats builder supporting real KRÉTA data AND graceful fallback
  /// mock/current-data generation for Developer Options previews.
  static TintaWrappedStats computeStats({
    required TintaWrappedPeriod period,
    required DashboardData? data,
    required UserProfilePrefs prefs,
    String accountKey = 'default',
    DateTime? nowOverride,
    bool allowFallbackMockIfEmpty = false,
  }) {
    final now = (nowOverride ?? DateTime.now()).toLocal();
    final startYear = SchoolYearScheduleService.resolveSchoolYearStart(now);
    final schoolYearLabel = '$startYear/${startYear + 1}';

    final windowStart = DateTime(startYear, 9, 1);
    final windowEnd = period == TintaWrappedPeriod.semester
        ? DateTime(startYear + 1, 1, 31, 23, 59, 59)
        : DateTime(startYear + 1, 8, 31, 23, 59, 59);

    var sourceData = data;
    var usedFallback = false;

    List<Grade> pickWindowGrades(DashboardData? d) {
      final all = d?.allGrades ?? const <Grade>[];
      final inWindow = all.where((g) {
        final dt = g.recordedAt.toLocal();
        return !dt.isBefore(windowStart) && !dt.isAfter(windowEnd);
      }).toList();
      // If term hasn't produced grades in the exact window yet, fall back to
      // all currently available grades before resorting to demo data.
      return inWindow.isNotEmpty ? inWindow : List<Grade>.from(all);
    }

    var grades = pickWindowGrades(sourceData);
    var omissions = (sourceData?.omissions ?? const <Omission>[]).where((o) {
      final dt = o.date.toLocal();
      return !dt.isBefore(windowStart) && !dt.isAfter(windowEnd);
    }).toList();

    if (grades.isEmpty && allowFallbackMockIfEmpty) {
      sourceData = DemoDataService.instance.buildDashboardData(nowOverride: now);
      grades = List<Grade>.from(sourceData.allGrades);
      omissions = List<Omission>.from(sourceData.omissions);
      usedFallback = true;
    }

    final displayName = GreetingUtils.resolveDisplayName(
      customNickname: usedFallback
          ? null
          : prefs.nicknameForAccount(accountKey),
      fullStudentName: sourceData?.student?.name ??
          (usedFallback ? DemoDataService.demoStudentName : null),
    );

    final allow200 = prefs.calcAllow200Weight;
    final subjects = SubjectGradeSummary.groupBySubject(grades, prefs: prefs);
    final overallAvg = SubjectGradeSummary.computeOverallSubjectAverage(
          subjects,
          prefs: prefs,
          allow200Weight: allow200,
        ) ??
        SubjectGradeSummary.computeWeightedAverage(grades, const [], allow200);
    final gradeCounts = SubjectGradeSummary.computeGradeCounts(grades);
    final numericCount = gradeCounts.values.fold<int>(0, (a, b) => a + b);

    // Best subject (highest weighted average, tie-break by grade count).
    String bestSubjName = '—';
    double? bestSubjAvg;
    int bestSubjCount = -1;
    for (final s in subjects) {
      final avg = s.weightedAverage;
      if (avg == null) continue;
      if (bestSubjAvg == null ||
          avg > bestSubjAvg + 1e-4 ||
          ((avg - bestSubjAvg).abs() <= 1e-4 &&
              s.grades.length > bestSubjCount)) {
        bestSubjAvg = avg;
        bestSubjCount = s.grades.length;
        bestSubjName = prefs.resolveSubjectName(s.subjectName, s.subjectUid);
      }
    }

    // Most improved subject: compare first half vs second half chronological grades.
    String improvedSubjName = bestSubjName;
    double? improvedStart;
    double? improvedEnd;
    double improvedDelta = 0.0;
    bool foundImproved = false;

    for (final s in subjects) {
      final numeric = s.grades
          .where((g) => g.numericValue != null && g.numericValue! >= 1 && g.numericValue! <= 5)
          .toList()
        ..sort((a, b) => a.recordedAt.compareTo(b.recordedAt));
      if (numeric.length < 2) continue;
      final split = math.max(1, numeric.length ~/ 2);
      final firstAvg = SubjectGradeSummary.computeWeightedAverage(
        numeric.sublist(0, split),
        const [],
        allow200,
      );
      final fullAvg = SubjectGradeSummary.computeWeightedAverage(
        numeric,
        const [],
        allow200,
      );
      if (firstAvg == null || fullAvg == null) continue;
      final delta = fullAvg - firstAvg;
      if (!foundImproved || delta > improvedDelta) {
        foundImproved = true;
        improvedDelta = delta;
        improvedStart = firstAvg;
        improvedEnd = fullAvg;
        improvedSubjName =
            prefs.resolveSubjectName(s.subjectName, s.subjectUid);
      }
    }

    // Streak & flawless weeks.
    final streakCfg = GradeStreakService.instance.getCachedConfig(accountKey);
    final streakSnap = GradeStreakService.evaluate(
      allGrades: grades,
      omissions: omissions,
      config: streakCfg,
      prefs: prefs,
      nowOverride: now,
    );

    // Attendance / punctuality.
    final omSummary = OmissionsSummary.fromList(omissions);
    final schoolWeeksElapsed = math.max(
      1,
      period == TintaWrappedPeriod.semester
          ? math.min(
              18,
              DateUtils.dateOnly(now)
                      .difference(DateTime(startYear, 9, 1))
                      .inDays
                      .clamp(7, 150) ~/
                  7,
            )
          : math.min(
              36,
              DateUtils.dateOnly(now)
                      .difference(DateTime(startYear, 9, 1))
                      .inDays
                      .clamp(7, 300) ~/
                  7,
            ),
    );
    final estimatedTotalLessons =
        math.max(omSummary.totalMissedHours + 20, schoolWeeksElapsed * 30);

    // Fun highlights: busiest month, busiest weekday, most active teacher & subject.
    final monthCounts = <int, int>{};
    final weekdayCounts = <int, int>{};
    final teacherCounts = <String, int>{};
    final subjectCounts = <String, int>{};

    for (final g in grades) {
      final local = g.recordedAt.toLocal();
      monthCounts[local.month] = (monthCounts[local.month] ?? 0) + 1;
      weekdayCounts[local.weekday] = (weekdayCounts[local.weekday] ?? 0) + 1;
      final teacher = prefs.resolveTeacherName(g.teacher.trim());
      if (teacher.isNotEmpty) {
        teacherCounts[teacher] = (teacherCounts[teacher] ?? 0) + 1;
      }
      final subj = prefs.resolveSubjectName(g.subject.name, g.subject.uid);
      if (subj.isNotEmpty) {
        subjectCounts[subj] = (subjectCounts[subj] ?? 0) + 1;
      }
    }

    MapEntry<K, int>? maxEntry<K>(Map<K, int> m) {
      MapEntry<K, int>? best;
      for (final e in m.entries) {
        if (best == null || e.value > best.value) best = e;
      }
      return best;
    }

    final topMonth = maxEntry(monthCounts);
    final topWeekday = maxEntry(weekdayCounts);
    final topTeacher = maxEntry(teacherCounts);
    final topSubj = maxEntry(subjectCounts);

    return TintaWrappedStats(
      period: period,
      schoolYearLabel: schoolYearLabel,
      studentName: displayName,
      isFallbackDemoData: usedFallback,
      totalGradesCount: grades.length,
      numericGradesCount: numericCount,
      overallAverage: overallAvg,
      bestSubjectName: bestSubjName,
      bestSubjectAverage: bestSubjAvg,
      mostImprovedSubjectName: improvedSubjName,
      mostImprovedStartAvg: improvedStart,
      mostImprovedEndAvg: improvedEnd,
      mostImprovedDelta: improvedDelta,
      gradeCounts: gradeCounts,
      highestStreak: streakSnap.bestStreak,
      currentStreak: streakSnap.currentStreak,
      availableFreezes: streakSnap.availableFreezes,
      estimatedTotalLessons: estimatedTotalLessons,
      missedHours: omSummary.totalMissedHours,
      lateCount: omSummary.tardinessEntries.length,
      lateMinutes: omSummary.totalTardinessMinutes,
      flawlessWeeks: streakSnap.flawlessWeeksCount,
      busiestMonthLabel:
          topMonth != null ? _huMonths[topMonth.key.clamp(1, 12)] : '—',
      busiestMonthGradesCount: topMonth?.value ?? 0,
      busiestWeekdayLabel:
          topWeekday != null ? _huWeekdays[topWeekday.key.clamp(1, 7)] : '—',
      busiestWeekdayGradesCount: topWeekday?.value ?? 0,
      mostActiveTeacherName: topTeacher?.key ?? '—',
      mostActiveTeacherGradesCount: topTeacher?.value ?? 0,
      mostActiveSubjectName: topSubj?.key ?? '—',
      mostActiveSubjectGradesCount: topSubj?.value ?? 0,
    );
  }

  /// Writes the rendered summary card PNG to temporary storage and invokes the
  /// native Android (`Intent.ACTION_SEND`) / iOS (`UIActivityViewController`)
  /// share sheet.
  static Future<bool> shareSummaryCardPng(
    Uint8List pngBytes, {
    required String fileName,
    required String shareText,
  }) async {
    if (!isAndroidPlatform && !isIOSPlatform) return false;
    try {
      final tempDir = await getTemporaryDirectory();
      final file = File('${tempDir.path}/$fileName');
      await file.writeAsBytes(pngBytes, flush: true);
      final ok = await _shareChannel.invokeMethod<bool>(
        'shareImage',
        <String, dynamic>{
          'filePath': file.path,
          'text': shareText,
        },
      );
      return ok ?? true;
    } catch (_) {
      return false;
    }
  }
}
