import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:kreta_api/kreta_api.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../providers/app_providers.dart';
import '../screens/grades_screen.dart' show SubjectGradeSummary;
import '../utils/greeting_utils.dart';
import '../utils/platform_support.dart';
import 'demo_data_service.dart';
import 'grade_streak_service.dart';
import 'kreta_client.dart';
import 'school_year_schedule_service.dart';
import 'token_storage_service.dart';

/// Supported Tinta Napló Wrapped & Monthly Recap periods.
enum TintaWrappedPeriod {
  monthly(
    key: 'monthly',
    title: 'Havi Összefoglaló',
    badge: 'HAVI ÖSSZEFOGLALÓ',
    subtitle: 'Nézd meg, milyen volt az előző hónapod a Tinta Naplóban!',
  ),
  semester(
    key: 'semester',
    title: 'Félévi Tinta Napló Wrapped',
    badge: 'I. FÉLÉV',
    subtitle: 'Így alakult az első féléved a Tinta Naplóban!',
  ),
  endOfYear(
    key: 'end_of_year',
    title: 'Év végi Tinta Napló Wrapped',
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

/// Student Personality Archetype ("Tanulói személyiségtípus") calculated
/// dynamically from average, grade consistency, trend, and attendance.
class StudentArchetype {
  final String id;
  final String title;
  final String subtitle;
  final String emoji;
  final Color accentColor;
  final List<String> traits;

  const StudentArchetype({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.emoji,
    required this.accentColor,
    required this.traits,
  });
}

/// Aggregated statistics powering all Tinta Napló Wrapped & Havi Összefoglaló
/// story slides.
class TintaWrappedStats {
  final TintaWrappedPeriod period;
  final String schoolYearLabel;
  final String periodDisplayLabel;
  final String studentName;
  final bool isFallbackDemoData;

  // Slide 1: Intro & Trend
  final int totalGradesCount;
  final int numericGradesCount;
  final double? overallAverage;
  final double? averageDelta;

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

  // Slide 4: Workload (Exams / Homeworks) & Attendance / Punctuality
  final int totalExamsCount;
  final int totalHomeworksCount;
  final int completedHomeworksCount;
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

  // Slide 6: Student Personality Archetype
  final StudentArchetype archetype;

  const TintaWrappedStats({
    required this.period,
    required this.schoolYearLabel,
    required this.periodDisplayLabel,
    required this.studentName,
    required this.isFallbackDemoData,
    required this.totalGradesCount,
    required this.numericGradesCount,
    required this.overallAverage,
    required this.averageDelta,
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
    required this.totalExamsCount,
    required this.totalHomeworksCount,
    required this.completedHomeworksCount,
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
    required this.archetype,
  });

  int get fivesCount => gradeCounts[5] ?? 0;
}

/// Computes Tinta Napló Wrapped & Havi Összefoglaló statistics, manages
/// seasonal banners and 1st-of-month recap triggers, and shares summary PNGs.
class TintaWrappedService {
  TintaWrappedService._();

  static const MethodChannel _shareChannel =
      MethodChannel('hu.mlnlbrt.tintanaplo/share');
  static const String _dismissedBannerPrefix =
      'tinta_wrapped_banner_dismissed_v1_';
  static const String _viewedMonthlyPrefix =
      'tinta_monthly_recap_viewed_v1_';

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

  /// Returns `(start, end, yyyyMmKey, displayLabel)` for the previous calendar month.
  static ({
    DateTime start,
    DateTime end,
    String monthKey,
    String displayLabel,
    String monthName,
  }) previousCalendarMonthWindow(DateTime now) {
    final local = now.toLocal();
    final prevYear = local.month == 1 ? local.year - 1 : local.year;
    final prevMonth = local.month == 1 ? 12 : local.month - 1;
    final start = DateTime(prevYear, prevMonth, 1);
    final end = DateTime(prevYear, prevMonth + 1, 0, 23, 59, 59);
    final monthKey = '$prevYear-${prevMonth.toString().padLeft(2, '0')}';
    final monthName = _huMonths[prevMonth.clamp(1, 12)];
    return (
      start: start,
      end: end,
      monthKey: monthKey,
      displayLabel: '$prevYear. ${monthName.toLowerCase()}',
      monthName: monthName,
    );
  }

  /// Automatically surfaces a subtle banner on Home during mid-year (Jan 15-Feb 10)
  /// and end-of-year (Jun 10-Jul 15).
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

  /// Seasonal Wrapped pill period in the Profile modal:
  /// - Jan 15..25 (inclusive): "Félévi Wrapped" -> [TintaWrappedPeriod.semester]
  /// - Jun 10..Aug 31 (inclusive): "Év végi Wrapped" -> [TintaWrappedPeriod.endOfYear]
  /// - Outside these windows: `null` (hidden)
  static TintaWrappedPeriod? activeProfileMenuWrappedPeriod(DateTime now) {
    final local = now.toLocal();
    if (local.month == 1 && local.day >= 15 && local.day <= 25) {
      return TintaWrappedPeriod.semester;
    }
    if ((local.month == 6 && local.day >= 10) ||
        local.month == 7 ||
        local.month == 8) {
      return TintaWrappedPeriod.endOfYear;
    }
    return null;
  }

  /// Whether the compact Monthly Recap Play button should appear in the Home
  /// top-right header (every 1st day of the month OR when simulated in Dev Options).
  static bool shouldShowMonthlyPlayButton(
    DateTime now,
    UserProfilePrefs prefs,
  ) {
    return now.toLocal().day == 1 || prefs.devMonthlyRecapSimulated;
  }

  static String _monthlyViewedKey(DateTime now, String accountKey) {
    final prev = previousCalendarMonthWindow(now);
    return '$_viewedMonthlyPrefix${prev.monthKey}_$accountKey';
  }

  static Future<bool> isMonthlyRecapViewed({
    required DateTime now,
    required String accountKey,
  }) async {
    try {
      final sp = await SharedPreferences.getInstance();
      return sp.getBool(_monthlyViewedKey(now, accountKey)) ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> markMonthlyRecapViewed({
    required DateTime now,
    required String accountKey,
  }) async {
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setBool(_monthlyViewedKey(now, accountKey), true);
    } catch (_) {}
  }

  /// Auto-prompts on launch only on the 1st day of the month if the recap for
  /// the previous calendar month (`YYYY-MM`) has not been viewed yet.
  static Future<bool> shouldAutoPromptMonthlyRecap({
    required DateTime now,
    required String accountKey,
  }) async {
    if (now.toLocal().day != 1) return false;
    return !(await isMonthlyRecapViewed(now: now, accountKey: accountKey));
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

  /// Dynamically determines the student's personality archetype
  /// ("Tanulói személyiségtípus") across 18 distinct archetypes using weighted
  /// multi-factor evaluation over all KRÉTA metrics: average, trend, variance,
  /// homework completion & missing homeworks, excused/unexcused absences,
  /// delays, missing equipment, teacher praises/warnings, and streaks.
  static StudentArchetype computeStudentArchetype({
    required double? overallAverage,
    required double? averageDelta,
    required List<Grade> grades,
    required int highestStreak,
    required int missedHours,
    required int lateCount,
    required int flawlessWeeks,
    required int completedHomeworksCount,
    required int totalHomeworksCount,
    required int totalExamsCount,
    required String bestSubjectName,
    double? bestSubjectAverage,
    int missingHomeworksCount = 0,
    int missingEquipmentsCount = 0,
    int certifiedHours = 0,
    int uncertifiedHours = 0,
    int praiseCount = 0,
    int warningCount = 0,
    String seedHint = '',
  }) {
    final numericVals = <double>[
      for (final g in grades)
        if (g.numericValue != null &&
            g.numericValue! >= 1 &&
            g.numericValue! <= 5)
          g.numericValue!.toDouble(),
    ];
    double stdDev = 0.0;
    if (numericVals.length >= 2) {
      final mean =
          numericVals.reduce((a, b) => a + b) / numericVals.length;
      final variance = numericVals
              .map((v) => (v - mean) * (v - mean))
              .reduce((a, b) => a + b) /
          numericVals.length;
      stdDev = math.sqrt(variance);
    }

    final avg = overallAverage ?? 0.0;
    final delta = averageDelta ?? 0.0;
    final hwRatio = totalHomeworksCount > 0
        ? (completedHomeworksCount / totalHomeworksCount)
        : 0.0;
    final fivesCount = grades.where((g) => g.numericValue == 5).length;
    final lowGradesCount =
        grades.where((g) => g.numericValue != null && g.numericValue! <= 2).length;
    final fivesRatio =
        numericVals.isNotEmpty ? (fivesCount / numericVals.length) : 0.0;
    final bestAvg = bestSubjectAverage ?? avg;
    final subjectLead = (bestAvg - avg).clamp(0.0, 4.0);

    String fmtAvg(double v) => v.toStringAsFixed(2).replaceAll('.', ',');

    // Deterministic flavor picker so students with similar data don't all
    // receive identical boilerplate subtitles while staying reproducible.
    final seedString =
        '$seedHint|${grades.length}|$fivesCount|$highestStreak|$missedHours|$lateCount|$missingHomeworksCount|$missingEquipmentsCount|$praiseCount|$warningCount';
    var seedHash = 0;
    for (final unit in seedString.codeUnits) {
      seedHash = (seedHash * 31 + unit) & 0x7fffffff;
    }
    String pickCopy(List<String> variants) =>
        variants[seedHash % variants.length];

    // Weighted scores for 18 diverse Hungarian archetypes.
    final scores = <String, double>{
      'quiet_precision': (avg >= 4.35 ? (avg - 4.0) * 4.0 : 0.0) +
          (stdDev <= 0.72 && numericVals.length >= 3 ? 2.6 : 0.0) +
          (lateCount == 0 ? 1.5 : 0.0) +
          (missedHours <= 8 ? 1.4 : 0.0) +
          (warningCount == 0 && missingEquipmentsCount == 0 ? 1.0 : -2.0),
      'straight_a_architect': (avg >= 4.65 ? (avg - 4.3) * 6.0 : 0.0) +
          (fivesRatio >= 0.72 ? fivesRatio * 3.5 : 0.0) +
          (totalExamsCount >= 3 ? 1.1 : 0.0) +
          (uncertifiedHours == 0 ? 0.6 : -1.5),
      'streak_engine': (highestStreak >= 5
              ? math.min(highestStreak.toDouble(), 14.0) * 0.48
              : 0.0) +
          (delta > 0.05 ? 1.4 : 0.0) +
          (flawlessWeeks >= 2 ? 1.1 : 0.0) -
          (avg >= 4.70 && fivesRatio >= 0.78 ? 1.4 : 0.0),
      'comeback_arc': (delta >= 0.10 ? delta * 14.0 : 0.0) +
          (delta >= 0.05 && totalExamsCount >= 3 ? 1.6 : 0.0) +
          (lowGradesCount >= 1 && delta > 0 ? 1.2 : 0.0),
      'deadline_alchemist': (totalHomeworksCount >= 3 && hwRatio >= 0.78
              ? hwRatio * 5.2
              : 0.0) +
          (missingHomeworksCount == 0 && completedHomeworksCount >= 3
              ? 1.8
              : -2.0 * missingHomeworksCount) +
          (flawlessWeeks >= 1 ? 0.8 : 0.0),
      'teacher_favorite': (praiseCount * 3.8) +
          (warningCount == 0 && praiseCount > 0 ? 1.6 : 0.0) +
          (completedHomeworksCount >= 3 && hwRatio >= 0.70 ? 0.9 : 0.0) +
          (avg >= 4.1 && grades.length >= 8 ? 0.7 : 0.0),
      'equipment_minimalist': (missingEquipmentsCount * 3.4) +
          (missingHomeworksCount * 1.9) +
          (avg >= 3.5 && missingEquipmentsCount >= 1 ? 1.2 : 0.0),
      'first_bell_runner': (lateCount >= 2 ? lateCount * 1.75 : 0.0) +
          (uncertifiedHours <= 2 ? 1.2 : -0.6) +
          (avg >= 3.3 ? 0.8 : 0.0),
      'excuse_diplomat': (certifiedHours >= 12 && uncertifiedHours == 0
              ? 4.0 + math.min(certifiedHours / 15.0, 2.5)
              : 0.0) +
          (avg >= 3.6 && certifiedHours >= 10 ? 1.0 : 0.0),
      'attendance_phantom': (missedHours >= 22 ? 3.2 : 0.0) +
          (uncertifiedHours >= 2 ? uncertifiedHours * 1.6 : 0.0) +
          (grades.length >= 4 ? 1.1 : 0.0),
      'warning_rebel': (warningCount * 3.5) +
          (uncertifiedHours >= 3 ? 2.2 : 0.0) +
          (missingHomeworksCount >= 2 ? 1.4 : 0.0),
      'rollercoaster_tactician': (numericVals.length >= 4 && stdDev >= 0.95
              ? (stdDev - 0.65) * 6.0
              : 0.0) +
          (fivesCount >= 2 && lowGradesCount >= 2 ? 2.2 : 0.0),
      'subject_specialist': (bestSubjectName != '-' &&
                  bestAvg >= 4.65 &&
                  subjectLead >= 0.45
              ? 3.8 + subjectLead * 2.4
              : 0.0) +
          (grades.length >= 5 && bestAvg >= 4.7 ? 1.1 : 0.0),
      'exam_gladiator': (totalExamsCount >= 5
              ? math.min(totalExamsCount.toDouble(), 12.0) * 0.62
              : 0.0) +
          (avg >= 3.5 ? 1.4 : 0.0),
      'weekend_recharger': (missedHours >= 14 && missedHours < 30 ? 2.6 : 0.0) +
          (highestStreak >= 3 ? 1.5 : 0.0) +
          (flawlessWeeks >= 2 ? 1.2 : 0.0),
      'golden_mean': (avg >= 3.35 && avg < 4.35 ? 3.2 : 0.0) +
          (stdDev <= 0.88 && numericVals.length >= 3 ? 1.8 : 0.0) +
          (lateCount <= 2 && warningCount == 0 ? 1.2 : 0.0),
      'last_row_philosopher': (avg >= 2.6 && avg < 3.7 ? 2.8 : 0.0) +
          (missingHomeworksCount >= 1 || lateCount >= 1 ? 1.3 : 0.0) +
          (fivesCount >= 1 ? 0.9 : 0.0),
      'chill_pragmatist': 2.2 +
          (grades.length <= 6 ? 1.2 : 0.0) +
          (avg >= 3.0 && avg <= 4.1 ? 1.0 : 0.0),
    };

    String bestId = 'chill_pragmatist';
    double bestScore = -1e9;
    final orderedKeys = scores.keys.toList();
    final startOffset =
        orderedKeys.isEmpty ? 0 : (seedHash % orderedKeys.length);
    for (int i = 0; i < orderedKeys.length; i++) {
      final key = orderedKeys[(startOffset + i) % orderedKeys.length];
      final score = scores[key]!;
      if (score > bestScore + 0.05) {
        bestScore = score;
        bestId = key;
      }
    }

    final hwPct = (hwRatio * 100).round();
    final fivesPct = (fivesRatio * 100).round();

    switch (bestId) {
      case 'quiet_precision':
        return StudentArchetype(
          id: bestId,
          title: 'A Csendes Profi',
          subtitle: pickCopy(const [
            'Semmi dráma, csak pontos munka és stabilan magas szint.',
            'Keveset beszélsz róla, de a naplódban minden szám a helyén van.',
            'Felesleges felhajtás nélkül tartod kézben a tantárgyakat.',
          ]),
          emoji: '🧠',
          accentColor: const Color(0xFF38BDF8),
          traits: [
            if (avg > 0) '${fmtAvg(avg)}-ös súlyozott átlag ($fivesCount db ötössel)',
            'Pontosság: $lateCount késés, $missedHours óra hiányzás',
            if (bestSubjectName != '-') 'Legerősebb tárgyad: $bestSubjectName',
          ],
        );
      case 'straight_a_architect':
        return StudentArchetype(
          id: bestId,
          title: 'Az Ötösgyáros',
          subtitle: pickCopy(const [
            'Nem éred be félmegoldásokkal: szinte minden dolgozat célba talál.',
            'A jeleseid aránya alapján nálad az ötös az alapbeállítás.',
            'Következetesen magas lécet ugrasz át minden héten.',
          ]),
          emoji: '👑',
          accentColor: const Color(0xFFFBBF24),
          traits: [
            'Jegyeid $fivesPct%-a ötös (${fmtAvg(avg)}-ös átlag)',
            '$totalExamsCount számonkérés biztos eredménnyel',
            '$flawlessWeeks hibátlan hét, $uncertifiedHours igazolatlan óra',
          ],
        );
      case 'streak_engine':
        return StudentArchetype(
          id: bestId,
          title: 'A Lendületmotor',
          subtitle: pickCopy(const [
            'Ha elkapod a fonalat, hosszú hetekig nehéz megállítani a szériád.',
            'Egymás után hozod a jó jegyeket, és ebből építesz előnyt.',
            'A lendületed látványosan látszik a zsinórban szerzett jegyekben.',
          ]),
          emoji: '🔥',
          accentColor: const Color(0xFFF97316),
          traits: [
            'Csúcsszéria: $highestStreak jó jegy egymás után',
            avg > 0
                ? 'Súlyozott átlag: ${fmtAvg(avg)} ($fivesCount db ötös)'
                : '$fivesCount db ötös ebben az időszakban',
            if (bestSubjectName != '-') 'Csúcstárgyad: $bestSubjectName',
          ],
        );
      case 'comeback_arc':
        final deltaText = delta >= 0 ? '+${fmtAvg(delta)}' : fmtAvg(delta);
        return StudentArchetype(
          id: bestId,
          title: 'A Visszatérés Mestere',
          subtitle: pickCopy(const [
            'Gyengébb rajt után is feljebb tudsz kapcsolni, amikor számít.',
            'A görbéd iránya mindent elmond: a végére érsz bele igazán.',
            'Nem ragadsz bele egy rosszabb jegybe, mindig van B-terved.',
          ]),
          emoji: '🚀',
          accentColor: const Color(0xFFFB7185),
          traits: [
            '$deltaText átlagelmozdulás az időszak során',
            '$totalExamsCount számonkérés teljesítve',
            'Legjobb széria: $highestStreak jegy zsinórban',
          ],
        );
      case 'deadline_alchemist':
        return StudentArchetype(
          id: bestId,
          title: 'A Határidő-Alkimista',
          subtitle: pickCopy(const [
            'A házi feladatok nagy része időben pipa, ez pedig a jegyeken is látszik.',
            'Nem halogatod szét a feladatokat: kész vagy, mire becsengetnek.',
            'A rendszeres gyakorlás tartja egyben a féléved.',
          ]),
          emoji: '📚',
          accentColor: const Color(0xFF00BFA5),
          traits: [
            'Házi feladatok $hwPct%-a kész ($completedHomeworksCount/$totalHomeworksCount db)',
            missingHomeworksCount > 0
                ? '$missingHomeworksCount elmaradt házi az időszakban'
                : 'Nulla feljegyzett házi hiány',
            if (avg > 0) '${fmtAvg(avg)}-ös súlyozott átlag',
          ],
        );
      case 'teacher_favorite':
        return StudentArchetype(
          id: bestId,
          title: 'A Tanári Szimpátia-Mágnes',
          subtitle: pickCopy(const [
            'Nemcsak jegyekben látszik a munkád, hanem a tanári visszajelzésekben is.',
            'Az órai aktivitás és a hozzáállás nálad plusz pontot ér.',
            'Jó tempóban gyűjtöd a dicséreteket és a bizalmat.',
          ]),
          emoji: '🌟',
          accentColor: const Color(0xFF22C55E),
          traits: [
            '$praiseCount tanári dicséret / elismerés az időszakban',
            if (avg > 0) '${fmtAvg(avg)}-ös átlag (${grades.length} jegyből)',
            '$flawlessWeeks hibátlan hét, $warningCount figyelmeztetés',
          ],
        );
      case 'equipment_minimalist':
        return StudentArchetype(
          id: bestId,
          title: 'A Minimalista Táskás',
          subtitle: pickCopy(const [
            'A táskád súlya optimalizált, néha egy füzet vagy toll rovására.',
            'Nem szeretsz felesleges felszerelést cipelni, mégis megoldod az órát.',
            'Pár felszereléshiány becsúszott, de a lényeg azért összeállt.',
          ]),
          emoji: '🎒',
          accentColor: const Color(0xFFF59E0B),
          traits: [
            '$missingEquipmentsCount felszereléshiány, $missingHomeworksCount házi hiány',
            if (avg > 0) 'Ettől függetlenül ${fmtAvg(avg)}-ös átlag',
            'Legjobb széria: $highestStreak jó jegy',
          ],
        );
      case 'first_bell_runner':
        return StudentArchetype(
          id: bestId,
          title: 'Az Első Órás Sprinter',
          subtitle: pickCopy(const [
            'A reggeli csengő még mindig a legnagyobb ellenfeled, de ha beérsz, nyomod.',
            'Az utolsó percben még befutsz a terembe, aztán lehozod a napot.',
            'Pár reggeli sprint után bent ülsz és haladsz tovább.',
          ]),
          emoji: '🏃',
          accentColor: const Color(0xFF06B6D4),
          traits: [
            '$lateCount késés ($uncertifiedHours óra igazolatlan)',
            if (avg > 0) '${fmtAvg(avg)}-ös átlag ${grades.length} jegyből',
            '$completedHomeworksCount kész házi feladat',
          ],
        );
      case 'excuse_diplomat':
        return StudentArchetype(
          id: bestId,
          title: 'Az Igazolás-Diplomata',
          subtitle: pickCopy(const [
            'Hiányoztál ugyan egy keveset, de adminisztrációban minden papírod makulátlan.',
            'Sok óra maradt ki, viszont egyetlen igazolatlan sem csúszott át.',
            'Betegség vagy távollét után is pontosan rendbe raktad a papírmunkát.',
          ]),
          emoji: '📄',
          accentColor: const Color(0xFF14B8A6),
          traits: [
            '$certifiedHours igazolt óra, $uncertifiedHours igazolatlan',
            if (avg > 0) 'Távolmaradások mellett ${fmtAvg(avg)}-ös átlag',
            '$totalExamsCount számonkérés teljesítve',
          ],
        );
      case 'attendance_phantom':
        return StudentArchetype(
          id: bestId,
          title: 'A Láthatatlan Diák',
          subtitle: pickCopy(const [
            'Nem mindig vagy az első padban, mégis összeraktad a féléved.',
            'Ritkább megjelenés, kompakt jelenlét: a dolgozatokra azért megérkezel.',
            'Sok kihagyott óra után is sikerült jegyekkel zárni az időszakot.',
          ]),
          emoji: '🕶️',
          accentColor: const Color(0xFF6366F1),
          traits: [
            '$missedHours óra hiányzás ($uncertifiedHours óra igazolatlan)',
            if (avg > 0) '${fmtAvg(avg)}-ös súlyozott átlag ${grades.length} jegyből',
            'Legjobb széria: $highestStreak jegy',
          ],
        );
      case 'warning_rebel':
        return StudentArchetype(
          id: bestId,
          title: 'A Szabálykerülő',
          subtitle: pickCopy(const [
            'Néhány tanári megjegyzés összejött, de az egyéniséged megmaradt.',
            'Nem mindig követed a szürke szabályokat, inkább a saját utadat járod.',
            'Egy-két figyelmeztetés belefért a sztoriba, azért tartod a frontot.',
          ]),
          emoji: '⚡',
          accentColor: const Color(0xFFEF4444),
          traits: [
            '$warningCount figyelmeztetés, $missingHomeworksCount elmaradt házi',
            avg > 0
                ? 'Közben ${fmtAvg(avg)}-ös átlag és $fivesCount db ötös'
                : '$fivesCount db ötös ebben az időszakban',
            '$missedHours óra hiányzás ($lateCount késés)',
          ],
        );
      case 'rollercoaster_tactician':
        return StudentArchetype(
          id: bestId,
          title: 'A Hullámvasút-Pilóta',
          subtitle: pickCopy(const [
            'Az ötösök és a neccesebb jegyek kéz a kézben járnak nálad.',
            'Sosem unalmas a naplód: nagy kilengések után is visszakapaszkodsz.',
            'Változatos forma, nagy kontrasztok, élénk félév.',
          ]),
          emoji: '🎢',
          accentColor: const Color(0xFFEC4899),
          traits: [
            'Széles szórás: $fivesCount db ötös és $lowGradesCount db gyengébb jegy',
            if (avg > 0) 'Összességében ${fmtAvg(avg)}-ös súlyozott átlag',
            '$totalExamsCount megírt számonkérés',
          ],
        );
      case 'subject_specialist':
        return StudentArchetype(
          id: bestId,
          title: 'A Specialista',
          subtitle: pickCopy(const [
            'Pontosabban tudod, melyik a te pályád: ott nem engedsz teret a hibának.',
            'Van egy szupererő-tantárgyad, ami magabiztosan húzza felfelé a féléved.',
            'Célzott fókusz: a kedvenc területedből kihozod a maximumot.',
          ]),
          emoji: '🎯',
          accentColor: const Color(0xFF8B5CF6),
          traits: [
            '$bestSubjectName: kiemelkedő ${fmtAvg(bestAvg)}-ös átlag',
            'Teljes átlagod: ${fmtAvg(avg)} (${grades.length} jegyből)',
            'Csúcsszéria: $highestStreak jegy',
          ],
        );
      case 'exam_gladiator':
        return StudentArchetype(
          id: bestId,
          title: 'A Dolgozat-Gladiátor',
          subtitle: pickCopy(const [
            'Sűrű dolgozathetek jöttek szembe, te pedig sorban álltad a sarat.',
            'Nem ijedtél meg a témazáró-maratontól, szépen hoztad a számokat.',
            'Témazáróról témazáróra haladtál stabil formával.',
          ]),
          emoji: '🛡️',
          accentColor: const Color(0xFF10B981),
          traits: [
            '$totalExamsCount lezajlott számonkérés az időszakban',
            if (avg > 0) '${fmtAvg(avg)}-ös átlag ($fivesCount db ötössel)',
            '$flawlessWeeks hibátlan hét, $lateCount késés',
          ],
        );
      case 'weekend_recharger':
        return StudentArchetype(
          id: bestId,
          title: 'A Rendszeres Túlélő',
          subtitle: pickCopy(const [
            'Becsúsztak hosszabb kihagyások, de utána mindig visszazökkentél a ritmusba.',
            'Pihenők és beteghetek mellett is tartottad a tempót az órákon.',
            'Kiegyensúlyozott visszatérések után stabil eredménnyel zártál.',
          ]),
          emoji: '🔋',
          accentColor: const Color(0xFF22D3EE),
          traits: [
            '$missedHours óra hiányzás után $highestStreak jegyes széria',
            if (avg > 0) '${fmtAvg(avg)}-ös átlag, $flawlessWeeks hibátlan hét',
            if (bestSubjectName != '-') 'Erősséged: $bestSubjectName',
          ],
        );
      case 'golden_mean':
        return StudentArchetype(
          id: bestId,
          title: 'Az Arany Középút',
          subtitle: pickCopy(const [
            'Nem hajszolod túl magad, mégis megbízható, kiegyensúlyozott félévet raksz össze.',
            'Stabil átlag, tiszta jelenlét és józan időbeosztás.',
            'Megtartod az egyensúlyt a suli és a szabadidő között.',
          ]),
          emoji: '⚖️',
          accentColor: const Color(0xFFA855F7),
          traits: [
            if (avg > 0) 'Kiegyensúlyozott ${fmtAvg(avg)}-ös átlag',
            '$flawlessWeeks hibátlan hét, $missedHours óra hiányzás',
            totalHomeworksCount > 0
                ? 'Házi feladatok $hwPct%-a teljesítve'
                : 'Legjobb széria: $highestStreak jegy',
          ],
        );
      case 'last_row_philosopher':
        return StudentArchetype(
          id: bestId,
          title: 'A Hátsó Soros Filozófus',
          subtitle: pickCopy(const [
            'Nyugodt tempóban figyelsz, és pont annyit adsz ki magadból, amennyi kell.',
            'Nem pánikolsz rá minden kis dolgozatra, haladsz a saját ütemedben.',
            'Lazábban veszed a naplót, de a célig gond nélkül eljutsz.',
          ]),
          emoji: '🪑',
          accentColor: const Color(0xFFF472B6),
          traits: [
            if (avg > 0) '${fmtAvg(avg)}-ös átlag ${grades.length} jegyből',
            '$lateCount késés, $missingHomeworksCount elmaradt házi',
            if (bestSubjectName != '-') 'Kedvenced most: $bestSubjectName',
          ],
        );
      default:
        return StudentArchetype(
          id: 'chill_pragmatist',
          title: 'A Takarékos Minimalista',
          subtitle: pickCopy(const [
            'Praktikus energiabeosztás: felesleges körök nélkül hozod a szükségeset.',
            'Saját ritmusban lépsz előre, és jól osztod be a tartalékaidat.',
            'Tömör, lényegre törő időszak felesleges stressz nélkül.',
          ]),
          emoji: '🧭',
          accentColor: const Color(0xFF38BDF8),
          traits: [
            if (avg > 0) '${fmtAvg(avg)}-ös átlag ${grades.length} jegyből',
            if (bestSubjectName != '-') 'Csúcstárgyad: $bestSubjectName',
            '$totalExamsCount számonkérés és $highestStreak jegyes széria',
          ],
        );
    }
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
    Set<String> completedHomeworkIds = const <String>{},
  }) {
    final now = (nowOverride ?? DateTime.now()).toLocal();
    final startYear = SchoolYearScheduleService.resolveSchoolYearStart(now);
    final schoolYearLabel = '$startYear/${startYear + 1}';

    final prevMonth = previousCalendarMonthWindow(now);
    final DateTime windowStart;
    final DateTime windowEnd;
    final String periodDisplayLabel;

    switch (period) {
      case TintaWrappedPeriod.monthly:
        windowStart = prevMonth.start;
        windowEnd = prevMonth.end;
        periodDisplayLabel = prevMonth.displayLabel;
        break;
      case TintaWrappedPeriod.semester:
        windowStart = DateTime(startYear, 9, 1);
        windowEnd = DateTime(startYear + 1, 1, 31, 23, 59, 59);
        periodDisplayLabel = schoolYearLabel;
        break;
      case TintaWrappedPeriod.endOfYear:
        windowStart = DateTime(startYear, 9, 1);
        windowEnd = DateTime(startYear + 1, 8, 31, 23, 59, 59);
        periodDisplayLabel = schoolYearLabel;
        break;
    }

    var sourceData = data;
    var usedFallback = false;

    bool inWindow(DateTime dt) {
      final local = dt.toLocal();
      return !local.isBefore(windowStart) && !local.isAfter(windowEnd);
    }

    var allGradesSource = sourceData?.allGrades ?? const <Grade>[];
    var grades = allGradesSource.where((g) => inWindow(g.recordedAt)).toList();
    var tests =
        (sourceData?.tests ?? const <Test>[]).where((t) => inWindow(t.date)).toList();
    var homeworks = (sourceData?.homeworks ?? const <Homework>[])
        .where((h) => inWindow(h.dueDate))
        .toList();
    var omissions = (sourceData?.omissions ?? const <Omission>[])
        .where((o) => inWindow(o.date))
        .toList();

    // For semester/year, if term window has no grades yet, fall back to all
    // available grades before demo data. For monthly, keep strict month window
    // unless allowFallbackMockIfEmpty is enabled for Dev preview.
    if (period != TintaWrappedPeriod.monthly &&
        grades.isEmpty &&
        allGradesSource.isNotEmpty) {
      grades = List<Grade>.from(allGradesSource);
      tests = List<Test>.from(sourceData?.tests ?? const <Test>[]);
      homeworks = List<Homework>.from(sourceData?.homeworks ?? const <Homework>[]);
      omissions = List<Omission>.from(sourceData?.omissions ?? const <Omission>[]);
    }

    var fallbackUsedIncompleteMonth = false;
    if (grades.isEmpty && allowFallbackMockIfEmpty) {
      final demoNow = period == TintaWrappedPeriod.monthly
          ? DateTime(prevMonth.start.year, prevMonth.start.month, 22, 14, 0)
          : now;
      sourceData =
          DemoDataService.instance.buildDashboardData(nowOverride: demoNow);
      allGradesSource = sourceData.allGrades;
      if (period == TintaWrappedPeriod.monthly) {
        final demoInMonth =
            allGradesSource.where((g) => inWindow(g.recordedAt)).toList();
        if (demoInMonth.isNotEmpty) {
          grades = demoInMonth;
        } else {
          grades = allGradesSource.take(10).toList();
          fallbackUsedIncompleteMonth = true;
        }
        tests = sourceData.tests.where((t) => inWindow(t.date)).toList();
        if (tests.isEmpty) tests = sourceData.tests.take(3).toList();
        homeworks =
            sourceData.homeworks.where((h) => inWindow(h.dueDate)).toList();
        if (homeworks.isEmpty) homeworks = sourceData.homeworks.take(4).toList();
        omissions =
            sourceData.omissions.where((o) => inWindow(o.date)).toList();
      } else {
        grades = List<Grade>.from(allGradesSource);
        tests = List<Test>.from(sourceData.tests);
        homeworks = List<Homework>.from(sourceData.homeworks);
        omissions = List<Omission>.from(sourceData.omissions);
      }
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

    // Compute trend delta:
    // - For monthly: compare monthly average against grades recorded before windowStart
    //   (or first half vs full month if no prior grades exist).
    // - For semester/endOfYear: compare full-period weighted average against first-half baseline.
    double? averageDelta;
    if (overallAvg != null) {
      if (period == TintaWrappedPeriod.monthly) {
        final priorGrades = allGradesSource
            .where((g) => g.recordedAt.toLocal().isBefore(windowStart))
            .toList();
        final priorAvg = priorGrades.isNotEmpty
            ? SubjectGradeSummary.computeWeightedAverage(
                priorGrades,
                const [],
                allow200,
              )
            : null;
        if (priorAvg != null) {
          averageDelta = overallAvg - priorAvg;
        }
      }
      if (averageDelta == null) {
        final chronological = grades
            .where((g) =>
                g.numericValue != null &&
                g.numericValue! >= 1 &&
                g.numericValue! <= 5)
            .toList()
          ..sort((a, b) => a.recordedAt.compareTo(b.recordedAt));
        if (chronological.length >= 2) {
          final split = math.max(1, chronological.length ~/ 2);
          final firstAvg = SubjectGradeSummary.computeWeightedAverage(
            chronological.sublist(0, split),
            const [],
            allow200,
          );
          if (firstAvg != null) {
            averageDelta = overallAvg - firstAvg;
          }
        }
      }
    }

    // Best subject (highest weighted average, tie-break by grade count).
    String bestSubjName = '-';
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
          .where((g) =>
              g.numericValue != null &&
              g.numericValue! >= 1 &&
              g.numericValue! <= 5)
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

    // Streak & flawless weeks: for Monthly Recap, evaluate strictly from grades
    // recorded within that previous calendar month (ignoring all-time/dev bonus).
    final streakCfg = GradeStreakService.instance.getCachedConfig(accountKey);
    final effectiveStreakCfg = period == TintaWrappedPeriod.monthly
        ? GradeStreakConfig(
            globalRule: streakCfg.globalRule,
            subjectRules: streakCfg.subjectRules,
            frozenGradeKeys: streakCfg.frozenGradeKeys,
          )
        : streakCfg;
    final streakSnap = GradeStreakService.evaluate(
      allGrades: grades,
      omissions: omissions,
      config: effectiveStreakCfg,
      prefs: prefs,
      nowOverride: period == TintaWrappedPeriod.monthly ? windowEnd : now,
    );
    final int resolvedHighestStreak =
        (period == TintaWrappedPeriod.monthly && !fallbackUsedIncompleteMonth)
            ? GradeStreakService.computeMonthlyPeakStreak(
                allGrades: allGradesSource,
                windowStart: windowStart,
                windowEnd: windowEnd,
                config: effectiveStreakCfg,
                prefs: prefs,
              )
            : streakSnap.bestStreak;

    // Completed & missing homeworks count.
    int completedHwCount = 0;
    int missingHwCount = 0;
    for (final hw in homeworks) {
      final key = SettingsProvider.homeworkCompletionKey(hw);
      final done = hw.isDone ||
          (key.isNotEmpty && completedHomeworkIds.contains(key));
      if (done) {
        completedHwCount++;
      } else if (hw.dueDate.toLocal().isBefore(now)) {
        missingHwCount++;
      }
    }

    // Teacher praises, warnings, and missing homework/equipment notes from
    // grades & KRÉTA messages within the window.
    final windowedMessages = (sourceData?.messages ?? const <KretaMessage>[])
        .where((m) => inWindow(m.sentAt))
        .toList();
    final directMissingEquip = (sourceData?.missingEquipments ??
            const <MissingEquipmentItem>[])
        .where((item) => inWindow(item.date))
        .toList();
    final extractedMissingEquip = MissingEquipmentItem.extractMissingEquipments(
      grades: grades,
      omissions: omissions,
      messages: windowedMessages,
    );
    final totalMissingEquipCount = directMissingEquip.isNotEmpty
        ? directMissingEquip.length
        : extractedMissingEquip.length;

    int praiseCount = 0;
    int warningCount = 0;
    for (final g in grades) {
      final text = [
        g.type.name,
        g.type.description,
        g.mode?.name ?? '',
        g.mode?.description ?? '',
        g.valueType.name,
        g.valueType.description,
        g.kind ?? '',
        g.topic ?? '',
        g.strValue,
      ].join(' ').toLowerCase();
      if (text.contains('dicséret') ||
          text.contains('dicseret') ||
          text.contains('elismerés')) {
        praiseCount++;
      }
      if (text.contains('figyelmeztet') ||
          text.contains('intő') ||
          text.contains('megrovás')) {
        warningCount++;
      }
      if ((text.contains('házi') || text.contains('hazi')) &&
          (text.contains('hiány') ||
              text.contains('hiany') ||
              text.contains('elmarad') ||
              text.contains('nincs'))) {
        missingHwCount++;
      }
    }
    for (final msg in windowedMessages) {
      if (msg.isSent) continue;
      final text = '${msg.subject} ${msg.cleanBody}'.toLowerCase();
      if (text.contains('dicséret') ||
          text.contains('dicseret') ||
          text.contains('elismerés')) {
        praiseCount++;
      }
      if (text.contains('figyelmeztet') ||
          text.contains('intő') ||
          text.contains('megrovás')) {
        warningCount++;
      }
    }

    // Attendance / punctuality.
    final omSummary = OmissionsSummary.fromList(omissions);
    final schoolWeeksElapsed = period == TintaWrappedPeriod.monthly
        ? 4
        : math.max(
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

    final archetype = computeStudentArchetype(
      overallAverage: overallAvg,
      averageDelta: averageDelta,
      grades: grades,
      highestStreak: resolvedHighestStreak,
      missedHours: omSummary.totalMissedHours,
      lateCount: omSummary.tardinessEntries.length,
      flawlessWeeks: streakSnap.flawlessWeeksCount,
      completedHomeworksCount: completedHwCount,
      totalHomeworksCount: homeworks.length,
      totalExamsCount: tests.length,
      bestSubjectName: bestSubjName,
      bestSubjectAverage: bestSubjAvg,
      missingHomeworksCount: missingHwCount,
      missingEquipmentsCount: totalMissingEquipCount,
      certifiedHours: omSummary.certifiedHours,
      uncertifiedHours: omSummary.uncertifiedHours,
      praiseCount: praiseCount,
      warningCount: warningCount,
      seedHint: '$displayName|$periodDisplayLabel',
    );

    return TintaWrappedStats(
      period: period,
      schoolYearLabel: schoolYearLabel,
      periodDisplayLabel: periodDisplayLabel,
      studentName: displayName,
      isFallbackDemoData: usedFallback,
      totalGradesCount: grades.length,
      numericGradesCount: numericCount,
      overallAverage: overallAvg,
      averageDelta: averageDelta,
      bestSubjectName: bestSubjName,
      bestSubjectAverage: bestSubjAvg,
      mostImprovedSubjectName: improvedSubjName,
      mostImprovedStartAvg: improvedStart,
      mostImprovedEndAvg: improvedEnd,
      mostImprovedDelta: improvedDelta,
      gradeCounts: gradeCounts,
      highestStreak: resolvedHighestStreak,
      currentStreak: streakSnap.currentStreak,
      availableFreezes: streakSnap.availableFreezes,
      totalExamsCount: tests.length,
      totalHomeworksCount: homeworks.length,
      completedHomeworksCount: completedHwCount,
      estimatedTotalLessons: estimatedTotalLessons,
      missedHours: omSummary.totalMissedHours,
      lateCount: omSummary.tardinessEntries.length,
      lateMinutes: omSummary.totalTardinessMinutes,
      flawlessWeeks: streakSnap.flawlessWeeksCount,
      busiestMonthLabel:
          topMonth != null ? _huMonths[topMonth.key.clamp(1, 12)] : '-',
      busiestMonthGradesCount: topMonth?.value ?? 0,
      busiestWeekdayLabel:
          topWeekday != null ? _huWeekdays[topWeekday.key.clamp(1, 7)] : '-',
      busiestWeekdayGradesCount: topWeekday?.value ?? 0,
      mostActiveTeacherName: topTeacher?.key ?? '-',
      mostActiveTeacherGradesCount: topTeacher?.value ?? 0,
      mostActiveSubjectName: topSubj?.key ?? '-',
      mostActiveSubjectGradesCount: topSubj?.value ?? 0,
      archetype: archetype,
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
